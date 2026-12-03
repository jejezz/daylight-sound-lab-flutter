//! WAV 내보내기: 파일(또는 그 일부)을 디코딩해 노이즈 감소를 걸고 PCM·float WAV로 쓴다.
//!
//! 재생과 같은 디코더(`Source`)와 같은 노이즈 감소(`Denoiser`)를 거치므로 들은 소리 그대로 나온다.
//! `<목적지>.partial`에 쓰고 끝나면 이름을 바꾼다 (중간에 실패해도 반쯤 쓴 파일이 남지 않는다).

use std::fs::File;
use std::io::{BufWriter, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

use anyhow::{bail, Context, Result};

use super::denoise::Denoiser;
use super::source::Source;

/// WAV는 데이터가 4 GiB 미만이어야 한다 (RF64는 쓰지 않는다).
const MAX_DATA_BYTES: u64 = u32::MAX as u64 - 1024;

pub struct ExportSpec {
    /// 내보낼 첫 프레임과 프레임 수 (None이면 끝까지).
    pub start_frame: u64,
    pub frames: Option<u64>,
    /// 16, 24 (정수 PCM) 또는 32 (float).
    pub bits: u16,
    /// 노이즈 프로파일과 강도. None이면 원본 그대로.
    pub noise: Option<(Vec<f32>, f32)>,
}

pub struct ExportDone {
    pub frames: u64,
    pub sample_rate: u32,
    pub channels: u16,
    pub bytes: u64,
}

pub fn export_wav(src: &Path, dest: &Path, spec: ExportSpec) -> Result<ExportDone> {
    if !matches!(spec.bits, 16 | 24 | 32) {
        bail!("unsupported bit depth: {}", spec.bits);
    }
    let partial = partial_path(dest);
    let result = write_wav(src, &partial, &spec);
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

fn partial_path(dest: &Path) -> PathBuf {
    let mut name = dest.file_name().map(|n| n.to_os_string()).unwrap_or_default();
    name.push(".partial");
    dest.with_file_name(name)
}

fn write_wav(src: &Path, out_path: &Path, spec: &ExportSpec) -> Result<ExportDone> {
    let mut source = Source::open(src)?;
    let sample_rate = source.info.sample_rate;
    // 모노는 모노로, 그 밖은 스테레오로 (디코더가 앞의 두 채널만 준다).
    let channels: u16 = if source.info.channels == 1 { 1 } else { 2 };
    if spec.start_frame > 0 {
        source.seek_frame(spec.start_frame)?;
    }
    let mut denoiser = match &spec.noise {
        Some((power, strength)) => Some(
            Denoiser::new(power.clone(), *strength).context("the noise profile does not fit the denoiser")?,
        ),
        None => None,
    };

    let file = File::create(out_path).with_context(|| format!("cannot write {}", out_path.display()))?;
    let mut w = BufWriter::new(file);
    let header_len = write_header(&mut w, spec.bits, channels, sample_rate, 0)?;

    let bytes_per_sample = (spec.bits / 8) as u64;
    let mut writer = SampleWriter { out: Vec::new(), bits: spec.bits, channels, dither: Dither(0x9E37_79B9) };
    let mut left = spec.frames.unwrap_or(u64::MAX);
    let mut written: u64 = 0;
    let mut buf = Vec::new();
    let mut processed = Vec::new();
    let mut emit = |frames: &[f32], w: &mut BufWriter<File>, written: &mut u64| -> Result<()> {
        writer.out.clear();
        writer.encode(frames);
        *written += (frames.len() / 2) as u64;
        if *written * channels as u64 * bytes_per_sample > MAX_DATA_BYTES {
            bail!("the result is too large for a WAV file (4 GB)");
        }
        w.write_all(&writer.out)?;
        Ok(())
    };
    while left > 0 {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let available = (buf.len() / 2) as u64;
        let take = left.min(available) as usize;
        left = left.saturating_sub(available);
        let chunk = &buf[..take * 2];
        match denoiser.as_mut() {
            Some(d) => {
                processed.clear();
                d.process(chunk, &mut processed);
                emit(&processed, &mut w, &mut written)?;
            }
            None => emit(chunk, &mut w, &mut written)?,
        }
    }
    if let Some(d) = denoiser.as_mut() {
        processed.clear();
        d.flush(&mut processed);
        emit(&processed, &mut w, &mut written)?;
    }

    let data_bytes = written * channels as u64 * bytes_per_sample;
    // 크기를 알았으니 머리말을 다시 쓴다.
    w.seek(SeekFrom::Start(0))?;
    write_header(&mut w, spec.bits, channels, sample_rate, written)?;
    w.flush()?;
    Ok(ExportDone { frames: written, sample_rate, channels, bytes: header_len + data_bytes })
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

struct SampleWriter {
    out: Vec<u8>,
    bits: u16,
    channels: u16,
    dither: Dither,
}

impl SampleWriter {
    /// 스테레오 인터리브 [frames]를 샘플 바이트로 바꿔 `out`에 쌓는다 (모노면 왼쪽만).
    fn encode(&mut self, frames: &[f32]) {
        let step = if self.channels == 1 { 2 } else { 1 };
        for (i, &x) in frames.iter().enumerate() {
            if step == 2 && i % 2 == 1 {
                continue;
            }
            match self.bits {
                16 => {
                    let v = (x * 32768.0 + self.dither.tpdf()).round().clamp(-32768.0, 32767.0) as i16;
                    self.out.extend_from_slice(&v.to_le_bytes());
                }
                24 => {
                    let v = (x * 8_388_608.0).round().clamp(-8_388_608.0, 8_388_607.0) as i32;
                    self.out.extend_from_slice(&v.to_le_bytes()[..3]);
                }
                _ => self.out.extend_from_slice(&x.to_le_bytes()),
            }
        }
    }
}
