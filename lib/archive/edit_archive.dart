import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../player/filter_model.dart';
import '../player/timeline.dart';
import 'edit_bundle.dart';

export 'edit_bundle.dart' show BundleCancel, BundleCancelled, BundleException;

/// 보관함에 남은 변경본 하나.
@immutable
class ArchivedEdit {
  const ArchivedEdit({
    required this.number,
    required this.label,
    required this.path,
    required this.bytes,
    this.settings,
    this.noiseStrength,
    this.timeline,
  });

  final int number;
  final String label;

  /// 구간 편집 (null이면 원본 전체).
  final Timeline? timeline;

  /// 보관함 안의 소리 파일 (32비트 float WAV).
  final String path;
  final int bytes;
  final FilterPreset? settings;
  final double? noiseStrength;
}

/// 묶음을 들여온 결과.
@immutable
class BundleImport {
  const BundleImport({required this.sourceName, required this.added, required this.skipped, this.sourcePath, this.extractedSource});

  final String sourceName;

  /// 새로 붙인 변경본 수와 이미 있어 건너뛴 수.
  final int added, skipped;

  /// 이 컴퓨터에서 연결된 원본 경로 (없으면 그 파일을 열 때 이어진다).
  final String? sourcePath;

  /// 묶음에서 새로 푼 원본 (풀지 않았으면 null).
  final String? extractedSource;
}

/// 보관함이 기억하는 원본 하나 (설정 창의 목록).
@immutable
class ArchivedSource {
  const ArchivedSource({required this.id, required this.path, required this.edits, required this.bytes, required this.exists});

  final int id;
  final String path;
  final int edits;
  final int bytes;

  /// 원본이 지금 그 경로에 있는가.
  final bool exists;
}

/// 변경본 보관함: 원본과 [변경 저장]으로 만든 변경본들을 묶어 둔다.
///
/// 앱 데이터 폴더에 `edits.db`(SQLite: 원본 경로·크기·수정 시각·지문, 변경본 번호·설명·필터 설정·파일)와
/// `files/<원본 id>/` 아래 변경본 WAV를 둔다. 원본을 다시 열면 [lookup]으로 기록을 되살린다.
///
/// 원본은 경로로 찾고, 경로가 맞지 않으면(옮기거나 이름을 바꿈) 크기와 지문(크기 + 앞뒤 1 MB의 SHA-1)으로 찾는다.
/// 경로는 같은데 크기·수정 시각이 바뀌었으면 지문을 다시 보고, 내용이 달라졌으면 연결하지 않는다
/// (그 기록은 설정 창에서 지울 수 있다).
class EditArchive extends ChangeNotifier {
  EditArchive._(this._db, this.root);

  /// [root] 폴더에 보관함을 연다 (없으면 만든다).
  factory EditArchive.open(Directory root) {
    root.createSync(recursive: true);
    final db = sqlite3.open(p.join(root.path, 'edits.db'));
    _migrate(db);
    return EditArchive._(db, root);
  }

  /// 2: 설정을 두는 `meta` 표 (용량 상한). 3: 변경본의 구간 편집 `edits.timeline` (JSON).
  static const _schemaVersion = 3;

  /// 지문을 만들 때 읽는 앞뒤 길이.
  static const _fingerprintChunk = 1 << 20;

  final Database _db;
  final Directory root;

  static void _migrate(Database db) {
    final v = db.userVersion;
    if (v >= _schemaVersion) return;
    db.execute('''
      CREATE TABLE IF NOT EXISTS sources (
        id INTEGER PRIMARY KEY,
        path_key TEXT NOT NULL UNIQUE,
        path TEXT NOT NULL,
        size INTEGER NOT NULL,
        mtime INTEGER NOT NULL,
        fingerprint TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS sources_fp ON sources(size, fingerprint);
      CREATE TABLE IF NOT EXISTS edits (
        source_id INTEGER NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
        number INTEGER NOT NULL,
        label TEXT NOT NULL,
        settings TEXT,
        noise_strength REAL,
        timeline TEXT,
        file TEXT NOT NULL,
        bytes INTEGER NOT NULL,
        created INTEGER NOT NULL,
        PRIMARY KEY (source_id, number)
      );
      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');
    // 판 2 이하에서 만든 표에는 timeline 열이 없다.
    final columns = {for (final r in db.select('PRAGMA table_info(edits)')) r['name'] as String};
    if (!columns.contains('timeline')) db.execute('ALTER TABLE edits ADD COLUMN timeline TEXT');
    db.userVersion = _schemaVersion;
  }

  /// Windows·macOS의 파일 이름은 대소문자를 가리지 않는다.
  static String _key(String path) {
    final n = p.normalize(p.absolute(path));
    return Platform.isLinux ? n : n.toLowerCase();
  }

  static String fingerprint(File f, int size) {
    final raf = f.openSync();
    try {
      final head = raf.readSync(_fingerprintChunk);
      final tailStart = size - _fingerprintChunk;
      List<int> tail = const [];
      if (tailStart > head.length) {
        raf.setPositionSync(tailStart);
        tail = raf.readSync(_fingerprintChunk);
      }
      return sha1.convert([...utf8.encode('$size:'), ...head, ...tail]).toString();
    } finally {
      raf.closeSync();
    }
  }

  /// [path]의 원본이 보관함에 있으면 그 id. [create]면 없을 때 새로 적는다. 파일을 읽지 못하면 null.
  int? sourceId(String path, {bool create = false}) {
    final f = File(path);
    final FileStat st;
    try {
      st = f.statSync();
      if (st.type != FileSystemEntityType.file) return null;
    } on FileSystemException {
      return null;
    }
    final key = _key(path), size = st.size, mtime = st.modified.millisecondsSinceEpoch;
    String? fp;
    String fpNow() => fp ??= fingerprint(f, size);
    try {
      final byPath = _db.select('SELECT id, size, mtime, fingerprint FROM sources WHERE path_key = ?', [key]);
      if (byPath.isNotEmpty) {
        final row = byPath.first;
        final id = row['id'] as int;
        if (row['size'] == size && row['mtime'] == mtime) return id;
        if (row['size'] == size && row['fingerprint'] == fpNow()) {
          _db.execute('UPDATE sources SET mtime = ? WHERE id = ?', [mtime, id]);
          return id;
        }
        // 같은 경로에 다른 내용: 옛 기록은 이 파일의 것이 아니다. 경로만 떼어 두고 (설정 창에서 "원본 없음"으로 보인다) 새로 찾는다.
        _db.execute('UPDATE sources SET path_key = ? WHERE id = ?', ['#detached:$id', id]);
      }
      final byPrint = _db.select('SELECT id, path, path_key FROM sources WHERE size = ? AND fingerprint = ?', [size, fpNow()]);
      for (final row in byPrint) {
        // 옛 경로에 그 파일이 여전히 있으면 이것은 복사본이다 — 그 기록은 그대로 두고 새로 만든다.
        // 없으면 원본이 옮겨졌거나 이름이 바뀐 것이므로 기록을 이 경로로 옮긴다.
        final detached = (row['path_key'] as String).startsWith('#');
        if (!detached && File(row['path'] as String).existsSync()) continue;
        final id = row['id'] as int;
        _db.execute('UPDATE sources SET path_key = ?, path = ?, mtime = ? WHERE id = ?', [key, p.absolute(path), mtime, id]);
        notifyListeners();
        return id;
      }
      if (!create) return null;
      _db.execute('INSERT INTO sources (path_key, path, size, mtime, fingerprint) VALUES (?, ?, ?, ?, ?)', [
        key,
        p.absolute(path),
        size,
        mtime,
        fpNow(),
      ]);
      notifyListeners();
      return _db.lastInsertRowId;
    } on FileSystemException {
      return null;
    }
  }

  /// 원본 [path]에 남아 있는 변경본들 (번호순). 파일이 사라진 칸은 빼고 기록에서도 지운다.
  List<ArchivedEdit> lookup(String path) {
    final id = sourceId(path);
    if (id == null) return const [];
    final out = <ArchivedEdit>[];
    for (final row in _db.select('SELECT * FROM edits WHERE source_id = ? ORDER BY number', [id])) {
      final file = p.join(_dir(id).path, row['file'] as String);
      if (!File(file).existsSync()) {
        _db.execute('DELETE FROM edits WHERE source_id = ? AND number = ?', [id, row['number']]);
        continue;
      }
      out.add(
        ArchivedEdit(
          number: row['number'] as int,
          label: row['label'] as String,
          path: file,
          bytes: row['bytes'] as int,
          settings: _decodeSettings(row['settings'] as String?),
          noiseStrength: (row['noise_strength'] as num?)?.toDouble(),
          timeline: Timeline.fromJson(row['timeline'] as String?),
        ),
      );
    }
    return out;
  }

  Directory _dir(int sourceId) => Directory(p.join(root.path, 'files', '$sourceId'));

  /// 원본 [path]의 새 변경본을 쓸 경로 (폴더는 만들어 둔다). 원본을 읽지 못하면 null.
  String? newEditPath(String path) {
    final id = sourceId(path, create: true);
    if (id == null) return null;
    final dir = _dir(id)..createSync(recursive: true);
    return p.join(dir.path, 'edit-${DateTime.now().microsecondsSinceEpoch}.wav');
  }

  /// 다 쓴 변경본을 기록한다. [file]은 [newEditPath]로 받은 경로다.
  void addEdit(
    String path, {
    required int number,
    required String label,
    required String file,
    required int bytes,
    FilterPreset? settings,
    double? noiseStrength,
    Timeline? timeline,
  }) {
    final id = sourceId(path, create: true);
    if (id == null) return;
    _db.execute(
      'INSERT OR REPLACE INTO edits (source_id, number, label, settings, noise_strength, timeline, file, bytes, created) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        number,
        label,
        _encodeSettings(settings),
        noiseStrength,
        timeline == null || timeline.isWhole ? null : timeline.toJson(),
        p.basename(file),
        bytes,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    notifyListeners();
  }

  /// 변경본 하나를 기록과 디스크에서 지운다. [file]은 그 변경본의 경로다 (번호는 실행 취소 뒤 다시 쓰일 수 있어 파일로 찾는다).
  void removeEdit(String path, String file) {
    final id = sourceId(path);
    if (id != null) {
      _db.execute('DELETE FROM edits WHERE source_id = ? AND file = ?', [id, p.basename(file)]);
    }
    _deleteQuietly(File(file));
    if (id != null) _dropIfEmpty(id);
    notifyListeners();
  }

  /// 홈 화면 목록용: [path]에 묶인 변경본 수와 크기 합. DB만 읽는다 (파일을 열거나 지문을 재지 않는다) —
  /// 그래서 옮겨진 원본은 한 번 열어 다시 연결되기 전까지 보이지 않고, 크기는 기록해 둔 값이다. 없으면 null.
  ({int count, int bytes})? summaryFor(String path) {
    final r = _db.select(
      'SELECT COUNT(e.number) AS n, COALESCE(SUM(e.bytes), 0) AS b FROM sources s JOIN edits e ON e.source_id = s.id WHERE s.path_key = ?',
      [_key(path)],
    ).first;
    final n = r['n'] as int;
    return n == 0 ? null : (count: n, bytes: r['b'] as int);
  }

  /// 보관함 전체 크기 (DB에 적힌 변경본 크기의 합).
  int get usedBytes => (_db.select('SELECT COALESCE(SUM(bytes), 0) AS b FROM edits').first['b'] as int);

  /// 변경본이 있는 원본 목록 (큰 것부터).
  List<ArchivedSource> sources() => [
    for (final r in _db.select('''
          SELECT s.id, s.path, s.path_key, COUNT(e.number) AS n, COALESCE(SUM(e.bytes), 0) AS b
          FROM sources s JOIN edits e ON e.source_id = s.id GROUP BY s.id ORDER BY b DESC
        '''))
      ArchivedSource(
        id: r['id'] as int,
        path: r['path'] as String,
        edits: r['n'] as int,
        bytes: r['b'] as int,
        exists: !(r['path_key'] as String).startsWith('#') && File(r['path'] as String).existsSync(),
      ),
  ];

  /// 원본 하나의 변경본을 모두 지운다.
  void deleteSource(int id) {
    _db.execute('DELETE FROM edits WHERE source_id = ?', [id]);
    _db.execute('DELETE FROM sources WHERE id = ?', [id]);
    try {
      final d = _dir(id);
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // 재생 중인 파일 등 — 다음 정리 때 다시 지운다.
    }
    notifyListeners();
  }

  // ── 용량 상한 ──

  /// 보관함 용량 상한 (바이트, null = 없음). 넘으면 [enforceLimit]이 오래 쓰지 않은 원본의 기록부터 지운다.
  int? get limitBytes {
    final r = _db.select("SELECT value FROM meta WHERE key = 'limit_bytes'");
    return r.isEmpty ? null : int.tryParse(r.first['value'] as String);
  }

  set limitBytes(int? v) {
    if (v == null) {
      _db.execute("DELETE FROM meta WHERE key = 'limit_bytes'");
    } else {
      _db.execute("INSERT OR REPLACE INTO meta (key, value) VALUES ('limit_bytes', ?)", ['$v']);
    }
    notifyListeners();
  }

  /// 상한이 [limit]이면 지워질 원본들 (마지막으로 반영한 때가 오래된 것부터). [keepPath]의 원본은 지우지 않는다.
  List<ArchivedSource> overLimit(int limit, {String? keepPath}) {
    var used = usedBytes;
    if (used <= limit) return const [];
    final keep = keepPath == null ? null : sourceId(keepPath);
    final bySize = {for (final s in sources()) s.id: s};
    final out = <ArchivedSource>[];
    for (final r in _db.select('SELECT source_id AS id, MAX(created) AS last FROM edits GROUP BY source_id ORDER BY last ASC')) {
      if (used <= limit) break;
      final s = bySize[r['id'] as int];
      if (s == null || s.id == keep) continue;
      out.add(s);
      used -= s.bytes;
    }
    return out;
  }

  /// 상한을 넘었으면 오래된 원본의 기록부터 지운다 (지금 열려 있는 [keepPath]는 남긴다). 지운 원본 수.
  int enforceLimit({String? keepPath}) {
    final limit = limitBytes;
    if (limit == null) return 0;
    final gone = overLimit(limit, keepPath: keepPath);
    for (final s in gone) {
      deleteSource(s.id);
    }
    return gone.length;
  }

  // ── 다른 컴퓨터로 옮기기 (zip 묶음, edit_bundle.dart) ──

  /// 원본 [sourceId]의 변경 기록을 [dest]에 zip으로 묶는다. [includeSource]면 원본 파일도 담는다 (원본이 그 자리에 있을 때).
  /// [cancel]로 멈추면 [BundleCancelled]이고 [dest]에는 아무것도 남지 않는다.
  Future<void> exportSource(
    int sourceId,
    String dest, {
    bool includeSource = false,
    void Function(double)? onProgress,
    BundleCancel? cancel,
  }) async {
    final s = _db.select('SELECT path, path_key, size, fingerprint FROM sources WHERE id = ?', [sourceId]);
    if (s.isEmpty) throw const BundleException('nothing to export');
    final src = s.first;
    final path = src['path'] as String;
    final files = <String, String>{};
    final edits = <BundleEdit>[];
    for (final r in _db.select('SELECT * FROM edits WHERE source_id = ? ORDER BY number', [sourceId])) {
      final file = p.join(_dir(sourceId).path, r['file'] as String);
      if (!File(file).existsSync()) continue;
      final entry = 'edits/edit-${r['number']}.wav';
      files[entry] = file;
      edits.add(
        BundleEdit(
          number: r['number'] as int,
          label: r['label'] as String,
          settings: r['settings'] as String?,
          noiseStrength: (r['noise_strength'] as num?)?.toDouble(),
          timeline: r['timeline'] as String?,
          created: r['created'] as int,
          bytes: r['bytes'] as int,
          entry: entry,
        ),
      );
    }
    if (edits.isEmpty) throw const BundleException('nothing to export');
    String? sourceEntry;
    final hasSource = !(src['path_key'] as String).startsWith('#') && File(path).existsSync();
    if (includeSource && hasSource) {
      sourceEntry = 'source/${p.basename(path)}';
      files[sourceEntry] = path;
    }
    final manifest = BundleManifest(
      sourceName: p.basename(path),
      sourcePath: path,
      size: src['size'] as int,
      fingerprint: src['fingerprint'] as String,
      sourceEntry: sourceEntry,
      edits: edits,
    );
    return writeBundle(dest, manifest, files, onProgress: onProgress, cancel: cancel);
  }

  /// [zip] 묶음을 들여온다. 같은 원본(크기·지문)이 이미 있으면 그 기록 뒤에 붙이고(같은 칸은 건너뛴다), 없으면 새로 적는다.
  /// 묶음에 원본이 들어 있고 이 컴퓨터에 그 원본이 없으면 zip 옆 폴더에 풀어 연결한다.
  /// 원본이 없으면 기록만 들여오고, 나중에 같은 파일을 열면 지문으로 찾아 이어진다.
  /// [cancel]로 멈추면 [BundleCancelled]이고 아무것도 들여오지 않는다 (풀던 원본·변경본은 지운다).
  Future<BundleImport> importBundle(String zip, {void Function(double)? onProgress, BundleCancel? cancel}) async {
    final m = await readBundleManifest(zip);
    // 이미 아는 원본인가 (경로가 있든 없든 지문으로).
    final known = _db.select('SELECT id, path, path_key FROM sources WHERE size = ? AND fingerprint = ?', [m.size, m.fingerprint]);
    String? localPath;
    for (final r in known) {
      final path = r['path'] as String;
      if (!(r['path_key'] as String).startsWith('#') && File(path).existsSync()) localPath = path;
    }
    // 원본 풀기: 이 컴퓨터에 없고 묶음에 있으면.
    String? extracted;
    if (localPath == null && m.sourceEntry != null) {
      final dir = p.dirname(zip);
      final same = File(p.join(dir, m.sourceName));
      if (same.existsSync() && same.lengthSync() == m.size && fingerprint(same, m.size) == m.fingerprint) {
        localPath = same.path;
      } else {
        extracted = _uniquePath(dir, m.sourceName);
        await extractBundle(zip, {m.sourceEntry!: extracted}, onProgress: (f) => onProgress?.call(f * 0.5), cancel: cancel);
        localPath = extracted;
      }
    }
    // 원본 id: 파일이 있으면 그 경로로 찾거나(옛 기록을 다시 잇는다) 만들고, 없으면 아는 기록에 붙이거나 떼어 둔 채 새로 적는다.
    int id;
    if (localPath != null) {
      final found = sourceId(localPath, create: true);
      if (found == null) throw BundleException('cannot read ${p.basename(localPath)}');
      id = found;
    } else if (known.isNotEmpty) {
      id = known.first['id'] as int;
    } else {
      _db.execute('INSERT INTO sources (path_key, path, size, mtime, fingerprint) VALUES (?, ?, ?, 0, ?)', [
        '#imported:${DateTime.now().microsecondsSinceEpoch}',
        m.sourcePath,
        m.size,
        m.fingerprint,
      ]);
      id = _db.lastInsertRowId;
    }
    // 이미 있는 칸(만든 때·크기가 같다)은 건너뛰고, 새 칸은 지금 번호 뒤에 순서대로 붙인다.
    final have = {
      for (final r in _db.select('SELECT created, bytes FROM edits WHERE source_id = ?', [id])) '${r['created']}:${r['bytes']}',
    };
    var next = (_db.select('SELECT COALESCE(MAX(number), 0) AS n FROM edits WHERE source_id = ?', [id]).first['n'] as int) + 1;
    final fresh = [for (final e in m.edits) if (!have.contains('${e.created}:${e.bytes}')) e];
    final dir = _dir(id)..createSync(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final targets = {for (final (i, e) in fresh.indexed) e.entry: p.join(dir.path, 'edit-$stamp-$i.wav')};
    if (fresh.isNotEmpty) {
      try {
        await extractBundle(
          zip,
          targets,
          onProgress: (f) => onProgress?.call(extracted == null ? f : 0.5 + f * 0.5),
          cancel: cancel,
        );
      } catch (_) {
        // 변경본을 풀지 못했으면(멈춤 포함) 방금 푼 원본과 그 때문에 생긴 빈 기록도 걷어 낸다.
        if (extracted != null) {
          final f = File(extracted);
          if (f.existsSync()) f.deleteSync();
        }
        _dropIfEmpty(id);
        rethrow;
      }
    }
    for (final e in fresh) {
      _db.execute(
        'INSERT INTO edits (source_id, number, label, settings, noise_strength, timeline, file, bytes, created) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [id, next++, e.label, e.settings, e.noiseStrength, e.timeline, p.basename(targets[e.entry]!), e.bytes, e.created],
      );
    }
    _dropIfEmpty(id);
    notifyListeners();
    return BundleImport(
      sourceName: m.sourceName,
      added: fresh.length,
      skipped: m.edits.length - fresh.length,
      sourcePath: localPath,
      extractedSource: extracted,
    );
  }

  static String _uniquePath(String dir, String name) {
    final stem = p.basenameWithoutExtension(name), ext = p.extension(name);
    var path = p.join(dir, name);
    for (var n = 2; File(path).existsSync() || File('$path.partial').existsSync(); n++) {
      path = p.join(dir, '$stem ($n)$ext');
    }
    return path;
  }

  /// 원본을 찾을 수 없는 기록을 모두 지운다. 지운 원본 수.
  int deleteMissing() {
    final gone = sources().where((s) => !s.exists).toList();
    for (final s in gone) {
      deleteSource(s.id);
    }
    return gone.length;
  }

  /// 기록에 없는 파일(지우다 실패한 것, 끝나지 못한 `.partial`)을 지운다. 앱을 열 때 한 번 부른다.
  /// 재생 중인 파일은 없을 때이므로 안전하다.
  void sweepOrphans() {
    final files = Directory(p.join(root.path, 'files'));
    if (!files.existsSync()) return;
    for (final dir in files.listSync().whereType<Directory>()) {
      final id = int.tryParse(p.basename(dir.path));
      final known = id == null
          ? const <String>{}
          : {
              for (final r in _db.select('SELECT file FROM edits WHERE source_id = ?', [id])) r['file'] as String,
            };
      try {
        if (known.isEmpty) {
          dir.deleteSync(recursive: true);
          continue;
        }
        for (final f in dir.listSync().whereType<File>()) {
          if (!known.contains(p.basename(f.path))) _deleteQuietly(f);
        }
      } on FileSystemException {
        // 다음에 다시
      }
    }
  }

  /// 변경본이 하나도 남지 않은 원본은 목록에서 뺀다. 폴더는 비어 있을 때만 지운다
  /// (지금 막 쓰고 있는 새 변경본이 있을 수 있다 — 그 기록이 붙으면 원본 줄은 [addEdit]이 다시 만든다).
  void _dropIfEmpty(int id) {
    final n = _db.select('SELECT COUNT(*) AS n FROM edits WHERE source_id = ?', [id]).first['n'] as int;
    if (n > 0) return;
    final d = _dir(id);
    try {
      if (d.existsSync() && d.listSync().isNotEmpty) return;
      _db.execute('DELETE FROM sources WHERE id = ?', [id]);
      if (d.existsSync()) d.deleteSync();
    } on FileSystemException {
      // 무시
    }
  }

  static void _deleteQuietly(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // 열려 있으면 못 지운다 — 다음에 보관함을 정리할 때 함께 지운다.
    }
  }

  static String? _encodeSettings(FilterPreset? s) => s == null
      ? null
      : jsonEncode({
          'noise': s.noise,
          'stages': {for (final e in s.stages.entries) e.key.name: e.value},
        });

  static FilterPreset? _decodeSettings(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['stages'] is! Map) return null;
      final stages = j['stages'] as Map;
      return FilterPreset(
        '',
        noise: j['noise'] == true,
        stages: {
          for (final k in FilterKind.values)
            if (stages[k.name] is Map)
              k: {
                for (final spec in filterParams[k]!)
                  spec.key: (stages[k.name] as Map)[spec.key] is num
                      ? spec.clamp(((stages[k.name] as Map)[spec.key] as num).toDouble())
                      : spec.initial,
              },
        },
      );
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    _db.close();
    super.dispose();
  }
}

/// 앱 전체에서 하나의 보관함을 나눠 쓴다 (설정 창의 보관함 구역이 읽는다).
class EditArchiveScope extends InheritedNotifier<EditArchive> {
  const EditArchiveScope({super.key, required EditArchive? archive, required super.child}) : super(notifier: archive);

  static EditArchive? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<EditArchiveScope>()?.notifier;
}
