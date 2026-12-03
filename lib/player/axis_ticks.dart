import 'dart:math' as math;

/// 1-2-5 × 10^k 가운데 `range / step <= maxCount`인 가장 작은 눈금 간격.
double niceStep(double range, int maxCount) {
  if (range <= 0 || maxCount < 1) return 1;
  final raw = range / maxCount;
  final base = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  for (final m in const [1.0, 2.0, 5.0, 10.0]) {
    if (base * m >= raw * (1 - 1e-9)) return base * m;
  }
  return base * 10;
}

const _timeSteps = <double>[1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14400, 21600, 43200, 86400];

/// 시간 눈금 간격(초). 1초 아래는 1-2-5, 위는 시·분·초에 맞는 값이다.
double timeStep(double rangeSec, int maxCount) {
  if (rangeSec / maxCount < 1) return niceStep(rangeSec, maxCount);
  for (final s in _timeSteps) {
    if (rangeSec / s <= maxCount) return s;
  }
  return _timeSteps.last;
}

/// `[from, from+span]` 안의 [step] 배수들 (최대 [limit]개).
List<double> tickValues(double from, double span, double step, {int limit = 200}) {
  if (span <= 0 || step <= 0) return const [];
  final first = (from / step - 1e-9).ceil();
  return [for (var i = 0; i < limit && (first + i) * step <= from + span + 1e-9; i++) (first + i) * step];
}

/// 눈금 글자: 1초 이상 간격이면 `m:ss`(1시간부터 `h:mm:ss`), 아래면 간격이 구별되는 자리까지 소수를 붙인다.
String formatTick(double sec, double step) {
  final decimals = step >= 1 ? 0 : math.min(6, (-math.log(step) / math.ln10 - 1e-9).ceil());
  final scale = math.pow(10, decimals).toInt();
  final total = (sec * scale).round();
  final whole = total ~/ scale;
  final frac = total % scale;
  final h = whole ~/ 3600, m = whole % 3600 ~/ 60, s = whole % 60;
  final ss = s.toString().padLeft(2, '0');
  final head = h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  return decimals == 0 ? head : '$head.${frac.toString().padLeft(decimals, '0')}';
}

/// 주파수 눈금(Hz) — [lo]..[hi] 안쪽, 0 Hz는 빼고. 선형 축은 고른 간격([niceStep]), 로그 축은 1-2-5 × 10^k
/// (20, 50, 100, 200, 500, 1k …). 로그 축을 좁게 확대해 그 값이 셋도 안 되면 선형 간격으로 채운다.
List<double> freqTickValues(double lo, double hi, {required bool log, int maxCount = 6}) {
  if (hi <= lo) return const [];
  List<double> linear() {
    final step = niceStep(hi - lo, maxCount);
    return [
      for (final v in tickValues(lo, hi - lo, step))
        if (v > 0 && v < hi) v,
    ];
  }

  if (!log) return linear();
  final out = <double>[];
  var decade = math.pow(10, (math.log(math.max(lo, 1e-3)) / math.ln10).floor()).toDouble();
  while (decade <= hi) {
    for (final m in const [1.0, 2.0, 5.0]) {
      final v = decade * m;
      if (v >= lo && v < hi && v > 0) out.add(v);
    }
    decade *= 10;
  }
  if (out.length >= 3) return out;
  final lin = linear();
  return lin.length > out.length ? lin : out;
}

/// "2k", "1.5k", "500", "62.5" — 단위는 Hz.
String formatHz(double hz) {
  if (hz >= 1000) {
    final k = hz / 1000;
    return '${k.toStringAsFixed(k == k.roundToDouble() ? 0 : (k * 10 == (k * 10).roundToDouble() ? 1 : 2))}k';
  }
  return hz == hz.roundToDouble() ? '${hz.round()}' : hz.toStringAsFixed(hz * 10 == (hz * 10).roundToDouble() ? 1 : 2);
}
