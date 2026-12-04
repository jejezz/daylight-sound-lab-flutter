import 'dart:async';

import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/spectrum.dart';
import 'package:daylight_sound_lab/player/spectrum_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

void main() {
  group('average spectrum model', () {
    final s = fakeSpectrum();

    test('the log axis runs from 20 Hz to Nyquist and back', () {
      expect(s.nyquist, 22050);
      expect(s.xOf(20), 0);
      expect(s.xOf(22050), closeTo(1, 1e-12));
      expect(s.xOf(5), 0, reason: 'below the axis clamps');
      expect(s.hzAt(s.xOf(1000)), closeTo(1000, 1e-6));
      expect(
        s.hzAt(0.5),
        closeTo(664.08, 0.01),
        reason: 'the middle is the geometric mean',
      );
    });

    test('columns keep narrow peaks visible', () {
      final cols = s.columns(300);
      expect(cols, hasLength(300));
      final at = (s.xOf(2500) * 300).floor();
      expect(cols[at], -20, reason: 'one bin inside a wide column still shows');
      expect(cols.reduce((a, b) => a < b ? a : b), -60);
      // 낮은 쪽은 한 칸에 FFT 칸이 없어 잇는다.
      expect(s.columns(3000).first, -60);
    });

    test('dbAt interpolates between bins and topDb rounds up', () {
      final bin = s.hzPerBin * (2500 / s.hzPerBin).round();
      expect(s.dbAt(bin), -20);
      expect(s.dbAt(bin + s.hzPerBin / 2), closeTo(-40, 1e-3));
      expect(s.topDb, -20);
      expect(fakeSpectrum(peaks: [(1000, -13)]).topDb, -10);
      expect(fakeSpectrum(peaks: [(1000, 6)]).topDb, 10);
    });

    test('each target takes only frequencies its filter can hold', () {
      expect(spectrumTargetFits(SpectrumTarget.notch, 120), isTrue);
      expect(spectrumTargetFits(SpectrumTarget.notch, 2500), isFalse);
      expect(spectrumTargetFits(SpectrumTarget.peak, 2500), isTrue);
      expect(spectrumTargetFits(SpectrumTarget.peak, 30), isFalse);
      expect(spectrumTargetFits(SpectrumTarget.humRemove, 50.2), isTrue);
      expect(
        spectrumTargetFits(SpectrumTarget.humRemove, 120),
        isFalse,
        reason: 'a harmonic, not the base',
      );
    });

    test('applying sets the frequency, turns the stage on, and cuts with the EQ band', () {
      final f = FilterSettings();
      final q = f.value(FilterKind.notch, 'q');
      expect(
        applySpectrumTarget(f, SpectrumTarget.notch, 119.97),
        closeTo(120, 0.5),
      );
      expect(f.isEnabled(FilterKind.notch), isTrue);
      expect(f.value(FilterKind.notch, 'freq'), closeTo(120, 0.5));
      expect(f.value(FilterKind.notch, 'q'), q, reason: 'Q stays');

      applySpectrumTarget(f, SpectrumTarget.peak, 2500);
      expect(f.isEnabled(FilterKind.peak), isTrue);
      expect(f.value(FilterKind.peak, 'freq'), closeTo(2500, 10));
      expect(f.value(FilterKind.peak, 'gain'), spectrumCutDb);

      final hz = applySpectrumTarget(f, SpectrumTarget.humRemove, 50.04);
      expect(hz, closeTo(50, 0.05));
      expect(f.isEnabled(FilterKind.humRemove), isTrue);
      expect(
        f.value(FilterKind.humRemove, 'harmonics'),
        8,
        reason: 'other values stay',
      );
    });

    test('frequencies read like the filter values', () {
      expect(formatSpectrumHz(50.04), '50 Hz');
      expect(formatSpectrumHz(49.94), '49.9 Hz');
      expect(formatSpectrumHz(120.3), '120 Hz');
      expect(formatSpectrumHz(2500), contains('2.5'));
    });
  });

  group('spectrum dialog', () {
    Future<Future<SpectrumChoice?>> open(
      WidgetTester tester,
      Future<AverageSpectrum> spectrum,
    ) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold();
            },
          ),
        ),
      );
      final result = showSpectrumDialog(
        ctx,
        spectrum: spectrum,
        range: '0:01.000 – 0:02.000',
      );
      await tester.pump();
      return result;
    }

    testWidgets(
      'shows progress, then the strongest peak picked and only the filters that can take it',
      (tester) async {
        final gate = Completer<AverageSpectrum>();
        await open(tester, gate.future);
        expect(find.text('Measuring frequencies…'), findsOneWidget);
        gate.complete(fakeSpectrum());
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('spectrumChart')), findsOneWidget);
        expect(find.byKey(const ValueKey('spectrumPeak_0')), findsOneWidget);
        expect(find.byKey(const ValueKey('spectrumPeak_1')), findsOneWidget);
        expect(
          tester
              .widget<ChoiceChip>(find.byKey(const ValueKey('spectrumPeak_0')))
              .selected,
          isTrue,
        );
        expect(
          find.textContaining('+40 dB'),
          findsOneWidget,
          reason: 'how far it stands out',
        );
        bool enabled(String key) =>
            tester.widget<FilledButton>(find.byKey(ValueKey(key))).onPressed !=
            null;
        expect(
          enabled('spectrumToNotch'),
          isFalse,
          reason: '2.5 kHz is above the notch range',
        );
        expect(enabled('spectrumToPeak'), isTrue);
        expect(enabled('spectrumToHum'), isFalse);

        await tester.tap(find.byKey(const ValueKey('spectrumPeak_1')));
        await tester.pump();
        expect(find.text('Picked 120 Hz'), findsOneWidget);
        expect(enabled('spectrumToNotch'), isTrue);
      },
    );

    testWidgets(
      'clicking the chart picks a frequency, snapping to a peak nearby',
      (tester) async {
        final s = fakeSpectrum(peaks: [(50, -25)]);
        final result = await open(tester, Future.value(s));
        await tester.pumpAndSettle();
        final chart = tester.getRect(
          find.byKey(const ValueKey('spectrumChart')),
        );
        const gutter = 44.0;
        final width = chart.width - gutter;

        // 1 kHz 쯤을 누르면 그 주파수.
        await tester.tapAt(
          Offset(chart.left + gutter + s.xOf(1000) * width, chart.center.dy),
        );
        await tester.pump();
        final picked = find.byKey(const ValueKey('spectrumPicked'));
        expect(tester.widget<Text>(picked).data, startsWith('Picked 1'));
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('spectrumToHum')))
              .onPressed,
          isNull,
        );

        // 봉우리에서 몇 px 떨어진 곳 → 봉우리로 맞춘다.
        await tester.tapAt(
          Offset(chart.left + gutter + s.xOf(50) * width + 6, chart.center.dy),
        );
        await tester.pump();
        expect(tester.widget<Text>(picked).data, 'Picked 50 Hz');

        await tester.tap(find.byKey(const ValueKey('spectrumToHum')));
        await tester.pumpAndSettle();
        final choice = await result;
        expect(choice!.target, SpectrumTarget.humRemove);
        expect(choice.hz, 50);
      },
    );

    testWidgets('a flat spectrum says there is nothing standing out', (
      tester,
    ) async {
      await open(tester, Future.value(fakeSpectrum(peaks: const [])));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('spectrumNoPeaks')), findsOneWidget);
      expect(find.textContaining('pause between words'), findsOneWidget);
      expect(find.text('Pick a frequency first'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('spectrumToPeak')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('a failure explains itself and closing returns nothing', (
      tester,
    ) async {
      final failing = Completer<AverageSpectrum>();
      final result = await open(tester, failing.future);
      failing.completeError(Exception('too short'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('spectrumFailed')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('spectrumClose')));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });
  });

  group('from the selection bar', () {
    testWidgets(
      'measures the selected range and hands the pick to the filter dock',
      (tester) async {
        tester.view.physicalSize = const Size(1300, 1300);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final engine = FakeAudioEngine();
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
        expect(find.byKey(const ValueKey('selectionSpectrum')), findsNothing);

        final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        final g = await tester.startGesture(
          Offset(rect.left + rect.width * 0.1, rect.center.dy),
        );
        await g.moveBy(const Offset(30, 0));
        await g.moveTo(Offset(rect.left + rect.width * 0.2, rect.center.dy));
        await g.up();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('selectionSpectrum')));
        await tester.pumpAndSettle();
        expect(engine.spectrumRequests, hasLength(1));
        final (path, start, span) = engine.spectrumRequests.single;
        expect(path, '/music/take 01.flac');
        expect(start, closeTo(18.5, 1.0));
        expect(span, closeTo(18.5, 1.0));

        // 가장 솟은 2.5 kHz가 골라져 있다 → EQ 밴드로.
        await tester.tap(find.byKey(const ValueKey('spectrumToPeak')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('spectrumDialog')), findsNothing);
        expect(
          tester
              .widget<Switch>(find.byKey(const ValueKey('stage_peak_switch')))
              .value,
          isTrue,
        );
        expect(find.textContaining('set to 2.5'), findsOneWidget);
      },
    );
  });
}
