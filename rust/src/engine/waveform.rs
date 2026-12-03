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

/// 파일의 일부를 가로 [columns]칸으로 묶은 파형. 칸 i는 구간의 [i*n/칸, (i+1)*n/칸) 프레임 (n = 읽은 프레임 수)이다.
/// 구간이 칸보다 짧으면 프레임마다 한 칸이다 (확대의 끝: 샘플 하나하나).
pub struct RangePeaks {
    pub sample_rate: u32,
    /// 실제로 읽은 첫 프레임 번호와 프레임 수 (파일 끝에서 잘릴 수 있다).
    pub start_frame: u64,
    pub frames: u64,
    pub mins: Vec<f32>,
    pub maxs: Vec<f32>,
}

pub fn compute_range(path: &Path, start_frame: u64, frames: u64, columns: usize) -> Result<RangePeaks> {
    let mut source = Source::open(path)?;
    let sample_rate = source.info.sample_rate;
    if start_frame > 0 {
        source.seek_frame(start_frame)?;
    }
    let want = frames as usize;
    let mut lo: Vec<f32> = Vec::with_capacity(want);
    let mut hi: Vec<f32> = Vec::with_capacity(want);
    let mut buf = Vec::new();
    while lo.len() < want {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let (pairs, _) = buf.as_chunks::<2>();
        for f in pairs.iter().take(want - lo.len()) {
            lo.push(f[0].min(f[1]));
            hi.push(f[0].max(f[1]));
        }
    }
    let n = lo.len();
    let cols = columns.min(n);
    let mut mins = Vec::with_capacity(cols);
    let mut maxs = Vec::with_capacity(cols);
    for i in 0..cols {
        let from = i * n / cols;
        let to = ((i + 1) * n / cols).max(from + 1);
        mins.push(lo[from..to].iter().copied().fold(f32::INFINITY, f32::min));
        maxs.push(hi[from..to].iter().copied().fold(f32::NEG_INFINITY, f32::max));
    }
    Ok(RangePeaks { sample_rate, start_frame, frames: n as u64, mins, maxs })
}
