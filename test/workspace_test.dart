import 'dart:async';
import 'dart:io';

import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:daylight_sound_lab/home/workspace.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

late Directory _dir;

/// 작업 탭을 열고 [names] 파일을 기록에 넣는다. 기록의 경로를 돌려준다 (마지막 것이 맨 위).
Future<List<String>> _openWorkspace(
  WidgetTester tester,
  FakeAudioEngine engine, {
  List<String> names = const ['a.wav', 'b.wav'],
  Size size = const Size(1400, 1000),
  Stream<List<String>>? openRequests,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final history = FileHistory(await SharedPreferences.getInstance());
  final paths = [for (final n in names) (File(p.join(_dir.path, n))..writeAsStringSync('')).path];
  await history.addAll(paths);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Workspace(
        history: history,
        engine: engine,
        onAbout: () {},
        recordingsDir: () async => _dir,
        pollInterval: const Duration(milliseconds: 10),
        openRequests: openRequests,
      ),
    ),
  );
  await tester.pump();
  return [for (final e in history.entries) e.path];
}

/// 홈 탭의 기록 줄을 눌러 연다.
Future<void> _openFromHome(WidgetTester tester, String path) async {
  final homeTab = find.byKey(const ValueKey('tabHome'));
  if (homeTab.evaluate().isNotEmpty) {
    await tester.tap(homeTab);
    await tester.pump();
  }
  await tester.tap(find.text(p.basename(path)).hitTestable().first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// 보고 있는 탭의 재생 단추를 누른다 (새 탭은 멈춘 채 열린다).
Future<void> _play(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('playPause')));
  await tester.pump(const Duration(milliseconds: 30));
  await tester.pump();
}

Finder _key(String prefix, String path) => find.byKey(ValueKey('${prefix}_$path'));

Future<void> _closeAll(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUp(() => _dir = Directory.systemTemp.createTempSync('workspace_test'));
  tearDown(() {
    try {
      _dir.deleteSync(recursive: true);
    } on FileSystemException {
      // 재생 화면의 작업 폴더가 늦게 풀릴 수 있다
    }
  });

  testWidgets('the tab bar is the title bar: home tab, memory, settings and about; no app bars below', (tester) async {
    await _openWorkspace(tester, FakeAudioEngine());
    expect(find.byKey(const ValueKey('workspaceTabs')), findsOneWidget);
    expect(find.byKey(const ValueKey('tabHome')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('workspaceTabs')), matching: find.byKey(const ValueKey('memoryInfo'))), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byKey(const ValueKey('dropZone')), findsOneWidget);
  });

  testWidgets('a new tab opens paused; opening another file keeps the first one playing', (tester) async {
    final engine = FakeAudioEngine();
    final [b, a] = await _openWorkspace(tester, engine);

    await _openFromHome(tester, a);
    expect(find.byKey(const ValueKey('workspaceTabs')), findsOneWidget);
    expect(find.byType(PlayerScreen), findsOneWidget);
    final first = engine.sessions.single;
    expect(first.playing, isFalse, reason: 'opening a file does not start playback');
    expect(_key('tabPlaying', a), findsNothing);
    await _play(tester);
    expect(first.playing, isTrue);
    expect(_key('tabPlaying', a), findsOneWidget);

    expect(find.byType(AppBar, skipOffstage: false), findsNothing, reason: 'the player draws no title bar of its own');
    // Esc는 탭을 닫지 않고 홈 탭으로 간다.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('dropZone')).hitTestable(), findsOneWidget);
    expect(first.disposed, isFalse);

    await _openFromHome(tester, b);
    expect(find.byType(PlayerScreen, skipOffstage: false), findsNWidgets(2));
    expect(engine.sessions, hasLength(2));
    expect(first.disposed, isFalse, reason: 'the first tab stays alive in the background');
    expect(_key('tabPlaying', a), findsOneWidget);
    expect(_key('tabPlaying', b), findsNothing, reason: 'the new tab is paused');
    await _play(tester);
    expect(_key('tabPlaying', b), findsOneWidget);

    // 재생 중 표시를 누르면 그 탭만 멈춘다.
    await tester.tap(_key('tabPlaying', a));
    await tester.pump(const Duration(milliseconds: 30));
    expect(first.playing, isFalse);
    expect(engine.sessions[1].playing, isTrue);
    expect(_key('tabPlaying', a), findsNothing);
    expect(_key('tabPlaying', b), findsOneWidget);

    await _closeAll(tester);
  });

  testWidgets('opening a file that already has a tab switches to it', (tester) async {
    final engine = FakeAudioEngine();
    final [b, a] = await _openWorkspace(tester, engine);
    await _openFromHome(tester, a);
    await _openFromHome(tester, b);
    await _openFromHome(tester, a);
    expect(engine.sessions, hasLength(2));
    expect(find.byType(PlayerScreen, skipOffstage: false), findsNWidgets(2));
    // a 탭이 보인다 (b는 뒤에 있다).
    final visible = tester.widget<PlayerScreen>(find.byType(PlayerScreen));
    expect(visible.path, p.normalize(a));
    await _closeAll(tester);
  });

  testWidgets('closing a tab disposes its player; closing the last hides the strip', (tester) async {
    final engine = FakeAudioEngine();
    final [b, a] = await _openWorkspace(tester, engine);
    await _openFromHome(tester, a);
    await _openFromHome(tester, b);
    final [sa, sb] = engine.sessions;

    // Ctrl+W는 보고 있는 탭(b)을 닫고 남은 탭(a)으로 간다.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump();
    expect(sb.disposed, isTrue);
    expect(sa.disposed, isFalse);
    expect(tester.widget<PlayerScreen>(find.byType(PlayerScreen)).path, p.normalize(a));

    await tester.tap(_key('tabClose', p.normalize(a)));
    await tester.pump();
    await tester.pump();
    expect(sa.disposed, isTrue);
    expect(find.byKey(const ValueKey('tabHome')), findsOneWidget, reason: 'the bar stays with just the home tab');
    expect(find.byKey(const ValueKey('dropZone')).hitTestable(), findsOneWidget);
  });

  testWidgets('many tabs shrink, then scroll with a tab list; home stays pinned; hidden playing tabs are flagged', (tester) async {
    final engine = FakeAudioEngine();
    final names = [for (var i = 0; i < 14; i++) 'track $i.wav'];
    final paths = (await _openWorkspace(tester, engine, names: names, size: const Size(1400, 2200))).reversed.toList();
    for (final path in paths.take(3)) {
      await _openFromHome(tester, path);
      await _play(tester);
    }
    // 셋이면 넉넉하다: 넘치지 않아 목록 단추가 없고, 탭은 최대 폭이다.
    expect(find.byKey(const ValueKey('tabOverflow')), findsNothing);
    expect(tester.getSize(_key('tab', p.normalize(paths[0]))).width, closeTo(220, 1));

    for (final path in paths.skip(3)) {
      await _openFromHome(tester, path);
      await _play(tester);
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tabOverflow')), findsOneWidget);
    expect(tester.getSize(_key('tab', p.normalize(paths[0]))).width, closeTo(110, 1));
    expect(find.byKey(const ValueKey('tabHome')).hitTestable(), findsOneWidget, reason: 'home is pinned outside the scroll');
    // 마지막에 연 탭(보고 있는 탭)은 화면 안에 있고, 첫 탭은 왼쪽으로 밀려 가려졌다. 둘 다 재생 중이다.
    expect(_key('tab', p.normalize(paths.last)).hitTestable(), findsOneWidget);
    expect(_key('tab', p.normalize(paths.first)).hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('tabHiddenPlaying')), findsOneWidget);

    // 목록에서 첫 파일을 고르면 그 탭으로 가고 화면 안으로 끌려 온다.
    await tester.tap(find.byKey(const ValueKey('tabOverflow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('tabListItem_${p.normalize(paths.first)}')));
    await tester.pumpAndSettle();
    expect(tester.widget<PlayerScreen>(find.byType(PlayerScreen)).path, p.normalize(paths.first));
    expect(_key('tab', p.normalize(paths.first)).hitTestable(), findsOneWidget);

    // 가려진 탭을 모두 멈추면 목록 단추의 점이 사라진다.
    for (final s in engine.sessions) {
      s.pause();
    }
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();
    expect(find.byKey(const ValueKey('tabHiddenPlaying')), findsNothing);
    await _closeAll(tester);
  });

  testWidgets('paths handed over by another launch open as tabs (an open one is reused)', (tester) async {
    final engine = FakeAudioEngine();
    final requests = StreamController<List<String>>();
    addTearDown(requests.close);
    final [b, a] = await _openWorkspace(tester, engine, openRequests: requests.stream);
    final text = File(p.join(_dir.path, 'notes.txt'))..writeAsStringSync('');

    requests.add([a, text.path]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_key('tab', p.normalize(a)), findsOneWidget);
    expect(find.textContaining("isn't an audio file"), findsOneWidget);

    requests.add([b]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    requests.add([a]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(engine.sessions, hasLength(2));
    expect(tester.widget<PlayerScreen>(find.byType(PlayerScreen)).path, p.normalize(a));
    await _closeAll(tester);
  });
}
