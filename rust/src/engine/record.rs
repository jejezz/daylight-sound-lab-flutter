//! 녹음: cpal 입력 콜백 → rtrb 링 버퍼(2초) → 쓰기 스레드 → 24비트 WAV.
//!
//! 입력은 [Recorder::open]으로 먼저 열어 레벨만 잰다(듣기). [Recorder::record]로 파일을 만들면 그때부터 버퍼에 넣어 쓰고,
//! [Recorder::pause]·[Recorder::resume]은 콜백이 넣기를 멈췄다 잇는다 (한 파일 안에서 이어진다). 장치를 다시 열지 않으므로
//! 녹음은 누르는 즉시 시작한다.
//!
//! 콜백은 링 버퍼와 원자 변수만 만진다 (할당·락 없음). 장치 채널은 앞 두 개만 쓰고(모노 장치는 모노로 쓴다),
//! 스테레오 인터리브로 버퍼에 넣는다. 쓰기 스레드가 cpal 스트림을 들고 있다 (스트림은 스레드를 옮길 수 없는 플랫폼이 있다).
//! `<목적지>.partial`에 쓰고 멈추면 이름을 바꾼다. 쓰다가 실패하거나 장치가 사라지면 거기까지 마무리해 남긴다.

use std::fs::File;
use std::path::PathBuf;
use std::str::FromStr;
use std::sync::atomic::{AtomicU32, AtomicU64, AtomicU8, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::Duration;

use anyhow::{anyhow, bail, Result};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{DeviceId, FromSample, SampleFormat, SizedSample, Stream};
use rtrb::{Consumer, Producer, RingBuffer};

use super::export::{partial_path, Sink, WavSink};

/// 녹음 파일의 비트 수 (정수 PCM, TPDF 디더).
pub const BITS: u16 = 24;

/// 링 버퍼 길이(초). 쓰기 스레드는 20 ms마다 비우므로 디스크가 잠깐 멈춰도 넉넉하다.
const BUFFER_SECONDS: u32 = 2;
const DRAIN_EVERY: Duration = Duration::from_millis(20);

/// 듣기만 한다 (레벨만 잰다, 버퍼에 넣지 않는다).
pub const MONITOR: u8 = 0;
/// 녹음 중: 콜백이 버퍼에 넣고 쓰기 스레드가 파일에 쓴다.
pub const RECORDING: u8 = 1;
/// 일시정지: 콜백이 넣지 않는다. 이으면 같은 파일 뒤에 붙는다.
pub const PAUSED: u8 = 2;

/// 콜백·쓰기 스레드·제어 쪽이 함께 보는 상태.
pub(crate) struct RecShared {
    /// 녹음한 프레임 수 (버린 것 포함, 일시정지 동안은 세지 않는다 — 경과 시간).
    pub captured: AtomicU64,
    /// 버퍼가 차서 버린 프레임 수.
    pub dropped: AtomicU64,
    /// 마지막으로 읽은 뒤 가장 큰 |샘플| (f32 비트; 양수라 정수 비교가 크기 비교와 같다). 듣기 중에도 잰다.
    pub peak_bits: AtomicU32,
    pub state: AtomicU8,
    pub error: Mutex<Option<String>>,
}

impl RecShared {
    pub(crate) fn new() -> Self {
        Self {
            captured: AtomicU64::new(0),
            dropped: AtomicU64::new(0),
            peak_bits: AtomicU32::new(0),
            state: AtomicU8::new(MONITOR),
            error: Mutex::new(None),
        }
    }

    fn set_error(&self, message: String) {
        if let Ok(mut e) = self.error.lock() {
            e.get_or_insert(message);
        }
    }

    fn error(&self) -> Option<String> {
        self.error.lock().ok().and_then(|e| e.clone())
    }

    /// 녹음 중 ↔ 일시정지. 다른 상태에서는 아무것도 하지 않는다.
    pub(crate) fn set_paused(&self, paused: bool) {
        let (from, to) = if paused { (RECORDING, PAUSED) } else { (PAUSED, RECORDING) };
        let _ = self.state.compare_exchange(from, to, Ordering::AcqRel, Ordering::Acquire);
    }
}

/// 입력 콜백 한 번의 일: 피크를 재고, 녹음 중이면 [data](장치 채널 [ch_in]개 인터리브)의 앞 두 채널을 스테레오로 버퍼에 넣는다
/// (모노면 복제). 자리가 모자라면 넣을 수 있는 만큼만 넣고 나머지는 버린 것으로 센다. 할당하지 않는다.
pub(crate) fn push_input<T>(data: &[T], ch_in: usize, producer: &mut Producer<f32>, shared: &RecShared)
where
    T: SizedSample,
    f32: FromSample<T>,
{
    let ch_in = ch_in.max(1);
    let frames = data.len() / ch_in;
    let peak = data.iter().fold(0f32, |m, &x| m.max(<f32 as FromSample<T>>::from_sample_(x).abs()));
    shared.peak_bits.fetch_max(peak.to_bits(), Ordering::Relaxed);
    if shared.state.load(Ordering::Acquire) != RECORDING {
        return;
    }
    let take = frames.min(producer.slots() / 2);
    if take > 0 {
        if let Ok(chunk) = producer.write_chunk_uninit(take * 2) {
            chunk.fill_from_iter(data.chunks_exact(ch_in).take(take).flat_map(|f| {
                let l = <f32 as FromSample<T>>::from_sample_(f[0]);
                [l, if ch_in > 1 { <f32 as FromSample<T>>::from_sample_(f[1]) } else { l }]
            }));
        }
    }
    if take < frames {
        shared.dropped.fetch_add((frames - take) as u64, Ordering::Relaxed);
    }
    shared.captured.fetch_add(frames as u64, Ordering::Relaxed);
}

/// 입력 장치 하나.
#[derive(Debug, Clone, PartialEq)]
pub struct InputDevice {
    /// 저장해 두었다가 [Recorder::open]에 넘기는 값 (`"wasapi:…"`처럼 호스트가 붙는다).
    pub id: String,
    pub name: String,
    pub channels: u16,
    pub sample_rate: u32,
    pub is_default: bool,
}

/// 입력 장치 목록 (기본 형식을 읽지 못하는 장치는 뺀다).
pub fn input_devices() -> Result<Vec<InputDevice>> {
    let host = cpal::default_host();
    let default_id = host.default_input_device().and_then(|d| d.id().ok());
    let mut out = Vec::new();
    for d in host.input_devices().map_err(|e| anyhow!("cannot list input devices: {e}"))? {
        let (Ok(id), Ok(config)) = (d.id(), d.default_input_config()) else { continue };
        out.push(InputDevice {
            name: device_name(&d).unwrap_or_else(|| id.to_string()),
            id: id.to_string(),
            channels: config.channels(),
            sample_rate: config.sample_rate(),
            is_default: Some(&id) == default_id.as_ref(),
        });
    }
    Ok(out)
}

fn device_name(d: &cpal::Device) -> Option<String> {
    d.description().ok().map(|x| x.name().to_string())
}

/// 마친 녹음.
#[derive(Debug, Clone, PartialEq)]
pub struct Recorded {
    pub frames: u64,
    pub bytes: u64,
    pub sample_rate: u32,
    pub channels: u16,
}

/// 지금 상태.
#[derive(Debug, Clone, PartialEq)]
pub struct RecStatus {
    pub captured: u64,
    pub dropped: u64,
    /// 마지막으로 읽은 뒤의 피크 (읽으면 0으로 돌아간다).
    pub peak: f32,
    pub error: Option<String>,
    pub state: u8,
}

enum Cmd {
    Record(PathBuf, mpsc::SyncSender<Result<()>>),
    /// 일시정지: 남은 것을 쓰고 머리말을 지금 길이로 고쳐 쓴 뒤 쓰는 중인 파일 경로를 돌려준다.
    Pause(mpsc::SyncSender<Result<PathBuf>>),
    Stop(mpsc::SyncSender<Result<Recorded>>),
}

/// 열린 입력 하나. 처음에는 레벨만 재고, [record]로 녹음을 시작한다. [stop]으로 마치거나 [cancel]로 버린다.
/// 그냥 떨어뜨리면 버린다.
pub struct Recorder {
    shared: Arc<RecShared>,
    commands: Mutex<Option<mpsc::Sender<Cmd>>>,
    worker: Mutex<Option<JoinHandle<()>>>,
    pub sample_rate: u32,
    pub channels: u16,
    pub device_name: String,
    /// 찾는 장치가 없어 기본 장치를 열었다.
    pub fell_back: bool,
}

impl Recorder {
    /// [device](`input_devices`의 id; None이면 기본 장치)의 입력을 연다. 찾지 못하면 기본 장치를 연다([fell_back]).
    /// 입력 장치가 없으면 오류.
    pub fn open(device: Option<&str>) -> Result<Recorder> {
        let shared = Arc::new(RecShared::new());
        let (ready_tx, ready_rx) = mpsc::sync_channel::<std::result::Result<(u32, u16, String, bool), String>>(1);
        let (tx, rx) = mpsc::channel();
        let worker_shared = shared.clone();
        let wanted = device.map(str::to_owned);
        let worker = std::thread::Builder::new().name("sound-lab-recorder".into()).spawn(move || {
            match open_device(wanted.as_deref(), &worker_shared) {
                Ok((stream, consumer, rate, channels, name, fell_back)) => {
                    let _ = ready_tx.send(Ok((rate, channels, name, fell_back)));
                    run(stream, consumer, rx, &worker_shared, rate, channels);
                }
                Err(e) => {
                    let _ = ready_tx.send(Err(format!("{e:#}")));
                }
            }
        })?;
        match ready_rx.recv() {
            Ok(Ok((sample_rate, channels, device_name, fell_back))) => Ok(Recorder {
                shared,
                commands: Mutex::new(Some(tx)),
                worker: Mutex::new(Some(worker)),
                sample_rate,
                channels,
                device_name,
                fell_back,
            }),
            Ok(Err(message)) => {
                let _ = worker.join();
                bail!(message)
            }
            Err(_) => bail!("the recorder stopped before it started"),
        }
    }

    /// [dest]에 녹음을 시작한다 (`<dest>.partial`을 만든다). 이미 녹음 중이거나 파일을 만들 수 없으면 오류.
    pub fn record(&self, dest: PathBuf) -> Result<()> {
        let (tx, rx) = mpsc::sync_channel(1);
        self.send(Cmd::Record(dest, tx))?;
        rx.recv().map_err(|_| anyhow!("the recorder has stopped"))?
    }

    /// 일시정지한다. 그때까지 쓴 것을 머리말까지 마무리해 두므로 돌려준 파일(<dest>.partial)을 바로 열어 들어 볼 수 있다
    /// (이어서 녹음하면 다시 늘어나고, 머리말은 멈출 때 다시 쓴다). 녹음 중이 아니면 오류.
    pub fn pause(&self) -> Result<PathBuf> {
        self.shared.set_paused(true);
        let (tx, rx) = mpsc::sync_channel(1);
        self.send(Cmd::Pause(tx))?;
        rx.recv().map_err(|_| anyhow!("the recorder has stopped"))?
    }

    pub fn resume(&self) {
        self.shared.set_paused(false);
    }

    pub fn status(&self) -> RecStatus {
        RecStatus {
            captured: self.shared.captured.load(Ordering::Relaxed),
            dropped: self.shared.dropped.load(Ordering::Relaxed),
            peak: f32::from_bits(self.shared.peak_bits.swap(0, Ordering::Relaxed)),
            error: self.shared.error(),
            state: self.shared.state.load(Ordering::Acquire),
        }
    }

    /// 녹음을 마치고 파일을 남긴다 (입력도 닫는다). 쓰다가 오류가 났어도 거기까지 쓴 것이 남는다 (오류는 [status]에 있다).
    pub fn stop(&self) -> Result<Recorded> {
        let (tx, rx) = mpsc::sync_channel(1);
        self.send(Cmd::Stop(tx))?;
        let result = rx.recv().map_err(|_| anyhow!("the recorder has stopped"))?;
        self.join();
        result
    }

    /// 녹음하던 것을 버리고 입력을 닫는다 (파일을 남기지 않는다).
    pub fn cancel(&self) {
        if let Ok(mut c) = self.commands.lock() {
            c.take();
        }
        self.join();
    }

    fn send(&self, cmd: Cmd) -> Result<()> {
        let c = self.commands.lock().map_err(|_| anyhow!("the recorder is broken"))?;
        c.as_ref().ok_or_else(|| anyhow!("the recorder has stopped"))?.send(cmd).map_err(|_| anyhow!("the recorder has stopped"))
    }

    fn join(&self) {
        let handle = self.worker.lock().ok().and_then(|mut w| w.take());
        if let Some(h) = handle {
            let _ = h.join();
        }
    }
}

impl Drop for Recorder {
    fn drop(&mut self) {
        self.cancel();
    }
}

type Opened = (Stream, Consumer<f32>, u32, u16, String, bool);

/// 장치를 찾아(없으면 기본 장치) 스트림을 연다.
fn open_device(wanted: Option<&str>, shared: &Arc<RecShared>) -> Result<Opened> {
    let host = cpal::default_host();
    let found = wanted.and_then(|w| DeviceId::from_str(w).ok()).and_then(|id| host.device_by_id(&id));
    let fell_back = wanted.is_some() && found.is_none();
    let device = match found {
        Some(d) => d,
        None => host.default_input_device().ok_or_else(|| anyhow!("no audio input device"))?,
    };
    let config = device.default_input_config().map_err(|e| anyhow!("input device: {e}"))?;
    let rate = config.sample_rate();
    let ch_in = config.channels() as usize;
    let channels: u16 = if ch_in == 1 { 1 } else { 2 };
    let (producer, consumer) = RingBuffer::<f32>::new((rate * BUFFER_SECONDS) as usize * 2);
    let stream = match config.sample_format() {
        SampleFormat::F32 => build::<f32>(&device, &config, ch_in, producer, shared),
        SampleFormat::F64 => build::<f64>(&device, &config, ch_in, producer, shared),
        SampleFormat::I16 => build::<i16>(&device, &config, ch_in, producer, shared),
        SampleFormat::I32 => build::<i32>(&device, &config, ch_in, producer, shared),
        SampleFormat::U16 => build::<u16>(&device, &config, ch_in, producer, shared),
        SampleFormat::I8 => build::<i8>(&device, &config, ch_in, producer, shared),
        SampleFormat::U8 => build::<u8>(&device, &config, ch_in, producer, shared),
        other => Err(anyhow!("unsupported input sample format: {other}")),
    }?;
    stream.play().map_err(|e| anyhow!("cannot start input: {e}"))?;
    let name = device_name(&device).unwrap_or_default();
    Ok((stream, consumer, rate, channels, name, fell_back))
}

fn build<T>(
    device: &cpal::Device,
    config: &cpal::SupportedStreamConfig,
    ch_in: usize,
    mut producer: Producer<f32>,
    shared: &Arc<RecShared>,
) -> Result<Stream>
where
    T: SizedSample,
    f32: FromSample<T>,
{
    let cb_shared = shared.clone();
    let err_shared = shared.clone();
    device
        .build_input_stream::<T, _, _>(
            config.config(),
            move |data: &[T], _| push_input(data, ch_in, &mut producer, &cb_shared),
            move |e| {
                // 잠깐의 넘침·경로 바뀜·실시간 우선순위 거절은 녹음을 멈출 일이 아니다 (WASAPI는 시작할 때 넘침을 알리기도 한다).
                use cpal::ErrorKind::*;
                if !matches!(e.kind(), Xrun | DeviceChanged | RealtimeDenied) {
                    err_shared.set_error(format!("audio input: {e}"));
                }
            },
            None,
        )
        .map_err(|e| anyhow!("cannot open input stream: {e}"))
}

/// 쓰고 있는 파일 하나.
struct Take {
    sink: WavSink,
    partial: PathBuf,
    dest: PathBuf,
}

impl Take {
    fn create(dest: PathBuf, rate: u32, channels: u16) -> Result<Take> {
        let partial = partial_path(&dest);
        let file = File::create(&partial).map_err(|e| anyhow!("cannot create {}: {e}", partial.display()))?;
        Ok(Take { sink: WavSink::new(file, BITS, channels, rate)?, partial, dest })
    }

    /// 머리말을 마무리하고 이름을 바꾼다.
    fn finish(self, rate: u32, channels: u16) -> Result<Recorded> {
        let (frames, bytes) = match Box::new(self.sink).finish() {
            Ok(v) => v,
            Err(e) => {
                let _ = std::fs::remove_file(&self.partial);
                return Err(e);
            }
        };
        std::fs::rename(&self.partial, &self.dest).map_err(|e| anyhow!("cannot save {}: {e}", self.dest.display()))?;
        Ok(Recorded { frames, bytes, sample_rate: rate, channels })
    }

    fn discard(self) {
        drop(self.sink);
        let _ = std::fs::remove_file(&self.partial);
    }
}

/// 버퍼에 있는 것을 모두 꺼내 [take]에 쓴다 (없으면 버린다).
fn drain(consumer: &mut Consumer<f32>, buf: &mut Vec<f32>, take: Option<&mut Take>) -> Result<()> {
    let n = consumer.slots() / 2 * 2;
    if n == 0 {
        return Ok(());
    }
    let Ok(chunk) = consumer.read_chunk(n) else { return Ok(()) };
    let (a, b) = chunk.as_slices();
    buf.clear();
    buf.extend_from_slice(a);
    buf.extend_from_slice(b);
    chunk.commit_all();
    match take {
        Some(t) => t.sink.write(buf),
        None => Ok(()),
    }
}

/// 쓰기 스레드: 명령을 받고 20 ms마다 버퍼를 비운다. 멈추면(Stop) 남은 것까지 쓰고 끝내고, 명령 채널이 닫히면(cancel) 버리고 끝낸다.
fn run(stream: impl Sized, mut consumer: Consumer<f32>, rx: mpsc::Receiver<Cmd>, shared: &RecShared, rate: u32, channels: u16) {
    let mut stream = Some(stream);
    let mut take: Option<Take> = None;
    // 장치가 사라지거나 쓰지 못해 먼저 마무리한 녹음 (Stop이 오면 이것을 돌려준다).
    let mut ended: Option<Result<Recorded>> = None;
    let mut buf = Vec::new();
    loop {
        match rx.recv_timeout(DRAIN_EVERY) {
            Ok(Cmd::Record(dest, reply)) => {
                let r = if take.is_some() || ended.is_some() {
                    Err(anyhow!("already recording"))
                } else if let Some(e) = shared.error() {
                    Err(anyhow!(e))
                } else {
                    Take::create(dest, rate, channels).map(|t| {
                        // 듣기 동안 남은 것은 버리고 새로 센다.
                        let _ = drain(&mut consumer, &mut buf, None);
                        shared.captured.store(0, Ordering::Relaxed);
                        shared.dropped.store(0, Ordering::Relaxed);
                        take = Some(t);
                        shared.state.store(RECORDING, Ordering::Release);
                    })
                };
                let _ = reply.send(r);
            }
            Ok(Cmd::Pause(reply)) => {
                let r = match take.as_mut() {
                    Some(t) if shared.state.load(Ordering::Acquire) == PAUSED => {
                        drain(&mut consumer, &mut buf, Some(t)).and_then(|()| t.sink.checkpoint()).map(|()| t.partial.clone())
                    }
                    Some(_) => Err(anyhow!("not paused")),
                    None => Err(anyhow!("not recording")),
                };
                let _ = reply.send(r);
            }
            Ok(Cmd::Stop(reply)) => {
                shared.state.store(MONITOR, Ordering::Release);
                drop(stream.take()); // 콜백을 멈춘 뒤 남은 것까지 쓴다.
                let r = match (ended.take(), take.take()) {
                    (Some(r), _) => r,
                    (None, Some(mut t)) => match drain(&mut consumer, &mut buf, Some(&mut t)) {
                        Ok(()) => t.finish(rate, channels),
                        Err(e) => {
                            shared.set_error(format!("{e:#}"));
                            t.finish(rate, channels)
                        }
                    },
                    (None, None) => Err(anyhow!("nothing was recorded")),
                };
                let _ = reply.send(r);
                return;
            }
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => {
                shared.state.store(MONITOR, Ordering::Release);
                drop(stream.take());
                if let Some(t) = take.take() {
                    t.discard();
                }
                return;
            }
        }
        let device_lost = shared.error().is_some();
        if device_lost {
            shared.state.store(MONITOR, Ordering::Release);
            drop(stream.take());
        }
        if let Err(e) = drain(&mut consumer, &mut buf, take.as_mut()) {
            shared.set_error(format!("{e:#}"));
            shared.state.store(MONITOR, Ordering::Release);
            drop(stream.take());
        }
        // 장치가 사라졌거나 쓰지 못했다: 거기까지 마무리해 둔다.
        if shared.error().is_some() {
            if let Some(t) = take.take() {
                ended = Some(t.finish(rate, channels));
            }
        }
    }
}

/// 테스트용: 장치 없이 쓰기 스레드를 돌린다. 녹음을 시작한 뒤 [feed]가 콜백처럼 버퍼에 넣고, 끝나면 멈추고 마무리한다.
#[cfg(test)]
pub(crate) fn record_without_device(
    dest: &std::path::Path,
    sample_rate: u32,
    channels: u16,
    feed: impl FnOnce(&mut Producer<f32>, &RecShared, &dyn Fn() -> Result<PathBuf>),
) -> Result<(Recorded, Arc<RecShared>)> {
    let shared = Arc::new(RecShared::new());
    let (mut producer, consumer) = RingBuffer::<f32>::new((sample_rate * BUFFER_SECONDS) as usize * 2);
    let (tx, rx) = mpsc::channel();
    let worker_shared = shared.clone();
    let worker = std::thread::spawn(move || run((), consumer, rx, &worker_shared, sample_rate, channels));
    let (rtx, rrx) = mpsc::sync_channel(1);
    tx.send(Cmd::Record(dest.to_path_buf(), rtx)).map_err(|_| anyhow!("worker gone"))?;
    rrx.recv()??;
    let pause = || -> Result<PathBuf> {
        shared.set_paused(true);
        let (ptx, prx) = mpsc::sync_channel(1);
        tx.send(Cmd::Pause(ptx)).map_err(|_| anyhow!("worker gone"))?;
        prx.recv()?
    };
    feed(&mut producer, &shared, &pause);
    let (stx, srx) = mpsc::sync_channel(1);
    tx.send(Cmd::Stop(stx)).map_err(|_| anyhow!("worker gone"))?;
    let recorded = srx.recv()??;
    worker.join().map_err(|_| anyhow!("worker panicked"))?;
    Ok((recorded, shared))
}
