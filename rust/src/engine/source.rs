//! 파일 → 디코딩된 스테레오 f32. symphonia 0.6 위의 얇은 층.

use std::fs::File;
use std::path::Path;

use anyhow::{anyhow, bail, Context, Result};
use symphonia::core::codecs::audio::{AudioDecoder, AudioDecoderOptions};
use symphonia::core::errors::Error as SymError;
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo, TrackType};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::units::{Time, TimeBase};

/// 파일 머리말에서 읽은 형식 정보.
#[derive(Debug, Clone, PartialEq)]
pub struct SourceInfo {
    pub codec: String,
    pub sample_rate: u32,
    pub channels: u16,
    pub bits_per_sample: Option<u32>,
    pub duration_ms: Option<u64>,
}

pub struct Source {
    format: Box<dyn FormatReader>,
    decoder: Box<dyn AudioDecoder>,
    track_id: u32,
    time_base: Option<TimeBase>,
    pub info: SourceInfo,
    /// 디코더가 내놓은 원래 채널 순서의 샘플 (패킷마다 덮어쓴다).
    scratch: Vec<f32>,
    /// 정확한 탐색 뒤, 목표 지점 앞이라 버려야 할 프레임 수.
    skip_frames: u64,
}

impl Source {
    pub fn open(path: &Path) -> Result<Source> {
        let file = File::open(path).with_context(|| format!("cannot open {}", path.display()))?;
        let mss = MediaSourceStream::new(Box::new(file), Default::default());
        let mut hint = Hint::new();
        if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
            hint.with_extension(ext);
        }
        let format = symphonia::default::get_probe()
            .probe(&hint, mss, FormatOptions::default(), MetadataOptions::default())
            .map_err(|e| anyhow!("unsupported or damaged file: {e}"))?;

        let track = format.default_track(TrackType::Audio).ok_or_else(|| anyhow!("no audio track"))?;
        let track_id = track.id;
        let time_base = track.time_base;
        let params = track
            .codec_params
            .as_ref()
            .and_then(|c| c.audio())
            .ok_or_else(|| anyhow!("no audio codec parameters"))?
            .clone();
        let sample_rate = params.sample_rate.ok_or_else(|| anyhow!("unknown sample rate"))?;
        let channels = params.channels.as_ref().map(|c| c.count()).unwrap_or(0) as u16;

        let duration_ms = match (track.num_frames, time_base, track.duration) {
            (Some(frames), _, _) => Some(frames * 1000 / sample_rate as u64),
            (None, Some(tb), Some(d)) => tb.calc_duration(d).map(|t| t.as_millis().max(0) as u64),
            _ => None,
        };

        let codecs = symphonia::default::get_codecs();
        let short = codecs
            .get_audio_decoder(params.codec)
            .map(|r| r.codec.info.short_name)
            .unwrap_or("unknown");
        let decoder = codecs
            .make_audio_decoder(&params, &AudioDecoderOptions::default())
            .map_err(|e| anyhow!("unsupported codec ({short}): {e}"))?;

        Ok(Source {
            format,
            decoder,
            track_id,
            time_base,
            info: SourceInfo {
                codec: display_codec(short),
                sample_rate,
                channels,
                bits_per_sample: params.bits_per_sample,
                duration_ms,
            },
            scratch: Vec::new(),
            skip_frames: 0,
        })
    }

    /// 다음 패킷을 디코딩해 스테레오 인터리브 샘플을 [out] 뒤에 붙인다. 끝이면 `false`.
    /// 모노는 양쪽에 같은 값을, 3채널 이상은 앞의 두 채널을 쓴다.
    pub fn read_stereo(&mut self, out: &mut Vec<f32>) -> Result<bool> {
        loop {
            let packet = match self.format.next_packet() {
                Ok(Some(p)) => p,
                Ok(None) => return Ok(false),
                // 트랙 구성이 바뀌는 연결 스트림은 아직 다루지 않는다: 거기서 끝낸다.
                Err(SymError::ResetRequired) => return Ok(false),
                Err(e) => bail!("read error: {e}"),
            };
            if packet.track_id != self.track_id {
                continue;
            }
            let buf = match self.decoder.decode(&packet) {
                Ok(b) => b,
                // 깨진 패킷 하나는 건너뛴다 (symphonia 권장).
                Err(SymError::DecodeError(_)) | Err(SymError::IoError(_)) => continue,
                Err(e) => bail!("decode error: {e}"),
            };
            let frames = buf.frames();
            let chans = buf.spec().channels().count().max(1);
            buf.copy_to_vec_interleaved(&mut self.scratch);

            let skip = (self.skip_frames.min(frames as u64)) as usize;
            self.skip_frames -= skip as u64;
            let src = &self.scratch[skip * chans..frames * chans];
            out.reserve((frames - skip) * 2);
            for f in src.chunks_exact(chans) {
                let l = f[0];
                let r = if chans > 1 { f[1] } else { l };
                out.push(l);
                out.push(r);
            }
            return Ok(true);
        }
    }

    /// [ms] 위치로 옮긴다. 이후 [read_stereo]는 정확히 그 지점부터 내놓는다.
    pub fn seek(&mut self, ms: u64) -> Result<()> {
        let seeked = self
            .format
            .seek(
                SeekMode::Accurate,
                SeekTo::Time { time: Time::from_millis_u64(ms), track_id: Some(self.track_id) },
            )
            .map_err(|e| anyhow!("seek failed: {e}"))?;
        self.decoder.reset();
        let ticks = (seeked.required_ts.get() - seeked.actual_ts.get()).max(0) as u64;
        self.skip_frames = match self.time_base {
            Some(tb) => {
                ticks * tb.numer.get() as u64 * self.info.sample_rate as u64 / tb.denom.get() as u64
            }
            None => ticks,
        };
        Ok(())
    }

    /// 프레임 번호 [frame]으로 옮긴다 ([seek]는 ms 단위라, 나머지 프레임은 더 버린다).
    pub fn seek_frame(&mut self, frame: u64) -> Result<()> {
        let rate = self.info.sample_rate as u64;
        let ms = frame * 1000 / rate;
        self.seek(ms)?;
        self.skip_frames += frame - ms * rate / 1000;
        Ok(())
    }
}

/// 레지스트리의 짧은 이름(소문자)을 화면용으로 바꾼다.
fn display_codec(short: &str) -> String {
    match short {
        "flac" => "FLAC".into(),
        "mp3" | "mp2" | "mp1" => short.to_uppercase(),
        "aac" => "AAC".into(),
        "vorbis" => "Vorbis".into(),
        "alac" => "ALAC".into(),
        s if s.starts_with("pcm") => "PCM".into(),
        s if s.starts_with("adpcm") => "ADPCM".into(),
        s => s.to_uppercase(),
    }
}
