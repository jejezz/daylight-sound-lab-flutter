//! 소리 필터(DSP): 주파수 제어(하이패스·로우패스·밴드패스·노치·배음 험 제거·피킹 EQ·셸빙·틸트), DC 제거, 디에서,
//! 음량 제어(게인·노이즈 게이트/익스팬더·컴프레서·리미터).
//!
//! 모두 스테레오 인터리브 f32를 제자리에서 처리하는 [`Effect`]이고 [`Chain`]으로 쌓는다. 권장 순서는
//! 노이즈 억제(`denoise`) → DC 제거 → AI 노이즈 제거(`ai_denoise`) → 게인 → EQ(하이패스·셸빙·험 제거 등) → 디에서 →
//! 게이트/익스팬더 → 컴프레서 → 리미터다.
//!
//! 필터는 지연이 없고, 리미터만 미리 보기(lookahead) 때문에 [`Effect::latency`]만큼 소리가 늦게 나온다 — 앞의 그만큼을
//! 버리고 끝에 그만큼의 무음을 더 먹이면 길이가 맞는다 (`Chain::process_offline`이 그렇게 한다).
//!
//! 내보내기 파이프라인(`export.rs`)이 노이즈 감소 뒤에 이 체인을 건다. 재생 미리듣기는 `live.rs`가 출력 콜백에서 건다
//! — 그래서 `process`·`reset`은 할당하지 않아야 한다.

use std::collections::VecDeque;
use std::f64::consts::PI;

use anyhow::{bail, Result};
use super::stats::Interpolator;

const CHANNELS: usize = 2;

/// 인터리브 스테레오를 제자리에서 처리하는 효과.
pub trait Effect: Send {
    fn process(&mut self, buf: &mut [f32]);
    /// 내부 상태를 지운다 (탐색 뒤).
    fn reset(&mut self);
    /// 출력이 입력보다 늦는 프레임 수.
    fn latency(&self) -> usize {
        0
    }
}

// ───────────────────────── 이차 필터 (biquad) ─────────────────────────

#[derive(Clone, Copy, Debug, PartialEq)]
enum BiquadKind {
    HighPass,
    LowPass,
    BandPass,
    Notch,
    Peak { gain_db: f64 },
    LowShelf { gain_db: f64 },
    HighShelf { gain_db: f64 },
}

#[derive(Clone, Copy)]
struct Coeffs {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
}

/// RBJ cookbook 계수. [freq]는 Hz, [q]는 품질 계수.
fn coeffs(kind: BiquadKind, rate: f64, freq: f64, q: f64) -> Coeffs {
    let w0 = 2.0 * PI * freq / rate;
    let (sin, cos) = w0.sin_cos();
    let alpha = sin / (2.0 * q);
    let (b0, b1, b2, a0, a1, a2) = match kind {
        BiquadKind::HighPass => ((1.0 + cos) / 2.0, -(1.0 + cos), (1.0 + cos) / 2.0, 1.0 + alpha, -2.0 * cos, 1.0 - alpha),
        BiquadKind::LowPass => ((1.0 - cos) / 2.0, 1.0 - cos, (1.0 - cos) / 2.0, 1.0 + alpha, -2.0 * cos, 1.0 - alpha),
        // 중심에서 0 dB (constant peak gain).
        BiquadKind::BandPass => (alpha, 0.0, -alpha, 1.0 + alpha, -2.0 * cos, 1.0 - alpha),
        BiquadKind::Notch => (1.0, -2.0 * cos, 1.0, 1.0 + alpha, -2.0 * cos, 1.0 - alpha),
        BiquadKind::Peak { gain_db } => {
            let a = 10f64.powf(gain_db / 40.0);
            (1.0 + alpha * a, -2.0 * cos, 1.0 - alpha * a, 1.0 + alpha / a, -2.0 * cos, 1.0 - alpha / a)
        }
        // 셸프: [freq]에서 이득의 절반, 멀어지면 [gain_db]. Q = 1/√2이면 기울기 S = 1 (울컥 솟는 곳 없이 가장 가파르다).
        BiquadKind::LowShelf { gain_db } => {
            let a = 10f64.powf(gain_db / 40.0);
            let k = 2.0 * a.sqrt() * alpha;
            (
                a * ((a + 1.0) - (a - 1.0) * cos + k),
                2.0 * a * ((a - 1.0) - (a + 1.0) * cos),
                a * ((a + 1.0) - (a - 1.0) * cos - k),
                (a + 1.0) + (a - 1.0) * cos + k,
                -2.0 * ((a - 1.0) + (a + 1.0) * cos),
                (a + 1.0) + (a - 1.0) * cos - k,
            )
        }
        BiquadKind::HighShelf { gain_db } => {
            let a = 10f64.powf(gain_db / 40.0);
            let k = 2.0 * a.sqrt() * alpha;
            (
                a * ((a + 1.0) + (a - 1.0) * cos + k),
                -2.0 * a * ((a - 1.0) + (a + 1.0) * cos),
                a * ((a + 1.0) + (a - 1.0) * cos - k),
                (a + 1.0) - (a - 1.0) * cos + k,
                2.0 * ((a - 1.0) - (a + 1.0) * cos),
                (a + 1.0) - (a - 1.0) * cos - k,
            )
        }
    };
    Coeffs { b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0 }
}

/// 이차 구간 하나 (채널마다 상태; 직접형 II 전치).
#[derive(Clone, Copy)]
struct Section {
    c: Coeffs,
    z: [[f64; 2]; CHANNELS],
}

impl Section {
    fn new(c: Coeffs) -> Self {
        Self { c, z: [[0.0; 2]; CHANNELS] }
    }

    #[inline]
    fn tick(&mut self, ch: usize, x: f64) -> f64 {
        let z = &mut self.z[ch];
        let y = self.c.b0 * x + z[0];
        z[0] = self.c.b1 * x - self.c.a1 * y + z[1];
        z[1] = self.c.b2 * x - self.c.a2 * y;
        y
    }
}

/// 이차 구간을 이어 붙인 필터 (차수가 높을수록 가파르다).
pub struct Biquad {
    sections: Vec<Section>,
}

fn check_freq(rate: u32, freq: f32) -> Result<f64> {
    let nyq = rate as f64 / 2.0;
    if !(freq as f64 >= 10.0 && (freq as f64) < nyq * 0.95) {
        bail!("frequency {freq} Hz is out of range (10 Hz .. {:.0} Hz)", nyq * 0.95);
    }
    Ok(freq as f64)
}

const SHELF_Q: f32 = std::f32::consts::FRAC_1_SQRT_2;

fn check_shelf_gain(gain_db: f32) -> Result<f64> {
    if !(gain_db.is_finite() && gain_db.abs() <= 24.0) {
        bail!("shelf gain {gain_db} dB is out of range (±24 dB)");
    }
    Ok(gain_db as f64)
}

fn check_q(q: f32) -> Result<f64> {
    if !(q.is_finite() && (0.1..=100.0).contains(&q)) {
        bail!("Q {q} is out of range (0.1 .. 100)");
    }
    Ok(q as f64)
}

impl Biquad {
    /// [order]차(짝수, 2·4·6·8) 버터워스 하이패스. 12 dB/옥타브 × (order/2).
    pub fn high_pass(rate: u32, freq: f32, order: u32) -> Result<Self> {
        Self::butterworth(BiquadKind::HighPass, rate, freq, order)
    }

    /// [order]차(짝수, 2·4·6·8) 버터워스 로우패스.
    pub fn low_pass(rate: u32, freq: f32, order: u32) -> Result<Self> {
        Self::butterworth(BiquadKind::LowPass, rate, freq, order)
    }

    /// 밴드패스: [freq] 중심, [q]가 클수록 좁다. 중심에서 0 dB.
    pub fn band_pass(rate: u32, freq: f32, q: f32) -> Result<Self> {
        Self::single(BiquadKind::BandPass, rate, freq, q)
    }

    /// 노치: [freq]만 좁고 깊게 깎는다 (험 제거: 50/60 Hz). [q]가 클수록 좁다.
    pub fn notch(rate: u32, freq: f32, q: f32) -> Result<Self> {
        Self::single(BiquadKind::Notch, rate, freq, q)
    }

    /// 피킹 EQ: [freq] 근처를 [gain_db]만큼 올리거나(+) 내린다(−).
    pub fn peak(rate: u32, freq: f32, q: f32, gain_db: f32) -> Result<Self> {
        if !(gain_db.is_finite() && gain_db.abs() <= 48.0) {
            bail!("gain {gain_db} dB is out of range (±48 dB)");
        }
        Self::single(BiquadKind::Peak { gain_db: gain_db as f64 }, rate, freq, q)
    }

    /// 로우 셸프: [freq] 아래 전체를 [gain_db]만큼 (±24 dB).
    pub fn low_shelf(rate: u32, freq: f32, gain_db: f32) -> Result<Self> {
        let g = check_shelf_gain(gain_db)?;
        Self::single(BiquadKind::LowShelf { gain_db: g }, rate, freq, SHELF_Q)
    }

    /// 하이 셸프: [freq] 위 전체를 [gain_db]만큼 (±24 dB).
    pub fn high_shelf(rate: u32, freq: f32, gain_db: f32) -> Result<Self> {
        let g = check_shelf_gain(gain_db)?;
        Self::single(BiquadKind::HighShelf { gain_db: g }, rate, freq, SHELF_Q)
    }

    /// 틸트 EQ: [freq]를 축으로 소리 전체를 기울인다 — 위는 +[gain_db]/2, 아래는 −[gain_db]/2 (+면 밝게, −면 어둡게).
    /// 같은 주파수의 로우 셸프(−g/2)와 하이 셸프(+g/2)를 잇는다. 축에서는 0 dB.
    pub fn tilt(rate: u32, freq: f32, gain_db: f32) -> Result<Self> {
        if !(gain_db.is_finite() && gain_db.abs() <= 24.0) {
            bail!("tilt {gain_db} dB is out of range (±24 dB)");
        }
        let (f, half) = (check_freq(rate, freq)?, gain_db as f64 / 2.0);
        let r = rate as f64;
        Ok(Self {
            sections: vec![
                Section::new(coeffs(BiquadKind::LowShelf { gain_db: -half }, r, f, SHELF_Q as f64)),
                Section::new(coeffs(BiquadKind::HighShelf { gain_db: half }, r, f, SHELF_Q as f64)),
            ],
        })
    }

    /// 배음 험 제거: [base] Hz와 그 배음(2·3…[harmonics]배)마다 같은 Q의 노치를 잇는다 (나이퀴스트 가까이는 건너뛴다).
    /// Q가 같으니 높은 배음일수록 폭(Hz)이 넓다 — 전원 주파수가 조금 흔들려도 높은 배음까지 따라 깎는다.
    pub fn hum(rate: u32, base: f32, harmonics: u32, q: f32) -> Result<Self> {
        if !(base.is_finite() && (30.0..=80.0).contains(&base)) {
            bail!("hum base {base} Hz is out of range (30 .. 80)");
        }
        if !(1..=20).contains(&harmonics) {
            bail!("harmonics {harmonics} is out of range (1 .. 20)");
        }
        let q = check_q(q)?;
        let nyq = rate as f64 / 2.0;
        let sections: Vec<Section> = (1..=harmonics)
            .map(|k| k as f64 * base as f64)
            .take_while(|&f| f < nyq * 0.95)
            .map(|f| Section::new(coeffs(BiquadKind::Notch, rate as f64, f, q)))
            .collect();
        Ok(Self { sections })
    }

    fn single(kind: BiquadKind, rate: u32, freq: f32, q: f32) -> Result<Self> {
        let c = coeffs(kind, rate as f64, check_freq(rate, freq)?, check_q(q)?);
        Ok(Self { sections: vec![Section::new(c)] })
    }

    fn butterworth(kind: BiquadKind, rate: u32, freq: f32, order: u32) -> Result<Self> {
        if !matches!(order, 2 | 4 | 6 | 8) {
            bail!("order {order} is not supported (2, 4, 6 or 8)");
        }
        let f = check_freq(rate, freq)?;
        // 버터워스 극의 각도마다 Q = 1 / (2 cos θ).
        let sections = (1..=order / 2)
            .map(|k| {
                let theta = (2 * k - 1) as f64 * PI / (2 * order) as f64;
                Section::new(coeffs(kind, rate as f64, f, 1.0 / (2.0 * theta.cos())))
            })
            .collect();
        Ok(Self { sections })
    }
}

impl Effect for Biquad {
    fn process(&mut self, buf: &mut [f32]) {
        for frame in buf.as_chunks_mut::<CHANNELS>().0 {
            for (ch, s) in frame.iter_mut().enumerate() {
                let mut x = *s as f64;
                for sec in &mut self.sections {
                    x = sec.tick(ch, x);
                }
                *s = x as f32;
            }
        }
    }

    fn reset(&mut self) {
        for s in &mut self.sections {
            s.z = [[0.0; 2]; CHANNELS];
        }
    }
}

// ───────────────────────────── 게인 ─────────────────────────────

pub struct Gain {
    gain: f32,
}

impl Gain {
    pub fn new(db: f32) -> Result<Self> {
        if !(db.is_finite() && db.abs() <= 60.0) {
            bail!("gain {db} dB is out of range (±60 dB)");
        }
        Ok(Self { gain: db_to_lin(db as f64) as f32 })
    }
}

impl Effect for Gain {
    fn process(&mut self, buf: &mut [f32]) {
        for s in buf {
            *s *= self.gain;
        }
    }

    fn reset(&mut self) {}
}

fn db_to_lin(db: f64) -> f64 {
    10f64.powf(db / 20.0)
}

fn lin_to_db(x: f64) -> f64 {
    20.0 * x.max(1e-9).log10()
}

/// 시정수 [ms]에 해당하는 한 극 필터의 계수 (샘플마다 곱한다).
fn time_coeff(ms: f32, rate: u32) -> f64 {
    let n = (ms.max(0.01) as f64 / 1000.0) * rate as f64;
    (-1.0 / n).exp()
}

// ─────────────────────────── DC 제거 ───────────────────────────

/// DC 오프셋 제거: 한 극 하이패스 `y = x − x₁ + R·y₁` (차단 [DC_CUTOFF_HZ]). 0 Hz는 없애고 20 Hz 위는 0.05 dB 안쪽으로 둔다.
/// 값싼 녹음 장비가 파형을 한쪽으로 밀어 두면 헤드룸이 줄고 자른 곳에서 딸깍 소리가 난다.
pub struct DcBlocker {
    r: f64,
    x1: [f64; CHANNELS],
    y1: [f64; CHANNELS],
}

pub const DC_CUTOFF_HZ: f64 = 2.0;

impl DcBlocker {
    pub fn new(rate: u32) -> Self {
        Self { r: (-2.0 * PI * DC_CUTOFF_HZ / rate as f64).exp(), x1: [0.0; CHANNELS], y1: [0.0; CHANNELS] }
    }
}

impl Effect for DcBlocker {
    fn process(&mut self, buf: &mut [f32]) {
        for frame in buf.as_chunks_mut::<CHANNELS>().0 {
            for (ch, s) in frame.iter_mut().enumerate() {
                let x = *s as f64;
                let y = x - self.x1[ch] + self.r * self.y1[ch];
                self.x1[ch] = x;
                self.y1[ch] = y;
                *s = y as f32;
            }
        }
    }

    fn reset(&mut self) {
        self.x1 = [0.0; CHANNELS];
        self.y1 = [0.0; CHANNELS];
    }
}

// ───────────────────────────── 디에서 ─────────────────────────────

/// 디에서: 치찰음(ㅅ·ㅆ·ㅊ)이 날카로울 때 그 높은 대역만 순간적으로 줄인다.
///
/// 검출: [freq] 위를 2차 버터워스 하이패스로 떼어 두 채널의 큰 값을 빠른 어택(1 ms)·느린 릴리스(60 ms)로 따라간다.
/// 그 레벨이 [threshold_db]를 넘은 만큼(최대 [reduction_db]) [freq]의 하이 셸프를 내린다 — 셸프 계수는
/// [DEESS_BLOCK]프레임마다 다시 구한다. 떼어 낸 대역을 빼는 방식은 모서리 근처에서 위상이 돌아 거의 줄지 않으므로 쓰지 않는다.
/// 넘지 않을 때 셸프 이득은 0 dB(계수가 항등)라 말소리는 그대로다.
pub struct DeEsser {
    detect: Biquad,
    shelf: Section,
    rate: f64,
    freq: f64,
    threshold_db: f64,
    reduction_db: f64,
    attack: f64,
    release: f64,
    env: f64,
    /// 다음 계수 갱신까지 남은 프레임.
    countdown: usize,
}

pub const DEESS_BLOCK: usize = 16;

impl DeEsser {
    pub fn new(rate: u32, freq: f32, threshold_db: f32, reduction_db: f32) -> Result<Self> {
        if !(threshold_db.is_finite() && (-80.0..=0.0).contains(&threshold_db)) {
            bail!("threshold {threshold_db} dB is out of range (-80 .. 0)");
        }
        if !(reduction_db.is_finite() && (0.0..=24.0).contains(&reduction_db)) {
            bail!("reduction {reduction_db} dB is out of range (0 .. 24)");
        }
        let detect = Biquad::high_pass(rate, freq, 2)?;
        let (r, f) = (rate as f64, freq as f64);
        Ok(Self {
            detect,
            shelf: Section::new(coeffs(BiquadKind::HighShelf { gain_db: 0.0 }, r, f, SHELF_Q as f64)),
            rate: r,
            freq: f,
            threshold_db: threshold_db as f64,
            reduction_db: reduction_db as f64,
            attack: time_coeff(1.0, rate),
            release: time_coeff(60.0, rate),
            env: 0.0,
            countdown: 0,
        })
    }
}

impl Effect for DeEsser {
    fn process(&mut self, buf: &mut [f32]) {
        for frame in buf.as_chunks_mut::<CHANNELS>().0 {
            let mut peak = 0.0f64;
            for (ch, &s) in frame.iter().enumerate() {
                let mut x = s as f64;
                for sec in &mut self.detect.sections {
                    x = sec.tick(ch, x);
                }
                peak = peak.max(x.abs());
            }
            let coef = if peak > self.env { self.attack } else { self.release };
            self.env = coef * self.env + (1.0 - coef) * peak;
            if self.countdown == 0 {
                let over = (lin_to_db(self.env) - self.threshold_db).clamp(0.0, self.reduction_db);
                self.shelf.c = coeffs(BiquadKind::HighShelf { gain_db: -over }, self.rate, self.freq, SHELF_Q as f64);
                self.countdown = DEESS_BLOCK;
            }
            self.countdown -= 1;
            for (ch, s) in frame.iter_mut().enumerate() {
                *s = self.shelf.tick(ch, *s as f64) as f32;
            }
        }
    }

    fn reset(&mut self) {
        self.detect.reset();
        self.shelf.z = [[0.0; 2]; CHANNELS];
        self.env = 0.0;
        self.countdown = 0;
    }
}

// ─────────────────────── 노이즈 게이트 / 익스팬더 ───────────────────────

/// 게이트/익스팬더 설정.
#[derive(Clone, Copy, Debug)]
pub struct GateSpec {
    /// 이 레벨(dBFS) 아래를 줄인다.
    pub threshold_db: f32,
    /// 문턱 아래 1 dB마다 (ratio − 1) dB 더 줄인다 (2 = 부드러운 익스팬더, 10 넘으면 사실상 게이트).
    pub ratio: f32,
    /// 가장 많이 줄이는 양 (dB). 완전히 끊지 않고 바닥을 남긴다.
    pub range_db: f32,
    /// 열리는(소리가 돌아오는) 시간.
    pub attack_ms: f32,
    /// 문턱 아래로 내려간 뒤 닫기 시작할 때까지 기다리는 시간 (말끝이 잘리지 않게).
    pub hold_ms: f32,
    /// 닫히는(줄어드는) 시간.
    pub release_ms: f32,
}

impl Default for GateSpec {
    fn default() -> Self {
        Self { threshold_db: -50.0, ratio: 4.0, range_db: 20.0, attack_ms: 1.0, hold_ms: 50.0, release_ms: 150.0 }
    }
}

/// 다운워드 익스팬더(비율이 크면 게이트): 말 사이처럼 문턱 아래로 조용한 곳을 더 조용하게 해 남은 잡음을 낮춘다.
///
/// 레벨은 두 채널의 큰 값을 즉시 올라가고 [GATE_DETECT_MS]로 내려오는 피크 추종기로 잰다(스테레오 링크). 문턱 위거나
/// 문턱 아래로 내려간 지 [hold_ms]가 안 됐으면 이득 1, 아니면 `min(range, (문턱 − 레벨)·(ratio − 1))` dB만큼 줄인다.
/// 이득은 dB에서 올라갈 때 [attack_ms], 내려갈 때 [release_ms]로 움직인다. 미리 보기가 없어 지연은 없다(어택이 짧으면 첫소리가
/// 아주 조금 눌린다).
pub struct Gate {
    spec: GateSpec,
    detect_release: f64,
    attack: f64,
    release: f64,
    hold: u64,
    env: f64,
    /// 지금 이득 (dB). dB에서 움직여야 닫히는 소리가 귀에 고르게 줄어든다.
    gain_db: f64,
    /// 문턱 아래로 내려간 뒤 지난 프레임.
    below_for: u64,
}

const GATE_DETECT_MS: f32 = 20.0;

impl Gate {
    pub fn new(rate: u32, spec: GateSpec) -> Result<Self> {
        if !(spec.threshold_db.is_finite() && (-100.0..=0.0).contains(&spec.threshold_db)) {
            bail!("threshold {} dB is out of range (-100 .. 0)", spec.threshold_db);
        }
        if !(spec.ratio.is_finite() && (1.0..=100.0).contains(&spec.ratio)) {
            bail!("ratio {} is out of range (1 .. 100)", spec.ratio);
        }
        if !(spec.range_db.is_finite() && (0.0..=100.0).contains(&spec.range_db)) {
            bail!("range {} dB is out of range (0 .. 100)", spec.range_db);
        }
        let times_ok = [spec.attack_ms, spec.release_ms].iter().all(|t| t.is_finite() && *t > 0.0)
            && spec.hold_ms.is_finite()
            && (0.0..=5000.0).contains(&spec.hold_ms);
        if !times_ok {
            bail!("attack and release must be positive and hold 0 .. 5000 ms");
        }
        Ok(Self {
            spec,
            detect_release: time_coeff(GATE_DETECT_MS, rate),
            attack: time_coeff(spec.attack_ms, rate),
            release: time_coeff(spec.release_ms, rate),
            hold: (spec.hold_ms as f64 / 1000.0 * rate as f64).round() as u64,
            env: 0.0,
            gain_db: 0.0,
            below_for: 0,
        })
    }

    /// 레벨(dBFS)이 hold를 다 지났을 때의 목표 이득 (dB, 0 이하).
    fn reduction_db(&self, level_db: f64) -> f64 {
        let below = self.spec.threshold_db as f64 - level_db;
        if below <= 0.0 {
            0.0
        } else {
            -(below * (self.spec.ratio as f64 - 1.0)).min(self.spec.range_db as f64)
        }
    }
}

impl Effect for Gate {
    fn process(&mut self, buf: &mut [f32]) {
        let threshold = db_to_lin(self.spec.threshold_db as f64);
        for frame in buf.as_chunks_mut::<CHANNELS>().0 {
            let peak = frame[0].abs().max(frame[1].abs()) as f64;
            self.env = if peak > self.env { peak } else { self.detect_release * self.env + (1.0 - self.detect_release) * peak };
            let target = if self.env >= threshold {
                self.below_for = 0;
                0.0
            } else {
                self.below_for += 1;
                if self.below_for <= self.hold {
                    0.0
                } else {
                    self.reduction_db(lin_to_db(self.env))
                }
            };
            let coef = if target > self.gain_db { self.attack } else { self.release };
            self.gain_db = coef * self.gain_db + (1.0 - coef) * target;
            let g = db_to_lin(self.gain_db) as f32;
            for s in frame {
                *s *= g;
            }
        }
    }

    fn reset(&mut self) {
        self.env = 0.0;
        self.gain_db = 0.0;
        self.below_for = 0;
    }
}

// ─────────────────────────── 컴프레서 ───────────────────────────

/// 컴프레서 설정.
#[derive(Clone, Copy, Debug)]
pub struct CompressorSpec {
    /// 이 레벨(dBFS)을 넘는 부분을 누른다.
    pub threshold_db: f32,
    /// 비율 (4 = 넘은 4 dB를 1 dB로). 1이면 아무것도 안 한다.
    pub ratio: f32,
    pub attack_ms: f32,
    pub release_ms: f32,
    /// 문턱 주변을 부드럽게 꺾는 폭 (dB; 0이면 딱 꺾임).
    pub knee_db: f32,
    /// 누른 뒤 전체를 키우는 양.
    pub makeup_db: f32,
}

impl Default for CompressorSpec {
    /// 말소리용 무난한 값.
    fn default() -> Self {
        Self { threshold_db: -18.0, ratio: 3.0, attack_ms: 10.0, release_ms: 120.0, knee_db: 6.0, makeup_db: 0.0 }
    }
}

/// 피드포워드 컴프레서. 두 채널을 함께 보고(스테레오 링크) 같은 이득을 건다.
pub struct Compressor {
    spec: CompressorSpec,
    attack: f64,
    release: f64,
    makeup: f64,
    /// 레벨 검출기 (선형).
    env: f64,
}

impl Compressor {
    pub fn new(rate: u32, spec: CompressorSpec) -> Result<Self> {
        if !(spec.ratio.is_finite() && (1.0..=100.0).contains(&spec.ratio)) {
            bail!("ratio {} is out of range (1 .. 100)", spec.ratio);
        }
        if !(spec.threshold_db.is_finite() && (-80.0..=0.0).contains(&spec.threshold_db)) {
            bail!("threshold {} dB is out of range (-80 .. 0)", spec.threshold_db);
        }
        if !(spec.knee_db.is_finite() && (0.0..=24.0).contains(&spec.knee_db)) {
            bail!("knee {} dB is out of range (0 .. 24)", spec.knee_db);
        }
        if !(spec.makeup_db.is_finite() && spec.makeup_db.abs() <= 36.0) {
            bail!("makeup {} dB is out of range (±36)", spec.makeup_db);
        }
        if !(spec.attack_ms.is_finite() && spec.attack_ms > 0.0 && spec.release_ms.is_finite() && spec.release_ms > 0.0) {
            bail!("attack and release must be positive");
        }
        Ok(Self {
            spec,
            attack: time_coeff(spec.attack_ms, rate),
            release: time_coeff(spec.release_ms, rate),
            makeup: db_to_lin(spec.makeup_db as f64),
            env: 0.0,
        })
    }

    /// 입력 레벨(dBFS)에 거는 이득 변화(dB, 0 이하).
    fn gain_reduction_db(&self, level_db: f64) -> f64 {
        let (t, w) = (self.spec.threshold_db as f64, self.spec.knee_db as f64);
        let slope = 1.0 / self.spec.ratio as f64 - 1.0;
        let over = level_db - t;
        if 2.0 * over < -w {
            0.0
        } else if 2.0 * over.abs() <= w {
            slope * (over + w / 2.0).powi(2) / (2.0 * w)
        } else {
            slope * over
        }
    }
}

impl Effect for Compressor {
    fn process(&mut self, buf: &mut [f32]) {
        for frame in buf.as_chunks_mut::<CHANNELS>().0 {
            let peak = frame[0].abs().max(frame[1].abs()) as f64;
            let coef = if peak > self.env { self.attack } else { self.release };
            self.env = coef * self.env + (1.0 - coef) * peak;
            let gain = db_to_lin(self.gain_reduction_db(lin_to_db(self.env))) * self.makeup;
            for s in frame {
                *s *= gain as f32;
            }
        }
    }

    fn reset(&mut self) {
        self.env = 0.0;
    }
}

// ───────────────────────────── 리미터 ─────────────────────────────

/// 트루 피크 리미터가 천장보다 이만큼 아래를 겨눈다 (dB).
const TRUE_PEAK_MARGIN_DB: f64 = 0.01;

/// 미리 보기 트루 피크 리미터: 출력의 트루 피크(샘플 사이 봉우리)가 [ceiling_db] dBTP를 넘지 않게 한다.
///
/// 각 프레임이 천장을 넘지 않게 하는 이득을 구해, 미리 보기 구간의 최솟값 → 같은 길이의 이동 평균으로 부드럽게 줄인다
/// (이 조합이면 그 프레임에 걸리는 이득이 필요한 값 이하임이 보장된다). 올라올 때는 [release_ms]로 천천히 돌아온다.
/// 프레임의 크기는 샘플 값과 그 앞뒤 샘플 사이의 보간값(`stats.rs`의 [Interpolator], 트루 피크 측정과 같은 4배·2배
/// 오버샘플링) 가운데 큰 값이다. 보간값은 [Interpolator::DELAY]프레임 늦게 나오므로 그만큼 신호를 더 늦춰 맞춘다.
/// 이득은 미리 보기 길이(5 ms)에 걸쳐 바뀌므로 보간 필터 폭(±8프레임) 안에서는 거의 일정하지만, 다시 재면 천장을
/// 0.001 dB쯤 넘을 수 있어 [TRUE_PEAK_MARGIN_DB]만큼 아래를 겨눈다 (출력이 천장을 넘지 않는다 — 테스트).
/// 96 kHz를 넘으면 보간하지 않는다(샘플 피크 = 트루 피크로 잰다).
pub struct Limiter {
    ceiling: f64,
    n: usize,
    release: f64,
    delay: VecDeque<[f32; CHANNELS]>,
    /// 슬라이딩 최솟값(단조 큐): (프레임 번호, 이득).
    min_q: VecDeque<(u64, f64)>,
    /// 최솟값 열의 최근 n개와 합 (이동 평균).
    mins: VecDeque<f64>,
    sum: f64,
    t: u64,
    /// 릴리스를 거친 마지막 이득.
    last: f64,
    interp: Interpolator,
    /// 앞 프레임과 그 앞 사이의 보간값 크기.
    prev_between: f32,
}

impl Limiter {
    /// [lookahead_ms]는 보통 5 ms. 길수록 부드럽지만 지연이 는다.
    pub fn new(rate: u32, ceiling_db: f32, release_ms: f32, lookahead_ms: f32) -> Result<Self> {
        if !(ceiling_db.is_finite() && (-30.0..=0.0).contains(&ceiling_db)) {
            bail!("ceiling {ceiling_db} dB is out of range (-30 .. 0)");
        }
        if !(release_ms.is_finite() && release_ms > 0.0 && lookahead_ms.is_finite() && (0.5..=50.0).contains(&lookahead_ms)) {
            bail!("release must be positive and lookahead 0.5 .. 50 ms");
        }
        let n = ((lookahead_ms as f64 / 1000.0 * rate as f64).round() as usize).max(2);
        let mut l = Self {
            ceiling: db_to_lin(ceiling_db as f64 - TRUE_PEAK_MARGIN_DB),
            n,
            release: time_coeff(release_ms, rate),
            // 처리 중에는 길이가 n+1을 넘지 않는다: 미리 자리를 잡아 재생 콜백에서 할당하지 않게 한다.
            delay: VecDeque::with_capacity(n + 1),
            min_q: VecDeque::with_capacity(n + 1),
            mins: VecDeque::with_capacity(n + 1),
            sum: 0.0,
            t: 0,
            last: 1.0,
            interp: Interpolator::new(rate),
            prev_between: 0.0,
        };
        l.reset();
        Ok(l)
    }

    /// 보간값을 기다리느라 더 늦추는 프레임 수.
    fn lag(&self) -> usize {
        if self.interp.oversamples() { Interpolator::DELAY } else { 0 }
    }
}

impl Effect for Limiter {
    fn latency(&self) -> usize {
        self.n - 1 + self.lag()
    }

    fn reset(&mut self) {
        self.interp.reset();
        self.prev_between = 0.0;
        // 자리를 다시 잡지 않는다 (재생 출력 콜백에서도 부른다 — 할당 없음).
        self.delay.clear();
        self.delay.extend(std::iter::repeat_n([0.0; CHANNELS], self.n - 1));
        self.min_q.clear();
        self.mins.clear();
        self.mins.extend(std::iter::repeat_n(1.0, self.n));
        self.sum = self.n as f64;
        self.t = 0;
        self.last = 1.0;
    }

    fn process(&mut self, buf: &mut [f32]) {
        for frame in buf.as_chunks_mut::<CHANNELS>().0 {
            // 보간하면 [Interpolator::DELAY]프레임 전 샘플을 다룬다: 그 앞뒤 사이의 보간값이 이제 다 나왔다.
            let (x, peak) = if self.interp.oversamples() {
                self.interp.write(&[frame[0], frame[1]]);
                let x = self.interp.sample(Interpolator::DELAY);
                let between = self.interp.peak();
                let p = x[0].abs().max(x[1].abs()).max(between).max(self.prev_between);
                self.prev_between = between;
                (x, p as f64)
            } else {
                ([frame[0], frame[1]], frame[0].abs().max(frame[1].abs()) as f64)
            };
            let target = if peak > self.ceiling { self.ceiling / peak } else { 1.0 };
            // 최근 n개 이득의 최솟값.
            while self.min_q.back().is_some_and(|&(_, g)| g >= target) {
                self.min_q.pop_back();
            }
            self.min_q.push_back((self.t, target));
            while self.min_q.front().is_some_and(|&(i, _)| i + self.n as u64 <= self.t) {
                self.min_q.pop_front();
            }
            let m = self.min_q.front().map_or(1.0, |&(_, g)| g);
            // 최솟값 열의 이동 평균.
            self.sum += m - self.mins.pop_front().unwrap_or(1.0);
            self.mins.push_back(m);
            let avg = (self.sum / self.n as f64).min(1.0);
            // 줄이는 쪽은 즉시, 돌아오는 쪽은 릴리스 (평균보다 위로 올라가지 않으므로 보장이 깨지지 않는다).
            self.last = if avg < self.last { avg } else { self.release * self.last + (1.0 - self.release) * avg };
            let gain = self.last as f32;

            self.delay.push_back(x);
            let out = self.delay.pop_front().unwrap_or([0.0; CHANNELS]);
            frame[0] = out[0] * gain;
            frame[1] = out[1] * gain;
            self.t += 1;
        }
    }
}

// ────────────────────────────── 체인 ──────────────────────────────

/// 체인에 넣을 단계 설명.
#[derive(Clone, Debug)]
pub enum Stage {
    DcRemove,
    /// AI 음성 노이즈 제거 (RNNoise, `ai_denoise.rs`). [amount]는 0..1.
    AiDenoise { amount: f32 },
    HighPass { freq: f32, order: u32 },
    LowPass { freq: f32, order: u32 },
    BandPass { freq: f32, q: f32 },
    Notch { freq: f32, q: f32 },
    Peak { freq: f32, q: f32, gain_db: f32 },
    LowShelf { freq: f32, gain_db: f32 },
    HighShelf { freq: f32, gain_db: f32 },
    Tilt { freq: f32, gain_db: f32 },
    DeEsser { freq: f32, threshold_db: f32, reduction_db: f32 },
    HumRemove { base: f32, harmonics: u32, q: f32 },
    Gate(GateSpec),
    Gain { db: f32 },
    Compressor(CompressorSpec),
    Limiter { ceiling_db: f32, release_ms: f32 },
}

/// 효과를 차례로 거는 체인.
pub struct Chain {
    effects: Vec<Box<dyn Effect>>,
}

impl Chain {
    pub fn new(rate: u32, stages: &[Stage]) -> Result<Self> {
        let mut effects: Vec<Box<dyn Effect>> = Vec::new();
        for s in stages {
            effects.push(match s {
                Stage::HighPass { freq, order } => Box::new(Biquad::high_pass(rate, *freq, *order)?),
                Stage::LowPass { freq, order } => Box::new(Biquad::low_pass(rate, *freq, *order)?),
                Stage::BandPass { freq, q } => Box::new(Biquad::band_pass(rate, *freq, *q)?),
                Stage::Notch { freq, q } => Box::new(Biquad::notch(rate, *freq, *q)?),
                Stage::Peak { freq, q, gain_db } => Box::new(Biquad::peak(rate, *freq, *q, *gain_db)?),
                Stage::DcRemove => Box::new(DcBlocker::new(rate)),
                Stage::AiDenoise { amount } => Box::new(super::ai_denoise::AiDenoise::new(rate, *amount)?),
                Stage::LowShelf { freq, gain_db } => Box::new(Biquad::low_shelf(rate, *freq, *gain_db)?),
                Stage::HighShelf { freq, gain_db } => Box::new(Biquad::high_shelf(rate, *freq, *gain_db)?),
                Stage::Tilt { freq, gain_db } => Box::new(Biquad::tilt(rate, *freq, *gain_db)?),
                Stage::DeEsser { freq, threshold_db, reduction_db } => {
                    Box::new(DeEsser::new(rate, *freq, *threshold_db, *reduction_db)?)
                }
                Stage::HumRemove { base, harmonics, q } => Box::new(Biquad::hum(rate, *base, *harmonics, *q)?),
                Stage::Gate(spec) => Box::new(Gate::new(rate, *spec)?),
                Stage::Gain { db } => Box::new(Gain::new(*db)?),
                Stage::Compressor(spec) => Box::new(Compressor::new(rate, *spec)?),
                Stage::Limiter { ceiling_db, release_ms } => Box::new(Limiter::new(rate, *ceiling_db, *release_ms, 5.0)?),
            });
        }
        Ok(Self { effects })
    }

    pub fn is_empty(&self) -> bool {
        self.effects.is_empty()
    }

    /// 체인 전체의 지연 프레임 수.
    pub fn latency(&self) -> usize {
        self.effects.iter().map(|e| e.latency()).sum()
    }

    pub fn process(&mut self, buf: &mut [f32]) {
        for e in &mut self.effects {
            e.process(buf);
        }
    }

    pub fn reset(&mut self) {
        for e in &mut self.effects {
            e.reset();
        }
    }

    /// 입력 전체를 한 번에 처리해 같은 길이로 돌려준다 (지연을 맞춰 앞을 버리고 끝에 무음을 먹인다). 내보내기용.
    #[allow(dead_code)] // 테스트와 (연결 예정인) 재생에서 쓴다
    pub fn process_offline(&mut self, input: &[f32]) -> Vec<f32> {
        let lat = self.latency() * CHANNELS;
        let mut buf = input.to_vec();
        buf.resize(input.len() + lat, 0.0);
        self.process(&mut buf);
        buf.drain(..lat);
        buf
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: u32 = 48_000;

    /// 스테레오 사인 [secs]초 (두 채널 같은 값).
    fn sine(freq: f64, amp: f64, secs: f64) -> Vec<f32> {
        let n = (RATE as f64 * secs) as usize;
        (0..n)
            .flat_map(|i| {
                let v = (amp * (2.0 * PI * freq * i as f64 / RATE as f64).sin()) as f32;
                [v, v]
            })
            .collect()
    }

    /// 앞 절반(과도 구간)을 버린 왼쪽 채널의 RMS (dBFS).
    fn steady_db(buf: &[f32]) -> f64 {
        let tail = &buf[buf.len() / 2..];
        let n = tail.len() / 2;
        let ms: f64 = tail.as_chunks::<2>().0.iter().map(|f| (f[0] as f64).powi(2)).sum::<f64>() / n as f64;
        10.0 * ms.max(1e-30).log10()
    }

    /// [freq]의 사인(진폭 0.5)을 필터에 통과시켰을 때의 이득(dB).
    fn gain_at(e: &mut dyn Effect, freq: f64) -> f64 {
        let mut buf = sine(freq, 0.5, 1.0);
        let before = steady_db(&buf);
        e.process(&mut buf);
        steady_db(&buf) - before
    }

    #[test]
    fn high_pass_cuts_below_and_passes_above_with_a_slope_that_follows_the_order() {
        let g = |order, f| gain_at(&mut Biquad::high_pass(RATE, 1000.0, order).unwrap(), f);
        assert!((g(4, 10_000.0)).abs() < 0.1, "passband {}", g(4, 10_000.0));
        assert!((g(4, 1000.0) + 3.0).abs() < 0.3, "−3 dB at the corner: {}", g(4, 1000.0));
        // 한 옥타브 아래: 2차 −12 dB, 4차 −24 dB, 8차 −48 dB 안팎.
        assert!((g(2, 500.0) + 12.3).abs() < 1.0, "{}", g(2, 500.0));
        assert!((g(4, 500.0) + 24.0).abs() < 1.5, "{}", g(4, 500.0));
        assert!((g(8, 500.0) + 48.0).abs() < 3.0, "{}", g(8, 500.0));
        assert!(g(4, 50.0) < -60.0, "rumble: {}", g(4, 50.0));
    }

    #[test]
    fn low_pass_cuts_above_and_passes_below() {
        let g = |f| gain_at(&mut Biquad::low_pass(RATE, 2000.0, 4).unwrap(), f);
        assert!(g(200.0).abs() < 0.1, "{}", g(200.0));
        assert!((g(2000.0) + 3.0).abs() < 0.3, "{}", g(2000.0));
        assert!((g(4000.0) + 24.0).abs() < 1.5, "{}", g(4000.0));
        assert!(g(16_000.0) < -60.0, "{}", g(16_000.0));
    }

    #[test]
    fn band_pass_keeps_the_center_and_drops_the_rest() {
        let g = |f| gain_at(&mut Biquad::band_pass(RATE, 1000.0, 2.0).unwrap(), f);
        assert!(g(1000.0).abs() < 0.1, "center is 0 dB: {}", g(1000.0));
        assert!(g(100.0) < -15.0 && g(10_000.0) < -15.0, "{} {}", g(100.0), g(10_000.0));
    }

    #[test]
    fn notch_removes_only_the_hum() {
        let g = |f| gain_at(&mut Biquad::notch(RATE, 60.0, 10.0).unwrap(), f);
        assert!(g(60.0) < -40.0, "hum: {}", g(60.0));
        assert!(g(120.0).abs() < 0.5, "an octave up is nearly untouched: {}", g(120.0));
        assert!(g(1000.0).abs() < 0.05, "{}", g(1000.0));
    }

    #[test]
    fn peak_eq_boosts_and_cuts_at_its_center_only() {
        let up = |f| gain_at(&mut Biquad::peak(RATE, 1000.0, 1.0, 6.0).unwrap(), f);
        assert!((up(1000.0) - 6.0).abs() < 0.2, "{}", up(1000.0));
        assert!(up(50.0).abs() < 0.3 && up(15_000.0).abs() < 0.5, "{} {}", up(50.0), up(15_000.0));
        let down = gain_at(&mut Biquad::peak(RATE, 1000.0, 1.0, -9.0).unwrap(), 1000.0);
        assert!((down + 9.0).abs() < 0.2, "{down}");
    }

    #[test]
    fn shelves_lift_or_cut_one_side_and_meet_halfway_at_the_corner() {
        let lo = |f| gain_at(&mut Biquad::low_shelf(RATE, 200.0, -6.0).unwrap(), f);
        assert!((lo(30.0) + 6.0).abs() < 0.3, "below: {}", lo(30.0));
        assert!((lo(200.0) + 3.0).abs() < 0.2, "half at the corner: {}", lo(200.0));
        assert!(lo(5000.0).abs() < 0.1, "above untouched: {}", lo(5000.0));
        let hi = |f| gain_at(&mut Biquad::high_shelf(RATE, 5000.0, 4.0).unwrap(), f);
        assert!((hi(16_000.0) - 4.0).abs() < 0.3, "above: {}", hi(16_000.0));
        assert!((hi(5000.0) - 2.0).abs() < 0.2, "{}", hi(5000.0));
        assert!(hi(200.0).abs() < 0.1, "{}", hi(200.0));
    }

    #[test]
    fn tilt_pivots_around_its_center() {
        let g = |f| gain_at(&mut Biquad::tilt(RATE, 1000.0, 6.0).unwrap(), f);
        assert!(g(1000.0).abs() < 0.1, "pivot: {}", g(1000.0));
        assert!((g(20.0) + 3.0).abs() < 0.3, "lows down: {}", g(20.0));
        assert!((g(18_000.0) - 3.0).abs() < 0.3, "highs up: {}", g(18_000.0));
        assert!(g(300.0) < -0.5 && g(3000.0) > 0.5, "{} {}", g(300.0), g(3000.0));
    }

    #[test]
    fn dc_blocker_removes_an_offset_and_keeps_audio() {
        let mut dc = DcBlocker::new(RATE);
        // +0.2 치우친 100 Hz 사인 2초.
        let mut buf: Vec<f32> = sine(100.0, 0.3, 2.0).iter().map(|x| x + 0.2).collect();
        dc.process(&mut buf);
        let tail = &buf[buf.len() / 2..];
        let mean = tail.iter().map(|&x| x as f64).sum::<f64>() / tail.len() as f64;
        assert!(mean.abs() < 1e-3, "offset left: {mean}");
        assert!(gain_at(&mut DcBlocker::new(RATE), 20.0).abs() < 0.05, "{}", gain_at(&mut DcBlocker::new(RATE), 20.0));
        assert!(gain_at(&mut DcBlocker::new(RATE), 1000.0).abs() < 0.01);
    }

    #[test]
    fn de_esser_tames_loud_sibilance_only() {
        let make = || DeEsser::new(RATE, 6000.0, -30.0, 6.0).unwrap();
        // 문턱보다 20 dB 넘게 큰 7 kHz(−6 dBFS)는 최대 감소(6 dB)에 가깝게 줄어든다.
        let s = gain_at(&mut make(), 10_000.0);
        assert!((-6.2..=-4.5).contains(&s), "sibilance: {s}");
        let near = gain_at(&mut make(), 7000.0);
        assert!((-5.0..=-2.5).contains(&near), "near the corner: {near}");
        // 말소리 대역(500 Hz)은 그대로 — 출력이 입력과 같다.
        let mut voice = sine(500.0, 0.5, 0.5);
        let orig = voice.clone();
        make().process(&mut voice);
        for (a, b) in voice.iter().zip(&orig) {
            assert!((a - b).abs() < 1e-6);
        }
        // 문턱 아래의 조용한 7 kHz도 그대로.
        let quiet = gain_at(&mut DeEsser::new(RATE, 6000.0, 0.0, 6.0).unwrap(), 7000.0);
        assert!(quiet.abs() < 0.05, "quiet: {quiet}");
        assert!(DeEsser::new(RATE, 6000.0, -30.0, 40.0).is_err());
    }

    #[test]
    fn hum_notches_the_base_and_its_harmonics_and_leaves_the_rest() {
        let make = || Biquad::hum(RATE, 50.0, 8, 30.0).unwrap();
        for k in 1..=8 {
            let g = gain_at(&mut make(), 50.0 * k as f64);
            // 좁은 노치는 자리 잡는 데 시간이 걸려 앞 절반을 버려도 −30 dB 근처다.
            assert!(g < -25.0, "harmonic {k}: {g}");
        }
        assert!(gain_at(&mut make(), 450.0).abs() < 0.5, "the 9th is left alone");
        assert!(gain_at(&mut make(), 175.0).abs() < 0.3, "between harmonics: {}", gain_at(&mut make(), 175.0));
        assert!(gain_at(&mut make(), 1000.0).abs() < 0.05);
        // 나이퀴스트 가까이의 배음은 건너뛴다 (8 kHz에서 60 Hz × 20배 = 1200 Hz는 되고, 그 위는 없다).
        assert_eq!(Biquad::hum(8000, 60.0, 20, 30.0).unwrap().sections.len(), 20);
        assert_eq!(Biquad::hum(2000, 60.0, 20, 30.0).unwrap().sections.len(), 15);
        assert!(Biquad::hum(RATE, 100.0, 8, 30.0).is_err());
        assert!(Biquad::hum(RATE, 50.0, 0, 30.0).is_err());
    }

    /// 0.5초 말소리(−12 dBFS 사인) 뒤 2초 잡음(−60 dBFS)을 게이트에 넣고 각 부분의 dB 변화를 잰다.
    fn gate_run(spec: GateSpec) -> (f64, f64, Vec<f32>) {
        let talk = sine(300.0, 0.25, 0.5);
        let hiss = sine(3000.0, 0.001, 2.0);
        let mut buf = [talk.clone(), hiss.clone()].concat();
        Gate::new(RATE, spec).unwrap().process(&mut buf);
        let (t, h) = buf.split_at(talk.len());
        (steady_db(t) - steady_db(&talk), steady_db(h) - steady_db(&hiss), buf)
    }

    #[test]
    fn gate_lowers_quiet_parts_by_up_to_the_range_and_keeps_the_voice() {
        let spec = GateSpec { threshold_db: -40.0, ratio: 4.0, range_db: 20.0, ..Default::default() };
        let (talk, hiss) = { let (a, b, _) = gate_run(spec); (a, b) };
        assert!(talk.abs() < 0.05, "voice untouched: {talk}");
        // 잡음은 문턱 아래 20 dB × 3 = 60 dB를 줄여야 하지만 최대 감소에 막힌다.
        assert!((hiss + 20.0).abs() < 0.5, "noise: {hiss}");
        // 부드러운 익스팬더: 문턱 −56 dB면 잡음은 4 dB 아래 → 1.5배로 2 dB 줄인다.
        let soft = GateSpec { threshold_db: -56.0, ratio: 1.5, range_db: 40.0, ..Default::default() };
        let (_, h, _) = gate_run(soft);
        assert!((h + 2.0).abs() < 0.6, "expander: {h}");
    }

    #[test]
    fn gate_holds_before_closing_and_releases_smoothly() {
        let spec = GateSpec { threshold_db: -40.0, ratio: 10.0, range_db: 40.0, hold_ms: 100.0, release_ms: 50.0, ..Default::default() };
        let (_, _, out) = gate_run(spec);
        let at = |sec: f64| {
            let i = (sec * RATE as f64) as usize * 2;
            out[i..i + 960].iter().fold(0.0f32, |m, x| m.max(x.abs()))
        };
        // 말이 끝나고(0.5 s) 검출기가 내려오는 20 ms + hold 100 ms 동안은 그대로 (잡음 피크 0.001).
        assert!((at(0.6) - 0.001).abs() < 1e-4, "held open: {}", at(0.6));
        // 그 뒤로 줄어든다.
        assert!(at(1.5) < 0.001 * 0.02, "closed: {}", at(1.5));
        assert!(Gate::new(RATE, GateSpec { ratio: 0.5, ..Default::default() }).is_err());
        assert!(Gate::new(RATE, GateSpec { hold_ms: -1.0, ..Default::default() }).is_err());
    }

    #[test]
    fn channels_are_filtered_independently_and_reset_clears_the_state() {
        let mut f = Biquad::high_pass(RATE, 500.0, 2).unwrap();
        let mut buf: Vec<f32> = (0..2000).flat_map(|i| [if i % 100 < 50 { 0.5 } else { -0.5 }, 0.0]).collect();
        f.process(&mut buf);
        assert!(buf.as_chunks::<2>().0.iter().all(|fr| fr[1] == 0.0), "silent right channel stays silent");
        assert!(buf.as_chunks::<2>().0.iter().any(|fr| fr[0].abs() > 0.1));
        f.reset();
        let mut zeros = vec![0.0f32; 200];
        f.process(&mut zeros);
        assert!(zeros.iter().all(|&x| x == 0.0), "no leftover ringing after reset");
    }

    #[test]
    fn invalid_parameters_are_rejected() {
        assert!(Biquad::high_pass(RATE, 5.0, 2).is_err(), "too low");
        assert!(Biquad::high_pass(RATE, 24_000.0, 2).is_err(), "at Nyquist");
        assert!(Biquad::high_pass(RATE, 100.0, 3).is_err(), "odd order");
        assert!(Biquad::notch(RATE, 60.0, 0.0).is_err());
        assert!(Biquad::peak(RATE, 1000.0, 1.0, 100.0).is_err());
        assert!(Biquad::low_shelf(RATE, 200.0, 30.0).is_err());
        assert!(Biquad::tilt(RATE, 1000.0, f32::NAN).is_err());
        assert!(Gain::new(f32::NAN).is_err());
        assert!(Compressor::new(RATE, CompressorSpec { ratio: 0.5, ..Default::default() }).is_err());
        assert!(Compressor::new(RATE, CompressorSpec { threshold_db: 3.0, ..Default::default() }).is_err());
        assert!(Limiter::new(RATE, 3.0, 50.0, 5.0).is_err());
    }

    #[test]
    fn gain_scales_by_the_decibels() {
        let mut buf = sine(440.0, 0.25, 0.1);
        let before = buf.clone();
        Gain::new(6.0206).unwrap().process(&mut buf);
        for (a, b) in buf.iter().zip(&before) {
            assert!((a - b * 2.0).abs() < 1e-4);
        }
    }

    #[test]
    fn compressor_squeezes_loud_parts_by_the_ratio_and_leaves_quiet_ones() {
        let spec = CompressorSpec { threshold_db: -20.0, ratio: 4.0, knee_db: 0.0, attack_ms: 5.0, release_ms: 100.0, makeup_db: 0.0 };
        // −6 dBFS 피크(진폭 0.5) → 문턱 위 14 dB를 4:1로 → 약 −3.5 dB를 더 눌러 −16.5 dBFS 피크 근처.
        let mut loud = sine(1000.0, 0.5, 2.0);
        let before = steady_db(&loud);
        Compressor::new(RATE, spec).unwrap().process(&mut loud);
        let reduced = before - steady_db(&loud);
        // 피크 기준으로 14 − 14/4 = 10.5 dB를 누른다. 검출기가 피크보다 조금 낮게 따라가므로 약간 덜 눌린다.
        assert!((8.5..=11.0).contains(&reduced), "reduced by {reduced} dB");
        // 문턱(−20) 아래의 −40 dBFS 사인은 그대로.
        let mut quiet = sine(1000.0, 0.01, 1.0);
        let q0 = steady_db(&quiet);
        Compressor::new(RATE, spec).unwrap().process(&mut quiet);
        assert!((steady_db(&quiet) - q0).abs() < 0.05);
        // 메이크업 게인은 그만큼 키운다.
        let mut made = sine(1000.0, 0.01, 1.0);
        Compressor::new(RATE, CompressorSpec { makeup_db: 6.0, ..spec }).unwrap().process(&mut made);
        assert!((steady_db(&made) - q0 - 6.0).abs() < 0.1);
    }

    #[test]
    fn compressor_with_ratio_one_does_nothing_and_a_soft_knee_is_gentler() {
        let mut a = sine(1000.0, 0.5, 0.5);
        let orig = a.clone();
        Compressor::new(RATE, CompressorSpec { ratio: 1.0, ..Default::default() }).unwrap().process(&mut a);
        for (x, y) in a.iter().zip(&orig) {
            assert!((x - y).abs() < 1e-6);
        }
        let hard = CompressorSpec { threshold_db: -12.0, ratio: 4.0, knee_db: 0.0, ..Default::default() };
        let soft = CompressorSpec { knee_db: 12.0, ..hard };
        // 문턱 바로 아래(−14 dB)에서 부드러운 무릎은 이미 누르기 시작한다.
        assert_eq!(Compressor::new(RATE, hard).unwrap().gain_reduction_db(-14.0), 0.0);
        assert!(Compressor::new(RATE, soft).unwrap().gain_reduction_db(-14.0) < 0.0);
        // 문턱 위로 한참 가면 둘은 같다.
        let (h, s) = (
            Compressor::new(RATE, hard).unwrap().gain_reduction_db(0.0),
            Compressor::new(RATE, soft).unwrap().gain_reduction_db(0.0),
        );
        assert!((h - s).abs() < 1e-9, "{h} vs {s}");
    }

    #[test]
    fn limiter_never_exceeds_the_ceiling_even_for_a_sudden_loud_burst() {
        let ceiling = 10f32.powf(-1.0 / 20.0); // −1 dBFS
        let mut lim = Limiter::new(RATE, -1.0, 80.0, 5.0).unwrap();
        // 조용한 사인 → 갑자기 +12 dB 넘는 큰 소리 → 다시 조용.
        let mut buf = sine(300.0, 0.2, 0.2);
        buf.extend(sine(300.0, 4.0, 0.1));
        buf.extend(sine(300.0, 0.2, 0.2));
        let n = buf.len();
        buf.resize(n + lim.latency() * 2, 0.0);
        lim.process(&mut buf);
        let max = buf.iter().fold(0.0f32, |m, x| m.max(x.abs()));
        assert!(max <= ceiling + 1e-6, "peak {max} > {ceiling}");
        assert!(max > ceiling * 0.9, "should still reach near the ceiling: {max}");
    }

    /// 트루 피크 (dB, 샘플 피크와 큰 값).
    fn true_peak_db(buf: &[f32], rate: u32) -> f32 {
        let mut tp = super::super::stats::TruePeak::new(rate);
        tp.push(buf);
        let sample = buf.iter().fold(0f32, |m, x| m.max(x.abs()));
        20.0 * tp.max().max(sample).log10()
    }

    #[test]
    fn limiter_keeps_the_true_peak_under_the_ceiling_between_samples() {
        for rate in [44_100u32, 48_000, 96_000] {
            // 나이퀴스트 절반(fs/4)에서 45° 어긋난 사인: 샘플은 봉우리의 0.707배라 샘플 사이가 3 dB 높다.
            let tone = |amp: f32, secs: f32| -> Vec<f32> {
                let n = (secs * rate as f32) as usize;
                (0..n)
                    .flat_map(|i| {
                        let v = amp * (std::f32::consts::FRAC_PI_2 * i as f32 + std::f32::consts::FRAC_PI_4).sin();
                        [v, -v]
                    })
                    .collect()
            };
            let mut buf = tone(0.1, 0.2);
            buf.extend(tone(1.0, 0.3)); // 샘플 피크 −3 dBFS, 트루 피크 0 dBTP
            // 넓은 대역 잡음 폭발도: 샘플 사이 봉우리가 아무 데나 생긴다.
            let mut seed = 0x2545_f491u32;
            for _ in 0..(rate as usize / 5) {
                seed ^= seed << 13;
                seed ^= seed >> 17;
                seed ^= seed << 5;
                let v = (seed as f32 / u32::MAX as f32 * 2.0 - 1.0) * 1.4;
                buf.extend([v, v * 0.8]);
            }
            buf.extend(tone(0.1, 0.2));
            assert!(true_peak_db(&buf, rate) > 0.0);

            let out = Chain::new(rate, &[Stage::Limiter { ceiling_db: -1.0, release_ms: 80.0 }])
                .unwrap()
                .process_offline(&buf);
            assert_eq!(out.len(), buf.len());
            let tp = true_peak_db(&out, rate);
            assert!(tp <= -1.0, "{rate}: true peak {tp} dBTP");
            assert!(tp > -1.5, "{rate}: still reaches near the ceiling: {tp}");
            // 샘플 피크만 보면 −3 dBFS라 줄이지 않았을 사인도 트루 피크로 −1 dBTP에 맞춰 줄었다.
            // (96 kHz는 2배 오버샘플링이라 보간 자리가 사인 봉우리(샘플 한가운데)를 비껴간다 — 측정도 같은 값을 본다.)
            if rate > 48_000 {
                continue;
            }
            let start = (0.35 * rate as f32) as usize * 2;
            let sine = &out[start..start + 2000];
            let peak = sine.iter().fold(0f32, |m, x| m.max(x.abs()));
            assert!((20.0 * peak.log10() + 4.0).abs() < 0.2, "{rate}: sine samples at {}", 20.0 * peak.log10());
        }
    }

    #[test]
    fn limiter_leaves_quiet_audio_untouched_apart_from_the_delay() {
        let mut lim = Limiter::new(RATE, -1.0, 80.0, 5.0).unwrap();
        let orig = sine(500.0, 0.3, 0.3);
        let out = Chain { effects: vec![Box::new(lim_clone(&mut lim))] }.process_offline(&orig);
        assert_eq!(out.len(), orig.len());
        for (a, b) in out.iter().zip(&orig) {
            assert!((a - b).abs() < 1e-6);
        }
    }

    fn lim_clone(_: &mut Limiter) -> Limiter {
        Limiter::new(RATE, -1.0, 80.0, 5.0).unwrap()
    }

    #[test]
    fn limiter_recovers_after_the_burst() {
        let mut lim = Limiter::new(RATE, -1.0, 50.0, 5.0).unwrap();
        let mut buf = sine(300.0, 4.0, 0.05);
        buf.extend(sine(300.0, 0.3, 1.0));
        let n = buf.len();
        buf.resize(n + lim.latency() * 2, 0.0);
        lim.process(&mut buf);
        // 1초 뒤에는 이득이 거의 1로 돌아와 있다.
        let tail = &buf[buf.len() - 4800..];
        let peak = tail.iter().fold(0.0f32, |m, x| m.max(x.abs()));
        assert!((peak - 0.3).abs() < 0.01, "peak after recovery {peak}");
    }

    #[test]
    fn chain_runs_stages_in_order_keeps_the_length_and_reports_latency() {
        let stages = [
            Stage::HighPass { freq: 80.0, order: 4 },
            Stage::Gain { db: 6.0 },
            Stage::Compressor(CompressorSpec::default()),
            Stage::Limiter { ceiling_db: -1.0, release_ms: 100.0 },
        ];
        let mut chain = Chain::new(RATE, &stages).unwrap();
        // 미리 보기 5 ms + 트루 피크 보간을 기다리는 프레임.
        assert_eq!(chain.latency(), (0.005 * RATE as f64).round() as usize - 1 + Interpolator::DELAY);
        // 낮은 웅웅거림(40 Hz)과 말소리 대역(1 kHz)을 섞은 입력.
        let hum = sine(40.0, 0.4, 1.0);
        let voice = sine(1000.0, 0.2, 1.0);
        let input: Vec<f32> = hum.iter().zip(&voice).map(|(a, b)| a + b).collect();
        let out = chain.process_offline(&input);
        assert_eq!(out.len(), input.len());
        let peak = out.iter().fold(0.0f32, |m, x| m.max(x.abs()));
        assert!(peak <= 10f32.powf(-1.0 / 20.0) + 1e-6, "limited: {peak}");
        // 40 Hz는 하이패스로 사라지므로 결과의 에너지는 거의 1 kHz 몫이다.
        let mut probe = Biquad::band_pass(RATE, 40.0, 5.0).unwrap();
        let mut o = out.clone();
        probe.process(&mut o);
        assert!(steady_db(&o) < -35.0, "40 Hz left: {}", steady_db(&o));
        assert!(Chain::new(RATE, &[Stage::HighPass { freq: 1.0, order: 2 }]).is_err());
        assert!(Chain::new(RATE, &[]).unwrap().is_empty());
    }
}
