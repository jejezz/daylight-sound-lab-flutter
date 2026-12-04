import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/speed_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

Future<void> _open(
  WidgetTester tester,
  FakeAudioEngine engine, {
  Size size = const Size(1400, 1100),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PlayerScreen(
        path: '/music/take 01.flac',
        engine: engine,
        pollInterval: const Duration(milliseconds: 10),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
  await tester.pump();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

String _label(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('speedLabel'))).data!;

void main() {
  test('speeds read short', () {
    expect(formatSpeed(1), '1×');
    expect(formatSpeed(0.75), '0.75×');
    expect(formatSpeed(1.5), '1.5×');
    expect(formatSpeed(2), '2×');
    expect(kSpeedSteps.first, 0.5);
    expect(kSpeedSteps.last, 2.0);
  });

  testWidgets(
    'opens at normal speed without touching the engine, and the menu changes it',
    (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      expect(_label(tester), '1×');
      expect(engine.last!.calls.where((c) => c.startsWith('speed')), isEmpty);

      await _tap(tester, 'speedMenu');
      expect(find.text('1× (normal)'), findsOneWidget);
      await _tap(tester, 'speed_1.5');
      expect(engine.last!.speed, 1.5);
      expect(_label(tester), '1.5×');

      await _tap(tester, 'speedMenu');
      await _tap(tester, 'speed_1.5');
      expect(
        engine.last!.calls.where((c) => c.startsWith('speed')),
        hasLength(1),
        reason: 'the same speed is not sent again',
      );
    },
  );

  testWidgets('[ and ] step the speed and stop at the ends', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    Future<void> key(LogicalKeyboardKey k, int times) async {
      for (var i = 0; i < times; i++) {
        await tester.sendKeyEvent(k);
      }
      await tester.pump();
    }

    await key(LogicalKeyboardKey.bracketRight, 1);
    expect(engine.last!.speed, 1.25);
    await key(LogicalKeyboardKey.bracketRight, 9);
    expect(engine.last!.speed, 2.0);
    await key(LogicalKeyboardKey.bracketLeft, 2);
    expect(engine.last!.speed, 1.5);
    await key(LogicalKeyboardKey.bracketLeft, 20);
    expect(engine.last!.speed, 0.5);
    expect(_label(tester), '0.5×');
  });

  testWidgets('the speed carries over when an edit switches the session', (
    tester,
  ) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'speedMenu');
    await _tap(tester, 'speed_0.75');
    final first = engine.last!;
    await _tap(tester, 'stage_highPass_switch');
    await _tap(tester, 'filterApply');
    expect(
      engine.last,
      isNot(same(first)),
      reason: 'playing the working copy now',
    );
    expect(engine.last!.speed, 0.75);
  });
}
