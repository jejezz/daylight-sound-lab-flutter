import 'dart:io';

import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:daylight_sound_lab/home/home_screen.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/record/record_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

late Directory _dir;

Future<FileHistory> _openHome(WidgetTester tester, FakeAudioEngine engine) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final history = FileHistory(await SharedPreferences.getInstance());
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomeScreen(history: history, engine: engine, onAbout: () {}, recordingsDir: () async => _dir),
    ),
  );
  await tester.pump();
  return history;
}

/// 홈에서 [녹음]을 눌러 녹음 화면으로 가서 녹음을 시작한다.
Future<FakeRecording> _startRecording(WidgetTester tester, FakeAudioEngine engine) async {
  await tester.tap(find.byKey(const ValueKey('homeRecord')));
  await tester.pumpAndSettle();
  expect(find.byType(RecordScreen), findsOneWidget);
  await tester.tap(find.byKey(const ValueKey('recordStart')));
  await tester.pump();
  await tester.pump();
  return engine.lastRecording!;
}

String _text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  setUp(() => _dir = Directory.systemTemp.createTempSync('record_test'));
  tearDown(() => _dir.deleteSync(recursive: true));

  test('recording names are dated and never overwrite an existing file', () {
    final at = DateTime(2026, 12, 3, 15, 30, 12);
    final first = recordingPath(_dir, 'Recording', at);
    expect(p.basename(first), 'Recording 2026-12-03 15-30-12.wav');
    File(first).writeAsStringSync('');
    expect(p.basename(recordingPath(_dir, 'Recording', at)), 'Recording 2026-12-03 15-30-12 (2).wav');
    File('${p.join(_dir.path, 'Recording 2026-12-03 15-30-12 (2).wav')}.partial').writeAsStringSync('');
    expect(p.basename(recordingPath(_dir, 'Recording', at)), 'Recording 2026-12-03 15-30-12 (3).wav', reason: 'one is being written');
  });

  test('elapsed time and meter scale', () {
    expect(formatElapsed(const Duration(milliseconds: 3250)), '0:03.2');
    expect(formatElapsed(const Duration(minutes: 12, seconds: 5)), '12:05.0');
    expect(formatElapsed(const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 400)), '1:02:03.4');
    expect(LevelMeter.fraction(1), 1);
    expect(LevelMeter.fraction(0.1), closeTo(2 / 3, 1e-9), reason: '−20 dBFS');
    expect(LevelMeter.fraction(0.0001), 0);
    expect(LevelMeter.fraction(0), 0);
  });

  testWidgets('record from the home screen; stopping adds the file to history and opens it', (tester) async {
    final engine = FakeAudioEngine();
    final history = await _openHome(tester, engine);
    final rec = await _startRecording(tester, engine);
    expect(p.dirname(rec.path), _dir.path);
    expect(p.basename(rec.path), startsWith('Recording '));
    expect(_text(tester, 'recordFormat'), '48 kHz · stereo · 24-bit WAV');

    rec
      ..elapsed = const Duration(milliseconds: 3250)
      ..peak = 1.0;
    await tester.pump(const Duration(milliseconds: 60));
    expect(_text(tester, 'recordElapsed'), '0:03.2');
    expect(tester.widget<Text>(find.byKey(const ValueKey('recordClip'))).style?.backgroundColor, isNotNull, reason: 'clipped');

    await tester.tap(find.byKey(const ValueKey('recordStop')));
    await tester.pumpAndSettle();
    expect(rec.calls, ['stop']);
    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(tester.widget<PlayerScreen>(find.byType(PlayerScreen)).path, rec.path);
    expect(history.entries.first.path, p.normalize(rec.path));
  });

  testWidgets('Ctrl+R opens the record screen', (tester) async {
    await _openHome(tester, FakeAudioEngine());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(RecordScreen), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('without an input device the screen says so and stays ready to try again', (tester) async {
    final engine = FakeAudioEngine()..recordError = 'no audio input device';
    await _openHome(tester, engine);
    await tester.tap(find.byKey(const ValueKey('homeRecord')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recordStart')));
    await tester.pump();
    await tester.pump();
    expect(_text(tester, 'recordError'), 'Could not start recording: no audio input device');
    expect(find.byKey(const ValueKey('recordStart')), findsOneWidget);
  });

  testWidgets('going back while recording asks first; discarding cancels and opens nothing', (tester) async {
    final engine = FakeAudioEngine();
    final history = await _openHome(tester, engine);
    final rec = await _startRecording(tester, engine);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Discard the recording?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('recordKeep')));
    await tester.pumpAndSettle();
    expect(find.byType(RecordScreen), findsOneWidget);
    expect(rec.calls, isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recordDiscard')));
    await tester.pumpAndSettle();
    expect(rec.calls, ['cancel']);
    expect(find.byType(RecordScreen), findsNothing);
    expect(find.byType(PlayerScreen), findsNothing);
    expect(history.isEmpty, isTrue);
  });

  testWidgets('if the input device goes away the recording is kept up to there and opened', (tester) async {
    final engine = FakeAudioEngine();
    await _openHome(tester, engine);
    final rec = await _startRecording(tester, engine);
    rec
      ..elapsed = const Duration(seconds: 7)
      ..error = 'audio input: device unplugged';
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    expect(rec.calls, ['stop']);
    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(find.text('The input stopped; saved up to that point: audio input: device unplugged'), findsOneWidget);
  });

  testWidgets('lost audio is reported while recording', (tester) async {
    final engine = FakeAudioEngine();
    await _openHome(tester, engine);
    final rec = await _startRecording(tester, engine);
    rec.dropped = const Duration(milliseconds: 1500);
    await tester.pump(const Duration(milliseconds: 60));
    expect(_text(tester, 'recordDropped'), '1.5 s were lost because the disk could not keep up');
  });
}
