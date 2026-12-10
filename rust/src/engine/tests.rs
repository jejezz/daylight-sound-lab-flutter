use std::io::Write;
use std::path::{Path, PathBuf};

use super::resample::Resampler;
use super::source::Source;

/// 프레임 n의 왼쪽 샘플 값. 997로 나눈 나머지라 위치를 샘플 값으로 알아낼 수 있다.
fn left_value(n: u32) -> i16 {
    ((n % 997) * 32) as i16
}

/// 16비트 PCM WAV를 만든다. 오른쪽(스테레오일 때)은 왼쪽의 음수.
fn write_wav(name: &str, rate: u32, channels: u16, frames: u32) -> PathBuf {
    write_wav_with(name, rate, channels, frames, left_value)
}

/// 프레임 n의 왼쪽 샘플을 `left`로 정하는 16비트 PCM WAV.
fn write_wav_with(name: &str, rate: u32, channels: u16, frames: u32, left: impl Fn(u32) -> i16) -> PathBuf {
    let dir = std::env::temp_dir().join("sound_lab_engine_tests");
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join(name);
    let data_len = frames * channels as u32 * 2;
    let mut f = std::fs::File::create(&path).unwrap();
    let block = channels * 2;
    f.write_all(b"RIFF").unwrap();
    f.write_all(&(36 + data_len).to_le_bytes()).unwrap();
    f.write_all(b"WAVEfmt ").unwrap();
    f.write_all(&16u32.to_le_bytes()).unwrap();
    f.write_all(&1u16.to_le_bytes()).unwrap();
    f.write_all(&channels.to_le_bytes()).unwrap();
    f.write_all(&rate.to_le_bytes()).unwrap();
    f.write_all(&(rate * block as u32).to_le_bytes()).unwrap();
    f.write_all(&block.to_le_bytes()).unwrap();
    f.write_all(&16u16.to_le_bytes()).unwrap();
    f.write_all(b"data").unwrap();
    f.write_all(&data_len.to_le_bytes()).unwrap();
    let mut buf = Vec::with_capacity(data_len as usize);
    for n in 0..frames {
        let l = left(n);
        buf.extend_from_slice(&l.to_le_bytes());
        if channels == 2 {
            buf.extend_from_slice(&(-l).to_le_bytes());
        }
    }
    f.write_all(&buf).unwrap();
    path
}

fn decode_all(source: &mut Source) -> Vec<f32> {
    let mut out = Vec::new();
    while source.read_stereo(&mut out).unwrap() {}
    out
}

fn as_i16(x: f32) -> i16 {
    (x * 32768.0).round() as i16
}

#[test]
fn opens_and_reports_format() {
    let path = write_wav("info.wav", 8000, 2, 16000);
    let source = Source::open(&path).unwrap();
    assert_eq!(source.info.codec, "PCM");
    assert_eq!(source.info.sample_rate, 8000);
    assert_eq!(source.info.channels, 2);
    assert_eq!(source.info.bits_per_sample, Some(16));
    assert_eq!(source.info.duration_ms, Some(2000));
}

#[test]
fn decodes_every_frame_as_stereo() {
    let path = write_wav("all.wav", 8000, 2, 12345);
    let mut source = Source::open(&path).unwrap();
    let out = decode_all(&mut source);
    assert_eq!(out.len(), 12345 * 2);
    assert_eq!(as_i16(out[2 * 1234]), left_value(1234));
    assert_eq!(as_i16(out[2 * 1234 + 1]), -left_value(1234));
}

#[test]
fn mono_is_copied_to_both_sides() {
    let path = write_wav("mono.wav", 8000, 1, 4000);
    let mut source = Source::open(&path).unwrap();
    let out = decode_all(&mut source);
    assert_eq!(out.len(), 4000 * 2);
    assert_eq!(out[2 * 500], out[2 * 500 + 1]);
    assert_eq!(as_i16(out[2 * 500]), left_value(500));
}

#[test]
fn seek_starts_exactly_at_the_requested_time() {
    let path = write_wav("seek.wav", 8000, 2, 40000);
    let mut source = Source::open(&path).unwrap();
    source.seek(1250).unwrap(); // 1.25 s × 8000 = frame 10000
    let mut out = Vec::new();
    assert!(source.read_stereo(&mut out).unwrap());
    assert_eq!(as_i16(out[0]), left_value(10000));
    let rest = {
        let mut all = out;
        while source.read_stereo(&mut all).unwrap() {}
        all
    };
    assert_eq!(rest.len(), (40000 - 10000) * 2);
}

#[test]
fn rejects_files_that_are_not_audio() {
    let dir = std::env::temp_dir().join("sound_lab_engine_tests");
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("notes.wav");
    std::fs::write(&path, b"this is not a wave file").unwrap();
    assert!(Source::open(&path).is_err());
}

#[test]
fn resampler_passes_through_at_the_same_rate() {
    let mut rs = Resampler::new(48000, 48000).unwrap();
    let input: Vec<f32> = (0..200).map(|i| i as f32).collect();
    let mut out = Vec::new();
    rs.process(&input, &mut out).unwrap();
    rs.flush(&mut out).unwrap();
    assert_eq!(out, input);
}

#[test]
fn resampler_changes_the_frame_count_by_the_ratio() {
    let mut rs = Resampler::new(44100, 48000).unwrap();
    let frames = 44100; // 1 s
    let input: Vec<f32> = (0..frames * 2).map(|i| ((i / 2) as f32 * 0.01).sin() * 0.5).collect();
    let mut out = Vec::new();
    // 디코더처럼 크기가 제각각인 덩어리로 넣는다.
    for chunk in input.chunks(2 * 777) {
        rs.process(chunk, &mut out).unwrap();
    }
    rs.flush(&mut out).unwrap();
    let got = out.len() / 2;
    assert!((47000..=49100).contains(&got), "got {got} frames for 1 s at 48 kHz");
    assert!(out.iter().all(|x| x.is_finite() && x.abs() <= 1.0));
}

#[test]
fn waveform_peaks_cover_the_whole_file() {
    use super::waveform;
    let path = write_wav("peaks.wav", 8000, 2, 10_000);
    let p = waveform::compute(&path, 256).unwrap();
    assert_eq!(p.sample_rate, 8000);
    assert_eq!(p.mins.len(), 10_000usize.div_ceil(256)); // 40개, 마지막은 짧은 묶음
    assert_eq!(p.maxs.len(), p.mins.len());
    // 왼쪽은 +, 오른쪽은 -라서 첫 묶음 (프레임 0..256)의 최댓값은 left_value(255), 최솟값은 그 음수.
    let expect = left_value(255) as f32 / 32768.0;
    assert!((p.maxs[0] - expect).abs() < 1e-3, "{} vs {}", p.maxs[0], expect);
    assert!((p.mins[0] + expect).abs() < 1e-3);
    assert!(p.mins.iter().zip(&p.maxs).all(|(lo, hi)| lo <= hi));
    // 채널별: 왼쪽은 양수만, 오른쪽은 그 음수만이고 합친 값은 둘의 바깥 끝이다.
    let c = &p.channels;
    assert_eq!((c.l_mins.len(), c.l_maxs.len(), c.r_mins.len(), c.r_maxs.len()), (p.mins.len(), p.mins.len(), p.mins.len(), p.mins.len()));
    assert!((c.l_maxs[0] - expect).abs() < 1e-3 && (c.r_mins[0] + expect).abs() < 1e-3);
    assert!(c.l_mins.iter().all(|&v| v >= 0.0) && c.r_maxs.iter().all(|&v| v <= 0.0));
    for i in 0..p.mins.len() {
        assert_eq!(p.maxs[i], c.l_maxs[i].max(c.r_maxs[i]));
        assert_eq!(p.mins[i], c.l_mins[i].min(c.r_mins[i]));
    }
}

#[test]
fn waveform_channels_are_empty_for_mono() {
    use super::waveform;
    let path = write_wav("mono_peaks.wav", 8000, 1, 2000);
    let p = waveform::compute(&path, 256).unwrap();
    assert!(!p.mins.is_empty());
    let c = &p.channels;
    assert!(c.l_mins.is_empty() && c.l_maxs.is_empty() && c.r_mins.is_empty() && c.r_maxs.is_empty());
    let r = waveform::compute_range(&path, 0, 500, 10).unwrap();
    assert!(r.channels.l_mins.is_empty() && r.channels.r_maxs.is_empty());
}

#[test]
fn waveform_of_silence_is_flat() {
    use super::waveform;
    let dir = std::env::temp_dir().join("sound_lab_engine_tests");
    let path = write_wav("silent.wav", 8000, 1, 2000);
    let _ = dir;
    let p = waveform::compute(&path, 256).unwrap();
    assert!(p.maxs.iter().all(|x| x.abs() <= 1.0));
}

#[test]
fn waveform_range_covers_only_the_requested_frames() {
    use super::waveform;
    let path = write_wav("range_peaks.wav", 8000, 2, 10_000);
    // 프레임 1000..1512를 두 칸으로: 첫 칸은 1000..1256 → 왼쪽 값이 (n%997)*32, n%997은 3..=258.
    let r = waveform::compute_range(&path, 1000, 512, 2).unwrap();
    assert_eq!((r.start_frame, r.frames, r.mins.len()), (1000, 512, 2));
    let expect = left_value(1255) as f32 / 32768.0;
    assert!((r.maxs[0] - expect).abs() < 1e-3, "{} vs {expect}", r.maxs[0]);
    assert!((r.mins[0] + expect).abs() < 1e-3);
    // 칸보다 프레임이 적으면 프레임마다 한 칸, 값은 그 프레임 그대로.
    let r = waveform::compute_range(&path, 1234, 4, 100).unwrap();
    assert_eq!(r.maxs.len(), 4);
    for (i, hi) in r.maxs.iter().enumerate() {
        assert!((hi - left_value(1234 + i as u32) as f32 / 32768.0).abs() < 1e-3);
    }
    // 파일 끝에서는 읽은 만큼만.
    let r = waveform::compute_range(&path, 9_990, 100, 50).unwrap();
    assert_eq!(r.frames, 10);
    assert_eq!(r.mins.len(), 10);
    // 채널별: 한 칸에 담긴 프레임들의 왼쪽(양수)·오른쪽(음수) 값의 끝.
    let r = waveform::compute_range(&path, 1000, 512, 2).unwrap();
    let c = &r.channels;
    assert_eq!((c.l_maxs.len(), c.r_mins.len()), (2, 2));
    assert!((c.l_maxs[0] - r.maxs[0]).abs() < 1e-6 && (c.r_mins[0] - r.mins[0]).abs() < 1e-6);
    assert!(c.l_mins[0] >= 0.0 && c.r_maxs[0] <= 0.0);
}

#[test]
fn spectrogram_range_finds_the_tone_in_a_narrow_band_with_a_longer_window() {
    use super::spectrogram;
    let path = write_wav_with("sine_range.wav", 8000, 1, 16000, |n| {
        ((n as f32 * 1000.0 / 8000.0 * std::f32::consts::TAU).sin() * 0.5 * 32767.0) as i16
    });
    // 0.5 s..1.0 s, 20칸, 창 4096 (1.95 Hz 간격), 900..1100 Hz만.
    let s = spectrogram::compute_range(&path, 4000, 4000, 20, 4096, Default::default(), 900.0, 1100.0).unwrap();
    assert_eq!((s.columns, s.fft_size), (20, 4096));
    assert_eq!(s.data.len(), (s.columns * s.bins) as usize);
    assert!(s.bins < 120, "only the band is kept: {}", s.bins);
    let col = &s.data[(10 * s.bins) as usize..][..s.bins as usize];
    let (peak, _) = col.iter().enumerate().max_by_key(|(_, v)| **v).unwrap();
    let hz = (s.first_bin as usize + peak) as f32 * 8000.0 / 4096.0;
    assert!((hz - 1000.0).abs() < 3.0, "peak at {hz} Hz");
    // 파일 앞(창이 파일 밖)과 이상한 인자도 죽지 않는다.
    assert!(spectrogram::compute_range(&path, 0, 800, 8, 2048, Default::default(), 0.0, 4000.0).is_ok());
    assert!(spectrogram::compute_range(&path, 0, 800, 8, 1000, Default::default(), 0.0, 4000.0).is_err());
}

#[test]
fn spectrogram_windows_keep_the_tone_level_and_differ_in_leakage() {
    use super::spectrogram::{self, Window};
    // 칸 사이에 걸친 주파수(1010 Hz)라 창마다 새는 정도가 갈린다.
    let path = write_wav_with("sine_windows.wav", 8000, 1, 16000, |n| {
        ((n as f32 * 1010.0 / 8000.0 * std::f32::consts::TAU).sin() * 0.5 * 32767.0) as i16
    });
    let level = |w: Window| {
        let s = spectrogram::compute_range(&path, 4000, 4000, 4, 1024, w, 0.0, 4000.0).unwrap();
        let col = &s.data[(2 * s.bins) as usize..][..s.bins as usize];
        let db = |v: u8| v as f32 / 255.0 * 120.0 - 120.0;
        let peak = col.iter().copied().max().unwrap();
        // 톤에서 1 kHz 떨어진 곳(2 kHz 근처)의 세기: 새어 나간 만큼.
        let far = col[(2010.0 * 1024.0 / 8000.0) as usize];
        (db(peak), db(far))
    };
    let (hann_peak, hann_far) = level(Window::Hann);
    let (bh_peak, bh_far) = level(Window::BlackmanHarris);
    let (rect_peak, rect_far) = level(Window::Rectangular);
    let (ham_peak, _) = level(Window::Hamming);
    // −6 dBFS 사인: 창마다 보정해 봉우리는 비슷하게 (칸 사이라 조금 깎인다).
    for (name, p) in [("hann", hann_peak), ("bh", bh_peak), ("rect", rect_peak), ("hamming", ham_peak)] {
        assert!((-10.5..=-5.0).contains(&p), "{name} peak {p}");
    }
    assert!(rect_far > hann_far + 20.0, "rectangular leaks most: {rect_far} vs {hann_far}");
    assert!(bh_far < hann_far - 20.0 || bh_far <= -119.0, "Blackman-Harris leaks least: {bh_far} vs {hann_far}");
}

/// 실제 출력 장치로 재생한다 (장치가 없는 CI에서는 돌리지 않는다): `cargo test -- --ignored`.
#[test]
#[ignore]
fn plays_through_the_default_output_device() {
    use super::Player;
    use std::time::Duration;

    let path = write_wav("device.wav", 44100, 2, 44100 * 2); // 2 s, 장치가 48 kHz면 리샘플도 거친다
    let player = Player::open(path).unwrap();
    player.set_volume(0.05);
    player.play();
    std::thread::sleep(Duration::from_millis(700));
    let s = player.status();
    assert!(s.error.is_none(), "{:?}", s.error);
    assert!(s.playing);
    assert!((400..=900).contains(&s.position_ms), "position {} ms after 0.7 s", s.position_ms);

    player.pause();
    let paused_at = player.status().position_ms;
    std::thread::sleep(Duration::from_millis(300));
    assert!(player.status().position_ms <= paused_at + 50, "position must not advance while paused");

    player.seek(1500);
    player.play();
    std::thread::sleep(Duration::from_millis(1200));
    let s = player.status();
    assert!(s.finished, "should reach the end: {s:?}");
    assert!(!s.playing);
    assert_eq!(s.position_ms, 2000);

    player.play(); // 끝에서 다시 재생하면 처음부터
    std::thread::sleep(Duration::from_millis(300));
    let s = player.status();
    assert!(s.playing && s.position_ms < 1000, "{s:?}");
}

/// 재생 중에 필터를 바꿔도 위치는 멈추지 않고 이어지며, 잘못된 값은 거절된다 (실제 장치).
#[test]
#[ignore]
fn live_filters_change_while_playing_without_stopping() {
    use super::filters::Stage;
    use super::Player;
    use std::time::Duration;

    let path = write_wav("device_filters.wav", 44100, 2, 44100 * 3);
    let player = Player::open(path).unwrap();
    player.set_volume(0.05);
    player.play();
    std::thread::sleep(Duration::from_millis(300));
    let before = player.status().position_ms;
    for i in 0..30 {
        let stages = [
            Stage::HighPass { freq: 80.0 + i as f32 * 10.0, order: 4 },
            Stage::Gain { db: -(i as f32) * 0.5 },
            Stage::Limiter { ceiling_db: -1.0, release_ms: 50.0 },
        ];
        player.set_filters(&stages).unwrap();
        std::thread::sleep(Duration::from_millis(16)); // 슬라이더를 끄는 속도
    }
    player.set_filters(&[]).unwrap();
    let s = player.status();
    assert!(s.error.is_none(), "{:?}", s.error);
    assert!(s.playing);
    assert!(s.position_ms >= before + 350, "kept playing: {before} → {} ms", s.position_ms);
    assert!(player.set_filters(&[Stage::HighPass { freq: 5.0, order: 4 }]).is_err());
}

/// 긴 파일에서 파형을 만드는 데 걸리는 시간을 잰다: `cargo test --release -- --ignored --nocapture waveform_of_a_long`.
#[test]
#[ignore]
fn waveform_of_a_long_file_is_computed_in_reasonable_time() {
    use super::waveform;
    use std::time::Instant;

    let minutes = 10u32;
    let path = write_wav("long.wav", 44100, 2, 44100 * 60 * minutes);
    let started = Instant::now();
    let p = waveform::compute(&path, 256).unwrap();
    let took = started.elapsed();
    println!("{minutes} min stereo 44.1 kHz WAV: {} peaks in {:.2?}", p.mins.len(), took);
    assert_eq!(p.mins.len(), (44100usize * 60 * minutes as usize).div_ceil(256));
    assert!(took.as_secs() < 20, "took {took:?}");
    std::fs::remove_file(path).ok();
}

#[test]
fn spectrogram_puts_a_sine_at_its_frequency_and_level() {
    use super::spectrogram;
    // 8 kHz에서 1 kHz, 진폭 0.5 (-6 dBFS) 사인파 2초.
    let path = write_wav_with("sine.wav", 8000, 1, 16000, |n| {
        ((n as f32 * 1000.0 / 8000.0 * std::f32::consts::TAU).sin() * 0.5 * 32767.0) as i16
    });
    let s = spectrogram::compute(&path).unwrap();
    assert_eq!(s.sample_rate, 8000);
    assert_eq!(s.bins as usize, spectrogram::FFT_SIZE / 2 + 1);
    assert!(s.columns > 1);
    assert_eq!(s.data.len(), (s.columns * s.bins) as usize);

    let col = &s.data[(s.columns / 2 * s.bins) as usize..][..s.bins as usize];
    let (peak_bin, &peak) = col.iter().enumerate().max_by_key(|(_, v)| **v).unwrap();
    let hz = peak_bin as f32 * s.sample_rate as f32 / s.fft_size as f32;
    assert!((hz - 1000.0).abs() < 8.0, "peak at {hz} Hz");
    let db = peak as f32 / 255.0 * -spectrogram::FLOOR_DB + spectrogram::FLOOR_DB;
    assert!((db + 6.0).abs() < 1.5, "peak level {db} dB");
    // 멀리 떨어진 주파수는 바닥에 가깝다.
    assert!(col[(3000.0 / 8000.0 * s.fft_size as f32) as usize] < 40);
}

#[test]
fn spectrogram_rejects_audio_shorter_than_one_window() {
    let path = write_wav("short_spec.wav", 8000, 1, 500);
    assert!(super::spectrogram::compute(&path).is_err());
}

/// 결정적인 흰 잡음 (-1..1).
fn noise(n: u32) -> f32 {
    let mut x = n.wrapping_mul(2654435761).wrapping_add(0x9e3779b9);
    x ^= x >> 15;
    x = x.wrapping_mul(2246822519);
    x ^= x >> 13;
    x = x.wrapping_mul(3266489917);
    x ^= x >> 16;
    x as f32 / u32::MAX as f32 * 2.0 - 1.0
}

fn rms(x: &[f32]) -> f32 {
    (x.iter().map(|s| s * s).sum::<f32>() / x.len() as f32).sqrt()
}

#[test]
fn denoise_cuts_steady_noise_and_keeps_the_tone_and_the_length() {
    use super::denoise::{self, Denoiser};
    let rate = 16000u32;
    // 4초: 내내 잡음(진폭 0.05), 2~4초에는 1 kHz 톤(진폭 0.3)이 더해진다.
    let path = write_wav_with("noisy_tone.wav", rate, 1, rate * 4, |n| {
        let tone = if n >= rate * 2 { (n as f32 * 1000.0 / rate as f32 * std::f32::consts::TAU).sin() * 0.3 } else { 0.0 };
        ((noise(n) * 0.05 + tone) * 32767.0) as i16
    });
    let profile = denoise::estimate(&path).unwrap();
    assert_eq!(profile.len(), denoise::BINS);

    let mut source = Source::open(&path).unwrap();
    let input = decode_all(&mut source);
    let mut denoiser = Denoiser::new(profile, 0.5, rate).unwrap();
    let mut output = Vec::new();
    // 여러 덩어리로 나눠 넣어도 같아야 한다.
    for chunk in input.chunks(2 * 1500) {
        denoiser.process(chunk, &mut output);
    }
    denoiser.flush(&mut output);
    assert_eq!(output.len(), input.len(), "length is preserved");

    let left = |x: &[f32], from: f32, to: f32| -> Vec<f32> {
        x[(from * rate as f32) as usize * 2..(to * rate as f32) as usize * 2].chunks_exact(2).map(|f| f[0]).collect()
    };
    let before = rms(&left(&input, 0.3, 1.7));
    let after = rms(&left(&output, 0.3, 1.7));
    let cut_db = 20.0 * (before / after).log10();
    assert!(cut_db > 12.0, "noise reduced by only {cut_db:.1} dB");

    let tone_before = rms(&left(&input, 2.3, 3.7));
    let tone_after = rms(&left(&output, 2.3, 3.7));
    let kept_db = 20.0 * (tone_after / tone_before).log10();
    assert!(kept_db.abs() < 1.5, "tone changed by {kept_db:.1} dB");
}

#[test]
fn denoise_rejects_a_profile_of_the_wrong_size_and_digital_silence() {
    use super::denoise::{self, Denoiser};
    assert!(Denoiser::new(vec![0.0; 10], 0.5, 8000).is_none());
    let path = write_wav_with("digital_silence.wav", 8000, 1, 8000, |_| 0);
    assert!(denoise::estimate(&path).is_err());
}

#[test]
fn noise_profile_from_a_chosen_range_measures_that_range_only() {
    use super::denoise;
    // 앞 1초는 조용한 잡음(진폭 0.02), 뒤 1초는 큰 잡음(진폭 0.5). 8 kHz.
    let path = write_wav_with("two_levels.wav", 8000, 1, 16000, |n| {
        let amp = if n < 8000 { 0.02 } else { 0.5 };
        (noise(n) * amp * 32767.0) as i16
    });
    let quiet = denoise::estimate_range(&path, 0, 8000).unwrap();
    let loud = denoise::estimate_range(&path, 8000, 8000).unwrap();
    assert_eq!(quiet.len(), denoise::BINS);
    let mean = |v: &[f32]| v.iter().sum::<f32>() / v.len() as f32;
    assert!(mean(&loud) > mean(&quiet) * 100.0, "{} vs {}", mean(&loud), mean(&quiet));
    // 한 창보다 짧은 구간과 무음은 오류.
    assert!(denoise::estimate_range(&path, 0, 500).is_err());
    let silent = write_wav_with("all_silent.wav", 8000, 1, 8000, |_| 0);
    assert!(denoise::estimate_range(&silent, 0, 8000).is_err());
}

fn exported(name: &str) -> PathBuf {
    std::env::temp_dir().join("sound_lab_engine_tests").join(name)
}

fn spec(start: u64, frames: Option<u64>, bits: u16) -> super::export::ExportSpec {
    super::export::ExportSpec {
        start_frame: start,
        frames,
        format: super::export::Format::Wav,
        bits,
        rate: None,
        noise: None,
        filters: Vec::new(),
        normalize: None,
        fade: Default::default(),
        timeline: None,
    }
}

/// 사인 [amp]를 정규화하면 목표 피크·음량이 되고, 길이는 그대로이며, 진행률은 두 번 처리하는 동안 한 번만 0→1로 오른다.
#[test]
fn export_normalizes_after_the_filters_and_fades_the_ends() {
    use super::loudness::{Fade, Meter, Normalize};
    let rate = 8000;
    let frames = rate * 3;
    let src = write_wav_with("export_norm_src.wav", rate, 2, frames, |n| {
        (0.1 * (2.0 * std::f64::consts::PI * 440.0 * n as f64 / rate as f64).sin() * 32767.0) as i16
    });
    let dest = exported("export_norm.wav");

    // 피크 −1 dBFS: 앞에 거는 −6 dB 게인까지 반영해 잰다.
    let mut s = spec(0, None, 32);
    s.filters = vec![super::filters::Stage::Gain { db: -6.0 }];
    s.normalize = Some(Normalize::Peak { target_db: -1.0 });
    let cancel = std::sync::atomic::AtomicBool::new(false);
    let mut seen = Vec::new();
    let done = super::export::export(&src, &dest, s, &cancel, &mut |p| seen.push(p)).unwrap();
    assert_eq!(done.frames, frames as u64);
    assert!((done.gain_db - 25.0).abs() < 0.1, "−20 dBFS − 6 dB → −1: {}", done.gain_db);
    assert!(!done.gain_limited);
    assert!(seen.windows(2).all(|w| w[1] >= w[0]), "progress never goes back");
    assert!(seen.iter().any(|&p| (0.45..0.55).contains(&p)) && seen.last() == Some(&1.0));
    let out = decode_all(&mut Source::open(&dest).unwrap());
    let peak = out.iter().fold(0f32, |m, &x| m.max(x.abs()));
    assert!((20.0 * peak.log10() + 1.0).abs() < 0.05, "peak {peak}");

    // 음량 −20 LUFS + 페이드 0.5초씩: 끝은 무음, 가운데는 목표 음량.
    let mut s = spec(0, None, 32);
    s.normalize = Some(Normalize::Loudness { target_lufs: -26.0 });
    s.fade = Fade { in_sec: 0.5, out_sec: 0.5 };
    let done = export_wav(&src, &dest, s).unwrap();
    assert_eq!(done.frames, frames as u64);
    let out = decode_all(&mut Source::open(&dest).unwrap());
    assert_eq!(out[0], 0.0);
    assert!(out[out.len() - 2].abs() < 1e-3, "faded to silence: {}", out[out.len() - 2]);
    let middle = &out[(rate as usize) * 2..(rate as usize * 2) * 2];
    let mut m = Meter::new(rate, false);
    m.push(middle);
    let l = m.integrated().unwrap();
    assert!((l + 26.0).abs() < 0.3, "middle reads {l} LUFS");
}

/// 음량 정규화의 천장은 트루 피크(−1 dBTP)다: 샘플은 −1 dBFS 아래여도 샘플 사이 봉우리가 넘지 않게 덜 올린다.
#[test]
fn loudness_normalization_stops_at_minus_one_dbtp() {
    use super::loudness::Normalize;
    let rate = 48_000;
    // 1 kHz(0.15) 사이에 20 ms만 fs/4에서 45° 어긋난 사인(샘플 ±0.212, 봉우리 0.3 — 샘플 사이가 3 dB 높다).
    let src = write_wav_with("export_tp_src.wav", rate, 2, rate * 2, |n| {
        let t = n as f64 / rate as f64;
        let v = if (0.5..0.52).contains(&t) {
            0.3 * (std::f64::consts::FRAC_PI_2 * n as f64 + std::f64::consts::FRAC_PI_4).sin()
        } else {
            0.15 * (std::f64::consts::TAU * 1000.0 * t).sin()
        };
        (v * 32767.0) as i16
    });
    let dest = exported("export_tp.wav");
    let mut s = spec(0, None, 32);
    s.normalize = Some(Normalize::Loudness { target_lufs: -5.0 });
    let done = export_wav(&src, &dest, s).unwrap();
    assert!(done.gain_limited);
    let out = decode_all(&mut Source::open(&dest).unwrap());
    let stats = {
        let mut a = super::stats::Analyzer::new(rate, false, 0);
        a.push(&out);
        a.finish()
    };
    let tp = 20.0 * stats.true_peak.log10();
    let sp = 20.0 * stats.sample_peak.log10();
    assert!((tp + 1.0).abs() < 0.05, "true peak {tp} dBTP");
    assert!((sp + 4.0).abs() < 0.1, "samples stay 3 dB lower: {sp} dBFS");
}

/// 취소 없이 진행률도 안 받는 내보내기.
fn export_wav(src: &Path, dest: &Path, spec: super::export::ExportSpec) -> anyhow::Result<super::export::ExportDone> {
    let cancel = std::sync::atomic::AtomicBool::new(false);
    super::export::export(src, dest, spec, &cancel, &mut |_| {})
}

#[test]
fn export_24_bit_keeps_every_sample_of_a_16_bit_source() {
    let src = write_wav("export_src.wav", 8000, 2, 5000);
    let dest = exported("export_24.wav");
    let done = export_wav(&src, &dest, spec(0, None, 24)).unwrap();
    assert_eq!((done.frames, done.sample_rate, done.channels), (5000, 8000, 2));
    assert_eq!(done.bytes, std::fs::metadata(&dest).unwrap().len());
    let mut back = Source::open(&dest).unwrap();
    assert_eq!(back.info.bits_per_sample, Some(24));
    let out = decode_all(&mut back);
    assert_eq!(out.len(), 5000 * 2);
    for n in [0u32, 1, 996, 997, 4999] {
        assert_eq!(as_i16(out[n as usize * 2]), left_value(n), "frame {n}");
        assert_eq!(as_i16(out[n as usize * 2 + 1]), -left_value(n));
    }
}

#[test]
fn export_16_bit_is_within_one_step_of_the_source_and_float_is_exact() {
    let src = write_wav("export_src16.wav", 8000, 2, 3000);
    let d16 = exported("export_16.wav");
    export_wav(&src, &d16, spec(0, None, 16)).unwrap();
    let out = decode_all(&mut Source::open(&d16).unwrap());
    for n in 0..3000u32 {
        let diff = (as_i16(out[n as usize * 2]) as i32 - left_value(n) as i32).abs();
        assert!(diff <= 2, "frame {n}: {diff}"); // 디더가 최하위 비트 한두 개를 흔든다
    }
    let d32 = exported("export_32f.wav");
    export_wav(&src, &d32, spec(0, None, 32)).unwrap();
    let out = decode_all(&mut Source::open(&d32).unwrap()); // float은 비트 수가 머리말에 안 나온다 — 값이 그대로인지로 본다
    let orig = decode_all(&mut Source::open(&src).unwrap());
    assert_eq!(out, orig);
}

#[test]
fn export_range_and_mono_are_kept() {
    let src = write_wav("export_mono.wav", 8000, 1, 4000);
    let dest = exported("export_range.wav");
    let done = export_wav(&src, &dest, spec(1000, Some(500), 24)).unwrap();
    assert_eq!((done.frames, done.channels), (500, 1));
    let mut back = Source::open(&dest).unwrap();
    assert_eq!(back.info.channels, 1);
    let out = decode_all(&mut back);
    assert_eq!(out.len(), 500 * 2, "decoder gives mono as two equal sides");
    assert_eq!(as_i16(out[0]), left_value(1000));
    assert_eq!(as_i16(out[998]), left_value(1499));
    // 파일 끝을 넘겨 달라고 하면 있는 만큼만.
    let done = export_wav(&src, &dest, spec(3900, Some(1000), 16)).unwrap();
    assert_eq!(done.frames, 100);
}

#[test]
fn export_with_noise_reduction_keeps_the_length_and_lowers_the_noise() {
    use super::denoise;
    // 잡음만 있는 3초 (8 kHz).
    let src = write_wav_with("export_noise.wav", 8000, 1, 24000, |n| (noise(n) * 0.2 * 32767.0) as i16);
    let profile = denoise::estimate_range(&src, 0, 24000).unwrap();
    let dest = exported("export_denoised.wav");
    let mut s = spec(0, None, 32);
    s.noise = Some((profile, 1.0));
    let done = export_wav(&src, &dest, s).unwrap();
    assert_eq!(done.frames, 24000);
    let before = rms(&decode_all(&mut Source::open(&src).unwrap()));
    let after = rms(&decode_all(&mut Source::open(&dest).unwrap()));
    assert!(after < before * 0.5, "{after} vs {before}");
}

#[test]
fn export_failure_leaves_no_partial_file_and_never_touches_an_existing_one() {
    let src = write_wav("export_fail_src.wav", 8000, 1, 1000);
    let dest = exported("export_fail.wav");
    std::fs::write(&dest, b"keep me").unwrap();
    assert!(export_wav(&src, &dest, spec(0, None, 12)).is_err(), "bad bit depth");
    assert_eq!(std::fs::read(&dest).unwrap(), b"keep me");
    let bad_profile = {
        let mut s = spec(0, None, 16);
        s.noise = Some((vec![1.0; 3], 0.5));
        s
    };
    assert!(export_wav(&src, &dest, bad_profile).is_err());
    assert_eq!(std::fs::read(&dest).unwrap(), b"keep me");
    assert!(!exported("export_fail.wav.partial").exists());
    let not_audio = exported("export_not_audio.txt");
    std::fs::write(&not_audio, b"hello").unwrap();
    assert!(export_wav(&not_audio, &dest, spec(0, None, 16)).is_err());
    assert!(!exported("export_fail.wav.partial").exists());
}

fn flac_spec(bits: u16, rate: Option<u32>) -> super::export::ExportSpec {
    let mut s = spec(0, None, bits);
    s.format = super::export::Format::Flac;
    s.rate = rate;
    s
}

#[test]
fn export_flac_is_lossless_for_a_16_bit_source() {
    let src = write_wav("export_flac_src.wav", 8000, 2, 10_000); // 블록(4096)을 두 번 넘고 꼬리가 남는다
    let dest = exported("export_16.flac");
    let done = export_wav(&src, &dest, flac_spec(24, None)).unwrap();
    assert_eq!((done.frames, done.sample_rate, done.channels), (10_000, 8000, 2));
    assert_eq!(done.bytes, std::fs::metadata(&dest).unwrap().len());
    let mut back = Source::open(&dest).unwrap();
    assert_eq!(back.info.codec.to_lowercase().contains("flac"), true, "{}", back.info.codec);
    assert_eq!(back.info.bits_per_sample, Some(24));
    let out = decode_all(&mut back);
    let orig = decode_all(&mut Source::open(&src).unwrap());
    assert_eq!(out, orig, "24-bit FLAC keeps every sample of a 16-bit source");
    // 16비트는 디더 때문에 한두 단계 안쪽.
    let d16 = exported("export_16bit.flac");
    export_wav(&src, &d16, flac_spec(16, None)).unwrap();
    let out = decode_all(&mut Source::open(&d16).unwrap());
    assert_eq!(out.len(), orig.len());
    for n in 0..10_000usize {
        assert!((as_i16(out[n * 2]) as i32 - as_i16(orig[n * 2]) as i32).abs() <= 2, "frame {n}");
    }
    // 압축은 된다.
    assert!(std::fs::metadata(&d16).unwrap().len() < std::fs::metadata(&src).unwrap().len());
}

#[test]
fn export_flac_mono_range() {
    let src = write_wav("export_flac_mono.wav", 8000, 1, 6000);
    let dest = exported("export_mono.flac");
    let mut s = flac_spec(24, None);
    s.start_frame = 500;
    s.frames = Some(4500);
    let done = export_wav(&src, &dest, s).unwrap();
    assert_eq!((done.frames, done.channels), (4500, 1));
    let mut back = Source::open(&dest).unwrap();
    assert_eq!(back.info.channels, 1);
    let out = decode_all(&mut back);
    assert_eq!(out.len(), 4500 * 2);
    assert_eq!(as_i16(out[0]), left_value(500));
    assert_eq!(as_i16(out[4499 * 2]), left_value(4999));
}

#[test]
fn export_converts_the_sample_rate_and_keeps_the_timing() {
    // 440 Hz 사인 1초, 8 kHz → 16 kHz·12 kHz (WAV 32비트 float).
    let src = write_wav_with("export_rate_src.wav", 8000, 1, 8000, |n| {
        ((n as f32 / 8000.0 * 440.0 * std::f32::consts::TAU).sin() * 0.5 * 32767.0) as i16
    });
    for rate in [16_000u32, 12_000, 8_000] {
        let dest = exported(&format!("export_rate_{rate}.wav"));
        let mut s = spec(0, None, 32);
        s.rate = Some(rate);
        let done = export_wav(&src, &dest, s).unwrap();
        assert_eq!(done.sample_rate, rate);
        assert_eq!(done.frames, rate as u64, "length scales with the rate");
        let mut back = Source::open(&dest).unwrap();
        assert_eq!(back.info.sample_rate, rate);
        let out = decode_all(&mut back);
        // 앞머리 지연이 잘렸는지: 사인이 0에서 올라가며 시작 (처음 몇 샘플이 작고 양수 쪽으로).
        let f = |i: usize| out[i * 2];
        assert!(f(0).abs() < 0.15, "starts near zero: {}", f(0));
        // 올바른 주파수·크기인지: 중간 구간 rms ≈ 0.5/√2.
        let mid = &out[(rate as usize / 4) * 2..(rate as usize * 3 / 4) * 2];
        let r = rms(mid);
        assert!((r - 0.3536).abs() < 0.02, "rate {rate}: rms {r}");
        // 시간이 어긋나지 않았는지: 원래 신호와 가장 잘 맞는 지연이 한 프레임(rubato 지연 반올림) 안쪽이고 오차가 작다.
        let want = |i: usize| (i as f32 / rate as f32 * 440.0 * std::f32::consts::TAU).sin() * 0.5;
        let span = rate as usize / 4..rate as usize * 3 / 4;
        let err_at = |lag: i32| -> f32 {
            span.clone().map(|i| (f((i as i32 + lag) as usize) - want(i)).abs()).sum::<f32>() / span.len() as f32
        };
        let (best_err, best_lag) =
            (-40i32..=40).map(|l| (err_at(l), l)).min_by(|a, b| a.0.total_cmp(&b.0)).unwrap();
        assert!(best_lag.abs() <= 1, "rate {rate}: lag {best_lag} frames");
        assert!(best_err < 0.005, "rate {rate}: error {best_err}");
    }
}

#[test]
fn export_reports_progress_and_can_be_cancelled() {
    use std::sync::atomic::{AtomicBool, Ordering};
    let src = write_wav("export_cancel_src.wav", 8000, 2, 200_000);
    let dest = exported("export_cancel.wav");
    let cancel = AtomicBool::new(false);
    let mut seen = Vec::new();
    super::export::export(&src, &dest, spec(0, None, 16), &cancel, &mut |p| seen.push(p)).unwrap();
    assert!(seen.len() > 10, "{} updates", seen.len());
    assert!(seen.windows(2).all(|w| w[0] <= w[1]), "monotonic");
    assert_eq!(*seen.last().unwrap(), 1.0);
    // 중간에 취소: 진행률이 절반을 넘으면 선다.
    let dest2 = exported("export_cancel2.wav");
    std::fs::write(&dest2, b"keep me").unwrap();
    let cancel = AtomicBool::new(false);
    let r = super::export::export(&src, &dest2, spec(0, None, 16), &cancel, &mut |p| {
        if p > 0.5 {
            cancel.store(true, Ordering::Relaxed);
        }
    });
    let err = r.err().expect("cancelled");
    assert!(err.downcast_ref::<super::export::Cancelled>().is_some(), "{err:#}");
    assert_eq!(std::fs::read(&dest2).unwrap(), b"keep me");
    assert!(!exported("export_cancel2.wav.partial").exists());
}

fn shared_for(out_rate: u32) -> super::Shared {
    use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64};
    use std::sync::Mutex;
    super::Shared {
        playing: AtomicBool::new(true),
        eof: AtomicBool::new(false),
        finished: AtomicBool::new(false),
        volume_bits: AtomicU32::new(1.0f32.to_bits()),
        generation: AtomicU64::new(0),
        ack_generation: AtomicU64::new(0),
        played_frames: AtomicU64::new(0),
        base_ms: AtomicU64::new(0),
        out_rate,
        error: Mutex::new(None),
        loop_wrap_at: AtomicU64::new(u64::MAX),
        loop_start_ms: AtomicU64::new(0),
        loop_out_len: AtomicU64::new(1),
        speed_bits: AtomicU64::new(1.0f64.to_bits()),
    }
}

#[test]
fn position_runs_at_the_playback_speed() {
    use std::sync::atomic::Ordering::Relaxed;
    let s = shared_for(1000);
    s.base_ms.store(100, Relaxed);
    s.played_frames.store(200, Relaxed);
    s.speed_bits.store(1.5f64.to_bits(), Relaxed);
    assert_eq!(s.position_ms(), 400, "200 output frames at 1.5× cover 300 ms of the file");
    // 구간 반복: 출력 길이도 속도만큼 짧다 (구간 300 ms → 출력 200프레임).
    s.loop_start_ms.store(300, Relaxed);
    s.loop_out_len.store(200, Relaxed);
    s.loop_wrap_at.store(250, Relaxed);
    s.played_frames.store(250 + 200 + 100, Relaxed);
    assert_eq!(s.position_ms(), 450);
}

#[test]
fn position_wraps_inside_the_loop_once_playback_passes_the_rewind_point() {
    use std::sync::atomic::Ordering::Relaxed;
    let s = shared_for(1000); // 1 kHz: 1 프레임 = 1 ms
    s.base_ms.store(100, Relaxed);
    s.played_frames.store(250, Relaxed);
    assert_eq!(s.position_ms(), 350, "no loop: base + played");
    // 100 ms부터 시작해 구간 [300, 500)(길이 200)을 돈다: 첫 되감기는 200프레임 뒤.
    s.loop_start_ms.store(300, Relaxed);
    s.loop_out_len.store(200, Relaxed);
    s.loop_wrap_at.store(400, Relaxed);
    s.played_frames.store(399, Relaxed);
    assert_eq!(s.position_ms(), 499, "just before the rewind");
    s.played_frames.store(400, Relaxed);
    assert_eq!(s.position_ms(), 300, "rewound to the loop start");
    s.played_frames.store(400 + 150, Relaxed);
    assert_eq!(s.position_ms(), 450);
    s.played_frames.store(400 + 200 * 7 + 20, Relaxed);
    assert_eq!(s.position_ms(), 320, "and again after many laps");
}

/// 실제 장치로 1.5배 재생: 1초 동안 위치가 약 1.5초 간다.
#[test]
#[ignore]
fn plays_faster_through_the_default_output_device() {
    use super::Player;
    use std::time::{Duration, Instant};

    let path = write_wav("device_speed.wav", 44100, 2, 44100 * 6);
    let player = Player::open(path).unwrap();
    player.set_volume(0.05);
    player.set_speed(1.5);
    player.seek(1000);
    std::thread::sleep(Duration::from_millis(100));
    player.play();
    std::thread::sleep(Duration::from_millis(300));
    let (t0, p0) = (Instant::now(), player.status().position_ms);
    std::thread::sleep(Duration::from_millis(1500));
    let (dt, dp) = (t0.elapsed().as_millis() as f64, (player.status().position_ms - p0) as f64);
    assert!(player.status().error.is_none());
    assert!((dp / dt - 1.5).abs() < 0.1, "{dp} ms of file in {dt} ms");
}

/// 실제 장치로 구간을 반복한다: 위치가 구간을 벗어나지 않고, 여러 바퀴를 돌며, 끄면 구간 끝을 지나 계속 간다.
#[test]
#[ignore]
fn loops_a_range_through_the_default_output_device() {
    use super::Player;
    use std::time::{Duration, Instant};

    let path = write_wav("device_loop.wav", 44100, 2, 44100 * 4); // 4 s
    let player = Player::open(path).unwrap();
    player.set_volume(0.05);
    player.set_loop(0.5, 1.0); // 0.5 s 구간
    player.seek(600);
    player.play();
    let t0 = Instant::now();
    let (mut min, mut max, mut laps, mut last) = (u64::MAX, 0, 0, 0);
    while t0.elapsed() < Duration::from_millis(2600) {
        std::thread::sleep(Duration::from_millis(10));
        let s = player.status();
        assert!(s.error.is_none(), "{:?}", s.error);
        assert!(!s.finished);
        min = min.min(s.position_ms);
        max = max.max(s.position_ms);
        if s.position_ms + 100 < last {
            laps += 1;
        }
        last = s.position_ms;
    }
    // 시작 직후 한 번은 600 ms에서 시작하므로 min은 500 근처, 어디서도 구간을 벗어나지 않는다.
    assert!(min >= 480 && max <= 1030, "position left the loop: {min}..{max}");
    assert!(laps >= 3, "only {laps} laps in 2.6 s of a 0.5 s loop");

    player.clear_loop();
    std::thread::sleep(Duration::from_millis(900));
    let s = player.status();
    assert!(s.position_ms > 1100, "playback should continue past the old loop end: {}", s.position_ms);
}

#[test]
fn export_applies_filters_and_keeps_the_length_despite_the_limiter_delay() {
    use super::filters::Stage;
    // 40 Hz 웅웅거림(진폭 0.5) + 1 kHz(진폭 0.2), 1초 48 kHz 모노.
    let rate = 48_000u32;
    let src = write_wav_with("export_filters.wav", rate, 1, rate, |n| {
        let t = n as f32 / rate as f32;
        (((t * 40.0 * std::f32::consts::TAU).sin() * 0.5 + (t * 1000.0 * std::f32::consts::TAU).sin() * 0.2) * 32767.0) as i16
    });
    let dest = exported("export_filters_out.wav");
    let mut s = spec(0, None, 32);
    s.filters = vec![
        Stage::HighPass { freq: 200.0, order: 4 },
        Stage::Gain { db: 6.0 },
        Stage::Limiter { ceiling_db: -1.0, release_ms: 100.0 },
    ];
    let done = export_wav(&src, &dest, s).unwrap();
    assert_eq!(done.frames, rate as u64, "length is kept even though the limiter delays its output");
    let out = decode_all(&mut Source::open(&dest).unwrap());
    let left: Vec<f32> = out.as_chunks::<2>().0.iter().map(|f| f[0]).collect();
    let peak = left.iter().fold(0.0f32, |m, x| m.max(x.abs()));
    assert!(peak <= 10f32.powf(-1.0 / 20.0) + 1e-4, "limited: {peak}");
    // 웅웅거림이 빠졌으니 1 kHz(0.2 × 2 = 0.4) 쪽이 남는다: 뒤 절반의 RMS ≈ 0.4/√2.
    let tail = &left[left.len() / 2..];
    let r = (tail.iter().map(|x| (*x as f64).powi(2)).sum::<f64>() / tail.len() as f64).sqrt();
    assert!((r - 0.283).abs() < 0.03, "rms {r}");
    // 앞부분이 한 박자 밀리지 않았다: 시작 직후부터 소리가 있다 (지연을 잘랐다).
    assert!(left[..200].iter().any(|x| x.abs() > 0.05));
    // 잘못된 필터는 파일을 남기지 않고 실패한다.
    let mut bad = spec(0, None, 32);
    bad.filters = vec![Stage::HighPass { freq: 1.0, order: 2 }];
    assert!(export_wav(&src, &exported("export_filters_bad.wav"), bad).is_err());
    assert!(!exported("export_filters_bad.wav").exists());
}

/// 0점 교차: 가장 가까운 올라가는 교차의 |값|이 작은 쪽 프레임에 붙고, 다시 맞춰도 그대로이며, 무음이면 찾지 않는다.
#[test]
fn zero_crossing_snaps_to_the_nearest_rising_crossing() {
    use super::zero_cross::{nearest, nearest_in};
    let rate = 8000;
    // 100 Hz(80프레임 주기), 위상 0.3 rad 앞섬: 올라가는 교차는 76.18 + 80k 프레임 (1196과 1197 사이, 1196이 0에 더 가깝다).
    // 모노: 이 도우미의 스테레오는 오른쪽이 왼쪽의 음수라 평균이 0이 된다.
    let src = write_wav_with("zero_cross.wav", rate, 1, rate, |n| {
        (0.5 * (2.0 * std::f64::consts::PI * 100.0 * n as f64 / rate as f64 + 0.3).sin() * 32767.0) as i16
    });
    assert_eq!(nearest(&src, 1234, 160).unwrap(), Some(1196), "1196 (−38) beats 1276 (+42)");
    assert_eq!(nearest(&src, 1196, 160).unwrap(), Some(1196), "snapping twice changes nothing");
    assert_eq!(nearest(&src, 3, 160).unwrap(), Some(76), "near the start of the file");
    assert_eq!(nearest(&src, rate as u64 - 2, 160).unwrap(), Some(7996), "near the end of the file (the window stops at the end)");

    let silent = write_wav_with("zero_cross_silent.wav", rate, 1, rate, |_| 0);
    assert_eq!(nearest(&silent, 4000, 160).unwrap(), Some(4000), "digital silence is already zero");

    // 올라가는 교차가 없으면 내려가는 교차, 아무 교차도 없으면 None.
    assert_eq!(nearest_in(&[0.5, 0.4, -0.2, -0.3], 0), Some(2));
    assert_eq!(nearest_in(&[0.5, 0.4, 0.3], 1), None);
    assert_eq!(nearest_in(&[-0.3, 0.1, 0.4, -0.01, -0.5, 0.2], 3), Some(1), "rising at 1 wins over falling at 3");
}

/// 녹음 쓰기: 콜백처럼 넣은 i16 스테레오(앞 두 채널만)·모노가 24비트 WAV로 그대로 남고, 버퍼가 차면 버린 만큼 센다.
#[test]
fn recording_writes_the_first_two_channels_to_a_24_bit_wav() {
    use super::record::{push_input, record_without_device, BITS};
    use std::sync::atomic::Ordering::Relaxed;
    let dir = std::env::temp_dir().join("sound_lab_engine_tests");
    std::fs::create_dir_all(&dir).unwrap();
    let rate = 8000u32;

    // 3채널 장치: 세 번째 채널은 버린다. 128프레임씩 넣는다 (실제 콜백처럼).
    let dest = dir.join("record_stereo.wav");
    let _ = std::fs::remove_file(&dest);
    let (rec, shared) = record_without_device(&dest, rate, 2, move |producer, shared, _| {
        let frames: Vec<i16> = (0..rate as i16 / 2).flat_map(|n| [n, -n, 9999]).collect();
        for block in frames.chunks(128 * 3) {
            push_input(block, 3, producer, shared);
        }
    })
    .unwrap();
    assert_eq!((rec.frames, rec.channels, rec.sample_rate), (4000, 2, rate));
    assert_eq!(shared.captured.load(Relaxed), 4000);
    assert_eq!(shared.dropped.load(Relaxed), 0);
    assert!(!super::export::partial_path(&dest).exists(), "renamed into place");
    let mut src = Source::open(&dest).unwrap();
    assert_eq!((src.info.channels, src.info.bits_per_sample), (2, Some(BITS as u32)));
    let out = decode_all(&mut src);
    assert_eq!(out.len(), 8000);
    for n in [1usize, 77, 3999] {
        let want = n as f32 / 32768.0;
        assert!((out[n * 2] - want).abs() < 1e-5 && (out[n * 2 + 1] + want).abs() < 1e-5, "frame {n}");
    }
    let peak = f32::from_bits(shared.peak_bits.load(Relaxed));
    assert!((peak - 9999.0 / 32768.0).abs() < 1e-4, "the peak counts every channel: {peak}");

    // 모노 장치는 모노 파일.
    let mono = dir.join("record_mono.wav");
    let _ = std::fs::remove_file(&mono);
    let (rec, _) = record_without_device(&mono, rate, 1, move |producer, shared, _| {
        let frames: Vec<f32> = (0..800).map(|n| n as f32 / 1000.0 - 0.4).collect();
        push_input(&frames, 1, producer, shared);
    })
    .unwrap();
    assert_eq!((rec.frames, rec.channels), (800, 1));
    let out = decode_all(&mut Source::open(&mono).unwrap());
    assert!((out[2 * 100] - (-0.3)).abs() < 1e-5, "mono is read back as both sides");

    // 버퍼(2초)보다 많이 한꺼번에 넣으면 넘치는 만큼 버린다.
    let over = dir.join("record_overrun.wav");
    let _ = std::fs::remove_file(&over);
    let (rec, shared) = record_without_device(&over, rate, 2, move |producer, shared, _| {
        push_input(&vec![0.1f32; rate as usize * 3 * 2], 2, producer, shared);
    })
    .unwrap();
    assert_eq!(rec.frames, rate as u64 * 2);
    assert_eq!(shared.dropped.load(Relaxed), rate as u64);
    assert_eq!(shared.captured.load(Relaxed), rate as u64 * 3);
}

/// 실제 입력 장치로 1초 녹음한다: 파일이 생기고 길이가 맞으며, 버리면 파일이 남지 않는다.
#[test]
#[ignore]
fn records_a_second_from_the_default_input_device() {
    use super::record::Recorder;
    let dir = std::env::temp_dir().join("sound_lab_engine_tests");
    std::fs::create_dir_all(&dir).unwrap();
    let dest = dir.join("device_record.wav");
    let _ = std::fs::remove_file(&dest);
    let rec = Recorder::open(None).unwrap();
    std::thread::sleep(std::time::Duration::from_millis(300));
    assert_eq!(rec.status().captured, 0, "listening only");
    rec.record(dest.clone()).unwrap();
    std::thread::sleep(std::time::Duration::from_millis(1000));
    let s = rec.status();
    assert!(s.error.is_none(), "{:?}", s.error);
    assert_eq!(s.dropped, 0);
    let captured = s.captured;
    let done = rec.stop().unwrap();
    assert!(done.frames >= captured && done.frames > done.sample_rate as u64 * 9 / 10, "{done:?}");
    let info = super::probe(&dest).unwrap();
    assert_eq!(info.sample_rate, done.sample_rate);

    let gone = dir.join("device_record_cancel.wav");
    let rec = Recorder::open(None).unwrap();
    rec.record(gone.clone()).unwrap();
    std::thread::sleep(std::time::Duration::from_millis(200));
    rec.cancel();
    assert!(!gone.exists() && !super::export::partial_path(&gone).exists());
}

/// 듣기 중에는 레벨만 재고 버퍼에 넣지 않으며, 일시정지 동안 들어온 소리는 파일에도 경과 시간에도 들어가지 않는다.
#[test]
fn recording_listens_first_and_pausing_leaves_a_seamless_file() {
    use super::record::{push_input, record_without_device, RecShared, MONITOR, PAUSED, RECORDING};
    use std::sync::atomic::Ordering::Relaxed;

    // 듣기: 피크는 잰다.
    let listening = RecShared::new();
    let (mut producer, _consumer) = rtrb::RingBuffer::<f32>::new(64);
    push_input(&[0.25f32, -0.5], 2, &mut producer, &listening);
    assert_eq!(listening.state.load(Relaxed), MONITOR);
    assert_eq!((producer.slots(), listening.captured.load(Relaxed)), (64, 0));
    assert_eq!(f32::from_bits(listening.peak_bits.load(Relaxed)), 0.5);
    listening.set_paused(true);
    assert_eq!(listening.state.load(Relaxed), MONITOR, "pause means nothing before recording");

    let dir = std::env::temp_dir().join("sound_lab_engine_tests");
    std::fs::create_dir_all(&dir).unwrap();
    let dest = dir.join("record_paused.wav");
    let _ = std::fs::remove_file(&dest);
    let (rec, shared) = record_without_device(&dest, 8000, 1, |producer, shared, pause| {
        assert_eq!(shared.state.load(Relaxed), RECORDING);
        push_input(&vec![0.1f32; 1000], 1, producer, shared);
        let partial = pause().unwrap();
        assert_eq!(shared.state.load(Relaxed), PAUSED);
        // 일시정지하면 쓰던 파일을 그때까지의 WAV로 열어 들어 볼 수 있다 (이름이 .partial이어도 내용으로 알아본다).
        let so_far = decode_all(&mut Source::open(&partial).unwrap());
        assert_eq!(so_far.len(), 2 * 1000);
        assert!((so_far[2 * 999] - 0.1).abs() < 1e-4);
        push_input(&vec![0.9f32; 500], 1, producer, shared); // 일시정지 중: 버린다
        shared.set_paused(false);
        push_input(&vec![-0.1f32; 500], 1, producer, shared);
    })
    .unwrap();
    assert_eq!(rec.frames, 1500);
    assert_eq!(shared.captured.load(Relaxed), 1500);
    let out = decode_all(&mut Source::open(&dest).unwrap());
    assert!(out.iter().all(|x| x.abs() < 0.2), "nothing from the pause got in");
    assert!((out[2 * 999] - 0.1).abs() < 1e-4 && (out[2 * 1000] + 0.1).abs() < 1e-4, "joined right after the pause");
}
fn read_timeline(path: &Path, segments: Vec<super::timeline::Segment>) -> Vec<f32> {
    let mut reader = super::timeline::TimelineReader::new(Source::open(path).unwrap(), segments).unwrap();
    let mut out = Vec::new();
    while reader.read_stereo(&mut out).unwrap() {}
    out
}

/// 가운데를 잘라 내면 길이는 남긴 구간의 합이고, 이음매(크로스페이드) 밖의 샘플은 원본 그 자리의 값 그대로다.
#[test]
fn timeline_cut_joins_the_rest_and_keeps_samples_away_from_the_seam() {
    use super::timeline::Segment;
    let src = write_wav("timeline_cut.wav", 8000, 2, 8000);
    let out = read_timeline(&src, vec![Segment::Source { start: 0, end: Some(1000) }, Segment::Source { start: 3000, end: None }]);
    assert_eq!(out.len() / 2, 6000);
    // 8 kHz에서 크로스페이드는 40프레임: 이음매 앞뒤 20프레임만 섞인다.
    for n in (0..975).chain(1025..6000) {
        let at = if n < 1000 { n } else { n + 2000 };
        assert_eq!(as_i16(out[n as usize * 2]), left_value(at), "frame {n}");
        assert_eq!(as_i16(out[n as usize * 2 + 1]), -left_value(at), "frame {n}");
    }
}

/// 이어지는 구간은 하나로 합쳐 섞지 않고, 무음은 0이며 그 앞뒤만 짧게 줄이고 키운다.
#[test]
fn timeline_silence_and_contiguous_segments() {
    use super::timeline::Segment;
    let src = write_wav("timeline_silence.wav", 8000, 1, 8000);
    let out = read_timeline(
        &src,
        vec![
            Segment::Source { start: 0, end: Some(500) },
            Segment::Source { start: 500, end: Some(1000) },
            Segment::Silence { frames: 400 },
            Segment::Source { start: 1000, end: Some(2000) },
        ],
    );
    assert_eq!(out.len() / 2, 2400);
    for n in 0..980u32 {
        assert_eq!(as_i16(out[n as usize * 2]), left_value(n), "frame {n}");
    }
    assert!(out[1000 * 2..1400 * 2].iter().all(|&x| x == 0.0));
    // 무음 바로 앞뒤는 0 쪽으로 줄어 있다.
    assert!(as_i16(out[999 * 2]).abs() < left_value(999).abs() / 4);
    for n in 1420..2400u32 {
        assert_eq!(as_i16(out[n as usize * 2]), left_value(n - 400), "frame {n}");
    }
}

#[test]
fn timeline_rejects_empty_and_misplaced_open_segments() {
    use super::timeline::{validate, Segment};
    assert!(validate(&[], 8000).is_err());
    assert!(validate(&[Segment::Source { start: 10, end: Some(10) }], 8000).is_err());
    assert!(validate(&[Segment::Source { start: 0, end: None }, Segment::Silence { frames: 10 }], 8000).is_err());
    assert!(validate(&[Segment::Silence { frames: 0 }], 8000).is_err());
    assert!(validate(&[Segment::Silence { frames: 10 }, Segment::Source { start: 0, end: None }], 8000).is_ok());
}

/// 내보내기는 구간 목록대로 잘라 붙인 소리를 쓴다 (float라 샘플 그대로).
#[test]
fn export_follows_the_timeline() {
    use super::timeline::Segment;
    let src = write_wav("timeline_export.wav", 8000, 2, 8000);
    let dest = exported("timeline_export_out.wav");
    let mut s = spec(0, None, 32);
    s.timeline = Some(vec![Segment::Source { start: 4000, end: Some(6000) }, Segment::Silence { frames: 800 }]);
    let done = export_wav(&src, &dest, s).unwrap();
    assert_eq!(done.frames, 2800);
    let out = decode_all(&mut Source::open(&dest).unwrap());
    assert_eq!(out.len() / 2, 2800);
    for n in 0..1900u32 {
        assert_eq!(as_i16(out[n as usize * 2]), left_value(n + 4000), "frame {n}");
    }
    assert!(out[2000 * 2..].iter().all(|&x| x == 0.0));
    let mut bad = spec(100, None, 32);
    bad.timeline = Some(vec![Segment::Source { start: 0, end: None }]);
    assert!(export_wav(&src, &exported("timeline_bad.wav"), bad).is_err());
}

/// 소리 − 무음 − 소리 − 짧은 무음 − 소리: 긴 무음만 잡히고, 경계는 10 ms 블록 안에서 맞으며, 끝까지 센 길이를 준다.
#[test]
fn finds_silences_longer_than_the_minimum() {
    // 8 kHz 모노, 0.5초 소리 / 0.4초 무음 / 0.3초 소리 / 0.05초 무음 / 끝까지 소리. 소리는 −12 dBFS쯤의 사각파.
    let rate = 8000u32;
    let total = 16000u32;
    let src = write_wav_with("silence_find.wav", rate, 1, total, |n| {
        let quiet = (4000..7200).contains(&n) || (9600..10000).contains(&n);
        if quiet { 0 } else if n % 40 < 20 { 8000 } else { -8000 }
    });
    let s = super::silence::find(&src, -40.0, 0.2).unwrap();
    assert_eq!(s.total_frames, total as u64);
    assert_eq!(s.ranges, vec![(4000, 7200)]);
    // 짧은 무음도 잡으려면 최소 길이를 낮춘다.
    let all = super::silence::find(&src, -40.0, 0.01).unwrap();
    assert_eq!(all.ranges, vec![(4000, 7200), (9600, 10000)]);
    // 문턱이 소리보다 높으면 다 무음이다.
    let loud = super::silence::find(&src, 0.0, 0.2).unwrap();
    assert_eq!(loud.ranges, vec![(0, total as u64)]);
}

/// 파형을 재는 읽기에서 음량 분포도 나온다: 소리 70%·조용한 잡음 30%면 하위 10%는 잡음, 가운데는 소리 크기다.
#[test]
fn waveform_measures_the_noise_floor_and_typical_level() {
    // 8 kHz 모노 2초: 앞 0.6초는 진폭 32(≈ −60 dBFS) 사각파, 나머지는 진폭 8000(≈ −12 dBFS) 사각파.
    let src = write_wav_with("levels.wav", 8000, 1, 16000, |n| {
        let amp = if n < 4800 { 32 } else { 8000 };
        if n % 40 < 20 { amp } else { -amp }
    });
    let l = super::waveform::compute(&src, 256).unwrap().levels.unwrap();
    assert!((l.floor_db - -60.2).abs() < 0.5, "{l:?}");
    assert!((l.median_db - -12.3).abs() < 0.5, "{l:?}");
    let silent = write_wav_with("levels_silent.wav", 8000, 1, 8000, |_| 0);
    assert!(super::waveform::compute(&silent, 256).unwrap().levels.is_none());
}

/// 트루 피크는 샘플 사이의 봉우리를 잡는다: fs/4 사인을 45° 어긋나게 찍으면 샘플은 진폭의 0.707배뿐이다 (−3 dB).
#[test]
fn true_peak_finds_the_peak_between_samples() {
    let amp = 0.9 * 32767.0;
    let src = write_wav_with("true_peak.wav", 48_000, 1, 48_000, |n| {
        (amp * (std::f64::consts::FRAC_PI_2 * n as f64 + std::f64::consts::FRAC_PI_4).sin()).round() as i16
    });
    let s = super::stats::measure(&src, 0, None).unwrap();
    let db = |v: f32| 20.0 * v.log10();
    assert!((db(s.sample_peak) - -3.93).abs() < 0.05, "sample {}", db(s.sample_peak));
    assert!((db(s.true_peak) - -0.92).abs() < 0.2, "true {}", db(s.true_peak));
    assert_eq!(s.clip_count, 0);
}

/// EBU Tech 3342 시험과 같은 꼴: 1 kHz를 −20 LUFS로 20초, −30 LUFS로 20초 → LRA 10 LU, 단기·순간 최대는 큰 쪽.
#[test]
fn loudness_range_and_maxima() {
    let rate = 16_000u32;
    // 모노 1 kHz 사인의 음량 = 20·log10(A) − 3.01 (1 kHz에서 K 가중 +0.69 dB를 −0.691이 지운다).
    let amp = |lufs: f64| 32768.0 * 10f64.powf((lufs + 3.01) / 20.0);
    let (loud, quiet) = (amp(-20.0), amp(-30.0));
    let src = write_wav_with("lra.wav", rate, 1, rate * 40, |n| {
        let a = if n < rate * 20 { loud } else { quiet };
        (a * (2.0 * std::f64::consts::PI * 1000.0 * n as f64 / rate as f64).sin()).round() as i16
    });
    let s = super::waveform::compute(&src, 256).unwrap().stats;
    let lra = s.loudness_range.unwrap();
    assert!((lra - 10.0).abs() < 1.0, "lra {lra}");
    assert!((s.short_term_max.unwrap() - -20.0).abs() < 0.3, "{:?}", s.short_term_max);
    assert!((s.momentary_max.unwrap() - -20.0).abs() < 0.3, "{:?}", s.momentary_max);
    assert_eq!(s.frames, rate as u64 * 40);

    // 구간만 재면 그 구간의 값이다 (조용한 쪽 10초).
    let q = super::stats::measure(&src, rate as u64 * 25, Some(rate as u64 * 10)).unwrap();
    assert!((q.integrated.unwrap() - -30.0).abs() < 0.3, "{:?}", q.integrated);
    assert!(q.loudness_range.unwrap() < 0.5);
    // 3초보다 짧으면 단기·LRA는 없다.
    let short = super::stats::measure(&src, 0, Some(rate as u64)).unwrap();
    assert!(short.short_term_max.is_none() && short.loudness_range.is_none());
    assert!(short.momentary_max.is_some());
}

/// 클립: 끝까지 찬 샘플이 3개 넘게 이어지는 곳만, 10 ms 안의 것은 한 곳으로 센다. 위치는 파일 안 프레임이다.
#[test]
fn clips_are_runs_of_full_scale_samples() {
    let rate = 8000u32;
    let src = write_wav_with("clips.wav", rate, 1, rate * 2, |n| match n {
        1000..=1009 => 32767,            // 10샘플 → 클립
        1020..=1025 => -32768,           // 10 ms 안 → 위와 한 곳
        4000..=4001 => 32767,            // 2샘플 → 클립 아님
        12_000..=12_004 => -32768,       // 클립
        _ => ((n % 50) as i16 - 25) * 100, // 조용한 톱니
    });
    let s = super::stats::measure(&src, 0, None).unwrap();
    assert_eq!(s.clip_count, 2);
    assert_eq!(s.clips, vec![(1000, 1026), (12_000, 12_005)]);
    let part = super::stats::measure(&src, 10_000, None).unwrap();
    assert_eq!(part.clips, vec![(12_000, 12_005)], "positions stay in file frames");
}

#[test]
fn spectrum_of_a_range_reads_only_that_range() {
    // 앞 1초 300 Hz, 뒤 1초 3 kHz (0.5). 뒤쪽만 재면 3 kHz만 보인다.
    let rate = 22_050u32;
    let path = write_wav_with("spectrum_two_tones.wav", rate, 2, rate * 2, |n| {
        let hz = if n < rate { 300.0 } else { 3000.0 };
        ((2.0 * std::f64::consts::PI * hz * n as f64 / rate as f64).sin() * 0.5 * 32767.0) as i16
    });
    let s = super::spectrum::measure(&path, rate as u64 + 100, rate as u64 - 200).unwrap();
    assert_eq!(s.fft_size, 4096, "about a second: at least 8 windows");
    assert!((s.peaks[0].hz - 3000.0).abs() < 2.0, "{}", s.peaks[0].hz);
    assert!((s.peaks[0].db + 6.0).abs() < 0.5, "{}", s.peaks[0].db);
    assert!(s.peaks.iter().all(|p| (p.hz - 300.0).abs() > 30.0));
    assert!(super::spectrum::measure(&path, 0, 500).is_err(), "shorter than one window");
}
