//! WAV 내보내기: 파일(또는 그 일부)을 디코딩해 노이즈 감소를 걸고 PCM·float WAV로 쓴다.
//!
//! 재생과 같은 디코더(`Source`)와 같은 노이즈 감소(`Denoiser`)를 거치므로 들은 소리 그대로 나온다.
//! `<목적지>.partial`에 쓰고 끝나면 이름을 바꾼다 (중간에 실패해도 반쯤 쓴 파일이 남지 않는다).

use std::fs::File;
use std::io::{BufWriter, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use anyhow::{anyhow, bail, Context, Result};
use flacenc::bitsink::ByteSink;
use flacenc::component::BitRepr;
use flacenc::config::Encoder as FlacConfig;
use flacenc::error::Verify;
use flacenc::source::{Context as FlacContext, Fill, FrameBuf};

use super::denoise::Denoiser;
use super::filters::{Chain, Stage};
use super::loudness::{normalize_gain, Fade, Meter, Normalize, Post};
use super::stats::TruePeak;
use super::resample::Resampler;
use super::source::Source;
use super::timeline::{self, Segment, TimelineReader};

/// WAV는 데이터가 4 GiB 미만이어야 한다 (RF64는 쓰지 않는다).
const MAX_DATA_BYTES: u64 = u32::MAX as u64 - 1024;
/// FLAC 블록 크기(프레임 수).
const FLAC_BLOCK: usize = 4096;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Format {
    Wav,
    Flac,
}

pub struct ExportSpec {
    /// 내보낼 첫 프레임과 프레임 수 (None이면 끝까지).
    pub start_frame: u64,
    pub frames: Option<u64>,
    pub format: Format,
    /// WAV: 16, 24 (정수 PCM) 또는 32 (float). FLAC: 16 또는 24.
    pub bits: u16,
    /// 출력 샘플레이트. None이면 원본 그대로.
    pub rate: Option<u32>,
    /// 노이즈 프로파일과 강도. None이면 원본 그대로.
    pub noise: Option<(Vec<f32>, f32)>,
    /// 노이즈 감소 뒤, 리샘플 앞에 거는 필터 (게인·EQ·컴프레서·리미터 등). 비면 안 건다.
    pub filters: Vec<Stage>,
    /// 필터 뒤에 맞추는 음량. 있으면 먼저 한 번 끝까지 처리해 재고(진행률 앞 절반), 그 이득으로 다시 처리해 쓴다.
    pub normalize: Option<Normalize>,
    /// 맨 끝의 페이드 인·아웃 (내보내는 범위 기준).
    pub fade: Fade,
    /// 구간 편집: 원본을 이 목록대로 잘라 붙여 읽는다 (None이면 그대로). 있으면 [start_frame]은 0, [frames]는 None이어야 한다.
    pub timeline: Option<Vec<Segment>>,
}

pub struct ExportDone {
    pub frames: u64,
    pub sample_rate: u32,
    pub channels: u16,
    pub bytes: u64,
    /// 정규화로 건 이득 (dB, 정규화가 없으면 0).
    pub gain_db: f32,
    /// 피크 천장·상한 때문에 목표까지 올리지 못했다.
    pub gain_limited: bool,
}

/// 사용자가 취소했을 때의 오류. 부분 파일은 지워진다.
#[derive(Debug)]
pub struct Cancelled;

impl std::fmt::Display for Cancelled {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("export cancelled")
    }
}

impl std::error::Error for Cancelled {}

/// 내보내기. [progress]에는 0..1 진행률이 (대략 1% 간격으로) 온다. [cancel]이 서면 [Cancelled]로 멈춘다.
pub fn export(
    src: &Path,
    dest: &Path,
    spec: ExportSpec,
    cancel: &AtomicBool,
    progress: &mut dyn FnMut(f32),
) -> Result<ExportDone> {
    match (spec.format, spec.bits) {
        (Format::Wav, 16 | 24 | 32) | (Format::Flac, 16 | 24) => {}
        _ => bail!("unsupported bit depth: {}", spec.bits),
    }
    if spec.timeline.is_some() && (spec.start_frame > 0 || spec.frames.is_some()) {
        bail!("an edited timeline is exported whole");
    }
    if let Some(r) = spec.rate {
        if !(8_000..=384_000).contains(&r) {
            bail!("unsupported sample rate: {r}");
        }
    }
    let partial = partial_path(dest);
    let result = run(src, &partial, &spec, cancel, progress);
    match result {
        Ok(done) => {
            std::fs::rename(&partial, dest).with_context(|| format!("cannot write {}", dest.display()))?;
            Ok(done)
        }
        Err(e) => {
            let _ = std::fs::remove_file(&partial);
            Err(e)
        }
    }
}

pub(crate) fn partial_path(dest: &Path) -> PathBuf {
    let mut name = dest.file_name().map(|n| n.to_os_string()).unwrap_or_default();
    name.push(".partial");
    dest.with_file_name(name)
}

/// 출력 쪽: 스테레오 인터리브 f32를 받아 파일로 쓴다.
pub(crate) trait Sink {
    fn write(&mut self, frames: &[f32]) -> Result<()>;
    /// 마무리하고 (프레임 수, 파일 바이트)를 돌려준다.
    fn finish(self: Box<Self>) -> Result<(u64, u64)>;
}

fn run(
    src: &Path,
    out_path: &Path,
    spec: &ExportSpec,
    cancel: &AtomicBool,
    progress: &mut dyn FnMut(f32),
) -> Result<ExportDone> {
    let mut source = open_at(src, spec)?;
    let info = source.info().clone();
    let in_rate = info.sample_rate;
    let out_rate = spec.rate.unwrap_or(in_rate);
    // 모노는 모노로, 그 밖은 스테레오로 (디코더가 앞의 두 채널만 준다).
    let mono = info.channels == 1;
    let channels: u16 = if mono { 1 } else { 2 };
    let file_frames = info.duration_ms.map(|ms| ms * in_rate as u64 / 1000);
    let total_in = match &spec.timeline {
        Some(t) => timeline::total_frames(t, file_frames),
        None => spec.frames.or_else(|| Some(file_frames?.saturating_sub(spec.start_frame))),
    }
    .filter(|&t| t > 0);

    // 정규화(또는 길이를 모르는데 페이드 아웃)면 먼저 한 번 끝까지 처리해 잰다. 진행률은 앞 절반.
    let measure = spec.normalize.is_some() || (spec.fade.out_sec > 0.0 && total_in.is_none());
    let (mut gain_db, mut gain_limited, mut fade_total) = (0.0, false, total_in);
    if measure {
        let mut meter = Meter::new(in_rate, mono);
        let mut true_peak = TruePeak::new(in_rate);
        let mut pre = Pre::new(spec, in_rate, None)?;
        let mut first = open_at(src, spec)?;
        let mut half = |p: f32| progress(p * 0.5);
        let mut frames = 0u64;
        read_range(&mut first, spec.frames, total_in, cancel, &mut half, |chunk| {
            let out = pre.process(chunk);
            frames += (out.len() / 2) as u64;
            meter.push(out);
            true_peak.push(out);
            Ok(())
        })?;
        let tail = pre.finish();
        frames += (tail.len() / 2) as u64;
        meter.push(&tail);
        true_peak.push(&tail);
        fade_total = Some(frames);
        if let Some(mode) = spec.normalize {
            (gain_db, gain_limited) = normalize_gain(mode, &meter, true_peak.max());
        }
    }
    let post = Post::new(in_rate, gain_db, spec.fade, fade_total);
    let mut pre = Pre::new(spec, in_rate, (!post.is_identity()).then_some(post))?;
    let mut resampler = Resampler::new(in_rate, out_rate)?;
    // 리샘플러의 앞쪽 지연을 잘라 시작이 어긋나지 않게 한다.
    let mut skip = resampler.delay() as u64;

    let file = File::create(out_path).with_context(|| format!("cannot write {}", out_path.display()))?;
    let mut sink: Box<dyn Sink> = match spec.format {
        Format::Wav => Box::new(WavSink::new(file, spec.bits, channels, out_rate)?),
        Format::Flac => Box::new(FlacSink::new(file, spec.bits, channels, out_rate)?),
    };

    let mut stage_b = Vec::new();
    let mut produced: u64 = 0; // 리샘플러가 내놓은 프레임 (지연 포함)
    let mut rest = |p: f32| progress(if measure { 0.5 + p * 0.5 } else { p });
    // 한 덩어리를 노이즈 감소 → 필터 → 정규화·페이드 → 리샘플 → 출력 순으로 흘린다.
    let in_frames = read_range(&mut source, spec.frames, total_in, cancel, &mut rest, |chunk| {
        let processed = pre.process(chunk);
        stage_b.clear();
        resampler.process(processed, &mut stage_b)?;
        drain(&mut stage_b, &mut produced, &mut skip, None, &mut sink)
    })?;

    // 꼬리: 노이즈 감소·필터가 쥐고 있는 프레임을 내보내고, 리샘플러에 무음을 먹여 지연된 끝까지 뽑는다.
    let expected = (in_frames as f64 * out_rate as f64 / in_rate as f64).round() as u64;
    let mut tail = pre.finish();
    let pad = ((resampler.delay() as f64 * in_rate as f64 / out_rate as f64).ceil() as usize + 2048) * 2;
    tail.resize(tail.len() + pad, 0.0);
    stage_b.clear();
    resampler.process(&tail, &mut stage_b)?;
    resampler.flush(&mut stage_b)?;
    drain(&mut stage_b, &mut produced, &mut skip, Some(expected), &mut sink)?;

    let (frames, bytes) = sink.finish()?;
    progress(1.0);
    Ok(ExportDone { frames, sample_rate: out_rate, channels, bytes, gain_db, gain_limited })
}

/// 내보낼 소리를 내놓는 쪽: 파일 그대로이거나 구간 목록대로 잘라 붙인 것.
enum Input {
    Plain(Source),
    Edited(TimelineReader),
}

impl Input {
    fn info(&self) -> &super::SourceInfo {
        match self {
            Input::Plain(s) => &s.info,
            Input::Edited(t) => t.info(),
        }
    }

    fn read_stereo(&mut self, out: &mut Vec<f32>) -> Result<bool> {
        match self {
            Input::Plain(s) => s.read_stereo(out),
            Input::Edited(t) => t.read_stereo(out),
        }
    }
}

/// 파일을 열어 내보낼 첫 프레임으로 옮긴다 (구간 목록이 있으면 그 목록대로 읽는다).
fn open_at(src: &Path, spec: &ExportSpec) -> Result<Input> {
    let mut source = Source::open(src)?;
    if let Some(t) = &spec.timeline {
        return Ok(Input::Edited(TimelineReader::new(source, t.clone())?));
    }
    if spec.start_frame > 0 {
        source.seek_frame(spec.start_frame)?;
    }
    Ok(Input::Plain(source))
}

/// [source]에서 [frames]프레임(None이면 끝까지)을 덩어리로 읽어 [each]에 넘긴다. 읽은 프레임 수를 돌려준다.
/// [total]을 알면 [progress]에 0..1을 1% 간격으로 알린다. [cancel]이 서면 [Cancelled].
fn read_range(
    source: &mut Input,
    frames: Option<u64>,
    total: Option<u64>,
    cancel: &AtomicBool,
    progress: &mut dyn FnMut(f32),
    mut each: impl FnMut(&[f32]) -> Result<()>,
) -> Result<u64> {
    let mut left = frames.unwrap_or(u64::MAX);
    let mut in_frames: u64 = 0;
    let mut last_pct: i32 = -1;
    let mut buf = Vec::new();
    while left > 0 {
        if cancel.load(Ordering::Relaxed) {
            return Err(Cancelled.into());
        }
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let available = (buf.len() / 2) as u64;
        let take = left.min(available) as usize;
        left = left.saturating_sub(available);
        in_frames += take as u64;
        each(&buf[..take * 2])?;
        if let Some(t) = total {
            let pct = ((in_frames.min(t) * 100) / t) as i32;
            if pct != last_pct {
                last_pct = pct;
                progress(pct as f32 / 100.0);
            }
        }
    }
    if cancel.load(Ordering::Relaxed) {
        return Err(Cancelled.into());
    }
    Ok(in_frames)
}

/// 리샘플 앞 단계: 노이즈 감소 → 필터 체인 → (정규화 이득·페이드). 체인의 지연(리미터의 미리 보기)은 앞을 잘라 길이를 맞춘다.
struct Pre {
    denoiser: Option<Denoiser>,
    chain: Option<Chain>,
    post: Option<Post>,
    /// 아직 잘라 내지 못한 체인 지연 프레임.
    skip: usize,
    out: Vec<f32>,
}

impl Pre {
    fn new(spec: &ExportSpec, rate: u32, post: Option<Post>) -> Result<Self> {
        let denoiser = match &spec.noise {
            Some((power, strength)) => Some(
                Denoiser::new(power.clone(), *strength, rate).context("the noise profile does not fit the denoiser")?,
            ),
            None => None,
        };
        let chain = if spec.filters.is_empty() { None } else { Some(Chain::new(rate, &spec.filters)?) };
        let skip = chain.as_ref().map_or(0, |c| c.latency());
        Ok(Self { denoiser, chain, post, skip, out: Vec::new() })
    }

    fn process(&mut self, chunk: &[f32]) -> &[f32] {
        self.out.clear();
        match self.denoiser.as_mut() {
            Some(d) => d.process(chunk, &mut self.out),
            None => self.out.extend_from_slice(chunk),
        }
        if let Some(c) = self.chain.as_mut() {
            c.process(&mut self.out);
            let cut = self.skip.min(self.out.len() / 2);
            self.skip -= cut;
            self.out.drain(..cut * 2);
        }
        if let Some(p) = self.post.as_mut() {
            p.process(&mut self.out);
        }
        &self.out
    }

    /// 끝: 쥐고 있던 프레임과 (체인 지연만큼 무음을 먹여) 지연된 끝까지 내보낸다.
    fn finish(&mut self) -> Vec<f32> {
        let mut tail = Vec::new();
        if let Some(d) = self.denoiser.as_mut() {
            d.flush(&mut tail);
        }
        if let Some(c) = self.chain.as_mut() {
            c.process(&mut tail);
            let mut zeros = vec![0.0; c.latency() * 2];
            c.process(&mut zeros);
            tail.extend(zeros);
            let cut = self.skip.min(tail.len() / 2);
            self.skip -= cut;
            tail.drain(..cut * 2);
        }
        if let Some(p) = self.post.as_mut() {
            p.process(&mut tail);
        }
        tail
    }
}

/// [frames]에서 앞쪽 지연([skip])을 떼고 (끝에서는 [expected]까지만) 출력으로 보낸다.
fn drain(
    frames: &mut Vec<f32>,
    produced: &mut u64,
    skip: &mut u64,
    expected: Option<u64>,
    sink: &mut Box<dyn Sink>,
) -> Result<()> {
    let mut data: &[f32] = frames;
    if *skip > 0 {
        let cut = (*skip).min((data.len() / 2) as u64);
        *skip -= cut;
        data = &data[cut as usize * 2..];
    }
    let mut n = data.len() / 2;
    if let Some(exp) = expected {
        // 이미 내보낸 만큼(= produced)을 빼고 남은 만큼만 쓴다.
        n = n.min(exp.saturating_sub(*produced) as usize);
    }
    *produced += n as u64;
    sink.write(&data[..n * 2])?;
    frames.clear();
    Ok(())
}

pub(crate) struct WavSink {
    w: BufWriter<File>,
    q: Quantizer,
    channels: u16,
    rate: u32,
    header_len: u64,
    written: u64,
    out: Vec<u8>,
}

impl WavSink {
    pub(crate) fn new(file: File, bits: u16, channels: u16, rate: u32) -> Result<Self> {
        let mut w = BufWriter::new(file);
        let header_len = write_header(&mut w, bits, channels, rate, 0)?;
        Ok(Self { w, q: Quantizer::new(bits), channels, rate, header_len, written: 0, out: Vec::new() })
    }

    /// 지금까지 쓴 것을 디스크에 내리고 머리말을 그 길이로 고쳐 쓴다: 쓰는 중에도 파일을 온전한 WAV로 열 수 있다.
    /// 이어서 쓰면 머리말은 다시 짧아지므로(뒤는 안 읽힌다) 마칠 때 [finish]가 다시 쓴다.
    pub(crate) fn checkpoint(&mut self) -> Result<()> {
        self.w.seek(SeekFrom::Start(0))?;
        write_header(&mut self.w, self.q.bits, self.channels, self.rate, self.written)?;
        self.w.seek(SeekFrom::End(0))?;
        self.w.flush()?;
        Ok(())
    }
}

impl Sink for WavSink {
    fn write(&mut self, frames: &[f32]) -> Result<()> {
        self.out.clear();
        let step = if self.channels == 1 { 2 } else { 1 };
        for (i, &x) in frames.iter().enumerate() {
            if step == 2 && i % 2 == 1 {
                continue;
            }
            self.q.push_le(x, &mut self.out);
        }
        self.written += (frames.len() / 2) as u64;
        if self.written * self.channels as u64 * (self.q.bits / 8) as u64 > MAX_DATA_BYTES {
            bail!("the result is too large for a WAV file (4 GB)");
        }
        self.w.write_all(&self.out)?;
        Ok(())
    }

    fn finish(mut self: Box<Self>) -> Result<(u64, u64)> {
        let data_bytes = self.written * self.channels as u64 * (self.q.bits / 8) as u64;
        // 크기를 알았으니 머리말을 다시 쓴다.
        self.w.seek(SeekFrom::Start(0))?;
        write_header(&mut self.w, self.q.bits, self.channels, self.rate, self.written)?;
        self.w.flush()?;
        Ok((self.written, self.header_len + data_bytes))
    }
}

struct FlacSink {
    file: File,
    q: Quantizer,
    channels: usize,
    config: flacenc::error::Verified<FlacConfig>,
    stream: flacenc::component::Stream,
    fc: (FrameBuf, FlacContext),
    pending: Vec<i32>,
    total: u64,
}

impl FlacSink {
    fn new(file: File, bits: u16, channels: u16, rate: u32) -> Result<Self> {
        let config = FlacConfig::default().into_verified().map_err(|e| anyhow!("flac config: {e:?}"))?;
        let mut stream = flacenc::component::Stream::new(rate as usize, channels as usize, bits as usize)
            .map_err(|e| anyhow!("flac stream: {e:?}"))?;
        stream
            .stream_info_mut()
            .set_block_sizes(FLAC_BLOCK, FLAC_BLOCK)
            .map_err(|e| anyhow!("flac block size: {e:?}"))?;
        let fc = (
            FrameBuf::with_size(channels as usize, FLAC_BLOCK).map_err(|e| anyhow!("flac buffer: {e:?}"))?,
            FlacContext::new(bits as usize, channels as usize),
        );
        Ok(Self {
            file,
            q: Quantizer::new(bits),
            channels: channels as usize,
            config,
            stream,
            fc,
            pending: Vec::with_capacity(FLAC_BLOCK * channels as usize * 2),
            total: 0,
        })
    }

    /// [pending]에서 [frames]프레임을 한 FLAC 프레임으로 인코딩한다.
    fn encode_block(&mut self, frames: usize) -> Result<()> {
        let n = frames * self.channels;
        self.fc.fill_interleaved(&self.pending[..n]).map_err(|e| anyhow!("flac input: {e:?}"))?;
        let number = self.fc.1.current_frame_number().ok_or_else(|| anyhow!("flac frame number"))?;
        let frame = flacenc::encode_fixed_size_frame(&self.config, &self.fc.0, number, self.stream.stream_info())
            .map_err(|e| anyhow!("flac encode: {e:?}"))?;
        self.stream.add_frame(frame);
        self.pending.drain(..n);
        self.total += frames as u64;
        Ok(())
    }
}

impl Sink for FlacSink {
    fn write(&mut self, frames: &[f32]) -> Result<()> {
        let step = if self.channels == 1 { 2 } else { 1 };
        for (i, &x) in frames.iter().enumerate() {
            if step == 2 && i % 2 == 1 {
                continue;
            }
            let v = self.q.quantize(x);
            self.pending.push(v);
        }
        while self.pending.len() >= FLAC_BLOCK * self.channels {
            self.encode_block(FLAC_BLOCK)?;
        }
        Ok(())
    }

    fn finish(mut self: Box<Self>) -> Result<(u64, u64)> {
        let rest = self.pending.len() / self.channels;
        if rest > 0 {
            self.encode_block(rest)?;
        }
        let md5 = self.fc.1.md5_digest();
        let total = self.total;
        // 마지막 블록이 짧아도 최소 블록 크기는 고정 크기 그대로 둔다 (add_frame이 줄여 놓으면 디코더가 가변 스트림으로 본다).
        let block = if total >= FLAC_BLOCK as u64 { FLAC_BLOCK } else { (total as usize).max(16) };
        self.stream
            .stream_info_mut()
            .set_block_sizes(block, block)
            .map_err(|e| anyhow!("flac block size: {e:?}"))?;
        self.stream.stream_info_mut().set_md5_digest(&md5);
        self.stream.stream_info_mut().set_total_samples(total as usize);
        let mut sink = ByteSink::new();
        self.stream.write(&mut sink).map_err(|e| anyhow!("flac write: {e:?}"))?;
        let bytes = sink.as_slice();
        self.file.write_all(bytes)?;
        self.file.flush()?;
        Ok((total, bytes.len() as u64))
    }
}

/// 머리말을 쓰고 그 길이를 돌려준다. [frames]를 모를 때는 0으로 두고 나중에 다시 쓴다 (길이는 같다).
fn write_header(w: &mut impl Write, bits: u16, channels: u16, rate: u32, frames: u64) -> Result<u64> {
    let float = bits == 32;
    let block = channels * bits / 8;
    let data = (frames * block as u64).min(u32::MAX as u64) as u32;
    // float은 fmt를 18바이트로 쓰고 fact 조각을 붙인다 (WAVE_FORMAT_IEEE_FLOAT 규약).
    let fmt_len: u32 = if float { 18 } else { 16 };
    let extra: u32 = if float { 12 } else { 0 }; // fact 조각 (머리 8 + 4)
    w.write_all(b"RIFF")?;
    w.write_all(&(4 + (8 + fmt_len) + extra + 8 + data).to_le_bytes())?;
    w.write_all(b"WAVEfmt ")?;
    w.write_all(&fmt_len.to_le_bytes())?;
    w.write_all(&(if float { 3u16 } else { 1u16 }).to_le_bytes())?;
    w.write_all(&channels.to_le_bytes())?;
    w.write_all(&rate.to_le_bytes())?;
    w.write_all(&(rate * block as u32).to_le_bytes())?;
    w.write_all(&block.to_le_bytes())?;
    w.write_all(&bits.to_le_bytes())?;
    if float {
        w.write_all(&0u16.to_le_bytes())?; // cbSize
        w.write_all(b"fact")?;
        w.write_all(&4u32.to_le_bytes())?;
        w.write_all(&(frames.min(u32::MAX as u64) as u32).to_le_bytes())?;
    }
    w.write_all(b"data")?;
    w.write_all(&data.to_le_bytes())?;
    Ok(12 + 8 + fmt_len as u64 + extra as u64 + 8)
}

/// 16비트로 내릴 때 양자화 오차를 흩뜨리는 삼각(TPDF) 디더용 난수.
struct Dither(u32);

impl Dither {
    fn next(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0 as f32 / u32::MAX as f32
    }

    /// -1..1 (삼각 분포), 단위는 최하위 비트 하나.
    fn tpdf(&mut self) -> f32 {
        self.next() - self.next()
    }
}

/// f32 샘플을 목표 비트 수로 내린다. 16비트는 TPDF 디더를 건다.
struct Quantizer {
    bits: u16,
    dither: Dither,
}

impl Quantizer {
    fn new(bits: u16) -> Self {
        Self { bits, dither: Dither(0x9E37_79B9) }
    }

    /// 정수 PCM 값 (32비트 float는 쓰지 않는다).
    fn quantize(&mut self, x: f32) -> i32 {
        match self.bits {
            16 => (x * 32768.0 + self.dither.tpdf()).round().clamp(-32768.0, 32767.0) as i32,
            _ => (x * 8_388_608.0).round().clamp(-8_388_608.0, 8_388_607.0) as i32,
        }
    }

    fn push_le(&mut self, x: f32, out: &mut Vec<u8>) {
        match self.bits {
            16 => out.extend_from_slice(&(self.quantize(x) as i16).to_le_bytes()),
            24 => out.extend_from_slice(&self.quantize(x).to_le_bytes()[..3]),
            _ => out.extend_from_slice(&x.to_le_bytes()),
        }
    }
}
