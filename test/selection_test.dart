import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/selection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

Widget _host(FakeAudioEngine engine) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PlayerScreen(path: '/music/take 01.flac', engine: engine, pollInterval: const Duration(milliseconds: 10)),
    );

Future<void> _open(WidgetTester tester, FakeAudioEngine engine) async {
  tester.view.physicalSize = const Size(1000, 1300);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_host(engine));
  await tester.pump();
  await tester.pump();
}

/// 파형의 [from]..[to](가로 비율)를 Shift를 누르고 끌어 고른다.
Future<void> _select(WidgetTester tester, double from, double to) async {
  final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  final g = await tester.startGesture(Offset(rect.left + rect.width * from, rect.center.dy));
  await g.moveBy(const Offset(30, 0)); // 끌기로 인식되는 거리
  await g.moveTo(Offset(rect.left + rect.width * to, rect.center.dy));
  await g.up();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void main() {
  group('SelectionRange', () {
    test('orders the two points, clamps to the file, and ignores empty drags', () {
      final s = SelectionRange();
      expect(s.isEmpty, isTrue);
      s.set(0.6, 0.2);
      expect((s.start, s.end), (0.2, 0.6));
      s.set(-1, 2);
      expect((s.start, s.end), (0.0, 1.0));
      s.set(0.5, 0.5);
      expect(s.isEmpty, isTrue);
    });

    test('clearing also turns looping off; notifies only on change', () {
      final s = SelectionRange()..set(0.1, 0.2);
      s.loop = true;
      var n = 0;
      s.addListener(() => n++);
      s.set(0.1, 0.2);
      expect(n, 0);
      s.clear();
      expect((s.isEmpty, s.loop, n), (true, false, 1));
      s.clear();
      expect(n, 1);
    });
  });

  group('selecting on the player screen', () {
    testWidgets('Shift+drag selects and shows the range; a plain drag still only seeks', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      expect(find.byKey(const ValueKey('selectionBar')), findsNothing);

      await _select(tester, 0.25, 0.5);
      expect(find.byKey(const ValueKey('selectionBar')), findsOneWidget);
      final text = tester.widget<Text>(find.byKey(const ValueKey('selectionRange'))).data!;
      expect(text, startsWith('0:46.'), reason: '누른 자리(185 s × 0.25 = 46.25 s)에서 시작: $text');
      expect(tester.widget<Text>(find.byKey(const ValueKey('selectionLength'))).data, matches(r'^4[5-7]\.\d\d s$')); // 약 46 s
      expect(engine.last!.calls.where((c) => c.startsWith('seek')), isEmpty, reason: 'selecting must not move the playhead');

      await tester.tap(find.byKey(const ValueKey('selectionClear')));
      await tester.pump();
      expect(find.byKey(const ValueKey('selectionBar')), findsNothing);

      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      final g = await tester.startGesture(Offset(rect.left + rect.width * 0.2, rect.center.dy));
      await g.moveBy(const Offset(30, 0));
      await g.moveTo(Offset(rect.left + rect.width * 0.5, rect.center.dy));
      await g.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('selectionBar')), findsNothing);
      expect(engine.last!.calls.where((c) => c.startsWith('seek')), hasLength(1));
    });

    testWidgets('dragging an end of the selection (no Shift) adjusts it; away from the ends it only seeks', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await _select(tester, 0.25, 0.5);
      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      final y = rect.center.dy;
      double x(double f) => rect.left + rect.width * f;

      // 끝(0.5)을 0.75로 끈다: 시작은 그대로.
      final g = await tester.startGesture(Offset(x(0.5) + 3, y));
      await g.moveBy(const Offset(30, 0));
      await g.moveTo(Offset(x(0.75), y));
      await g.up();
      await tester.pump();
      var text = tester.widget<Text>(find.byKey(const ValueKey('selectionRange'))).data!;
      expect(text, startsWith('0:46.'), reason: text);
      expect(tester.widget<Text>(find.byKey(const ValueKey('selectionLength'))).data, matches(r'^9[1-4]\.\d\d s$'), reason: '46 s → 92 s');
      expect(engine.last!.calls.where((c) => c.startsWith('seek')), isEmpty, reason: 'adjusting must not move the playhead');

      // 시작(0.25)을 0.1로 끈다: 끝은 그대로.
      final g2 = await tester.startGesture(Offset(x(0.25) - 3, y));
      await g2.moveBy(const Offset(-30, 0));
      await g2.moveTo(Offset(x(0.1), y));
      await g2.up();
      await tester.pump();
      text = tester.widget<Text>(find.byKey(const ValueKey('selectionRange'))).data!;
      expect(text, startsWith('0:18.'), reason: text);
      expect(tester.widget<Text>(find.byKey(const ValueKey('selectionLength'))).data, matches(r'^12[0-1]\.\d\d s$'), reason: '18.5 s → 138.75 s');

      // 끝을 시작 너머로 끌면 순서가 바뀐다.
      final g3 = await tester.startGesture(Offset(x(0.75), y));
      await g3.moveBy(const Offset(-30, 0));
      await g3.moveTo(Offset(x(0.05), y));
      await g3.up();
      await tester.pump();
      text = tester.widget<Text>(find.byKey(const ValueKey('selectionRange'))).data!;
      expect(text, startsWith('0:09.'), reason: text);

      // 끝에서 먼 곳을 끌면 선택은 그대로, 재생 위치만 옮긴다.
      final g4 = await tester.startGesture(Offset(x(0.9), y));
      await g4.moveBy(const Offset(30, 0));
      await g4.moveTo(Offset(x(0.95), y));
      await g4.up();
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const ValueKey('selectionRange'))).data, text);
      expect(engine.last!.calls.where((c) => c.startsWith('seek')), hasLength(1));
    });

    testWidgets('the same selection is painted on the spectrogram too and zoom keeps it', (tester) async {
      await _open(tester, FakeAudioEngine());
      await _select(tester, 0.3, 0.6);
      await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      await tester.pump();
      expect(find.byKey(const ValueKey('selectionBar')), findsOneWidget);
    });

    testWidgets('play selection jumps to its start and plays', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      engine.last!.playing = false;
      await _select(tester, 0.5, 0.75);
      await tester.tap(find.byKey(const ValueKey('selectionPlay')));
      await tester.pump();
      final seek = engine.last!.calls.lastWhere((c) => c.startsWith('seek'));
      expect(int.parse(seek.split(' ').last), closeTo(185000 * 0.5, 1500));
      expect(engine.last!.calls.last, 'play');
    });

    testWidgets('looping hands the range to the engine, which loops it itself (no seeks from the screen)', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await _select(tester, 0.2, 0.3);
      expect(engine.last!.loopCalls, isEmpty, reason: 'loop is off until the button is pressed');
      await tester.tap(find.byKey(const ValueKey('selectionLoop')));
      await tester.pump();
      final s = engine.last!;
      expect(engine.last!.loopCalls, hasLength(1));
      final (a, b) = engine.last!.loop!;
      expect(a.inMilliseconds, closeTo(185000 * 0.2, 400));
      expect(b.inMilliseconds, closeTo(185000 * 0.3, 400));

      // 구간 끝을 넘어도 화면은 아무것도 하지 않는다 (되감기는 엔진 몫).
      s.calls.clear();
      s.position = Duration(milliseconds: (185000 * 0.31).round());
      await tester.pump(const Duration(milliseconds: 30));
      expect(s.calls.where((c) => c.startsWith('seek')), isEmpty);

      // 끄면 엔진도 끈다.
      await tester.tap(find.byKey(const ValueKey('selectionLoop')));
      await tester.pump();
      expect(engine.last!.loop, isNull);
    });

    testWidgets('moving an end of a looping selection updates the engine once, after the hand stops', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await _select(tester, 0.2, 0.3);
      await tester.tap(find.byKey(const ValueKey('selectionLoop')));
      await tester.pump();
      engine.last!.loopCalls.clear();

      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      double x(double f) => rect.left + rect.width * f;
      final g = await tester.startGesture(Offset(x(0.3) + 2, rect.center.dy));
      await g.moveBy(const Offset(30, 0));
      for (final f in [0.35, 0.4, 0.45]) {
        await g.moveTo(Offset(x(f), rect.center.dy));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(engine.last!.loopCalls, isEmpty, reason: 'still dragging: nothing sent yet');
      await g.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(engine.last!.loopCalls, hasLength(1));
      expect(engine.last!.loop!.$2.inMilliseconds, closeTo(185000 * 0.45, 600));
    });

    testWidgets('clearing the selection turns the engine loop off', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await _select(tester, 0.2, 0.3);
      await tester.tap(find.byKey(const ValueKey('selectionLoop')));
      await tester.pump();
      expect(engine.last!.loop, isNotNull);
      await tester.tap(find.byKey(const ValueKey('selectionClear')));
      await tester.pump();
      expect(engine.last!.loop, isNull);
    });

    testWidgets('without looping, playback runs past the end of the selection', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await _select(tester, 0.2, 0.3);
      final s = engine.last!;
      s.calls.clear();
      s.position = Duration(milliseconds: (185000 * 0.5).round());
      await tester.pump(const Duration(milliseconds: 30));
      expect(s.calls.where((c) => c.startsWith('seek')), isEmpty);
    });
  });

  group('selection as the noise sample', () {
    testWidgets('measures only that range, switches noise reduction on, and can go back to automatic', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await _select(tester, 0.1, 0.2);
      await tester.tap(find.byKey(const ValueKey('selectionAsNoise')));
      await tester.pump();
      await tester.pumpAndSettle(); // 필터 독이 펼쳐진다

      expect(engine.noiseProfileRequests, isEmpty, reason: 'the automatic measurement is not used');
      expect(engine.noiseProfileRangeRequests, hasLength(1));
      final (start, span) = engine.noiseProfileRangeRequests.single;
      expect(start, closeTo(18.5, 1.0));
      expect(span, closeTo(18.5, 1.0));
      expect(tester.widget<Switch>(find.byKey(const ValueKey('noiseSwitch'))).value, isTrue);
      expect(engine.last!.noiseCalls.last, (true, 0.5));
      expect(find.byKey(const ValueKey('noiseFromSelection')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('noiseAuto')));
      await tester.pump();
      await tester.pump();
      expect(engine.noiseProfileRequests, ['/music/take 01.flac'], reason: 'back to measuring the whole file');
      expect(find.byKey(const ValueKey('noiseFromSelection')), findsNothing);
      expect(engine.last!.noiseCalls.last, (true, 0.5));
    });

    testWidgets('a selection that cannot be measured says so and leaves noise reduction as it was', (tester) async {
      final engine = FakeAudioEngine()..noiseProfileRangeError = 'too short';
      await _open(tester, engine);
      await _select(tester, 0.1, 0.12);
      await tester.tap(find.byKey(const ValueKey('selectionAsNoise')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('noiseRangeFailed')), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(const ValueKey('noiseSwitch'))).value, isFalse);
      expect(engine.last!.noiseCalls, isEmpty);
    });
  });
}
