import 'dart:math' as math;

import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/axis_ticks.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/spectrogram.dart';
import 'package:daylight_sound_lab/player/spectrogram_options.dart';
import 'package:daylight_sound_lab/player/view_range.dart';
import 'package:daylight_sound_lab/player/zoom_controls.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

/// 실제처럼 가로 1600칸인 전체 격자 (선형·Hann이면 다시 잴 까닭이 없다).
FakeAudioEngine _engine() {
  const columns = 1600, bins = 65;
  return FakeAudioEngine()
    ..spectrogramResult = Spectrogram(
      sampleRate: 44100,
      fftSize: 128,
      hop: 44100 * 185 ~/ columns,
      bins: bins,
      columns: columns,
      data: Uint8List(columns * bins),
    );
}

Future<void> _open(WidgetTester tester, FakeAudioEngine engine, SpectrogramOptions options) async {
  tester.view.physicalSize = const Size(1000, 1200);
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
        spectrogramOptions: options,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// 확대·설정이 멈춘 뒤 다시 재는 시간(180 ms)을 넘긴다.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

String _label(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  group('ViewRange frequency scale', () {
    ViewRange view({FreqScale scale = FreqScale.linear}) => ViewRange(durationSec: 10, sampleRate: 44100, freqScale: scale);

    test('the log axis runs from 20 Hz to Nyquist, an octave per equal step', () {
      final v = view(scale: FreqScale.log);
      expect(v.hzAt(0), closeTo(20, 1e-9));
      expect(v.hzAt(1), closeTo(22050, 1e-6));
      expect(v.uAt(v.hzAt(0.37)), closeTo(0.37, 1e-12));
      // 옥타브마다 같은 높이.
      expect(v.uAt(200) - v.uAt(100), closeTo(v.uAt(4000) - v.uAt(2000), 1e-12));
      expect(v.uAt(5), 0, reason: 'below 20 Hz sits at the bottom');
      expect(v.loHz, closeTo(20, 1e-9));
      expect(v.hiHz, closeTo(22050, 1e-6));
    });

    test('switching keeps the frequency range in Hz (or the whole axis)', () {
      final v = view();
      expect(v.freqZoom, 1);
      v.setFreqScale(FreqScale.log);
      expect((v.freqLo, v.freqHi), (0, 1), reason: 'whole range stays whole');

      final z = view()..zoomFreq(8, anchor: 0.25); // 선형으로 2.1–4.8 kHz 근처
      final lo = z.loHz, hi = z.hiHz;
      z.setFreqScale(FreqScale.log);
      expect(z.loHz, closeTo(lo, 1e-6));
      expect(z.hiHz, closeTo(hi, 1e-6));
      z.setFreqScale(FreqScale.linear);
      expect(z.loHz, closeTo(lo, 1e-6));
      expect(z.hiHz, closeTo(hi, 1e-6));
    });

    test('on the log axis the low end needs a finer FFT than the zoom alone says', () {
      final lin = view(), log = view(scale: FreqScale.log);
      expect(lin.freqResolutionZoom, 1);
      // 20 Hz..22 kHz 로그 축의 가운데(약 660 Hz)는 선형 축보다 4배 넘게 펴진다.
      expect(log.freqResolutionZoom, greaterThan(4));
      expect(log.freqResolutionZoom, lessThan(8));
    });

    test('amplitude zoom is clamped and reset with everything else', () {
      final v = view()..zoomAmp(0.5);
      expect(v.ampZoom, 1);
      v.zoomAmp(1000);
      expect(v.ampZoom, ViewRange.maxAmpZoom);
      expect(v.isDefault, isFalse);
      v.reset();
      expect((v.ampZoom, v.isDefault), (1, true));
    });
  });

  test('log frequency ticks are 1-2-5 per decade; a narrow log range falls back to even steps', () {
    expect(freqTickValues(20, 22050, log: true), [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]);
    final narrow = freqTickValues(1000, 1300, log: true);
    expect(narrow.length, greaterThanOrEqualTo(3));
    expect(narrow.every((v) => v >= 1000 && v < 1300), isTrue);
    expect(freqTickValues(0, 22050, log: false), [5000, 10000, 15000, 20000]);
  });

  test('amplitude labels stay short', () {
    expect(formatAmplitude(1), '1');
    expect(formatAmplitude(0.5), '0.5');
    expect(formatAmplitude(0.25), '0.25');
    expect(formatAmplitude(1 / 64), '0.016');
  });

  group('SpectrogramOptions', () {
    test('survive a restart; broken or unknown stored values fall back to defaults', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      SpectrogramOptions(prefs)
        ..scale = FreqScale.log
        ..fftSize = 4096
        ..window = SpectrogramWindow.blackmanHarris;
      final again = SpectrogramOptions(prefs);
      expect((again.scale, again.fftSize, again.window), (FreqScale.log, 4096, SpectrogramWindow.blackmanHarris));
      expect(again.customAnalysis, isTrue);

      SharedPreferences.setMockInitialValues({SpectrogramOptions.prefsKey: '{"scale":"cubic","fft":3000,"window":7}'});
      final odd = SpectrogramOptions(await SharedPreferences.getInstance());
      expect((odd.scale, odd.fftSize, odd.window), (FreqScale.linear, null, SpectrogramWindow.hann));
      SharedPreferences.setMockInitialValues({SpectrogramOptions.prefsKey: 'not json'});
      expect(SpectrogramOptions(await SharedPreferences.getInstance()).customAnalysis, isFalse);
    });

    test('a size that is not offered is ignored', () {
      final o = SpectrogramOptions()..fftSize = 3000;
      expect(o.fftSize, isNull);
    });
  });

  group('player controls', () {
    testWidgets('the log toggle re-measures with a longer window and labels the axis in octaves', (tester) async {
      final engine = _engine();
      final options = SpectrogramOptions();
      await _open(tester, engine, options);
      await _settle(tester);
      expect(engine.spectrogramRangeRequests, isEmpty, reason: 'linear, Hann, whole view: the overview is enough');
      expect(find.text('Linear'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('freqScaleToggle')));
      await _settle(tester);
      expect(options.scale, FreqScale.log);
      expect(find.text('Log'), findsOneWidget);
      final r = engine.spectrogramRangeRequests.single;
      expect(r.fft, 8192, reason: 'the middle of a 20 Hz–22 kHz log axis is spread about 5×');
      expect(r.window, SpectrogramWindow.hann);
      expect(r.hi, closeTo(22050, 1));
      // 왼쪽 눈금에 옥타브 값이 그려진다 (글자는 그림이라 찾지 못하므로 다시 켜서 선형과 다른 요청이 없는지만 본다).
      await tester.tap(find.byKey(const ValueKey('freqScaleToggle')));
      await _settle(tester);
      expect(options.scale, FreqScale.linear);
      expect(engine.spectrogramRangeRequests.length, 1, reason: 'back to linear at full view: the overview again');
    });

    testWidgets('a chosen FFT size and window are measured even when fully zoomed out', (tester) async {
      final engine = _engine();
      final options = SpectrogramOptions();
      await _open(tester, engine, options);
      await tester.tap(find.byKey(const ValueKey('spectrogramSettings')));
      await tester.pumpAndSettle();
      expect(find.text('Blackman-Harris'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fft_1024')));
      await tester.pumpAndSettle();
      await _settle(tester);
      var r = engine.spectrogramRangeRequests.last;
      expect((r.fft, r.window), (1024, SpectrogramWindow.hann));

      await tester.tap(find.byKey(const ValueKey('spectrogramSettings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('window_blackmanHarris')));
      await tester.pumpAndSettle();
      await _settle(tester);
      r = engine.spectrogramRangeRequests.last;
      expect((r.fft, r.window), (1024, SpectrogramWindow.blackmanHarris));
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('spectrogramSettings'))).isSelected, isTrue);

      // 자동 · Hann으로 돌리면 전체 격자로 돌아가 더 묻지 않는다.
      options
        ..fftSize = null
        ..window = SpectrogramWindow.hann;
      await _settle(tester);
      final n = engine.spectrogramRangeRequests.length;
      await _settle(tester);
      expect(engine.spectrogramRangeRequests.length, n);
    });

    testWidgets('amplitude zoom: buttons, Alt+wheel on the waveform, and the gutter follows', (tester) async {
      final engine = _engine();
      await _open(tester, engine, SpectrogramOptions());
      expect(_label(tester, 'ampZoomLabel'), '1.0×');
      expect(_label(tester, 'ampTop'), '+1');
      await tester.tap(find.byKey(const ValueKey('ampZoomIn')));
      await tester.tap(find.byKey(const ValueKey('ampZoomIn')));
      await tester.pump();
      expect(_label(tester, 'ampZoomLabel'), '4.0×');
      expect(_label(tester, 'ampTop'), '+0.25');
      expect(_label(tester, 'zoomLabel'), '1.0×', reason: 'time is untouched');

      // Alt+휠 위로 = 세로 확대 (시간 배율은 그대로).
      final at = tester.getCenter(find.byKey(const ValueKey('waveform')));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendEventToBinding(pointer.hover(at));
      await tester.sendEventToBinding(pointer.scroll(Offset(0, -100 * math.ln2 / 0.3)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(_label(tester, 'ampZoomLabel'), '8.0×');
      expect(_label(tester, 'zoomLabel'), '1.0×');

      await tester.tap(find.byKey(const ValueKey('ampZoomFit')));
      await tester.pump();
      expect(_label(tester, 'ampTop'), '+1');
    });

    testWidgets('a narrow header scrolls its buttons instead of overflowing', (tester) async {
      tester.view.physicalSize = const Size(640, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PlayerScreen(path: '/music/take 01.flac', engine: _engine(), pollInterval: const Duration(milliseconds: 10)),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('freqScaleToggle')), findsOneWidget);
    });
  });
}
