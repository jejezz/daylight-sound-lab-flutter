import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:daylight_sound_lab/archive/archive_section.dart';
import 'package:daylight_sound_lab/archive/edit_archive.dart';
import 'package:daylight_sound_lab/archive/edit_bundle.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory tmp;

  /// 이 컴퓨터와 "다른 컴퓨터"의 보관함.
  late EditArchive here, there;
  late String original;

  File write(String path, List<int> bytes) => File(p.join(tmp.path, path))
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  const hp = FilterPreset(
    '',
    noise: true,
    stages: {
      FilterKind.highPass: {'freq': 120, 'order': 4},
    },
  );

  /// 보관함이 준 경로에 변경본을 "쓴" 것으로 하고 기록한다.
  Future<String> addEdit(EditArchive a, String source, int number, {FilterPreset? settings}) async {
    final file = a.newEditPath(source)!;
    File(file).writeAsBytesSync(List.filled(1000 * number, number));
    a.addEdit(source, number: number, label: 'edit $number', file: file, bytes: 1000 * number, settings: settings, noiseStrength: 0.7);
    // 만든 때(ms)가 겹치지 않게.
    await Future<void>.delayed(const Duration(milliseconds: 3));
    return file;
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bundle_test_');
    here = EditArchive.open(Directory(p.join(tmp.path, 'here')));
    there = EditArchive.open(Directory(p.join(tmp.path, 'there')));
    original = write('music/take.wav', List.generate(3 << 20, (i) => i % 251)).path;
  });

  tearDown(() {
    here.dispose();
    there.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<String> exportHere({bool includeSource = false}) async {
    final zip = p.join(tmp.path, 'out', 'take edits.zip');
    Directory(p.dirname(zip)).createSync(recursive: true);
    final progress = <double>[];
    await here.exportSource(here.sources().single.id, zip, includeSource: includeSource, onProgress: progress.add);
    expect(progress.last, 1.0);
    expect(File('$zip.partial').existsSync(), isFalse);
    return zip;
  }

  test('a bundle carries every edit with its settings to an archive that has the original elsewhere', () async {
    await addEdit(here, original, 1, settings: hp);
    await addEdit(here, original, 2);
    final zip = await exportHere();
    final m = await readBundleManifest(zip);
    expect(m.sourceName, 'take.wav');
    expect(m.sourceEntry, isNull);
    expect(m.edits.map((e) => e.entry), ['edits/edit-1.wav', 'edits/edit-2.wav']);

    // 다른 컴퓨터: 같은 원본이 다른 폴더에 있다 (보관함은 아직 그 파일을 모른다 — 열 때 지문으로 찾는다).
    final copy = (File(original).copySync(p.join(tmp.path, 'elsewhere.wav'))).path;
    final r = await there.importBundle(zip);
    expect((r.added, r.skipped, r.extractedSource, r.sourcePath), (2, 0, null, null));

    final edits = there.lookup(copy);
    expect(edits.map((e) => (e.number, e.label, e.bytes)), [(1, 'edit 1', 1000), (2, 'edit 2', 2000)]);
    expect(edits.first.settings!.stages[FilterKind.highPass], {'freq': 120, 'order': 4});
    expect(edits.first.noiseStrength, 0.7);
    expect(File(edits.last.path).readAsBytesSync(), List.filled(2000, 2));
  });

  test('with the original inside, importing unpacks it next to the zip and links it', () async {
    await addEdit(here, original, 1);
    final zip = await exportHere(includeSource: true);
    final r = await there.importBundle(zip);
    expect(r.extractedSource, p.join(p.dirname(zip), 'take.wav'));
    expect(File(r.extractedSource!).readAsBytesSync(), File(original).readAsBytesSync());
    expect(there.lookup(r.extractedSource!).single.label, 'edit 1');

    // 다시 가져와도 원본은 다시 풀지 않고, 칸도 겹치지 않는다.
    final again = await there.importBundle(zip);
    expect((again.added, again.skipped, again.extractedSource), (0, 1, null));
    expect(Directory(p.dirname(zip)).listSync().map((f) => p.basename(f.path)).toSet(), {'take edits.zip', 'take.wav'});
  });

  test('without the original, the history waits and is picked up when the same file is opened', () async {
    await addEdit(here, original, 1);
    final zip = await exportHere();
    final r = await there.importBundle(zip);
    expect(r.sourcePath, isNull);
    expect(there.sources().single.exists, isFalse);

    final later = File(original).copySync(p.join(tmp.path, 'found later.wav')).path;
    expect(there.lookup(later).single.label, 'edit 1');
    expect(there.sources().single.exists, isTrue);
  });

  test('importing into an archive that already has some of the edits adds only the new ones after them', () async {
    await addEdit(here, original, 1);
    final zip1 = await exportHere();
    await addEdit(here, original, 2);
    await addEdit(here, original, 3);
    final zip2 = p.join(tmp.path, 'all.zip');
    await here.exportSource(here.sources().single.id, zip2);

    await there.importBundle(zip1);
    // 다른 컴퓨터에서 그 사이에 따로 반영한 칸.
    final copy = File(original).copySync(p.join(tmp.path, 'copy.wav')).path;
    there.lookup(copy);
    await addEdit(there, copy, 2);
    final r = await there.importBundle(zip2);
    expect((r.added, r.skipped), (2, 1));
    expect(there.lookup(copy).map((e) => (e.number, e.label)), [(1, 'edit 1'), (2, 'edit 2'), (3, 'edit 2'), (4, 'edit 3')]);
  });

  test('a zip that is not a bundle, or from a newer app, is refused', () async {
    final notZip = write('x.zip', utf8.encode('hello')).path;
    await expectLater(there.importBundle(notZip), throwsA(isA<BundleException>()));

    final other = p.join(tmp.path, 'other.zip');
    final enc = ZipFileEncoder()..create(other);
    enc.addArchiveFile(ArchiveFile.string('readme.txt', 'hi'));
    enc.closeSync();
    await expectLater(there.importBundle(other), throwsA(isA<BundleException>()));

    final newer = p.join(tmp.path, 'newer.zip');
    final enc2 = ZipFileEncoder()..create(newer);
    enc2.addArchiveFile(ArchiveFile.string('manifest.json', jsonEncode({'format': BundleManifest.format, 'version': 99})));
    enc2.closeSync();
    await expectLater(there.importBundle(newer), throwsA(isA<BundleException>().having((e) => e.message, 'message', contains('newer'))));
    expect(there.sources(), isEmpty);
  });

  test('a stopped export leaves nothing behind, not even over an older bundle', () async {
    await addEdit(here, original, 1);
    final zip = p.join(tmp.path, 'out', 'take edits.zip');
    write('out/take edits.zip', [1, 2, 3]);
    final cancel = BundleCancel()..cancel();
    await expectLater(
      here.exportSource(here.sources().single.id, zip, includeSource: true, cancel: cancel),
      throwsA(isA<BundleCancelled>()),
    );
    cancel.dispose();
    expect(File(zip).readAsBytesSync(), [1, 2, 3], reason: 'the old file is untouched');
    expect(File('$zip.partial').existsSync(), isFalse);
  });

  test('an export can be stopped part way through a large file', () async {
    final big = write('music/long.wav', Uint8List(64 << 20)..fillRange(0, 64 << 20, 7)).path;
    await addEdit(here, big, 1);
    final zip = p.join(tmp.path, 'long edits.zip');
    final cancel = BundleCancel();
    final progress = <double>[];
    await expectLater(
      here.exportSource(
        here.sources().single.id,
        zip,
        includeSource: true,
        cancel: cancel,
        onProgress: (v) {
          progress.add(v);
          cancel.cancel();
        },
      ),
      throwsA(isA<BundleCancelled>()),
    );
    cancel.dispose();
    expect(progress, isNotEmpty);
    expect(progress.last, lessThan(1.0));
    expect(File(zip).existsSync(), isFalse);
    expect(File('$zip.partial').existsSync(), isFalse);
  });

  test('a stopped import adds nothing and removes the original it was unpacking', () async {
    await addEdit(here, original, 1);
    final zip = await exportHere(includeSource: true);
    final cancel = BundleCancel()..cancel();
    await expectLater(there.importBundle(zip, cancel: cancel), throwsA(isA<BundleCancelled>()));
    cancel.dispose();
    expect(there.sources(), isEmpty);
    expect(Directory(p.dirname(zip)).listSync().map((f) => p.basename(f.path)), ['take edits.zip']);

    // 이 컴퓨터에 원본이 있어 변경본만 풀다가 멈춰도 기록은 그대로다.
    final copy = File(original).copySync(p.join(tmp.path, 'copy.wav')).path;
    there.lookup(copy);
    final cancel2 = BundleCancel()..cancel();
    final noSource = p.join(tmp.path, 'no source.zip');
    await here.exportSource(here.sources().single.id, noSource);
    await expectLater(there.importBundle(noSource, cancel: cancel2), throwsA(isA<BundleCancelled>()));
    cancel2.dispose();
    expect(there.lookup(copy), isEmpty);
    expect(there.usedBytes, 0);
  });

  test('over the size limit, the originals edited longest ago go first and the open one stays', () async {
    final a = write('a.wav', List.filled(5000, 1)).path;
    final b = write('b.wav', List.filled(5000, 2)).path;
    await addEdit(here, a, 3); // 3000, 가장 오래됨
    await addEdit(here, original, 2); // 2000
    await addEdit(here, b, 1); // 1000, 가장 최근
    expect(here.usedBytes, 6000);
    expect(here.enforceLimit(), 0, reason: 'no limit yet');

    expect(here.overLimit(4000).map((s) => p.basename(s.path)), ['a.wav']);
    expect(here.overLimit(2500).map((s) => p.basename(s.path)), ['a.wav', 'take.wav']);
    expect(here.overLimit(2500, keepPath: a).map((s) => p.basename(s.path)), ['take.wav', 'b.wav']);

    here.limitBytes = 2500;
    expect(here.enforceLimit(keepPath: original), 2);
    expect(here.sources().map((s) => p.basename(s.path)), ['take.wav']);

    // 상한은 보관함에 남는다.
    here.dispose();
    here = EditArchive.open(Directory(p.join(tmp.path, 'here')));
    expect(here.limitBytes, 2500);
    here.limitBytes = null;
    expect(here.limitBytes, isNull);
  });

  test('an archive from before the limit (schema 1) is upgraded', () async {
    here.dispose();
    final db = sqlite3.open(p.join(tmp.path, 'here', 'edits.db'));
    db.execute('DROP TABLE meta');
    db.userVersion = 1;
    db.close();
    here = EditArchive.open(Directory(p.join(tmp.path, 'here')));
    here.limitBytes = 1 << 30;
    expect(here.limitBytes, 1 << 30);
  });

  Future<void> pumpSection(WidgetTester tester, {Future<String?> Function(String)? save, Future<String?> Function()? zip}) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ArchiveSection(archive: here, pickSavePath: save ?? (_) async => null, pickZip: zip ?? () async => null),
          ),
        ),
      ),
    );
  }

  testWidgets('lowering the limit says what will go and deletes only after confirming', (tester) async {
    await tester.runAsync(() async {
      await addEdit(here, write('old.wav', List.filled(5000, 1)).path, 2);
      await addEdit(here, original, 1);
    });
    await pumpSection(tester);
    // 화면의 상한은 GB 단위라 이 작은 보관함은 넘지 않는다: 묻지 않고 바로 둔다.
    await tester.tap(find.byKey(const ValueKey('archiveLimit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 GB').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('archiveDeleteConfirm')), findsNothing, reason: 'nothing over 2 GB');
    expect(here.limitBytes, 2 << 30);

    expect(here.overLimit(2500).map((s) => p.basename(s.path)), ['old.wav']);
    await tester.tap(find.byKey(const ValueKey('archiveLimit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None').last);
    await tester.pumpAndSettle();
    expect(here.limitBytes, isNull);
  });

  testWidgets('export and import from the settings section report where things went', (tester) async {
    await tester.runAsync(() => addEdit(here, original, 1));
    final dest = p.join(tmp.path, 'picked');
    final asked = <String>[];
    await pumpSection(
      tester,
      save: (name) async {
        asked.add(name);
        return dest;
      },
      zip: () async => '$dest.zip',
    );
    final id = here.sources().single.id;
    await tester.tap(find.byKey(ValueKey('archiveExport_$id')));
    await tester.pumpAndSettle();
    expect(find.text('Export the edit history of take.wav'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('archiveIncludeSource')));
    await tester.pump();
    // 내보내기·가져오기는 다른 isolate에서 돌므로 실제 시간으로 기다린다.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('archiveExportConfirm')));
      for (var i = 0; i < 200 && find.byKey(const ValueKey('archiveStatus')).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    expect(asked, ['take edits.zip']);
    expect(tester.widget<SelectableText>(find.byKey(const ValueKey('archiveStatus'))).data, 'Exported: $dest.zip', reason: '.zip is added');
    final m = await tester.runAsync(() => readBundleManifest('$dest.zip'));
    expect(m!.sourceEntry, 'source/take.wav');

    // 같은 보관함에 다시 가져오면 모두 이미 있다.
    String status() => tester.widget<SelectableText>(find.byKey(const ValueKey('archiveStatus'))).data!;
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('archiveImport')));
      await tester.pump();
      for (var i = 0; i < 200 && find.byKey(const ValueKey('archiveStatus')).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    expect(status().split('\n'), [
      'take.wav: imported 0 edits.',
      'Skipped 1 already here.',
      'Linked to the original on this computer (${p.absolute(original)}).',
    ]);
  });
}
