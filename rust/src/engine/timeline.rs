//! 구간 편집: 원본의 어느 프레임을 어떤 순서로 쓰고 어디에 무음을 넣을지 적은 목록([Segment])대로 읽는다.
//!
//! 변경본은 늘 "원본 + 구간 목록 + 필터 설정"이라 원본을 고치지 않는다. 내보내기 파이프라인의 맨 앞(디코드 바로 뒤)에서
//! 이 목록대로 읽고, 그 뒤의 노이즈 감소·필터·이펙트는 잘라 붙인 소리에 그대로 걸린다.
//!
//! 이음매(원본에서 이어지지 않는 두 구간 사이)에는 짧은 등전력 크로스페이드를 건다: 앞 구간은 끝에서 반만큼 더 읽고
//! 뒤 구간은 시작에서 반만큼 앞서 읽어 겹친다 — 그래서 전체 길이는 구간 길이의 합 그대로다.
//! 무음과 맞닿은 쪽은 같은 길이로 줄이거나 키운다 (딸깍 소리를 막는다).

use anyhow::{bail, Result};

use super::source::Source;

/// 이음매 크로스페이드의 전체 길이 (초). 구간이 짧으면 구간의 1/4까지로 줄인다.
pub const CROSSFADE_SEC: f64 = 0.005;

/// 한 번에 내놓는 무음 프레임 수.
const SILENCE_CHUNK: u64 = 4096;

/// 넣을 수 있는 무음의 상한 (초).
const MAX_SILENCE_SEC: u64 = 24 * 3600;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Segment {
    /// 원본의 [start, end) 프레임. [end]가 None이면 파일 끝까지다 (맨 뒤 구간만 그럴 수 있다).
    Source { start: u64, end: Option<u64> },
    /// 무음 [frames]프레임.
    Silence { frames: u64 },
}

/// 목록이 올바른지 본다: 비어 있지 않고, 구간마다 길이가 있고, 끝을 모르는 구간은 맨 뒤에만 있다.
pub fn validate(segments: &[Segment], rate: u32) -> Result<()> {
    if segments.is_empty() {
        bail!("the edit leaves nothing");
    }
    for (i, s) in segments.iter().enumerate() {
        match *s {
            Segment::Source { start, end: Some(end) } if end <= start => bail!("empty segment {i}"),
            Segment::Source { end: None, .. } if i + 1 != segments.len() => bail!("open segment {i} is not the last"),
            Segment::Silence { frames: 0 } => bail!("empty silence {i}"),
            Segment::Silence { frames } if frames > MAX_SILENCE_SEC * rate as u64 => bail!("silence {i} is too long"),
            _ => {}
        }
    }
    Ok(())
}

/// 구간 목록이 내놓을 프레임 수. 끝을 모르는 구간은 파일 길이([file_frames])로 센다 (모르면 None).
pub fn total_frames(segments: &[Segment], file_frames: Option<u64>) -> Option<u64> {
    segments.iter().try_fold(0u64, |acc, s| {
        Some(
            acc + match *s {
                Segment::Source { start, end: Some(end) } => end - start,
                Segment::Source { start, end: None } => file_frames?.saturating_sub(start),
                Segment::Silence { frames } => frames,
            },
        )
    })
}

/// 읽기 계획: 구간 하나와 그 양 끝에서 할 일.
struct Plan {
    seg: Segment,
    /// 앞 이음매에서 앞 구간이 남겨 둔 프레임과 섞을 길이 (읽기는 start보다 그 반만큼 앞에서 시작한다).
    mix_front: u64,
    /// 뒤 이음매에서 다음 구간과 섞으려고 내놓지 않고 남겨 둘 길이 (읽기는 end보다 그 반만큼 더 간다).
    hold_back: u64,
    /// 앞뒤가 무음이면 키우고 줄이는 길이.
    fade_in: u64,
    fade_out: u64,
}

impl Plan {
    /// 원본에서 읽을 첫 프레임과 (끝을 알면) 프레임 수.
    fn read_range(&self) -> (u64, Option<u64>) {
        match self.seg {
            Segment::Source { start, end } => {
                let from = start - self.mix_front / 2;
                (from, end.map(|e| e + self.hold_back / 2 - from))
            }
            Segment::Silence { frames } => (0, Some(frames)),
        }
    }
}

fn len_of(s: &Segment) -> Option<u64> {
    match *s {
        Segment::Source { start, end } => end.map(|e| e - start),
        Segment::Silence { frames } => Some(frames),
    }
}

/// 원본 [source]를 구간 목록대로 읽는다. [Source::read_stereo]처럼 스테레오 인터리브로 내놓는다.
pub struct TimelineReader {
    source: Source,
    plans: Vec<Plan>,
    idx: usize,
    /// 지금 구간에서 읽은(또는 무음으로 낸) 프레임 수.
    pos: u64,
    opened: bool,
    /// 앞 구간이 이음매용으로 남겨 둔 프레임과, 지금 구간이 다음 이음매용으로 모으는 프레임.
    held: Vec<f32>,
    next_held: Vec<f32>,
    buf: Vec<f32>,
}

impl TimelineReader {
    pub fn new(source: Source, segments: Vec<Segment>) -> Result<Self> {
        let rate = source.info.sample_rate;
        validate(&segments, rate)?;
        let segments = merge(segments);
        let xf = ((CROSSFADE_SEC * rate as f64).round() as u64).max(2);
        let n = segments.len();
        // 이음매마다 반 길이 h: 앞 구간 끝 + h, 뒤 구간 시작 − h를 읽어 2h를 섞는다.
        let mut half = vec![0u64; n.saturating_sub(1)];
        for i in 0..n.saturating_sub(1) {
            if let (Segment::Source { end: Some(_), .. }, Segment::Source { start: b_start, .. }) =
                (&segments[i], &segments[i + 1])
            {
                let a_len = len_of(&segments[i]).unwrap_or(0);
                let b_len = len_of(&segments[i + 1]).unwrap_or(u64::MAX);
                half[i] = (xf / 2).min(a_len / 4).min(b_len / 4).min(*b_start);
            }
        }
        let fade = |s: &Segment| (xf / 2).min(len_of(s).unwrap_or(u64::MAX) / 4);
        let plans = segments
            .iter()
            .enumerate()
            .map(|(i, s)| {
                let is_src = matches!(s, Segment::Source { .. });
                let prev_silent = i > 0 && matches!(segments[i - 1], Segment::Silence { .. });
                let next_silent = i + 1 < n && matches!(segments[i + 1], Segment::Silence { .. });
                Plan {
                    seg: s.clone(),
                    mix_front: if i > 0 { half[i - 1] * 2 } else { 0 },
                    hold_back: if i + 1 < n { half[i] * 2 } else { 0 },
                    fade_in: if is_src && prev_silent { fade(s) } else { 0 },
                    fade_out: if is_src && next_silent { fade(s) } else { 0 },
                }
            })
            .collect();
        Ok(Self {
            source,
            plans,
            idx: 0,
            pos: 0,
            opened: false,
            held: Vec::new(),
            next_held: Vec::new(),
            buf: Vec::new(),
        })
    }

    pub fn info(&self) -> &super::SourceInfo {
        &self.source.info
    }

    /// 다음 덩어리를 [out] 뒤에 붙인다. 끝이면 `false`.
    pub fn read_stereo(&mut self, out: &mut Vec<f32>) -> Result<bool> {
        loop {
            let Some(plan) = self.plans.get(self.idx) else { return Ok(false) };
            let (from, read_len) = plan.read_range();
            if let Segment::Silence { frames } = plan.seg {
                let n = (frames - self.pos).min(SILENCE_CHUNK);
                out.resize(out.len() + n as usize * 2, 0.0);
                self.pos += n;
                if self.pos >= frames {
                    self.advance();
                }
                return Ok(true);
            }
            if !self.opened {
                self.source.seek_frame(from)?;
                self.opened = true;
            }
            self.buf.clear();
            if !self.source.read_stereo(&mut self.buf)? {
                match read_len {
                    // 파일이 생각보다 짧다: 길이를 지키려고 남은 만큼 무음으로 채운다.
                    Some(l) if self.pos < l => {
                        let n = (l - self.pos).min(SILENCE_CHUNK) as usize;
                        self.buf.resize(n * 2, 0.0);
                    }
                    _ => {
                        self.advance();
                        continue;
                    }
                }
            }
            let got = (self.buf.len() / 2) as u64;
            let take = read_len.map_or(got, |l| got.min(l - self.pos)) as usize;
            let (mix, hold, fade_in, fade_out) = (plan.mix_front, plan.hold_back, plan.fade_in, plan.fade_out);
            let own_end = read_len.map(|l| l - hold);
            out.reserve(take * 2);
            for k in 0..take {
                let g = self.pos + k as u64;
                let (mut l, mut r) = (self.buf[k * 2], self.buf[k * 2 + 1]);
                if g < mix {
                    // 등전력 크로스페이드: 앞 구간은 cos로 줄고 이 구간은 sin으로 는다.
                    let t = (g as f32 + 0.5) / mix as f32 * std::f32::consts::FRAC_PI_2;
                    let (gi, go) = (t.sin(), t.cos());
                    let j = g as usize * 2;
                    let (pl, pr) = (self.held.get(j).copied().unwrap_or(0.0), self.held.get(j + 1).copied().unwrap_or(0.0));
                    l = l * gi + pl * go;
                    r = r * gi + pr * go;
                } else if g < fade_in {
                    let gain = ramp(g, fade_in);
                    l *= gain;
                    r *= gain;
                }
                if let Some(end) = own_end {
                    if g >= end {
                        self.next_held.push(l);
                        self.next_held.push(r);
                        continue;
                    }
                    if fade_out > 0 && g + fade_out >= end {
                        let gain = ramp(end - 1 - g, fade_out);
                        l *= gain;
                        r *= gain;
                    }
                }
                out.push(l);
                out.push(r);
            }
            self.pos += take as u64;
            if read_len.is_some_and(|l| self.pos >= l) {
                self.advance();
            }
            return Ok(true);
        }
    }

    fn advance(&mut self) {
        self.idx += 1;
        self.pos = 0;
        self.opened = false;
        self.held = std::mem::take(&mut self.next_held);
    }
}

/// 0..1로 오르는 sin² 곡선의 [i]번째 값 (길이 [n]).
fn ramp(i: u64, n: u64) -> f32 {
    let t = (i as f32 + 0.5) / n as f32 * std::f32::consts::FRAC_PI_2;
    t.sin().powi(2)
}

/// 원본에서 이어지는 구간과 잇닿은 무음을 하나로 합친다 (이음매가 아닌 곳에 크로스페이드를 걸지 않게).
fn merge(segments: Vec<Segment>) -> Vec<Segment> {
    let mut out: Vec<Segment> = Vec::with_capacity(segments.len());
    for s in segments {
        match (out.last_mut(), &s) {
            (Some(Segment::Source { end: Some(a_end), .. }), Segment::Source { start, end }) if *a_end == *start => {
                let end = *end;
                if let Some(Segment::Source { end: e, .. }) = out.last_mut() {
                    *e = end;
                }
            }
            (Some(Segment::Silence { frames: a }), Segment::Silence { frames: b }) => *a += b,
            _ => out.push(s),
        }
    }
    out
}
