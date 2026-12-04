//! AI 음성 노이즈 제거: RNNoise(Xiph, BSD-3)의 Rust 포트 nnnoiseless(BSD-3)를 필터 단계([`Effect`])로 건다.
//!
//! RNNoise는 48 kHz·480프레임(10 ms) 단위로 도는 작은 GRU 모델(가중치는 크레이트에 들어 있다)이라 CPU로 실시간이 된다.
//! 말소리를 남기고 나머지(팬·키보드·거리 소음 등)를 줄이며, 노이즈 프로파일이 필요 없다 — 대신 음악은 망가뜨린다.
//!
//! 흐름: 입력(체인 샘플레이트, 스테레오) → (48 kHz가 아니면 rubato로 48 kHz) → 480프레임 덩어리마다 채널별 RNNoise →
//! 원음과 [amount]로 섞기 → (원래 샘플레이트로) → 출력 FIFO. 출력 FIFO에 미리 무음을 채워 두어 한 프레임 넣고 한 프레임
//! 빼는 흐름을 지키고, 그만큼과 모델·리샘플러 지연을 더한 값이 [`Effect::latency`]다 (`Chain::process_offline`·내보내기가
//! 앞을 버려 길이를 맞춘다; 재생 미리듣기에서는 그만큼 늦게 들린다 — 48 kHz에서 약 20 ms).
//!
//! 재생 미리듣기는 출력 콜백에서 이 효과를 부르므로 `process`·`reset`은 할당하지 않는다: 버퍼는 만들 때 최대 크기로 잡고,
//! 덩어리를 다 모으는 즉시 처리해 FIFO가 그 크기를 넘지 않는다. 단 nnnoiseless가 쓰는 easyfft는 FFT 계획·작업 버퍼를
//! **스레드마다 처음 한 번** 만들어 둔다 — 콜백 스레드에서 첫 덩어리 때 한 번 할당이 일어나고 그 뒤로는 없다.
//! `reset`(탐색 뒤)은 FIFO와 리샘플러만 비우고 모델 상태는 그대로 이어 간다(새로 만들면 할당이다; 상태는 수백 ms 안에 맞춰진다).

use std::collections::VecDeque;

use anyhow::{anyhow, bail, Result};
use nnnoiseless::DenoiseState;
use rubato::audioadapter_buffers::direct::InterleavedSlice;
use rubato::{Async, FixedAsync, Resampler as _, SincInterpolationParameters, SincInterpolationType, WindowFunction};

use super::filters::Effect;

const CHANNELS: usize = 2;
/// RNNoise가 도는 샘플레이트.
pub const MODEL_RATE: u32 = 48_000;
/// 한 번에 처리하는 프레임 (10 ms).
const FRAME: usize = DenoiseState::FRAME_SIZE;
/// RNNoise 출력은 입력보다 한 덩어리 늦다 (겹쳐 더하기 합성).
const MODEL_DELAY: usize = FRAME;
/// nnnoiseless는 16비트 정수 범위의 f32를 받는다.
const SCALE: f32 = 32768.0;

pub struct AiDenoise {
    states: [Box<DenoiseState<'static>>; CHANNELS],
    /// 1이면 모델 출력만, 0이면 원음(같은 지연)만.
    amount: f32,
    /// 48 kHz가 아닐 때: 입력 → 48 kHz (출력 고정 480프레임), 48 kHz → 원래 (입력 고정 480프레임).
    up: Option<Async<f32>>,
    down: Option<Async<f32>>,
    /// 다음 처리까지 모으는 입력 (체인 샘플레이트, 인터리브). 길이는 늘 한 덩어리 이하.
    pending: Vec<f32>,
    /// 48 kHz 한 덩어리 (인터리브).
    model_in: Vec<f32>,
    model_out: Vec<f32>,
    /// 원래 샘플레이트로 되돌린 한 덩어리.
    back: Vec<f32>,
    /// 채널별 작업 버퍼.
    ch_in: [f32; FRAME],
    ch_out: [f32; FRAME],
    /// 앞 덩어리의 입력 (원음 섞기용 — 모델 출력과 같은 지연).
    dry: [[f32; FRAME]; CHANNELS],
    out: VecDeque<[f32; CHANNELS]>,
    /// 출력 FIFO에 미리 채우는 프레임.
    prefill: usize,
    latency: usize,
}

impl AiDenoise {
    /// [rate]는 체인의 샘플레이트, [amount]는 0..1 (모델 출력의 비율).
    pub fn new(rate: u32, amount: f32) -> Result<Self> {
        if !(amount.is_finite() && (0.0..=1.0).contains(&amount)) {
            bail!("amount {amount} is out of range (0 .. 1)");
        }
        if !(8_000..=384_000).contains(&rate) {
            bail!("sample rate {rate} Hz is not supported");
        }
        let (up, down) = if rate == MODEL_RATE {
            (None, None)
        } else {
            let params = SincInterpolationParameters::new(128, WindowFunction::BlackmanHarris2)
                .oversampling_factor(128)
                .interpolation(SincInterpolationType::Cubic);
            let ratio = MODEL_RATE as f64 / rate as f64;
            let up = Async::<f32>::new_sinc(ratio, 1.0, &params, FRAME, CHANNELS, FixedAsync::Output)
                .map_err(|e| anyhow!("resampler: {e}"))?;
            let down = Async::<f32>::new_sinc(1.0 / ratio, 1.0, &params, FRAME, CHANNELS, FixedAsync::Input)
                .map_err(|e| anyhow!("resampler: {e}"))?;
            (Some(up), Some(down))
        };
        let in_max = up.as_ref().map_or(FRAME, |r| r.input_frames_max());
        let back_max = down.as_ref().map_or(FRAME, |r| r.output_frames_max());
        // 첫 결과가 나오기 전까지(최대 한 입력 덩어리) 내보낼 무음 + 덩어리마다 ±1프레임 흔들림의 여유.
        let prefill = in_max + 4;
        let model_lat = match (&up, &down) {
            (Some(u), Some(d)) => {
                let r = rate as f64 / MODEL_RATE as f64;
                ((u.output_delay() + MODEL_DELAY) as f64 * r).round() as usize + d.output_delay()
            }
            _ => MODEL_DELAY,
        };
        let mut s = Self {
            states: [DenoiseState::new(), DenoiseState::new()],
            amount,
            up,
            down,
            pending: Vec::with_capacity(in_max * CHANNELS),
            model_in: vec![0.0; FRAME * CHANNELS],
            model_out: vec![0.0; FRAME * CHANNELS],
            back: vec![0.0; back_max * CHANNELS],
            ch_in: [0.0; FRAME],
            ch_out: [0.0; FRAME],
            dry: [[0.0; FRAME]; CHANNELS],
            out: VecDeque::with_capacity(prefill + back_max + 8),
            prefill,
            latency: prefill + model_lat,
        };
        s.reset();
        Ok(s)
    }

    /// 입력 덩어리가 찼으면 처리해 출력 FIFO에 붙인다.
    fn run_chunk(&mut self) {
        // 1) 48 kHz 한 덩어리로.
        match self.up.as_mut() {
            Some(up) => {
                let need = up.input_frames_next();
                if self.pending.len() < need * CHANNELS {
                    return;
                }
                let (Ok(inp), Ok(mut outa)) = (
                    InterleavedSlice::new(&self.pending[..need * CHANNELS], CHANNELS, need),
                    InterleavedSlice::new_mut(&mut self.model_in, CHANNELS, FRAME),
                ) else {
                    return;
                };
                if up.process_into_buffer(&inp, &mut outa, None).is_err() {
                    self.pending.clear();
                    return;
                }
                self.pending.clear();
            }
            None => {
                if self.pending.len() < FRAME * CHANNELS {
                    return;
                }
                self.model_in.copy_from_slice(&self.pending);
                self.pending.clear();
            }
        }
        // 2) 채널마다 RNNoise, 앞 덩어리의 원음과 섞는다.
        let a = self.amount;
        for ch in 0..CHANNELS {
            for (i, x) in self.ch_in.iter_mut().enumerate() {
                *x = self.model_in[i * CHANNELS + ch] * SCALE;
            }
            if a > 0.0 {
                self.states[ch].process_frame(&mut self.ch_out, &self.ch_in);
            } else {
                self.ch_out.fill(0.0);
            }
            let dry = &mut self.dry[ch];
            for (i, (w, d)) in self.ch_out.iter().zip(dry.iter()).enumerate() {
                self.model_out[i * CHANNELS + ch] = (a * w + (1.0 - a) * d) / SCALE;
            }
            dry.copy_from_slice(&self.ch_in);
        }
        // 3) 원래 샘플레이트로 되돌려 FIFO에.
        let written = match self.down.as_mut() {
            Some(down) => {
                let max = down.output_frames_max();
                let (Ok(inp), Ok(mut outa)) = (
                    InterleavedSlice::new(&self.model_out[..], CHANNELS, FRAME),
                    InterleavedSlice::new_mut(&mut self.back, CHANNELS, max),
                ) else {
                    return;
                };
                match down.process_into_buffer(&inp, &mut outa, None) {
                    Ok((_, w)) => w,
                    Err(_) => return,
                }
            }
            None => {
                self.back.copy_from_slice(&self.model_out);
                FRAME
            }
        };
        for f in self.back[..written * CHANNELS].as_chunks::<CHANNELS>().0 {
            // 자리를 넘으면(있을 수 없지만) 버린다 — 콜백에서 늘리지 않는다.
            if self.out.len() < self.out.capacity() {
                self.out.push_back(*f);
            }
        }
    }
}

impl Effect for AiDenoise {
    fn process(&mut self, buf: &mut [f32]) {
        for frame in buf.as_chunks_mut::<CHANNELS>().0 {
            self.pending.extend_from_slice(frame);
            self.run_chunk();
            let y = self.out.pop_front().unwrap_or([0.0; CHANNELS]);
            *frame = y;
        }
    }

    fn reset(&mut self) {
        self.pending.clear();
        self.out.clear();
        self.out.extend(std::iter::repeat_n([0.0; CHANNELS], self.prefill));
        self.dry = [[0.0; FRAME]; CHANNELS];
        if let Some(r) = self.up.as_mut() {
            r.reset();
        }
        if let Some(r) = self.down.as_mut() {
            r.reset();
        }
    }

    fn latency(&self) -> usize {
        self.latency
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f64::consts::PI;

    /// 말소리 비슷한 소리: 150 Hz 기본음과 배음 (모음), 0.5초마다 켜고 끄기.
    fn voice(rate: u32, secs: f64) -> Vec<f32> {
        let n = (rate as f64 * secs) as usize;
        (0..n)
            .flat_map(|i| {
                let t = i as f64 / rate as f64;
                let on = (t % 1.0) < 0.6;
                let v: f64 = if on {
                    (1..=12).map(|h| 0.25 / h as f64 * (2.0 * PI * 150.0 * h as f64 * t).sin()).sum()
                } else {
                    0.0
                };
                [v as f32, v as f32]
            })
            .collect()
    }

    /// 재현 가능한 흰 잡음.
    fn noise(n_frames: usize, amp: f32, seed: u64) -> Vec<f32> {
        let mut s = seed;
        (0..n_frames)
            .flat_map(|_| {
                s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                let v = ((s >> 33) as f32 / (1u64 << 31) as f32 - 0.5) * 2.0 * amp;
                [v, v]
            })
            .collect()
    }

    fn rms(buf: &[f32]) -> f64 {
        (buf.iter().map(|&x| (x as f64).powi(2)).sum::<f64>() / buf.len().max(1) as f64).sqrt()
    }

    /// [out]이 [inp]보다 몇 프레임 늦는지 (왼쪽 채널 상호상관이 가장 큰 곳).
    fn lag(inp: &[f32], out: &[f32], max: usize) -> usize {
        let l: Vec<f32> = inp.iter().step_by(2).copied().collect();
        let o: Vec<f32> = out.iter().step_by(2).copied().collect();
        (0..max)
            .max_by(|&a, &b| {
                let c = |d: usize| l.iter().zip(&o[d..]).map(|(x, y)| (x * y) as f64).sum::<f64>();
                c(a).total_cmp(&c(b))
            })
            .unwrap()
    }

    #[test]
    fn dry_mix_is_the_input_delayed_by_exactly_the_reported_latency() {
        for rate in [48_000u32, 44_100] {
            let mut d = AiDenoise::new(rate, 0.0).unwrap();
            let inp = voice(rate, 1.0);
            let mut out = inp.clone();
            d.process(&mut out);
            let found = lag(&inp, &out, 3000);
            let lat = d.latency();
            assert!(found.abs_diff(lat) <= 1, "{rate}: lag {found} vs latency {lat}");
        }
    }

    #[test]
    fn noise_is_strongly_reduced_and_the_voice_survives() {
        for rate in [48_000u32, 44_100] {
            let clean = voice(rate, 4.0);
            let hiss = noise(clean.len() / 2, 0.05, 7);
            let mixed: Vec<f32> = clean.iter().zip(&hiss).map(|(a, b)| a + b).collect();
            let mut d = AiDenoise::new(rate, 1.0).unwrap();
            let lat = d.latency();
            let mut out = mixed.clone();
            out.resize(mixed.len() + lat * 2, 0.0);
            d.process(&mut out);
            out.drain(..lat * 2);
            out.truncate(mixed.len());
            let r = rate as usize;
            // 둘째 초부터: 소리가 꺼진 곳(0.6..1.0 s)은 잡음만이다.
            let gap = |b: &[f32]| rms(&b[(r + r * 7 / 10) * 2..(r + r * 9 / 10) * 2]);
            let talk = |b: &[f32]| rms(&b[(2 * r + r / 10) * 2..(2 * r + r / 2) * 2]);
            let noise_cut = 20.0 * (gap(&out) / gap(&mixed)).log10();
            let voice_kept = 20.0 * (talk(&out) / talk(&mixed)).log10();
            assert!(noise_cut < -15.0, "{rate}: noise only {noise_cut:.1} dB");
            assert!(voice_kept > -6.0, "{rate}: voice {voice_kept:.1} dB");
        }
    }

    #[test]
    fn reset_refills_the_delay_and_the_length_never_changes() {
        let mut d = AiDenoise::new(44_100, 0.5).unwrap();
        for n in [1usize, 7, 441, 1000, 4096] {
            let mut b = noise(n, 0.1, n as u64);
            let len = b.len();
            d.process(&mut b);
            assert_eq!(b.len(), len);
        }
        d.reset();
        let mut z = vec![0.5f32; d.prefill * 2];
        d.process(&mut z);
        assert!(z.iter().all(|&x| x == 0.0), "after a reset the first frames are the refilled silence");
        assert!(AiDenoise::new(48_000, 1.5).is_err());
    }
}
