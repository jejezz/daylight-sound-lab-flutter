import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'filter_model.dart';

/// 평균 스펙트럼의 두드러진 봉우리.
@immutable
class SpectrumPeak {
  const SpectrumPeak({
    required this.hz,
    required this.db,
    required this.prominence,
  });

  final double hz;
  final double db;

  /// 주변보다 솟은 정도 (dB).
  final double prominence;
}

/// 선택 구간의 평균 스펙트럼 (엔진 `measure_spectrum`). 칸 b의 주파수는 b × [hzPerBin], 크기는 dB(진폭 1인 사인 = 0 dB).
@immutable
class AverageSpectrum {
  const AverageSpectrum({
    required this.sampleRate,
    required this.fftSize,
    required this.hzPerBin,
    required this.db,
    required this.peaks,
  });

  final int sampleRate;
  final int fftSize;
  final double hzPerBin;
  final Float32List db;

  /// 솟은 정도가 큰 것부터.
  final List<SpectrumPeak> peaks;

  double get nyquist => sampleRate / 2;

  /// 그림에 쓰는 가장 낮은 주파수.
  static const lowHz = 20.0;

  /// 로그 축에서 [lowHz]..[nyquist]의 위치(0..1).
  double xOf(double hz) =>
      math.log(hz.clamp(lowHz, nyquist) / lowHz) / math.log(nyquist / lowHz);

  /// [xOf]의 반대.
  double hzAt(double x) => lowHz * math.pow(nyquist / lowHz, x.clamp(0.0, 1.0));

  /// [hz]의 크기 (이웃 칸 사이를 잇는다).
  double dbAt(double hz) {
    final f = (hz / hzPerBin).clamp(0.0, db.length - 1.0);
    final i = f.floor();
    if (i >= db.length - 1) return db.last;
    return db[i] + (db[i + 1] - db[i]) * (f - i);
  }

  /// 로그 축 [width]칸에 칸마다 가장 큰 값 (한 칸에 FFT 칸이 여럿이면 봉우리가 사라지지 않게; 하나도 없으면 잇는다).
  List<double> columns(int width) {
    final out = List<double>.filled(width, 0);
    for (var c = 0; c < width; c++) {
      final a = hzAt(c / width) / hzPerBin,
          b = hzAt((c + 1) / width) / hzPerBin;
      final from = a.ceil(), to = b.floor();
      if (to < from) {
        out[c] = dbAt(hzAt((c + 0.5) / width));
        continue;
      }
      var m = double.negativeInfinity;
      for (var i = from; i <= to && i < db.length; i++) {
        m = math.max(m, db[i]);
      }
      out[c] = m;
    }
    return out;
  }

  /// 그림의 위쪽 끝 dB (가장 큰 값을 10 dB 단위로 올린 것).
  double get topDb {
    var m = -120.0;
    for (final v in db) {
      if (v > m) m = v;
    }
    return ((m / 10).ceil() * 10).toDouble().clamp(-100.0, 10.0);
  }
}

/// 스펙트럼 창에서 고른 주파수를 넘길 필터.
enum SpectrumTarget { notch, peak, humRemove }

/// 피킹 EQ로 넘길 때 거는 이득 (dB).
const spectrumCutDb = -6.0;

FilterKind spectrumTargetKind(SpectrumTarget t) => switch (t) {
  SpectrumTarget.notch => FilterKind.notch,
  SpectrumTarget.peak => FilterKind.peak,
  SpectrumTarget.humRemove => FilterKind.humRemove,
};

/// [hz]를 [t]의 주파수 범위에 넣을 수 있는가 (험 제거는 기본음 40–70 Hz).
bool spectrumTargetFits(SpectrumTarget t, double hz) {
  final spec = filterParams[spectrumTargetKind(t)]!.firstWhere(
    (p) => p.key == 'freq',
  );
  return hz >= spec.min && hz <= spec.max;
}

/// 고른 주파수를 필터에 넣고 켠다. 노치·험 제거는 주파수만, 피킹 EQ는 주파수와 [spectrumCutDb]를 넣는다 (Q는 그대로).
/// 넣은 주파수(필터 값 단위로 다듬은 것)를 돌려준다.
double applySpectrumTarget(FilterSettings s, SpectrumTarget t, double hz) {
  final kind = spectrumTargetKind(t);
  final spec = filterParams[kind]!.firstWhere((p) => p.key == 'freq');
  final v = spec.fromUnit(spec.toUnit(hz));
  s.setValue(kind, 'freq', v);
  if (t == SpectrumTarget.peak) s.setValue(kind, 'gain', spectrumCutDb);
  s.setEnabled(kind, true);
  return v;
}
