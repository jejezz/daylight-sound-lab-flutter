//! 재생 엔진: 디코더 스레드(symphonia → 스테레오 → (노이즈 감소) → (속도, `stretch.rs`) → rubato) → rtrb 링 버퍼 → cpal 출력 콜백.
//!
//! 콜백은 링 버퍼와 원자 변수만 만진다 (할당·락·Dart 호출 없음). 탐색은 세대 번호를 올려 콜백이
//! 버퍼를 비우고 확인하게 한 뒤 디코더가 새 위치에서 다시 채운다.

pub mod ai_denoise;
pub mod denoise;
pub mod export;
pub mod filters;
pub mod hum;
mod live;
pub mod loudness;
mod output;
pub mod record;
mod resample;
mod source;
pub mod silence;
pub mod stats;
pub mod stretch;
pub mod spectrogram;
pub mod spectrum;
pub mod timeline;
pub mod waveform;
pub mod zero_cross;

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
use filters::{Chain, Stage};
use live::LiveControl;
use resample::Resampler;
use source::Source;
use stretch::Stretcher;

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
    /// 구간 반복: 디코더가 첫 번째 되감기를 버퍼에 넣은 지점, 곧 콜백이 [played_frames]로 거기까지 내보내면 위치는
    /// 구간 시작으로 돌아간다 (`u64::MAX`면 되감기 없음). 그 뒤는 [loop_out_len] 프레임마다 되풀이된다.
    pub loop_wrap_at: AtomicU64,
    pub loop_start_ms: AtomicU64,
    pub loop_out_len: AtomicU64,
    /// 재생 속도 (f64 비트). 출력 프레임 하나가 파일 프레임 몇 개인지 — 디코더가 탐색하며 [played_frames]와 함께 바꾼다.
    pub speed_bits: AtomicU64,
}

impl Shared {
    fn position_ms(&self) -> u64 {
        let rate = self.out_rate.max(1) as f64;
        let speed = f64::from_bits(self.speed_bits.load(Ordering::Acquire));
        let ms = |frames: u64| (frames as f64 * speed * 1000.0 / rate) as u64;
        let played = self.played_frames.load(Ordering::Relaxed);
        let wrap = self.loop_wrap_at.load(Ordering::Acquire);
        if played >= wrap {
            // 구간을 한 바퀴 이상 돌았다: 구간 안에서의 위치.
            let len = self.loop_out_len.load(Ordering::Acquire).max(1);
            return self.loop_start_ms.load(Ordering::Acquire) + ms((played - wrap) % len);
        }
        self.base_ms.load(Ordering::Acquire) + ms(played)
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
    /// 소스 프레임 `[시작, 끝)`을 끊김 없이 되풀이한다(`Some`) / 끈다(`None`).
    Loop(Option<(u64, u64)>),
    /// 재생 속도 (1이면 늘이기를 끈다).
    Speed(f64),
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
    /// 출력 콜백에 거는 필터 미리듣기 (`live.rs`).
    live: Mutex<LiveControl>,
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
            loop_wrap_at: AtomicU64::new(u64::MAX),
            loop_start_ms: AtomicU64::new(0),
            loop_out_len: AtomicU64::new(1),
            speed_bits: AtomicU64::new(1.0f64.to_bits()),
        });

        let capacity = ((out_rate as f32 * BUFFER_SECONDS) as usize).max(4096) * 2;
        let (producer, consumer) = RingBuffer::<f32>::new(capacity);
        let resampler = Resampler::new(info.sample_rate, out_rate)?;
        let (live_control, live_filters) = live::live(out_rate);
        let stream = output::start(&device, config, consumer, shared.clone(), live_filters)?;

        // 첫 패킷을 미리 읽어 깨진 파일은 여기서 실패하게 한다.
        let mut first = Vec::new();
        if !source.read_stereo(&mut first)? {
            return Err(anyhow!("the file has no audio frames"));
        }

        let info_rate = info.sample_rate;
        let (tx, rx) = mpsc::channel();
        let worker_shared = shared.clone();
        let worker = std::thread::Builder::new()
            .name("sound-lab-decoder".into())
            .spawn(move || {
                let _stream = stream; // 스레드가 끝날 때 장치도 닫힌다.
                let mut w = Worker {
                    in_rate: info_rate,
                    source,
                    resampler,
                    producer,
                    capacity,
                    shared: worker_shared,
                    rx,
                    backlog: Vec::new(),
                    scratch: first,
                    denoiser: None,
                    filtered: Vec::new(),
                    looping: None,
                    stretcher: None,
                    stretched: Vec::new(),
                    src_pos: 0,
                    emitted: 0,
                    wrap_recorded: false,
                };
                w.run();
            })?;

        Ok(Player { shared, commands: Some(tx), worker: Some(worker), info, live: Mutex::new(live_control) })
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
        let denoiser = Denoiser::new(noise_power, strength, self.info.sample_rate).map(Box::new);
        if let Some(tx) = &self.commands {
            let _ = tx.send(Command::Denoise(denoiser));
        }
    }

    /// 재생에 필터를 미리듣기로 건다 (출력 콜백에서, 버퍼를 다시 채우지 않고 20 ms 동안 섞어 바꾼다).
    /// [stages]가 비면 끈다. 값이 범위를 벗어나면 오류이고 지금 필터는 그대로다.
    pub fn set_filters(&self, stages: &[Stage]) -> Result<()> {
        let chain = if stages.is_empty() { None } else { Some(Chain::new(self.shared.out_rate, stages)?) };
        let mut live = self.live.lock().map_err(|_| anyhow!("filter control is poisoned"))?;
        if !live.send(chain) {
            return Err(anyhow!("the audio output is not taking filter changes"));
        }
        Ok(())
    }

    /// [start_sec]..[end_sec] 구간을 끊김 없이 되풀이한다. 디코더가 구간 끝에서 바로 시작으로 탐색하므로 링 버퍼가 비지
    /// 않는 한 소리가 끊기지 않는다. 너무 짧거나(10 ms 미만) 뒤집힌 구간은 끄는 것과 같다.
    /// 켜거나 구간을 바꿀 때는 지금 위치(구간 밖이면 시작)부터 버퍼를 다시 채운다.
    /// 시간은 가장 가까운 프레임으로 반올림한다 (0점 교차에 맞춘 끝이 프레임 그대로 지켜지게 초로 받는다).
    pub fn set_loop(&self, start_sec: f64, end_sec: f64) {
        let rate = self.info.sample_rate as u64;
        let frame = |sec: f64| (sec.max(0.0) * rate as f64).round() as u64;
        let (s, e) = (frame(start_sec), frame(end_sec));
        let range = (e > s + rate / 100).then_some((s, e));
        if let Some(tx) = &self.commands {
            let _ = tx.send(Command::Loop(range));
        }
    }

    /// 재생 속도를 바꾼다 (음높이는 그대로, [stretch::MIN_SPEED]..[stretch::MAX_SPEED]). 버퍼를 지금 위치부터 다시 채우므로
    /// 잠깐 끊긴다.
    pub fn set_speed(&self, speed: f64) {
        if let Some(tx) = &self.commands {
            let _ = tx.send(Command::Speed(speed.clamp(stretch::MIN_SPEED, stretch::MAX_SPEED)));
        }
    }

    pub fn clear_loop(&self) {
        if let Some(tx) = &self.commands {
            let _ = tx.send(Command::Loop(None));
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
    /// 파일의 샘플레이트 (소스 프레임 ↔ ms).
    in_rate: u32,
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
    /// 되풀이할 소스 프레임 구간.
    looping: Option<(u64, u64)>,
    /// 재생 속도 (1이 아니면 노이즈 감소 뒤, 리샘플 앞에서 늘이거나 줄인다).
    stretcher: Option<Stretcher>,
    stretched: Vec<f32>,
    /// 디코더가 다음에 내놓을 소스 프레임 번호.
    src_pos: u64,
    /// 마지막 탐색 뒤 버퍼(링+backlog)에 넣은 출력 프레임 수.
    emitted: u64,
    /// 이번 탐색 뒤 첫 되감기를 [Shared]에 적었다.
    wrap_recorded: bool,
}

impl Worker {
    fn run(&mut self) {
        // open()이 미리 읽은 첫 패킷.
        let first = std::mem::take(&mut self.scratch);
        self.src_pos = (first.len() / 2) as u64;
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
                Ok(Command::Loop(range)) => self.set_loop(range),
                Ok(Command::Speed(speed)) => {
                    let here = self.shared.position_ms();
                    self.stretcher = ((speed - 1.0).abs() > 1e-6).then(|| Stretcher::new(self.in_rate, speed));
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
                let mut block = std::mem::take(&mut self.scratch);
                // 구간 끝을 넘는 부분은 자르고, 끝에 닿으면 이 덩어리 뒤에 시작으로 되감는다.
                let mut wrap = false;
                if let Some((_, end)) = self.looping {
                    let n = (block.len() / 2) as u64;
                    if self.src_pos + n >= end {
                        block.truncate(end.saturating_sub(self.src_pos) as usize * 2);
                        wrap = true;
                    }
                }
                self.src_pos += (block.len() / 2) as u64;
                let result = self.resample(&block);
                self.scratch = block;
                if let Err(e) = result {
                    self.fail(e.to_string());
                } else if wrap {
                    self.wrap_to_start();
                }
            }
            Ok(false) if self.looping.is_some() => {
                // 구간이 파일 끝까지면 끝에 닿은 것도 한 바퀴다.
                self.wrap_to_start();
            }
            Ok(false) => {
                let mut tail = Vec::new();
                if let Some(d) = self.denoiser.as_mut() {
                    d.flush(&mut tail);
                }
                if let Some(st) = self.stretcher.as_mut() {
                    let mut out = Vec::new();
                    st.process(&tail, &mut out);
                    st.flush(&mut out);
                    tail = out;
                }
                if let Err(e) = self.resampler.process(&tail, &mut self.backlog) {
                    self.fail(e.to_string());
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

    /// 디코더 출력 [block]에 (켜져 있으면) 노이즈 감소와 속도 바꾸기를 걸어 리샘플하고 [backlog]에 붙인다.
    fn resample(&mut self, block: &[f32]) -> Result<()> {
        let before = self.backlog.len();
        let mut data = block;
        if let Some(d) = self.denoiser.as_mut() {
            self.filtered.clear();
            d.process(block, &mut self.filtered);
            data = &self.filtered;
        }
        if let Some(st) = self.stretcher.as_mut() {
            self.stretched.clear();
            st.process(data, &mut self.stretched);
            data = &self.stretched;
        }
        let result = self.resampler.process(data, &mut self.backlog);
        self.emitted += ((self.backlog.len() - before) / 2) as u64;
        result
    }

    /// 구간 끝에 닿았다: 소스를 시작 프레임으로 다시 옮기고, 처음이면 위치 표시가 어디서 되감기는지 적는다.
    /// 링 버퍼·리샘플러·노이즈 감소 상태는 그대로 이어 간다 (그래서 끊기지 않는다).
    fn wrap_to_start(&mut self) {
        let Some((start, end)) = self.looping else { return };
        if !self.wrap_recorded {
            let speed = self.stretcher.as_ref().map_or(1.0, Stretcher::speed);
            let out_len = ((end - start) as f64 * self.shared.out_rate as f64 / self.in_rate.max(1) as f64 / speed) as u64;
            let out_len = out_len.max(1);
            self.shared.loop_start_ms.store(start * 1000 / self.in_rate.max(1) as u64, Ordering::Release);
            self.shared.loop_out_len.store(out_len, Ordering::Release);
            self.shared.loop_wrap_at.store(self.emitted, Ordering::Release);
            self.wrap_recorded = true;
        }
        match self.source.seek_frame(start) {
            Ok(()) => self.src_pos = start,
            Err(e) => self.fail(e.to_string()),
        }
    }

    /// 반복 구간을 바꾼다. 위치 표시의 되감기 기록이 낡으므로 늘 지금 위치(구간 밖이면 시작)에서 다시 채운다.
    fn set_loop(&mut self, range: Option<(u64, u64)>) {
        let here = self.shared.position_ms();
        self.looping = range;
        let target = match range {
            Some((s, e)) => {
                let (s_ms, e_ms) = (s * 1000 / self.in_rate.max(1) as u64, e * 1000 / self.in_rate.max(1) as u64);
                if here >= e_ms { s_ms } else { here }
            }
            None => here,
        };
        self.seek(target);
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
        if let Some(st) = self.stretcher.as_mut() {
            st.reset();
        }
        self.shared.loop_wrap_at.store(u64::MAX, Ordering::Release);
        self.wrap_recorded = false;
        self.emitted = 0;
        self.src_pos = ms * self.in_rate as u64 / 1000;
        self.shared.base_ms.store(ms, Ordering::Release);
        self.shared.played_frames.store(0, Ordering::Release);
        let speed = self.stretcher.as_ref().map_or(1.0, Stretcher::speed);
        self.shared.speed_bits.store(speed.to_bits(), Ordering::Release);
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
