import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../player/audio_engine.dart';
import '../player/filter_model.dart';
import '../player/loudness_info.dart';

/// 파일 하나의 처리 상태.
enum BatchStatus { waiting, running, done, failed, cancelled }

/// 처리할 파일 하나와 그 결과.
class BatchItem {
  BatchItem(this.path);

  final String path;
  BatchStatus status = BatchStatus.waiting;

  /// 처리 중일 때 0..1.
  double progress = 0;

  /// 만든 파일 (끝났을 때).
  String? dest;
  ExportResult? result;

  /// 만든 파일의 음량 정보 (재지 못하면 null).
  LoudnessStats? loudness;

  /// 실패 이유.
  String? error;

  /// 노이즈 억제를 걸려 했지만 노이즈를 잴 곳이 없어 빼고 처리했다.
  bool noiseSkipped = false;

  bool get finished =>
      status == BatchStatus.done || status == BatchStatus.failed;

  void _reset() {
    status = BatchStatus.waiting;
    progress = 0;
    dest = null;
    result = null;
    loudness = null;
    error = null;
    noiseSkipped = false;
  }
}

/// 모든 파일에 거는 처리 한 벌.
@immutable
class BatchRecipe {
  const BatchRecipe({
    required this.filters,
    required this.effects,
    required this.noise,
    required this.strength,
    required this.format,
    required this.bits,
    required this.sampleRate,
    required this.folder,
    required this.suffix,
  });

  final List<FilterStage> filters;
  final List<FilterStage> effects;

  /// 파일마다 노이즈를 재서 노이즈 억제를 건다.
  final bool noise;
  final double strength;
  final ExportFormat format;
  final int bits;
  final int sampleRate;

  /// null이면 원본마다 같은 폴더.
  final String? folder;
  final String suffix;
}

/// [source]를 처리한 파일의 경로: [folder](없으면 원본 폴더)에 "원본 이름 + [suffix].확장자".
/// 이미 있거나([taken]) 원본과 같으면 " (2)", " (3)"…을 붙인다 — 어떤 파일도 덮어쓰지 않는다.
String batchDest(
  String source, {
  String? folder,
  required String suffix,
  required ExportFormat format,
  required bool Function(String) taken,
}) {
  final dir = folder ?? p.dirname(source);
  final base = '${p.basenameWithoutExtension(source)}$suffix';
  var candidate = p.join(dir, '$base.${format.extension}');
  for (var n = 2; taken(candidate) || p.equals(candidate, source); n++) {
    candidate = p.join(dir, '$base ($n).${format.extension}');
  }
  return candidate;
}

/// 여러 파일을 차례로 처리한다: 파일마다 (노이즈를 재고) 내보내기 → 만든 파일의 음량을 잰다.
/// 한 파일이 실패해도 다음 파일로 간다. [stop]은 지금 파일을 멈추고 남은 파일은 기다리는 채로 둔다.
class BatchRunner extends ChangeNotifier {
  BatchRunner(this.engine);

  final AudioEngine engine;
  final List<BatchItem> _items = [];
  bool _running = false;
  bool _stopping = false;
  ExportTask? _task;
  bool _disposed = false;

  List<BatchItem> get items => List.unmodifiable(_items);
  bool get running => _running;
  bool get isEmpty => _items.isEmpty;

  /// 처리할 것이 남았다 (끝나지 않은 파일이 있다).
  bool get hasPending => _items.any((i) => !i.finished);

  /// 이번 처리 전체의 진행률 (끝난 파일 + 지금 파일의 진행률) ÷ 파일 수.
  double get progress {
    if (_items.isEmpty) return 0;
    var sum = 0.0;
    for (final i in _items) {
      sum += i.finished
          ? 1
          : (i.status == BatchStatus.running ? i.progress : 0);
    }
    return sum / _items.length;
  }

  int count(BatchStatus s) => _items.where((i) => i.status == s).length;

  /// 파일을 더한다 (이미 있는 것은 건너뛴다). 더한 수를 돌려준다.
  int add(Iterable<String> paths) {
    var added = 0;
    for (final path in paths) {
      if (_items.any((i) => p.equals(i.path, path))) continue;
      _items.add(BatchItem(path));
      added++;
    }
    if (added > 0) _notify();
    return added;
  }

  void remove(BatchItem item) {
    if (_running) return;
    if (_items.remove(item)) _notify();
  }

  void clear() {
    if (_running || _items.isEmpty) return;
    _items.clear();
    _notify();
  }

  /// 끝난 파일까지 모두 다시 처리하도록 되돌린다.
  void resetAll() {
    if (_running) return;
    for (final i in _items) {
      i._reset();
    }
    _notify();
  }

  void stop() {
    if (!_running) return;
    _stopping = true;
    _task?.cancel();
    _notify();
  }

  /// 끝나지 않은 파일을 차례로 처리한다.
  Future<void> run(BatchRecipe recipe) async {
    if (_running) return;
    _running = true;
    _stopping = false;
    // 이번 처리에서 정한 목적지 (아직 파일이 없어도 다른 파일이 같은 이름을 쓰지 않게).
    final reserved = <String>{};
    for (final i in _items) {
      if (!i.finished) i._reset();
    }
    _notify();
    for (final item in List.of(_items)) {
      if (_stopping || _disposed) break;
      if (item.finished) continue;
      item.status = BatchStatus.running;
      _notify();
      await _process(item, recipe, reserved);
      _task = null;
      _notify();
    }
    _running = false;
    _stopping = false;
    _notify();
  }

  Future<void> _process(
    BatchItem item,
    BatchRecipe r,
    Set<String> reserved,
  ) async {
    if (!File(item.path).existsSync()) {
      item
        ..status = BatchStatus.failed
        ..error = 'missing';
      return;
    }
    NoiseProfile? noise;
    if (r.noise) {
      try {
        noise = await engine.noiseProfile(item.path);
      } on AudioOpenException {
        // 노이즈만 있는 곳이 없거나 너무 짧다: 노이즈 억제 없이 나머지는 건다.
        item.noiseSkipped = true;
      }
      if (_stopping) {
        item.status = BatchStatus.cancelled;
        return;
      }
    }
    final dest = batchDest(
      item.path,
      folder: r.folder,
      suffix: r.suffix,
      format: r.format,
      taken: (c) => reserved.any((x) => p.equals(x, c)) || File(c).existsSync(),
    );
    reserved.add(dest);
    final task = _task = engine.exportAudio(
      item.path,
      dest,
      format: r.format,
      startSec: 0,
      spanSec: 0,
      bits: r.bits,
      sampleRate: r.sampleRate,
      noise: noise,
      strength: r.strength,
      filters: r.filters,
      effects: r.effects,
    );
    void onProgress() {
      item.progress = task.progress.value;
      _notify();
    }

    task.progress.addListener(onProgress);
    try {
      final result = await task.result;
      item
        ..result = result
        ..dest = dest;
      try {
        // 끝까지 재도록 길이보다 넉넉하게 준다.
        item.loudness = await engine.measureLoudness(
          dest,
          startSec: 0,
          spanSec: result.duration.inMicroseconds / 1e6 + 1,
        );
      } on AudioOpenException {
        item.loudness = null;
      }
      item.status = BatchStatus.done;
    } on ExportCancelled {
      item.status = BatchStatus.cancelled;
    } on AudioOpenException catch (e) {
      item
        ..status = BatchStatus.failed
        ..error = e.message;
    } finally {
      task.progress.removeListener(onProgress);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopping = true;
    _task?.cancel();
    super.dispose();
  }
}
