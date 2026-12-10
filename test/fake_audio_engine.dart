import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:daylight_sound_lab/player/audio_engine.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/loudness_info.dart';
import 'package:daylight_sound_lab/player/spectrogram.dart';
import 'package:daylight_sound_lab/player/spectrum.dart';
import 'package:daylight_sound_lab/player/timeline.dart';
import 'package:daylight_sound_lab/player/waveform.dart';

/// 네이티브 라이브러리 없이 화면을 시험하는 가짜 엔진. 호출을 기록하고 상태는 테스트가 정한다.
class FakeAudioEngine implements AudioEngine {
  FakeAudioEngine({this.info = defaultInfo, this.openError});

  static const defaultInfo = AudioInfo(
    codec: 'FLAC',
    sampleRate: 44100,
    channels: 2,
    bitsPerSample: 16,
    duration: Duration(minutes: 3, seconds: 5),
  );

  final AudioInfo info;
  final String? openError;
  final opened = <String>[];
  FakeSession? last;

  /// 연 세션 모두 (연 순서대로).
  final sessions = <FakeSession>[];

  /// 테스트가 정한다. 기본은 길이에 맞춘 톱니 모양 (왼쪽에서 오른쪽으로 커진다).
  Waveform? waveformResult;
  String? waveformError;
  final waveformRequests = <String>[];

  @override
  Future<Waveform> waveform(String path) async {
    waveformRequests.add(path);
    if (waveformError != null) throw AudioOpenException(waveformError!);
    return waveformResult ?? _ramp();
  }

  /// 테스트가 정한다. 기본은 낮은 주파수일수록 센 작은 격자.
  Spectrogram? spectrogramResult;
  String? spectrogramError;
  final spectrogramRequests = <String>[];

  @override
  Future<Spectrogram> spectrogram(String path) async {
    spectrogramRequests.add(path);
    if (spectrogramError != null) throw AudioOpenException(spectrogramError!);
    return spectrogramResult ?? _grid();
  }

  /// 확대 구간 요청 기록: (시작 초, 폭 초, 칸 수). 결과는 구간에 맞춘 톱니(파형)·기울기(스펙트로그램)다.
  final waveformRangeRequests = <(double, double, int)>[];
  final spectrogramRangeRequests = <({double start, double span, int columns, int fft, double lo, double hi, SpectrogramWindow window})>[];

  @override
  Future<WaveformDetail> waveformRange(String path, {required double startSec, required double spanSec, required int columns}) async {
    waveformRangeRequests.add((startSec, spanSec, columns));
    final n = columns < 1 ? 1 : columns;
    return WaveformDetail(
      sampleRate: 44100,
      startSec: startSec,
      spanSec: spanSec,
      mins: Float32List.fromList([for (var i = 0; i < n; i++) -0.5]),
      maxs: Float32List.fromList([for (var i = 0; i < n; i++) 0.5]),
      channels: waveStereo ? _channels(Float32List.fromList([for (var i = 0; i < n; i++) 0.5])) : null,
    );
  }

  @override
  Future<SpectrogramDetail> spectrogramRange(
    String path, {
    required double startSec,
    required double spanSec,
    required int columns,
    required int fftSize,
    required double loHz,
    required double hiHz,
    SpectrogramWindow window = SpectrogramWindow.hann,
  }) async {
    spectrogramRangeRequests.add((start: startSec, span: spanSec, columns: columns, fft: fftSize, lo: loHz, hi: hiHz, window: window));
    final firstBin = (loHz * fftSize / 44100).floor();
    final bins = (hiHz * fftSize / 44100).ceil() - firstBin + 1;
    return SpectrogramDetail(
      sampleRate: 44100,
      fftSize: fftSize,
      firstBin: firstBin,
      bins: bins,
      columns: columns,
      startSec: startSec,
      spanSec: spanSec,
      data: Uint8List(columns * bins),
    );
  }

  NoiseProfile? noiseProfileResult;
  String? noiseProfileError;
  final noiseProfileRequests = <String>[];

  @override
  Future<NoiseProfile> noiseProfile(String path) async {
    noiseProfileRequests.add(path);
    if (noiseProfileError != null) throw AudioOpenException(noiseProfileError!);
    return noiseProfileResult ?? NoiseProfile(Float32List(513));
  }

  /// 구간 노이즈 요청 기록: (시작 초, 폭 초). 오류는 [noiseProfileRangeError]로 낸다.
  final noiseProfileRangeRequests = <(double, double)>[];
  String? noiseProfileRangeError;

  @override
  Future<NoiseProfile> noiseProfileRange(String path, {required double startSec, required double spanSec}) async {
    noiseProfileRangeRequests.add((startSec, spanSec));
    if (noiseProfileRangeError != null) throw AudioOpenException(noiseProfileRangeError!);
    return NoiseProfile(Float32List(513));
  }

  /// 0점 교차 요청 기록(초)과 답. 기본은 그대로 돌려준다(교차 없음). 오류는 [zeroCrossingError]로 낸다.
  /// 무음 찾기 요청 (경로, 문턱, 최소 길이)과 돌려줄 결과. 기본은 3분 5초 파일에 무음 없음.
  final silenceRequests = <(String, double, double)>[];
  SilenceScan silences = const SilenceScan(ranges: [], totalFrames: 185 * 44100, sampleRate: 44100);

  @override
  Future<SilenceScan> findSilences(String path, {required double thresholdDb, required double minSec}) async {
    silenceRequests.add((path, thresholdDb, minSec));
    return silences;
  }

  /// 험 찾기 요청(경로)과 답. [humGate]를 걸면 답을 미룬다.
  final humRequests = <String>[];
  double? humAt = 50.12;
  Completer<void>? humGate;

  @override
  Future<double?> detectHum(String path) async {
    humRequests.add(path);
    await humGate?.future;
    return humAt;
  }

  final zeroCrossingRequests = <double>[];
  double Function(double sec) zeroCrossingAt = (sec) => sec;
  String? zeroCrossingError;

  /// 걸면 답을 이 Completer가 끝날 때까지 미룬다 (끄는 도중 답이 늦게 오는 경우).
  Completer<void>? zeroCrossingGate;

  @override
  Future<double> nearestZeroCrossing(String path, double sec) async {
    zeroCrossingRequests.add(sec);
    await zeroCrossingGate?.future;
    if (zeroCrossingError != null) throw AudioOpenException(zeroCrossingError!);
    return zeroCrossingAt(sec);
  }

  /// 내보내기 요청 기록과 결과. 오류는 [exportError]로 낸다.
  final exportRequests =
      <
        ({
          String path,
          String dest,
          ExportFormat format,
          double start,
          double span,
          int bits,
          int rate,
          bool denoise,
          double strength,
          List<FilterStage> filters,
          List<FilterStage> effects,
          Timeline? timeline,
        })
      >[];
  String? exportError;

  /// 원본 경로마다 다른 오류 (null이면 그 파일은 성공).
  String? Function(String path)? exportErrorFor;

  /// 내보내기 결과에 넣을 정규화 이득.
  double exportGainDb = 0;
  bool exportGainLimited = false;

  /// [freeDiskBytes]가 돌려줄 값 (기본: 넉넉하게 1 TB).
  int freeDisk = 1 << 40;

  @override
  int freeDiskBytes(String path) => freeDisk;

  /// 입력 장치 목록과 열기 기록(장치 id). 장치 오류는 [recordError]로 낸다.
  List<InputDevice> devices = const [
    InputDevice(id: 'wasapi:mic', name: 'Microphone (USB)', channels: 2, sampleRate: 48000, isDefault: true),
    InputDevice(id: 'wasapi:line', name: 'Line In', channels: 1, sampleRate: 44100),
  ];
  final inputOpens = <String?>[];
  String? recordError;
  FakeRecording? lastRecording;

  @override
  Future<List<InputDevice>> inputDevices() async => devices;

  @override
  Future<RecordingSession> openInput({String? deviceId}) async {
    inputOpens.add(deviceId);
    if (recordError != null) throw AudioOpenException(recordError!);
    final found = devices.where((d) => d.id == deviceId).firstOrNull;
    final device = found ?? devices.firstWhere((d) => d.isDefault, orElse: () => devices.first);
    return lastRecording = FakeRecording(device, fellBack: deviceId != null && found == null);
  }
  /// 마지막 내보내기. 테스트가 진행률을 올리거나 [ExportTask.cancel] 호출을 확인한다.
  ExportTask? lastExport;

  /// 켜 두면 내보내기가 스스로 끝나지 않고 [finishExport]·취소를 기다린다.
  bool holdExport = false;
  bool exportCancelRequested = false;

  /// 켜 두면 내보내기가 끝날 때 목적지에 작은 파일을 실제로 만든다 (보관함 테스트).
  bool writeExportFiles = false;
  String? _lastDest;

  void finishExport() {
    if (writeExportFiles && _lastDest != null) File(_lastDest!).writeAsBytesSync(List.filled(100, 0));
    lastExport!.complete(
      ExportResult(
        duration: const Duration(seconds: 1),
        sampleRate: 44100,
        channels: 2,
        bytes: 100,
        gainDb: exportGainDb,
        gainLimited: exportGainLimited,
      ),
    );
  }

  @override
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
  }) {
    exportRequests.add((
      path: path,
      dest: dest,
      format: format,
      start: startSec,
      span: spanSec,
      bits: bits,
      rate: sampleRate,
      denoise: noise != null,
      strength: strength,
      filters: filters,
      effects: effects,
      timeline: timeline,
    ));
    exportCancelRequested = false;
    _lastDest = dest;
    late final ExportTask task;
    task = ExportTask(
      onCancel: () {
        exportCancelRequested = true;
        task.fail(const ExportCancelled());
      },
    );
    lastExport = task;
    final failFor = exportErrorFor?.call(path);
    if (exportError != null || failFor != null) {
      scheduleMicrotask(() => task.fail(AudioOpenException(failFor ?? exportError!)));
    } else if (!holdExport) {
      scheduleMicrotask(finishExport);
    }
    return task;
  }

  Spectrogram _grid() {
    const columns = 40, bins = 65;
    return Spectrogram(
      sampleRate: 44100,
      fftSize: 128,
      hop: 44100 * 185 ~/ columns,
      bins: bins,
      columns: columns,
      data: Uint8List.fromList([
        for (var c = 0; c < columns; c++)
          for (var b = 0; b < bins; b++) 255 - b * 3,
      ]),
    );
  }

  /// 파형과 함께 돌려줄 음량 분포 (null이면 모른다).
  double? waveFloorDb, waveMedianDb;

  /// 파형과 함께 돌려줄 음량 정보 (null이면 모른다).
  LoudnessStats? waveLoudness;

  /// 선택 구간 음량 요청 (경로, 시작 초, 길이 초)과 돌려줄 값.
  final loudnessRequests = <(String, double, double)>[];
  LoudnessStats rangeLoudness = const LoudnessStats(sampleRate: 44100, frames: 44100, integratedLufs: -30, samplePeakDb: -12, truePeakDb: -11.5);

  /// [measureSpectrum] 요청 (경로, 시작 초, 길이 초).
  final spectrumRequests = <(String, double, double)>[];

  /// [measureSpectrum]이 돌려줄 값. 기본은 44.1 kHz, 120 Hz·2.5 kHz에 봉우리가 있는 평평한 −60 dB.
  AverageSpectrum spectrum = fakeSpectrum();

  /// 이것이 있으면 [measureSpectrum]이 기다린다.
  Completer<void>? spectrumGate;

  @override
  Future<AverageSpectrum> measureSpectrum(String path, {required double startSec, required double spanSec}) async {
    spectrumRequests.add((path, startSec, spanSec));
    await spectrumGate?.future;
    return spectrum;
  }

  @override
  Future<LoudnessStats> measureLoudness(String path, {required double startSec, required double spanSec}) async {
    loudnessRequests.add((path, startSec, spanSec));
    return rangeLoudness;
  }

  /// true면 파형에 채널별 피크(왼쪽은 양의 램프, 오른쪽은 그 음수·절반)가 들어 있다 (L/R 따로 보기).
  bool waveStereo = false;

  ChannelPeaks _channels(Float32List maxs) {
    final n = maxs.length;
    return ChannelPeaks(
      leftMins: Float32List(n),
      leftMaxs: maxs,
      rightMins: Float32List.fromList([for (final v in maxs) -v / 2]),
      rightMaxs: Float32List(n),
    );
  }

  Waveform _ramp() {
    const n = 400;
    final ramp = Float32List.fromList([for (var i = 0; i < n; i++) (i + 1) / n]);
    return Waveform(
      channels: waveStereo ? _channels(ramp) : null,
      floorDb: waveFloorDb,
      medianDb: waveMedianDb,
      loudness: waveLoudness,
      sampleRate: 44100,
      framesPerPeak: 44100 * 185 ~/ n, // 3:05를 n개로
      mins: Float32List.fromList([for (var i = 0; i < n; i++) -(i + 1) / n]),
      maxs: Float32List.fromList([for (var i = 0; i < n; i++) (i + 1) / n]),
    );
  }

  @override
  Future<PlaybackSession> open(String path) async {
    opened.add(path);
    if (openError != null) throw AudioOpenException(openError!);
    final session = last = FakeSession(info);
    sessions.add(session);
    return session;
  }
}

class FakeSession implements PlaybackSession {
  FakeSession(this.info);

  @override
  final AudioInfo info;

  final calls = <String>[];
  Duration position = Duration.zero;
  bool playing = false;
  bool finished = false;
  double volume = 1;
  bool disposed = false;

  @override
  void play() {
    calls.add('play');
    playing = true;
  }

  @override
  void pause() {
    calls.add('pause');
    playing = false;
  }

  @override
  void seek(Duration to) {
    calls.add('seek ${to.inMilliseconds}');
    position = to;
  }

  @override
  void setVolume(double v) => volume = v;

  /// 마지막으로 건 재생 속도.
  double speed = 1;

  @override
  void setSpeed(double s) {
    speed = s;
    calls.add('speed $s');
  }

  /// 마지막으로 건 노이즈 감소: (켜짐 여부, 강도).
  final noiseCalls = <(bool, double)>[];

  @override
  void setNoiseReduction(NoiseProfile? profile, double strength) => noiseCalls.add((profile != null, strength));

  /// 미리듣기로 건 필터 (마지막 호출). 호출마다 [filterCalls]에 쌓인다.
  List<FilterStage> filters = const [];
  final filterCalls = <List<FilterStage>>[];

  /// 있으면 [setFilters]가 이 메시지로 거절한다.
  String? filterError;

  @override
  void setFilters(List<FilterStage> filters) {
    if (filterError != null) throw AudioOpenException(filterError!);
    this.filters = List.of(filters);
    filterCalls.add(this.filters);
  }

  /// 엔진에 걸린 반복 구간 (없으면 null)과 호출 기록.
  (Duration, Duration)? loop;
  final loopCalls = <String>[];

  /// 같은 호출을 마이크로초로 (0점 교차에 맞춘 끝이 ms로 깎이지 않는지 본다).
  final loopCallsUs = <(int, int)>[];

  @override
  void setLoop(Duration start, Duration end) {
    loop = (start, end);
    loopCalls.add('set ${start.inMilliseconds}-${end.inMilliseconds}');
    loopCallsUs.add((start.inMicroseconds, end.inMicroseconds));
  }

  @override
  void clearLoop() {
    loop = null;
    loopCalls.add('clear');
  }

  @override
  PlaybackStatus status() => PlaybackStatus(position: position, playing: playing, finished: finished);

  @override
  void dispose() => disposed = true;
}

/// 가짜 입력. 테스트가 [elapsed]·[peak]·[error]를 정한다. [record]하면 [path]가 정해지고, [stop]하면 빈 파일을 만들어 남긴다.
class FakeRecording implements RecordingSession {
  FakeRecording(this.device, {this.fellBack = false});

  final InputDevice device;

  @override
  final bool fellBack;

  String? path;
  RecordingState state = RecordingState.monitor;
  Duration elapsed = Duration.zero;
  Duration dropped = Duration.zero;
  double peak = 0;
  String? error;

  /// 녹음 파일을 만들지 못하게 한다.
  String? recordError;

  /// 'record' / 'pause' / 'resume' / 'stop' / 'cancel' 호출 기록.
  final calls = <String>[];

  @override
  int get sampleRate => device.sampleRate;

  @override
  int get channels => device.channels == 1 ? 1 : 2;

  @override
  String get deviceName => device.name;

  @override
  RecordingStatus status() => RecordingStatus(state: state, elapsed: elapsed, dropped: dropped, peak: peak, error: error);

  @override
  Future<void> record(String path) async {
    calls.add('record');
    if (recordError != null) throw AudioOpenException(recordError!);
    this.path = path;
    state = RecordingState.recording;
  }

  @override
  Future<String> pause() async {
    calls.add('pause');
    if (state == RecordingState.recording) state = RecordingState.paused;
    return '$path.partial';
  }

  @override
  void resume() {
    calls.add('resume');
    if (state == RecordingState.paused) state = RecordingState.recording;
  }

  @override
  Future<RecordingResult> stop() async {
    calls.add('stop');
    File(path!).writeAsBytesSync(const []);
    return RecordingResult(duration: elapsed, sampleRate: sampleRate, channels: channels, bytes: 44);
  }

  @override
  void cancel() => calls.add('cancel');
}

/// 테스트용 평균 스펙트럼: −60 dB 바닥에 [peaks] (Hz, dB) 자리만 솟는다.
AverageSpectrum fakeSpectrum({int sampleRate = 44100, List<(double, double)> peaks = const [(2500, -20), (120, -30)]}) {
  const fft = 16384;
  final hzPerBin = sampleRate / fft;
  final db = Float32List(fft ~/ 2 + 1)..fillRange(0, fft ~/ 2 + 1, -60);
  for (final (hz, v) in peaks) {
    db[(hz / hzPerBin).round()] = v;
  }
  return AverageSpectrum(
    sampleRate: sampleRate,
    fftSize: fft,
    hzPerBin: hzPerBin,
    db: db,
    peaks: [for (final (hz, v) in peaks) SpectrumPeak(hz: hz, db: v, prominence: v + 60)],
  );
}
