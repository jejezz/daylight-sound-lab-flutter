import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// FFT 창 함수 (엔진의 `Window`와 같다).
enum SpectrogramWindow { hann, hamming, blackmanHarris, rectangular }

/// 파일 전체의 스펙트로그램 격자. 칸 c의 주파수 b는 `data[c * bins + b]` (0..255 ↔ -120..0 dBFS).
/// 칸 c는 프레임 [c*hop, c*hop+fftSize)의 창이고, 주파수 b는 b*sampleRate/fftSize Hz다.
@immutable
class Spectrogram {
  const Spectrogram({
    required this.sampleRate,
    required this.fftSize,
    required this.hop,
    required this.bins,
    required this.columns,
    required this.data,
  }) : assert(data.length == bins * columns);

  /// 값 255가 0 dBFS, 0이 이 값이다.
  static const floorDb = -120.0;

  /// 화면이 보이는 세기의 폭(dB). 가장 센 곳에서 이만큼 아래까지 색을 입힌다.
  static const rangeDb = 80.0;

  /// 대비의 위쪽 끝은 이보다 낮아지지 않는다 (dBFS). 무음에 가까운 파일(디더·바닥 잡음뿐)이 위쪽 끝을
  /// 끌어내려 화면 전체가 가장 밝은 색으로 칠해지지 않게 한다 — 그런 파일은 어둡게 보인다.
  static const minTopDb = -50.0;

  /// [minTopDb]를 값(0..255)으로.
  static final int minTopLevel = ((minTopDb - floorDb) / -floorDb * 255).round();

  final int sampleRate;
  final int fftSize;
  final int hop;
  final int bins;
  final int columns;
  final Uint8List data;

  bool get isEmpty => columns == 0 || bins == 0;

  /// 표현할 수 있는 가장 높은 주파수(Hz).
  double get nyquist => sampleRate / 2;

  /// 칸으로 센 길이.
  Duration get duration => Duration(microseconds: columns * hop * 1000000 ~/ sampleRate);

  /// 대비의 위쪽 끝: 거의 가장 센 값(상위 0.1%)이라 한두 점의 클릭 소리에 끌려가지 않는다.
  /// 작은 소리의 파일도 이 값을 기준으로 색이 입혀져 보인다. 다만 [minTopLevel]보다 낮아지지는 않는다.
  int get topLevel {
    if (data.isEmpty) return 255;
    final hist = List<int>.filled(256, 0);
    for (final v in data) {
      hist[v]++;
    }
    final skip = data.length ~/ 1000;
    var seen = 0;
    for (var v = 255; v > minTopLevel; v--) {
      seen += hist[v];
      if (seen > skip) return v;
    }
    return minTopLevel;
  }

  /// 색을 입힌 그림 (가로 = 시간, 세로 = 주파수, 낮은 주파수가 아래).
  Future<ui.Image> toImage() => gridToImage(data, columns, bins, topLevel);
}

/// 확대해서 볼 때 그 구간·주파수 대역만 더 촘촘하게 다시 잰 스펙트로그램.
/// 칸 c의 주파수 b는 `data[c * bins + b]`이고 (firstBin + b) * sampleRate / fftSize Hz다.
@immutable
class SpectrogramDetail {
  const SpectrogramDetail({
    required this.sampleRate,
    required this.fftSize,
    required this.firstBin,
    required this.bins,
    required this.columns,
    required this.startSec,
    required this.spanSec,
    required this.data,
  }) : assert(data.length == bins * columns);

  final int sampleRate;
  final int fftSize;
  final int firstBin;
  final int bins;
  final int columns;
  final double startSec;
  final double spanSec;
  final Uint8List data;

  double get endSec => startSec + spanSec;

  /// 담은 주파수 대역(Hz): 첫 칸과 마지막 칸의 가운데.
  double get loHz => firstBin * sampleRate / fftSize;
  double get hiHz => (firstBin + bins - 1) * sampleRate / fftSize;

  /// 칸 하나의 시간 폭(초).
  double get secPerColumn => columns == 0 ? double.infinity : spanSec / columns;

  /// 시간 [fromSec]..[toSec]와 주파수 [loHz]..[hiHz]가 모두 이 격자 안이다.
  bool covers(double fromSec, double toSec, double lo, double hi) {
    final slack = secPerColumn;
    final binHz = sampleRate / fftSize;
    return fromSec >= startSec - slack &&
        toSec <= endSec + slack &&
        lo >= loHz - binHz &&
        hi <= hiHz + binHz;
  }

  Future<ui.Image> toImage(int topLevel) => gridToImage(data, columns, bins, topLevel);
}

/// [data](칸 먼저, 낮은 주파수부터)를 색 그림으로. [top]이 가장 밝은 값이고 그 아래 [Spectrogram.rangeDb]까지 입힌다.
Future<ui.Image> gridToImage(Uint8List data, int columns, int bins, int top) {
  final span = Spectrogram.rangeDb / -Spectrogram.floorDb * 255; // 보일 폭을 값 단위로
  final lut = colorTable(top - span, top.toDouble());
  final rgba = Uint8List(columns * bins * 4);
  for (var c = 0; c < columns; c++) {
    for (var b = 0; b < bins; b++) {
      final color = lut[data[c * bins + b]];
      final o = ((bins - 1 - b) * columns + c) * 4;
      rgba[o] = (color >> 16) & 0xff;
      rgba[o + 1] = (color >> 8) & 0xff;
      rgba[o + 2] = color & 0xff;
      rgba[o + 3] = 0xff;
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, columns, bins, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// [data]를 [rows]줄의 색 그림으로 — 줄 r(0이 맨 위)은 주파수 칸 [binAt](r) (소수면 이웃 두 칸을 잇는다)을 그린다.
/// 로그 주파수 축처럼 칸이 고르지 않게 놓이는 그림에 쓴다.
Future<ui.Image> gridToImageRows(Uint8List data, int columns, int bins, int top, int rows, double Function(int row) binAt) {
  final span = Spectrogram.rangeDb / -Spectrogram.floorDb * 255;
  final lut = colorTable(top - span, top.toDouble());
  final i0 = Int32List(rows), i1 = Int32List(rows);
  final frac = Float32List(rows);
  for (var r = 0; r < rows; r++) {
    final b = binAt(r).clamp(0.0, (bins - 1).toDouble());
    i0[r] = b.floor();
    i1[r] = (i0[r] + 1).clamp(0, bins - 1);
    frac[r] = b - i0[r];
  }
  final rgba = Uint8List(columns * rows * 4);
  for (var c = 0; c < columns; c++) {
    final base = c * bins;
    for (var r = 0; r < rows; r++) {
      final a = data[base + i0[r]], b = data[base + i1[r]];
      final color = lut[(a + (b - a) * frac[r]).round()];
      final o = (r * columns + c) * 4;
      rgba[o] = (color >> 16) & 0xff;
      rgba[o + 1] = (color >> 8) & 0xff;
      rgba[o + 2] = color & 0xff;
      rgba[o + 3] = 0xff;
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, columns, rows, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

// 어두운 바탕에서 밝아지는 색 (낮음 → 높음): 검정 → 남보라 → 자주 → 주황 → 연노랑.
const _stops = <(double, int)>[
  (0.0, 0x000004),
  (0.25, 0x3b0f70),
  (0.5, 0xb73779),
  (0.75, 0xfc8961),
  (1.0, 0xfcfdbf),
];

/// 값 0..255마다의 0xRRGGBB. [low] 이하는 가장 어두운 색, [high] 이상은 가장 밝은 색.
@visibleForTesting
List<int> colorTable(double low, double high) {
  return List<int>.generate(256, (v) {
    final t = high <= low ? 1.0 : ((v - low) / (high - low)).clamp(0.0, 1.0);
    for (var i = 1; i < _stops.length; i++) {
      if (t <= _stops[i].$1) {
        final (t0, c0) = _stops[i - 1];
        final (t1, c1) = _stops[i];
        final f = (t - t0) / (t1 - t0);
        int ch(int shift) {
          final a = (c0 >> shift) & 0xff, b = (c1 >> shift) & 0xff;
          return (a + (b - a) * f).round();
        }

        return (ch(16) << 16) | (ch(8) << 8) | ch(0);
      }
    }
    return _stops.last.$2;
  });
}
