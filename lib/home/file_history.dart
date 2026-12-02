import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 오디오로 여는 파일 확장자 (소문자, 점 없이). 엔진(symphonia 0.6, `all` 기능)이 읽는 형식에 맞춘다:
/// Opus·WMA는 symphonia가 디코딩하지 못해 뺐다.
const kAudioExtensions = {'wav', 'mp3', 'flac', 'ogg', 'oga', 'm4a', 'aac', 'aif', 'aiff', 'caf'};

bool isAudioPath(String path) {
  final ext = p.extension(path).toLowerCase();
  return ext.length > 1 && kAudioExtensions.contains(ext.substring(1));
}

/// History에 남은 한 줄: 파일 경로와 마지막으로 연 때.
@immutable
class HistoryEntry {
  const HistoryEntry(this.path, this.openedAt);

  final String path;
  final DateTime openedAt;

  Map<String, Object> toJson() => {'path': path, 'openedAt': openedAt.millisecondsSinceEpoch};

  static HistoryEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final path = json['path'], at = json['openedAt'];
    if (path is! String || at is! int) return null;
    return HistoryEntry(path, DateTime.fromMillisecondsSinceEpoch(at));
  }

  @override
  bool operator ==(Object other) => other is HistoryEntry && other.path == path && other.openedAt == openedAt;

  @override
  int get hashCode => Object.hash(path, openedAt);
}

/// 홈 화면의 History: 연(끌어다 놓거나 고른) 오디오 파일 목록. 최신순, 같은 파일은 한 줄, 최대 [limit]줄.
/// 설정 저장소(`file_history`)에 JSON으로 둔다. 사라진 파일도 지우지 않고 남긴다 — 화면이 "없음"으로 표시한다.
class FileHistory extends ChangeNotifier {
  FileHistory(this._prefs, {this.limit = 50, DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _entries = _read();
  }

  static const prefsKey = 'file_history';

  final SharedPreferences _prefs;
  final int limit;
  final DateTime Function() _clock;
  late List<HistoryEntry> _entries;

  List<HistoryEntry> get entries => List.unmodifiable(_entries);

  bool get isEmpty => _entries.isEmpty;

  /// [paths]를 이 순서대로 맨 위에 올린다 (이미 있으면 옮긴다). 첫 경로가 맨 위다.
  Future<void> addAll(List<String> paths) async {
    if (paths.isEmpty) return;
    final now = _clock();
    final added = <HistoryEntry>[];
    for (final path in paths) {
      final normalized = p.normalize(path);
      if (added.any((e) => p.equals(e.path, normalized))) continue;
      added.add(HistoryEntry(normalized, now));
    }
    _entries = [
      ...added,
      ..._entries.where((e) => !added.any((a) => p.equals(a.path, e.path))),
    ].take(limit).toList();
    await _save();
  }

  Future<void> remove(String path) async {
    _entries = [for (final e in _entries) if (!p.equals(e.path, path)) e];
    await _save();
  }

  /// 전부 지운다. 지우기 전 목록을 돌려주므로 [restore]로 되돌릴 수 있다.
  Future<List<HistoryEntry>> clear() async {
    final before = _entries;
    _entries = const [];
    await _save();
    return before;
  }

  Future<void> restore(List<HistoryEntry> entries) async {
    _entries = entries.take(limit).toList();
    await _save();
  }

  List<HistoryEntry> _read() {
    final raw = _prefs.getString(prefsKey);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final item in list) ?HistoryEntry.fromJson(item)];
    } on FormatException {
      return const []; // 깨진 값은 빈 목록으로 시작한다. 다음 저장이 덮어쓴다.
    }
  }

  Future<void> _save() async {
    notifyListeners();
    if (_entries.isEmpty) {
      await _prefs.remove(prefsKey);
    } else {
      await _prefs.setString(prefsKey, jsonEncode([for (final e in _entries) e.toJson()]));
    }
  }
}
