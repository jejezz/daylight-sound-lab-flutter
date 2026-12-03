import 'dart:io';

import 'package:daylight_sound_lab/archive/edit_archive.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fake_audio_engine.dart';

void main() {
  late Directory tmp;
  late EditArchive archive;
  late String original;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('archive_player_');
    archive = EditArchive.open(Directory(p.join(tmp.path, 'archive')));
    original = (File(p.join(tmp.path, 'take.wav'))..writeAsBytesSync(List.generate(5000, (i) => i % 7))).path;
  });

  tearDown(() {
    archive.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<FakeAudioEngine> open(WidgetTester tester) async {
    final engine = FakeAudioEngine()..writeExportFiles = true;
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PlayerScreen(path: original, engine: engine, pollInterval: const Duration(milliseconds: 10), archive: archive),
      ),
    );
    await tester.pump();
    await tester.pump();
    return engine;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  bool on(WidgetTester tester, String kind) => tester.widget<Switch>(find.byKey(ValueKey('stage_${kind}_switch'))).value;

  testWidgets('edits are kept in the archive and come back when the original is opened again', (tester) async {
    var engine = await open(tester);
    await tap(tester, 'stage_highPass_switch');
    await tap(tester, 'filterApply');
    final first = engine.exportRequests.single.dest;
    expect(p.isWithin(archive.root.path, first), isTrue, reason: 'written into the archive, not a temp folder');
    await tap(tester, 'stage_lowPass_switch');
    await tap(tester, 'filterApply');
    expect(archive.lookup(original).map((e) => e.number), [1, 2]);
    await close(tester);
    expect(File(first).existsSync(), isTrue, reason: 'leaving the screen keeps archived edits');

    engine = await open(tester);
    final edits = archive.lookup(original);
    expect(engine.opened.single, edits.last.path, reason: 'continues from the latest edit');
    expect(find.byKey(const ValueKey('historyEntry_2')), findsOneWidget);
    expect(find.text('Edit 2'), findsOneWidget);
    expect((on(tester, 'highPass'), on(tester, 'lowPass')), (true, true), reason: 'its filter settings are back');
    expect(find.textContaining('Restored 2 edits'), findsOneWidget);

    await tap(tester, 'historyEntry_1');
    expect(engine.opened.last, first);
    expect((on(tester, 'highPass'), on(tester, 'lowPass')), (true, false));
    await close(tester);
  });

  testWidgets('deleting an entry removes it from the archive; applying again from the original keeps the others', (tester) async {
    final engine = await open(tester);
    await tap(tester, 'stage_gain_switch');
    await tap(tester, 'filterApply');
    await tap(tester, 'filterApply');
    await tap(tester, 'filterApply');
    final files = engine.exportRequests.map((r) => r.dest).toList();
    expect(archive.lookup(original), hasLength(3));

    await tap(tester, 'historyDelete_2');
    await tap(tester, 'historyDeleteConfirm');
    expect(archive.lookup(original).map((e) => e.number), [1, 3]);
    expect(File(files[1]).existsSync(), isFalse);

    // 원본으로 돌아가 새로 반영해도 다른 칸은 남고 새 칸이 맨 뒤에 붙는다 (변경본은 저마다 원본에서 만든다).
    await tap(tester, 'historyEntry_0');
    await tap(tester, 'stage_gain_switch');
    await tap(tester, 'filterApply');
    expect(engine.exportRequests.last.path, original);
    expect(archive.lookup(original).map((e) => e.number), [1, 3, 4]);
    expect(File(files[0]).existsSync(), isTrue);
    expect(File(files[2]).existsSync(), isTrue);
    await close(tester);
  });
}
