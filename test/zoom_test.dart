import 'dart:typed_data';

import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/axis_ticks.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/spectrogram.dart';
import 'package:daylight_sound_lab/player/spectrogram_view.dart';
import 'package:daylight_sound_lab/player/view_range.dart';
import 'package:daylight_sound_lab/player/waveform.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

Widget _host(FakeAudioEngine engine) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: PlayerScreen(path: '/music/take 01.flac', engine: engine, pollInterval: const Duration(milliseconds: 10)),
);

void _tallWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester, FakeAudioEngine engine) async {
  _tallWindow(tester);
  await tester.pumpWidget(_host(engine));
  await tester.pump();
  await tester.pump();
}

String _label(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

Future<void> _wheel(WidgetTester tester, Offset at, double dy) async {
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(at));
  await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
  await tester.pump();
}

void main() {
  group('ViewRange', () {
    ViewRange view() => ViewRange(durationSec: 100, sampleRate: 1000);

    test('starts at 1.0 and cannot zoom out past it', () {
      final v = view();
      expect(v.zoom, 1);
      v.zoomTime(0.5);
      expect((v.start, v.span, v.zoom), (0, 1, 1));
    });

    test('zooming keeps the point under the pointer fixed', () {
      final v = view();
      v.zoomTime(4, anchor: 0.25); // 0.25 지점을 고정한 4배
      expect(v.span, closeTo(0.25, 1e-9));
      expect(v.start + 0.25 * v.span, closeTo(0.25, 1e-9));
      v.zoomTime(2, anchor: 1); // 오른쪽 끝을 고정
      expect(v.end, closeTo(0.4375, 1e-9));
    });

    test('panning stays inside the file', () {
      final v = view()..zoomTime(4);
      v.panTime(-10);
      expect(v.start, 0);
      v.panTime(100);
      expect(v.end, closeTo(1, 1e-9));
      v.centerOn(0.5);
      expect(v.start, closeTo(0.5 - v.span / 2, 1e-9));
    });

    test('the closest view still shows about 48 frames', () {
      final v = view()..zoomTime(1e9);
      expect(v.span * v.totalFrames, closeTo(ViewRange.minFrames, 1e-6));
      expect(v.zoom, closeTo(v.maxZoom, 1e-6));
    });

    test('a very short file cannot be zoomed at all', () {
      final v = ViewRange(durationSec: 0.01, sampleRate: 1000)..zoomTime(8);
      expect(v.zoom, 1);
    });

    test('frequency zoom is separate, bounded, and reset restores everything', () {
      final v = view()..zoomTime(4);
      v.zoomFreq(4, anchor: 0); // 0 Hz 쪽 고정
      expect((v.freqLo, v.freqHi), (0, 0.25));
      v.panFreq(1);
      expect(v.freqHi, closeTo(0.5, 1e-9));
      v.zoomFreq(1e9);
      expect(v.freqZoom, ViewRange.maxFreqZoom);
      v.reset();
      expect((v.start, v.span, v.freqLo, v.freqHi), (0, 1, 0, 1));
    });

    test('notifies only when something changed', () {
      final v = view();
      var n = 0;
      v.addListener(() => n++);
      v.zoomTime(0.5);
      v.panTime(1);
      v.reset();
      expect(n, 0);
      v.zoomTime(2);
      expect(n, 1);
    });
  });

  group('axis ticks', () {
    test('niceStep picks 1-2-5 steps with at most the given number of ticks', () {
      expect(niceStep(22050, 6), 5000);
      expect(niceStep(8000, 6), 2000);
      expect(niceStep(4000, 6), 1000);
      expect(niceStep(300, 6), 50);
      expect(niceStep(0.9, 6), 0.2);
    });

    test('tickValues lists every multiple in range, none skipped', () {
      expect(tickValues(0, 60, 10), [0, 10, 20, 30, 40, 50, 60]);
      expect(tickValues(3, 20, 5), [5, 10, 15, 20]);
      expect(tickValues(0, 0, 10), isEmpty);
    });

    test('timeStep follows seconds, minutes and hours', () {
      expect(timeStep(185, 8), 30);
      expect(timeStep(10, 8), 2);
      expect(timeStep(0.05, 8), 0.01);
      expect(timeStep(7200, 8), 900);
    });

    test('formatTick shows decimals only as far as the step needs', () {
      expect(formatTick(185, 30), '3:05');
      expect(formatTick(3725, 60), '1:02:05');
      expect(formatTick(83.456, 0.001), '1:23.456');
      expect(formatTick(2.5, 0.5), '0:02.5');
      expect(formatTick(0.00125, 0.00001), '0:00.00125');
    });

    test('formatHz', () {
      expect(formatHz(500), '500');
      expect(formatHz(2000), '2k');
      expect(formatHz(1500), '1.5k');
      expect(formatHz(62.5), '62.5');
    });
  });

  group('groupPeaks', () {
    Float32List f(List<double> v) => Float32List.fromList(v);

    test('groups only the requested part of the array', () {
      final mins = f([-1, -2, -3, -4, -5, -6, -7, -8]), maxs = f([1, 2, 3, 4, 5, 6, 7, 8]);
      final c = groupPeaks(mins, maxs, 2, 0.5, 1); // 뒤쪽 절반만
      expect(c.maxs, [6, 8]);
      expect(c.mins, [-6, -8]);
    });

    test('zooming into less than one peak repeats the nearest peak', () {
      final c = groupPeaks(f([-1, -2]), f([1, 2]), 8, 0, 0.5);
      expect(c.maxs.toSet(), {1});
    });
  });

  group('zoom on the player screen', () {
    testWidgets('starts at 1.0× and the wheel zooms in and out around the pointer', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      expect(_label(tester, 'zoomLabel'), '1.0×');
      expect(find.byKey(const ValueKey('timeZoomOut')).evaluate().isNotEmpty, isTrue);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('timeZoomOut'))).onPressed, isNull);

      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      await _wheel(tester, rect.center, -300);
      expect(_label(tester, 'zoomLabel'), isNot('1.0×'));
      final zoomed = double.parse(_label(tester, 'zoomLabel').replaceAll('×', ''));
      expect(zoomed, closeTo(2.5, 0.1)); // exp(0.9)

      await _wheel(tester, rect.center, 600); // 더 많이 돌리면 1.0×에서 멈춘다
      expect(_label(tester, 'zoomLabel'), '1.0×');
    });

    testWidgets('buttons zoom ×2 and fit goes back to 1.0×', (tester) async {
      await _open(tester, FakeAudioEngine());
      await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      await tester.pump();
      expect(_label(tester, 'zoomLabel'), '4.0×');
      await tester.tap(find.byKey(const ValueKey('timeZoomFit')));
      await tester.pump();
      expect(_label(tester, 'zoomLabel'), '1.0×');
    });

    testWidgets('a click seeks inside the zoomed range, not the whole file', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      await tester.pump(); // 4배: 가운데 기준 0.375..0.625
      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      await tester.tapAt(Offset(rect.left + rect.width * 0.5, rect.center.dy));
      await tester.pump();
      final seek = engine.last!.calls.lastWhere((c) => c.startsWith('seek'));
      expect(int.parse(seek.split(' ').last), closeTo(92500, 185000 / rect.width * 4));
      await tester.tapAt(Offset(rect.left + 1, rect.center.dy));
      await tester.pump();
      final left = int.parse(engine.last!.calls.lastWhere((c) => c.startsWith('seek')).split(' ').last);
      expect(left, closeTo(185000 * 0.375, 185000 / rect.width * 4 + 5));
    });

    testWidgets('the scrollbar jumps to where it is pressed', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      int engineSeek(WidgetTester _) => int.parse(engine.last!.calls.lastWhere((c) => c.startsWith('seek')).split(' ').last);
      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      }
      await tester.pump(); // 8배
      final bar = tester.getRect(find.byKey(const ValueKey('timeScrollbar')));
      await tester.tapAt(Offset(bar.left + bar.width * 0.9, bar.center.dy)); // 90% 지점이 가운데로
      await tester.pump();
      await tester.tapAt(Offset(rect.center.dx, rect.center.dy));
      await tester.pump();
      // 가운데를 눌렀으니 파일의 90% 근처로 가야 한다.
      final seek = engineSeek(tester);
      expect(seek, closeTo(185000 * 0.9, 185000 / rect.width * 8 + 5));
    });

    testWidgets('time ruler and zoom controls are shown; spectrogram frequency zoom is separate', (tester) async {
      await _open(tester, FakeAudioEngine());
      expect(_label(tester, 'freqZoomLabel'), '1.0×');
      await tester.tap(find.byKey(const ValueKey('freqZoomIn')));
      await tester.pump();
      expect(_label(tester, 'freqZoomLabel'), '2.0×');
      expect(_label(tester, 'zoomLabel'), '1.0×', reason: 'frequency zoom does not touch time');
      await tester.tap(find.byKey(const ValueKey('freqZoomFit')));
      await tester.pump();
      expect(_label(tester, 'freqZoomLabel'), '1.0×');
    });
  });

  group('detail', () {
    testWidgets('closer than the peaks, the waveform is re-measured for just the visible part (plus a margin)', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(engine.waveformRangeRequests, isNotEmpty);
      final (start, span, columns) = engine.waveformRangeRequests.last;
      // 16배: 보이는 폭 185/16 s, 앞뒤 반 화면씩 더.
      expect(span, closeTo(185 / 16 * 2, 0.01));
      expect(start, closeTo(185 * (0.5 - 1 / 32) - 185 / 32, 0.01));
      expect(columns, greaterThan(500));
    });

    testWidgets('does not ask again while the view stays inside what it already has', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byKey(const ValueKey('timeZoomIn')));
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final n = engine.waveformRangeRequests.length;
      final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(rect.center));
      await tester.pump(const Duration(milliseconds: 400));
      expect(engine.waveformRangeRequests.length, n);
    });

    testWidgets('frequency zoom asks for a longer FFT and only the visible band', (tester) async {
      final engine = FakeAudioEngine();
      await _open(tester, engine);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const ValueKey('freqZoomIn')));
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(engine.spectrogramRangeRequests, isNotEmpty);
      final r = engine.spectrogramRangeRequests.last;
      expect(r.fft, 16384); // 8배
      // 단추는 가운데 기준 8배: 보이는 대역 9647..12403 Hz에 위아래 반 화면씩 더.
      expect(r.lo, closeTo(8268.75, 1));
      expect(r.hi, closeTo(13781.25, 1));
      expect(r.span, closeTo(185, 0.01));
    });

    testWidgets('fully zoomed out, the whole-file grids are used and no detail is requested for the spectrogram', (tester) async {
      // 실제처럼 가로 1600칸이 있는 격자: 폭보다 촘촘하니 다시 잴 까닭이 없다.
      const columns = 1600, bins = 65;
      final engine = FakeAudioEngine()
        ..spectrogramResult = Spectrogram(
          sampleRate: 44100,
          fftSize: 128,
          hop: 44100 * 185 ~/ columns,
          bins: bins,
          columns: columns,
          data: Uint8List(columns * bins),
        );
      await _open(tester, engine);
      await tester.pump(const Duration(milliseconds: 400));
      expect(engine.spectrogramRangeRequests, isEmpty);
    });

    test('the FFT never exceeds what fits in the visible frames', () {
      expect(SpectrogramView.fftFor(1, 1e9), 2048);
      expect(SpectrogramView.fftFor(100, 1e9), 16384);
      expect(SpectrogramView.fftFor(100, 3000), 2048);
      expect(SpectrogramView.fftFor(100, 10), 256);
    });
  });
}
