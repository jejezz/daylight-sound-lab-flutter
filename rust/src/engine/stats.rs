//! 재생 화면의 음량 정보: 통합·순간 최대·단기 최대 음량, 음량 범위(LRA), 샘플 피크·트루 피크, 클립 위치.
//!
//! 파일 전체 값은 파형을 재는 같은 읽기에서 함께 잰다 (`waveform.rs`가 [Analyzer]에 넣는다 — 파일을 다시 읽지 않게).
//! 선택 구간은 [measure]가 그 구간만 읽어 잰다.
//!
//! - 트루 피크(ITU-R BS.1770-4 부록 2): 48 kHz 이하는 4배, 96 kHz 이하는 2배 오버샘플링해 샘플 사이의 봉우리를 잰다.
//!   보간 필터는 위상마다 16탭인 Blackman 창 sinc다. 덩어리마다 "들어온 값의 최댓값 × 필터 이득 합"이 지금까지의
//!   트루 피크를 넘지 못하면 그 덩어리는 계산을 건너뛴다 (조용한 곳은 거의 공짜다).
//! - 클립: 한 채널에서 |값| ≥ [CLIP_LEVEL]이 [CLIP_RUN]샘플 넘게 이어지는 곳. 10 ms 안에 다시 나오면 한 곳으로 합친다.

use std::f64::consts::PI;
use std::path::Path;

use anyhow::Result;

use super::loudness::Meter;
use super::source::Source;

/// 클립으로 보는 크기 (약 −0.009 dBFS; 16비트 양의 끝 32767/32768도 들어간다).
pub const CLIP_LEVEL: f32 = 0.999;

/// 이만큼 이어져야 클립이다 (한두 샘플의 봉우리는 정상적인 소리에도 있다).
pub const CLIP_RUN: u64 = 3;

/// 위치를 남기는 클립 수의 상한 (수는 모두 센다).
pub const MAX_CLIP_MARKS: usize = 5000;

/// 위상마다 보간 필터 탭 수.
const TAPS: usize = 16;

pub struct Stats {
    pub sample_rate: u32,
    /// 잰 프레임 수.
    pub frames: u64,
    pub integrated: Option<f64>,
    pub momentary_max: Option<f64>,
    pub short_term_max: Option<f64>,
    pub loudness_range: Option<f64>,
    /// 선형 (0..). 무음이면 0.
    pub sample_peak: f32,
    pub true_peak: f32,
    /// 클립 [start, end) 프레임 (앞에서부터, 최대 [MAX_CLIP_MARKS]개).
    pub clips: Vec<(u64, u64)>,
    pub clip_count: u64,
}

/// 스테레오 인터리브 f32를 차례로 받아 [Stats]를 만든다. [offset]은 첫 프레임의 파일 안 위치(클립 위치에 더한다).
pub struct Analyzer {
    rate: u32,
    offset: u64,
    frames: u64,
    meter: Meter,
    true_peak: TruePeak,
    clips: Clips,
}

impl Analyzer {
    pub fn new(rate: u32, mono: bool, offset: u64) -> Self {
        Self {
            rate,
            offset,
            frames: 0,
            meter: Meter::new(rate, mono),
            true_peak: TruePeak::new(rate),
            clips: Clips::new((rate as u64 / 100).max(1)),
        }
    }

    pub fn push(&mut self, stereo: &[f32]) {
        self.meter.push(stereo);
        self.true_peak.push(stereo);
        self.clips.push(self.offset + self.frames, stereo);
        self.frames += (stereo.len() / 2) as u64;
    }

    pub fn finish(mut self) -> Stats {
        self.clips.finish(self.offset + self.frames);
        let sample_peak = self.meter.peak();
        Stats {
            sample_rate: self.rate,
            frames: self.frames,
            integrated: self.meter.integrated(),
            momentary_max: self.meter.momentary_max(),
            short_term_max: self.meter.short_term_max(),
            loudness_range: self.meter.loudness_range(),
            sample_peak,
            // 보간값이 원래 샘플보다 낮게 나오는 곳도 있으니 샘플 피크 아래로는 내려가지 않는다.
            true_peak: self.true_peak.max().max(sample_peak),
            clips: self.clips.marks,
            clip_count: self.clips.count,
        }
    }
}

/// [path]의 [start_frame]부터 [frames]프레임(None이면 끝까지)을 잰다.
pub fn measure(path: &Path, start_frame: u64, frames: Option<u64>) -> Result<Stats> {
    let mut source = Source::open(path)?;
    let rate = source.info.sample_rate;
    if start_frame > 0 {
        source.seek_frame(start_frame)?;
    }
    let mut analyzer = Analyzer::new(rate, source.info.channels == 1, start_frame);
    let mut left = frames.unwrap_or(u64::MAX);
    let mut buf = Vec::new();
    while left > 0 {
        buf.clear();
        if !source.read_stereo(&mut buf)? {
            break;
        }
        let n = ((buf.len() / 2) as u64).min(left) as usize;
        analyzer.push(&buf[..n * 2]);
        left -= n as u64;
    }
    Ok(analyzer.finish())
}

/// 오버샘플링 보간기: 샘플 사이의 값을 만든다 (트루 피크 측정과 트루 피크 리미터가 같이 쓴다).
///
/// 위상 p의 보간값은 마지막으로 넣은 프레임이 t일 때 t − 8 + (p + 0.5)/factor 자리, 곧 (t − 8, t − 7) 사이에 있다
/// ([Interpolator::DELAY]). 할당은 만들 때만 한다 (재생 출력 콜백에서도 돈다).
pub struct Interpolator {
    factor: usize,
    /// 위상마다 [TAPS]개, 가장 오래된 샘플부터 곱하도록 뒤집어 두었다.
    phases: Vec<[f32; TAPS]>,
    /// 위상별 |계수| 합 가운데 가장 큰 값 — 들어온 값이 m이면 보간값은 m × gain을 넘지 못한다.
    gain: f32,
    /// 채널마다 최근 [TAPS]샘플을 두 번씩 적는 고리 (늘 이어진 조각으로 읽는다).
    hist: [[f32; TAPS * 2]; 2],
    pos: usize,
}

impl Interpolator {
    /// 보간값이 마지막 프레임보다 늦는 프레임 수: 보간값은 `DELAY` 프레임 전과 그다음 프레임 사이에 있다.
    pub const DELAY: usize = TAPS / 2;

    /// 48 kHz 이하는 4배, 96 kHz 이하는 2배, 그 위는 1배(보간 없음).
    pub fn new(rate: u32) -> Self {
        let factor = if rate <= 48_000 {
            4
        } else if rate <= 96_000 {
            2
        } else {
            1
        };
        let len = TAPS * factor;
        let center = (len - 1) as f64 / 2.0;
        // 원래 나이퀴스트에서 자르는 저역 통과 (통과 이득 = factor: 0을 끼워 넣은 만큼 되돌린다).
        let h: Vec<f64> = (0..len)
            .map(|n| {
                let x = (n as f64 - center) / factor as f64;
                let sinc = if x == 0.0 { 1.0 } else { (PI * x).sin() / (PI * x) };
                let t = 2.0 * PI * n as f64 / (len - 1) as f64;
                let blackman = 0.42 - 0.5 * t.cos() + 0.08 * (2.0 * t).cos();
                sinc * blackman
            })
            .collect();
        let mut phases = Vec::with_capacity(factor);
        let mut gain = 0f32;
        for p in 0..factor {
            let mut c = [0f32; TAPS];
            // 출력 = Σ h[p + k·factor] · x[n − k]: 조각은 오래된 것부터라 k를 뒤집어 둔다.
            for (k, v) in (0..TAPS).map(|k| h[p + k * factor]).enumerate() {
                c[TAPS - 1 - k] = v as f32;
            }
            gain = gain.max(c.iter().map(|v| v.abs()).sum());
            phases.push(c);
        }
        Self { factor, phases, gain, hist: [[0.0; TAPS * 2]; 2], pos: 0 }
    }

    /// 보간하는가 (1배면 샘플 피크와 같다).
    pub fn oversamples(&self) -> bool {
        self.factor > 1
    }

    /// 한 프레임을 고리에 넣는다. 그 뒤 `hist[ch][pos..pos+TAPS]`가 오래된 것부터 최근 [TAPS]샘플이다.
    #[inline]
    pub fn write(&mut self, f: &[f32; 2]) {
        for (h, &x) in self.hist.iter_mut().zip(f) {
            h[self.pos] = x;
            h[self.pos + TAPS] = x;
        }
        self.pos = (self.pos + 1) % TAPS;
    }

    /// 마지막으로 넣은 프레임에서 [back]프레임 전의 샘플 (back < [TAPS]).
    #[inline]
    pub fn sample(&self, back: usize) -> [f32; 2] {
        let i = self.pos + TAPS - 1 - back;
        [self.hist[0][i], self.hist[1][i]]
    }

    /// 지금 자리(마지막 프레임에서 [Self::DELAY]와 그 앞 프레임 사이)의 보간값 |값| 최댓값 (두 채널).
    #[inline]
    pub fn peak(&self) -> f32 {
        let mut m = 0f32;
        for h in &self.hist {
            let recent = &h[self.pos..self.pos + TAPS];
            for c in &self.phases {
                let y: f32 = c.iter().zip(recent).map(|(a, b)| a * b).sum();
                m = m.max(y.abs());
            }
        }
        m
    }

    /// 고리에 남은 값의 |값| 최댓값.
    fn held(&self) -> f32 {
        self.hist.iter().flat_map(|h| h.iter()).fold(0f32, |m, v| m.max(v.abs()))
    }

    /// 고리를 비운다.
    pub fn reset(&mut self) {
        self.hist = [[0.0; TAPS * 2]; 2];
        self.pos = 0;
    }
}

/// 오버샘플링해 샘플 사이의 봉우리를 잰다.
pub struct TruePeak {
    interp: Interpolator,
    max: f32,
}

impl TruePeak {
    pub fn new(rate: u32) -> Self {
        Self { interp: Interpolator::new(rate), max: 0.0 }
    }

    /// 지금까지의 트루 피크 (선형). 샘플 피크보다 낮을 수 있다 — 쓰는 쪽이 샘플 피크와 큰 값을 고른다.
    pub fn max(&self) -> f32 {
        self.max
    }

    pub fn push(&mut self, stereo: &[f32]) {
        let pairs = stereo.as_chunks::<2>().0;
        if !self.interp.oversamples() {
            for f in pairs {
                self.max = self.max.max(f[0].abs()).max(f[1].abs());
            }
            return;
        }
        // 이 덩어리에서 나올 수 있는 가장 큰 보간값이 지금 최댓값을 못 넘으면 고리만 채운다.
        let incoming = stereo.iter().fold(0f32, |m, v| m.max(v.abs()));
        if self.interp.held().max(incoming) * self.interp.gain <= self.max {
            for f in &pairs[pairs.len().saturating_sub(TAPS)..] {
                self.interp.write(f);
            }
            return;
        }
        for f in pairs {
            self.interp.write(f);
            self.max = self.max.max(self.interp.peak());
        }
    }
}

/// 클립 찾기.
struct Clips {
    /// 이만큼 안에 다시 나오면 한 곳으로 합친다.
    merge: u64,
    /// 채널마다 지금 이어지는 클립의 시작 프레임.
    run: [Option<u64>; 2],
    marks: Vec<(u64, u64)>,
    count: u64,
    /// 마지막 클립의 끝 (상한을 넘어 위치를 안 남겨도 합치기에 쓴다).
    last_end: Option<u64>,
}

impl Clips {
    fn new(merge: u64) -> Self {
        Self { merge, run: [None; 2], marks: Vec::new(), count: 0, last_end: None }
    }

    fn push(&mut self, first: u64, stereo: &[f32]) {
        for (i, f) in stereo.as_chunks::<2>().0.iter().enumerate() {
            let at = first + i as u64;
            for (ch, x) in f.iter().enumerate() {
                if x.abs() >= CLIP_LEVEL {
                    self.run[ch].get_or_insert(at);
                } else if let Some(s) = self.run[ch].take() {
                    self.close(s, at);
                }
            }
        }
    }

    fn finish(&mut self, end: u64) {
        for ch in 0..2 {
            if let Some(s) = self.run[ch].take() {
                self.close(s, end);
            }
        }
    }

    fn close(&mut self, start: u64, end: u64) {
        if end - start < CLIP_RUN {
            return;
        }
        if let Some(last) = self.last_end.filter(|&last| start <= last + self.merge) {
            self.last_end = Some(last.max(end));
            // 위치를 남긴 클립이면 그 칸을 늘린다 (상한을 넘은 뒤에는 남긴 칸이 아니다).
            if self.marks.len() as u64 == self.count {
                if let Some(m) = self.marks.last_mut() {
                    m.0 = m.0.min(start);
                    m.1 = m.1.max(end);
                }
            }
            return;
        }
        self.count += 1;
        self.last_end = Some(end);
        if self.marks.len() < MAX_CLIP_MARKS {
            self.marks.push((start, end));
        }
    }
}
