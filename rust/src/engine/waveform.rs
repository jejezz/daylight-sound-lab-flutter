//! 파형 개요: 파일 전체를 디코딩하며 일정한 프레임 수마다 최솟값·최댓값(피크)을 남긴다.
//! 화면은 이 고운 피크를 픽셀 폭에 맞춰 다시 묶어 그린다 (확대하면 더 고운 단계를 그대로 쓴다).

use std::path::Path;

use anyhow::Result;

use super::source::Source;

/// 피크 하나가 묶는 원본 프레임 수. 44.1 kHz에서 약 5.8 ms, 1시간이면 약 62만 개.
pub const FRAMES_PER_PEAK: u32 = 256;

pub struct Peaks {
    pub sample_rate: u32,
    pub frames_per_peak: u32,
    /// 피크마다 두 채널을 통틀은 최솟값·최댓값 (-1.0..=1.0).
    pub mins: Vec<f32>,
    pub maxs: Vec<f32>,
}

pub fn compute(path: &Path, frames_per_peak: u32) -> Result<Peaks> {
    let mut source = Source::open(path)?;
    let sample_rate = source.info.sample_rate;
    let expected = source
        .info
        .duration_ms
        .map(|ms| (ms * sample_rate as u64 / 1000 / frames_per_peak as u64 + 1) as usize)
        .unwrap_or(0);
    let mut mins = Vec::with_capacity(expected);
    let mut maxs = Vec::with_capacity(expected);

    let mut lo = f32::INFINITY;
    let mut hi = f32::NEG_INFINITY;
    let mut n = 0u32;
    let mut buf = Vec::new();
    loop {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let (frames, _) = buf.as_chunks::<2>();
        for frame in frames {
            lo = lo.min(frame[0]).min(frame[1]);
            hi = hi.max(frame[0]).max(frame[1]);
            n += 1;
            if n == frames_per_peak {
                mins.push(lo);
                maxs.push(hi);
                lo = f32::INFINITY;
                hi = f32::NEG_INFINITY;
                n = 0;
            }
        }
    }
    if n > 0 {
        mins.push(lo);
        maxs.push(hi);
    }
    Ok(Peaks { sample_rate, frames_per_peak, mins, maxs })
}
