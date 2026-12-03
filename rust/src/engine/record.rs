//! 녹음: cpal 입력 콜백 → rtrb 링 버퍼(2초) → 쓰기 스레드 → 24비트 WAV.
//!
//! 콜백은 링 버퍼와 원자 변수만 만진다 (할당·락 없음). 장치 채널은 앞 두 개만 쓰고(모노 장치는 모노로 쓴다),
//! 스테레오 인터리브로 버퍼에 넣는다. 쓰기 스레드가 cpal 스트림을 들고 있다 (스트림은 스레드를 옮길 수 없는 플랫폼이 있다).
//! `<목적지>.partial`에 쓰고 멈추면 이름을 바꾼다. 쓰다가 실패하거나 장치가 사라지면 거기까지 쓴 것을 마무리해 남긴다.

use std::fs::File;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, AtomicU64, AtomicU8, Ordering};
use std::sync::mpsc;
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::Duration;

use anyhow::{anyhow, bail, Result};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, SampleFormat, SizedSample, Stream};
use rtrb::{Consumer, Producer, RingBuffer};

use super::export::{partial_path, Sink, WavSink};

/// 녹음 파일의 비트 수 (정수 PCM, TPDF 디더).
pub const BITS: u16 = 24;

/// 링 버퍼 길이(초). 쓰기 스레드는 20 ms마다 비우므로 디스크가 잠깐 멈춰도 넉넉하다.
const BUFFER_SECONDS: u32 = 2;
const DRAIN_EVERY: Duration = Duration::from_millis(20);

const RUNNING: u8 = 0;
const STOP: u8 = 1;
const CANCEL: u8 = 2;

/// 콜백·쓰기 스레드·제어 쪽이 함께 보는 상태.
pub(crate) struct RecShared {
    /// 콜백이 받은 프레임 수 (버린 것 포함 — 경과 시간).
    pub captured: AtomicU64,
    /// 버퍼가 차서 버린 프레임 수.
    pub dropped: AtomicU64,
    /// 마지막으로 읽은 뒤 가장 큰 |샘플| (f32 비트; 양수라 정수 비교가 크기 비교와 같다).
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
            state: AtomicU8::new(RUNNING),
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
}

/// 입력 콜백 한 번의 일: [data](장치 채널 [ch_in]개 인터리브)의 앞 두 채널을 스테레오로 버퍼에 넣는다 (모노면 복제).
/// 자리가 모자라면 넣을 수 있는 만큼만 넣고 나머지는 버린 것으로 센다. 할당하지 않는다.
pub(crate) fn push_input<T>(data: &[T], ch_in: usize, producer: &mut Producer<f32>, shared: &RecShared)
where
    T: SizedSample,
    f32: FromSample<T>,
{
    let ch_in = ch_in.max(1);
    let frames = data.len() / ch_in;
    let peak = data.iter().fold(0f32, |m, &x| m.max(<f32 as FromSample<T>>::from_sample_(x).abs()));
    shared.peak_bits.fetch_max(peak.to_bits(), Ordering::Relaxed);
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

/// 녹음 결과.
#[derive(Debug, Clone, PartialEq)]
pub struct Recorded {
    pub frames: u64,
    pub bytes: u64,
    pub sample_rate: u32,
    pub channels: u16,
}

/// 진행 중인 녹음 하나. [stop]으로 마치거나 [cancel]로 버린다. 그냥 떨어뜨리면 버린다.
pub struct Recorder {
    shared: Arc<RecShared>,
    worker: Mutex<Option<JoinHandle<Result<Recorded>>>>,
    pub sample_rate: u32,
    pub channels: u16,
}

impl Recorder {
    /// 기본 입력 장치로 [dest]에 녹음을 시작한다. 장치가 없거나 파일을 만들 수 없으면 오류.
    pub fn start(dest: PathBuf) -> Result<Recorder> {
        let shared = Arc::new(RecShared::new());
        let (ready_tx, ready_rx) = mpsc::sync_channel::<std::result::Result<(u32, u16), String>>(1);
        let worker_shared = shared.clone();
        let worker = std::thread::Builder::new().name("sound-lab-recorder".into()).spawn(move || {
            let partial = partial_path(&dest);
            let opened = open(&partial, &worker_shared);
            let (stream, consumer, sink, rate, channels) = match opened {
                Ok(v) => v,
                Err(e) => {
                    let _ = std::fs::remove_file(&partial);
                    let _ = ready_tx.send(Err(format!("{e:#}")));
                    return Err(e);
                }
            };
            let _ = ready_tx.send(Ok((rate, channels)));
            let result = write_until_stopped(stream, consumer, sink, &worker_shared);
            finish(result, &partial, &dest, &worker_shared, rate, channels)
        })?;
        match ready_rx.recv() {
            Ok(Ok((sample_rate, channels))) => {
                Ok(Recorder { shared, worker: Mutex::new(Some(worker)), sample_rate, channels })
            }
            Ok(Err(message)) => {
                let _ = worker.join();
                bail!(message)
            }
            Err(_) => bail!("the recorder stopped before it started"),
        }
    }

    /// 지금까지의 (경과 프레임, 버린 프레임, 마지막으로 읽은 뒤의 피크, 오류). 피크는 읽으면 0으로 돌아간다.
    pub fn status(&self) -> (u64, u64, f32, Option<String>) {
        (
            self.shared.captured.load(Ordering::Relaxed),
            self.shared.dropped.load(Ordering::Relaxed),
            f32::from_bits(self.shared.peak_bits.swap(0, Ordering::Relaxed)),
            self.shared.error(),
        )
    }

    /// 녹음을 마치고 파일을 남긴다. 쓰다가 오류가 났어도 거기까지 쓴 것이 남는다 (오류는 [status]에 있다).
    pub fn stop(&self) -> Result<Recorded> {
        self.end(STOP).ok_or_else(|| anyhow!("the recording has already ended"))?
    }

    /// 녹음을 버린다 (파일을 남기지 않는다).
    pub fn cancel(&self) {
        let _ = self.end(CANCEL);
    }

    fn end(&self, how: u8) -> Option<Result<Recorded>> {
        let _ = self.shared.state.compare_exchange(RUNNING, how, Ordering::AcqRel, Ordering::Acquire);
        let handle = self.worker.lock().ok()?.take()?;
        Some(handle.join().unwrap_or_else(|_| Err(anyhow!("the recorder crashed"))))
    }
}

impl Drop for Recorder {
    fn drop(&mut self) {
        self.cancel();
    }
}

type Opened = (Stream, Consumer<f32>, Box<WavSink>, u32, u16);

/// 장치를 열고 파일을 만든 뒤 스트림을 시작한다 (파일을 먼저 만들어 실패하면 장치를 건드리지 않는다).
fn open(partial: &Path, shared: &Arc<RecShared>) -> Result<Opened> {
    let host = cpal::default_host();
    let device = host.default_input_device().ok_or_else(|| anyhow!("no audio input device"))?;
    let config = device.default_input_config().map_err(|e| anyhow!("input device: {e}"))?;
    let rate = config.sample_rate();
    let ch_in = config.channels() as usize;
    let channels: u16 = if ch_in == 1 { 1 } else { 2 };
    let file = File::create(partial).map_err(|e| anyhow!("cannot create {}: {e}", partial.display()))?;
    let sink = Box::new(WavSink::new(file, BITS, channels, rate)?);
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
    Ok((stream, consumer, sink, rate, channels))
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

/// 멈추라고 할 때까지(또는 장치 오류까지) 버퍼를 비워 쓴다. 멈추면 스트림을 먼저 닫고 남은 것까지 쓴다.
/// 돌려주는 값은 싱크와, 쓰다 난 오류(있으면).
pub(crate) fn write_until_stopped(
    stream: impl Sized,
    mut consumer: Consumer<f32>,
    mut sink: Box<dyn Sink>,
    shared: &RecShared,
) -> (Box<dyn Sink>, Option<anyhow::Error>) {
    let mut stream = Some(stream);
    let mut buf = Vec::new();
    loop {
        let ending = shared.state.load(Ordering::Acquire) != RUNNING || shared.error().is_some();
        if ending {
            drop(stream.take()); // 콜백을 멈춘 뒤 남은 것을 다 쓴다.
        }
        let n = consumer.slots() / 2 * 2;
        if n > 0 {
            if let Ok(chunk) = consumer.read_chunk(n) {
                let (a, b) = chunk.as_slices();
                buf.clear();
                buf.extend_from_slice(a);
                buf.extend_from_slice(b);
                chunk.commit_all();
                if shared.state.load(Ordering::Acquire) != CANCEL {
                    if let Err(e) = sink.write(&buf) {
                        drop(stream.take());
                        return (sink, Some(e));
                    }
                }
            }
        }
        if ending && consumer.slots() < 2 {
            return (sink, None);
        }
        if !ending {
            std::thread::sleep(DRAIN_EVERY);
        }
    }
}

/// 버리라고 했으면 지우고, 아니면 머리말을 마무리하고 이름을 바꾼다.
fn finish(
    (sink, write_error): (Box<dyn Sink>, Option<anyhow::Error>),
    partial: &Path,
    dest: &Path,
    shared: &RecShared,
    sample_rate: u32,
    channels: u16,
) -> Result<Recorded> {
    if shared.state.load(Ordering::Acquire) == CANCEL {
        drop(sink);
        let _ = std::fs::remove_file(partial);
        bail!("the recording was discarded");
    }
    if let Some(e) = write_error {
        shared.set_error(format!("{e:#}"));
    }
    let (frames, bytes) = match sink.finish() {
        Ok(v) => v,
        Err(e) => {
            let _ = std::fs::remove_file(partial);
            return Err(e);
        }
    };
    std::fs::rename(partial, dest).map_err(|e| anyhow!("cannot save {}: {e}", dest.display()))?;
    Ok(Recorded { frames, bytes, sample_rate, channels })
}

/// 테스트용: 장치 없이 쓰기 스레드를 돌린다. [feed]가 콜백처럼 버퍼에 넣고, 끝나면 멈추고 마무리한다.
#[cfg(test)]
pub(crate) fn record_without_device(
    dest: &Path,
    sample_rate: u32,
    channels: u16,
    feed: impl FnOnce(&mut Producer<f32>, &RecShared) + Send + 'static,
) -> Result<(Recorded, Arc<RecShared>)> {
    let shared = Arc::new(RecShared::new());
    let partial = partial_path(dest);
    let sink: Box<dyn Sink> = Box::new(WavSink::new(File::create(&partial)?, BITS, channels, sample_rate)?);
    let (mut producer, consumer) = RingBuffer::<f32>::new((sample_rate * BUFFER_SECONDS) as usize * 2);
    let feeder_shared = shared.clone();
    let feeder = std::thread::spawn(move || {
        feed(&mut producer, &feeder_shared);
        feeder_shared.state.store(STOP, Ordering::Release);
        producer
    });
    let result = write_until_stopped((), consumer, sink, &shared);
    let _producer = feeder.join().map_err(|_| anyhow!("feeder panicked"))?;
    let recorded = finish(result, &partial, dest, &shared, sample_rate, channels)?;
    Ok((recorded, shared))
}
