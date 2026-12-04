import 'dart:async';

import 'package:flutter/foundation.dart';

import 'filter_model.dart';
import 'loudness_info.dart';
import 'spectrogram.dart';
import 'spectrum.dart';
import 'timeline.dart';
import 'waveform.dart';

/// 열린 파일의 형식 정보. 엔진이 컨테이너·코덱 머리말에서 읽는다.
@immutable
class AudioInfo {
  const AudioInfo({required this.codec, required this.sampleRate, required this.channels, this.bitsPerSample, this.duration});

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
  const PlaybackStatus({required this.position, required this.playing, required this.finished, this.error});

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

/// 무음 찾기 결과 ([AudioEngine.findSilences]): 무음 구간 [start, end) 프레임들과 파일의 실제 프레임 수.
@immutable
class SilenceScan {
  const SilenceScan({required this.ranges, required this.totalFrames, required this.sampleRate});

  final List<(int, int)> ranges;
  final int totalFrames;
  final int sampleRate;
}

/// 파일에서 잰 노이즈: 주파수 칸마다 평균 전력. 노이즈 감소를 걸 때 엔진에 넘긴다.
@immutable
class NoiseProfile {
  const NoiseProfile(this.power);

  final Float32List power;
}

/// 재생 속도 범위 (엔진 `stretch.rs`).
const kMinSpeed = 0.5;
const kMaxSpeed = 2.0;

/// 파일 하나의 재생. [dispose]하면 장치와 디코더 스레드를 놓는다.
abstract interface class PlaybackSession {
  AudioInfo get info;
  void play();
  void pause();
  void seek(Duration position);

  /// 0.0–1.0.
  void setVolume(double volume);

  /// 재생 속도 ([kMinSpeed]–[kMaxSpeed], 음높이는 그대로). 엔진이 지금 위치부터 버퍼를 다시 채우므로 바꿀 때 잠깐 끊긴다.
  void setSpeed(double speed);

  /// 노이즈 감소를 건다 ([strength] 0.0–1.0). [profile]이 null이면 끈다.
  /// 이미 버퍼에 들어간 소리는 버리고 지금 위치부터 다시 채우므로 잠깐 끊길 수 있다.
  void setNoiseReduction(NoiseProfile? profile, double strength);

  /// 필터 미리듣기: [filters]를 재생 출력 직전에 건다 ([변경 저장]과 같은 체인). 바꾼 값은 끊기지 않고 곧바로 들린다.
  /// 비어 있으면 끈다. 값이 범위를 벗어나면 [AudioOpenException]을 던지고 지금 필터는 그대로다.
  void setFilters(List<FilterStage> filters);

  /// [start]..[end]를 끊김 없이 되풀이한다 (엔진이 구간 끝에서 바로 시작으로 탐색한다). 켜거나 구간을 바꿀 때
  /// 지금 위치(구간 밖이면 시작)부터 버퍼를 다시 채우므로 그때 잠깐 끊길 수 있다.
  /// 엔진은 가장 가까운 프레임으로 반올림한다 (마이크로초까지 넘기므로 0점 교차에 맞춘 끝이 그대로 지켜진다).
  void setLoop(Duration start, Duration end);

  /// 반복을 끈다. 위치는 그대로 이어서 재생한다.
  void clearLoop();
  PlaybackStatus status();
  void dispose();
}

/// 내보내기 결과.
@immutable
class ExportResult {
  const ExportResult({
    required this.duration,
    required this.sampleRate,
    required this.channels,
    required this.bytes,
    this.gainDb = 0,
    this.gainLimited = false,
  });

  final Duration duration;
  final int sampleRate;
  final int channels;
  final int bytes;

  /// 정규화로 건 이득 (dB). 정규화가 없거나 무음이면 0.
  final double gainDb;

  /// 피크 천장(음량 정규화는 −1 dBFS)이나 상한 때문에 목표까지 올리지 못했다.
  final bool gainLimited;
}

/// 내보내기 파일 형식.
enum ExportFormat {
  wav('wav'),
  flac('flac');

  const ExportFormat(this.extension);

  /// 점 없는 확장자.
  final String extension;
}

/// 사용자가 내보내기를 멈췄다.
class ExportCancelled implements Exception {
  const ExportCancelled();
}

/// 진행 중인 내보내기. [progress]가 0..1로 오르고, 끝나면 [result]가 값이나 오류
/// ([AudioOpenException], 취소면 [ExportCancelled])로 풀린다. [cancel]은 멈추라고 엔진에 알린다.
class ExportTask {
  // ignore: prefer_initializing_formals (이름 있는 인자는 비공개 필드로 직접 못 받는다)
  ExportTask({required void Function() onCancel}) : _onCancel = onCancel;

  final void Function() _onCancel;
  final progress = ValueNotifier<double>(0);
  final _done = Completer<ExportResult>();

  Future<ExportResult> get result => _done.future;
  bool get isDone => _done.isCompleted;

  void cancel() {
    if (!isDone) _onCancel();
  }

  /// 엔진 쪽: 진행률을 알린다.
  void report(double fraction) {
    if (!isDone) progress.value = fraction.clamp(0.0, 1.0);
  }

  /// 엔진 쪽: 끝났다.
  void complete(ExportResult r) {
    if (isDone) return;
    progress.value = 1;
    _done.complete(r);
  }

  /// 엔진 쪽: 실패했거나 취소됐다.
  void fail(Object error) {
    if (!isDone) _done.completeError(error);
  }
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

  /// 파일의 [startSec]부터 [spanSec]초를 [columns]칸, [fftSize] 창([window] 함수)으로 다시 잰 스펙트로그램.
  /// [loHz]..[hiHz] 밖의 주파수는 버린다. 읽을 수 없으면 [AudioOpenException].
  Future<SpectrogramDetail> spectrogramRange(
    String path, {
    required double startSec,
    required double spanSec,
    required int columns,
    required int fftSize,
    required double loHz,
    required double hiHz,
    SpectrogramWindow window = SpectrogramWindow.hann,
  });

  /// 파일에서 가장 조용한 구간을 노이즈로 보고 프로파일을 잰다 (파일을 끝까지 읽는다).
  /// 소리가 없거나 읽을 수 없으면 [AudioOpenException].
  Future<NoiseProfile> noiseProfile(String path);

  /// 사용자가 고른 구간([startSec]부터 [spanSec]초)을 노이즈로 보고 프로파일을 잰다.
  /// 한 창(약 1024프레임)보다 짧거나 소리가 없으면 [AudioOpenException].
  Future<NoiseProfile> noiseProfileRange(String path, {required double startSec, required double spanSec});

  /// [sec] 앞뒤 20 ms 안에서 가장 가까운 0점 교차의 시간(초, 프레임 경계). 올라가는 교차를 먼저 고른다.
  /// 교차가 없으면(무음, 아주 낮은 소리) [sec] 그대로. 읽을 수 없으면 [AudioOpenException].
  Future<double> nearestZeroCrossing(String path, double sec);

  /// [path]에서 레벨(10 ms 블록 RMS)이 [thresholdDb] dBFS 아래인 곳이 [minSec]초 이상 이어지는 구간들 (파일을 끝까지 읽는다).
  /// 읽지 못하면 [AudioOpenException].
  Future<SilenceScan> findSilences(String path, {required double thresholdDb, required double minSec});

  /// [path]의 험(전원 웅웅거림) 기본 주파수(Hz, 0.01 Hz 단위). 앞쪽 최대 60초를 읽는다. 뚜렷하지 않으면 null.
  /// 읽을 수 없으면 [AudioOpenException].
  Future<double?> detectHum(String path);

  /// [path]의 [startSec]부터 [spanSec]초의 음량 정보 (선택 구간; 그 구간만 읽는다). 파일 전체 값은 [waveform]이 함께 준다.
  /// 읽지 못하면 [AudioOpenException].
  Future<LoudnessStats> measureLoudness(String path, {required double startSec, required double spanSec});

  /// [path]의 [startSec]부터 [spanSec]초의 평균 스펙트럼과 두드러진 봉우리 (선택 구간 스펙트럼 창).
  /// 한 창(1024프레임)보다 짧거나 읽지 못하면 [AudioOpenException].
  Future<AverageSpectrum> measureSpectrum(String path, {required double startSec, required double spanSec});

  /// [path]의 소리(또는 [startSec]부터 [spanSec]초, [spanSec] <= 0이면 끝까지)를 [dest]에 [format]으로 쓴다.
  /// [bits]는 WAV 16·24(정수 PCM)·32(float), FLAC 16·24. [sampleRate]가 0이면 원본 그대로, 아니면 그 값으로 바꾼다.
  /// [noise]가 있으면 재생과 같은 노이즈 감소를 [strength]로 건다. 그 뒤에 [filters]를 차례로 건다.
  /// 마지막으로 [effects](정규화·페이드, [FilterKind.isEffect])를 건다. 정규화가 있으면 엔진이 먼저 한 번 끝까지 재므로
  /// 두 배 가까이 걸리고, 건 이득은 [ExportResult.gainDb]로 돌아온다.
  /// [timeline]이 있으면(편집하지 않은 [Timeline.whole]이 아니면) 원본을 그 구간 목록대로 잘라 붙여 읽는다 — 이때 범위는
  /// 늘 전체다 ([startSec]·[spanSec]는 0).
  /// 끝나기 전에는 [dest]에 아무것도 쓰지 않는다 (취소·실패해도 반쯤 쓴 파일이 남지 않는다).
  /// 곧바로 [ExportTask]를 돌려주고 일은 따로 돈다. 쓸 수 없으면 `result`가 [AudioOpenException]으로 실패한다.
  ExportTask exportAudio(
    String path,
    String dest, {
    required ExportFormat format,
    required double startSec,
    required double spanSec,
    required int bits,
    int sampleRate = 0,
    NoiseProfile? noise,
    double strength = 0.5,
    List<FilterStage> filters = const [],
    List<FilterStage> effects = const [],
    Timeline? timeline,
  });

  /// [path]가 있는 디스크의 남은 공간(바이트). 알 수 없으면 0.
  int freeDiskBytes(String path);

  /// 입력 장치 목록. 읽지 못하면 [AudioOpenException].
  Future<List<InputDevice>> inputDevices();

  /// [deviceId]([InputDevice.id]; null이면 기본 장치)의 입력을 연다. 처음에는 레벨만 재고 [RecordingSession.record]로
  /// 녹음을 시작한다 (24비트 WAV, 장치가 모노면 모노, 아니면 앞 두 채널). 찾지 못하면 기본 장치를 연다
  /// ([RecordingSession.fellBack]). 입력 장치가 없으면 [AudioOpenException].
  Future<RecordingSession> openInput({String? deviceId});
}

/// 입력 장치 하나.
@immutable
class InputDevice {
  const InputDevice({required this.id, required this.name, required this.channels, required this.sampleRate, this.isDefault = false});

  /// 저장해 두었다가 [AudioEngine.openInput]에 넘기는 값.
  final String id;
  final String name;
  final int channels;
  final int sampleRate;
  final bool isDefault;
}

enum RecordingState {
  /// 레벨만 잰다 (녹음 전).
  monitor,
  recording,
  paused,
}

/// 입력 상태.
@immutable
class RecordingStatus {
  const RecordingStatus({
    this.state = RecordingState.recording,
    required this.elapsed,
    required this.dropped,
    required this.peak,
    this.error,
  });

  final RecordingState state;

  /// 녹음한 길이 (일시정지 동안은 늘지 않는다).
  final Duration elapsed;

  /// 디스크가 따라오지 못해 버린 길이 (보통 0).
  final Duration dropped;

  /// 마지막으로 읽은 뒤 가장 큰 |샘플| (0..1). 읽을 때마다 새로 잰다. 녹음 전에도 잰다.
  final double peak;

  /// 장치가 사라졌거나 쓰지 못했다. 녹음은 거기서 멈췄고 [RecordingSession.stop]하면 거기까지 남는다.
  final String? error;
}

/// 마친 녹음.
@immutable
class RecordingResult {
  const RecordingResult({required this.duration, required this.sampleRate, required this.channels, required this.bytes});

  final Duration duration;
  final int sampleRate;
  final int channels;
  final int bytes;
}

/// 열린 입력 하나. 처음에는 레벨만 재고 [record]로 녹음을 시작한다. [stop]으로 마치거나 [cancel]로 버린다.
abstract class RecordingSession {
  int get sampleRate;
  int get channels;
  String get deviceName;

  /// 찾는 장치가 없어 기본 장치를 열었다.
  bool get fellBack;

  RecordingStatus status();

  /// [path]에 녹음을 시작한다. 파일을 만들 수 없으면 [AudioOpenException].
  Future<void> record(String path);

  /// 일시정지하고, 그때까지 녹음한 것을 들어 볼 수 있는 파일 경로(쓰는 중인 `.partial`)를 돌려준다.
  /// 그 파일로 연 재생은 [resume] 전에 닫는다.
  Future<String> pause();
  void resume();

  /// 녹음을 마치고 파일을 남긴다 (입력도 닫는다).
  Future<RecordingResult> stop();

  /// 녹음하던 것을 버리고 입력을 닫는다 (파일을 남기지 않는다).
  void cancel();
}
class AudioOpenException implements Exception {
  const AudioOpenException(this.message);

  final String message;

  @override
  String toString() => message;
}
