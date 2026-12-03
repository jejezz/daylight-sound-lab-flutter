import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// 사용자가 고른 시간 구간 (파일 전체를 0..1로 본 비율). 파형·스펙트로그램이 같이 보여 준다.
/// 구간 반복은 이 구간 안에서만 돈다.
class SelectionRange extends ChangeNotifier {
  /// 이보다 좁게 끌면 선택이 아니라 실수로 보고 지운다.
  static const minFraction = 1e-6;

  double? _start, _end;
  bool _loop = false;
  bool _snap = true;

  bool get isEmpty => _start == null;
  double get start => _start ?? 0;
  double get end => _end ?? 0;
  double get length => end - start;
  bool get loop => _loop;

  /// 끌기를 마치면 양 끝을 가까운 0점 교차로 옮긴다 (반복·잘라 내보내기에서 딸깍 소리가 나지 않게). 맞추는 일은 화면이 엔진에 묻는다.
  bool get snap => _snap;
  set snap(bool v) {
    if (v == _snap) return;
    _snap = v;
    notifyListeners();
  }

  /// 두 지점 사이를 고른다 (순서는 상관없다).
  void set(double a, double b) {
    final lo = a < b ? a : b, hi = a < b ? b : a;
    final s = lo.clamp(0.0, 1.0), e = hi.clamp(0.0, 1.0);
    if (e - s < minFraction) {
      clear();
      return;
    }
    if (s == _start && e == _end) return;
    _start = s;
    _end = e;
    notifyListeners();
  }

  void clear() {
    if (_start == null && !_loop) return;
    _start = null;
    _end = null;
    _loop = false;
    notifyListeners();
  }

  set loop(bool v) {
    if (v == _loop) return;
    _loop = v;
    notifyListeners();
  }

  bool contains(double f) => !isEmpty && f >= start && f <= end;
}

/// 선택 구간 표시 색. 파형·스펙트로그램(테마의 주 색)과 겹쳐 보여도 구분되도록 주 색과 다른 호박색을 쓴다.
Color selectionColor(Brightness brightness) =>
    brightness == Brightness.dark ? const Color(0xFFFFB300) : const Color(0xFFD35400);
