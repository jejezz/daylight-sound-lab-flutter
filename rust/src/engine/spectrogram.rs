//! 스펙트로그램: 파일 전체를 디코딩해 모노로 섞고, 일정 간격마다 창(Hann)을 씌워 FFT한 크기(dBFS)를 남긴다.
//! 화면은 이 u8 격자를 색으로 바꿔 그린다 (대비는 화면이 정한다 — 작은 소리도 보이게).

use std::path::Path;
use std::sync::Arc;

use anyhow::{bail, Result};
use realfft::{RealFftPlanner, RealToComplex};

use super::source::Source;

/// FFT 창 길이 (프레임). 44.1 kHz에서 약 46 ms, 주파수 칸 약 21.5 Hz.
pub const FFT_SIZE: usize = 2048;
/// 가로 칸 수의 목표. 파일 길이에 맞춰 간격을 잡는다 (너무 짧으면 [MIN_HOP]).
pub const TARGET_COLUMNS: u64 = 1600;
const MIN_HOP: u64 = 256;
/// 길이를 모를 때 쓰는 간격.
const FALLBACK_HOP: u64 = 1024;
/// 0이 되는 값. 255가 0 dBFS (한 칸이 120/255 ≈ 0.47 dB).
pub const FLOOR_DB: f32 = -120.0;

/// FFT 창 함수. 주엽 폭(주파수 분해능)과 옆엽 높이(새는 정도, 작은 소리를 가리는 정도)를 바꾼다.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Window {
    /// 무난한 기본값: 옆엽 −31 dB.
    #[default]
    Hann,
    /// 첫 옆엽이 더 낮다(−43 dB) 대신 멀리서는 덜 떨어진다.
    Hamming,
    /// 4항 Blackman-Harris: 옆엽 −92 dB — 큰 소리 옆의 작은 성분도 보인다. 주엽이 넓다.
    BlackmanHarris,
    /// 창 없음: 주엽이 가장 좁지만 많이 샌다.
    Rectangular,
}

impl Window {
    /// 길이 [n]의 계수 (주기형: FFT 분석용).
    pub fn coefficients(self, n: usize) -> Vec<f32> {
        let tau = 2.0 * std::f64::consts::PI;
        (0..n)
            .map(|i| {
                let x = tau * i as f64 / n as f64;
                (match self {
                    Window::Hann => 0.5 - 0.5 * x.cos(),
                    Window::Hamming => 0.54 - 0.46 * x.cos(),
                    Window::BlackmanHarris => {
                        0.35875 - 0.48829 * x.cos() + 0.14128 * (2.0 * x).cos() - 0.01168 * (3.0 * x).cos()
                    }
                    Window::Rectangular => 1.0,
                }) as f32
            })
            .collect()
    }
}

pub struct Spectrogram {
    pub sample_rate: u32,
    pub fft_size: u32,
    /// 칸 사이의 프레임 수. 칸 i는 프레임 [i*hop, i*hop+fft_size)의 창이다.
    pub hop: u32,
    /// 주파수 칸 수 (= fft_size/2 + 1). 칸 b는 b*sample_rate/fft_size Hz.
    pub bins: u32,
    pub columns: u32,
    /// 칸마다 `bins`개씩, 낮은 주파수부터. 0..=255 ↔ FLOOR_DB..=0 dBFS.
    pub data: Vec<u8>,
}

pub fn compute(path: &Path) -> Result<Spectrogram> {
    let mut source = Source::open(path)?;
    let sample_rate = source.info.sample_rate;
    let hop = match source.info.duration_ms {
        Some(ms) => (ms * sample_rate as u64 / 1000 / TARGET_COLUMNS).max(MIN_HOP),
        None => FALLBACK_HOP,
    };

    let n = FFT_SIZE;
    let bins = n / 2 + 1;
    let fft: Arc<dyn RealToComplex<f32>> = RealFftPlanner::<f32>::new().plan_fft_forward(n);
    let window = Window::Hann.coefficients(n);
    // 진폭 보정: 0 dBFS 사인파가 0 dB로 나오게 (사인파는 양·음 주파수로 나뉘므로 2배).
    let scale = 2.0 / window.iter().sum::<f32>();

    let mut input = fft.make_input_vec();
    let mut output = fft.make_output_vec();
    let mut scratch = fft.make_scratch_vec();

    let mut data: Vec<u8> = Vec::new();
    let mut pending: Vec<f32> = Vec::with_capacity(n * 2);
    let mut skip = 0u64; // 간격이 창보다 길 때 건너뛸 프레임
    let mut columns = 0u32;
    let mut buf = Vec::new();
    loop {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let (frames, _) = buf.as_chunks::<2>();
        for frame in frames {
            if skip > 0 {
                skip -= 1;
                continue;
            }
            pending.push((frame[0] + frame[1]) * 0.5);
            if pending.len() < n {
                continue;
            }
            for ((dst, &s), &w) in input.iter_mut().zip(&pending).zip(&window) {
                *dst = s * w;
            }
            fft.process_with_scratch(&mut input, &mut output, &mut scratch)?;
            data.extend(output.iter().map(|c| {
                let db = 20.0 * (c.norm() * scale).max(1e-12).log10();
                ((db - FLOOR_DB) / -FLOOR_DB * 255.0).round().clamp(0.0, 255.0) as u8
            }));
            columns += 1;
            let step = hop as usize;
            if step >= n {
                pending.clear();
                skip = (step - n) as u64;
            } else {
                pending.drain(..step);
            }
        }
    }
    if columns == 0 {
        bail!("audio too short for a spectrogram");
    }
    Ok(Spectrogram {
        sample_rate,
        fft_size: n as u32,
        hop: hop as u32,
        bins: bins as u32,
        columns,
        data,
    })
}

/// 파일의 일부를 더 촘촘하게 다시 잰 스펙트로그램 (확대해서 볼 때). 주파수는 [first_bin]부터 [bins]칸만 담는다.
pub struct RangeSpectrogram {
    pub sample_rate: u32,
    pub fft_size: u32,
    pub first_bin: u32,
    pub bins: u32,
    pub columns: u32,
    /// 칸 c의 창 가운데는 구간 시작에서 (c+0.5)*frames/columns 프레임이다.
    pub start_frame: u64,
    pub frames: u64,
    /// `columns`개 × `bins`개 (칸 먼저).
    pub data: Vec<u8>,
}

/// [start_frame]부터 [frames] 프레임을 [columns]칸으로 나눠 [fft_size] 창([window])으로 잰다. 창이 파일 밖이면 0으로 채운다.
/// 파일을 끝까지 쥐고 있지 않고 흘려보내므로 긴 구간도 메모리를 거의 쓰지 않는다.
#[allow(clippy::too_many_arguments)]
pub fn compute_range(
    path: &Path,
    start_frame: u64,
    frames: u64,
    columns: usize,
    fft_size: usize,
    window: Window,
    lo_hz: f32,
    hi_hz: f32,
) -> Result<RangeSpectrogram> {
    if columns == 0 || frames == 0 || !fft_size.is_power_of_two() || fft_size < 64 {
        bail!("invalid spectrogram range");
    }
    let mut source = Source::open(path)?;
    let sample_rate = source.info.sample_rate;
    let n = fft_size;
    let all_bins = n / 2 + 1;
    let bin_of = |hz: f32| hz.max(0.0) * n as f32 / sample_rate as f32;
    let first = (bin_of(lo_hz).floor() as usize).min(all_bins - 1);
    let last = (bin_of(hi_hz).ceil() as usize).clamp(first, all_bins - 1);
    let bins = last - first + 1;

    let fft: Arc<dyn RealToComplex<f32>> = RealFftPlanner::<f32>::new().plan_fft_forward(n);
    let window = window.coefficients(n);
    let scale = 2.0 / window.iter().sum::<f32>();
    let mut input = fft.make_input_vec();
    let mut output = fft.make_output_vec();
    let mut scratch = fft.make_scratch_vec();

    // 칸 c의 창이 시작하는 프레임 (음수면 파일 앞의 0).
    let step = frames as f64 / columns as f64;
    let window_start = |c: usize| -> i64 { start_frame as i64 + ((c as f64 + 0.5) * step) as i64 - (n / 2) as i64 };

    let mut data: Vec<u8> = Vec::with_capacity(columns * bins);
    let mut next = 0usize;
    let mut base = window_start(0).max(0); // pending[0]의 프레임 번호
    if base > 0 {
        source.seek_frame(base as u64)?;
    }
    let mut pending: Vec<f32> = Vec::new();
    let mut eof = false;
    let mut buf = Vec::new();
    loop {
        // 읽은 만큼으로 잴 수 있는 칸을 모두 잰다 (끝이면 모자란 곳은 0).
        while next < columns {
            let ws = window_start(next);
            if !eof && base + (pending.len() as i64) < ws + n as i64 {
                break;
            }
            for (i, (dst, &w)) in input.iter_mut().zip(&window).enumerate() {
                let idx = ws + i as i64 - base;
                let v = if idx >= 0 && (idx as usize) < pending.len() { pending[idx as usize] } else { 0.0 };
                *dst = v * w;
            }
            fft.process_with_scratch(&mut input, &mut output, &mut scratch)?;
            data.extend(output[first..=last].iter().map(|c| {
                let db = 20.0 * (c.norm() * scale).max(1e-12).log10();
                ((db - FLOOR_DB) / -FLOOR_DB * 255.0).round().clamp(0.0, 255.0) as u8
            }));
            next += 1;
            if next < columns {
                let drop = (window_start(next) - base).clamp(0, pending.len() as i64) as usize;
                pending.drain(..drop);
                base += drop as i64;
            }
        }
        if next >= columns || eof {
            break;
        }
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            eof = true;
            continue;
        }
        let (pairs, _) = buf.as_chunks::<2>();
        pending.extend(pairs.iter().map(|f| (f[0] + f[1]) * 0.5));
    }
    Ok(RangeSpectrogram {
        sample_rate,
        fft_size: n as u32,
        first_bin: first as u32,
        bins: bins as u32,
        columns: columns as u32,
        start_frame,
        frames,
        data,
    })
}
