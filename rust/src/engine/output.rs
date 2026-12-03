//! cpal 출력: 장치의 기본 형식으로 스트림을 열고, 링 버퍼의 스테레오 f32를 장치 채널·형식으로 옮긴다.

use std::sync::atomic::Ordering;
use std::sync::Arc;

use anyhow::{anyhow, Result};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{Device, FromSample, SampleFormat, SizedSample, Stream, SupportedStreamConfig};
use rtrb::Consumer;

use super::live::{LiveFilters, BLOCK_FRAMES};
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
    live: LiveFilters,
) -> Result<Stream> {
    let stream = match config.sample_format() {
        SampleFormat::F32 => build::<f32>(device, config, consumer, shared, live),
        SampleFormat::F64 => build::<f64>(device, config, consumer, shared, live),
        SampleFormat::I16 => build::<i16>(device, config, consumer, shared, live),
        SampleFormat::I32 => build::<i32>(device, config, consumer, shared, live),
        SampleFormat::U16 => build::<u16>(device, config, consumer, shared, live),
        SampleFormat::I8 => build::<i8>(device, config, consumer, shared, live),
        SampleFormat::U8 => build::<u8>(device, config, consumer, shared, live),
        other => Err(anyhow!("unsupported output sample format: {other}")),
    }?;
    stream.play().map_err(|e| anyhow!("cannot start output: {e}"))?;
    Ok(stream)
}

fn build<T>(
    device: &Device,
    config: SupportedStreamConfig,
    mut consumer: Consumer<f32>,
    shared: Arc<Shared>,
    mut live: LiveFilters,
) -> Result<Stream>
where
    T: SizedSample + FromSample<f32>,
{
    let channels = config.channels() as usize;
    let err_shared = shared.clone();
    let mut seen_generation = 0u64;
    // 링 버퍼에서 꺼내 필터를 거는 자리 (콜백 안에서 할당하지 않게 미리 잡는다).
    let mut block = vec![0f32; BLOCK_FRAMES * 2].into_boxed_slice();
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
                    live.reset(); // 이어지지 않는 소리: 필터 상태도 지운다.
                    shared.ack_generation.store(generation, Ordering::Release);
                }

                let playing = shared.playing.load(Ordering::Acquire);
                // 필터 미리듣기: 새 설정을 받는다 (멈춰 있으면 섞지 않고 바로).
                live.poll(playing);
                if !playing {
                    data.fill(T::EQUILIBRIUM);
                    return;
                }
                let volume = f32::from_bits(shared.volume_bits.load(Ordering::Relaxed));
                let mut played = 0usize;
                let mut frames = data.chunks_mut(channels);
                loop {
                    // 링 버퍼에서 한 덩어리를 꺼내 필터를 건 뒤 장치 형식으로 옮긴다.
                    let want = frames.len().min(BLOCK_FRAMES);
                    if want == 0 {
                        break;
                    }
                    let got = (consumer.slots() / 2).min(want);
                    let buf = &mut block[..got * 2];
                    if let Ok(chunk) = consumer.read_chunk(got * 2) {
                        let (a, b) = chunk.as_slices();
                        buf[..a.len()].copy_from_slice(a);
                        buf[a.len()..].copy_from_slice(b);
                        chunk.commit_all();
                    }
                    live.process(buf);
                    for (frame, lr) in (&mut frames).take(got).zip(buf.as_chunks::<2>().0) {
                        let (l, r) = (lr[0] * volume, lr[1] * volume);
                        if channels == 1 {
                            frame[0] = T::from_sample((l + r) * 0.5);
                        } else {
                            frame[0] = T::from_sample(l);
                            frame[1] = T::from_sample(r);
                            for s in &mut frame[2..] {
                                *s = T::EQUILIBRIUM;
                            }
                        }
                    }
                    played += got;
                    if got < want {
                        // 버퍼가 비었다: 나머지는 무음. 파일 끝이면 끝났다고 알린다.
                        for frame in frames {
                            frame.fill(T::EQUILIBRIUM);
                        }
                        if shared.eof.load(Ordering::Acquire) && consumer.slots() < 2 {
                            shared.finished.store(true, Ordering::Release);
                            shared.playing.store(false, Ordering::Release);
                        }
                        break;
                    }
                }
                shared.played_frames.fetch_add(played as u64, Ordering::Relaxed);
            },
            move |e| err_shared.set_error(format!("audio output: {e}")),
            None,
        )
        .map_err(|e| anyhow!("cannot open output stream: {e}"))?;
    Ok(stream)
}
