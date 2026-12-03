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

    testWidgets('looping sends the playhead back to the start once it reaches the end', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await _select(tester, 0.2, 0.3);
      await tester.tap(find.byKey(const ValueKey('selectionLoop')));
      await tester.pump();
      final s = engine.last!;
      s.calls.clear();
      s.position = Duration(milliseconds: (185000 * 0.29).round());
      await tester.pump(const Duration(milliseconds: 30));
      expect(s.calls.where((c) => c.startsWith('seek')), isEmpty, reason: 'still inside');

      s.position = Duration(milliseconds: (185000 * 0.31).round());
      await tester.pump(const Duration(milliseconds: 30));
      final seek = s.calls.firstWhere((c) => c.startsWith('seek'));
      expect(int.parse(seek.split(' ').last), closeTo(185000 * 0.2, 1500));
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
      await tester.pump();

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
