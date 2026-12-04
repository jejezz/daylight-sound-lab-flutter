import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// 필터 단계의 종류. 순서가 곧 거는 순서다 (DC 제거 → 게인 → EQ → 디에서 → 컴프레서 → 리미터 → 정규화 → 페이드;
/// 노이즈 억제는 따로 맨 앞). 저장은 이름으로 하므로 중간에 더해도 옛 프리셋이 그대로 읽힌다.
///
/// 정규화·페이드는 **이펙트**([isEffect])다: 파일 전체를 보고 걸므로 재생 미리듣기에는 넣지 않고 [변경 저장]으로만 들어간다.
/// 저장(프리셋·보관함)은 다른 단계와 같이 이름으로 한다.
enum FilterKind {
  dcRemove,
  aiDenoise,
  gain,
  highPass,
  lowPass,
  lowShelf,
  highShelf,
  tilt,
  bandPass,
  notch,
  humRemove,
  peak,
  deEsser,
  gate,
  compressor,
  limiter,
  normalizePeak,
  normalizeLoudness,
  fade;

  bool get isEffect => index >= FilterKind.normalizePeak.index;

  /// 두 정규화는 함께 켜지 않는다.
  bool get isNormalize => this == normalizePeak || this == normalizeLoudness;
}

/// 값의 단위. 화면 표기와 슬라이더 모양을 정한다.
enum ParamUnit { hz, db, ms, ratio, q, order, sec, lufs, percent, count, expandRatio, dbtp }

/// 필터 값 하나의 범위와 기본값.
@immutable
class ParamSpec {
  const ParamSpec(this.key, this.unit, this.min, this.max, this.initial, {this.log = false});

  final String key;
  final ParamUnit unit;
  final double min, max, initial;

  /// 슬라이더를 로그 눈금으로 (주파수·시간처럼 배수로 느끼는 값).
  final bool log;

  double clamp(double v) => v.clamp(min, max).toDouble();

  /// 값 → 슬라이더 위치(0..1).
  double toUnit(double v) {
    final c = clamp(v);
    if (log) return math.log(c / min) / math.log(max / min);
    return (c - min) / (max - min);
  }

  /// 슬라이더 위치(0..1) → 값 (차수는 2의 배수로, 나머지는 보기 좋게 반올림).
  double fromUnit(double t) {
    final x = t.clamp(0.0, 1.0);
    final v = log ? min * math.pow(max / min, x) : min + (max - min) * x;
    return _tidy(v);
  }

  double _tidy(double v) {
    switch (unit) {
      case ParamUnit.order:
        return (v / 2).round() * 2.0;
      case ParamUnit.hz:
        // 100 Hz 아래는 0.1 Hz까지 (험 기본 주파수는 50/60에서 조금 어긋나 있다).
        return v >= 1000 ? (v / 10).round() * 10.0 : (v < 100 ? (v * 10).round() / 10 : v.roundToDouble());
      case ParamUnit.ms:
        return v >= 100 ? v.roundToDouble() : (v * 10).round() / 10;
      case ParamUnit.q:
      case ParamUnit.ratio:
      case ParamUnit.expandRatio:
      case ParamUnit.sec:
        return (v * 10).round() / 10;
      case ParamUnit.count:
        return v.roundToDouble();
      case ParamUnit.db:
      case ParamUnit.dbtp:
        return (v * 10).round() / 10;
      case ParamUnit.lufs:
        return (v * 2).round() / 2;
      case ParamUnit.percent:
        return v.roundToDouble();
    }
  }

  /// 화면에 보일 값: "80 Hz", "1.2 kHz", "−18 dB", "3:1", "24 dB/oct".
  String format(double v) {
    switch (unit) {
      case ParamUnit.hz:
        return v >= 1000 ? '${_trim(v / 1000)} kHz' : (v < 100 ? '${_trim(v)} Hz' : '${v.round()} Hz');
      case ParamUnit.db:
        return '${_trim(v).replaceFirst('-', '−')} dB';
      // 트루 피크(샘플 사이 봉우리까지 본 값).
      case ParamUnit.dbtp:
        return '${_trim(v).replaceFirst('-', '−')} dBTP';
      case ParamUnit.ms:
        return '${_trim(v)} ms';
      case ParamUnit.ratio:
        return '${_trim(v)}:1';
      case ParamUnit.q:
        return 'Q ${_trim(v)}';
      case ParamUnit.order:
        return '${(v / 2 * 12).round()} dB/oct';
      case ParamUnit.sec:
        return '${_trim(v)} s';
      case ParamUnit.lufs:
        return '${_trim(v).replaceFirst('-', '−')} LUFS';
      case ParamUnit.percent:
        return '${v.round()}%';
      case ParamUnit.count:
        return '${v.round()}';
      // 익스팬더는 문턱 아래 1 dB를 ratio dB로 넓힌다: "1:4".
      case ParamUnit.expandRatio:
        return '1:${_trim(v)}';
    }
  }

  static String _trim(double v) {
    final s = v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }
}

/// 단계별 값 목록 (화면의 슬라이더 순서).
const Map<FilterKind, List<ParamSpec>> filterParams = {
  // 값 없음: 켜면 0 Hz 치우침만 없앤다 (2 Hz 한 극 하이패스).
  FilterKind.dcRemove: [],
  // RNNoise(말소리 모델): 프로파일 없이 말소리만 남긴다. amount는 모델 출력의 비율(나머지는 같은 지연의 원음).
  FilterKind.aiDenoise: [ParamSpec('amount', ParamUnit.percent, 0, 100, 100)],
  FilterKind.gain: [ParamSpec('gain', ParamUnit.db, -24, 24, 3)],
  FilterKind.highPass: [ParamSpec('freq', ParamUnit.hz, 20, 2000, 80, log: true), ParamSpec('order', ParamUnit.order, 2, 8, 4)],
  FilterKind.lowPass: [ParamSpec('freq', ParamUnit.hz, 1000, 20000, 12000, log: true), ParamSpec('order', ParamUnit.order, 2, 8, 4)],
  // 셸프: 주파수에서 이득의 절반, 멀어지면 전부.
  FilterKind.lowShelf: [ParamSpec('freq', ParamUnit.hz, 40, 1000, 200, log: true), ParamSpec('gain', ParamUnit.db, -12, 12, -3)],
  FilterKind.highShelf: [ParamSpec('freq', ParamUnit.hz, 1000, 16000, 8000, log: true), ParamSpec('gain', ParamUnit.db, -12, 12, 3)],
  // 축 위는 +gain/2, 아래는 −gain/2 (+면 밝게).
  FilterKind.tilt: [ParamSpec('freq', ParamUnit.hz, 200, 5000, 1000, log: true), ParamSpec('gain', ParamUnit.db, -12, 12, 3)],
  FilterKind.bandPass: [ParamSpec('freq', ParamUnit.hz, 100, 8000, 1000, log: true), ParamSpec('q', ParamUnit.q, 0.3, 20, 1, log: true)],
  FilterKind.notch: [ParamSpec('freq', ParamUnit.hz, 20, 2000, 50, log: true), ParamSpec('q', ParamUnit.q, 2, 60, 20, log: true)],
  // 기본 주파수와 그 배음마다 같은 Q의 노치. 기본 주파수는 [자동으로 찾기]가 파일에서 잰다.
  FilterKind.humRemove: [
    ParamSpec('freq', ParamUnit.hz, 40, 70, 50),
    ParamSpec('harmonics', ParamUnit.count, 1, 12, 8),
    ParamSpec('q', ParamUnit.q, 5, 100, 30, log: true),
  ],
  FilterKind.peak: [
    ParamSpec('freq', ParamUnit.hz, 50, 12000, 1000, log: true),
    ParamSpec('q', ParamUnit.q, 0.3, 10, 1, log: true),
    ParamSpec('gain', ParamUnit.db, -12, 12, 3),
  ],
  // 치찰음 대역의 레벨이 문턱을 넘은 만큼(최대 reduction) 그 위를 순간적으로 내린다.
  FilterKind.deEsser: [
    ParamSpec('freq', ParamUnit.hz, 3000, 12000, 6000, log: true),
    ParamSpec('threshold', ParamUnit.db, -60, 0, -30),
    ParamSpec('reduction', ParamUnit.db, 0, 18, 6),
  ],
  // 문턱 아래(말 사이)를 비율만큼 넓혀 더 조용하게, 최대 reduction까지. 비율이 크면 게이트.
  FilterKind.gate: [
    ParamSpec('threshold', ParamUnit.db, -80, -10, -50),
    ParamSpec('ratio', ParamUnit.expandRatio, 1, 20, 4, log: true),
    ParamSpec('reduction', ParamUnit.db, 0, 60, 20),
    ParamSpec('attack', ParamUnit.ms, 0.5, 50, 1, log: true),
    ParamSpec('hold', ParamUnit.ms, 0, 500, 50),
    ParamSpec('release', ParamUnit.ms, 10, 2000, 150, log: true),
  ],
  FilterKind.compressor: [
    ParamSpec('threshold', ParamUnit.db, -60, 0, -18),
    ParamSpec('ratio', ParamUnit.ratio, 1, 20, 3, log: true),
    ParamSpec('attack', ParamUnit.ms, 1, 100, 10, log: true),
    ParamSpec('release', ParamUnit.ms, 20, 1000, 120, log: true),
    ParamSpec('knee', ParamUnit.db, 0, 24, 6),
    ParamSpec('makeup', ParamUnit.db, 0, 24, 0),
  ],
  FilterKind.limiter: [ParamSpec('ceiling', ParamUnit.dbtp, -12, 0, -1), ParamSpec('release', ParamUnit.ms, 10, 500, 100, log: true)],
  // 가장 큰 표본을 목표 dBFS로.
  FilterKind.normalizePeak: [ParamSpec('target', ParamUnit.db, -12, 0, -1)],
  // 통합 음량(BS.1770)을 목표 LUFS로: −16 팟캐스트·스트리밍, −23 방송(EBU R128). 엔진이 피크를 −1 dBFS 아래로 묶는다.
  FilterKind.normalizeLoudness: [ParamSpec('target', ParamUnit.lufs, -36, -6, -16)],
  FilterKind.fade: [ParamSpec('in', ParamUnit.sec, 0, 10, 0.5), ParamSpec('out', ParamUnit.sec, 0, 10, 1)],
};

/// 엔진에 넘기는 필터 한 단계.
@immutable
class FilterStage {
  const FilterStage(this.kind, this.values);

  final FilterKind kind;

  /// [filterParams]의 key → 값.
  final Map<String, double> values;

  double operator [](String key) => values[key] ?? filterParams[kind]!.firstWhere((p) => p.key == key).initial;

  /// 기록에 적을 짧은 설명: "하이패스 80 Hz" 같은 값 요약 (이름은 화면이 붙인다). 값이 없는 단계는 빈 문자열.
  String get summary {
    final specs = filterParams[kind]!;
    String f(String key) => specs.firstWhere((p) => p.key == key).format(this[key]);
    switch (kind) {
      case FilterKind.dcRemove:
        return '';
      case FilterKind.gain:
        return f('gain');
      case FilterKind.aiDenoise:
        return f('amount');
      case FilterKind.lowShelf:
      case FilterKind.highShelf:
      case FilterKind.tilt:
        return '${f('freq')} · ${f('gain')}';
      case FilterKind.deEsser:
        return '${f('freq')} · ${f('threshold')}';
      case FilterKind.humRemove:
        return '${f('freq')} ×${f('harmonics')}';
      case FilterKind.gate:
        return '${f('threshold')} · ${f('ratio')}';
      case FilterKind.highPass:
      case FilterKind.lowPass:
        return '${f('freq')} · ${f('order')}';
      case FilterKind.bandPass:
      case FilterKind.notch:
        return '${f('freq')} · ${f('q')}';
      case FilterKind.peak:
        return '${f('freq')} · ${f('gain')}';
      case FilterKind.compressor:
        return '${f('threshold')} · ${f('ratio')}';
      case FilterKind.limiter:
      case FilterKind.normalizePeak:
      case FilterKind.normalizeLoudness:
        return f(kind == FilterKind.limiter ? 'ceiling' : 'target');
      case FilterKind.fade:
        return '${f('in')} / ${f('out')}';
    }
  }
}

class _StageState {
  _StageState(this.kind) : values = {for (final p in filterParams[kind]!) p.key: p.initial};

  final FilterKind kind;
  bool enabled = false;
  final Map<String, double> values;
}

/// 프리셋: 어떤 단계를 어떤 값으로 켜는가 (나머지는 꺼진다). 노이즈 억제는 [noise]로 켠다.
@immutable
class FilterPreset {
  const FilterPreset(this.id, {this.noise = false, this.stages = const {}});

  final String id;
  final bool noise;
  final Map<FilterKind, Map<String, double>> stages;
}

const filterPresets = <FilterPreset>[
  FilterPreset(
    'voice',
    noise: true,
    stages: {
      FilterKind.highPass: {'freq': 80, 'order': 4},
      FilterKind.compressor: {'threshold': -18, 'ratio': 3, 'attack': 10, 'release': 120, 'knee': 6, 'makeup': 3},
      FilterKind.limiter: {'ceiling': -1, 'release': 100},
    },
  ),
  FilterPreset(
    'hum50',
    stages: {
      FilterKind.humRemove: {'freq': 50, 'harmonics': 8, 'q': 30},
      FilterKind.highPass: {'freq': 50, 'order': 2},
    },
  ),
  FilterPreset(
    'hum60',
    stages: {
      FilterKind.humRemove: {'freq': 60, 'harmonics': 8, 'q': 30},
      FilterKind.highPass: {'freq': 50, 'order': 2},
    },
  ),
  FilterPreset(
    'radio',
    stages: {
      FilterKind.highPass: {'freq': 300, 'order': 4},
      FilterKind.lowPass: {'freq': 3400, 'order': 4},
      FilterKind.compressor: {'threshold': -20, 'ratio': 4, 'attack': 5, 'release': 100, 'knee': 3, 'makeup': 4},
      FilterKind.limiter: {'ceiling': -1, 'release': 100},
    },
  ),
  FilterPreset(
    'muffled',
    stages: {
      FilterKind.lowPass: {'freq': 2000, 'order': 4},
    },
  ),
  FilterPreset(
    'level',
    stages: {
      FilterKind.compressor: {'threshold': -24, 'ratio': 4, 'attack': 10, 'release': 200, 'knee': 6, 'makeup': 6},
      FilterKind.limiter: {'ceiling': -1, 'release': 100},
    },
  ),
  // 말소리를 또렷하게: 치우침·웅웅거림을 걷고, 탁한 저음을 덜고 발음 대역(3 kHz)을 살린 뒤 치찰음을 누르고 고르게 맞춘다.
  FilterPreset(
    'voiceEnhance',
    noise: true,
    stages: {
      FilterKind.dcRemove: {},
      FilterKind.highPass: {'freq': 80, 'order': 4},
      FilterKind.lowShelf: {'freq': 200, 'gain': -3},
      FilterKind.peak: {'freq': 3000, 'q': 1, 'gain': 3},
      FilterKind.deEsser: {'freq': 6000, 'threshold': -30, 'reduction': 6},
      FilterKind.compressor: {'threshold': -20, 'ratio': 3, 'attack': 10, 'release': 150, 'knee': 6, 'makeup': 0},
      FilterKind.normalizeLoudness: {'target': -16},
    },
  ),
  // AI 노이즈 제거로 말소리만 남기고(프로파일이 필요 없어 노이즈만 있는 곳이 없는 파일에도 된다) 고르게 맞춘다.
  FilterPreset(
    'voiceAi',
    stages: {
      FilterKind.dcRemove: {},
      FilterKind.aiDenoise: {'amount': 100},
      FilterKind.highPass: {'freq': 80, 'order': 4},
      FilterKind.compressor: {'threshold': -20, 'ratio': 3, 'attack': 10, 'release': 150, 'knee': 6, 'makeup': 0},
      FilterKind.normalizeLoudness: {'target': -16},
    },
  ),
  // 말소리 녹음을 팟캐스트·스트리밍 음량(−16 LUFS)으로 맞추고 앞뒤를 부드럽게.
  FilterPreset(
    'podcast',
    noise: true,
    stages: {
      FilterKind.highPass: {'freq': 80, 'order': 4},
      FilterKind.compressor: {'threshold': -20, 'ratio': 3, 'attack': 10, 'release': 150, 'knee': 6, 'makeup': 0},
      FilterKind.normalizeLoudness: {'target': -16},
      FilterKind.fade: {'in': 0.3, 'out': 0.5},
    },
  ),
];

/// 필터 체인 설정: 단계마다 켬/끔과 값. 거는 순서는 [FilterKind] 순서로 고정이다.
class FilterSettings extends ChangeNotifier {
  final _stages = {for (final k in FilterKind.values) k: _StageState(k)};

  bool isEnabled(FilterKind k) => _stages[k]!.enabled;

  double value(FilterKind k, String key) => _stages[k]!.values[key]!;

  /// 켜진 단계가 하나라도 있는가 (노이즈 억제는 따로 센다).
  bool get anyEnabled => _stages.values.any((s) => s.enabled);

  void setEnabled(FilterKind k, bool on) {
    if (_stages[k]!.enabled == on) return;
    _stages[k]!.enabled = on;
    // 정규화는 하나만: 다른 쪽을 끈다.
    if (on && k.isNormalize) {
      for (final other in FilterKind.values) {
        if (other != k && other.isNormalize) _stages[other]!.enabled = false;
      }
    }
    notifyListeners();
  }

  void setValue(FilterKind k, String key, double v) {
    final spec = filterParams[k]!.firstWhere((p) => p.key == key);
    final next = spec.clamp(v);
    if (_stages[k]!.values[key] == next) return;
    _stages[k]!.values[key] = next;
    notifyListeners();
  }

  /// 켜진 필터 단계(이펙트 제외)를 거는 순서대로. 엔진의 필터 체인·미리듣기에 넘긴다.
  List<FilterStage> stages() => [
    for (final k in FilterKind.values)
      if (!k.isEffect && _stages[k]!.enabled) FilterStage(k, Map.unmodifiable(_stages[k]!.values)),
  ];

  /// 켜진 이펙트(정규화·페이드). [변경 저장]에서만 건다.
  List<FilterStage> effects() => [
    for (final k in FilterKind.values)
      if (k.isEffect && _stages[k]!.enabled) FilterStage(k, Map.unmodifiable(_stages[k]!.values)),
  ];

  /// 프리셋의 단계를 켜고 값을 넣는다 (나머지는 끈다). 노이즈 억제는 호출한 쪽이 [FilterPreset.noise]로 처리한다.
  /// 정규화가 둘 다 들어 있으면 음량 정규화만 켠다.
  void applyPreset(FilterPreset preset) {
    final both = preset.stages.containsKey(FilterKind.normalizePeak) && preset.stages.containsKey(FilterKind.normalizeLoudness);
    for (final k in FilterKind.values) {
      final s = _stages[k]!;
      final given = preset.stages[k];
      s.enabled = given != null && !(both && k == FilterKind.normalizePeak);
      for (final p in filterParams[k]!) {
        s.values[p.key] = given?[p.key] ?? p.initial;
      }
    }
    notifyListeners();
  }

  /// 지금 켜진 단계와 값을 프리셋으로 찍어 둔다 ([noise]는 노이즈 억제를 켤지).
  FilterPreset snapshot(String id, {required bool noise}) => FilterPreset(
    id,
    noise: noise,
    stages: {
      for (final k in FilterKind.values)
        if (_stages[k]!.enabled) k: Map.of(_stages[k]!.values),
    },
  );

  /// 모두 끄고 기본값으로.
  void reset() => applyPreset(const FilterPreset('none'));
}
