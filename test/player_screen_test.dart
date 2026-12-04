import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/audio_engine.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/spectrogram.dart';
import 'package:daylight_sound_lab/player/spectrogram_view.dart';
import 'package:daylight_sound_lab/player/waveform.dart';
import 'package:daylight_sound_lab/player/waveform_view.dart';
import 'package:daylight_sound_lab/theme/app_theme.dart';
import 'dart:async';
import 'dart:typed_data';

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

/// 화면이 낮으면 아래쪽 단추가 스크롤 밖에 있다: 한 화면에 다 보이게 키운다.
void _tallWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Text _text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key)));

/// 노이즈 억제는 오른쪽 필터 독에 있다: 독을 펼친다 ([expand]면 강도 슬라이더가 있는 칸도 연다).
Future<void> _openNoise(WidgetTester tester, {bool expand = false}) async {
  await tester.tap(find.byKey(const ValueKey('dockToggleRight')));
  await tester.pumpAndSettle();
  if (expand) {
    await tester.tap(find.byKey(const ValueKey('stage_noise_open')));
    await tester.pumpAndSettle();
  }
}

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

  // 기본 창(1200×720)에서 제목줄·탭 줄·여백을 빼면 재생 화면은 600 px보다 낮다: 분석 카드만 스크롤하고 재생 단추는 늘 보인다.
  testWidgets('keeps the transport controls on screen in a low window', (tester) async {
    tester.view.physicalSize = const Size(1200, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final engine = FakeAudioEngine();
    await tester.pumpWidget(_host(engine));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('playerScroll')), findsOneWidget);
    final play = tester.getRect(find.byKey(const ValueKey('playPause')));
    expect(play.bottom, lessThanOrEqualTo(560));
    expect(tester.getSize(find.byKey(const ValueKey('waveform'))).height, 110);
    await tester.tap(find.byKey(const ValueKey('playPause')));
    await tester.pump();
    expect(engine.last!.calls.last, 'pause');
  });

  testWidgets('play/pause button, Space, arrows and stop', (tester) async {
    final engine = FakeAudioEngine();
    _tallWindow(tester);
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

  group('noise reduction', () {
    testWidgets('is off by default and measures the file the first time it is switched on', (tester) async {
      _tallWindow(tester);
      final engine = FakeAudioEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();
      final s = engine.last!;
      expect(s.noiseCalls, isEmpty);
      expect(engine.noiseProfileRequests, isEmpty);

      await _openNoise(tester);
      await tester.tap(find.byKey(const ValueKey('noiseSwitch')));
      await tester.pump();
      await tester.pump();
      expect(engine.noiseProfileRequests, ['/music/take 01.flac']);
      expect(s.noiseCalls, [(true, 0.5)]);

      // 껐다 켜도 다시 재지 않는다.
      await tester.tap(find.byKey(const ValueKey('noiseSwitch')));
      await tester.pump();
      expect(s.noiseCalls.last, (false, 0.5));
      await tester.tap(find.byKey(const ValueKey('noiseSwitch')));
      await tester.pump();
      await tester.pump();
      expect(engine.noiseProfileRequests, hasLength(1));
      expect(s.noiseCalls.last, (true, 0.5));
    });

    testWidgets('the strength is applied once, when the slider is released', (tester) async {
      _tallWindow(tester);
      final engine = FakeAudioEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();
      final s = engine.last!;
      await _openNoise(tester, expand: true);
      await tester.tap(find.byKey(const ValueKey('noiseSwitch')));
      await tester.pump();
      await tester.pump();
      s.noiseCalls.clear();

      final slider = find.descendant(of: find.byKey(const ValueKey('noiseStrength')), matching: find.byType(Slider));
      final gesture = await tester.startGesture(tester.getCenter(slider));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(s.noiseCalls, isEmpty, reason: 'nothing while dragging');
      await gesture.up();
      await tester.pump();
      expect(s.noiseCalls, hasLength(1));
      expect(s.noiseCalls.single.$1, isTrue);
      expect(s.noiseCalls.single.$2, greaterThan(0.5));
    });

    testWidgets('if the noise cannot be measured it stays off and says so', (tester) async {
      _tallWindow(tester);
      final engine = FakeAudioEngine()..noiseProfileError = 'no sound';
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();

      await _openNoise(tester);
      await tester.tap(find.byKey(const ValueKey('noiseSwitch')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('noiseFailed')), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(const ValueKey('noiseSwitch'))).value, isFalse);
      expect(engine.last!.noiseCalls, isEmpty);
      expect(engine.last!.playing, isTrue);
    });
  });

  group('spectrogram', () {
    testWidgets('is requested for the file and shown under the waveform', (tester) async {
      final engine = FakeAudioEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();

      expect(engine.spectrogramRequests, ['/music/take 01.flac']);
      expect(find.byKey(const ValueKey('spectrogram')), findsOneWidget);
      expect(find.byType(SpectrogramPlaceholder), findsNothing);
      expect(tester.getTopLeft(find.byKey(const ValueKey('spectrogram'))).dy,
          greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('waveform'))).dy));
    });

    testWidgets('shows a placeholder while it is computed, without holding up playback', (tester) async {
      final engine = _SlowSpectrogramEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();

      expect(find.byType(SpectrogramPlaceholder), findsOneWidget);
      expect(find.byKey(const ValueKey('waveform')), findsOneWidget, reason: 'the waveform does not wait for it');
      expect(engine.last!.calls, ['play']);

      engine.finish();
      await tester.pump();
      await tester.pump();
      expect(find.byType(SpectrogramPlaceholder), findsNothing);
      expect(find.byKey(const ValueKey('spectrogram')), findsOneWidget);
    });

    testWidgets('a click seeks to that fraction of the duration', (tester) async {
      final engine = FakeAudioEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();
      // 낮은 창에서는 분석 카드가 스크롤된다: 사용자처럼 보이게 굴린 뒤 누른다.
      await tester.ensureVisible(find.byKey(const ValueKey('spectrogram')));
      await tester.pump();
      final rect = tester.getRect(find.byKey(const ValueKey('spectrogram')));

      await tester.tapAt(Offset(rect.left + rect.width * 0.5, rect.center.dy));
      await tester.pump();
      final seek = engine.last!.calls.lastWhere((c) => c.startsWith('seek'));
      expect(int.parse(seek.split(' ').last), closeTo(92500, 185000 / rect.width + 1));
    });

    testWidgets('if it fails, nothing is shown and playback continues', (tester) async {
      final engine = FakeAudioEngine()..spectrogramError = 'too short';
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('spectrogram')), findsNothing);
      expect(find.byType(SpectrogramPlaceholder), findsNothing);
      expect(engine.last!.playing, isTrue);
    });
  });

  group('waveform', () {
    int seekMs(FakeSession s) => int.parse(s.calls.lastWhere((c) => c.startsWith('seek')).split(' ').last);

    testWidgets('is requested for the file and replaces the seek slider', (tester) async {
      final engine = FakeAudioEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();

      expect(engine.waveformRequests, ['/music/take 01.flac']);
      expect(find.byKey(const ValueKey('waveform')), findsOneWidget);
      expect(find.byKey(const ValueKey('seek')), findsNothing);
    });

    testWidgets('shows a placeholder of the same height while it is computed', (tester) async {
      final engine = _SlowWaveformEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();

      expect(find.byType(WaveformPlaceholder), findsOneWidget);
      expect(find.byKey(const ValueKey('waveform')), findsNothing);
      expect(engine.last!.calls, ['play'], reason: 'playback must not wait for the waveform');

      engine.finish();
      await tester.pump();
      await tester.pump();
      expect(find.byType(WaveformPlaceholder), findsNothing);
      expect(find.byKey(const ValueKey('waveform')), findsOneWidget);
    });

    testWidgets('a click seeks to that fraction of the duration', (tester) async {
      final engine = FakeAudioEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();
      final s = engine.last!;
      final box = find.byKey(const ValueKey('waveform'));
      final rect = tester.getRect(box);

      await tester.tapAt(Offset(rect.left + rect.width * 0.25, rect.center.dy));
      await tester.pump();
      // 3:05 = 185 000 ms의 4분의 1
      expect(seekMs(s), closeTo(185000 * 0.25, 185000 / rect.width + 1));
    });

    testWidgets('dragging follows the pointer and seeks once, on release', (tester) async {
      final engine = FakeAudioEngine();
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();
      final s = engine.last!;
      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));

      final gesture = await tester.startGesture(Offset(rect.left + 10, rect.center.dy));
      await gesture.moveTo(Offset(rect.left + rect.width * 0.5, rect.center.dy));
      await tester.pump();
      expect(s.calls.where((c) => c.startsWith('seek')), isEmpty, reason: 'no seek while dragging');
      expect(_text(tester, 'position').data, '1:32', reason: 'the clock follows the drag (half of 3:05)');

      await gesture.up();
      await tester.pump();
      expect(s.calls.where((c) => c.startsWith('seek')), hasLength(1));
      expect(seekMs(s), closeTo(92500, 185000 / rect.width + 1));
    });

    testWidgets('if it fails, playback continues and the slider seeks instead', (tester) async {
      final engine = FakeAudioEngine()..waveformError = 'decode failed';
      await tester.pumpWidget(_host(engine));
      await tester.pump();
      await tester.pump();
      final s = engine.last!;

      expect(find.byKey(const ValueKey('waveform')), findsNothing);
      expect(find.byType(WaveformPlaceholder), findsNothing);
      expect(s.playing, isTrue);

      await tester.drag(find.byKey(const ValueKey('seek')), const Offset(200, 0));
      await tester.pump();
      final seeks = s.calls.where((c) => c.startsWith('seek')).toList();
      expect(seeks, hasLength(1));
      expect(seekMs(s), greaterThan(0));
    });
  });

  group('Waveform.columns', () {
    Waveform wave(List<double> mins, List<double> maxs) => Waveform(
          sampleRate: 1000,
          framesPerPeak: 100,
          mins: Float32List.fromList(mins),
          maxs: Float32List.fromList(maxs),
        );

    test('merges peaks into fewer columns by min and max', () {
      final w = wave([-.1, -.5, -.2, -.3], [.1, .2, .9, .3]);
      final c = w.columns(2);
      expect(c.mins[0], closeTo(-.5, 1e-6));
      expect(c.maxs[0], closeTo(.2, 1e-6));
      expect(c.mins[1], closeTo(-.3, 1e-6));
      expect(c.maxs[1], closeTo(.9, 1e-6));
    });

    test('stretches when there are more columns than peaks, never inventing values', () {
      final w = wave([-.5, -.25], [.5, .25]);
      final c = w.columns(6);
      expect(c.maxs, hasLength(6));
      expect(c.maxs.toSet(), {.5, .25});
      expect(c.maxs.take(3).toSet(), {.5});
      expect(c.maxs.skip(3).toSet(), {.25});
    });

    test('one column is the overall min and max; an empty waveform gives flat columns', () {
      final w = wave([-.1, -.9, -.2], [.3, .4, .8]);
      final one = w.columns(1);
      expect(one.mins.single, closeTo(-.9, 1e-6));
      expect(one.maxs.single, closeTo(.8, 1e-6));
      final empty = wave([], []).columns(4);
      expect(empty.mins, everyElement(0));
      expect(empty.maxs, everyElement(0));
    });

    test('duration follows the number of peaks', () {
      expect(wave([0, 0, 0, 0], [0, 0, 0, 0]).duration, const Duration(milliseconds: 400));
    });
  });

  testWidgets('volume slider reaches the session', (tester) async {
    final engine = FakeAudioEngine();
    _tallWindow(tester);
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

/// 파형이 늦게 오는 엔진: [finish]를 부를 때까지 기다린다.
class _SlowWaveformEngine extends FakeAudioEngine {
  final _done = Completer<void>();

  void finish() => _done.complete();

  @override
  Future<Waveform> waveform(String path) async {
    await _done.future;
    return super.waveform(path);
  }
}

/// 스펙트로그램이 늦게 오는 엔진: [finish]를 부를 때까지 기다린다.
class _SlowSpectrogramEngine extends FakeAudioEngine {
  final _done = Completer<void>();

  void finish() => _done.complete();

  @override
  Future<Spectrogram> spectrogram(String path) async {
    await _done.future;
    return super.spectrogram(path);
  }
}
