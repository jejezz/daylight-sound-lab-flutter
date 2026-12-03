import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// 파형과 스펙트로그램이 함께 보는 확대 범위. 시간 축은 파일 전체를 0..1로 본 [start, start+span]이고,
/// 주파수 축은 0 Hz..나이퀴스트를 0..1로 본 [freqLo, freqHi]다. 배율 1.0이 가장 멀리 본 것(전체)이다.
class ViewRange extends ChangeNotifier {
  ViewRange({required this.durationSec, required this.sampleRate});

  /// 파일 길이(초)와 샘플레이트. 가장 가까이 볼 수 있는 폭(약 [minFrames]프레임)을 정한다.
  final double durationSec;
  final int sampleRate;

  /// 시간 축에서 한 화면에 담을 가장 작은 프레임 수 (샘플 하나하나가 보이는 정도).
  static const minFrames = 48;

  /// 주파수 축의 가장 큰 배율.
  static const maxFreqZoom = 128.0;

  double _start = 0, _span = 1;
  double _freqLo = 0, _freqHi = 1;

  double get start => _start;
  double get span => _span;
  double get end => _start + _span;
  double get freqLo => _freqLo;
  double get freqHi => _freqHi;
  double get freqSpan => _freqHi - _freqLo;

  /// 시간 배율 (1.0 = 전체).
  double get zoom => 1 / _span;

  /// 주파수 배율 (1.0 = 0 Hz..나이퀴스트 전부).
  double get freqZoom => 1 / freqSpan;

  double get totalFrames => durationSec * sampleRate;

  /// 가장 큰 시간 배율.
  double get maxZoom => math.max(1.0, totalFrames / minFrames);

  bool get isDefault => _span == 1 && freqSpan == 1;

  /// 화면 안 비율 [anchor](0=왼쪽 끝, 1=오른쪽 끝)의 지점을 고정하고 [factor]배 확대한다 (1보다 작으면 축소).
  void zoomTime(double factor, {double anchor = 0.5}) {
    if (factor <= 0 || !factor.isFinite) return;
    final fixed = _start + anchor.clamp(0.0, 1.0) * _span;
    final span = (_span / factor).clamp(1 / maxZoom, 1.0);
    _setTime(fixed - anchor.clamp(0.0, 1.0) * span, span);
  }

  /// 화면 폭의 [fraction]만큼 옮긴다 (양수 = 뒤로).
  void panTime(double fraction) => _setTime(_start + fraction * _span, _span);

  /// 시작 위치를 직접 정한다 (스크롤 막대).
  void setStart(double start) => _setTime(start, _span);

  /// [fraction] 지점이 화면 가운데에 오게 한다.
  void centerOn(double fraction) => _setTime(fraction - _span / 2, _span);

  /// 재생 위치 [fraction]이 화면 오른쪽 끝을 넘어갔을 때 그 지점부터 다시 보인다 (왼쪽 10% 지점).
  void pageTo(double fraction) => _setTime(fraction - _span * 0.1, _span);

  bool contains(double fraction) => fraction >= _start && fraction <= end;

  /// 화면 안 비율 [anchor](0=아래쪽 끝=낮은 주파수, 1=위쪽 끝)의 지점을 고정하고 주파수를 [factor]배 확대한다.
  void zoomFreq(double factor, {double anchor = 0.5}) {
    if (factor <= 0 || !factor.isFinite) return;
    final a = anchor.clamp(0.0, 1.0);
    final fixed = _freqLo + a * freqSpan;
    final span = (freqSpan / factor).clamp(1 / maxFreqZoom, 1.0);
    _setFreq(fixed - a * span, span);
  }

  /// 화면 높이의 [fraction]만큼 옮긴다 (양수 = 위로, 높은 주파수 쪽).
  void panFreq(double fraction) => _setFreq(_freqLo + fraction * freqSpan, freqSpan);

  void reset() {
    if (isDefault) return;
    _start = 0;
    _span = 1;
    _freqLo = 0;
    _freqHi = 1;
    notifyListeners();
  }

  void resetTime() => _setTime(0, 1);

  void resetFreq() => _setFreq(0, 1);

  void _setTime(double start, double span) {
    final s = start.clamp(0.0, 1.0 - span);
    if (s == _start && span == _span) return;
    _start = s;
    _span = span;
    notifyListeners();
  }

  void _setFreq(double lo, double span) {
    final l = lo.clamp(0.0, 1.0 - span);
    if (l == _freqLo && l + span == _freqHi) return;
    _freqLo = l;
    _freqHi = l + span;
    notifyListeners();
  }
}
