//! 노이즈 감소: 스펙트럼 감산(스펙트럼 게이팅).
//!
//! 1. [`estimate`]가 파일에서 가장 조용한 구간(에너지 하위 10%의 창)을 노이즈로 보고 주파수 칸마다 평균 전력(노이즈 프로파일)을 구한다.
//! 2. [`Denoiser`]가 재생 중에 스트리밍 STFT(제곱근 Hann 창, 50% 겹침)로 칸마다 `1 - α·노이즈/전력`의 제곱근을 이득으로 곱한다.
//!    이득은 주파수·시간으로 매끄럽게 하고 바닥(`floor`)을 둬서 "물방울 소리"(musical noise)를 줄인다.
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

#[derive(Default)]
struct Channel {
    /// 아직 창을 못 채운 입력.
    input: Vec<f32>,
    /// 겹쳐 더하는 중인 출력 (길이 [FRAME]).
    overlap: Vec<f32>,
    /// 직전 창의 칸별 이득.
    gains: Vec<f32>,
}

impl Channel {
    fn fresh() -> Channel {
        // 앞에 HOP만큼 0을 둬야 파일의 처음도 두 창이 겹쳐 덮는다.
        Channel { input: vec![0.0; HOP], overlap: vec![0.0; FRAME], gains: vec![1.0; BINS] }
    }
}

/// 스테레오(인터리브) 스트림에 노이즈 감소를 거는 필터. 탐색하면 [reset]한다.
pub struct Denoiser {
    fwd: Arc<dyn RealToComplex<f32>>,
    inv: Arc<dyn ComplexToReal<f32>>,
    window: Vec<f32>,
    noise: Vec<f32>,
    /// 과감산 계수 (노이즈 전력에 곱한다).
    alpha: f32,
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
    /// 프로파일 길이가 맞지 않으면 `None`.
    pub fn new(noise: Vec<f32>, strength: f32) -> Option<Denoiser> {
        if noise.len() != BINS {
            return None;
        }
        let s = strength.clamp(0.0, 1.0);
        let mut planner = RealFftPlanner::<f32>::new();
        let fwd = planner.plan_fft_forward(FRAME);
        let inv = planner.plan_fft_inverse(FRAME);
        Some(Denoiser {
            window: window(),
            noise,
            alpha: 1.0 + 2.0 * s,
            floor: 10f32.powf(-(6.0 + 24.0 * s) / 20.0),
            channels: [Channel::fresh(), Channel::fresh()],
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
        self.channels = [Channel::fresh(), Channel::fresh()];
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

        for (b, g) in self.raw.iter_mut().enumerate() {
            let p = self.spec[b].norm_sqr();
            *g = if p > 1e-20 { ((p - self.alpha * self.noise[b]) / p).max(0.0).sqrt() } else { 0.0 };
        }
        for b in 0..BINS {
            // 주파수 이웃과 섞어 매끄럽게 → 시간으로는 올라갈 땐 빠르게(한 창 만에 대부분), 내려갈 땐 천천히.
            let lo = self.raw[b.saturating_sub(1)];
            let hi = self.raw[(b + 1).min(BINS - 1)];
            let smooth = 0.25 * lo + 0.5 * self.raw[b] + 0.25 * hi;
            let prev = ch.gains[b];
            let g = if smooth > prev { 0.3 * prev + 0.7 * smooth } else { 0.6 * prev + 0.4 * smooth };
            ch.gains[b] = g;
            self.spec[b] *= g.clamp(self.floor, 1.0);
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
