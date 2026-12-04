//! 음량 재기와 정규화·페이드 (내보내기·[지금 반영]에서 쓴다).
//!
//! - [`Meter`]: 표본 피크와 ITU-R BS.1770-4 통합 음량(LUFS). K 가중(고역 선반 + 고역 통과) 뒤 400 ms 블록(75% 겹침)의
//!   평균 제곱을 내고, 절대 게이트 −70 LUFS와 상대 게이트(−10 LU)를 거친 블록만 평균한다. 계수는 샘플레이트마다
//!   다시 구한다(48 kHz에서 표준 표의 값과 같다).
//! - [`Post`]: 정규화 이득과 페이드 인·아웃을 거는 단계. 페이드는 위치에 따라 달라지므로 전체 길이를 알아야 한다.
//!
//! 둘 다 파일 전체를 봐야 하므로 재생 미리듣기에는 걸 수 없다.

use std::f64::consts::PI;

/// 통합 음량을 셀 블록 길이와 걸음 (BS.1770: 400 ms, 75% 겹침 → 100 ms).
const STEP_MS: u64 = 100;
const BLOCK_STEPS: usize = 4;
const ABSOLUTE_GATE: f64 = -70.0;
const RELATIVE_GATE: f64 = -10.0;
/// 단기 음량 창 (3 s = 30걸음)과 LRA의 상대 게이트 (EBU Tech 3342).
const SHORT_TERM_STEPS: usize = 30;
const LRA_RELATIVE_GATE: f64 = -20.0;

#[derive(Clone, Copy)]
struct Biquad {
    b: [f64; 3],
    a: [f64; 2],
    z: [[f64; 2]; 2],
}

impl Biquad {
    fn new(b0: f64, b1: f64, b2: f64, a0: f64, a1: f64, a2: f64) -> Self {
        Self { b: [b0 / a0, b1 / a0, b2 / a0], a: [a1 / a0, a2 / a0], z: [[0.0; 2]; 2] }
    }

    #[inline]
    fn tick(&mut self, ch: usize, x: f64) -> f64 {
        let z = &mut self.z[ch];
        let y = self.b[0] * x + z[0];
        z[0] = self.b[1] * x - self.a[0] * y + z[1];
        z[1] = self.b[2] * x - self.a[1] * y;
        y
    }
}

/// K 가중 두 단계 (BS.1770의 1단 고역 선반 +4 dB, 2단 RLB 고역 통과).
fn k_weighting(rate: u32) -> [Biquad; 2] {
    // libebur128과 같은 아날로그 원형의 쌍선형 변환: 48 kHz에서 BS.1770 표의 계수와 같다.
    let fs = rate as f64;
    // 1단: 고역 선반.
    let (f0, g, q) = (1_681.974_450_955_533, 3.999_843_853_973_347, 0.707_175_236_955_419_6);
    let k = (PI * f0 / fs).tan();
    let vh = 10f64.powf(g / 20.0);
    let vb = vh.powf(0.499_666_774_154_541_6);
    let shelf = Biquad::new(
        vh + vb * k / q + k * k,
        2.0 * (k * k - vh),
        vh - vb * k / q + k * k,
        1.0 + k / q + k * k,
        2.0 * (k * k - 1.0),
        1.0 - k / q + k * k,
    );
    // 2단: 고역 통과 (분자 1, −2, 1).
    let (f0, q) = (38.135_470_876_139_82, 0.500_327_037_325_395_3);
    let k = (PI * f0 / fs).tan();
    let a0 = 1.0 + k / q + k * k;
    let hp = Biquad::new(a0, -2.0 * a0, a0, a0, 2.0 * (k * k - 1.0), 1.0 - k / q + k * k);
    [shelf, hp]
}

/// 스테레오 인터리브 f32를 받아 피크와 통합 음량을 잰다.
pub struct Meter {
    /// 원본이 모노면 한 채널만 센다 (디코더가 같은 값을 두 채널에 넣어 준다).
    mono: bool,
    k: [Biquad; 2],
    step_len: u64,
    /// 지금 걸음에서 센 프레임 수와 채널별 제곱 합.
    in_step: u64,
    sum: [f64; 2],
    /// 걸음(100 ms)마다 채널 제곱 합을 더한 값 (BS.1770에서 L·R 가중치는 1).
    steps: Vec<f64>,
    peak: f32,
}

impl Meter {
    pub fn new(rate: u32, mono: bool) -> Self {
        Self {
            mono,
            k: k_weighting(rate),
            step_len: (rate as u64 * STEP_MS / 1000).max(1),
            in_step: 0,
            sum: [0.0; 2],
            steps: Vec::new(),
            peak: 0.0,
        }
    }

    pub fn push(&mut self, frames: &[f32]) {
        for f in frames.as_chunks::<2>().0 {
            self.peak = self.peak.max(f[0].abs()).max(f[1].abs());
            let channels = if self.mono { 1 } else { 2 };
            for (ch, &x) in f.iter().enumerate().take(channels) {
                let shelved = self.k[0].tick(ch, x as f64);
                let y = self.k[1].tick(ch, shelved);
                self.sum[ch] += y * y;
            }
            self.in_step += 1;
            if self.in_step == self.step_len {
                self.steps.push((self.sum[0] + self.sum[1]) / self.step_len as f64);
                self.sum = [0.0; 2];
                self.in_step = 0;
            }
        }
    }

    /// 표본 피크 (선형, 0..).
    pub fn peak(&self) -> f32 {
        self.peak
    }

    /// 통합 음량 (LUFS). 게이트를 지난 블록이 없으면(무음·400 ms 미만) `None`.
    pub fn integrated(&self) -> Option<f64> {
        let blocks: Vec<f64> = self
            .steps
            .windows(BLOCK_STEPS)
            .map(|w| w.iter().sum::<f64>() / BLOCK_STEPS as f64)
            .collect();
        let lufs = |ms: f64| -0.691 + 10.0 * ms.max(1e-20).log10();
        let above: Vec<f64> = blocks.iter().copied().filter(|&ms| lufs(ms) > ABSOLUTE_GATE).collect();
        if above.is_empty() {
            return None;
        }
        let relative = lufs(above.iter().sum::<f64>() / above.len() as f64) + RELATIVE_GATE;
        let gated: Vec<f64> = above.into_iter().filter(|&ms| lufs(ms) > relative).collect();
        if gated.is_empty() {
            return None;
        }
        Some(lufs(gated.iter().sum::<f64>() / gated.len() as f64))
    }

    /// [steps]걸음(100 ms 단위) 창을 한 걸음씩 밀며 잰 평균 제곱들.
    fn windows(&self, steps: usize) -> impl Iterator<Item = f64> + '_ {
        self.steps.windows(steps).map(move |w| w.iter().sum::<f64>() / steps as f64)
    }

    /// 순간 음량(400 ms)의 최대 (LUFS). 400 ms보다 짧거나 무음이면 `None`.
    pub fn momentary_max(&self) -> Option<f64> {
        max_lufs(self.windows(BLOCK_STEPS))
    }

    /// 단기 음량(3 s)의 최대 (LUFS). 3초보다 짧거나 무음이면 `None`.
    pub fn short_term_max(&self) -> Option<f64> {
        max_lufs(self.windows(SHORT_TERM_STEPS))
    }

    /// 음량 범위 LRA (LU, EBU Tech 3342): 100 ms마다 잰 단기 음량 가운데 절대 게이트(−70 LUFS)와 상대 게이트
    /// (그 평균 −20 LU)를 지난 값들의 95% 값 − 10% 값. 3초보다 짧거나 무음이면 `None`.
    pub fn loudness_range(&self) -> Option<f64> {
        let above: Vec<f64> = self.windows(SHORT_TERM_STEPS).filter(|&ms| lufs(ms) > ABSOLUTE_GATE).collect();
        if above.is_empty() {
            return None;
        }
        let relative = lufs(above.iter().sum::<f64>() / above.len() as f64) + LRA_RELATIVE_GATE;
        let mut gated: Vec<f64> = above.into_iter().map(lufs).filter(|&l| l > relative).collect();
        if gated.is_empty() {
            return None;
        }
        gated.sort_by(f64::total_cmp);
        let at = |q: f64| gated[((gated.len() - 1) as f64 * q).round() as usize];
        Some(at(0.95) - at(0.10))
    }
}

/// 평균 제곱 → LUFS (BS.1770).
fn lufs(ms: f64) -> f64 {
    -0.691 + 10.0 * ms.max(1e-20).log10()
}

/// 창들 가운데 가장 큰 음량. 모두 절대 게이트(−70 LUFS) 아래면 `None`.
fn max_lufs(windows: impl Iterator<Item = f64>) -> Option<f64> {
    windows.map(lufs).filter(|&l| l > ABSOLUTE_GATE).reduce(f64::max)
}

/// 정규화 방식.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Normalize {
    /// 가장 큰 표본이 [target_db] dBFS가 되게.
    Peak { target_db: f32 },
    /// 통합 음량이 [target_lufs]가 되게. 그러면 트루 피크가 [LOUDNESS_PEAK_CEILING_DB] dBTP를 넘으면 거기까지만 올린다.
    Loudness { target_lufs: f32 },
}

/// 음량 정규화 뒤 트루 피크가 넘지 않게 하는 천장 (dBTP — EBU R128·스트리밍 업로드 권장값).
pub const LOUDNESS_PEAK_CEILING_DB: f32 = -1.0;
/// 거의 무음인 파일을 끝없이 키우지 않게 하는 상한 (dB).
pub const MAX_GAIN_DB: f32 = 60.0;

/// 잰 값으로 정규화 이득(dB)을 정한다. [true_peak]는 같은 소리의 트루 피크(선형, `stats.rs`의 `TruePeak`).
/// 두 번째 값은 천장·상한 때문에 목표까지 못 올렸는가. 무음이면 (0, false) — 건드리지 않는다.
/// 이득은 모든 샘플에 같이 곱하므로 트루 피크도 그만큼 그대로 움직인다.
pub fn normalize_gain(mode: Normalize, meter: &Meter, true_peak: f32) -> (f32, bool) {
    let peak_db = if meter.peak() > 0.0 { 20.0 * meter.peak().log10() } else { return (0.0, false) };
    let true_peak_db = 20.0 * true_peak.max(meter.peak()).log10();
    let (wanted, ceiling) = match mode {
        Normalize::Peak { target_db } => (target_db - peak_db, f32::INFINITY),
        Normalize::Loudness { target_lufs } => match meter.integrated() {
            Some(l) => (target_lufs - l as f32, LOUDNESS_PEAK_CEILING_DB - true_peak_db),
            None => return (0.0, false),
        },
    };
    let cap = ceiling.min(MAX_GAIN_DB);
    if wanted > cap { (cap, true) } else { (wanted, false) }
}

/// 페이드 길이 (초).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Fade {
    pub in_sec: f64,
    pub out_sec: f64,
}

/// 정규화 이득과 페이드를 거는 마지막 단계 (리샘플 앞, 입력 샘플레이트 기준 위치).
pub struct Post {
    gain: f32,
    fade_in: u64,
    fade_out: u64,
    /// 전체 프레임 수 (페이드 아웃 위치를 정한다). 모르면 페이드 아웃은 걸지 않는다.
    total: Option<u64>,
    pos: u64,
}

impl Post {
    /// 두 페이드가 겹칠 만큼 길면 비율대로 줄인다.
    pub fn new(rate: u32, gain_db: f32, fade: Fade, total: Option<u64>) -> Self {
        let frames = |s: f64| (s.max(0.0) * rate as f64).round() as u64;
        let (mut fade_in, mut fade_out) = (frames(fade.in_sec), if total.is_some() { frames(fade.out_sec) } else { 0 });
        if let Some(t) = total {
            let sum = fade_in + fade_out;
            if sum > t && sum > 0 {
                fade_in = fade_in * t / sum;
                fade_out = t - fade_in;
            }
        }
        Self { gain: 10f32.powf(gain_db / 20.0), fade_in, fade_out, total, pos: 0 }
    }

    pub fn is_identity(&self) -> bool {
        self.gain == 1.0 && self.fade_in == 0 && self.fade_out == 0
    }

    /// 부드러운 곡선 (0..1 → 0..1, 양 끝 기울기 0): sin²(πx/2).
    fn curve(x: f64) -> f32 {
        let s = (x.clamp(0.0, 1.0) * PI / 2.0).sin();
        (s * s) as f32
    }

    pub fn process(&mut self, buf: &mut [f32]) {
        for f in buf.as_chunks_mut::<2>().0 {
            let mut g = self.gain;
            if self.pos < self.fade_in {
                g *= Self::curve(self.pos as f64 / self.fade_in as f64);
            }
            if let Some(t) = self.total {
                let left = t.saturating_sub(self.pos); // 이 프레임을 포함해 남은 수
                if left <= self.fade_out {
                    g *= Self::curve(left.saturating_sub(1) as f64 / self.fade_out as f64);
                }
            }
            f[0] *= g;
            f[1] *= g;
            self.pos += 1;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sine(rate: u32, freq: f64, amp: f64, secs: f64, right: bool) -> Vec<f32> {
        let n = (rate as f64 * secs) as usize;
        (0..n)
            .flat_map(|i| {
                let v = (amp * (2.0 * PI * freq * i as f64 / rate as f64).sin()) as f32;
                [v, if right { v } else { 0.0 }]
            })
            .collect()
    }

    #[test]
    fn k_weighting_at_48k_matches_the_bs1770_table() {
        let [shelf, hp] = k_weighting(48_000);
        let close = |a: f64, b: f64| (a - b).abs() < 1e-9;
        assert!(close(shelf.b[0], 1.535_124_859_586_97) && close(shelf.b[1], -2.691_696_189_406_38));
        assert!(close(shelf.b[2], 1.198_392_810_852_85));
        assert!(close(shelf.a[0], -1.690_659_293_182_41) && close(shelf.a[1], 0.732_480_774_215_85));
        assert!(close(hp.b[0], 1.0) && close(hp.b[1], -2.0) && close(hp.b[2], 1.0));
        assert!(close(hp.a[0], -1.990_047_454_833_98) && close(hp.a[1], 0.990_072_250_366_21));
    }

    #[test]
    fn a_full_scale_1k_sine_in_one_channel_reads_minus_3_lufs() {
        // BS.1770-4: 0 dBFS 1 kHz 사인을 한 채널에 넣으면 −3.01 LKFS.
        for rate in [44_100, 48_000, 96_000] {
            let mut m = Meter::new(rate, false);
            m.push(&sine(rate, 997.0, 1.0, 5.0, false));
            let l = m.integrated().unwrap();
            assert!((l + 3.01).abs() < 0.1, "{rate} Hz: {l}");
        }
    }

    #[test]
    fn both_channels_add_up_and_mono_counts_once() {
        let mut stereo = Meter::new(48_000, false);
        stereo.push(&sine(48_000, 997.0, 0.1, 5.0, true));
        assert!((stereo.integrated().unwrap() + 20.0).abs() < 0.1);
        let mut mono = Meter::new(48_000, true);
        mono.push(&sine(48_000, 997.0, 0.1, 5.0, true));
        assert!((mono.integrated().unwrap() + 23.01).abs() < 0.1);
        assert!((stereo.peak() - 0.1).abs() < 1e-3);
    }

    #[test]
    fn quiet_parts_are_gated_out() {
        // 큰 소리 5초 + 아주 작은 소리 5초: 작은 쪽은 상대 게이트에 걸려 통합 음량을 끌어내리지 않는다.
        let mut v = sine(48_000, 997.0, 0.1, 5.0, true);
        v.extend(sine(48_000, 997.0, 0.001, 5.0, true));
        let mut m = Meter::new(48_000, false);
        m.push(&v);
        assert!((m.integrated().unwrap() + 20.0).abs() < 0.2);
        let mut silent = Meter::new(48_000, false);
        silent.push(&vec![0.0; 48_000 * 2]);
        assert_eq!(silent.integrated(), None);
    }

    #[test]
    fn gain_for_peak_and_loudness_with_ceiling() {
        let mut m = Meter::new(48_000, false);
        m.push(&sine(48_000, 997.0, 0.1, 5.0, true)); // 피크 −20 dBFS, −20 LUFS
        let tp = m.peak(); // 997 Hz는 샘플 사이도 거의 같다
        let (g, limited) = normalize_gain(Normalize::Peak { target_db: -1.0 }, &m, tp);
        assert!((g - 19.0).abs() < 0.05 && !limited);
        let (g, limited) = normalize_gain(Normalize::Loudness { target_lufs: -23.0 }, &m, tp);
        assert!((g + 3.0).abs() < 0.1 && !limited);
        // −10 LUFS로 올리려면 +10 dB지만 피크가 −10 dBFS라 괜찮다. 0 LUFS는 +20 dB라 천장 −1에 걸린다.
        let (g, limited) = normalize_gain(Normalize::Loudness { target_lufs: 0.0 }, &m, tp);
        assert!((g - 19.0).abs() < 0.05 && limited);
        // 샘플 사이 봉우리가 2 dB 더 높으면 천장도 그만큼 내려온다 (피크 정규화는 샘플 피크 그대로).
        let tp2 = tp * 10f32.powf(2.0 / 20.0);
        let (g, limited) = normalize_gain(Normalize::Loudness { target_lufs: 0.0 }, &m, tp2);
        assert!((g - 17.0).abs() < 0.05 && limited);
        let (g, _) = normalize_gain(Normalize::Loudness { target_lufs: -10.0 }, &m, tp2);
        assert!((g - 10.0).abs() < 0.1, "still room: {g}");
        let (g, _) = normalize_gain(Normalize::Peak { target_db: -1.0 }, &m, tp2);
        assert!((g - 19.0).abs() < 0.05);
        let silent = Meter::new(48_000, false);
        assert_eq!(normalize_gain(Normalize::Peak { target_db: -1.0 }, &silent, 0.0), (0.0, false));
    }

    #[test]
    fn fades_start_and_end_at_silence_and_keep_the_middle() {
        let rate = 1000;
        let mut post = Post::new(rate, 0.0, Fade { in_sec: 0.1, out_sec: 0.2 }, Some(1000));
        let mut buf = vec![1.0f32; 2000];
        post.process(&mut buf[..600]);
        post.process(&mut buf[600..]);
        let left: Vec<f32> = buf.chunks(2).map(|f| f[0]).collect();
        assert_eq!(left[0], 0.0);
        assert!((left[50] - 0.5).abs() < 0.01, "half way in: {}", left[50]);
        assert_eq!(left[100], 1.0);
        assert_eq!(left[799], 1.0);
        assert!((left[899] - 0.5).abs() < 0.02, "half way out: {}", left[899]);
        assert_eq!(left[999], 0.0);
        assert!(left[..100].windows(2).all(|w| w[1] >= w[0]));
        assert!(left[800..].windows(2).all(|w| w[1] <= w[0]));
    }

    #[test]
    fn overlapping_fades_shrink_and_gain_applies_everywhere() {
        let post = Post::new(1000, 6.0206, Fade { in_sec: 3.0, out_sec: 1.0 }, Some(1000));
        assert_eq!((post.fade_in, post.fade_out), (750, 250));
        let mut post = Post::new(1000, 6.0206, Fade::default(), None);
        let mut buf = vec![0.25f32; 10];
        post.process(&mut buf);
        assert!(buf.iter().all(|&s| (s - 0.5).abs() < 1e-4));
        assert!(Post::new(1000, 0.0, Fade { in_sec: 0.0, out_sec: 2.0 }, None).is_identity(), "no length: no fade-out");
    }
}
