import 'package:flutter/foundation.dart';

import 'filter_model.dart';

import 'spectrogram.dart';
import 'timeline.dart';
import 'waveform.dart';

/// 변경 기록의 한 칸: 원본이거나, **원본에** 구간 편집과 한 벌의 필터 설정(레시피)을 걸어 만든 작업 사본(임시 파일).
/// 변경본끼리 쌓지 않는다 — 어느 칸이든 원본 + 그 칸의 구간 목록 + 설정이다 (프리셋으로 다른 파일에 걸어도 같은 결과가 되도록).
class EditEntry {
  EditEntry({required this.path, required this.bytes, this.label, this.settings, this.noiseStrength, this.timeline});

  /// 이 칸의 소리 파일. 원본은 사용자의 파일 그대로이고, 변경본은 임시 폴더의 32비트 float WAV다.
  final String path;

  /// 변경 내용 설명 (원본은 null).
  final String? label;

  /// 디스크에서 차지하는 크기 (원본은 0 — 사용자의 파일이라 우리 몫이 아니다).
  final int bytes;

  bool get isOriginal => label == null;

  /// 이 변경본을 만든 필터 설정 (원본은 null). 칸을 고르면 필터 독에 다시 채운다.
  final FilterPreset? settings;

  /// 노이즈 억제를 함께 구웠다면 그때의 강도.
  final double? noiseStrength;

  /// 이 칸의 구간 편집 (원본의 어느 부분을 어떤 순서로 썼는가). null이면 원본 전체 그대로다.
  /// 필터 설정과 따로 둔다 — 프리셋은 다른 파일에도 거는 것이고, 자르기는 이 파일에만 맞기 때문이다.
  final Timeline? timeline;

  /// 노이즈 억제가 이 칸의 설정에 들어 있는가.
  bool get noiseBaked => noiseStrength != null;

  /// 화면 이름 "변경N"의 N (원본 0). 칸을 지워도 다른 칸의 번호는 그대로다.
  int number = 0;

  /// 이 파일의 파형·스펙트로그램 (한 번 계산하면 기록을 오갈 때 다시 재지 않는다).
  Waveform? waveform;
  Spectrogram? spectrogram;
}

/// 기록을 더하지 못하는 이유.
enum HistoryBlock { count, disk }

/// 변경 기록: 원본, 변경1, 변경2 … 변경본은 저마다 원본에 설정 한 벌을 걸어 만든 것이라 서로 독립이다.
/// 새로 반영하면 맨 뒤에 붙고(앞 칸은 지우지 않는다 — 설정끼리 견주어 듣는다), 칸을 다시 만들면 그 자리에서 바뀐다.
///
/// 변경본은 디스크의 임시 파일이고 메모리에는 파형·스펙트로그램 요약만 칸마다 남으므로, 한계는 디스크다.
class EditHistory extends ChangeNotifier {
  EditHistory(String originalPath) : _entries = [EditEntry(path: originalPath, bytes: 0)];

  /// 칸 수의 상한 (원본 제외). 칸마다 파형·스펙트로그램 요약을 메모리에 들고 있으므로 메모리 쪽 상한이다.
  ///
  /// 잰 값 (2026-12, Windows, release, 스테레오 44.1 kHz, 노이즈 억제+HPF+피킹+컴프레서+리미터):
  /// | 길이  | 반영 시간 | 작업 사본(디스크) | 파형 요약 | 스펙트로그램 |
  /// | 5분   | 1.5 s     | 101 MB            | 0.4 MB    | 1.6 MB       |
  /// | 30분  | 7.5 s     | 606 MB            | 2.4 MB    | 1.6 MB       |
  /// | 60분  | 14 s      | 1.2 GB            | 4.8 MB    | 1.6 MB       |
  /// 메모리는 칸당 2–6.4 MB라 20칸이면 최악(60분)에도 약 130 MB다. 디스크는 [diskShare]가 따로 막는다
  /// (여유 479 GB에서 60분 파일은 약 197칸까지 들어가므로 보통은 이 상한이 먼저 걸리고, 여유가 적은 디스크에서는 디스크가 먼저 걸린다).
  static const hardMaxEdits = 20;

  /// 디스크 여유의 이만큼까지만 작업 사본에 쓴다 (나머지는 다른 프로그램의 몫).
  static const diskShare = 0.5;

  final List<EditEntry> _entries;
  int _index = 0;

  List<EditEntry> get entries => List.unmodifiable(_entries);
  int get index => _index;
  EditEntry get current => _entries[_index];
  int get editCount => _entries.length - 1;
  int get usedBytes => _entries.fold(0, (a, e) => a + e.bytes);

  /// 크기가 [entryBytes]쯤 되는 변경본을 지금 더할 수 있는가. 못 하면 이유를 돌려준다.
  /// [freeBytes]는 작업 폴더가 있는 디스크의 남은 공간이다 (0이면 모른다는 뜻으로 보고 디스크는 따지지 않는다).
  /// [replacing]이면 칸 수는 늘지 않고 바뀌는 칸의 공간이 돌아온다고 본다.
  HistoryBlock? blockFor(int entryBytes, int freeBytes, {EditEntry? replacing}) {
    if (replacing == null && editCount >= hardMaxEdits) return HistoryBlock.count;
    final back = replacing?.bytes ?? 0;
    if (freeBytes > 0 && entryBytes > (freeBytes + back) * diskShare) return HistoryBlock.disk;
    return null;
  }

  /// 지금 상태에서 더 쌓을 수 있는 칸 수까지 합한 전체 상한 (화면의 "n / 최대").
  int maxEdits(int entryBytes, int freeBytes) {
    if (freeBytes <= 0 || entryBytes <= 0) return hardMaxEdits;
    // 지금 칸 뒤에 새로 쌓는다고 보고, 버려질 칸의 공간까지 합친 여유 안에서 몇 개나 더 들어가는가.
    final more = (freeBytes * diskShare / entryBytes).floor();
    return (editCount + more).clamp(editCount, hardMaxEdits);
  }

  /// 새 변경본을 맨 뒤에 더하고 그 칸으로 간다. 번호는 지금까지 가장 큰 번호 + 1이다.
  void add(EditEntry entry) {
    entry.number = _entries.fold(0, (a, e) => e.number > a ? e.number : a) + 1;
    _entries.add(entry);
    _index = _entries.length - 1;
    notifyListeners();
  }

  /// [old] 칸을 다시 만든 [entry]로 그 자리에서 바꾸고 그 칸으로 간다 (번호는 그대로). 바뀐 칸의 파일은 호출한 쪽이 지운다.
  void replace(EditEntry old, EditEntry entry) {
    final i = _entries.indexOf(old);
    if (i <= 0) return;
    entry.number = old.number;
    _entries[i] = entry;
    _index = i;
    notifyListeners();
  }

  /// 보관함에서 되살린 변경본들을 원본 뒤에 붙이고 마지막 칸으로 간다 (번호는 [EditEntry.number]에 들어 있다).
  void restore(Iterable<EditEntry> edits) {
    _entries.addAll(edits);
    _index = _entries.length - 1;
    notifyListeners();
  }

  /// [i]번째 변경본을 기록에서 뺀다 (원본은 뺄 수 없다). 뺀 칸을 돌려주며, 그 파일은 호출한 쪽이 지운다.
  /// 지금 칸을 빼면 바로 앞 칸이 지금 칸이 된다. 뒤의 칸들은 그대로 남는다 (각각 독립된 파일이다).
  EditEntry? remove(int i) {
    if (i <= 0 || i >= _entries.length) return null;
    final removed = _entries.removeAt(i);
    if (i <= _index) _index--;
    notifyListeners();
    return removed;
  }

  void select(int i) {
    if (i < 0 || i >= _entries.length || i == _index) return;
    _index = i;
    notifyListeners();
  }
}
