import 'dart:io';

import 'package:daylight_sound_lab/archive/edit_archive.dart';
import 'package:daylight_sound_lab/archive/edit_bundle.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'fake_audio_engine.dart';

const _rate = 44100;
const _secs = 185.0; // FakeAudioEngine.defaultInfo의 길이

void main() {
  late Directory tmp;
  late EditArchive archive;
  late String original;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('segment_edit_');
    archive = EditArchive.open(Directory(p.join(tmp.path, 'archive')));
    original = (File(p.join(tmp.path, 'talk.wav'))..writeAsBytesSync(List.generate(5000, (i) => i % 7))).path;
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

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  Future<void> select(WidgetTester tester, double from, double to) async {
    final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final g = await tester.startGesture(Offset(rect.left + rect.width * from, rect.center.dy));
    await g.moveBy(const Offset(30, 0));
    await g.moveTo(Offset(rect.left + rect.width * to, rect.center.dy));
    await g.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> edit(WidgetTester tester, String op, {String menu = 'selectionEditMenu'}) async {
    await tap(tester, menu);
    await tap(tester, 'segmentEdit_$op');
  }

  /// 원본 프레임 [a]가 [sec]초 근처인가 (끌기로 고른 위치라 화소만큼 어긋난다).
  Matcher near(double sec) => closeTo(sec * _rate, _rate * 0.6);

  testWidgets('cut makes a new edit from the original with the rest joined; the original and earlier edits stay', (tester) async {
    final engine = await open(tester);
    await select(tester, 0.2, 0.3);
    await edit(tester, 'cut');

    final r = engine.exportRequests.single;
    expect(r.path, original, reason: 'every edit is made from the original');
    expect(r.filters, isEmpty);
    final segs = r.timeline!.segments;
    expect(segs, hasLength(2));
    expect(segs[0].start, 0);
    expect(segs[0].end, near(_secs * 0.2));
    expect(segs[1].start, near(_secs * 0.3));
    expect(segs[1].end, isNull, reason: 'the rest runs to the end of the file');
    expect(find.byKey(const ValueKey('historyEntry_0')), findsOneWidget, reason: 'the original stays');
    expect(find.byKey(const ValueKey('historyEntry_1')), findsOneWidget);
    expect(find.textContaining('Cut '), findsWidgets);
    expect(find.byKey(const ValueKey('selectionBar')), findsNothing, reason: 'the old selection no longer fits');
    expect(archive.lookup(original).single.timeline, r.timeline, reason: 'the cut list is archived with the edit');
    await close(tester);
  });

  testWidgets('a second edit maps through the first; apply keeps the cuts and adds the filters', (tester) async {
    final engine = await open(tester);
    await select(tester, 0.2, 0.3);
    await edit(tester, 'cut');
    final first = engine.exportRequests.single.timeline!;

    // 변경1에서 앞 10%를 무음으로: 아직 잘린 곳 앞이라 원본 위치도 같다.
    await select(tester, 0.0, 0.1);
    await edit(tester, 'silence');
    final second = engine.exportRequests.last.timeline!;
    expect(second.segments.first.silence, isTrue);
    expect(second.segments.first.length, near(_secs * 0.1));
    expect(second.segments.last, first.segments.last, reason: 'the part after the first cut is untouched');
    expect(second.edits, 2);

    // [지금 반영]은 지금 칸의 구간 목록을 그대로 두고 필터만 바꾼다.
    await tap(tester, 'stage_highPass_switch');
    await tap(tester, 'filterApply');
    final applied = engine.exportRequests.last;
    expect(applied.timeline, second);
    expect(applied.filters, isNotEmpty);
    expect(find.textContaining('2 segment edits'), findsWidgets);
    await close(tester);
  });

  testWidgets('cutting from a filtered edit keeps its filters; Delete cuts; keep leaves only the range', (tester) async {
    final engine = await open(tester);
    await tap(tester, 'stage_gain_switch');
    await tap(tester, 'filterApply');
    expect(engine.exportRequests.single.timeline, isNull);

    await select(tester, 0.5, 0.6);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    final cut = engine.exportRequests.last;
    expect(cut.timeline!.segments, hasLength(2));
    expect(cut.filters.map((f) => f.kind.name), ['gain'], reason: 'the edit it was cut from had a gain stage');

    await select(tester, 0.1, 0.2);
    await edit(tester, 'keep');
    final kept = engine.exportRequests.last.timeline!.segments;
    expect(kept, hasLength(1));
    expect(kept.single.start, near(_secs * 0.1));
    expect(kept.single.length, near(_secs * 0.1));
    expect(find.byKey(const ValueKey('historyEntry_3')), findsOneWidget);
    await close(tester);
  });

  testWidgets('insert silence asks for a length and inserts it at the playhead when nothing is selected', (tester) async {
    final engine = await open(tester);
    await edit(tester, 'insertSilence', menu: 'segmentEditMenu');
    await tester.enterText(find.byKey(const ValueKey('insertSilenceSeconds')), '0');
    await tap(tester, 'insertSilenceConfirm');
    expect(find.text('Enter 0.01–600 seconds'), findsOneWidget);
    expect(engine.exportRequests, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('insertSilenceSeconds')), '2.5');
    await tap(tester, 'insertSilenceConfirm');
    expect(engine.exportRequests.single.timeline!.segments, const [
      TimelineSegment.silence(2 * _rate + _rate ~/ 2),
      TimelineSegment.source(0, null),
    ]);
    await close(tester);
  });

  testWidgets('the selection-only items are off without a selection', (tester) async {
    await open(tester);
    await tap(tester, 'segmentEditMenu');
    for (final op in ['cut', 'keep', 'silence']) {
      expect(tester.widget<MenuItemButton>(find.byKey(ValueKey('segmentEdit_$op'))).onPressed, isNull, reason: op);
    }
    expect(tester.widget<MenuItemButton>(find.byKey(const ValueKey('segmentEdit_insertSilence'))).onPressed, isNotNull);
    await close(tester);
  });

  testWidgets('preview on a cut edit plays the original with only the cuts, so the timeline matches', (tester) async {
    final engine = await open(tester);
    await select(tester, 0.2, 0.3);
    await edit(tester, 'cut');
    final timeline = engine.exportRequests.single.timeline;
    await tap(tester, 'stage_highPass_switch');
    await tap(tester, 'filterPreview');

    final base = engine.exportRequests.last;
    expect(engine.exportRequests, hasLength(2));
    expect(base.path, original);
    expect(base.timeline, timeline);
    expect(base.filters, isEmpty, reason: 'the filters are applied live on top');
    expect(p.isWithin(archive.root.path, base.dest), isFalse, reason: 'a temporary copy, not an archived edit');
    expect(engine.opened.last, base.dest);
    expect(archive.lookup(original), hasLength(1));

    // 한 번 만든 사본은 다시 쓴다.
    await tap(tester, 'filterPreview');
    await tap(tester, 'filterPreview');
    expect(engine.exportRequests, hasLength(2));
    await close(tester);
  });

  test('an archive made before segment edits gains the timeline column and keeps its edits', () {
    final root = Directory(p.join(tmp.path, 'old'))..createSync();
    final db = sqlite3.open(p.join(root.path, 'edits.db'));
    db.execute('''
      CREATE TABLE sources (id INTEGER PRIMARY KEY, path_key TEXT NOT NULL UNIQUE, path TEXT NOT NULL, size INTEGER NOT NULL,
        mtime INTEGER NOT NULL, fingerprint TEXT NOT NULL);
      CREATE TABLE edits (source_id INTEGER NOT NULL, number INTEGER NOT NULL, label TEXT NOT NULL, settings TEXT,
        noise_strength REAL, file TEXT NOT NULL, bytes INTEGER NOT NULL, created INTEGER NOT NULL, PRIMARY KEY (source_id, number));
      CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    ''');
    db.userVersion = 2;
    db.close();

    final old = EditArchive.open(root);
    addTearDown(old.dispose);
    final file = old.newEditPath(original)!;
    File(file).writeAsBytesSync([1, 2, 3]);
    final t = Timeline.whole.cut(10, 20);
    old.addEdit(original, number: 1, label: 'Cut', file: file, bytes: 3, timeline: t);
    expect(old.lookup(original).single.timeline, t);
  });

  test('bundles carry the cut list; bundles without one still read', () {
    final t = Timeline.whole.cut(10, 20).toJson();
    const base = {'number': 1, 'label': 'Cut', 'created': 5, 'bytes': 9, 'entry': 'edits/edit-1.wav'};
    final e = BundleEdit.fromJson({...base, 'timeline': t});
    expect(BundleEdit.fromJson(e.toJson()).timeline, t);
    expect(BundleEdit.fromJson(base).timeline, isNull);
    expect(() => BundleEdit.fromJson({...base, 'timeline': 3}), throwsA(isA<BundleException>()));
  });
}
