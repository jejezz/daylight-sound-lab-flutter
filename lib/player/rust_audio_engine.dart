import 'dart:typed_data';

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show AnyhowException;

import '../src/rust/api/player.dart' as rust;
import '../src/rust/frb_generated.dart';
import 'audio_engine.dart';
import 'spectrogram.dart';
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
      return Waveform(sampleRate: p.sampleRate, framesPerPeak: p.framesPerPeak, mins: p.mins, maxs: p.maxs);
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<Spectrogram> spectrogram(String path) async {
    try {
      final s = await rust.computeSpectrogram(path: path);
      return Spectrogram(
        sampleRate: s.sampleRate,
        fftSize: s.fftSize,
        hop: s.hop,
        bins: s.bins,
        columns: s.columns,
        data: s.data,
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
  }

  @override
  Future<WaveformDetail> waveformRange(String path, {required double startSec, required double spanSec, required int columns}) async {
    try {
      final r = await rust.computeWaveformRange(path: path, startSec: startSec, spanSec: spanSec, columns: columns);
      return WaveformDetail(sampleRate: r.sampleRate, startSec: r.startSec, spanSec: r.spanSec, mins: r.mins, maxs: r.maxs);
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
  }) async {
    try {
      final r = await rust.computeSpectrogramRange(
        path: path,
        startSec: startSec,
        spanSec: spanSec,
        columns: columns,
        fftSize: fftSize,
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
  Future<ExportResult> exportWav(
    String path,
    String dest, {
    required double startSec,
    required double spanSec,
    required int bits,
    NoiseProfile? noise,
    double strength = 0.5,
  }) async {
    try {
      final r = await rust.exportWav(
        path: path,
        dest: dest,
        startSec: startSec,
        spanSec: spanSec,
        bits: bits,
        noisePower: noise?.power ?? Float32List(0),
        strength: strength,
      );
      return ExportResult(
        duration: Duration(milliseconds: r.durationMs),
        sampleRate: r.sampleRate,
        channels: r.channels,
        bytes: r.bytes.toInt(),
      );
    } on AnyhowException catch (e) {
      throw AudioOpenException(e.message);
    }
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
