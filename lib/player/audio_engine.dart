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

/// 파일 하나의 재생. [dispose]하면 장치와 디코더 스레드를 놓는다.
abstract interface class PlaybackSession {
  AudioInfo get info;
  void play();
  void pause();
  void seek(Duration position);

  /// 0.0–1.0.
  void setVolume(double volume);
  PlaybackStatus status();
  void dispose();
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
}

class AudioOpenException implements Exception {
  const AudioOpenException(this.message);

  final String message;

  @override
  String toString() => message;
}
