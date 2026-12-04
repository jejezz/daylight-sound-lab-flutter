import 'dart:async';

import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/l10n/app_localizations_en.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/filter_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ParamSpec _spec(FilterKind k, String key) =>
    filterParams[k]!.firstWhere((p) => p.key == key);

void main() {
  final l10n = AppLocalizationsEn();

  test(
    'hum removal sits with the EQ, the gate right before the compressor',
    () {
      final s = FilterSettings();
      for (final k in [
        FilterKind.compressor,
        FilterKind.gate,
        FilterKind.deEsser,
        FilterKind.peak,
        FilterKind.humRemove,
        FilterKind.notch,
      ]) {
        s.setEnabled(k, true);
      }
      expect(s.stages().map((e) => e.kind), [
        FilterKind.notch,
        FilterKind.humRemove,
        FilterKind.peak,
        FilterKind.deEsser,
        FilterKind.gate,
        FilterKind.compressor,
      ]);
    },
  );

  test('labels: low frequencies keep a decimal, harmonics are a count, the gate ratio reads 1:N', () {
    expect(_spec(FilterKind.humRemove, 'freq').format(49.87), '49.9 Hz');
    expect(_spec(FilterKind.highPass, 'freq').format(80), '80 Hz');
    expect(_spec(FilterKind.highPass, 'freq').format(250.4), '250 Hz');
    expect(_spec(FilterKind.humRemove, 'freq').fromUnit(0.5), 55);
    final h = _spec(FilterKind.humRemove, 'harmonics');
    expect(h.fromUnit(h.toUnit(7.4)), 7);
    expect(_spec(FilterKind.gate, 'ratio').format(4), '1:4');
    expect(
      stageLabel(
        l10n,
        const FilterStage(FilterKind.humRemove, {'freq': 50.12}),
      ),
      'Hum removal 50.1 Hz ×8',
    );
    expect(
      stageLabel(l10n, const FilterStage(FilterKind.gate, {})),
      'Noise gate −50 dB · 1:4',
    );
    expect(filterParams[FilterKind.gate]!.map((p) => p.key), [
      'threshold',
      'ratio',
      'reduction',
      'attack',
      'hold',
      'release',
    ]);
  });

  test('the hum presets now notch the harmonics too', () {
    for (final (id, hz) in [('hum50', 50.0), ('hum60', 60.0)]) {
      final s = FilterSettings()
        ..applyPreset(filterPresets.firstWhere((p) => p.id == id));
      expect(s.isEnabled(FilterKind.notch), isFalse);
      expect(s.isEnabled(FilterKind.humRemove), isTrue);
      expect(s.value(FilterKind.humRemove, 'freq'), hz);
      expect(s.value(FilterKind.humRemove, 'harmonics'), 8);
    }
  });

  group('find hum automatically', () {
    Future<FilterSettings> open(
      WidgetTester tester,
      Future<double?> Function() detect,
    ) async {
      final settings = FilterSettings()..setEnabled(FilterKind.humRemove, true);
      tester.view.physicalSize = const Size(600, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: FiltersSection(
                settings: settings,
                noiseOn: false,
                noiseStrength: 0.5,
                noiseBusy: false,
                onNoise: (_) {},
                onNoiseStrength: (_) {},
                onNoiseStrengthEnd: (_) {},
                onDetectHum: detect,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('stage_humRemove_open')));
      await tester.pumpAndSettle();
      return settings;
    }

    String status(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey('humStatus'))).data!;

    testWidgets('a found frequency is put into the filter', (tester) async {
      final gate = Completer<double?>();
      final settings = await open(tester, () => gate.future);
      expect(
        status(tester),
        'Finds the exact mains hum frequency in the file.',
      );
      await tester.tap(find.byKey(const ValueKey('humDetect')));
      await tester.pump();
      expect(status(tester), 'Searching…');
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('humDetect')))
            .onPressed,
        isNull,
      );
      gate.complete(59.87);
      await tester.pumpAndSettle();
      expect(settings.value(FilterKind.humRemove, 'freq'), 59.87);
      expect(status(tester), 'Found at 59.9 Hz');
    });

    testWidgets('no clear hum leaves the value alone and says so', (
      tester,
    ) async {
      final settings = await open(tester, () async => null);
      await tester.tap(find.byKey(const ValueKey('humDetect')));
      await tester.pumpAndSettle();
      expect(settings.value(FilterKind.humRemove, 'freq'), 50);
      expect(status(tester), 'No clear hum.');
    });

    testWidgets('a read error is reported', (tester) async {
      await open(tester, () async => throw Exception('gone'));
      await tester.tap(find.byKey(const ValueKey('humDetect')));
      await tester.pumpAndSettle();
      expect(status(tester), 'Could not read the file.');
    });
  });

  testWidgets('noise suppression says it follows the background', (tester) async {
    tester.view.physicalSize = const Size(600, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: FiltersSection(
              settings: FilterSettings(),
              noiseOn: true,
              noiseStrength: 0.5,
              noiseBusy: false,
              onNoise: (_) {},
              onNoiseStrength: (_) {},
              onNoiseStrengthEnd: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('stage_noise_open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('noiseHint')), findsOneWidget);
    expect(find.textContaining('follows the background'), findsOneWidget);
  });
}
