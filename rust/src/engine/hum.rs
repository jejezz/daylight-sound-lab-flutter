//! 험(전원 웅웅거림) 주파수 찾기: 배음 험 제거(`filters.rs`의 `Biquad::hum`)의 기본 주파수를 정한다.
//!
//! 파일 앞쪽(최대 [MAX_SEC]초)을 모노로 읽어 두 단계로 찾는다.
//! 1. **있는지와 대략의 주파수:** 짧은 창(약 0.37초, 말 사이 쉼에 들어가는 길이; Hann, 3/4 겹침)마다 전력 스펙트럼을 내고
//!    칸마다 창들 중 **조용한 쪽 [QUIET_QUANTILE]** 값을 쓴다 — 험은 늘 있고 말소리는 오갔다 하므로 조용한 창에서는 험만
//!    솟는다(평균을 내면 말소리가 켜지고 꺼지는 곳의 번짐이 바닥을 덮는다). 47–53·57–63 Hz를 0.05 Hz씩 훑어 배음
//!    [HARMONICS]개 자리가 주변(±12 Hz, 가운데 ±4 Hz 뺌) 가운데 값보다 솟은 dB 합이 가장 큰 후보를 고른다. 배음 둘이 6 dB
//!    넘게(또는 하나가 15 dB 넘게) 솟고, **기본음이나 2배음이 그중에 있어야** 험으로 본다(3·6배음에만 걸친 일정한 음은
//!    험이 아니다).
//! 2. **정확한 값:** 긴 창(약 0.1 Hz 분해능)으로 평균한 스펙트럼에서 솟았던 배음 근처(±(0.5 + 1.2k) Hz)의 가장 큰 칸을 찾아(그 자리에서도
//!    6 dB 넘게 솟아야 한다) 포물선 보간한 봉우리 / 배음 번호를, 배음 번호로 가중 평균한다. 없으면 1단계 값을 쓴다.
//!
//! 전원 주파수는 50/60 Hz에서 조금 어긋나 있을 수 있어 정확한 값을 찾아야 좁은 노치가 제대로 깎는다.

use std::path::Path;

use anyhow::Result;
use realfft::RealFftPlanner;

use super::source::Source;

/// 읽는 최대 길이 (초).
pub const MAX_SEC: f64 = 60.0;
/// 보는 배음 수 (기본음 포함).
pub const HARMONICS: usize = 8;
/// 칸마다 창들의 이 분위 값을 쓴다 (0 = 가장 조용한 창).
const QUIET_QUANTILE: f64 = 0.2;
/// 2단계에서 배음마다 낸 기본음 추정이 이만큼(Hz) 안이면 같은 험으로 본다.
const AGREE_HZ: f64 = 0.1;

/// [path]의 험 기본 주파수 (Hz). 뚜렷하지 않으면 None.
pub fn detect(path: &Path) -> Result<Option<f64>> {
    let mut source = Source::open(path)?;
    let rate = source.info.sample_rate;
    let limit = (MAX_SEC * rate as f64) as usize;
    let mut mono = Vec::with_capacity(limit.min(1 << 24));
    let mut buf = Vec::new();
    while mono.len() < limit {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        mono.extend(buf.as_chunks::<2>().0.iter().map(|p| 0.5 * (p[0] + p[1])));
    }
    mono.truncate(limit);
    Ok(detect_samples(&mono, rate))
}

/// 모노 샘플에서 험 기본 주파수를 찾는다.
pub fn detect_samples(mono: &[f32], rate: u32) -> Option<f64> {
    if mono.len() < rate as usize {
        return None; // 1초도 안 되면 분해능이 모자란다.
    }
    let nyq = rate as f64 / 2.0;

    // 1) 짧은 창의 조용한 스펙트럼으로 있는지와 대략의 주파수.
    let quiet = Spectrum::new(quiet_spectrum(mono, rate), rate);
    let prominence = |f0: f64| -> Vec<(usize, f64)> {
        (1..=HARMONICS)
            .take_while(|&k| k as f64 * f0 < nyq * 0.9)
            .map(|k| {
                let hz = k as f64 * f0;
                (k, quiet.db(quiet.peak_bin(hz, 1)) - quiet.background(hz, 12.0, 4.0))
            })
            .collect()
    };
    let mut best: Option<(f64, f64)> = None;
    for base in [47.0, 57.0] {
        for step in 0..=120 {
            let f0 = base + step as f64 * 0.05;
            let score: f64 = prominence(f0).iter().map(|(_, p)| p.max(0.0)).sum();
            if best.is_none_or(|(_, s)| score > s) {
                best = Some((f0, score));
            }
        }
    }
    let (coarse, _) = best?;
    let p = prominence(coarse);
    let strong: Vec<usize> = p.iter().filter(|(_, x)| *x >= 6.0).map(|(k, _)| *k).collect();
    let clear = strong.len() >= 2 || p.iter().any(|(_, x)| *x >= 15.0);
    let low_present = p.iter().any(|&(k, x)| k <= 2 && x >= 6.0);
    if !clear || !low_present {
        return None;
    }

    // 2) 긴 창 평균 스펙트럼의 날카로운 봉우리로 다듬는다.
    let long = Spectrum::new(average_spectrum(mono, rate), rate);
    // 배음마다 (k, 봉우리 Hz). 넓게 찾으므로 말소리 봉우리를 잡을 수 있다 — 아래에서 걸러 낸다.
    let mut found: Vec<(usize, f64)> = Vec::new();
    for &k in &strong {
        let around = k as f64 * coarse;
        // 1단계 값은 짧은 창이라 기본음에서 1 Hz쯤 어긋날 수 있고, k배음에서는 그 k배다.
        let reach = ((0.5 + 1.2 * k as f64) / long.hz_per_bin).ceil() as usize;
        let b = long.peak_bin(around, reach);
        let hz = b as f64 * long.hz_per_bin;
        if b == 0 || b + 1 >= long.power.len() || long.db(b) - long.background(hz, 3.0, 0.6) < 6.0 {
            continue;
        }
        let (l, c, r) = (long.db(b - 1), long.db(b), long.db(b + 1));
        let den = l - 2.0 * c + r;
        let off = if den.abs() > 1e-12 { (0.5 * (l - r) / den).clamp(-0.5, 0.5) } else { 0.0 };
        found.push((k, (b as f64 + off) * long.hz_per_bin));
    }
    // 봉우리 Hz ÷ k가 가장 많은 다른 배음과 맞는(AGREE_HZ 안) 배음을 기준으로 삼고, 그와 맞는 배음만 쓴다
    // (같으면 낮은 배음). 한 배음이 말소리 봉우리를 잡아도 기본음이 끌려가지 않는다.
    let agree = |a: f64, b: f64| (a - b).abs() <= AGREE_HZ;
    let anchor = found
        .iter()
        .rev() // max_by_key는 같으면 뒤의 것을 준다 — 뒤집어 낮은 배음이 이기게.
        .map(|&(k, hz)| hz / k as f64)
        .max_by_key(|&f| found.iter().filter(|&&(k, hz)| agree(hz / k as f64, f)).count())
        .unwrap_or(coarse);
    let (mut sum, mut weight) = (0.0, 0.0);
    for &(k, hz) in &found {
        if agree(hz / k as f64, anchor) {
            sum += hz;
            weight += k as f64;
        }
    }
    let refined = if weight > 0.0 { sum / weight } else { coarse };
    Some((refined * 100.0).round() / 100.0)
}

/// 전력 스펙트럼과 칸 간격.
struct Spectrum {
    power: Vec<f64>,
    hz_per_bin: f64,
}

impl Spectrum {
    fn new(power: Vec<f64>, rate: u32) -> Self {
        let hz_per_bin = rate as f64 / ((power.len() - 1) * 2) as f64;
        Self { power, hz_per_bin }
    }

    fn db(&self, b: usize) -> f64 {
        10.0 * self.power.get(b).copied().unwrap_or(0.0).max(1e-30).log10()
    }

    /// [hz]에서 ±[reach]칸 안의 가장 큰 칸.
    fn peak_bin(&self, hz: f64, reach: usize) -> usize {
        let c = (hz / self.hz_per_bin).round() as usize;
        (c.saturating_sub(reach)..=c + reach).max_by(|&a, &b| self.db(a).total_cmp(&self.db(b))).unwrap_or(c)
    }

    /// [hz] ±[half] Hz에서 가운데 ±[skip] Hz를 뺀 칸들의 가운데 dB.
    fn background(&self, hz: f64, half: f64, skip: f64) -> f64 {
        let lo = ((hz - half) / self.hz_per_bin).floor().max(0.0) as usize;
        let hi = (((hz + half) / self.hz_per_bin).ceil() as usize).min(self.power.len() - 1);
        let mut v: Vec<f64> =
            (lo..=hi).filter(|&b| (b as f64 * self.hz_per_bin - hz).abs() > skip).map(|b| self.db(b)).collect();
        if v.is_empty() {
            return 0.0;
        }
        let mid = v.len() / 2;
        *v.select_nth_unstable_by(mid, |a, b| a.total_cmp(b)).1
    }
}

/// 짧은 Hann 창(약 0.37초, 3/4 겹침)의 전력 스펙트럼들에서 칸마다 조용한 쪽 [QUIET_QUANTILE] 값.
fn quiet_spectrum(x: &[f32], rate: u32) -> Vec<f64> {
    let n = ((rate as f64 * 0.37) as usize).next_power_of_two().min(x.len().next_power_of_two() / 2).max(1024);
    let mut planner = RealFftPlanner::<f32>::new();
    let fft = planner.plan_fft_forward(n);
    let window = hann(n);
    let mut input = fft.make_input_vec();
    let mut spec = fft.make_output_vec();
    let bins = n / 2 + 1;
    let starts: Vec<usize> = (0..).map(|i| i * n / 4).take_while(|s| s + n <= x.len()).collect();
    let count = starts.len().max(1);
    // frames[칸 * 창수 + 창].
    let mut frames = vec![0.0f32; bins * count];
    for (fi, &start) in starts.iter().enumerate() {
        for ((d, &s), &w) in input.iter_mut().zip(&x[start..start + n]).zip(&window) {
            *d = s * w;
        }
        if fft.process(&mut input, &mut spec).is_ok() {
            for (b, c) in spec.iter().enumerate() {
                frames[b * count + fi] = c.norm_sqr();
            }
        }
    }
    let q = ((count - 1) as f64 * QUIET_QUANTILE).round() as usize;
    frames.chunks_mut(count).map(|col| *col.select_nth_unstable_by(q, |a, b| a.total_cmp(b)).1 as f64).collect()
}

/// 긴 Hann 창(약 0.1 Hz 분해능, 신호보다 길면 신호 길이까지; 1/2 겹침)으로 평균한 전력 스펙트럼.
fn average_spectrum(x: &[f32], rate: u32) -> Vec<f64> {
    let n = (rate as usize * 10).next_power_of_two().min(x.len().next_power_of_two() / 2).max(1024);
    let mut planner = RealFftPlanner::<f32>::new();
    let fft = planner.plan_fft_forward(n);
    let window = hann(n);
    let mut input = fft.make_input_vec();
    let mut spec = fft.make_output_vec();
    let mut power = vec![0.0f64; n / 2 + 1];
    let mut start = 0;
    while start + n <= x.len() {
        for ((d, &s), &w) in input.iter_mut().zip(&x[start..start + n]).zip(&window) {
            *d = s * w;
        }
        if fft.process(&mut input, &mut spec).is_ok() {
            for (p, c) in power.iter_mut().zip(&spec) {
                *p += c.norm_sqr() as f64;
            }
        }
        start += n / 2;
    }
    power
}

fn hann(n: usize) -> Vec<f32> {
    (0..n).map(|i| (0.5 - 0.5 * (2.0 * std::f64::consts::PI * i as f64 / n as f64).cos()) as f32).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f64::consts::PI;

    fn noise(n: usize, amp: f64, seed: u64) -> Vec<f64> {
        let mut s = seed;
        (0..n)
            .map(|_| {
                s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                ((s >> 33) as f64 / (1u64 << 31) as f64 - 0.5) * 2.0 * amp
            })
            .collect()
    }

    /// 잡음 + 말소리 비슷한 소리(바뀌는 기본음, 2초마다 1.1초만 — 켜고 끄는 곳이 넓게 번진다) + [hum] Hz 험(배음 포함,
    /// 2배음이 가장 크다, 말소리보다 30 dB 넘게 작다).
    fn signal(rate: u32, secs: f64, hum: Option<f64>) -> Vec<f32> {
        let n = (rate as f64 * secs) as usize;
        let bg = noise(n, 0.005, 9);
        (0..n)
            .map(|i| {
                let t = i as f64 / rate as f64;
                let f = 140.0 + 25.0 * (2.0 * PI * 0.6 * t).sin();
                let mut v = bg[i];
                if t % 2.0 < 1.1 {
                    v += (1..12).map(|h| 0.2 / h as f64 * (2.0 * PI * f * h as f64 * t).sin()).sum::<f64>();
                }
                if let Some(h) = hum {
                    v += 0.004 * (2.0 * PI * h * t).sin()
                        + 0.008 * (2.0 * PI * 2.0 * h * t).sin()
                        + 0.003 * (2.0 * PI * 3.0 * h * t).sin();
                }
                v as f32
            })
            .collect()
    }

    #[test]
    fn finds_an_off_nominal_mains_frequency() {
        for (rate, hum) in [(48_000u32, 50.27), (44_100, 59.86)] {
            let found = detect_samples(&signal(rate, 20.0, Some(hum)), rate).expect("hum");
            assert!((found - hum).abs() < 0.05, "{rate}: {found} vs {hum}");
        }
    }

    /// 정확히 50·60 Hz 험 + 3배음 가까이에서 말할 때만 나는 봉우리(151.7 Hz). 예전에는 2단계가 넓게 찾다 그 봉우리를
    /// 3배음으로 잡아 50.1 Hz로 답했다.
    #[test]
    fn a_speech_peak_near_a_harmonic_does_not_pull_the_answer() {
        for (rate, hum, near) in [(48_000u32, 50.0, 151.7), (44_100, 60.0, 182.0)] {
            let x: Vec<f32> = signal(rate, 20.0, Some(hum))
                .iter()
                .enumerate()
                .map(|(i, v)| {
                    let t = i as f64 / rate as f64;
                    let talk = if t % 2.0 < 1.1 { 0.02 * (2.0 * PI * near * t).sin() } else { 0.0 };
                    v + talk as f32
                })
                .collect();
            let found = detect_samples(&x, rate).expect("hum");
            assert!((found - hum).abs() < 0.03, "{rate}: {found} vs {hum}");
        }
    }

    #[test]
    fn says_nothing_when_there_is_no_hum() {
        assert_eq!(detect_samples(&signal(48_000, 20.0, None), 48_000), None);
        assert_eq!(detect_samples(&[0.0; 100], 48_000), None, "too short");
        // 180·360 Hz의 일정한 음(60 Hz의 3·6배)만 있으면 험이 아니다.
        let tones: Vec<f32> = signal(48_000, 20.0, None)
            .iter()
            .enumerate()
            .map(|(i, v)| {
                let t = i as f64 / 48_000.0;
                v + (0.05 * (2.0 * PI * 180.0 * t).sin() + 0.03 * (2.0 * PI * 360.0 * t).sin()) as f32
            })
            .collect();
        assert_eq!(detect_samples(&tones, 48_000), None);
    }
}
