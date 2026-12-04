import 'dart:io';

import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/loudness_info.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fake_audio_engine.dart';

const _rate = 44100;

void main() {
  late Directory tmp;
  late String original;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('loudness_');
    original = (File(
      p.join(tmp.path, 'talk.wav'),
    )..writeAsBytesSync([1, 2, 3])).path;
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  const fileStats = LoudnessStats(
    sampleRate: _rate,
    frames: 185 * _rate,
    integratedLufs: -18.34,
    momentaryMaxLufs: -9.81,
    shortTermMaxLufs: -12.06,
    rangeLu: 6.24,
    samplePeakDb: -0.04,
    truePeakDb: 0.31,
    clips: [(10 * _rate, 10 * _rate + 30), (100 * _rate, 100 * _rate + 8)],
    clipCount: 2,
  );

  Future<FakeAudioEngine> open(
    WidgetTester tester, {
    LoudnessStats? stats = fileStats,
  }) async {
    final engine = FakeAudioEngine()..waveLoudness = stats;
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PlayerScreen(
          path: original,
          engine: engine,
          pollInterval: const Duration(milliseconds: 10),
        ),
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

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pump();
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  testWidgets(
    'the bar shows the whole-file values measured with the waveform',
    (tester) async {
      await open(tester);
      expect(text(tester, 'loudnessScope'), 'Whole file');
      expect(text(tester, 'loudness_integrated'), '−18.3 LUFS');
      expect(text(tester, 'loudness_shortTerm'), '−12.1');
      expect(text(tester, 'loudness_momentary'), '−9.8');
      expect(text(tester, 'loudness_range'), '6.2 LU');
      expect(text(tester, 'loudness_samplePeak'), '±0.0 dBFS');
      expect(text(tester, 'loudness_truePeak'), '+0.3 dBTP');
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('loudness_truePeak')))
            .style!
            .color,
        isNotNull,
        reason: 'above −1 dBTP is flagged',
      );
      expect(text(tester, 'loudness_clips'), '2');
      expect(
        find.byKey(const ValueKey('clipMarks')),
        findsOneWidget,
        reason: 'clips are marked on the waveform',
      );
      await close(tester);
    },
  );

  testWidgets('clip arrows reveal each clip and play from a second before it', (
    tester,
  ) async {
    final engine = await open(tester);
    final session = engine.sessions.last;
    expect(text(tester, 'clipIndex'), '– / 2');
    await tap(tester, 'clipNext');
    expect(text(tester, 'clipIndex'), '1 / 2');
    expect(session.calls.last, 'seek 9000');
    await tap(tester, 'clipNext');
    expect(text(tester, 'clipIndex'), '2 / 2');
    expect(session.calls.last, 'seek 99000');
    await tap(tester, 'clipNext');
    expect(text(tester, 'clipIndex'), '1 / 2', reason: 'wraps around');
    await tap(tester, 'clipPrev');
    expect(text(tester, 'clipIndex'), '2 / 2');
    await close(tester);
  });

  testWidgets(
    'a selection is measured on its own after the drag settles; clearing it goes back to the file',
    (tester) async {
      final engine = await open(tester);
      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      final g = await tester.startGesture(
        Offset(rect.left + rect.width * 0.2, rect.center.dy),
      );
      await g.moveBy(const Offset(30, 0));
      await g.moveTo(Offset(rect.left + rect.width * 0.4, rect.center.dy));
      await g.up();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      expect(text(tester, 'loudnessScope'), 'Selection');
      expect(text(tester, 'loudnessEmpty'), 'Measuring…');
      expect(
        engine.loudnessRequests,
        isEmpty,
        reason: 'waits for the selection to settle',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final (path, start, span) = engine.loudnessRequests.single;
      expect(path, original);
      expect(start, closeTo(185 * 0.2, 1.5));
      expect(span, closeTo(185 * 0.2, 1.5));
      expect(text(tester, 'loudness_integrated'), '−30.0 LUFS');
      expect(text(tester, 'loudness_clips'), 'none');
      expect(
        find.byKey(const ValueKey('clipMarks')),
        findsOneWidget,
        reason: 'the waveform keeps the whole-file clips',
      );

      // 반복 단추처럼 구간이 그대로인 바뀜은 다시 재지 않는다.
      await tap(tester, 'selectionLoop');
      await tester.pump(const Duration(milliseconds: 400));
      expect(engine.loudnessRequests, hasLength(1));

      await tap(tester, 'selectionClear');
      expect(text(tester, 'loudnessScope'), 'Whole file');
      expect(text(tester, 'loudness_integrated'), '−18.3 LUFS');
      await close(tester);
    },
  );

  testWidgets('the header button hides the bar and the clip marks', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'loudnessToggle');
    expect(find.byKey(const ValueKey('loudnessBar')), findsNothing);
    expect(find.byKey(const ValueKey('clipMarks')), findsNothing);
    await tap(tester, 'loudnessToggle');
    expect(find.byKey(const ValueKey('loudnessBar')), findsOneWidget);
    await close(tester);
  });

  testWidgets('without values the bar says so', (tester) async {
    await open(tester, stats: null);
    expect(text(tester, 'loudnessEmpty'), 'Could not measure');
    expect(find.byKey(const ValueKey('clipMarks')), findsNothing);
    await close(tester);
  });

  test('levels are written with a real minus sign and one decimal', () {
    expect(formatLevel(-18.34), '−18.3');
    expect(formatLevel(0.26, signed: true), '+0.3');
    expect(formatLevel(-0.04, signed: true), '±0.0');
    expect(formatLevel(5.0), '5.0');
    expect(formatLevel(null), '—');
  });
}
