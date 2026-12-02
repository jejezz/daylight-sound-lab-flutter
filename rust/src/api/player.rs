//! Dart에 보이는 재생 API (flutter_rust_bridge). 실제 일은 `crate::engine`이 한다.
//! 시간은 ms 단위 u32로 주고받는다 (Dart에서 BigInt가 아닌 int가 되도록; 약 49일까지).

use std::path::PathBuf;

use flutter_rust_bridge::frb;

use crate::engine::{denoise, spectrogram};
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
pub struct EnginePeaks {
    pub sample_rate: u32,
    pub frames_per_peak: u32,
    pub mins: Vec<f32>,
    pub maxs: Vec<f32>,
}

/// 파일을 끝까지 디코딩해 파형 피크를 만든다 (재생과 따로 돈다; 긴 파일은 수 초 걸린다).
pub fn compute_waveform(path: String) -> anyhow::Result<EnginePeaks> {
    let p = waveform::compute(std::path::Path::new(&path), FRAMES_PER_PEAK)?;
    Ok(EnginePeaks { sample_rate: p.sample_rate, frames_per_peak: p.frames_per_peak, mins: p.mins, maxs: p.maxs })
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
