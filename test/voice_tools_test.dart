import 'package:daylight_sound_lab/l10n/app_localizations_en.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/filter_panel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l10n = AppLocalizationsEn();

  test('voice tools run in a sensible order: DC first, shelves with the EQ, the de-esser before the compressor', () {
    final s = FilterSettings();
    for (final k in [
      FilterKind.compressor,
      FilterKind.deEsser,
      FilterKind.tilt,
      FilterKind.highShelf,
      FilterKind.lowShelf,
      FilterKind.gain,
      FilterKind.dcRemove,
    ]) {
      s.setEnabled(k, true);
    }
    expect(s.stages().map((e) => e.kind), [
      FilterKind.dcRemove,
      FilterKind.gain,
      FilterKind.lowShelf,
      FilterKind.highShelf,
      FilterKind.tilt,
      FilterKind.deEsser,
      FilterKind.compressor,
    ]);
    expect(s.effects(), isEmpty);
  });

  test(
    'labels: DC removal has no values, the others show frequency and level',
    () {
      FilterStage st(FilterKind k, [Map<String, double> v = const {}]) =>
          FilterStage(k, v);
      expect(stageLabel(l10n, st(FilterKind.dcRemove)), 'DC offset removal');
      expect(
        stageLabel(l10n, st(FilterKind.lowShelf)),
        'Low shelf 200 Hz · −3 dB',
      );
      expect(
        stageLabel(l10n, st(FilterKind.tilt, {'gain': -4.5})),
        'Tilt EQ 1 kHz · −4.5 dB',
      );
      expect(
        stageLabel(l10n, st(FilterKind.deEsser)),
        'De-esser 6 kHz · −30 dB',
      );
      expect(filterParams[FilterKind.deEsser]!.map((p) => p.key), [
        'freq',
        'threshold',
        'reduction',
      ]);
    },
  );

  test('the voice enhance preset turns on the voice tools with noise reduction and loudness', () {
    final preset = filterPresets.firstWhere((p) => p.id == 'voiceEnhance');
    expect(presetName(l10n, preset), 'Voice enhance');
    expect(preset.noise, isTrue);
    final s = FilterSettings()..applyPreset(preset);
    expect(s.stages().map((e) => e.kind), [
      FilterKind.dcRemove,
      FilterKind.highPass,
      FilterKind.lowShelf,
      FilterKind.peak,
      FilterKind.deEsser,
      FilterKind.compressor,
    ]);
    expect(s.effects().single.kind, FilterKind.normalizeLoudness);
    expect(s.value(FilterKind.peak, 'freq'), 3000);
    expect(s.value(FilterKind.lowShelf, 'gain'), -3);
  });

  test('a saved preset with DC removal round-trips (no values to store)', () {
    final s = FilterSettings()..setEnabled(FilterKind.dcRemove, true);
    final snap = s.snapshot('mine', noise: false);
    expect(snap.stages[FilterKind.dcRemove], isEmpty);
    final back = FilterSettings()..applyPreset(snap);
    expect(back.isEnabled(FilterKind.dcRemove), isTrue);
  });

  test(
    'AI denoise runs right after DC removal and shows its amount in percent',
    () {
      final s = FilterSettings()
        ..setEnabled(FilterKind.gain, true)
        ..setEnabled(FilterKind.aiDenoise, true)
        ..setEnabled(FilterKind.dcRemove, true)
        ..setValue(FilterKind.aiDenoise, 'amount', 72.4);
      expect(s.stages().map((e) => e.kind), [
        FilterKind.dcRemove,
        FilterKind.aiDenoise,
        FilterKind.gain,
      ]);
      expect(
        s.value(FilterKind.aiDenoise, 'amount'),
        72.4,
        reason: 'set values are clamped, not rounded',
      );
      expect(stageLabel(l10n, s.stages()[1]), 'AI voice denoise 72%');
      final spec = filterParams[FilterKind.aiDenoise]!.single;
      expect(spec.fromUnit(spec.toUnit(55)), 55);
      expect(spec.clamp(150), 100);
    },
  );

  test('the AI voice cleanup preset needs no noise profile', () {
    final preset = filterPresets.firstWhere((p) => p.id == 'voiceAi');
    expect(presetName(l10n, preset), 'AI voice cleanup');
    expect(
      preset.noise,
      isFalse,
      reason: 'the spectral noise reduction stays off',
    );
    final s = FilterSettings()..applyPreset(preset);
    expect(s.stages().map((e) => e.kind), [
      FilterKind.dcRemove,
      FilterKind.aiDenoise,
      FilterKind.highPass,
      FilterKind.compressor,
    ]);
    expect(s.value(FilterKind.aiDenoise, 'amount'), 100);
    expect(s.effects().single.kind, FilterKind.normalizeLoudness);
  });
}
