use std::io::Write;
use std::path::PathBuf;

use super::resample::Resampler;
use super::source::Source;

/// 프레임 n의 왼쪽 샘플 값. 997로 나눈 나머지라 위치를 샘플 값으로 알아낼 수 있다.
fn left_value(n: u32) -> i16 {
    ((n % 997) * 32) as i16
}

/// 16비트 PCM WAV를 만든다. 오른쪽(스테레오일 때)은 왼쪽의 음수.
fn write_wav(name: &str, rate: u32, channels: u16, frames: u32) -> PathBuf {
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
        let l = left_value(n);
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
