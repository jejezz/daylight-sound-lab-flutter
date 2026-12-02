//! cpal 출력: 장치의 기본 형식으로 스트림을 열고, 링 버퍼의 스테레오 f32를 장치 채널·형식으로 옮긴다.

use std::sync::atomic::Ordering;
use std::sync::Arc;

use anyhow::{anyhow, Result};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{Device, FromSample, SampleFormat, SizedSample, Stream, SupportedStreamConfig};
use rtrb::Consumer;

use super::Shared;

pub fn default_device() -> Result<(Device, SupportedStreamConfig)> {
    let host = cpal::default_host();
    let device = host.default_output_device().ok_or_else(|| anyhow!("no audio output device"))?;
    let config = device.default_output_config().map_err(|e| anyhow!("output device: {e}"))?;
    Ok((device, config))
}

pub fn start(
    device: &Device,
    config: SupportedStreamConfig,
    consumer: Consumer<f32>,
    shared: Arc<Shared>,
) -> Result<Stream> {
    let stream = match config.sample_format() {
        SampleFormat::F32 => build::<f32>(device, config, consumer, shared),
        SampleFormat::F64 => build::<f64>(device, config, consumer, shared),
        SampleFormat::I16 => build::<i16>(device, config, consumer, shared),
        SampleFormat::I32 => build::<i32>(device, config, consumer, shared),
        SampleFormat::U16 => build::<u16>(device, config, consumer, shared),
        SampleFormat::I8 => build::<i8>(device, config, consumer, shared),
        SampleFormat::U8 => build::<u8>(device, config, consumer, shared),
        other => Err(anyhow!("unsupported output sample format: {other}")),
    }?;
    stream.play().map_err(|e| anyhow!("cannot start output: {e}"))?;
    Ok(stream)
}

fn build<T>(device: &Device, config: SupportedStreamConfig, mut consumer: Consumer<f32>, shared: Arc<Shared>) -> Result<Stream>
where
    T: SizedSample + FromSample<f32>,
{
    let channels = config.channels() as usize;
    let err_shared = shared.clone();
    let mut seen_generation = 0u64;
    let stream = device
        .build_output_stream::<T, _, _>(
            config.config(),
            move |data: &mut [T], _| {
                // 탐색: 남은 샘플을 버리고 확인한다.
                let generation = shared.generation.load(Ordering::Acquire);
                if generation != seen_generation {
                    let n = consumer.slots();
                    if let Ok(chunk) = consumer.read_chunk(n) {
                        chunk.commit_all();
                    }
                    seen_generation = generation;
                    shared.ack_generation.store(generation, Ordering::Release);
                }

                if !shared.playing.load(Ordering::Acquire) {
                    data.fill(T::EQUILIBRIUM);
                    return;
                }
                let volume = f32::from_bits(shared.volume_bits.load(Ordering::Relaxed));
                let mut played = 0u64;
                for frame in data.chunks_mut(channels) {
                    if consumer.slots() >= 2 {
                        let l = consumer.pop().unwrap_or(0.0) * volume;
                        let r = consumer.pop().unwrap_or(0.0) * volume;
                        if channels == 1 {
                            frame[0] = T::from_sample((l + r) * 0.5);
                        } else {
                            frame[0] = T::from_sample(l);
                            frame[1] = T::from_sample(r);
                            for s in &mut frame[2..] {
                                *s = T::EQUILIBRIUM;
                            }
                        }
                        played += 1;
                    } else {
                        frame.fill(T::EQUILIBRIUM);
                        if shared.eof.load(Ordering::Acquire) && consumer.slots() == 0 {
                            shared.finished.store(true, Ordering::Release);
                            shared.playing.store(false, Ordering::Release);
                        }
                    }
                }
                shared.played_frames.fetch_add(played, Ordering::Relaxed);
            },
            move |e| err_shared.set_error(format!("audio output: {e}")),
            None,
        )
        .map_err(|e| anyhow!("cannot open output stream: {e}"))?;
    Ok(stream)
}
