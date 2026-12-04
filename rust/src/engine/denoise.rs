//! 노이즈 감소: 위너 필터 + 결정 지향(decision-directed) 사전 SNR, 노이즈 추적(최소 통계).
//!
//! 1. [`estimate`]가 파일에서 가장 조용한 구간(에너지 하위 10%의 창)을 노이즈로 보고 주파수 칸마다 평균 전력(노이즈 프로파일)을 구한다.
//! 2. [`Denoiser`]가 스트리밍 STFT(제곱근 Hann 창, 50% 겹침)로 칸마다 위너 이득 ξ/(1+ξ)를 곱한다. 사전 SNR ξ는
//!    Ephraim–Malah(1984)의 결정 지향 추정 — 앞 창의 깨끗한 소리 추정(G²·|Y|²)과 지금 창의 사후 SNR을 0.98 : 0.02로 섞는다 —
//!    이라 이득이 창마다 덜 출렁여 스펙트럼 감산의 "물방울 소리"(musical noise)가 크게 준다.
//! 3. 노이즈는 처음에 프로파일로 시작하고, 칸마다 매끄럽게 한 전력의 약 1.5초 최솟값(Martin 2001의 최소 통계, 8개 작은 창)에
//!    치우침 보정을 곱해 계속 따라간다 — 배경 소리가 커지거나 작아져도 맞춘다. 단 프로파일에서 ±12 dB 밖으로는 가지 않고,
//!    탐색 뒤 1.5초 동안(최솟값이 다 차기 전)은 프로파일을 쓴다.
//!
//! 채널마다 따로 처리하며 지연은 창 길이의 절반이지만 끝에서 비워 내므로 길이는 입력과 같다.

use std::f32::consts::PI;
use std::path::Path;
use std::sync::Arc;

use anyhow::{bail, Result};
use realfft::num_complex::Complex;
use realfft::{ComplexToReal, RealFftPlanner, RealToComplex};

use super::source::Source;

/// FFT 창 길이 (프레임). 44.1 kHz에서 약 23 ms — 말소리의 시간 해상도에 맞는다.
pub const FRAME: usize = 1024;
pub const HOP: usize = FRAME / 2;
/// 주파수 칸 수. 노이즈 프로파일의 길이.
pub const BINS: usize = FRAME / 2 + 1;

/// 프로파일에 쓸 가장 조용한 창의 비율.
const QUIET_FRACTION: f32 = 0.10;
/// 이보다 작은 창(약 -100 dBFS 미만)은 디지털 무음으로 보고 노이즈 추정에서 뺀다.
const SILENCE_ENERGY: f32 = 1e-10;

/// 제곱근 Hann 창 (분석·합성에 같이 쓰면 50% 겹침에서 제곱의 합이 1이다).
fn window() -> Vec<f32> {
    (0..FRAME).map(|i| (PI * i as f32 / FRAME as f32).sin()).collect()
}

/// 파일을 모노로 섞어 [FRAME]길이 창을 [HOP]씩 옮겨 가며 [f]에 준다.
fn for_each_frame(path: &Path, f: impl FnMut(&[f32])) -> Result<()> {
    for_each_frame_in(path, 0, None, f)
}

/// [for_each_frame]인데 프레임 [start]부터 [frames]프레임까지만 (None이면 끝까지).
fn for_each_frame_in(path: &Path, start: u64, frames: Option<u64>, mut f: impl FnMut(&[f32])) -> Result<()> {
    let mut source = Source::open(path)?;
    if start > 0 {
        source.seek_frame(start)?;
    }
    let mut left = frames.unwrap_or(u64::MAX);
    let mut pending: Vec<f32> = Vec::with_capacity(FRAME * 2);
    let mut buf = Vec::new();
    while left > 0 {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            return Ok(());
        }
        let (pairs, _) = buf.as_chunks::<2>();
        for frame in pairs.iter().take(left.min(pairs.len() as u64) as usize) {
            pending.push((frame[0] + frame[1]) * 0.5);
            if pending.len() == FRAME {
                f(&pending);
                pending.drain(..HOP);
            }
        }
        left = left.saturating_sub(pairs.len() as u64);
    }
    Ok(())
}

/// 사용자가 노이즈라고 고른 구간(프레임 [start]부터 [frames]개)의 평균 전력 (길이 [BINS]).
/// 파일에서 자동으로 고르는 [estimate]와 달리 구간 안의 창을 전부 쓴다 (디지털 무음만 뺀다).
pub fn estimate_range(path: &Path, start: u64, frames: u64) -> Result<Vec<f32>> {
    let fft = RealFftPlanner::<f32>::new().plan_fft_forward(FRAME);
    let w = window();
    let mut input = fft.make_input_vec();
    let mut output = fft.make_output_vec();
    let mut scratch = fft.make_scratch_vec();
    let mut sum = vec![0.0f64; BINS];
    let mut count = 0u32;
    for_each_frame_in(path, start, Some(frames), |frame| {
        if frame.iter().map(|s| s * s).sum::<f32>() / FRAME as f32 <= SILENCE_ENERGY {
            return;
        }
        for ((dst, &s), &w) in input.iter_mut().zip(frame).zip(&w) {
            *dst = s * w;
        }
        if fft.process_with_scratch(&mut input, &mut output, &mut scratch).is_ok() {
            for (acc, c) in sum.iter_mut().zip(&output) {
                *acc += c.norm_sqr() as f64;
            }
            count += 1;
        }
    })?;
    if count == 0 {
        bail!("the selection is too short or silent to measure noise from");
    }
    Ok(sum.into_iter().map(|s| (s / count as f64) as f32).collect())
}

/// 파일에서 노이즈 프로파일(칸마다 평균 전력, 길이 [BINS])을 구한다.
/// 소리가 끊기지 않고 노이즈 위에 계속 얹힌 파일은 가장 조용한 부분이 노이즈보다 클 수 있다 — 그만큼 덜 줄인다.
pub fn estimate(path: &Path) -> Result<Vec<f32>> {
    // 1차: 창마다 에너지.
    let mut energies = Vec::new();
    for_each_frame(path, |frame| {
        energies.push(frame.iter().map(|s| s * s).sum::<f32>() / FRAME as f32);
    })?;
    let mut audible: Vec<f32> = energies.iter().copied().filter(|e| *e > SILENCE_ENERGY).collect();
    if audible.is_empty() {
        bail!("no sound to estimate noise from");
    }
    let k = ((audible.len() as f32 * QUIET_FRACTION) as usize).min(audible.len() - 1);
    let threshold = *audible.select_nth_unstable_by(k, f32::total_cmp).1;

    // 2차: 가장 조용한 창만 FFT해 전력을 평균한다.
    let fft = RealFftPlanner::<f32>::new().plan_fft_forward(FRAME);
    let w = window();
    let mut input = fft.make_input_vec();
    let mut output = fft.make_output_vec();
    let mut scratch = fft.make_scratch_vec();
    let mut sum = vec![0.0f64; BINS];
    let mut count = 0u32;
    let mut index = 0usize;
    for_each_frame(path, |frame| {
        let energy = energies.get(index).copied().unwrap_or(f32::MAX);
        index += 1;
        if energy <= SILENCE_ENERGY || energy > threshold {
            return;
        }
        for ((dst, &s), &w) in input.iter_mut().zip(frame).zip(&w) {
            *dst = s * w;
        }
        if fft.process_with_scratch(&mut input, &mut output, &mut scratch).is_ok() {
            for (acc, c) in sum.iter_mut().zip(&output) {
                *acc += c.norm_sqr() as f64;
            }
            count += 1;
        }
    })?;
    if count == 0 {
        bail!("no sound to estimate noise from");
    }
    Ok(sum.into_iter().map(|s| (s / count as f64) as f32).collect())
}

/// 결정 지향 추정에서 앞 창 추정에 주는 무게.
const DD_ALPHA: f32 = 0.98;
/// 사전 SNR의 아래쪽 한계 (−25 dB).
const XI_MIN: f32 = 0.003_162;
/// 노이즈 추적: 칸별 전력을 매끄럽게 하는 시간 상수 (초). 44.1 kHz에서 창마다 0.85쯤.
const TRACK_SMOOTH_SECONDS: f32 = 0.07;
/// 노이즈 추적: 최솟값을 보는 길이 (초)와 그 길이를 나누는 작은 창 수.
const TRACK_SECONDS: f32 = 1.5;
const TRACK_SUBWINDOWS: usize = 8;
/// 따라간 노이즈가 프로파일에서 벗어날 수 있는 폭 (±12 dB, 전력 배).
const TRACK_RANGE: f32 = 15.85;

/// 매끄럽게 한 전력의 1.5초 최솟값을 평균으로 되돌리는 배수. 창 간격·매끄럽게 하는 정도가 샘플레이트로 정해지므로
/// 샘플레이트의 식이다 — 정상 흰 잡음으로 16·44.1·48·96 kHz에서 잰 값(2.97·2.07·2.02·1.67)에 맞췄다 (테스트).
fn bias_for(rate: u32) -> f32 {
    1.0 + 1.966 * (16_000.0 / rate.max(1) as f32).powf(0.6)
}

/// 칸마다 노이즈를 따라가는 최소 통계 추적기.
#[derive(Default)]
struct Tracker {
    /// 작은 창 하나에 드는 STFT 창 수.
    per_sub: usize,
    /// 매끄럽게 하는 계수 (창마다).
    smoothing: f32,
    /// 최솟값은 평균보다 낮다 — 정상 잡음에서 평균과 맞도록 곱하는 값 (최솟값을 보는 창 수에 따라 다르다).
    bias: f32,
    /// 매끄럽게 한 전력.
    smooth: Vec<f32>,
    /// 지금 작은 창 안의 최솟값.
    current: Vec<f32>,
    /// 지난 작은 창들의 최솟값 ([TRACK_SUBWINDOWS] × [BINS], 고리).
    past: Vec<f32>,
    /// 다음에 쓸 고리 자리.
    slot: usize,
    /// 지금 작은 창에 든 창 수.
    filled: usize,
    /// 탐색 뒤 지난 작은 창 수 (다 차면 따라간 값을 쓴다).
    windows: usize,
}

impl Tracker {
    fn fresh(profile: &[f32], rate: u32) -> Tracker {
        let hop_sec = HOP as f32 / rate.max(1) as f32;
        let per_sub = ((TRACK_SECONDS / hop_sec / TRACK_SUBWINDOWS as f32).round() as usize).max(1);
        Tracker {
            per_sub,
            smoothing: (-hop_sec / TRACK_SMOOTH_SECONDS).exp(),
            bias: bias_for(rate),
            smooth: profile.to_vec(),
            current: vec![f32::MAX; BINS],
            past: vec![f32::MAX; BINS * TRACK_SUBWINDOWS],
            slot: 0,
            filled: 0,
            windows: 0,
        }
    }

    /// 이번 창의 전력 [power]를 넣고, 칸마다 쓸 노이즈를 [noise]에 적는다.
    fn update(&mut self, power: &[f32], profile: &[f32], noise: &mut [f32]) {
        let a = self.smoothing;
        for ((s, m), &x) in self.smooth.iter_mut().zip(self.current.iter_mut()).zip(power) {
            *s = a * *s + (1.0 - a) * x;
            *m = m.min(*s);
        }
        self.filled += 1;
        if self.filled >= self.per_sub {
            let at = self.slot * BINS;
            self.past[at..at + BINS].copy_from_slice(&self.current);
            self.current.fill(f32::MAX);
            self.slot = (self.slot + 1) % TRACK_SUBWINDOWS;
            self.filled = 0;
            self.windows += 1;
        }
        let ready = self.windows >= TRACK_SUBWINDOWS;
        for b in 0..BINS {
            noise[b] = if ready {
                let mut m = self.current[b];
                for k in 0..TRACK_SUBWINDOWS {
                    m = m.min(self.past[k * BINS + b]);
                }
                let pr = profile[b];
                (m * self.bias).clamp(pr / TRACK_RANGE, pr * TRACK_RANGE)
            } else {
                profile[b]
            };
        }
    }
}

#[derive(Default)]
struct Channel {
    /// 아직 창을 못 채운 입력.
    input: Vec<f32>,
    /// 겹쳐 더하는 중인 출력 (길이 [FRAME]).
    overlap: Vec<f32>,
    /// 앞 창의 깨끗한 소리 전력 추정 (G²·|Y|²) — 결정 지향 추정에 쓴다.
    clean: Vec<f32>,
    tracker: Tracker,
    /// 지금 쓰는 칸별 노이즈 전력.
    noise: Vec<f32>,
}

impl Channel {
    fn fresh(profile: &[f32], rate: u32) -> Channel {
        // 앞에 HOP만큼 0을 둬야 파일의 처음도 두 창이 겹쳐 덮는다.
        Channel {
            input: vec![0.0; HOP],
            overlap: vec![0.0; FRAME],
            clean: vec![0.0; BINS],
            tracker: Tracker::fresh(profile, rate),
            noise: profile.to_vec(),
        }
    }
}

/// 스테레오(인터리브) 스트림에 노이즈 감소를 거는 필터. 탐색하면 [reset]한다.
pub struct Denoiser {
    fwd: Arc<dyn RealToComplex<f32>>,
    inv: Arc<dyn ComplexToReal<f32>>,
    window: Vec<f32>,
    /// 노이즈 프로파일 (칸별 전력).
    profile: Vec<f32>,
    /// 노이즈를 이만큼 크게 본다 (강도). 클수록 많이 줄인다.
    over: f32,
    rate: u32,
    /// 이득의 아래쪽 한계 (선형).
    floor: f32,
    channels: [Channel; 2],
    // 작업 공간
    time: Vec<f32>,
    spec: Vec<Complex<f32>>,
    raw: Vec<f32>,
    fwd_scratch: Vec<Complex<f32>>,
    inv_scratch: Vec<Complex<f32>>,
    /// 앞에 둔 0 때문에 버릴 출력 프레임 수.
    skip: usize,
    in_frames: u64,
    out_frames: u64,
}

impl Denoiser {
    /// [noise]는 [estimate]가 준 길이 [BINS]의 전력. [strength]는 0..=1 (클수록 많이 줄인다).
    /// [rate]는 소리의 샘플레이트 (노이즈 추적 길이를 초로 맞춘다). 프로파일 길이가 맞지 않으면 `None`.
    pub fn new(noise: Vec<f32>, strength: f32, rate: u32) -> Option<Denoiser> {
        if noise.len() != BINS {
            return None;
        }
        let s = strength.clamp(0.0, 1.0);
        let mut planner = RealFftPlanner::<f32>::new();
        let fwd = planner.plan_fft_forward(FRAME);
        let inv = planner.plan_fft_inverse(FRAME);
        Some(Denoiser {
            window: window(),
            channels: [Channel::fresh(&noise, rate), Channel::fresh(&noise, rate)],
            profile: noise,
            over: 1.0 + 2.0 * s,
            rate,
            floor: 10f32.powf(-(6.0 + 24.0 * s) / 20.0),
            time: fwd.make_input_vec(),
            spec: fwd.make_output_vec(),
            raw: vec![0.0; BINS],
            fwd_scratch: fwd.make_scratch_vec(),
            inv_scratch: inv.make_scratch_vec(),
            fwd,
            inv,
            skip: HOP,
            in_frames: 0,
            out_frames: 0,
        })
    }

    /// 새 위치에서 다시 시작한다 (탐색 뒤).
    pub fn reset(&mut self) {
        self.channels = [Channel::fresh(&self.profile, self.rate), Channel::fresh(&self.profile, self.rate)];
        self.skip = HOP;
        self.in_frames = 0;
        self.out_frames = 0;
    }

    /// 스테레오 인터리브 [input]을 처리해 나온 만큼 [out] 뒤에 붙인다 (지연 때문에 입력보다 적게 나올 수 있다).
    pub fn process(&mut self, input: &[f32], out: &mut Vec<f32>) {
        self.in_frames += (input.len() / 2) as u64;
        self.feed(input, out);
    }

    /// 스트림이 끝났다: 남은 것을 비워 내 총 길이를 입력과 맞춘다.
    pub fn flush(&mut self, out: &mut Vec<f32>) {
        let start = out.len();
        self.feed(&vec![0.0; FRAME * 2], out);
        let excess = self.out_frames.saturating_sub(self.in_frames) as usize;
        out.truncate(out.len().saturating_sub(excess * 2).max(start));
        self.out_frames = self.in_frames;
    }

    fn feed(&mut self, input: &[f32], out: &mut Vec<f32>) {
        let (frames, _) = input.as_chunks::<2>();
        for frame in frames {
            self.channels[0].input.push(frame[0]);
            self.channels[1].input.push(frame[1]);
        }
        let mut left = [0.0f32; HOP];
        let mut right = [0.0f32; HOP];
        while self.channels[0].input.len() >= FRAME {
            self.frame(0, &mut left);
            self.frame(1, &mut right);
            for i in self.skip.min(HOP)..HOP {
                out.push(left[i]);
                out.push(right[i]);
                self.out_frames += 1;
            }
            self.skip = self.skip.saturating_sub(HOP);
        }
    }

    /// 채널 [c]의 다음 창 하나를 처리하고 완성된 [HOP]개를 [emit]에 쓴다.
    fn frame(&mut self, c: usize, emit: &mut [f32; HOP]) {
        let mut ch = std::mem::take(&mut self.channels[c]);
        for ((t, &s), &w) in self.time.iter_mut().zip(&ch.input[..FRAME]).zip(&self.window) {
            *t = s * w;
        }
        // 실패할 수 없는 크기이므로 결과는 무시한다.
        let _ = self.fwd.process_with_scratch(&mut self.time, &mut self.spec, &mut self.fwd_scratch);

        for (p, c) in self.raw.iter_mut().zip(&self.spec) {
            *p = c.norm_sqr();
        }
        ch.tracker.update(&self.raw, &self.profile, &mut ch.noise);
        for b in 0..BINS {
            let p = self.raw[b];
            let n = (self.over * ch.noise[b]).max(1e-20);
            // 사후 SNR γ = |Y|²/N, 사전 SNR ξ = 앞 창 추정과 지금 창(γ − 1)을 섞은 값 → 위너 이득 ξ/(1+ξ).
            let post = p / n;
            let xi = (DD_ALPHA * ch.clean[b] / n + (1.0 - DD_ALPHA) * (post - 1.0).max(0.0)).max(XI_MIN);
            let g = (xi / (1.0 + xi)).max(self.floor);
            ch.clean[b] = g * g * p;
            self.spec[b] *= g;
        }

        let _ = self.inv.process_with_scratch(&mut self.spec, &mut self.time, &mut self.inv_scratch);
        let norm = 1.0 / FRAME as f32;
        for ((o, &t), &w) in ch.overlap.iter_mut().zip(&self.time).zip(&self.window) {
            *o += t * w * norm;
        }
        emit.copy_from_slice(&ch.overlap[..HOP]);
        ch.overlap.copy_within(HOP.., 0);
        ch.overlap[HOP..].fill(0.0);
        ch.input.drain(..HOP);
        self.channels[c] = ch;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 결정적인 흰 잡음 (-1..1).
    fn white(n: usize, seed: u32) -> f32 {
        let mut x = (n as u32).wrapping_mul(2654435761).wrapping_add(seed);
        x ^= x >> 15;
        x = x.wrapping_mul(2246822519);
        x ^= x >> 13;
        x = x.wrapping_mul(3266489917);
        x ^= x >> 16;
        x as f32 / u32::MAX as f32 * 2.0 - 1.0
    }

    /// 모노 [x]의 창마다 칸별 전력 (분석 창 그대로).
    fn powers(x: &[f32]) -> Vec<Vec<f32>> {
        let fft = RealFftPlanner::<f32>::new().plan_fft_forward(FRAME);
        let w = window();
        let (mut input, mut output) = (fft.make_input_vec(), fft.make_output_vec());
        x.windows(FRAME)
            .step_by(HOP)
            .map(|f| {
                for ((d, &s), &w) in input.iter_mut().zip(f).zip(&w) {
                    *d = s * w;
                }
                fft.process(&mut input, &mut output).unwrap();
                output.iter().map(|c| c.norm_sqr()).collect()
            })
            .collect()
    }

    fn mean_profile(x: &[f32]) -> Vec<f32> {
        let p = powers(x);
        (0..BINS).map(|b| p.iter().map(|f| f[b]).sum::<f32>() / p.len() as f32).collect()
    }

    /// 모노를 두 채널에 넣어 처리한 뒤 왼쪽만.
    fn run(x: &[f32], profile: Vec<f32>, strength: f32, rate: u32) -> Vec<f32> {
        let mut d = Denoiser::new(profile, strength, rate).unwrap();
        let stereo: Vec<f32> = x.iter().flat_map(|&s| [s, s]).collect();
        let mut out = Vec::new();
        for chunk in stereo.chunks(2 * 700) {
            d.process(chunk, &mut out);
        }
        d.flush(&mut out);
        out.as_chunks::<2>().0.iter().map(|f| f[0]).collect()
    }

    fn rms(x: &[f32]) -> f32 {
        (x.iter().map(|s| s * s).sum::<f32>() / x.len() as f32).sqrt()
    }

    /// 남은 잡음의 스펙트로그램에서 칸 값(dB)이 고르게 퍼진 정도: 띄엄띄엄 솟은 칸("물방울")이 많으면 커진다.
    /// 흰 잡음 그대로면 약 5.6 dB.
    fn spikiness_db(x: &[f32]) -> f32 {
        let v: Vec<f32> = powers(x).iter().flat_map(|f| f[4..BINS - 4].iter().map(|p| 10.0 * p.max(1e-30).log10()).collect::<Vec<_>>()).collect();
        let m = v.iter().sum::<f32>() / v.len() as f32;
        (v.iter().map(|d| (d - m).powi(2)).sum::<f32>() / v.len() as f32).sqrt()
    }

    #[test]
    fn residual_noise_stays_smooth_instead_of_turning_into_bubbles() {
        let rate = 16_000;
        let x: Vec<f32> = (0..rate as usize * 4).map(|n| white(n, 7) * 0.05).collect();
        let profile = mean_profile(&x);
        let y = run(&x, profile, 0.5, rate);
        let (a, b) = (rate as usize, rate as usize * 4);
        let cut = 20.0 * (rms(&x[a..b]) / rms(&y[a..b])).log10();
        let spiky = spikiness_db(&y[a..b]);
        // 스펙트럼 감산(예전)은 13.5 dB를 줄이고 남은 잡음이 6.8 dB로 거칠어졌다 (물방울 소리).
        assert!(cut > 16.0, "noise reduced by only {cut:.1} dB");
        assert!(spiky < spikiness_db(&x[a..b]) + 0.3, "residual noise got bubbly: {spiky:.2} dB");
    }

    /// [x]의 [from..to]초에서 [hz] 사인의 진폭.
    fn tone_amp(x: &[f32], rate: u32, hz: f32, from: f32, to: f32) -> f32 {
        let (a, b) = ((from * rate as f32) as usize, (to * rate as f32) as usize);
        let w = std::f32::consts::TAU * hz / rate as f32;
        let (mut re, mut im) = (0f64, 0f64);
        for (n, &v) in x[a..b].iter().enumerate() {
            re += (v * (w * (a + n) as f32).cos()) as f64;
            im += (v * (w * (a + n) as f32).sin()) as f64;
        }
        (2.0 * (re * re + im * im).sqrt() / (b - a) as f64) as f32
    }

    #[test]
    fn follows_background_noise_that_gets_louder() {
        // 앞 3초는 잡음 0.01, 뒤 5초는 0.03 (+9.5 dB). 프로파일은 앞에서만 쟀다.
        let rate = 16_000;
        let x: Vec<f32> = (0..rate as usize * 8).map(|n| white(n, 3) * if n < rate as usize * 3 { 0.01 } else { 0.03 }).collect();
        let profile = mean_profile(&x[..rate as usize * 3]);
        let y = run(&x, profile, 0.5, rate);
        let (a, b) = (rate as usize * 6, rate as usize * 8);
        let cut = 20.0 * (rms(&x[a..b]) / rms(&y[a..b])).log10();
        // 따라가지 않으면 커진 잡음을 말소리로 보고 거의 줄이지 않는다 (약 1 dB).
        assert!(cut > 14.0, "louder noise reduced by only {cut:.1} dB");
    }

    #[test]
    fn follows_background_noise_that_gets_quieter_and_spares_quiet_speech() {
        // 앞 3초는 잡음 0.04, 뒤 6초는 0.01 (−12 dB)에 작은 1 kHz 소리(0.002)가 0.25초 켜지고 0.5초 쉰다 (말소리처럼).
        // 48 kHz (창 간격 약 11 ms): 결정 지향 추정은 소리가 시작되면 창 몇 개(수십 ms)에 걸쳐 이득을 올린다.
        let rate = 48_000;
        let r = rate as usize;
        let on = |n: usize| n >= 3 * r && (n - 3 * r) % (r * 3 / 4) < r / 4;
        let x: Vec<f32> = (0..r * 9)
            .map(|n| {
                let noise = white(n, 11) * if n < 3 * r { 0.04 } else { 0.01 };
                let tone = if on(n) { 0.002 * (std::f32::consts::TAU * 1000.0 * n as f32 / rate as f32).sin() } else { 0.0 };
                noise + tone
            })
            .collect();
        let profile = mean_profile(&x[..3 * r]);
        let y = run(&x, profile, 0.5, rate);
        // 뒤쪽 소리 덩어리들 (첫 덩어리 = 6.75초부터).
        let mut kept = Vec::new();
        for k in 5..8 {
            let from = 3.0 + 0.75 * k as f32 + 0.05;
            kept.push(20.0 * (tone_amp(&y, rate, 1000.0, from, from + 0.15) / 0.002).log10());
        }
        // 따라가지 않으면 예전 큰 잡음 기준이라 이 소리를 바닥(−18 dB)까지 지운다. 따라가면 −3.5 dB쯤
        // (광대역 SNR −12 dB의 아주 작은 소리라 위너 이득이 조금 줄인다).
        for k in kept {
            assert!(k > -6.0, "quiet tone lost {k:.1} dB");
        }
    }

    #[test]
    fn the_tracked_noise_settles_on_the_real_level() {
        // 프로파일이 실제보다 6 dB 크게 잡혀도 1.5초 뒤에는 실제 잡음 수준으로 맞춘다 (치우침 보정 확인).
        for rate in [16_000u32, 44_100, 48_000, 96_000] {
            let x: Vec<f32> = (0..rate as usize * 6).map(|n| white(n, 5) * 0.03).collect();
            let truth = mean_profile(&x);
            let profile: Vec<f32> = truth.iter().map(|p| p * 4.0).collect();
            let mut t = Tracker::fresh(&profile, rate);
            let mut noise = vec![0.0; BINS];
            let mut ratios = Vec::new();
            for (i, p) in powers(&x).iter().enumerate() {
                t.update(p, &profile, &mut noise);
                if i * HOP > rate as usize * 2 {
                    let est: f32 = noise[4..BINS - 4].iter().sum();
                    let real: f32 = truth[4..BINS - 4].iter().sum();
                    ratios.push(est / real);
                }
            }
            let mean = 10.0 * (ratios.iter().sum::<f32>() / ratios.len() as f32).log10();
            assert!(mean.abs() < 0.5, "{rate}: tracked noise is off by {mean:.2} dB");
        }
    }
}
