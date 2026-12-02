import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/audio_engine.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

Widget _host(AudioEngine engine, {Locale locale = const Locale('en')}) => MaterialApp(
      theme: AppTheme.dark(dense: true),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PlayerScreen(path: '/music/take 01.flac', engine: engine, pollInterval: const Duration(milliseconds: 10)),
    );

Text _text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key)));

void main() {
  testWidgets('opens, starts playing and shows the file facts', (tester) async {
    final engine = FakeAudioEngine();
    await tester.pumpWidget(_host(engine));
    await tester.pump();

    expect(engine.opened, ['/music/take 01.flac']);
    expect(engine.last!.calls, ['play']);
    expect(find.text('take 01.flac'), findsOneWidget);
    expect(_text(tester, 'facts').data, 'FLAC · 44.1 kHz · Stereo · 16-bit');
    expect(_text(tester, 'duration').data, '3:05');
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('play/pause button, Space, arrows and stop', (tester) async {
    final engine = FakeAudioEngine();
    await tester.pumpWidget(_host(engine));
    await tester.pump();
    final s = engine.last!;

    await tester.tap(find.byKey(const ValueKey('playPause')));
    await tester.pump();
    expect(s.playing, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(s.playing, isTrue);

    s.position = const Duration(seconds: 10);
    await tester.pump(const Duration(milliseconds: 20));
    expect(_text(tester, 'position').data, '0:10');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(s.calls.last, 'seek 15000');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(s.calls.last, 'seek 10000');
    s.position = const Duration(seconds: 2);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(s.calls.last, 'seek 0', reason: 'never seeks before the start');

    await tester.tap(find.byTooltip('Stop'));
    await tester.pump();
    expect(s.calls.sublist(s.calls.length - 2), ['pause', 'seek 0']);
  });

  testWidgets('seek bar seeks once, on release', (tester) async {
    final engine = FakeAudioEngine();
    await tester.pumpWidget(_host(engine));
    await tester.pump();
    final s = engine.last!;
    final bar = find.byKey(const ValueKey('seek'));

    await tester.drag(bar, const Offset(200, 0));
    await tester.pump();
    final seeks = s.calls.where((c) => c.startsWith('seek')).toList();
    expect(seeks, hasLength(1));
    expect(int.parse(seeks.single.split(' ').last), greaterThan(0));
  });

  testWidgets('volume slider reaches the session', (tester) async {
    final engine = FakeAudioEngine();
    await tester.pumpWidget(_host(engine));
    await tester.pump();
    await tester.tapAt(tester.getTopLeft(find.byKey(const ValueKey('volume'))) + const Offset(30, 24));
    await tester.pump();
    expect(engine.last!.volume, lessThan(0.5));
  });

  testWidgets('open failure shows the message and a way back', (tester) async {
    await tester.pumpWidget(_host(FakeAudioEngine(openError: 'unsupported codec'), locale: const Locale('ko')));
    await tester.pump();
    expect(find.text('take 01.flac 파일을 열 수 없습니다'), findsOneWidget);
    expect(find.text('unsupported codec'), findsOneWidget);
    expect(find.text('돌아가기'), findsOneWidget);
  });

  testWidgets('leaving the screen releases the session', (tester) async {
    final engine = FakeAudioEngine();
    await tester.pumpWidget(_host(engine));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(engine.last!.disposed, isTrue);
  });

  test('formatPosition', () {
    expect(formatPosition(const Duration(seconds: 5)), '0:05');
    expect(formatPosition(const Duration(minutes: 12, seconds: 3)), '12:03');
    expect(formatPosition(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
  });
}
