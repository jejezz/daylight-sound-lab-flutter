import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'spectrogram.dart';
import 'view_range.dart';

/// 스펙트로그램 보기 설정: 주파수 축(선형·로그), FFT 창 길이(자동 또는 고정), 창 함수.
/// 설정 저장소(`spectrogram_options`)에 JSON으로 두어 다음에 열 때도 이어지고, 저장소가 없으면(테스트) 메모리에만 둔다.
class SpectrogramOptions extends ChangeNotifier {
  SpectrogramOptions([this._prefs]) {
    _read();
  }

  static const prefsKey = 'spectrogram_options';

  /// 고를 수 있는 FFT 창 길이. 길수록 주파수는 곱고 시간은 뭉개진다.
  static const fftSizes = [512, 1024, 2048, 4096, 8192, 16384];

  final SharedPreferences? _prefs;

  FreqScale _scale = FreqScale.linear;
  int? _fftSize;
  SpectrogramWindow _window = SpectrogramWindow.hann;

  FreqScale get scale => _scale;

  /// null이면 자동 (주파수 배율에 따라 2048 → 16384).
  int? get fftSize => _fftSize;
  SpectrogramWindow get window => _window;

  /// 미리 계산해 둔 전체 격자(Hann 2048)와 다르게 재야 하는가.
  bool get customAnalysis => _fftSize != null || _window != SpectrogramWindow.hann;

  set scale(FreqScale v) => _set(() => _scale = v, v != _scale);
  set fftSize(int? v) => _set(() => _fftSize = v, v != _fftSize && (v == null || fftSizes.contains(v)));
  set window(SpectrogramWindow v) => _set(() => _window = v, v != _window);

  void _set(VoidCallback change, bool changed) {
    if (!changed) return;
    change();
    notifyListeners();
    _prefs?.setString(prefsKey, jsonEncode({'scale': _scale.name, 'fft': _fftSize, 'window': _window.name}));
  }

  void _read() {
    final raw = _prefs?.getString(prefsKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _scale = FreqScale.values.asNameMap()[m['scale']] ?? FreqScale.linear;
      final fft = m['fft'];
      _fftSize = fft is int && fftSizes.contains(fft) ? fft : null;
      _window = SpectrogramWindow.values.asNameMap()[m['window']] ?? SpectrogramWindow.hann;
    } on FormatException {
      // 깨진 값은 기본으로.
    } on TypeError {
      // 같은 키에 다른 모양의 값.
    }
  }
}
