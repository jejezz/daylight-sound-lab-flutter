//! Dart에 보이는 재생 API (flutter_rust_bridge). 실제 일은 `crate::engine`이 한다.
//! 시간은 ms 단위 u32로 주고받는다 (Dart에서 BigInt가 아닌 int가 되도록; 약 49일까지).

use std::path::PathBuf;

use flutter_rust_bridge::frb;

use crate::engine::filters::{CompressorSpec, Stage};
use crate::engine::loudness::{Fade, Normalize};
use crate::engine::{denoise, export, spectrogram, zero_cross};
use crate::engine::waveform::{self, FRAMES_PER_PEAK};
use crate::engine::Player;

#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// 열린 파일의 형식 정보.
pub struct EngineAudioInfo {
    pub codec: String,
    pub sample_rate: u32,
    pub channels: u16,
    pub bits_per_sample: Option<u32>,
    pub duration_ms: Option<u32>,
}

/// 재생 상태 한 장면.
pub struct EngineStatus {
    pub position_ms: u32,
    pub playing: bool,
    pub finished: bool,
    pub error: Option<String>,
}

/// 파일 하나의 재생. Dart에서 dispose()하면 출력 장치와 디코더 스레드를 놓는다.
#[frb(opaque)]
pub struct AudioPlayer {
    inner: Player,
}

impl AudioPlayer {
    /// 파일을 열고 기본 출력 장치를 준비한다. 일시정지 상태로 시작한다.
    pub fn open(path: String) -> anyhow::Result<AudioPlayer> {
        Ok(AudioPlayer { inner: Player::open(PathBuf::from(path))? })
    }

    #[frb(sync)]
    pub fn info(&self) -> EngineAudioInfo {
        let i = self.inner.info();
        EngineAudioInfo {
            codec: i.codec.clone(),
            sample_rate: i.sample_rate,
            channels: i.channels,
            bits_per_sample: i.bits_per_sample,
            duration_ms: i.duration_ms.map(to_u32),
        }
    }

    #[frb(sync)]
    pub fn play(&self) {
        self.inner.play();
    }

    #[frb(sync)]
    pub fn pause(&self) {
        self.inner.pause();
    }

    #[frb(sync)]
    pub fn seek(&self, position_ms: u32) {
        self.inner.seek(position_ms as u64);
    }

    #[frb(sync)]
    pub fn set_volume(&self, volume: f32) {
        self.inner.set_volume(volume);
    }

    /// 노이즈 감소를 건다. [noise_power]는 `compute_noise_profile`의 `power`, [strength]는 0..=1.
    /// `noise_power`가 비어 있으면 끈다. 이미 버퍼에 들어간 소리는 버리고 지금 위치부터 다시 채운다.
    #[frb(sync)]
    pub fn set_noise_reduction(&self, noise_power: Vec<f32>, strength: f32) {
        self.inner.set_noise_reduction(noise_power, strength);
    }

    /// 재생에 필터를 미리듣기로 건다 ([지금 반영]과 같은 체인을 출력 직전에). 바꾼 값은 곧바로(20 ms 동안 섞어) 들린다.
    /// [filters]가 비면 끈다. 값이 범위를 벗어나면 오류이고 지금 필터는 그대로다.
    #[frb(sync)]
    pub fn set_filters(&self, filters: Vec<EngineFilterStage>) -> anyhow::Result<()> {
        let stages: Vec<Stage> = filters.into_iter().map(Stage::from).collect();
        self.inner.set_filters(&stages)
    }

    /// [start_sec]..[end_sec]를 끊김 없이 되풀이한다 (디코더가 구간 끝에서 바로 시작으로 탐색한다).
    /// 시간은 초이고 가장 가까운 프레임으로 반올림한다 (0점 교차에 맞춘 끝을 프레임 그대로 지키려고 ms가 아니다).
    /// 켜거나 구간을 바꿀 때 버퍼를 지금 위치부터 다시 채우므로 그때 잠깐 끊길 수 있다.
    #[frb(sync)]
    pub fn set_loop(&self, start_sec: f64, end_sec: f64) {
        self.inner.set_loop(start_sec, end_sec);
    }

    /// 재생 속도 (0.5..=2, 음높이는 그대로). 버퍼를 지금 위치부터 다시 채우므로 바꿀 때 잠깐 끊긴다.
    #[frb(sync)]
    pub fn set_speed(&self, speed: f64) {
        self.inner.set_speed(speed);
    }

    #[frb(sync)]
    pub fn clear_loop(&self) {
        self.inner.clear_loop();
    }

    #[frb(sync)]
    pub fn status(&self) -> EngineStatus {
        let s = self.inner.status();
        EngineStatus { position_ms: to_u32(s.position_ms), playing: s.playing, finished: s.finished, error: s.error }
    }
}

fn to_u32(ms: u64) -> u32 {
    ms.min(u32::MAX as u64) as u32
}

/// 파일 전체의 파형 개요. 피크 i는 프레임 [i*frames_per_peak, (i+1)*frames_per_peak)의 최솟값·최댓값이다.
/// 같은 읽기에서 잰 음량 분포(10 ms 블록 RMS, dBFS): [floor_db] 하위 10%(바닥 잡음쯤), [median_db] 가운데 값(보통 크기).
/// 디지털 무음뿐이면 None.
pub struct EnginePeaks {
    pub sample_rate: u32,
    pub frames_per_peak: u32,
    pub mins: Vec<f32>,
    pub maxs: Vec<f32>,
    /// 왼쪽·오른쪽 채널 따로의 피크 (L/R 따로 보기). 스테레오 이상일 때만 채우고 모노는 비어 있다. 길이는 `mins`와 같다.
    pub left_mins: Vec<f32>,
    pub left_maxs: Vec<f32>,
    pub right_mins: Vec<f32>,
    pub right_maxs: Vec<f32>,
    pub floor_db: Option<f32>,
    pub median_db: Option<f32>,
    /// 같은 읽기에서 잰 음량 정보.
    pub loudness: EngineLoudness,
}

/// 음량 정보 (재생 화면). 음량은 LUFS, LRA는 LU, 피크는 dBFS/dBTP다. 너무 짧거나(순간 0.4초·단기 3초) 무음이면 None.
pub struct EngineLoudness {
    pub sample_rate: u32,
    /// 잰 프레임 수.
    pub frames: u64,
    pub integrated_lufs: Option<f64>,
    pub momentary_max_lufs: Option<f64>,
    pub short_term_max_lufs: Option<f64>,
    pub loudness_range_lu: Option<f64>,
    pub sample_peak_db: Option<f32>,
    pub true_peak_db: Option<f32>,
    /// 클립 (|값| ≥ 0.999가 3샘플 넘게 이어지는 곳, 10 ms 안은 합친다). 위치는 파일 안 프레임, 최대 5000개.
    pub clips: Vec<EngineClip>,
    pub clip_count: u64,
}

pub struct EngineClip {
    pub start_frame: u64,
    pub end_frame: u64,
}

impl From<crate::engine::stats::Stats> for EngineLoudness {
    fn from(s: crate::engine::stats::Stats) -> Self {
        let db = |v: f32| (v > 0.0).then(|| 20.0 * v.log10());
        Self {
            sample_rate: s.sample_rate,
            frames: s.frames,
            integrated_lufs: s.integrated,
            momentary_max_lufs: s.momentary_max,
            short_term_max_lufs: s.short_term_max,
            loudness_range_lu: s.loudness_range,
            sample_peak_db: db(s.sample_peak),
            true_peak_db: db(s.true_peak),
            clips: s.clips.into_iter().map(|(a, b)| EngineClip { start_frame: a, end_frame: b }).collect(),
            clip_count: s.clip_count,
        }
    }
}

/// [start_sec]부터 [span_sec]초의 음량 정보를 잰다 (선택 구간; 그 구간만 읽는다).
pub fn measure_loudness(path: String, start_sec: f64, span_sec: f64) -> anyhow::Result<EngineLoudness> {
    let rate = waveform_rate(&path)?;
    let (start, frames) = frame_range(rate, start_sec, span_sec);
    Ok(crate::engine::stats::measure(std::path::Path::new(&path), start, Some(frames))?.into())
}

/// 구간 평균 스펙트럼의 봉우리.
pub struct EngineSpectrumPeak {
    pub hz: f64,
    pub db: f32,
    /// 주변보다 솟은 정도 (dB).
    pub prominence: f32,
}

/// 구간 평균 스펙트럼. 칸 b의 주파수는 b × `hz_per_bin`, 크기는 dB(진폭 1인 사인 = 0 dB).
pub struct EngineSpectrum {
    pub sample_rate: u32,
    pub fft_size: u32,
    pub hz_per_bin: f64,
    pub db: Vec<f32>,
    /// 솟은 정도가 큰 것부터 (최대 8개).
    pub peaks: Vec<EngineSpectrumPeak>,
}

/// [start_sec]부터 [span_sec]초의 평균 스펙트럼과 두드러진 봉우리 (선택 구간 스펙트럼 창).
pub fn measure_spectrum(path: String, start_sec: f64, span_sec: f64) -> anyhow::Result<EngineSpectrum> {
    let rate = waveform_rate(&path)?;
    let (start, frames) = frame_range(rate, start_sec, span_sec);
    let s = crate::engine::spectrum::measure(std::path::Path::new(&path), start, frames)?;
    Ok(EngineSpectrum {
        sample_rate: s.sample_rate,
        fft_size: s.fft_size as u32,
        hz_per_bin: s.hz_per_bin,
        db: s.db,
        peaks: s.peaks.into_iter().map(|p| EngineSpectrumPeak { hz: p.hz, db: p.db, prominence: p.prominence }).collect(),
    })
}

/// 파일을 끝까지 디코딩해 파형 피크를 만든다 (재생과 따로 돈다; 긴 파일은 수 초 걸린다).
pub fn compute_waveform(path: String) -> anyhow::Result<EnginePeaks> {
    let p = waveform::compute(std::path::Path::new(&path), FRAMES_PER_PEAK)?;
    Ok(EnginePeaks {
        sample_rate: p.sample_rate,
        frames_per_peak: p.frames_per_peak,
        mins: p.mins,
        maxs: p.maxs,
        left_mins: p.channels.l_mins,
        left_maxs: p.channels.l_maxs,
        right_mins: p.channels.r_mins,
        right_maxs: p.channels.r_maxs,
        floor_db: p.levels.map(|l| l.floor_db),
        median_db: p.levels.map(|l| l.median_db),
        loudness: p.stats.into(),
    })
}

/// 파일의 일부를 가로 `mins.len()`칸으로 다시 묶은 파형 (확대해서 볼 때). 시간은 초 단위다.
/// 칸 수는 요청보다 적을 수 있다 (구간이 칸보다 짧으면 프레임마다 한 칸, 파일 끝에서 잘리면 읽은 만큼).
pub struct EngineWaveRange {
    pub sample_rate: u32,
    pub start_sec: f64,
    pub span_sec: f64,
    pub mins: Vec<f32>,
    pub maxs: Vec<f32>,
    /// 채널별 (스테레오 이상일 때만, 모노는 비어 있다). 길이는 `mins`와 같다.
    pub left_mins: Vec<f32>,
    pub left_maxs: Vec<f32>,
    pub right_mins: Vec<f32>,
    pub right_maxs: Vec<f32>,
}

/// [start_sec]부터 [span_sec]초를 [columns]칸으로 묶는다 (그 구간만 디코딩한다).
pub fn compute_waveform_range(path: String, start_sec: f64, span_sec: f64, columns: u32) -> anyhow::Result<EngineWaveRange> {
    let rate = waveform_rate(&path)?;
    let (start, frames) = frame_range(rate, start_sec, span_sec);
    let r = waveform::compute_range(std::path::Path::new(&path), start, frames, columns as usize)?;
    Ok(EngineWaveRange {
        sample_rate: r.sample_rate,
        start_sec: r.start_frame as f64 / r.sample_rate as f64,
        span_sec: r.frames as f64 / r.sample_rate as f64,
        mins: r.mins,
        maxs: r.maxs,
        left_mins: r.channels.l_mins,
        left_maxs: r.channels.l_maxs,
        right_mins: r.channels.r_mins,
        right_maxs: r.channels.r_maxs,
    })
}

fn waveform_rate(path: &str) -> anyhow::Result<u32> {
    Ok(crate::engine::probe(std::path::Path::new(path))?.sample_rate)
}

fn frame_range(rate: u32, start_sec: f64, span_sec: f64) -> (u64, u64) {
    let start = (start_sec.max(0.0) * rate as f64).round() as u64;
    let frames = ((span_sec.max(0.0) * rate as f64).round() as u64).max(1);
    (start, frames)
}

/// 파일의 일부를 더 촘촘하게 다시 잰 스펙트로그램. 주파수는 `first_bin`부터 `bins`칸만 담고,
/// 칸 c의 주파수 b는 `data[c * bins + b]`, (first_bin + b) * sample_rate / fft_size Hz다.
pub struct EngineSpectrogramRange {
    pub sample_rate: u32,
    pub fft_size: u32,
    pub first_bin: u32,
    pub bins: u32,
    pub columns: u32,
    pub start_sec: f64,
    pub span_sec: f64,
    pub data: Vec<u8>,
}

/// 스펙트로그램 FFT 창 함수.
pub enum EngineWindow {
    Hann,
    Hamming,
    BlackmanHarris,
    Rectangular,
}

/// [start_sec]부터 [span_sec]초를 [columns]칸, [fft_size] 창(2의 거듭제곱, [window] 함수)으로 잰다. 그 구간만 디코딩한다.
/// [lo_hz]..[hi_hz] 밖의 주파수는 버린다.
#[allow(clippy::too_many_arguments)]
pub fn compute_spectrogram_range(
    path: String,
    start_sec: f64,
    span_sec: f64,
    columns: u32,
    fft_size: u32,
    window: EngineWindow,
    lo_hz: f32,
    hi_hz: f32,
) -> anyhow::Result<EngineSpectrogramRange> {
    let rate = waveform_rate(&path)?;
    let (start, frames) = frame_range(rate, start_sec, span_sec);
    let r = spectrogram::compute_range(
        std::path::Path::new(&path),
        start,
        frames,
        columns as usize,
        fft_size as usize,
        match window {
            EngineWindow::Hann => spectrogram::Window::Hann,
            EngineWindow::Hamming => spectrogram::Window::Hamming,
            EngineWindow::BlackmanHarris => spectrogram::Window::BlackmanHarris,
            EngineWindow::Rectangular => spectrogram::Window::Rectangular,
        },
        lo_hz,
        hi_hz,
    )?;
    Ok(EngineSpectrogramRange {
        sample_rate: r.sample_rate,
        fft_size: r.fft_size,
        first_bin: r.first_bin,
        bins: r.bins,
        columns: r.columns,
        start_sec: r.start_frame as f64 / r.sample_rate as f64,
        span_sec: r.frames as f64 / r.sample_rate as f64,
        data: r.data,
    })
}

/// 파일 전체의 스펙트로그램 격자. 칸 c의 주파수 b는 `data[c * bins + b]` (0..=255 ↔ -120..=0 dBFS).
/// 칸 c는 프레임 [c*hop, c*hop+fft_size)의 창이고, 주파수 b는 b*sample_rate/fft_size Hz다.
pub struct EngineSpectrogram {
    pub sample_rate: u32,
    pub fft_size: u32,
    pub hop: u32,
    pub bins: u32,
    pub columns: u32,
    pub data: Vec<u8>,
}

/// 파일을 끝까지 디코딩해 스펙트로그램을 만든다 (재생과 따로 돈다; 긴 파일은 수 초 걸린다).
pub fn compute_spectrogram(path: String) -> anyhow::Result<EngineSpectrogram> {
    let s = spectrogram::compute(std::path::Path::new(&path))?;
    Ok(EngineSpectrogram {
        sample_rate: s.sample_rate,
        fft_size: s.fft_size,
        hop: s.hop,
        bins: s.bins,
        columns: s.columns,
        data: s.data,
    })
}

/// 파일에서 구한 노이즈 프로파일: 주파수 칸마다 평균 전력 (칸 수는 `denoise::BINS`).
pub struct EngineNoiseProfile {
    pub power: Vec<f32>,
}

/// 파일의 가장 조용한 구간을 노이즈로 보고 프로파일을 구한다 (재생과 따로 파일을 끝까지 읽는다).
pub fn compute_noise_profile(path: String) -> anyhow::Result<EngineNoiseProfile> {
    Ok(EngineNoiseProfile { power: denoise::estimate(std::path::Path::new(&path))? })
}

/// 사용자가 고른 구간([start_sec]부터 [span_sec]초)을 노이즈로 보고 프로파일을 구한다. 구간이 한 창(1024프레임)보다 짧거나
/// 디지털 무음뿐이면 오류다.
pub fn compute_noise_profile_range(path: String, start_sec: f64, span_sec: f64) -> anyhow::Result<EngineNoiseProfile> {
    let rate = waveform_rate(&path)?;
    let (start, frames) = frame_range(rate, start_sec, span_sec);
    Ok(EngineNoiseProfile { power: denoise::estimate_range(std::path::Path::new(&path), start, frames)? })
}

/// [sec] 앞뒤 20 ms 안에서 가장 가까운 0점 교차의 시간(초, 프레임 경계에 놓인다). 올라가는 교차를 먼저 고른다.
/// 교차가 없으면(무음, 아주 낮은 소리) [sec]를 그대로 돌려준다.
pub fn nearest_zero_crossing(path: String, sec: f64) -> anyhow::Result<f64> {
    let rate = waveform_rate(&path)?;
    let target = (sec.max(0.0) * rate as f64).round() as u64;
    let radius = (zero_cross::RADIUS_SEC * rate as f64).round() as u64;
    Ok(match zero_cross::nearest(std::path::Path::new(&path), target, radius)? {
        Some(f) => f as f64 / rate as f64,
        None => sec,
    })
}

/// 무음 구간 하나 ([start_frame], [end_frame]) — 파일의 프레임.
pub struct EngineSilence {
    pub start_frame: u64,
    pub end_frame: u64,
}

/// 무음 찾기 결과: 구간들과 파일의 실제 프레임 수·샘플레이트.
pub struct EngineSilences {
    pub ranges: Vec<EngineSilence>,
    pub total_frames: u64,
    pub sample_rate: u32,
}

/// [path]의 험(전원 웅웅거림) 기본 주파수(Hz)를 찾는다 (앞쪽 최대 60초를 읽는다). 뚜렷하지 않으면 None.
pub fn detect_hum(path: String) -> anyhow::Result<Option<f64>> {
    crate::engine::hum::detect(std::path::Path::new(&path))
}

/// [path]에서 레벨(10 ms 블록 RMS, 큰 채널)이 [threshold_db] dBFS 아래인 곳이 [min_sec]초 이상 이어지는 구간을 찾는다
/// (재생과 따로 파일을 끝까지 읽는다). 구간 경계는 10 ms 단위다.
pub fn find_silences(path: String, threshold_db: f32, min_sec: f64) -> anyhow::Result<EngineSilences> {
    let s = crate::engine::silence::find(std::path::Path::new(&path), threshold_db, min_sec)?;
    Ok(EngineSilences {
        ranges: s.ranges.into_iter().map(|(a, b)| EngineSilence { start_frame: a, end_frame: b }).collect(),
        total_frames: s.total_frames,
        sample_rate: s.sample_rate,
    })
}

/// 내보내기 결과.
pub struct EngineExportResult {
    pub duration_ms: u32,
    pub sample_rate: u32,
    pub channels: u16,
    pub bytes: u64,
    /// 정규화로 건 이득 (dB). 정규화가 없거나 무음이면 0.
    pub gain_db: f32,
    /// 피크 천장(음량 정규화는 −1 dBFS)·상한(+60 dB) 때문에 목표까지 올리지 못했다.
    pub gain_limited: bool,
}

/// 정규화 방식.
pub enum EngineNormalize {
    Off,
    /// 가장 큰 표본을 `target_db` dBFS로.
    Peak,
    /// 통합 음량(BS.1770)을 `target_db` LUFS로. 피크는 −1 dBFS를 넘기지 않는다.
    Loudness,
}

/// 필터 뒤에 거는 이펙트: 정규화와 페이드 (파일 전체를 봐야 해서 미리듣기에는 없다).
pub struct EngineEffects {
    pub normalize: EngineNormalize,
    pub target_db: f32,
    pub fade_in_sec: f64,
    pub fade_out_sec: f64,
}

/// 출력 형식.
pub enum EngineExportFormat {
    Wav,
    Flac,
}

/// 필터 단계의 종류.
pub enum EngineFilterKind {
    DcRemove,
    AiDenoise,
    HighPass,
    LowPass,
    BandPass,
    Notch,
    Peak,
    LowShelf,
    HighShelf,
    Tilt,
    DeEsser,
    HumRemove,
    Gate,
    Gain,
    Compressor,
    Limiter,
}

/// 필터 한 단계. 종류에 필요한 값만 읽고 나머지는 무시한다 (평평한 구조라 Dart에서 다루기 쉽다).
///
/// - HighPass·LowPass: [freq], [order](2·4·6·8)
/// - BandPass·Notch: [freq], [q]
/// - Peak: [freq], [q], [gain_db]
/// - LowShelf·HighShelf·Tilt: [freq], [gain_db]
/// - DeEsser: [freq], [threshold_db], [reduction_db]
/// - HumRemove: [freq](기본 주파수), [order](배음 수), [q]
/// - Gate: [threshold_db], [ratio], [reduction_db](최대 감소), [attack_ms], [hold_ms], [release_ms]
/// - DcRemove: 값 없음
/// - AiDenoise: [amount] (0..1)
/// - Gain: [gain_db]
/// - Compressor: [threshold_db], [ratio], [attack_ms], [release_ms], [knee_db], [makeup_db]
/// - Limiter: [ceiling_db], [release_ms]
pub struct EngineFilterStage {
    pub kind: EngineFilterKind,
    pub freq: f32,
    pub q: f32,
    pub order: u32,
    pub gain_db: f32,
    pub threshold_db: f32,
    pub ratio: f32,
    pub attack_ms: f32,
    pub release_ms: f32,
    pub knee_db: f32,
    pub makeup_db: f32,
    pub ceiling_db: f32,
    pub reduction_db: f32,
    pub amount: f32,
    pub hold_ms: f32,
}

impl From<EngineFilterStage> for Stage {
    fn from(f: EngineFilterStage) -> Stage {
        match f.kind {
            EngineFilterKind::HighPass => Stage::HighPass { freq: f.freq, order: f.order },
            EngineFilterKind::LowPass => Stage::LowPass { freq: f.freq, order: f.order },
            EngineFilterKind::BandPass => Stage::BandPass { freq: f.freq, q: f.q },
            EngineFilterKind::Notch => Stage::Notch { freq: f.freq, q: f.q },
            EngineFilterKind::Peak => Stage::Peak { freq: f.freq, q: f.q, gain_db: f.gain_db },
            EngineFilterKind::DcRemove => Stage::DcRemove,
            EngineFilterKind::AiDenoise => Stage::AiDenoise { amount: f.amount },
            EngineFilterKind::LowShelf => Stage::LowShelf { freq: f.freq, gain_db: f.gain_db },
            EngineFilterKind::HighShelf => Stage::HighShelf { freq: f.freq, gain_db: f.gain_db },
            EngineFilterKind::Tilt => Stage::Tilt { freq: f.freq, gain_db: f.gain_db },
            EngineFilterKind::DeEsser => {
                Stage::DeEsser { freq: f.freq, threshold_db: f.threshold_db, reduction_db: f.reduction_db }
            }
            EngineFilterKind::HumRemove => Stage::HumRemove { base: f.freq, harmonics: f.order, q: f.q },
            EngineFilterKind::Gate => Stage::Gate(crate::engine::filters::GateSpec {
                threshold_db: f.threshold_db,
                ratio: f.ratio,
                range_db: f.reduction_db,
                attack_ms: f.attack_ms,
                hold_ms: f.hold_ms,
                release_ms: f.release_ms,
            }),
            EngineFilterKind::Gain => Stage::Gain { db: f.gain_db },
            EngineFilterKind::Compressor => Stage::Compressor(CompressorSpec {
                threshold_db: f.threshold_db,
                ratio: f.ratio,
                attack_ms: f.attack_ms,
                release_ms: f.release_ms,
                knee_db: f.knee_db,
                makeup_db: f.makeup_db,
            }),
            EngineFilterKind::Limiter => Stage::Limiter { ceiling_db: f.ceiling_db, release_ms: f.release_ms },
        }
    }
}

/// [path]가 있는 디스크의 남은 공간(바이트). 알 수 없으면 0.
#[frb(sync)]
pub fn free_disk_bytes(path: String) -> u64 {
    fs4::available_space(std::path::Path::new(&path)).unwrap_or(0)
}

/// 구간 편집의 한 구간: 원본의 [start_frame]부터 [frames]프레임 (None이면 파일 끝까지 — 맨 뒤 구간만),
/// 또는 [silence]면 무음 [frames]프레임. 프레임은 원본 샘플레이트 기준이다.
pub struct EngineSegment {
    pub start_frame: u64,
    pub frames: Option<u64>,
    pub silence: bool,
}

impl EngineSegment {
    fn to_segment(&self) -> anyhow::Result<crate::engine::timeline::Segment> {
        use crate::engine::timeline::Segment;
        Ok(if self.silence {
            Segment::Silence { frames: self.frames.ok_or_else(|| anyhow::anyhow!("silence without a length"))? }
        } else {
            Segment::Source { start: self.start_frame, end: self.frames.map(|f| self.start_frame + f) }
        })
    }
}

/// 내보내기 소식의 종류. [Progress] 뒤에 Done·Cancelled·Failed 중 하나가 마지막으로 온다.
pub enum EngineExportState {
    Progress,
    Done,
    Cancelled,
    Failed,
}

/// 내보내기 중 흘러오는 소식. [state]에 따라 [progress](0..1)·[result]·[message]가 채워진다.
pub struct EngineExportEvent {
    pub state: EngineExportState,
    pub progress: f32,
    pub result: Option<EngineExportResult>,
    pub message: String,
}

impl EngineExportEvent {
    fn new(state: EngineExportState) -> Self {
        Self { state, progress: 0.0, result: None, message: String::new() }
    }
}

/// 내보내기 한 번. [run]은 재생과 따로 돌고 길이에 비례해 걸리며, [cancel]로 멈출 수 있다.
#[frb(opaque)]
pub struct ExportJob {
    cancel: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

impl ExportJob {
    #[frb(sync)]
    pub fn new() -> ExportJob {
        ExportJob { cancel: Default::default() }
    }

    /// 진행 중인 [run]을 멈춘다 (부분 파일은 지워지고 [EngineExportEvent::Cancelled]가 온다).
    #[frb(sync)]
    pub fn cancel(&self) {
        self.cancel.store(true, std::sync::atomic::Ordering::Relaxed);
    }

    /// 파일(또는 [start_sec]부터 [span_sec]초; [span_sec] <= 0이면 끝까지)을 [dest]에 쓴다.
    /// WAV는 [bits] 16·24(정수 PCM)·32(float), FLAC은 16·24. [rate]가 0이면 원본 샘플레이트, 아니면 그 값으로 바꾼다.
    /// [noise_power]가 비어 있지 않으면 재생과 같은 노이즈 감소를 [strength]로 건다. 그 뒤에 [filters]를 차례로 건다.
    /// [timeline]이 비어 있지 않으면 원본을 그 구간 목록대로 잘라 붙여 읽는다 (이때 범위는 늘 전체다 — [start_sec]·[span_sec]는 0).
    /// 끝나기 전에는 [dest]에 아무것도 쓰지 않는다 (`.partial`에 쓰고 이름을 바꾼다).
    /// 결과는 스트림의 마지막 소식(Done·Cancelled·Failed)으로 온다.
    #[allow(clippy::too_many_arguments)]
    pub fn run(
        &self,
        path: String,
        dest: String,
        format: EngineExportFormat,
        start_sec: f64,
        span_sec: f64,
        bits: u16,
        rate: u32,
        noise_power: Vec<f32>,
        strength: f32,
        filters: Vec<EngineFilterStage>,
        effects: EngineEffects,
        timeline: Vec<EngineSegment>,
        events: crate::frb_generated::StreamSink<EngineExportEvent>,
    ) {
        let outcome = (|| -> anyhow::Result<EngineExportResult> {
            let src_rate = waveform_rate(&path)?;
            let start_frame = (start_sec.max(0.0) * src_rate as f64).round() as u64;
            let frames = (span_sec > 0.0).then(|| ((span_sec * src_rate as f64).round() as u64).max(1));
            let noise = (!noise_power.is_empty()).then_some((noise_power, strength.clamp(0.0, 1.0)));
            let spec = export::ExportSpec {
                start_frame,
                frames,
                format: match format {
                    EngineExportFormat::Wav => export::Format::Wav,
                    EngineExportFormat::Flac => export::Format::Flac,
                },
                bits,
                rate: (rate > 0).then_some(rate),
                noise,
                filters: filters.into_iter().map(Stage::from).collect(),
                normalize: match effects.normalize {
                    EngineNormalize::Off => None,
                    EngineNormalize::Peak => Some(Normalize::Peak { target_db: effects.target_db }),
                    EngineNormalize::Loudness => Some(Normalize::Loudness { target_lufs: effects.target_db }),
                },
                fade: Fade { in_sec: effects.fade_in_sec.max(0.0), out_sec: effects.fade_out_sec.max(0.0) },
                timeline: if timeline.is_empty() {
                    None
                } else {
                    Some(timeline.iter().map(EngineSegment::to_segment).collect::<anyhow::Result<_>>()?)
                },
            };
            let mut progress = |p: f32| {
                let _ = events.add(EngineExportEvent { progress: p, ..EngineExportEvent::new(EngineExportState::Progress) });
            };
            let done = export::export(
                std::path::Path::new(&path),
                std::path::Path::new(&dest),
                spec,
                &self.cancel,
                &mut progress,
            )?;
            Ok(EngineExportResult {
                duration_ms: (done.frames * 1000 / done.sample_rate as u64).min(u32::MAX as u64) as u32,
                sample_rate: done.sample_rate,
                channels: done.channels,
                bytes: done.bytes,
                gain_db: done.gain_db,
                gain_limited: done.gain_limited,
            })
        })();
        let last = match outcome {
            Ok(r) => EngineExportEvent {
                progress: 1.0,
                result: Some(r),
                ..EngineExportEvent::new(EngineExportState::Done)
            },
            Err(e) if e.downcast_ref::<export::Cancelled>().is_some() => {
                EngineExportEvent::new(EngineExportState::Cancelled)
            }
            Err(e) => EngineExportEvent {
                message: format!("{e:#}"),
                ..EngineExportEvent::new(EngineExportState::Failed)
            },
        };
        let _ = events.add(last);
    }
}

/// 입력 장치 하나. [id]를 저장해 두었다가 `AudioRecorder.open`에 넘긴다.
pub struct EngineInputDevice {
    pub id: String,
    pub name: String,
    pub channels: u16,
    pub sample_rate: u32,
    pub is_default: bool,
}

/// 입력 장치 목록.
pub fn list_input_devices() -> anyhow::Result<Vec<EngineInputDevice>> {
    Ok(crate::engine::record::input_devices()?
        .into_iter()
        .map(|d| EngineInputDevice {
            id: d.id,
            name: d.name,
            channels: d.channels,
            sample_rate: d.sample_rate,
            is_default: d.is_default,
        })
        .collect())
}

/// 녹음 상태.
pub enum EngineRecordState {
    /// 레벨만 잰다 (녹음 전).
    Monitor,
    Recording,
    Paused,
}

/// 열린 입력 하나 (→ 24비트 WAV). 처음에는 레벨만 재고 [record]로 녹음을 시작한다.
/// [stop]으로 마치거나 [cancel]로 버린다. Dart에서 dispose()하면 버린다.
#[frb(opaque)]
pub struct AudioRecorder {
    inner: crate::engine::record::Recorder,
}

/// 입력 상태. [peak]는 마지막으로 읽은 뒤 가장 큰 |샘플|(0..1, 읽으면 0으로 돌아간다; 녹음 전에도 잰다).
pub struct EngineRecordStatus {
    pub state: EngineRecordState,
    /// 녹음한 길이 (일시정지 동안은 늘지 않는다).
    pub elapsed_ms: u32,
    /// 디스크가 따라오지 못해 버린 길이 (보통 0).
    pub dropped_ms: u32,
    pub peak: f32,
    /// 장치가 사라졌거나 쓰지 못했다. 녹음은 거기서 멈췄고 [stop]하면 거기까지 남는다.
    pub error: Option<String>,
}

/// 마친 녹음.
pub struct EngineRecordResult {
    pub duration_ms: u32,
    pub sample_rate: u32,
    pub channels: u16,
    pub bytes: u64,
}

impl AudioRecorder {
    /// [device_id](`list_input_devices`의 id; None이면 기본 장치)의 입력을 연다. 찾지 못하면 기본 장치를 연다
    /// (`fell_back`). 입력 장치가 없으면 오류.
    pub fn open(device_id: Option<String>) -> anyhow::Result<AudioRecorder> {
        Ok(AudioRecorder { inner: crate::engine::record::Recorder::open(device_id.as_deref())? })
    }

    /// [path]에 녹음을 시작한다 (`<path>.partial`에 쓰고 마치면 이름을 바꾼다). 파일을 만들 수 없으면 오류.
    pub fn record(&self, path: String) -> anyhow::Result<()> {
        self.inner.record(PathBuf::from(path))
    }

    /// 일시정지하고, 그때까지 녹음한 것을 들어 볼 수 있는 파일 경로를 돌려준다 (이어서 녹음하기 전에 닫는다).
    pub fn pause(&self) -> anyhow::Result<String> {
        Ok(self.inner.pause()?.to_string_lossy().into_owned())
    }

    #[frb(sync)]
    pub fn resume(&self) {
        self.inner.resume();
    }

    #[frb(sync)]
    pub fn sample_rate(&self) -> u32 {
        self.inner.sample_rate
    }

    #[frb(sync)]
    pub fn channels(&self) -> u16 {
        self.inner.channels
    }

    #[frb(sync)]
    pub fn device_name(&self) -> String {
        self.inner.device_name.clone()
    }

    /// 찾는 장치가 없어 기본 장치를 열었다.
    #[frb(sync)]
    pub fn fell_back(&self) -> bool {
        self.inner.fell_back
    }

    #[frb(sync)]
    pub fn status(&self) -> EngineRecordStatus {
        use crate::engine::record::{PAUSED, RECORDING};
        let s = self.inner.status();
        let ms = |frames: u64| to_u32(frames * 1000 / self.inner.sample_rate.max(1) as u64);
        EngineRecordStatus {
            state: match s.state {
                RECORDING => EngineRecordState::Recording,
                PAUSED => EngineRecordState::Paused,
                _ => EngineRecordState::Monitor,
            },
            elapsed_ms: ms(s.captured),
            dropped_ms: ms(s.dropped),
            peak: s.peak,
            error: s.error,
        }
    }

    /// 녹음을 마치고 파일을 남긴다 (입력도 닫는다).
    pub fn stop(&self) -> anyhow::Result<EngineRecordResult> {
        let r = self.inner.stop()?;
        Ok(EngineRecordResult {
            duration_ms: to_u32(r.frames * 1000 / r.sample_rate.max(1) as u64),
            sample_rate: r.sample_rate,
            channels: r.channels,
            bytes: r.bytes,
        })
    }

    /// 녹음하던 것을 버리고 입력을 닫는다 (파일을 남기지 않는다).
    pub fn cancel(&self) {
        self.inner.cancel();
    }
}