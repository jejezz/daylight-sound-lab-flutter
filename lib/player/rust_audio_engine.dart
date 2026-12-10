import 'dart:typed_data';

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show AnyhowException;

import '../src/rust/api/player.dart' as rust;
import '../src/rust/frb_generated.dart';
import 'audio_engine.dart';
import 'filter_model.dart';
import 'loudness_info.dart';
import 'spectrogram.dart';
import 'spectrum.dart';
import 'timeline.dart';
import 'waveform.dart';

/// Rust 엔진(`rust/src/api/player.rs`: symphonia 디코딩 → rubato 리샘플 → cpal 출력)을 [AudioEngine]으로 감싼다.
class RustAudioEngine implements AudioEngine {
  RustAudioEngine._();

  /// 네이티브 라이브러리를 한 번 읽는다. `runApp` 전에 부른다.
  static Future<RustAudioEngine> init() async {
    await RustLib.init();
    return RustAudioEngine._();
  }

  @override
  Future<PlaybackSession> open(String path) async {
    try {
      final player = await rust.AudioPlayer.open(path: path);
      final i = player.info();
      return _RustSession(
        player,
        AudioInfo(
          codec: i.codec,
          sampleRate: i.sampleRate,
          channels: i.channels,
          bitsPerSample: i.bitsPerSample,
          duration: i.durationMs == null ? null : Duration(milliseconds: i.durationMs!),
        ),
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<Waveform> waveform(String path) async {
    try {
      final p = await rust.computeWaveform(path: path);
      return Waveform(
        sampleRate: p.sampleRate,
        framesPerPeak: p.framesPerPeak,
        mins: p.mins,
        maxs: p.maxs,
        channels: ChannelPeaks.maybe(p.leftMins, p.leftMaxs, p.rightMins, p.rightMaxs, p.mins.length),
        floorDb: p.floorDb,
        medianDb: p.medianDb,
        loudness: _loudness(p.loudness),
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<Spectrogram> spectrogram(String path) async {
    try {
      final s = await rust.computeSpectrogram(path: path);
      return Spectrogram(sampleRate: s.sampleRate, fftSize: s.fftSize, hop: s.hop, bins: s.bins, columns: s.columns, data: s.data);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<WaveformDetail> waveformRange(String path, {required double startSec, required double spanSec, required int columns}) async {
    try {
      final r = await rust.computeWaveformRange(path: path, startSec: startSec, spanSec: spanSec, columns: columns);
      return WaveformDetail(
        sampleRate: r.sampleRate,
        startSec: r.startSec,
        spanSec: r.spanSec,
        mins: r.mins,
        maxs: r.maxs,
        channels: ChannelPeaks.maybe(r.leftMins, r.leftMaxs, r.rightMins, r.rightMaxs, r.mins.length),
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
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
    try {
      final r = await rust.computeSpectrogramRange(
        path: path,
        startSec: startSec,
        spanSec: spanSec,
        columns: columns,
        fftSize: fftSize,
        window: switch (window) {
          SpectrogramWindow.hann => rust.EngineWindow.hann,
          SpectrogramWindow.hamming => rust.EngineWindow.hamming,
          SpectrogramWindow.blackmanHarris => rust.EngineWindow.blackmanHarris,
          SpectrogramWindow.rectangular => rust.EngineWindow.rectangular,
        },
        loHz: loHz,
        hiHz: hiHz,
      );
      return SpectrogramDetail(
        sampleRate: r.sampleRate,
        fftSize: r.fftSize,
        firstBin: r.firstBin,
        bins: r.bins,
        columns: r.columns,
        startSec: r.startSec,
        spanSec: r.spanSec,
        data: r.data,
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<NoiseProfile> noiseProfile(String path) async {
    try {
      final p = await rust.computeNoiseProfile(path: path);
      return NoiseProfile(p.power);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<NoiseProfile> noiseProfileRange(String path, {required double startSec, required double spanSec}) async {
    try {
      final p = await rust.computeNoiseProfileRange(path: path, startSec: startSec, spanSec: spanSec);
      return NoiseProfile(p.power);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<double> nearestZeroCrossing(String path, double sec) async {
    try {
      return await rust.nearestZeroCrossing(path: path, sec: sec);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<AverageSpectrum> measureSpectrum(String path, {required double startSec, required double spanSec}) async {
    try {
      final s = await rust.measureSpectrum(path: path, startSec: startSec, spanSec: spanSec);
      return AverageSpectrum(
        sampleRate: s.sampleRate,
        fftSize: s.fftSize,
        hzPerBin: s.hzPerBin,
        db: s.db,
        peaks: [for (final p in s.peaks) SpectrumPeak(hz: p.hz, db: p.db, prominence: p.prominence)],
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<double?> detectHum(String path) async {
    try {
      return await rust.detectHum(path: path);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<SilenceScan> findSilences(String path, {required double thresholdDb, required double minSec}) async {
    try {
      final s = await rust.findSilences(path: path, thresholdDb: thresholdDb, minSec: minSec);
      return SilenceScan(
        ranges: [for (final r in s.ranges) (r.startFrame.toInt(), r.endFrame.toInt())],
        totalFrames: s.totalFrames.toInt(),
        sampleRate: s.sampleRate,
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<LoudnessStats> measureLoudness(String path, {required double startSec, required double spanSec}) async {
    try {
      return _loudness(await rust.measureLoudness(path: path, startSec: startSec, spanSec: spanSec));
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  static LoudnessStats _loudness(rust.EngineLoudness l) => LoudnessStats(
        sampleRate: l.sampleRate,
        frames: l.frames.toInt(),
        integratedLufs: l.integratedLufs,
        momentaryMaxLufs: l.momentaryMaxLufs,
        shortTermMaxLufs: l.shortTermMaxLufs,
        rangeLu: l.loudnessRangeLu,
        samplePeakDb: l.samplePeakDb,
        truePeakDb: l.truePeakDb,
        clips: [for (final c in l.clips) (c.startFrame.toInt(), c.endFrame.toInt())],
        clipCount: l.clipCount.toInt(),
      );

  @override
  int freeDiskBytes(String path) => rust.freeDiskBytes(path: path).toInt();

  @override
  Future<List<InputDevice>> inputDevices() async {
    try {
      return [
        for (final d in await rust.listInputDevices())
          InputDevice(id: d.id, name: d.name, channels: d.channels, sampleRate: d.sampleRate, isDefault: d.isDefault),
      ];
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<RecordingSession> openInput({String? deviceId}) async {
    try {
      return _RustRecording(await rust.AudioRecorder.open(deviceId: deviceId));
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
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
    final job = rust.ExportJob();
    final task = ExportTask(onCancel: job.cancel);
    job
        .run(
          path: path,
          dest: dest,
          format: switch (format) {
            ExportFormat.wav => rust.EngineExportFormat.wav,
            ExportFormat.flac => rust.EngineExportFormat.flac,
          },
          startSec: startSec,
          spanSec: spanSec,
          bits: bits,
          rate: sampleRate,
          noisePower: noise?.power ?? Float32List(0),
          strength: strength,
          filters: [for (final f in filters) _toEngineStage(f)],
          effects: _toEngineEffects(effects),
          timeline: [
            if (timeline != null && !timeline.isWhole)
              for (final s in timeline.segments)
                rust.EngineSegment(
                  startFrame: BigInt.from(s.start),
                  frames: s.length == null ? null : BigInt.from(s.length!),
                  silence: s.silence,
                ),
          ],
        )
        .listen(
          (e) {
            switch (e.state) {
              case rust.EngineExportState.progress:
                task.report(e.progress);
              case rust.EngineExportState.done:
                final r = e.result!;
                task.complete(
                  ExportResult(
                    duration: Duration(milliseconds: r.durationMs),
                    sampleRate: r.sampleRate,
                    channels: r.channels,
                    bytes: r.bytes.toInt(),
                    gainDb: r.gainDb,
                    gainLimited: r.gainLimited,
                  ),
                );
              case rust.EngineExportState.cancelled:
                task.fail(const ExportCancelled());
              case rust.EngineExportState.failed:
                task.fail(AudioOpenException(e.message));
            }
          },
          onError: (Object e) => task.fail(AudioOpenException(e is AnyhowException ? e.message : '$e')),
          onDone: () => task.fail(const AudioOpenException('export ended unexpectedly')),
        );
    return task;
  }
}

rust.EngineFilterStage _toEngineStage(FilterStage f) {
  double has(String key) => f.values.containsKey(key) || filterParams[f.kind]!.any((p) => p.key == key) ? f[key] : 0;
  return rust.EngineFilterStage(
    kind: switch (f.kind) {
      FilterKind.dcRemove => rust.EngineFilterKind.dcRemove,
      FilterKind.aiDenoise => rust.EngineFilterKind.aiDenoise,
      FilterKind.gain => rust.EngineFilterKind.gain,
      FilterKind.highPass => rust.EngineFilterKind.highPass,
      FilterKind.lowPass => rust.EngineFilterKind.lowPass,
      FilterKind.bandPass => rust.EngineFilterKind.bandPass,
      FilterKind.notch => rust.EngineFilterKind.notch,
      FilterKind.peak => rust.EngineFilterKind.peak,
      FilterKind.lowShelf => rust.EngineFilterKind.lowShelf,
      FilterKind.highShelf => rust.EngineFilterKind.highShelf,
      FilterKind.tilt => rust.EngineFilterKind.tilt,
      FilterKind.deEsser => rust.EngineFilterKind.deEsser,
      FilterKind.humRemove => rust.EngineFilterKind.humRemove,
      FilterKind.gate => rust.EngineFilterKind.gate,
      FilterKind.compressor => rust.EngineFilterKind.compressor,
      FilterKind.limiter => rust.EngineFilterKind.limiter,
      FilterKind.normalizePeak ||
      FilterKind.normalizeLoudness ||
      FilterKind.fade => throw ArgumentError.value(f.kind, 'kind', 'effects go through EngineEffects'),
    },
    freq: has('freq'),
    q: has('q'),
    // 험 제거는 배음 수를 order 칸으로 보낸다.
    order: (f.kind == FilterKind.humRemove ? has('harmonics') : has('order')).round(),
    gainDb: has('gain'),
    thresholdDb: has('threshold'),
    ratio: has('ratio'),
    attackMs: has('attack'),
    releaseMs: has('release'),
    kneeDb: has('knee'),
    makeupDb: has('makeup'),
    ceilingDb: has('ceiling'),
    reductionDb: has('reduction'),
    // 화면은 %, 엔진은 0..1.
    amount: has('amount') / 100,
    holdMs: has('hold'),
  );
}

/// 정규화(음량이 우선, 둘은 함께 켜지지 않는다)와 페이드를 엔진의 한 구조체로 묶는다.
rust.EngineEffects _toEngineEffects(List<FilterStage> effects) {
  FilterStage? of(FilterKind k) => effects.where((e) => e.kind == k).firstOrNull;
  final loud = of(FilterKind.normalizeLoudness);
  final peak = of(FilterKind.normalizePeak);
  final fade = of(FilterKind.fade);
  return rust.EngineEffects(
    normalize: loud != null
        ? rust.EngineNormalize.loudness
        : peak != null
        ? rust.EngineNormalize.peak
        : rust.EngineNormalize.off,
    targetDb: (loud ?? peak)?['target'] ?? 0,
    fadeInSec: fade?['in'] ?? 0,
    fadeOutSec: fade?['out'] ?? 0,
  );
}

class _RustRecording implements RecordingSession {
  _RustRecording(this._recorder);

  final rust.AudioRecorder _recorder;
  bool _ended = false;

  @override
  int get sampleRate => _recorder.sampleRate();

  @override
  int get channels => _recorder.channels();

  @override
  String get deviceName => _recorder.deviceName();

  @override
  bool get fellBack => _recorder.fellBack();

  @override
  Future<void> record(String path) async {
    try {
      await _recorder.record(path: path);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<String> pause() async {
    try {
      return await _recorder.pause();
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  void resume() => _recorder.resume();

  @override
  RecordingStatus status() {
    final s = _recorder.status();
    return RecordingStatus(
      state: switch (s.state) {
        rust.EngineRecordState.monitor => RecordingState.monitor,
        rust.EngineRecordState.recording => RecordingState.recording,
        rust.EngineRecordState.paused => RecordingState.paused,
      },
      elapsed: Duration(milliseconds: s.elapsedMs),
      dropped: Duration(milliseconds: s.droppedMs),
      peak: s.peak,
      error: s.error,
    );
  }

  @override
  Future<RecordingResult> stop() async {
    _ended = true;
    try {
      final r = await _recorder.stop();
      return RecordingResult(
        duration: Duration(milliseconds: r.durationMs),
        sampleRate: r.sampleRate,
        channels: r.channels,
        bytes: r.bytes.toInt(),
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    } finally {
      _recorder.dispose();
    }
  }

  @override
  void cancel() {
    if (_ended) return;
    _ended = true;
    _recorder.cancel();
    _recorder.dispose();
  }
}

class _RustSession implements PlaybackSession {
  _RustSession(this._player, this.info);

  final rust.AudioPlayer _player;

  @override
  final AudioInfo info;

  @override
  void play() => _player.play();

  @override
  void pause() => _player.pause();

  @override
  void seek(Duration position) => _player.seek(positionMs: position.inMilliseconds);

  @override
  void setVolume(double volume) => _player.setVolume(volume: volume.clamp(0.0, 1.0));

  @override
  void setNoiseReduction(NoiseProfile? profile, double strength) =>
      _player.setNoiseReduction(noisePower: profile?.power ?? Float32List(0), strength: strength.clamp(0.0, 1.0));

  @override
  void setFilters(List<FilterStage> filters) {
    try {
      _player.setFilters(filters: [for (final f in filters) _toEngineStage(f)]);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  void setLoop(Duration start, Duration end) =>
      _player.setLoop(startSec: start.inMicroseconds / 1e6, endSec: end.inMicroseconds / 1e6);

  @override
  void clearLoop() => _player.clearLoop();

  @override
  void setSpeed(double speed) => _player.setSpeed(speed: speed.clamp(kMinSpeed, kMaxSpeed));

  @override
  PlaybackStatus status() {
    final s = _player.status();
    return PlaybackStatus(
      position: Duration(milliseconds: s.positionMs),
      playing: s.playing,
      finished: s.finished,
      error: s.error,
    );
  }

  @override
  void dispose() => _player.dispose();
}
