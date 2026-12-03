//! 재생 엔진: 디코더 스레드(symphonia → 스테레오 → rubato) → rtrb 링 버퍼 → cpal 출력 콜백.
//!
//! 콜백은 링 버퍼와 원자 변수만 만진다 (할당·락·Dart 호출 없음). 탐색은 세대 번호를 올려 콜백이
//! 버퍼를 비우고 확인하게 한 뒤 디코더가 새 위치에서 다시 채운다.

pub mod denoise;
pub mod export;
mod output;
mod resample;
mod source;
pub mod spectrogram;
pub mod waveform;

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use anyhow::{anyhow, Result};
use rtrb::{Producer, RingBuffer};

pub use source::SourceInfo;

/// 파일 머리말만 읽어 형식 정보를 얻는다 (재생을 시작하지 않는다).
pub fn probe(path: &std::path::Path) -> Result<SourceInfo> {
    Ok(Source::open(path)?.info)
}

use denoise::Denoiser;
use resample::Resampler;
use source::Source;

/// 링 버퍼 길이: 출력 0.5초 분량.
const BUFFER_SECONDS: f32 = 0.5;

/// 디코더 스레드와 출력 콜백이 함께 보는 상태.
pub(crate) struct Shared {
    pub playing: AtomicBool,
    /// 디코더가 파일 끝까지 버퍼에 넣었다.
    pub eof: AtomicBool,
    /// 버퍼까지 다 내보냈다.
    pub finished: AtomicBool,
    pub volume_bits: AtomicU32,
    /// 탐색할 때마다 오른다. 콜백은 바뀐 것을 보면 버퍼를 비우고 [ack_gen]에 적는다.
    pub generation: AtomicU64,
    pub ack_generation: AtomicU64,
    /// 마지막으로 비운 뒤 내보낸 출력 프레임 수.
    pub played_frames: AtomicU64,
    /// 그때의 파일 위치(ms).
    pub base_ms: AtomicU64,
    pub out_rate: u32,
    pub error: Mutex<Option<String>>,
}

impl Shared {
    fn position_ms(&self) -> u64 {
        self.base_ms.load(Ordering::Acquire)
            + self.played_frames.load(Ordering::Relaxed) * 1000 / self.out_rate.max(1) as u64
    }

    pub fn set_error(&self, message: String) {
        self.playing.store(false, Ordering::Release);
        if let Ok(mut e) = self.error.lock() {
            e.get_or_insert(message);
        }
    }
}

enum Command {
    Seek(u64),
    /// 노이즈 감소를 켜거나(`Some`) 끈다(`None`).
    Denoise(Option<Box<Denoiser>>),
}

#[derive(Debug, Clone, PartialEq)]
pub struct Status {
    pub position_ms: u64,
    pub playing: bool,
    pub finished: bool,
    pub error: Option<String>,
}

/// 파일 하나의 재생. 떨어뜨리면(drop) 디코더 스레드와 출력 장치를 놓는다.
pub struct Player {
    shared: Arc<Shared>,
    commands: Option<Sender<Command>>,
    worker: Option<JoinHandle<()>>,
    info: SourceInfo,
}

impl Player {
    /// 파일을 열고 기본 출력 장치를 준비한다. 일시정지 상태로 시작한다.
    pub fn open(path: PathBuf) -> Result<Player> {
        let mut source = Source::open(&path)?;
        let info = source.info.clone();
        let (device, config) = output::default_device()?;
        let out_rate = config.sample_rate();

        let shared = Arc::new(Shared {
            playing: AtomicBool::new(false),
            eof: AtomicBool::new(false),
            finished: AtomicBool::new(false),
            volume_bits: AtomicU32::new(1.0f32.to_bits()),
            generation: AtomicU64::new(0),
            ack_generation: AtomicU64::new(0),
            played_frames: AtomicU64::new(0),
            base_ms: AtomicU64::new(0),
            out_rate,
            error: Mutex::new(None),
        });

        let capacity = ((out_rate as f32 * BUFFER_SECONDS) as usize).max(4096) * 2;
        let (producer, consumer) = RingBuffer::<f32>::new(capacity);
        let resampler = Resampler::new(info.sample_rate, out_rate)?;
        let stream = output::start(&device, config, consumer, shared.clone())?;

        // 첫 패킷을 미리 읽어 깨진 파일은 여기서 실패하게 한다.
        let mut first = Vec::new();
        if !source.read_stereo(&mut first)? {
            return Err(anyhow!("the file has no audio frames"));
        }

        let (tx, rx) = mpsc::channel();
        let worker_shared = shared.clone();
        let worker = std::thread::Builder::new()
            .name("sound-lab-decoder".into())
            .spawn(move || {
                let _stream = stream; // 스레드가 끝날 때 장치도 닫힌다.
                let mut w = Worker { source, resampler, producer, capacity, shared: worker_shared, rx, backlog: Vec::new(), scratch: first, denoiser: None, filtered: Vec::new() };
                w.run();
            })?;

        Ok(Player { shared, commands: Some(tx), worker: Some(worker), info })
    }

    pub fn info(&self) -> &SourceInfo {
        &self.info
    }

    pub fn play(&self) {
        if self.shared.finished.load(Ordering::Acquire) {
            // 끝까지 들었으면 처음부터.
            self.shared.finished.store(false, Ordering::Release);
            self.shared.eof.store(false, Ordering::Release);
            self.seek(0);
        }
        self.shared.playing.store(true, Ordering::Release);
    }

    pub fn pause(&self) {
        self.shared.playing.store(false, Ordering::Release);
    }

    pub fn seek(&self, ms: u64) {
        let ms = match self.info.duration_ms {
            Some(d) => ms.min(d),
            None => ms,
        };
        // 위치 표시는 곧바로 새 값을 보인다 (디코더가 따라잡기 전에도).
        self.shared.base_ms.store(ms, Ordering::Release);
        self.shared.played_frames.store(0, Ordering::Release);
        self.shared.finished.store(false, Ordering::Release);
        if let Some(tx) = &self.commands {
            let _ = tx.send(Command::Seek(ms));
        }
    }

    /// 노이즈 감소를 건다. [noise_power]는 `denoise::estimate`가 준 프로파일이고, 비었거나 길이가 맞지 않으면 끈다.
    /// 이미 버퍼에 들어간 소리는 버리고 지금 위치부터 다시 채운다.
    pub fn set_noise_reduction(&self, noise_power: Vec<f32>, strength: f32) {
        let denoiser = Denoiser::new(noise_power, strength).map(Box::new);
        if let Some(tx) = &self.commands {
            let _ = tx.send(Command::Denoise(denoiser));
        }
    }

    pub fn set_volume(&self, volume: f32) {
        self.shared.volume_bits.store(volume.clamp(0.0, 1.0).to_bits(), Ordering::Relaxed);
    }

    pub fn status(&self) -> Status {
        let mut position_ms = self.shared.position_ms();
        if let Some(d) = self.info.duration_ms {
            position_ms = position_ms.min(d);
        }
        Status {
            position_ms,
            playing: self.shared.playing.load(Ordering::Acquire),
            finished: self.shared.finished.load(Ordering::Acquire),
            error: self.shared.error.lock().ok().and_then(|e| e.clone()),
        }
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        self.shared.playing.store(false, Ordering::Release);
        self.commands.take(); // 채널이 닫히면 디코더 스레드가 끝난다.
        if let Some(w) = self.worker.take() {
            let _ = w.join();
        }
    }
}

struct Worker {
    source: Source,
    resampler: Resampler,
    producer: Producer<f32>,
    capacity: usize,
    shared: Arc<Shared>,
    rx: Receiver<Command>,
    /// 리샘플을 마쳤지만 링 버퍼가 차서 아직 못 넣은 샘플.
    backlog: Vec<f32>,
    /// 디코더 출력 (리샘플 전).
    scratch: Vec<f32>,
    denoiser: Option<Box<Denoiser>>,
    /// 노이즈 감소를 거친 출력 (리샘플 전).
    filtered: Vec<f32>,
}

impl Worker {
    fn run(&mut self) {
        // open()이 미리 읽은 첫 패킷.
        let first = std::mem::take(&mut self.scratch);
        if let Err(e) = self.resample(&first) {
            self.shared.set_error(e.to_string());
        }
        loop {
            self.push_backlog();
            let busy = self.backlog.is_empty() && !self.shared.eof.load(Ordering::Acquire);
            // 넣을 것이 있으면 명령만 살짝 보고, 없으면 명령을 기다리며 쉰다.
            let wait = if busy && self.producer.slots() > self.capacity / 4 {
                Duration::ZERO
            } else {
                Duration::from_millis(5)
            };
            match self.rx.recv_timeout(wait) {
                Ok(Command::Seek(ms)) => self.seek(ms),
                Ok(Command::Denoise(denoiser)) => {
                    self.denoiser = denoiser;
                    // 버퍼에 이미 들어간 (필터 전) 소리를 버리고 지금 위치부터 다시 채운다.
                    let here = self.shared.position_ms();
                    self.seek(here);
                }
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => return,
            }
            if busy && self.backlog.is_empty() {
                self.decode_next();
            }
        }
    }

    fn decode_next(&mut self) {
        self.scratch.clear();
        match self.source.read_stereo(&mut self.scratch) {
            Ok(true) => {
                let block = std::mem::take(&mut self.scratch);
                let result = self.resample(&block);
                self.scratch = block;
                if let Err(e) = result {
                    self.fail(e.to_string());
                }
            }
            Ok(false) => {
                if let Some(d) = self.denoiser.as_mut() {
                    self.filtered.clear();
                    d.flush(&mut self.filtered);
                    let tail = std::mem::take(&mut self.filtered);
                    let result = self.resampler.process(&tail, &mut self.backlog);
                    self.filtered = tail;
                    if let Err(e) = result {
                        self.fail(e.to_string());
                    }
                }
                if let Err(e) = self.resampler.flush(&mut self.backlog) {
                    self.fail(e.to_string());
                }
                self.push_backlog();
                self.shared.eof.store(true, Ordering::Release);
            }
            Err(e) => self.fail(e.to_string()),
        }
    }

    /// 디코더 출력 [block]에 (켜져 있으면) 노이즈 감소를 걸어 리샘플하고 [backlog]에 붙인다.
    fn resample(&mut self, block: &[f32]) -> Result<()> {
        match self.denoiser.as_mut() {
            Some(d) => {
                self.filtered.clear();
                d.process(block, &mut self.filtered);
                self.resampler.process(&self.filtered, &mut self.backlog)
            }
            None => self.resampler.process(block, &mut self.backlog),
        }
    }

    fn fail(&mut self, message: String) {
        self.shared.set_error(message);
        self.shared.eof.store(true, Ordering::Release);
    }

    fn push_backlog(&mut self) {
        if self.backlog.is_empty() {
            return;
        }
        let (_, rest) = self.producer.push_partial_slice(&self.backlog);
        let pushed = self.backlog.len() - rest.len();
        self.backlog.drain(..pushed);
    }

    fn seek(&mut self, ms: u64) {
        // 1. 콜백에게 버퍼를 비우라고 알리고 확인을 기다린다 (장치가 멈춰 있으면 오래 기다리지 않는다).
        let generation = self.shared.generation.fetch_add(1, Ordering::AcqRel) + 1;
        let deadline = Instant::now() + Duration::from_millis(300);
        while self.shared.ack_generation.load(Ordering::Acquire) < generation && Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(1));
        }
        // 2. 새 위치에서 다시 시작한다.
        self.backlog.clear();
        self.resampler.reset();
        if let Some(d) = self.denoiser.as_mut() {
            d.reset();
        }
        self.shared.base_ms.store(ms, Ordering::Release);
        self.shared.played_frames.store(0, Ordering::Release);
        match self.source.seek(ms) {
            Ok(()) => {
                self.shared.eof.store(false, Ordering::Release);
                self.shared.finished.store(false, Ordering::Release);
            }
            // 끝을 넘어선 탐색 등: 끝까지 간 것으로 본다.
            Err(_) => self.shared.eof.store(true, Ordering::Release),
        }
    }
}

#[cfg(test)]
mod tests;
