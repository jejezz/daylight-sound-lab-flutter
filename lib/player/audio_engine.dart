import 'package:flutter/foundation.dart';

import 'spectrogram.dart';
import 'waveform.dart';

/// 열린 파일의 형식 정보. 엔진이 컨테이너·코덱 머리말에서 읽는다.
@immutable
class AudioInfo {
  const AudioInfo({
    required this.codec,
    required this.sampleRate,
    required this.channels,
    this.bitsPerSample,
    this.duration,
  });

  /// 짧은 코덱 이름 (예: "FLAC", "MP3", "PCM").
  final String codec;
  final int sampleRate;
  final int channels;
  final int? bitsPerSample;

  /// 머리말에 길이가 없으면 null (일부 스트림형 MP3).
  final Duration? duration;
}

/// 재생 상태 한 장면. 화면이 주기적으로 읽는다.
@immutable
class PlaybackStatus {
  const PlaybackStatus({
    required this.position,
    required this.playing,
    required this.finished,
    this.error,
  });

  final Duration position;
  final bool playing;

  /// 끝까지 재생했다. 다시 재생하면 처음부터.
  final bool finished;

  /// 재생 중에 생긴 오류 (장치가 사라짐, 깨진 패킷 등). 있으면 재생은 멈춘다.
  final String? error;

  @override
  bool operator ==(Object other) =>
      other is PlaybackStatus &&
      other.position == position &&
      other.playing == playing &&
      other.finished == finished &&
      other.error == error;

  @override
  int get hashCode => Object.hash(position, playing, finished, error);
}

/// 파일에서 잰 노이즈: 주파수 칸마다 평균 전력. 노이즈 감소를 걸 때 엔진에 넘긴다.
@immutable
class NoiseProfile {
  const NoiseProfile(this.power);

  final Float32List power;
}

/// 파일 하나의 재생. [dispose]하면 장치와 디코더 스레드를 놓는다.
abstract interface class PlaybackSession {
  AudioInfo get info;
  void play();
  void pause();
  void seek(Duration position);

  /// 0.0–1.0.
  void setVolume(double volume);

  /// 노이즈 감소를 건다 ([strength] 0.0–1.0). [profile]이 null이면 끈다.
  /// 이미 버퍼에 들어간 소리는 버리고 지금 위치부터 다시 채우므로 잠깐 끊길 수 있다.
  void setNoiseReduction(NoiseProfile? profile, double strength);
  PlaybackStatus status();
  void dispose();
}

/// 내보내기 결과.
@immutable
class ExportResult {
  const ExportResult({required this.duration, required this.sampleRate, required this.channels, required this.bytes});

  final Duration duration;
  final int sampleRate;
  final int channels;
  final int bytes;
}

/// 오디오 엔진. 실제 구현은 Rust([RustAudioEngine]), 테스트는 가짜를 쓴다.
abstract interface class AudioEngine {
  /// 파일을 열고 출력 장치를 준비한다. 재생은 [PlaybackSession.play]로 시작한다.
  /// 열 수 없으면 [AudioOpenException]을 던진다.
  Future<PlaybackSession> open(String path);

  /// 파일 전체의 파형 개요. 재생과 따로 파일을 끝까지 디코딩하므로 긴 파일은 수 초 걸린다.
  /// 읽을 수 없으면 [AudioOpenException].
  Future<Waveform> waveform(String path);

  /// 파일 전체의 스펙트로그램. 파형처럼 따로 끝까지 디코딩한다. 읽을 수 없거나 너무 짧으면 [AudioOpenException].
  Future<Spectrogram> spectrogram(String path);

  /// 파일의 [startSec]부터 [spanSec]초를 가로 [columns]칸으로 다시 잰 파형 (확대해서 볼 때). 그 구간만 디코딩한다.
  /// 칸 수는 구간이 칸보다 짧거나 파일 끝에서 잘리면 요청보다 적다. 읽을 수 없으면 [AudioOpenException].
  Future<WaveformDetail> waveformRange(String path, {required double startSec, required double spanSec, required int columns});

  /// 파일의 [startSec]부터 [spanSec]초를 [columns]칸, [fftSize] 창으로 다시 잰 스펙트로그램.
  /// [loHz]..[hiHz] 밖의 주파수는 버린다. 읽을 수 없으면 [AudioOpenException].
  Future<SpectrogramDetail> spectrogramRange(
    String path, {
    required double startSec,
    required double spanSec,
    required int columns,
    required int fftSize,
    required double loHz,
    required double hiHz,
  });

  /// 파일에서 가장 조용한 구간을 노이즈로 보고 프로파일을 잰다 (파일을 끝까지 읽는다).
  /// 소리가 없거나 읽을 수 없으면 [AudioOpenException].
  Future<NoiseProfile> noiseProfile(String path);

  /// 사용자가 고른 구간([startSec]부터 [spanSec]초)을 노이즈로 보고 프로파일을 잰다.
  /// 한 창(약 1024프레임)보다 짧거나 소리가 없으면 [AudioOpenException].
  Future<NoiseProfile> noiseProfileRange(String path, {required double startSec, required double spanSec});

  /// [path]의 소리(또는 [startSec]부터 [spanSec]초, [spanSec] <= 0이면 끝까지)를 [dest] WAV로 쓴다.
  /// [bits]는 16·24(정수 PCM)·32(float). [noise]가 있으면 재생과 같은 노이즈 감소를 [strength]로 건다.
  /// 끝나기 전에는 [dest]에 아무것도 쓰지 않는다. 쓸 수 없으면 [AudioOpenException].
  Future<ExportResult> exportWav(
    String path,
    String dest, {
    required double startSec,
    required double spanSec,
    required int bits,
    NoiseProfile? noise,
    double strength = 0.5,
  });
}

class AudioOpenException implements Exception {
  const AudioOpenException(this.message);

  final String message;

  @override
  String toString() => message;
}
