import 'dart:io';

import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:daylight_sound_lab/home/home_screen.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/record/record_screen.dart';
import 'package:daylight_sound_lab/record/record_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

late Directory _dir;

Future<FileHistory> _openHome(WidgetTester tester, FakeAudioEngine engine, {RecordSettings? settings}) async {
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
      home: HomeScreen(history: history, engine: engine, onAbout: () {}, recordSettings: settings, recordingsDir: () async => _dir),
    ),
  );
  await tester.pump();
  return history;
}

/// 홈에서 [녹음]을 눌러 녹음 화면으로 간다 (입력이 열려 모니터 중).
Future<FakeRecording> _openRecordScreen(WidgetTester tester, FakeAudioEngine engine) async {
  await tester.tap(find.byKey(const ValueKey('homeRecord')));
  await tester.pumpAndSettle();
  expect(find.byType(RecordScreen), findsOneWidget);
  return engine.lastRecording!;
}

/// 녹음 화면으로 가서 녹음을 시작한다.
Future<FakeRecording> _startRecording(WidgetTester tester, FakeAudioEngine engine) async {
  await _openRecordScreen(tester, engine);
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
    expect(p.dirname(rec.path!), _dir.path);
    expect(p.basename(rec.path!), startsWith('Recording '));
    expect(_text(tester, 'recordFormat'), '48 kHz · stereo · 24-bit WAV');

    rec
      ..elapsed = const Duration(milliseconds: 3250)
      ..peak = 1.0;
    await tester.pump(const Duration(milliseconds: 60));
    expect(_text(tester, 'recordElapsed'), '0:03.2');
    expect(tester.widget<Text>(find.byKey(const ValueKey('recordClip'))).style?.backgroundColor, isNotNull, reason: 'clipped');

    await tester.tap(find.byKey(const ValueKey('recordStop')));
    await tester.pumpAndSettle();
    expect(rec.calls, ['record', 'stop']);
    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(tester.widget<PlayerScreen>(find.byType(PlayerScreen)).path, rec.path);
    expect(history.entries.first.path, p.normalize(rec.path!));
  });

  testWidgets('Ctrl+R opens the record screen', (tester) async {
    await _openHome(tester, FakeAudioEngine());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(RecordScreen), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('without an input device the screen says so and tries again on start', (tester) async {
    final engine = FakeAudioEngine()..recordError = 'no audio input device';
    await _openHome(tester, engine);
    await tester.tap(find.byKey(const ValueKey('homeRecord')));
    await tester.pumpAndSettle();
    expect(_text(tester, 'recordError'), 'Could not open the input device: no audio input device');
    expect(engine.inputOpens, [null]);

    engine.recordError = null;
    await tester.tap(find.byKey(const ValueKey('recordStart')));
    await tester.pumpAndSettle();
    expect(engine.inputOpens, [null, null]);
    expect(engine.lastRecording!.calls, ['record']);
    expect(find.byKey(const ValueKey('recordError')), findsNothing);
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
    expect(rec.calls, ['record']);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recordDiscard')));
    await tester.pumpAndSettle();
    expect(rec.calls, ['record', 'cancel']);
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
    expect(rec.calls, ['record', 'stop']);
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
  testWidgets('the level shows before recording; going back then just closes the input', (tester) async {
    final engine = FakeAudioEngine();
    await _openHome(tester, engine);
    final rec = await _openRecordScreen(tester, engine);
    expect(engine.inputOpens, [null]);
    expect(_text(tester, 'recordElapsed'), '0:00.0');

    rec.peak = 1.0;
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.widget<Text>(find.byKey(const ValueKey('recordClip'))).style?.backgroundColor, isNotNull, reason: 'monitoring');
    expect(rec.calls, isEmpty, reason: 'nothing is written yet');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Discard the recording?'), findsNothing);
    expect(find.byType(RecordScreen), findsNothing);
    expect(rec.calls, ['cancel']);
  });

  testWidgets('choosing an input reopens it, is remembered, and is locked while recording', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = RecordSettings(prefs);
    final engine = FakeAudioEngine();
    await _openHome(tester, engine, settings: settings);
    final first = await _openRecordScreen(tester, engine);
    expect(find.text('Microphone (USB) (default)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('recordDevice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Line In').last);
    await tester.pumpAndSettle();
    expect(first.calls, ['cancel']);
    expect(engine.inputOpens, [null, 'wasapi:line']);
    expect(settings.deviceId, 'wasapi:line');

    await tester.tap(find.byKey(const ValueKey('recordStart')));
    await tester.pumpAndSettle();
    expect(_text(tester, 'recordFormat'), '44.1 kHz · mono · 24-bit WAV');
    expect(tester.widget<DropdownButton<String>>(find.byKey(const ValueKey('recordDevice'))).onChanged, isNull);
    expect(RecordSettings(prefs).deviceId, 'wasapi:line', reason: 'saved');
  });

  testWidgets('choosing the default input remembers "default", not its id', (tester) async {
    final settings = RecordSettings()..deviceId = 'wasapi:line';
    final engine = FakeAudioEngine();
    await _openHome(tester, engine, settings: settings);
    await _openRecordScreen(tester, engine);
    await tester.tap(find.byKey(const ValueKey('recordDevice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Microphone (USB) (default)').last);
    await tester.pumpAndSettle();
    expect(settings.deviceId, isNull);
    expect(engine.inputOpens, ['wasapi:line', null]);
  });

  testWidgets('a remembered input that is gone falls back to the default and says so', (tester) async {
    final settings = RecordSettings()..deviceId = 'wasapi:unplugged';
    final engine = FakeAudioEngine();
    await _openHome(tester, engine, settings: settings);
    await _openRecordScreen(tester, engine);
    expect(engine.inputOpens, ['wasapi:unplugged']);
    expect(_text(tester, 'recordFellBack'), 'The chosen device was not found; opened Microphone (USB) instead');
    expect(find.text('Microphone (USB) (default)'), findsOneWidget);
    expect(settings.deviceId, 'wasapi:unplugged', reason: 'kept for when it comes back');
  });

  testWidgets('pausing keeps the same take; resuming continues it', (tester) async {
    final engine = FakeAudioEngine();
    final history = await _openHome(tester, engine);
    final rec = await _startRecording(tester, engine);
    rec.elapsed = const Duration(seconds: 2);

    await tester.tap(find.byKey(const ValueKey('recordPause')));
    await tester.pump(const Duration(milliseconds: 60));
    expect(rec.calls, ['record', 'pause']);
    expect(_text(tester, 'recordFormat'), 'Paused — resuming continues the same file');
    expect(_text(tester, 'recordElapsed'), '0:02.0');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Discard the recording?'), findsOneWidget, reason: 'paused is still a take');
    await tester.tap(find.byKey(const ValueKey('recordKeep')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('recordResume')));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('recordPause')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('recordStop')));
    await tester.pumpAndSettle();
    expect(rec.calls, ['record', 'pause', 'resume', 'stop']);
    expect(history.entries.single.path, p.normalize(rec.path!));
  });

  testWidgets('while paused, what was recorded can be heard from a chosen point; resuming closes it', (tester) async {
    final engine = FakeAudioEngine();
    await _openHome(tester, engine);
    final rec = await _startRecording(tester, engine);
    rec.elapsed = const Duration(seconds: 12);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('recordListen')), findsNothing, reason: 'only while paused');

    await tester.tap(find.byKey(const ValueKey('recordPause')));
    await tester.pump();
    await tester.pump();
    expect(_text(tester, 'recordListenTime'), '0:07.0 / 0:12.0', reason: 'starts 5 s before the end');

    // 시작 위치를 옮기고 듣는다: 쓰던 파일(.partial)을 그 위치부터 연다.
    tester.widget<Slider>(find.byKey(const ValueKey('recordListenSlider'))).onChanged!(2000);
    await tester.pump();
    expect(_text(tester, 'recordListenTime'), '0:02.0 / 0:12.0');
    await tester.tap(find.byKey(const ValueKey('recordListenPlay')));
    await tester.pump();
    await tester.pump();
    expect(engine.opened, ['${rec.path}.partial']);
    final listening = engine.last!;
    expect(listening.calls, ['seek 2000', 'play']);

    // 듣는 동안 막대를 끌면 그리로 옮긴다.
    tester.widget<Slider>(find.byKey(const ValueKey('recordListenSlider'))).onChanged!(9000);
    await tester.pump();
    expect(listening.calls.last, 'seek 9000');

    await tester.tap(find.byKey(const ValueKey('recordResume')));
    await tester.pump();
    expect(listening.disposed, isTrue, reason: 'closed before writing on');
    expect(rec.calls, ['record', 'pause', 'resume']);
    expect(find.byKey(const ValueKey('recordListen')), findsNothing);
  });

  testWidgets('record buttons are red everywhere', (tester) async {
    final engine = FakeAudioEngine();
    await _openHome(tester, engine);
    Color? background(String key) =>
        tester.widget<ButtonStyleButton>(find.byKey(ValueKey(key))).style?.backgroundColor?.resolve(const {});
    final error = Theme.of(tester.element(find.byKey(const ValueKey('homeRecord')))).colorScheme.error;
    expect(background('homeRecord'), error);
    await _startRecording(tester, engine);
    await tester.tap(find.byKey(const ValueKey('recordPause')));
    await tester.pump();
    await tester.pump();
    expect(background('recordResume'), error);
  });

  testWidgets('the save folder can be changed and is remembered', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final other = Directory(p.join(_dir.path, 'takes'));
    final settings = RecordSettings();
    final engine = FakeAudioEngine();
    final asked = <String>[];
    String? popped;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => popped = await Navigator.of(context).push<String>(
              MaterialPageRoute(
                builder: (_) => RecordScreen(
                  engine: engine,
                  settings: settings,
                  defaultDir: () async => _dir,
                  pickFolder: (initial) async {
                    asked.add(initial);
                    return other.path;
                  },
                ),
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(_text(tester, 'recordSaveTo'), 'Saved to: ${_dir.path}');

    await tester.tap(find.byKey(const ValueKey('recordChangeFolder')));
    await tester.pumpAndSettle();
    expect(asked, [_dir.path]);
    expect(settings.folder, other.path);
    expect(_text(tester, 'recordSaveTo'), 'Saved to: ${other.path}');

    await tester.tap(find.byKey(const ValueKey('recordStart')));
    await tester.pumpAndSettle();
    expect(p.dirname(engine.lastRecording!.path!), other.path, reason: 'created when recording starts');
    expect(tester.widget<TextButton>(find.byKey(const ValueKey('recordChangeFolder'))).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('recordStop')));
    await tester.pumpAndSettle();
    expect(popped, engine.lastRecording!.path);
  });

  test('record settings survive a restart and ignore a broken value', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    RecordSettings(prefs)
      ..deviceId = 'wasapi:line'
      ..folder = '/takes';
    final back = RecordSettings(prefs);
    expect(back.deviceId, 'wasapi:line');
    expect(back.folder, '/takes');

    SharedPreferences.setMockInitialValues({RecordSettings.prefsKey: '[1, 2'});
    final broken = RecordSettings(await SharedPreferences.getInstance());
    expect(broken.deviceId, isNull);
    expect(broken.folder, isNull);
  });
}