import 'dart:io';

import 'package:daylight_sound_lab/archive/archive_section.dart';
import 'package:daylight_sound_lab/archive/edit_archive.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late EditArchive archive;
  late String original;

  File write(String name, List<int> bytes) => File(p.join(tmp.path, name))..writeAsBytesSync(bytes);

  /// 보관함이 준 경로에 변경본을 "쓴" 것으로 하고 기록한다.
  String addEdit(String source, int number, {FilterPreset? settings}) {
    final file = archive.newEditPath(source)!;
    File(file).writeAsBytesSync(List.filled(10 * number, number));
    archive.addEdit(source, number: number, label: 'edit $number', file: file, bytes: 10 * number, settings: settings, noiseStrength: 0.7);
    return file;
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('archive_test_');
    archive = EditArchive.open(Directory(p.join(tmp.path, 'archive')));
    original = write('take.wav', List.generate(3 << 20, (i) => i % 251)).path;
  });

  tearDown(() {
    archive.dispose();
    tmp.deleteSync(recursive: true);
  });

  test('edits come back in order, with their settings, after reopening the archive', () {
    const hp = FilterPreset(
      '',
      noise: true,
      stages: {
        FilterKind.highPass: {'freq': 120, 'order': 4},
      },
    );
    addEdit(original, 1, settings: hp);
    addEdit(original, 3);
    archive.dispose();
    archive = EditArchive.open(Directory(p.join(tmp.path, 'archive')));

    final edits = archive.lookup(original);
    expect(edits.map((e) => e.number), [1, 3]);
    expect(edits.first.label, 'edit 1');
    expect(edits.first.bytes, 10);
    expect(edits.first.noiseStrength, 0.7);
    expect(edits.first.settings!.noise, isTrue);
    expect(edits.first.settings!.stages[FilterKind.highPass], {'freq': 120, 'order': 4});
    expect(edits.last.settings, isNull);
    expect(File(edits.first.path).existsSync(), isTrue);
    expect(archive.usedBytes, 40);
  });

  test('the home list summary reads only the database', () {
    expect(archive.summaryFor(original), isNull);
    addEdit(original, 1);
    addEdit(original, 2);
    expect(archive.summaryFor(original), (count: 2, bytes: 30));
    expect(archive.summaryFor(p.join(tmp.path, 'other.wav')), isNull);
  });

  test('an unknown file has no edits and is not recorded by looking it up', () {
    expect(archive.lookup(original), isEmpty);
    expect(archive.sources(), isEmpty);
    expect(archive.lookup(p.join(tmp.path, 'nope.wav')), isEmpty);
  });

  test('a moved or renamed original is found by its fingerprint', () {
    addEdit(original, 1);
    final moved = File(original).renameSync(p.join(tmp.path, 'renamed.wav')).path;
    expect(archive.lookup(moved).map((e) => e.number), [1]);
    expect(archive.sources().single.path, p.absolute(moved));
  });

  test('a copy next to the original gets its own (empty) history', () {
    addEdit(original, 1);
    final copy = File(original).copySync(p.join(tmp.path, 'copy.wav')).path;
    expect(archive.lookup(copy), isEmpty);
    expect(archive.lookup(original), hasLength(1));
  });

  test('if the original was changed in place, its old edits are not attached', () {
    addEdit(original, 1);
    File(original).writeAsBytesSync(List.filled(1000, 7));
    expect(archive.lookup(original), isEmpty);
    final s = archive.sources().single;
    expect(s.exists, isFalse, reason: 'shown as missing so it can be cleaned up');
    expect(archive.deleteMissing(), 1);
    expect(archive.sources(), isEmpty);
  });

  test('removing edits deletes their files; the last one removes the source', () {
    final a = addEdit(original, 1);
    final b = addEdit(original, 2);
    archive.removeEdit(original, a);
    expect(File(a).existsSync(), isFalse);
    expect(archive.lookup(original).map((e) => e.number), [2]);
    archive.removeEdit(original, b);
    expect(File(b).existsSync(), isFalse);
    expect(archive.sources(), isEmpty);
  });

  test('an edit whose file disappeared is dropped from the list', () {
    final a = addEdit(original, 1);
    addEdit(original, 2);
    File(a).deleteSync();
    expect(archive.lookup(original).map((e) => e.number), [2]);
  });

  test('sources list sizes and a missing original can be cleaned', () {
    addEdit(original, 1);
    final other = write('other.wav', List.filled(5000, 1)).path;
    addEdit(other, 1);
    addEdit(other, 2);
    expect(archive.sources().map((s) => (s.edits, s.bytes)), [(2, 30), (1, 10)]);
    File(other).deleteSync();
    expect(archive.sources().where((s) => !s.exists).single.edits, 2);
    expect(archive.deleteMissing(), 1);
    expect(archive.sources().single.path, p.absolute(original));
    expect(Directory(p.join(tmp.path, 'archive', 'files')).listSync(), hasLength(1));
  });

  testWidgets('the settings section lists originals and deletes after confirming', (tester) async {
    addEdit(original, 1);
    final other = write('gone.wav', List.filled(5000, 1)).path;
    addEdit(other, 1);
    File(other).deleteSync();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: ArchiveSection(archive: archive)),
        ),
      ),
    );
    expect(find.text('take.wav'), findsOneWidget);
    expect(find.textContaining('Original missing'), findsOneWidget);
    expect(find.textContaining('2 originals'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('archiveDeleteMissing')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('archiveDeleteConfirm')));
    await tester.pumpAndSettle();
    expect(find.text('gone.wav'), findsNothing);
    expect(find.byKey(const ValueKey('archiveDeleteMissing')), findsNothing);

    final id = archive.sources().single.id;
    await tester.tap(find.byKey(ValueKey('archiveDelete_$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(archive.sources(), hasLength(1));
    await tester.tap(find.byKey(ValueKey('archiveDelete_$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('archiveDeleteConfirm')));
    await tester.pumpAndSettle();
    expect(archive.sources(), isEmpty);
    expect(find.text('No archived edits.'), findsOneWidget);
  });

  test('stray files left in the archive are swept', () {
    final kept = addEdit(original, 1);
    final stray = File(p.join(p.dirname(kept), 'edit-1.wav.partial'))..writeAsStringSync('x');
    final unknown = Directory(p.join(tmp.path, 'archive', 'files', '999'))..createSync(recursive: true);
    archive.sweepOrphans();
    expect(File(kept).existsSync(), isTrue);
    expect(stray.existsSync(), isFalse);
    expect(unknown.existsSync(), isFalse);
  });
}
