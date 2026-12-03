import 'dart:io';

import 'package:daylight_sound_lab/archive/edit_archive.dart';
import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:daylight_sound_lab/home/home_screen.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

Future<FileHistory> _history({Map<String, Object> initial = const {}, DateTime Function()? clock}) async {
  SharedPreferences.setMockInitialValues(initial);
  return FileHistory(await SharedPreferences.getInstance(), clock: clock);
}

void main() {
  group('FileHistory', () {
    test('newest first, one row per file, survives reload', () async {
      var t = DateTime(2026, 12, 1, 9);
      final h = await _history(clock: () => t);
      await h.addAll(['/a/one.wav', '/a/two.mp3']);
      t = DateTime(2026, 12, 1, 10);
      await h.addAll(['/a/one.wav']);
      expect(h.entries.map((e) => e.path), [p.normalize('/a/one.wav'), p.normalize('/a/two.mp3')]);
      expect(h.entries.first.openedAt, DateTime(2026, 12, 1, 10));

      final reloaded = FileHistory(await SharedPreferences.getInstance());
      expect(reloaded.entries, h.entries);
    });

    test('keeps at most limit rows', () async {
      SharedPreferences.setMockInitialValues({});
      final h = FileHistory(await SharedPreferences.getInstance(), limit: 3);
      await h.addAll(['/1.wav', '/2.wav', '/3.wav', '/4.wav']);
      expect(h.entries, hasLength(3));
    });

    test('clear removes the stored value and restore brings it back', () async {
      final h = await _history();
      await h.addAll(['/a.wav', '/b.wav']);
      final before = await h.clear();
      expect(h.isEmpty, isTrue);
      expect((await SharedPreferences.getInstance()).containsKey(FileHistory.prefsKey), isFalse);
      await h.restore(before);
      expect(h.entries, before);
    });

    test('a broken stored value starts empty', () async {
      final h = await _history(initial: {FileHistory.prefsKey: '{not json'});
      expect(h.isEmpty, isTrue);
    });

    test('isAudioPath', () {
      expect(isAudioPath('/x/Song.FLAC'), isTrue);
      expect(isAudioPath('/x/notes.txt'), isFalse);
      expect(isAudioPath('/x/folder'), isFalse);
    });
  });

  group('HomeScreen', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sound_lab_home'));
    tearDown(() => dir.deleteSync(recursive: true));

    Widget host(FileHistory history, {Locale locale = const Locale('ko'), EditArchive? archive}) => MaterialApp(
      theme: AppTheme.dark(dense: true),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomeScreen(history: history, engine: FakeAudioEngine(), onAbout: () {}, archive: archive),
    );

    testWidgets('drop zone and history are shown even when history is empty', (tester) async {
      final h = await _history();
      await tester.pumpWidget(host(h));
      expect(find.byKey(const ValueKey('dropZone')), findsOneWidget);
      expect(find.text('기록'), findsOneWidget);
      expect(find.text('아직 연 파일이 없습니다. 위에 끌어다 놓거나 [파일 열기]를 누르세요.'), findsOneWidget);
      final clear = tester.widget<TextButton>(
        find.ancestor(of: find.text('지우기'), matching: find.byWidgetPredicate((w) => w is TextButton)),
      );
      expect(clear.onPressed, isNull);
    });

    testWidgets('a file with archived edits shows their count and total size; it updates when they change', (tester) async {
      final wav = File(p.join(dir.path, 'take1.wav'))..writeAsBytesSync(List.filled(2048, 1));
      final plain = File(p.join(dir.path, 'plain.wav'))..writeAsBytesSync(List.filled(2048, 2));
      final archive = EditArchive.open(Directory(p.join(dir.path, 'archive')));
      addTearDown(archive.dispose);
      final files = <String>[];
      for (var i = 0; i < 2; i++) {
        files.add(archive.newEditPath(wav.path)!);
        File(files.last).writeAsBytesSync([0]);
      }
      archive.addEdit(wav.path, number: 1, label: 'a', file: files[0], bytes: 3 << 20);
      archive.addEdit(wav.path, number: 2, label: 'b', file: files[1], bytes: 1 << 20);
      final h = await _history();
      await h.addAll([wav.path, plain.path]);
      await tester.pumpWidget(host(h, locale: const Locale('en'), archive: archive));

      expect(
        find.descendant(of: find.byKey(ValueKey('homeEdits_${h.entries.first.path}')), matching: find.text('2 edits · 4.0 MB')),
        findsOneWidget,
      );
      expect(find.byKey(ValueKey('homeEdits_${h.entries.last.path}')), findsNothing);

      archive.removeEdit(wav.path, files[0]);
      await tester.pump();
      expect(find.text('1 edit · 1.0 MB'), findsOneWidget);
    });

    testWidgets('a file opened while another page covers home shows up after going back', (tester) async {
      final wav = File(p.join(dir.path, 'take1.wav'))..writeAsBytesSync(List.filled(2048, 0));
      final later = File(p.join(dir.path, 'later.wav'))..writeAsBytesSync(List.filled(2048, 0));
      final h = await _history();
      await h.addAll([wav.path]);
      await tester.pumpWidget(host(h, locale: const Locale('en')));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('player'))));
      await tester.pumpAndSettle();
      await h.addAll([later.path]);
      await tester.pump();
      nav.pop();
      await tester.pumpAndSettle();
      expect(find.text('later.wav'), findsOneWidget);
      expect(find.text('take1.wav'), findsOneWidget);
    });

    testWidgets('lists files, marks missing ones, clear + undo', (tester) async {
      final wav = File(p.join(dir.path, 'take1.wav'))..writeAsBytesSync(List.filled(2048, 0));
      final h = await _history();
      await h.addAll([wav.path, p.join(dir.path, 'gone.mp3')]);
      await tester.pumpWidget(host(h, locale: const Locale('en')));

      expect(find.text('take1.wav'), findsOneWidget);
      expect(find.text('gone.mp3'), findsOneWidget);
      expect(find.textContaining('2.0 KB'), findsOneWidget);
      expect(find.textContaining('File not found'), findsOneWidget);

      await tester.tap(find.text('Clear'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // snack bar slides in
      expect(find.text('take1.wav'), findsNothing);
      expect(find.text('History cleared'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(find.text('take1.wav'), findsOneWidget);
    });
  });

  test('shortFolder', () {
    final home = p.join(p.separator, 'home', 'me');
    expect(shortFolder(p.join(home, 'Music', 'a.wav'), home: home), '~${p.separator}Music');
    expect(shortFolder(p.join(p.separator, 'v', 'w', 'x', 'y', 'z', 'a.wav'), home: home), '…${p.separator}y${p.separator}z');
  });
}
