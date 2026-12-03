import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'filter_model.dart';

/// 사용자가 만든 필터 프리셋 목록. 설정 저장소(`filter_presets`)에 JSON으로 두고, 저장소가 없으면(테스트) 메모리에만 둔다.
/// 이름이 같으면 덮어쓴다. 이름은 앞뒤 공백을 떼고 비어 있으면 저장하지 않는다.
class UserPresets extends ChangeNotifier {
  UserPresets([this._prefs]) {
    _presets = _read();
  }

  static const prefsKey = 'filter_presets';
  static const maxCount = 50;
  static const maxNameLength = 40;

  final SharedPreferences? _prefs;
  late List<FilterPreset> _presets;

  List<FilterPreset> get presets => List.unmodifiable(_presets);

  bool contains(String name) => _presets.any((p) => p.id == name.trim());

  /// [preset]을 [name]으로 저장한다. 이름이 비었거나 목록이 가득 찼으면(덮어쓰기가 아닌 새 이름일 때) false.
  Future<bool> save(String name, FilterPreset preset) async {
    final n = name.trim();
    if (n.isEmpty) return false;
    final id = n.length > maxNameLength ? n.substring(0, maxNameLength) : n;
    final i = _presets.indexWhere((p) => p.id == id);
    final named = FilterPreset(id, noise: preset.noise, stages: preset.stages);
    if (i >= 0) {
      _presets[i] = named;
    } else {
      if (_presets.length >= maxCount) return false;
      _presets.add(named);
    }
    notifyListeners();
    await _write();
    return true;
  }

  Future<void> delete(String name) async {
    final before = _presets.length;
    _presets.removeWhere((p) => p.id == name);
    if (_presets.length == before) return;
    notifyListeners();
    await _write();
  }

  List<FilterPreset> _read() {
    final raw = _prefs?.getString(prefsKey);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return [for (final j in list) ?_fromJson(j)];
    } on FormatException {
      return [];
    }
  }

  Future<void> _write() async => _prefs?.setString(prefsKey, jsonEncode([for (final p in _presets) _toJson(p)]));

  static Map<String, Object> _toJson(FilterPreset p) => {
        'name': p.id,
        'noise': p.noise,
        'stages': {
          for (final e in p.stages.entries) e.key.name: e.value,
        },
      };

  /// 깨졌거나 모르는 단계가 섞여 있어도 읽을 수 있는 만큼만 살린다.
  static FilterPreset? _fromJson(Object? j) {
    if (j is! Map) return null;
    final name = j['name'], noise = j['noise'], stages = j['stages'];
    if (name is! String || name.trim().isEmpty || stages is! Map) return null;
    final out = <FilterKind, Map<String, double>>{};
    for (final k in FilterKind.values) {
      final v = stages[k.name];
      if (v is! Map) continue;
      out[k] = {
        for (final p in filterParams[k]!)
          p.key: v[p.key] is num ? p.clamp((v[p.key] as num).toDouble()) : p.initial,
      };
    }
    return FilterPreset(name, noise: noise == true, stages: out);
  }
}
