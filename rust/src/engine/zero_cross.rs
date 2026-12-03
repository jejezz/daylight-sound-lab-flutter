//! 0점 교차 찾기: 구간 끝을 소리가 0을 지나는 곳에 맞춰 반복·잘라 내보내기에서 딸깍 소리가 나지 않게 한다.

use std::path::Path;

use anyhow::Result;

use super::source::Source;

/// 찾는 범위: 목표 앞뒤로 이만큼(초). 25 Hz 한 주기(40 ms)의 절반이라, 그보다 높은 소리는 늘 교차를 찾는다.
pub const RADIUS_SEC: f64 = 0.02;

/// 프레임 [target] 앞뒤 [radius] 프레임 안에서 가장 가까운 0점 교차의 프레임. 없으면 None (무음이거나 아주 낮은 소리).
///
/// - 채널은 평균해서 본다.
/// - 올라가는(음 → 양) 교차를 먼저 고른다: 반복 구간의 양 끝이 같은 기울기로 이어져 되감을 때 꺾이지 않는다.
///   올라가는 교차가 없으면 내려가는 교차를 쓴다.
/// - 교차는 이웃한 두 프레임 사이이고 그중 |값|이 작은 쪽을 돌려준다. 그래서 맞춘 지점을 다시 맞춰도 그대로다.
pub fn nearest(path: &Path, target: u64, radius: u64) -> Result<Option<u64>> {
    let from = target.saturating_sub(radius);
    let want = (target + radius - from + 1) as usize;
    let mut source = Source::open(path)?;
    if from > 0 {
        source.seek_frame(from)?;
    }
    let mut mono = Vec::with_capacity(want);
    let mut buf = Vec::new();
    while mono.len() < want {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let (pairs, _) = buf.as_chunks::<2>();
        let take = (want - mono.len()).min(pairs.len());
        mono.extend(pairs[..take].iter().map(|p| (p[0] + p[1]) * 0.5));
    }
    Ok(nearest_in(&mono, (target - from) as usize).map(|i| from + i as u64))
}

/// [x]에서 [target]번째에 가장 가까운 0점 교차 ([nearest]의 규칙).
pub(crate) fn nearest_in(x: &[f32], target: usize) -> Option<usize> {
    if x.get(target) == Some(&0.0) {
        return Some(target);
    }
    // [올라감, 내려감]마다 (거리, 위치).
    let mut best: [Option<(usize, usize)>; 2] = [None, None];
    for i in 1..x.len() {
        let (a, b) = (x[i - 1], x[i]);
        let slot = if a < 0.0 && b >= 0.0 {
            0
        } else if a > 0.0 && b <= 0.0 {
            1
        } else {
            continue;
        };
        let at = if a.abs() < b.abs() { i - 1 } else { i };
        let d = at.abs_diff(target);
        if best[slot].is_none_or(|(bd, _)| d < bd) {
            best[slot] = Some((d, at));
        }
    }
    best[0].or(best[1]).map(|(_, at)| at)
}
