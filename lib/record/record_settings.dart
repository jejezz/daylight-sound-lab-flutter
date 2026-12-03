import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 녹음 설정: 고른 입력 장치와 저장 폴더. 설정 저장소(`record_settings`)에 JSON으로 두어 다음에도 이어지고,
/// 저장소가 없으면(테스트) 메모리에만 둔다. 둘 다 null이면 기본(기본 입력 장치, 문서 폴더/앱 이름).
class RecordSettings extends ChangeNotifier {
  RecordSettings([this._prefs]) {
    _read();
  }

  static const prefsKey = 'record_settings';

  final SharedPreferences? _prefs;

  String? _deviceId;
  String? _folder;

  /// 고른 입력 장치 id (null = 운영체제 기본 장치).
  String? get deviceId => _deviceId;

  /// 녹음 파일을 둘 폴더 (null = 문서 폴더 아래 앱 이름 폴더).
  String? get folder => _folder;

  set deviceId(String? v) => _set(() => _deviceId = v, v != _deviceId);
  set folder(String? v) => _set(() => _folder = v, v != _folder);

  void _set(VoidCallback change, bool changed) {
    if (!changed) return;
    change();
    notifyListeners();
    _prefs?.setString(prefsKey, jsonEncode({'device': _deviceId, 'folder': _folder}));
  }

  void _read() {
    final raw = _prefs?.getString(prefsKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final device = m['device'], folder = m['folder'];
      _deviceId = device is String && device.isNotEmpty ? device : null;
      _folder = folder is String && folder.isNotEmpty ? folder : null;
    } on FormatException {
      // 깨진 값은 기본으로.
    } on TypeError {
      // 같은 키에 다른 모양의 값.
    }
  }
}
