//! 무음 구간 찾기: 앞뒤 무음 자르기와 긴 무음 줄이기(구간 편집 2단계)에 쓴다.
//!
//! 파일을 끝까지 읽어 10 ms 블록마다 채널별 RMS를 재고, 두 채널 중 큰 값이 문턱 아래인 블록이 [min_frames] 넘게
//! 이어지면 무음 구간으로 본다. 구간 경계는 블록 경계(10 ms 단위)다 — 잘라 붙일 때 크로스페이드가 이음매를 다듬는다.

use std::path::Path;

use anyhow::Result;

use super::source::Source;

/// 레벨을 재는 블록 길이 (초).
pub const BLOCK_SEC: f64 = 0.01;

pub struct Silences {
    /// 무음 구간 [start, end) 프레임, 앞에서부터.
    pub ranges: Vec<(u64, u64)>,
    /// 파일의 실제 프레임 수 (끝까지 읽어 센 값).
    pub total_frames: u64,
    pub sample_rate: u32,
}

/// [path]에서 레벨이 [threshold_db] dBFS 아래인 곳이 [min_sec]초 이상 이어지는 구간들을 찾는다.
pub fn find(path: &Path, threshold_db: f32, min_sec: f64) -> Result<Silences> {
    let mut source = Source::open(path)?;
    let rate = source.info.sample_rate;
    let block = ((BLOCK_SEC * rate as f64).round() as usize).max(1);
    let min_frames = (min_sec.max(0.0) * rate as f64).round() as u64;
    // RMS를 dB로 바꾸지 않고 평균 전력끼리 견준다.
    let limit = 10f64.powf(threshold_db as f64 / 10.0);

    let mut ranges = Vec::new();
    let mut run_start: Option<u64> = None;
    let (mut sum_l, mut sum_r, mut in_block) = (0f64, 0f64, 0usize);
    let mut pos: u64 = 0; // 지금 블록의 첫 프레임
    let mut buf = Vec::new();
    let close_block = |pos: u64, n: usize, sum_l: f64, sum_r: f64, run_start: &mut Option<u64>, ranges: &mut Vec<(u64, u64)>| {
        let power = sum_l.max(sum_r) / n as f64;
        if power < limit {
            run_start.get_or_insert(pos);
        } else if let Some(s) = run_start.take() {
            if pos - s >= min_frames {
                ranges.push((s, pos));
            }
        }
    };
    loop {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let (pairs, _) = buf.as_chunks::<2>();
        for p in pairs {
            sum_l += (p[0] as f64).powi(2);
            sum_r += (p[1] as f64).powi(2);
            in_block += 1;
            if in_block == block {
                close_block(pos, block, sum_l, sum_r, &mut run_start, &mut ranges);
                pos += block as u64;
                (sum_l, sum_r, in_block) = (0.0, 0.0, 0);
            }
        }
    }
    if in_block > 0 {
        close_block(pos, in_block, sum_l, sum_r, &mut run_start, &mut ranges);
        pos += in_block as u64;
    }
    if let Some(s) = run_start {
        if pos - s >= min_frames {
            ranges.push((s, pos));
        }
    }
    Ok(Silences { ranges, total_frames: pos, sample_rate: rate })
}
