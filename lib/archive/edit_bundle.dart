import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// 변경 기록 묶음(zip): 원본 하나의 변경본과 그 설정을 다른 컴퓨터로 옮긴다.
///
/// 안에는 `manifest.json`(원본 이름·경로·크기·지문, 칸마다 번호·설명·필터 설정·노이즈 강도·만든 때·크기),
/// `edits/edit-<번호>.wav`, 고르면 `source/<원본 이름>`이 들어간다. WAV는 거의 줄지 않으므로 압축하지 않고 담는다
/// (4 GB가 넘으면 zip64). 쓰기·풀기는 화면이 멈추지 않게 다른 isolate에서 한다.
@immutable
class BundleManifest {
  const BundleManifest({
    required this.sourceName,
    required this.sourcePath,
    required this.size,
    required this.fingerprint,
    required this.edits,
    this.sourceEntry,
  });

  static const format = 'daylight-sound-lab-edits';
  static const version = 1;
  static const entryName = 'manifest.json';

  final String sourceName;

  /// 묶은 컴퓨터에서의 원본 경로 (보이기만 한다).
  final String sourcePath;
  final int size;
  final String fingerprint;
  final List<BundleEdit> edits;

  /// 원본을 함께 담았으면 그 항목 이름.
  final String? sourceEntry;

  Map<String, Object?> toJson() => {
    'format': format,
    'version': version,
    'source': {'name': sourceName, 'path': sourcePath, 'size': size, 'fingerprint': fingerprint, 'entry': sourceEntry},
    'edits': [for (final e in edits) e.toJson()],
  };

  /// 모양이 다르거나 더 새 판이면 [BundleException].
  factory BundleManifest.fromJson(Object? j) {
    if (j is! Map || j['format'] != format) throw const BundleException('not an edit bundle');
    final v = j['version'];
    if (v is! int || v > version) throw const BundleException('made by a newer version of the app');
    final s = j['source'], edits = j['edits'];
    if (s is! Map || edits is! List) throw const BundleException('broken manifest');
    final name = s['name'], path = s['path'], size = s['size'], fp = s['fingerprint'], entry = s['entry'];
    if (name is! String || path is! String || size is! int || fp is! String || (entry != null && entry is! String)) {
      throw const BundleException('broken manifest');
    }
    return BundleManifest(
      sourceName: name,
      sourcePath: path,
      size: size,
      fingerprint: fp,
      sourceEntry: entry as String?,
      edits: [for (final e in edits) BundleEdit.fromJson(e)],
    );
  }
}

/// 묶음 안의 변경본 하나.
@immutable
class BundleEdit {
  const BundleEdit({
    required this.number,
    required this.label,
    required this.created,
    required this.bytes,
    required this.entry,
    this.settings,
    this.noiseStrength,
    this.timeline,
  });

  final int number;
  final String label;

  /// 보관함에 적힌 그대로의 필터 설정 JSON.
  final String? settings;
  final double? noiseStrength;

  /// 보관함에 적힌 그대로의 구간 편집 JSON (없으면 원본 전체). 판 1에 나중에 더한 필드라 옛 앱은 읽지 않고 넘긴다.
  final String? timeline;

  /// 만든 때 (ms). 같은 묶음을 두 번 가져와도 겹치지 않게 크기와 함께 같은 칸인지 가린다.
  final int created;
  final int bytes;
  final String entry;

  Map<String, Object?> toJson() => {
    'number': number,
    'label': label,
    'settings': settings,
    'noiseStrength': noiseStrength,
    if (timeline != null) 'timeline': timeline,
    'created': created,
    'bytes': bytes,
    'entry': entry,
  };

  factory BundleEdit.fromJson(Object? j) {
    if (j is! Map) throw const BundleException('broken manifest');
    final number = j['number'], label = j['label'], created = j['created'], bytes = j['bytes'], entry = j['entry'];
    final settings = j['settings'], noise = j['noiseStrength'], timeline = j['timeline'];
    if (number is! int || label is! String || created is! int || bytes is! int || entry is! String) {
      throw const BundleException('broken manifest');
    }
    if ((settings != null && settings is! String) || (noise != null && noise is! num) || (timeline != null && timeline is! String)) {
      throw const BundleException('broken manifest');
    }
    return BundleEdit(
      number: number,
      label: label,
      created: created,
      bytes: bytes,
      entry: entry,
      settings: settings as String?,
      noiseStrength: (noise as num?)?.toDouble(),
      timeline: timeline as String?,
    );
  }
}

class BundleException implements Exception {
  const BundleException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// [BundleCancel.cancel]로 멈췄다. 쓰던 파일은 지워졌다.
class BundleCancelled implements Exception {
  const BundleCancelled();

  @override
  String toString() => 'cancelled';
}

/// 묶음 쓰기·풀기를 멈추는 표. 일은 다른 isolate에서 쉬지 않고 돌아 메시지를 받지 못하므로, 두 쪽이 함께 보는
/// 네이티브 메모리 한 바이트를 깃발로 쓴다 (쓰는 쪽이 1 MB마다 본다). 끝나면 [dispose]로 돌려준다.
class BundleCancel {
  BundleCancel() : _flag = calloc<Uint8>();

  Pointer<Uint8>? _flag;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// 멈추라고 알린다 (이미 끝났으면 아무 일도 없다).
  void cancel() {
    _cancelled = true;
    _flag?.value = 1;
  }

  /// 일이 끝난 뒤(그 Future를 기다린 뒤) 부른다.
  void dispose() {
    final f = _flag;
    _flag = null;
    if (f != null) calloc.free(f);
  }

  int? get _address => _flag?.address;
}

/// 쓰는 파일 핸들: 쓸 때마다 멈춤 깃발을 보고 쓴 바이트 수를 알린다.
class _WatchedHandle extends AbstractFileHandle {
  _WatchedHandle(String path, int? flagAddress, this._onWrite)
    : _inner = FileHandle(path, mode: FileAccess.write),
      _flag = flagAddress == null ? null : Pointer<Uint8>.fromAddress(flagAddress);

  final FileHandle _inner;
  final Pointer<Uint8>? _flag;
  final void Function(int bytes) _onWrite;

  @override
  int get position => _inner.position;

  @override
  set position(int p) => _inner.position = p;

  @override
  int get length => _inner.length;

  @override
  bool get isOpen => _inner.isOpen;

  @override
  Future<void> close() => _inner.close();

  @override
  void closeSync() => _inner.closeSync();

  @override
  int readInto(Uint8List buffer, [int? length]) => _inner.readInto(buffer, length);

  @override
  void writeFromSync(List<int> buffer, [int start = 0, int? end]) {
    if ((_flag?.value ?? 0) != 0) throw const BundleCancelled();
    _inner.writeFromSync(buffer, start, end);
    _onWrite((end ?? buffer.length) - start);
  }
}

/// 쓴 바이트를 [total]에 견준 진행률로 보낸다 (0.5%마다 한 번).
void Function(int) _progressSender(SendPort port, int total) {
  var written = 0, sent = 0;
  final step = total ~/ 200;
  return (n) {
    written += n;
    if (total > 0 && written - sent >= step) {
      sent = written;
      port.send((written / total).clamp(0.0, 1.0));
    }
  };
}

/// [manifest]와 [files](항목 이름 → 디스크 경로)를 [dest]에 zip으로 쓴다. `<dest>.partial`에 쓰고 끝나면 이름을 바꾸므로
/// 실패하거나 [cancel]로 멈춰도([BundleCancelled]) 반쯤 쓴 파일이나 기존 파일 손상이 없다. [onProgress]는 0..1 (쓴 바이트).
Future<void> writeBundle(
  String dest,
  BundleManifest manifest,
  Map<String, String> files, {
  void Function(double)? onProgress,
  BundleCancel? cancel,
}) {
  final json = const JsonEncoder.withIndent('  ').convert(manifest.toJson());
  final flag = cancel?._address;
  return _withProgress(onProgress, (port) {
    final partial = '$dest.partial';
    final total = files.values.fold<int>(0, (a, f) => a + File(f).lengthSync());
    final zip = ZipFileEncoder();
    try {
      zip.createWithStream(
        OutputFileStream.withFileHandle(_WatchedHandle(partial, flag, _progressSender(port, total))),
        level: ZipFileEncoder.store,
      );
      zip.addArchiveFile(ArchiveFile.string(BundleManifest.entryName, json));
      for (final e in files.entries) {
        zip.addFileSync(File(e.value), e.key, ZipFileEncoder.store);
      }
      zip.closeSync();
      final out = File(partial);
      if (File(dest).existsSync()) File(dest).deleteSync();
      out.renameSync(dest);
      port.send(1.0);
    } catch (_) {
      try {
        zip.closeSync();
      } catch (_) {
        // 이미 닫혔다
      }
      final f = File(partial);
      if (f.existsSync()) f.deleteSync();
      rethrow;
    }
  });
}

/// [zip]의 `manifest.json`을 읽는다. zip이 아니거나 묶음이 아니면 [BundleException].
Future<BundleManifest> readBundleManifest(String zip) => Isolate.run(() {
  final input = InputFileStream(zip);
  try {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } catch (_) {
      throw const BundleException('not a zip file');
    }
    final m = archive.find(BundleManifest.entryName);
    if (m == null) throw const BundleException('not an edit bundle');
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(m.readBytes() ?? const []));
    } on FormatException {
      throw const BundleException('broken manifest');
    }
    return BundleManifest.fromJson(json);
  } finally {
    input.closeSync();
  }
});

/// [zip]에서 [entries](항목 이름 → 풀 경로)를 푼다. 하나씩 `<경로>.partial`에 쓰고 이름을 바꾼다.
/// 항목이 없으면 [BundleException], [cancel]로 멈추면 [BundleCancelled] (어느 쪽이든 그때까지 푼 파일은 지운다).
Future<void> extractBundle(String zip, Map<String, String> entries, {void Function(double)? onProgress, BundleCancel? cancel}) {
  final flag = cancel?._address;
  return _withProgress(onProgress, (port) {
    final input = InputFileStream(zip);
    final written = <String>[];
    try {
      final archive = ZipDecoder().decodeStream(input);
      final found = {for (final name in entries.keys) name: archive.find(name)};
      final missing = [
        for (final e in found.entries)
          if (e.value == null) e.key,
      ];
      if (missing.isNotEmpty) throw BundleException('missing in the bundle: ${missing.join(', ')}');
      final total = found.values.fold<int>(0, (a, f) => a + f!.size);
      final progress = _progressSender(port, total);
      for (final e in entries.entries) {
        final file = found[e.key]!;
        final partial = '${e.value}.partial';
        final out = OutputFileStream.withFileHandle(_WatchedHandle(partial, flag, progress));
        try {
          file.writeContent(out);
        } finally {
          out.closeSync();
        }
        File(partial).renameSync(e.value);
        written.add(e.value);
      }
      port.send(1.0);
    } catch (_) {
      for (final path in [...written, for (final p in entries.values) '$p.partial']) {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      }
      rethrow;
    } finally {
      input.closeSync();
    }
  });
}

/// 따로 둔 함수: isolate로 보내는 클로저가 [_withProgress]의 지역 변수(진행률 콜백 — 화면 상태와 DB까지 딸려 온다)를
/// 함께 잡지 않게 한다.
Future<void> _runIsolated(SendPort port, void Function(SendPort port) work) => Isolate.run(() => work(port));

/// [work]를 다른 isolate에서 돌리며 그쪽이 보낸 진행률을 [onProgress]로 넘긴다.
Future<void> _withProgress(void Function(double)? onProgress, void Function(SendPort port) work) async {
  final rp = ReceivePort();
  final sub = rp.listen((v) {
    if (v is double) onProgress?.call(v);
  });
  try {
    await _runIsolated(rp.sendPort, work);
  } finally {
    // 끝난 뒤 늦게 오는 진행률은 버린다 (부른 쪽은 끝나면 막대를 치운다).
    await sub.cancel();
    rp.close();
  }
}
