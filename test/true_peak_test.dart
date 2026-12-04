import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/l10n/app_localizations_en.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/filter_panel.dart';
import 'package:daylight_sound_lab/player/loudness_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l10n = AppLocalizationsEn();

  test('the limiter ceiling reads in dBTP, peak normalization stays in dB', () {
    final ceiling = filterParams[FilterKind.limiter]!.firstWhere(
      (p) => p.key == 'ceiling',
    );
    expect(ceiling.unit, ParamUnit.dbtp);
    expect(ceiling.format(-1), '−1 dBTP');
    expect(ceiling.format(-0.25), '−0.3 dBTP');
    expect(ceiling.fromUnit(ceiling.toUnit(-2.04)), -2.0);
    expect(
      stageLabel(l10n, const FilterStage(FilterKind.limiter, {})),
      'Limiter −1 dBTP',
    );
    expect(filterParams[FilterKind.normalizePeak]!.single.format(-1), '−1 dB');
    expect(l10n.normalizeGainLimited('+4.2'), '+4.2 dB, true-peak-limited');
  });

  test('the warning colour follows the value on screen', () {
    expect(truePeakOver(null), isFalse);
    expect(truePeakOver(-1.2), isFalse);
    expect(truePeakOver(-1.0), isFalse);
    expect(truePeakOver(-0.96), isFalse, reason: 'shows as −1.0 dBTP');
    expect(truePeakOver(-0.94), isTrue, reason: 'shows as −0.9 dBTP');
    expect(truePeakOver(0.5), isTrue);
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(600, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
  }

  testWidgets('the limiter explains it watches the peaks between samples', (
    tester,
  ) async {
    await pump(
      tester,
      FiltersSection(
        settings: FilterSettings(),
        noiseOn: false,
        noiseStrength: 0.5,
        noiseBusy: false,
        onNoise: (_) {},
        onNoiseStrength: (_) {},
        onNoiseStrengthEnd: (_) {},
      ),
    );
    expect(find.byKey(const ValueKey('limiterHint')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('stage_limiter_open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('limiterHint')), findsOneWidget);
    expect(find.text('−1 dBTP'), findsOneWidget);
  });

  testWidgets('loudness normalization says where it stops', (tester) async {
    await pump(tester, EffectsSection(settings: FilterSettings()));
    await tester.tap(
      find.byKey(const ValueKey('stage_normalizeLoudness_open')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('normalizeLoudnessHint')), findsOneWidget);
    expect(find.textContaining('−1 dBTP'), findsOneWidget);
  });
}
