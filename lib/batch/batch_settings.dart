import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../player/audio_engine.dart';

/// 여러 파일 처리 설정: 프리셋·노이즈 억제·형식·저장 위치. 설정 저장소(`batch_settings`)에 JSON으로 두어 다음에도 이어지고,
/// 저장소가 없으면(테스트) 메모리에만 둔다.
class BatchSettings extends ChangeNotifier {
  BatchSettings([this._prefs]) {
    _read();
  }

  static const prefsKey = 'batch_settings';

  /// 필터 없이 형식만 바꾸는 "프리셋" id.
  static const convertOnly = 'none';

  /// 처음 고르는 프리셋 (말소리를 팟캐스트 음량으로).
  static const defaultPreset = 'podcast';

  static const defaultSuffix = '-processed';

  final SharedPreferences? _prefs;

  String _presetId = defaultPreset;
  bool _noise = true;
  double _strength = 0.5;
  ExportFormat _format = ExportFormat.wav;
  int _bits = 24;
  int _sampleRate = 0;
  String? _folder;
  String _suffix = defaultSuffix;

  /// 고른 프리셋 id (기본 프리셋 또는 내 프리셋의 이름, [convertOnly]).
  String get presetId => _presetId;

  /// 노이즈 억제를 건다 (파일마다 가장 조용한 곳을 노이즈로 잰다).
  bool get noise => _noise;
  double get strength => _strength;
  ExportFormat get format => _format;

  /// WAV 16·24·32(float), FLAC 16·24.
  int get bits => _bits;

  /// 0이면 원본 그대로.
  int get sampleRate => _sampleRate;

  /// 결과를 모을 폴더 (null = 원본마다 같은 폴더).
  String? get folder => _folder;

  /// 결과 파일 이름에서 원본 이름 뒤에 붙일 말 (비어도 된다 — 같은 이름이 있으면 번호를 붙인다).
  String get suffix => _suffix;

  set presetId(String v) => _set(() => _presetId = v, v != _presetId);
  set noise(bool v) => _set(() => _noise = v, v != _noise);
  set strength(double v) =>
      _set(() => _strength = v.clamp(0.0, 1.0), v != _strength);
  set format(ExportFormat v) => _set(() {
    _format = v;
    // FLAC에는 32비트 float가 없다.
    if (v == ExportFormat.flac && _bits == 32) _bits = 24;
  }, v != _format);
  set bits(int v) => _set(() => _bits = v, v != _bits);
  set sampleRate(int v) => _set(() => _sampleRate = v, v != _sampleRate);
  set folder(String? v) => _set(() => _folder = v, v != _folder);
  set suffix(String v) => _set(() => _suffix = v, v != _suffix);

  void _set(VoidCallback change, bool changed) {
    if (!changed) return;
    change();
    notifyListeners();
    _prefs?.setString(
      prefsKey,
      jsonEncode({
        'preset': _presetId,
        'noise': _noise,
        'strength': _strength,
        'format': _format.name,
        'bits': _bits,
        'rate': _sampleRate,
        'folder': _folder,
        'suffix': _suffix,
      }),
    );
  }

  void _read() {
    final raw = _prefs?.getString(prefsKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (m['preset'] case final String v when v.isNotEmpty) _presetId = v;
      if (m['noise'] case final bool v) _noise = v;
      if (m['strength'] case final num v) {
        _strength = v.toDouble().clamp(0.0, 1.0);
      }
      if (m['format'] case final String v) {
        _format = ExportFormat.values.firstWhere(
          (f) => f.name == v,
          orElse: () => _format,
        );
      }
      if (m['bits'] case final int v when const [16, 24, 32].contains(v)) {
        _bits = v;
      }
      if (_format == ExportFormat.flac && _bits == 32) _bits = 24;
      if (m['rate'] case final int v when v >= 0) _sampleRate = v;
      if (m['folder'] case final String v when v.isNotEmpty) _folder = v;
      if (m['suffix'] case final String v) _suffix = v;
    } on FormatException {
      // 깨진 값은 기본으로.
    } on TypeError {
      // 같은 키에 다른 모양의 값.
    }
  }
}
