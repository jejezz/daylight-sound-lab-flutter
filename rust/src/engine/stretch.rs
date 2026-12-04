//! 재생 속도 조절: 음높이는 그대로 두고 빠르기만 바꾼다 (WSOLA — Verhelst & Roelands 1993).
//!
//! - 출력은 길이 [FRAME_SEC]의 Hann 창 조각을 반씩 겹쳐(합이 1) 잇는다. k번째 조각은 입력의 k × 홉 × 속도 근처에서 가져오되,
//!   앞 조각 뒤쪽 절반(이미 출력에 겹쳐 둔 부분)과 가장 닮은 곳을 ±[TOLERANCE_SEC] 안에서 찾아 위상이 이어지게 한다.
//! - 닮음은 두 채널 합의 정규화 상호상관이고, 4칸 간격으로 거칠게 찾은 뒤 ±3칸을 다시 본다.
//! - 출력 프레임 t는 입력 프레임 t × 속도에 맞는다 (지연 없음 — 위치 표시는 내보낸 프레임 × 속도). 처음 반 조각(20 ms)은
//!   창 때문에 서서히 커진다.
//! - 말소리에 잘 맞는다. 음악은 빠르기를 크게 바꾸면 조금 떨리게 들린다.

pub const MIN_SPEED: f64 = 0.5;
pub const MAX_SPEED: f64 = 2.0;

/// 조각 길이 (초).
const FRAME_SEC: f64 = 0.04;
/// 이을 곳을 찾는 범위 (± 초).
const TOLERANCE_SEC: f64 = 0.012;
/// 거칠게 찾을 때의 간격 (칸).
const COARSE: usize = 4;

pub struct Stretcher {
    speed: f64,
    /// 조각 길이와 출력 홉(= 반)과 찾는 범위 (프레임).
    n: usize,
    hop: usize,
    tolerance: usize,
    window: Vec<f32>,
    /// 스테레오 인터리브 입력. `input[0]`은 절대 프레임 [offset].
    input: Vec<f32>,
    offset: u64,
    /// 다음 조각이 원래 있어야 할 입력 위치 (k × hop × speed).
    ideal: f64,
    /// 앞 조각을 가져온 입력 위치.
    prev: Option<u64>,
    /// 겹쳐 더하는 출력 (n 프레임).
    ola: Vec<f32>,
    /// 받은 입력 프레임 수와 내보낸 출력 프레임 수 (끝에서 길이를 맞춘다).
    taken: u64,
    given: u64,
    template: Vec<f32>,
}

impl Stretcher {
    /// [rate]는 입력 샘플레이트. [speed]는 [MIN_SPEED]..[MAX_SPEED]로 자른다.
    pub fn new(rate: u32, speed: f64) -> Self {
        let n = ((FRAME_SEC * rate as f64) as usize / 2 * 2).max(64);
        let window = (0..n).map(|i| (0.5 - 0.5 * (2.0 * std::f64::consts::PI * i as f64 / n as f64).cos()) as f32).collect();
        Self {
            speed: speed.clamp(MIN_SPEED, MAX_SPEED),
            n,
            hop: n / 2,
            tolerance: ((TOLERANCE_SEC * rate as f64) as usize).max(COARSE),
            window,
            input: Vec::new(),
            offset: 0,
            ideal: 0.0,
            prev: None,
            ola: vec![0.0; n * 2],
            taken: 0,
            given: 0,
            template: Vec::with_capacity(n / 2),
        }
    }

    pub fn speed(&self) -> f64 {
        self.speed
    }

    /// 처음부터 다시 (탐색 뒤).
    pub fn reset(&mut self) {
        self.input.clear();
        self.offset = 0;
        self.ideal = 0.0;
        self.prev = None;
        self.ola.fill(0.0);
        self.taken = 0;
        self.given = 0;
    }

    /// 스테레오 인터리브 [input]을 받아 만들 수 있는 만큼 [out] 뒤에 붙인다.
    pub fn process(&mut self, input: &[f32], out: &mut Vec<f32>) {
        self.input.extend_from_slice(input);
        self.taken += (input.len() / 2) as u64;
        while self.step(out, u64::MAX) {}
    }

    /// 파일 끝: 남은 입력을 무음으로 밀어 내보내고, 출력 길이를 입력 ÷ 속도에 맞춘다.
    pub fn flush(&mut self, out: &mut Vec<f32>) {
        let limit = (self.taken as f64 / self.speed).ceil() as u64;
        let pad = self.n * 2 + self.tolerance * 2 + (self.hop as f64 * self.speed).ceil() as usize;
        self.input.resize(self.input.len() + pad * 2, 0.0);
        while self.given < limit && self.step(out, limit) {}
        if self.given < limit {
            // 겹쳐 둔 꼬리.
            let rest = ((limit - self.given) as usize).min(self.n);
            out.extend_from_slice(&self.ola[..rest * 2]);
            self.given += rest as u64;
        }
        self.reset();
    }

    fn end(&self) -> u64 {
        self.offset + (self.input.len() / 2) as u64
    }

    /// 조각 하나를 더하고 [hop] 프레임을 내보낸다 (출력은 [limit] 프레임까지). 입력이 모자라면 false.
    fn step(&mut self, out: &mut Vec<f32>, limit: u64) -> bool {
        let target = self.ideal.round() as i64;
        let pos = match self.prev {
            None => {
                if self.end() < self.n as u64 {
                    return false;
                }
                0
            }
            Some(prev) => {
                let lo = (target - self.tolerance as i64).max(self.offset as i64) as u64;
                let hi = (target + self.tolerance as i64).max(lo as i64) as u64;
                if self.end() < (hi + self.n as u64).max(prev + self.n as u64) {
                    return false;
                }
                self.best_match(prev + self.hop as u64, lo, hi)
            }
        };
        // 창을 씌워 겹쳐 더한다.
        let at = ((pos - self.offset) * 2) as usize;
        for (i, w) in self.window.iter().enumerate() {
            self.ola[i * 2] += self.input[at + i * 2] * w;
            self.ola[i * 2 + 1] += self.input[at + i * 2 + 1] * w;
        }
        let emit = (self.hop as u64).min(limit.saturating_sub(self.given)) as usize;
        out.extend_from_slice(&self.ola[..emit * 2]);
        self.given += emit as u64;
        self.ola.copy_within(self.hop * 2.., 0);
        let len = self.ola.len();
        self.ola[len - self.hop * 2..].fill(0.0);

        self.prev = Some(pos);
        self.ideal += self.hop as f64 * self.speed;
        // 다시 볼 일이 없는 입력은 버린다.
        let keep = ((self.ideal.floor() as i64 - self.tolerance as i64).max(0) as u64).min(pos + self.hop as u64);
        if keep > self.offset {
            let drop = ((keep - self.offset) as usize * 2).min(self.input.len());
            self.input.drain(..drop);
            self.offset = keep;
        }
        true
    }

    /// 입력 [natural]에서 시작하는 반 조각과 가장 닮은 [lo]..=[hi]의 시작 위치.
    fn best_match(&mut self, natural: u64, lo: u64, hi: u64) -> u64 {
        let half = self.hop;
        let mono = |input: &[f32], offset: u64, frame: u64| {
            let i = ((frame - offset) * 2) as usize;
            input[i] + input[i + 1]
        };
        self.template.clear();
        for k in 0..half {
            self.template.push(mono(&self.input, self.offset, natural + k as u64));
        }
        let score = |input: &[f32], offset: u64, template: &[f32], cand: u64, step: usize| {
            let (mut dot, mut energy) = (0.0f64, 1e-12f64);
            let mut k = 0;
            while k < template.len() {
                let x = mono(input, offset, cand + k as u64) as f64;
                dot += template[k] as f64 * x;
                energy += x * x;
                k += step;
            }
            dot / energy.sqrt()
        };
        let mut best = (lo, f64::MIN);
        let mut c = lo;
        while c <= hi {
            let s = score(&self.input, self.offset, &self.template, c, COARSE);
            if s > best.1 {
                best = (c, s);
            }
            c += COARSE as u64;
        }
        let (from, to) = (best.0.saturating_sub(COARSE as u64 - 1).max(lo), (best.0 + COARSE as u64 - 1).min(hi));
        let mut fine = (best.0, f64::MIN);
        for c in from..=to {
            let s = score(&self.input, self.offset, &self.template, c, 1);
            if s > fine.1 {
                fine = (c, s);
            }
        }
        fine.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f64::consts::PI;

    fn sine(rate: u32, hz: f64, secs: f64, amp: f64) -> Vec<f32> {
        let n = (rate as f64 * secs) as usize;
        (0..n)
            .flat_map(|i| {
                let v = (amp * (2.0 * PI * hz * i as f64 / rate as f64).sin()) as f32;
                [v, v]
            })
            .collect()
    }

    fn run(st: &mut Stretcher, input: &[f32], chunk: usize) -> Vec<f32> {
        let mut out = Vec::new();
        for c in input.chunks(chunk * 2) {
            st.process(c, &mut out);
        }
        st.flush(&mut out);
        out
    }

    /// 왼쪽 채널의 올라가는 0점 교차로 잰 주파수 (가운데 [from]..[to] 비율).
    fn pitch(x: &[f32], rate: u32, from: f64, to: f64) -> f64 {
        let n = x.len() / 2;
        let (a, b) = ((n as f64 * from) as usize, (n as f64 * to) as usize);
        let ups: Vec<usize> = (a + 1..b).filter(|&i| x[(i - 1) * 2] < 0.0 && x[i * 2] >= 0.0).collect();
        (ups.len() - 1) as f64 * rate as f64 / (ups[ups.len() - 1] - ups[0]) as f64
    }

    fn rms(x: &[f32], from: f64, to: f64) -> f64 {
        let n = x.len() / 2;
        let (a, b) = ((n as f64 * from) as usize, (n as f64 * to) as usize);
        ((a..b).map(|i| (x[i * 2] as f64).powi(2)).sum::<f64>() / (b - a) as f64).sqrt()
    }

    #[test]
    fn keeps_the_pitch_and_scales_the_length() {
        let rate = 48_000;
        let input = sine(rate, 440.0, 3.0, 0.5);
        for speed in [0.5, 0.75, 1.25, 1.5, 2.0] {
            let mut st = Stretcher::new(rate, speed);
            let out = run(&mut st, &input, 1024);
            let want = (rate as f64 * 3.0 / speed).ceil() as usize;
            assert_eq!(out.len() / 2, want, "speed {speed}: length = input ÷ speed");
            let hz = pitch(&out, rate, 0.1, 0.9);
            assert!((hz - 440.0).abs() < 1.0, "speed {speed}: {hz} Hz");
            // 이음매가 위상을 맞춰 이어지므로 크기가 줄지 않는다 (어긋나면 겹친 곳이 지워져 작아진다).
            let ratio = 20.0 * (rms(&out, 0.1, 0.9) / rms(&input, 0.1, 0.9)).log10();
            assert!(ratio.abs() < 0.5, "speed {speed}: {ratio} dB");
        }
    }

    #[test]
    fn output_time_follows_input_time_times_speed() {
        // 1초에 짧은 딸깍 하나 → 속도 2면 0.5초에 나온다.
        let rate = 44_100;
        let mut input = vec![0.0f32; rate as usize * 4];
        for i in 0..20 {
            input[(rate as usize + i) * 2] = 0.8;
            input[(rate as usize + i) * 2 + 1] = 0.8;
        }
        let mut st = Stretcher::new(rate, 2.0);
        let out = run(&mut st, &input, 512);
        let peak = (0..out.len() / 2).max_by(|&a, &b| out[a * 2].abs().total_cmp(&out[b * 2].abs())).unwrap();
        let sec = peak as f64 / rate as f64;
        assert!((sec - 0.5).abs() < 0.03, "{sec}");
    }

    #[test]
    fn chunk_size_does_not_change_the_result() {
        let rate = 48_000;
        let input = sine(rate, 300.0, 1.0, 0.3);
        let a = run(&mut Stretcher::new(rate, 1.5), &input, 100);
        let b = run(&mut Stretcher::new(rate, 1.5), &input, 4096);
        assert_eq!(a, b);
    }

    #[test]
    fn reset_starts_over() {
        let rate = 48_000;
        let input = sine(rate, 300.0, 0.5, 0.3);
        let mut st = Stretcher::new(rate, 0.75);
        let mut first = Vec::new();
        st.process(&input, &mut first);
        st.reset();
        let again = run(&mut st, &input, 2048);
        let fresh = run(&mut Stretcher::new(rate, 0.75), &input, 2048);
        assert_eq!(again, fresh);
        assert_eq!(Stretcher::new(rate, 5.0).speed(), MAX_SPEED);
    }
}
