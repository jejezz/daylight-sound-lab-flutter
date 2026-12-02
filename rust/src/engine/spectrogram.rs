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
    let window: Vec<f32> = (0..n)
        .map(|i| 0.5 - 0.5 * (2.0 * std::f32::consts::PI * i as f32 / n as f32).cos())
        .collect();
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
