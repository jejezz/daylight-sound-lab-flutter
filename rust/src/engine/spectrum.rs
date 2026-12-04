//! 구간 평균 스펙트럼: 고른 구간의 주파수별 평균 크기와 두드러진 봉우리 (공명·험 찾기 → 노치·피킹 EQ에 넘긴다).
//!
//! - 창은 Hann, 길이는 창이 적어도 [MIN_WINDOWS]개 들어가는 2의 거듭제곱 가운데 가장 긴 것(1024..16384; 44.1 kHz에서
//!   16384면 칸 간격 2.7 Hz — 약 1.7초 넘는 구간), 50% 겹침으로 옮겨 가며 두 채널의 전력을 평균한다 (위상이 반대인 두 채널도
//!   지워지지 않는다). 창 하나의 잡음 스펙트럼은 칸마다 크게 흔들려 아무 데나 10 dB쯤 솟아 보이므로 여러 창을 평균한다.
//! - 크기는 dB이고 진폭 1인 사인이 0 dB로 읽히게 맞췄다 (Hann 창 합의 절반으로 나눈다).
//! - 봉우리: 20 Hz..나이퀴스트의 0.95 안에서 이웃 두 칸보다 큰 칸이 주변(±1/6 옥타브, 가운데 ±1/24 옥타브 뺌)의
//!   가운데 값보다 [min_prominence] 넘게 솟은 곳 (평균한 창이 적으면 더 높게; 낮은 곳은 주변을 적어도 8칸 더 본다). 가장 큰 값에서 [FLOOR_BELOW_MAX_DB] 아래는 뺀다. 포물선 보간으로
//!   주파수·크기를 다듬고, 솟은 정도가 큰 것부터 1/12 옥타브 안에 겹치지 않게 [MAX_PEAKS]개까지 고른다.

use std::f64::consts::PI;
use std::path::Path;

use anyhow::{bail, Result};
use std::sync::Arc;

use realfft::num_complex::Complex;
use realfft::{RealFftPlanner, RealToComplex};

use super::source::Source;

pub const MIN_FFT: usize = 1024;
pub const MAX_FFT: usize = 16384;
pub const MAX_PEAKS: usize = 8;
pub const MIN_PROMINENCE_DB: f32 = 6.0;
/// FFT 길이를 고를 때 적어도 이만큼의 창을 평균하게 한다.
pub const MIN_WINDOWS: u64 = 8;
pub const FLOOR_BELOW_MAX_DB: f32 = 70.0;
/// 봉우리 주변을 볼 때 뺀 가운데보다 더 넓게 보는 칸 수.
const AROUND_MIN_BINS: usize = 8;

pub struct Peak {
    pub hz: f64,
    pub db: f32,
    /// 주변보다 솟은 정도 (dB).
    pub prominence: f32,
}

pub struct Spectrum {
    pub sample_rate: u32,
    pub fft_size: usize,
    /// 칸 b의 주파수 = b × hz_per_bin.
    pub hz_per_bin: f64,
    /// 칸마다 dB (길이 fft_size/2 + 1).
    pub db: Vec<f32>,
    /// 솟은 정도가 큰 것부터.
    pub peaks: Vec<Peak>,
}

/// [path]의 [start]프레임부터 [frames]프레임의 평균 스펙트럼.
pub fn measure(path: &Path, start: u64, frames: u64) -> Result<Spectrum> {
    let mut source = Source::open(path)?;
    let rate = source.info.sample_rate;
    if frames < MIN_FFT as u64 {
        bail!("the selection is too short for a spectrum (needs {MIN_FFT} frames)");
    }
    let n = fft_size(frames);
    if start > 0 {
        source.seek_frame(start)?;
    }
    let mut acc = Accumulator::new(n);
    let mut left = frames;
    let mut buf = Vec::new();
    while left > 0 {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let pairs = buf.as_chunks::<2>().0;
        let take = left.min(pairs.len() as u64) as usize;
        acc.push(&pairs[..take]);
        left -= take as u64;
    }
    let windows = acc.count;
    let Some(power) = acc.finish() else { bail!("the selection is too short for a spectrum") };
    Ok(analyze(power, rate, n, windows))
}

/// 구간 길이에 맞는 FFT 길이: 50% 겹친 창이 [MIN_WINDOWS]개 넘게 들어가는 가장 긴 것 (짧으면 [MIN_FFT]).
pub fn fft_size(frames: u64) -> usize {
    let windows = |n: usize| if frames < n as u64 { 0 } else { (frames - n as u64) / (n as u64 / 2) + 1 };
    let mut n = MIN_FFT;
    while n * 2 <= MAX_FFT && windows(n * 2) >= MIN_WINDOWS {
        n *= 2;
    }
    n
}

/// [windows]개 창을 평균한 스펙트럼에서 봉우리로 볼 솟은 정도: 잡음 칸의 흔들림(창 하나면 표준 편차 약 5.6 dB)이
/// 평균한 창 수의 제곱근만큼 줄어드는 데 맞춰 그 3배쯤 (적어도 [MIN_PROMINENCE_DB]).
pub fn min_prominence(windows: u32) -> f32 {
    (17.0 / (windows.max(1) as f32).sqrt()).max(MIN_PROMINENCE_DB)
}

/// 창마다 두 채널의 전력을 더해 둔다.
struct Accumulator {
    n: usize,
    fft: Arc<dyn RealToComplex<f32>>,
    input: Vec<f32>,
    output: Vec<Complex<f32>>,
    window: Vec<f32>,
    pending: [Vec<f32>; 2],
    sum: Vec<f64>,
    count: u32,
}

impl Accumulator {
    fn new(n: usize) -> Self {
        let window = (0..n).map(|i| (0.5 - 0.5 * (2.0 * PI * i as f64 / n as f64).cos()) as f32).collect();
        let fft = RealFftPlanner::<f32>::new().plan_fft_forward(n);
        let (input, output) = (fft.make_input_vec(), fft.make_output_vec());
        Self { n, fft, input, output, window, pending: [Vec::with_capacity(n), Vec::with_capacity(n)], sum: vec![0.0; n / 2 + 1], count: 0 }
    }

    fn push(&mut self, pairs: &[[f32; 2]]) {
        for f in pairs {
            self.pending[0].push(f[0]);
            self.pending[1].push(f[1]);
            if self.pending[0].len() == self.n {
                for ch in &mut self.pending {
                    for ((d, &s), &w) in self.input.iter_mut().zip(ch.iter()).zip(&self.window) {
                        *d = s * w;
                    }
                    if self.fft.process(&mut self.input, &mut self.output).is_ok() {
                        for (acc, c) in self.sum.iter_mut().zip(&self.output) {
                            *acc += c.norm_sqr() as f64 * 0.5;
                        }
                    }
                    ch.drain(..self.n / 2);
                }
                self.count += 1;
            }
        }
    }

    /// 창 평균 전력 (창이 하나도 없으면 None).
    fn finish(self) -> Option<Vec<f64>> {
        (self.count > 0).then(|| self.sum.into_iter().map(|s| s / self.count as f64).collect())
    }
}

/// 평균 전력 → dB와 봉우리.
pub fn analyze(power: Vec<f64>, rate: u32, n: usize, windows: u32) -> Spectrum {
    // 진폭 1인 사인은 Hann 창(합 n/2)에서 |X| = n/4.
    let reference = (n as f64 / 4.0).powi(2);
    let db: Vec<f32> = power.iter().map(|&p| (10.0 * (p / reference).max(1e-14).log10()) as f32).collect();
    let hz_per_bin = rate as f64 / n as f64;
    let peaks = find_peaks(&db, hz_per_bin, rate as f64 / 2.0, min_prominence(windows));
    Spectrum { sample_rate: rate, fft_size: n, hz_per_bin, db, peaks }
}

fn find_peaks(db: &[f32], hz_per_bin: f64, nyquist: f64, min_prominence: f32) -> Vec<Peak> {
    let top = db.iter().copied().fold(f32::MIN, f32::max);
    let lo = ((20.0 / hz_per_bin).ceil() as usize).max(2);
    let hi = ((nyquist * 0.95 / hz_per_bin) as usize).min(db.len().saturating_sub(3));
    let mut found = Vec::new();
    let mut around = Vec::new();
    for b in lo..hi {
        let v = db[b];
        if v < top - FLOOR_BELOW_MAX_DB || v <= db[b - 1] || v < db[b + 1] || v < db[b - 2] || v < db[b + 2] {
            continue;
        }
        let hz = b as f64 * hz_per_bin;
        // 주변: ±1/6 옥타브, 가운데 ±1/24 옥타브(적어도 ±3칸)는 뺀다. 낮은 곳에서는 1/6 옥타브가 몇 칸 안 되므로
        // 주변은 뺀 칸보다 적어도 [AROUND_MIN_BINS]칸 더 넓게 본다 (50 Hz 험도 견줄 곳이 있게).
        let edge = |f: f64| (f / hz_per_bin).round() as isize;
        let skip = ((edge(hz * 2f64.powf(1.0 / 24.0)) - b as isize).max(3)) as usize;
        let reach = ((edge(hz * 2f64.powf(1.0 / 6.0)) - b as isize) as usize).max(skip + AROUND_MIN_BINS);
        let (a, z) = (b.saturating_sub(reach).max(1), (b + reach).min(db.len() - 1));
        around.clear();
        around.extend((a..=z).filter(|&i| i + skip < b || i > b + skip).map(|i| db[i]));
        if around.len() < 4 {
            continue;
        }
        around.sort_by(f32::total_cmp);
        let median = around[around.len() / 2];
        let prominence = v - median;
        if prominence < min_prominence {
            continue;
        }
        // 포물선 보간 (dB).
        let (l, c, r) = (db[b - 1] as f64, v as f64, db[b + 1] as f64);
        let denom = l - 2.0 * c + r;
        let shift = if denom < 0.0 { (0.5 * (l - r) / denom).clamp(-0.5, 0.5) } else { 0.0 };
        let peak_db = (c - 0.25 * (l - r) * shift) as f32;
        found.push(Peak { hz: (b as f64 + shift) * hz_per_bin, db: peak_db, prominence: prominence + (peak_db - v) });
    }
    found.sort_by(|a, b| b.prominence.total_cmp(&a.prominence));
    let mut out: Vec<Peak> = Vec::new();
    for p in found {
        if out.len() >= MAX_PEAKS {
            break;
        }
        // 1/12 옥타브 안에 이미 고른 봉우리가 있으면 건너뛴다.
        if out.iter().any(|q| (p.hz / q.hz).log2().abs() < 1.0 / 12.0) {
            continue;
        }
        out.push(p);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn white(n: usize) -> f32 {
        let mut x = (n as u32).wrapping_mul(2654435761).wrapping_add(17);
        x ^= x >> 15;
        x = x.wrapping_mul(2246822519);
        x ^= x >> 13;
        x = x.wrapping_mul(3266489917);
        x ^= x >> 16;
        x as f32 / u32::MAX as f32 * 2.0 - 1.0
    }

    fn spectrum_of(mono: &[f32], rate: u32) -> Spectrum {
        let n = fft_size(mono.len() as u64);
        let mut acc = Accumulator::new(n);
        let pairs: Vec<[f32; 2]> = mono.iter().map(|&s| [s, s]).collect();
        acc.push(&pairs);
        let windows = acc.count;
        analyze(acc.finish().unwrap(), rate, n, windows)
    }

    #[test]
    fn a_full_scale_sine_reads_zero_db_at_its_frequency() {
        let rate = 48_000;
        let x: Vec<f32> = (0..rate * 2).map(|i| (2.0 * PI * 1000.0 * i as f64 / rate as f64).sin() as f32).collect();
        let s = spectrum_of(&x, rate as u32);
        assert_eq!(s.fft_size, MAX_FFT);
        let p = &s.peaks[0];
        assert!((p.hz - 1000.0).abs() < 0.5, "{}", p.hz);
        assert!(p.db.abs() < 0.5, "{}", p.db);
    }

    #[test]
    fn finds_resonances_and_hum_in_noise_strongest_first() {
        // 흰 잡음 위에 120 Hz 험(−30 dB), 2.5 kHz 공명(−20 dB), 그 바로 옆 2.6 kHz(1/12 옥타브 안, 더 작음).
        let rate = 44_100u32;
        let tone = |hz: f64, amp: f64, i: usize| (amp * (2.0 * PI * hz * i as f64 / rate as f64).sin()) as f32;
        let x: Vec<f32> = (0..rate as usize * 3)
            .map(|i| white(i) * 0.05 + tone(120.0, 0.0316, i) + tone(2500.0, 0.1, i) + tone(2600.0, 0.02, i))
            .collect();
        let s = spectrum_of(&x, rate);
        let hz: Vec<f64> = s.peaks.iter().map(|p| p.hz).collect();
        assert!((hz[0] - 2500.0).abs() < 1.0 && (hz[1] - 120.0).abs() < 1.0, "{hz:?}");
        assert!((s.peaks[0].db + 20.0).abs() < 0.6 && (s.peaks[1].db + 30.0).abs() < 0.6);
        assert!(!hz.iter().any(|h| (h - 2600.0).abs() < 20.0), "a peak within 1/12 octave of a stronger one is dropped");
        assert!(s.peaks.iter().all(|p| p.prominence >= MIN_PROMINENCE_DB));
        // 잡음 자체는 봉우리로 잡히지 않는다 (고른 칸들 사이의 우연한 솟음은 6 dB를 잘 넘지 않는다).
        assert!(s.peaks.len() <= 4, "{hz:?}");
    }

    #[test]
    fn noise_alone_has_no_peaks_even_in_a_short_range() {
        for frames in [24_000usize, 4_000, 1_024] {
            let x: Vec<f32> = (0..frames).map(|i| white(i + 7) * 0.1).collect();
            let s = spectrum_of(&x, 48_000);
            let hz: Vec<f64> = s.peaks.iter().map(|p| p.hz).collect();
            assert!(hz.is_empty(), "{frames} frames: {hz:?}");
        }
    }

    #[test]
    fn finds_a_low_mains_hum() {
        // 50 Hz에서는 1/6 옥타브가 몇 칸 안 된다 — 그래도 견줄 주변이 있어야 한다.
        let rate = 48_000u32;
        let x: Vec<f32> = (0..rate as usize * 3)
            .map(|i| white(i) * 0.05 + (0.01 * (2.0 * PI * 50.0 * i as f64 / rate as f64).sin()) as f32)
            .collect();
        let s = spectrum_of(&x, rate);
        let p = s.peaks.first().expect("the hum is found");
        assert!((p.hz - 50.0).abs() < 0.5, "{}", p.hz);
        assert!((p.db + 40.0).abs() < 0.6, "{}", p.db);
    }

    #[test]
    fn short_selections_use_a_shorter_window() {
        assert_eq!(fft_size(1024), 1024);
        assert_eq!(fft_size(5000), 1024, "8 windows of 1024 fit, of 2048 only 3");
        assert_eq!(fft_size(24_000), 4096, "half a second at 48 kHz still splits 50 from 60 Hz");
        assert_eq!(fft_size(1_000_000), MAX_FFT);
        assert_eq!(min_prominence(1), 17.0);
        assert_eq!(min_prominence(64), MIN_PROMINENCE_DB);
    }
}
