import 'package:daylight_sound_lab/player/edit_history.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/user_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ParamSpec _spec(FilterKind k, String key) => filterParams[k]!.firstWhere((p) => p.key == key);

void main() {
  group('ParamSpec', () {
    test('log sliders map both ends and round-trip a value', () {
      final f = _spec(FilterKind.highPass, 'freq');
      expect(f.toUnit(20), 0);
      expect(f.toUnit(2000), closeTo(1, 1e-9));
      expect(f.fromUnit(f.toUnit(200)), 200);
      expect(f.toUnit(5), 0, reason: 'out of range is clamped');
    });

    test('orders snap to even numbers and show dB/oct', () {
      final o = _spec(FilterKind.lowPass, 'order');
      expect(o.fromUnit(0.4), 4);
      expect(o.format(4), '24 dB/oct');
    });

    test('values are formatted with units', () {
      expect(_spec(FilterKind.highPass, 'freq').format(80), '80 Hz');
      expect(_spec(FilterKind.lowPass, 'freq').format(12000), '12 kHz');
      expect(_spec(FilterKind.gain, 'gain').format(-3.5), '−3.5 dB');
      expect(_spec(FilterKind.compressor, 'ratio').format(3), '3:1');
      expect(_spec(FilterKind.notch, 'q').format(20), 'Q 20');
    });
  });

  group('FilterSettings', () {
    test('only enabled stages are returned, in chain order', () {
      final s = FilterSettings()
        ..setEnabled(FilterKind.limiter, true)
        ..setEnabled(FilterKind.highPass, true)
        ..setValue(FilterKind.highPass, 'freq', 120);
      final stages = s.stages();
      expect(stages.map((e) => e.kind), [FilterKind.highPass, FilterKind.limiter]);
      expect(stages.first['freq'], 120);
      expect(stages.first.summary, '120 Hz · 24 dB/oct');
    });

    test('values are clamped to their range', () {
      final s = FilterSettings()..setValue(FilterKind.peak, 'gain', 99);
      expect(s.value(FilterKind.peak, 'gain'), 12);
    });

    test('a preset turns its stages on and everything else off; reset turns all off', () {
      final s = FilterSettings()..setEnabled(FilterKind.gain, true);
      s.applyPreset(filterPresets.firstWhere((p) => p.id == 'radio'));
      expect(s.isEnabled(FilterKind.gain), isFalse);
      expect(s.stages().map((e) => e.kind), [FilterKind.highPass, FilterKind.lowPass, FilterKind.compressor, FilterKind.limiter]);
      expect(s.value(FilterKind.lowPass, 'freq'), 3400);
      s.reset();
      expect(s.anyEnabled, isFalse);
      expect(s.value(FilterKind.lowPass, 'freq'), 12000);
    });

    test('a snapshot applied again gives the same chain', () {
      final a = FilterSettings()
        ..setEnabled(FilterKind.notch, true)
        ..setValue(FilterKind.notch, 'freq', 60);
      final b = FilterSettings()..applyPreset(a.snapshot('mine', noise: true));
      expect(b.stages().single['freq'], 60);
      expect(a.snapshot('mine', noise: true).noise, isTrue);
    });

    test('effects stay out of the filter chain and come back on their own', () {
      final s = FilterSettings()
        ..setEnabled(FilterKind.fade, true)
        ..setEnabled(FilterKind.normalizeLoudness, true)
        ..setEnabled(FilterKind.highPass, true);
      expect(s.stages().map((e) => e.kind), [FilterKind.highPass], reason: 'preview and the chain never see effects');
      expect(s.effects().map((e) => e.kind), [FilterKind.normalizeLoudness, FilterKind.fade]);
      expect(s.effects().first.summary, '−16 LUFS');
      expect(s.effects().last.summary, '0.5 s / 1 s');
      expect(s.anyEnabled, isTrue);
    });

    test('the two normalizers are never on together', () {
      final s = FilterSettings()..setEnabled(FilterKind.normalizePeak, true);
      s.setEnabled(FilterKind.normalizeLoudness, true);
      expect(s.isEnabled(FilterKind.normalizePeak), isFalse);
      s.setEnabled(FilterKind.normalizePeak, true);
      expect(s.isEnabled(FilterKind.normalizeLoudness), isFalse);
      // 둘 다 켜진 프리셋(옛 저장값 등)은 음량 정규화만 켠다.
      s.applyPreset(
        FilterPreset(
          'both',
          stages: {
            FilterKind.normalizePeak: {'target': -1},
            FilterKind.normalizeLoudness: {'target': -14},
          },
        ),
      );
      expect(s.effects().single.kind, FilterKind.normalizeLoudness);
      expect(s.effects().single['target'], -14);
    });

    test('the podcast preset fills filters and effects; a snapshot keeps the effects', () {
      final s = FilterSettings()..applyPreset(filterPresets.firstWhere((p) => p.id == 'podcast'));
      expect(s.stages().map((e) => e.kind), [FilterKind.highPass, FilterKind.compressor]);
      expect(s.effects().map((e) => e.kind), [FilterKind.normalizeLoudness, FilterKind.fade]);
      final again = FilterSettings()..applyPreset(s.snapshot('mine', noise: false));
      expect(again.effects().map((e) => e.kind), [FilterKind.normalizeLoudness, FilterKind.fade]);
      expect(again.value(FilterKind.fade, 'in'), s.value(FilterKind.fade, 'in'));
    });
  });

  group('UserPresets', () {
    test('saves, overwrites by name, deletes, and survives a restart', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final presets = UserPresets(prefs);
      const hp = FilterPreset(
        'x',
        stages: {
          FilterKind.highPass: {'freq': 100, 'order': 2},
        },
      );
      expect(await presets.save('  Podcast ', hp), isTrue);
      expect(await presets.save('Podcast', const FilterPreset('x', noise: true)), isTrue);
      expect(presets.presets, hasLength(1));
      expect(presets.presets.single.noise, isTrue);
      expect(await presets.save('Hum', hp), isTrue);
      expect(await presets.save('   ', hp), isFalse);

      final again = UserPresets(prefs);
      expect(again.presets.map((p) => p.id), ['Podcast', 'Hum']);
      expect(again.presets.last.stages[FilterKind.highPass], {'freq': 100, 'order': 2});

      await again.delete('Podcast');
      expect(UserPresets(prefs).presets.map((p) => p.id), ['Hum']);
    });

    test('broken or unknown stored data is skipped, values are clamped', () async {
      SharedPreferences.setMockInitialValues({UserPresets.prefsKey: '[{"name":"ok","stages":{"gain":{"gain":99},"warp":{}}},{"bad":1},3]'});
      final presets = UserPresets(await SharedPreferences.getInstance());
      expect(presets.presets.single.id, 'ok');
      expect(presets.presets.single.stages[FilterKind.gain], {'gain': 24});

      SharedPreferences.setMockInitialValues({UserPresets.prefsKey: 'not json'});
      expect(UserPresets(await SharedPreferences.getInstance()).presets, isEmpty);
    });

    test('stops at the maximum count but still overwrites', () async {
      final presets = UserPresets();
      for (var i = 0; i < UserPresets.maxCount; i++) {
        expect(await presets.save('p$i', const FilterPreset('x')), isTrue);
      }
      expect(await presets.save('one more', const FilterPreset('x')), isFalse);
      expect(await presets.save('p3', const FilterPreset('x', noise: true)), isTrue);
    });
  });

  group('EditHistory', () {
    EditEntry edit(String name, [int bytes = 100]) => EditEntry(path: name, bytes: bytes, label: name);

    test('adding appends and moves to the new entry; earlier entries are kept (each edit is made from the original)', () {
      final h = EditHistory('orig.wav');
      expect(h.current.isOriginal, isTrue);
      h.add(edit('a'));
      h.add(edit('b'));
      expect(h.index, 2);
      expect(h.usedBytes, 200);
      h.select(1);
      h.add(edit('c'));
      expect(h.entries.map((e) => e.path), ['orig.wav', 'a', 'b', 'c']);
      expect(h.entries.map((e) => e.number), [0, 1, 2, 3]);
      expect(h.index, 3);
    });

    test('replacing rebuilds an entry in place with the same number', () {
      final h = EditHistory('orig.wav');
      final a = edit('a');
      h.add(a);
      h.add(edit('b'));
      h.replace(a, edit('a2'));
      expect(h.entries.map((e) => e.path), ['orig.wav', 'a2', 'b']);
      expect(h.current.path, 'a2');
      expect(h.current.number, 1);
    });

    test('numbers stay stable when an entry is removed; removing the current one steps back', () {
      final h = EditHistory('orig.wav');
      h.add(edit('a'));
      h.add(edit('b'));
      h.add(edit('c'));
      expect(h.entries.map((e) => e.number), [0, 1, 2, 3]);
      expect(h.remove(0), isNull, reason: 'the original stays');
      expect(h.remove(2)!.path, 'b');
      expect(h.entries.map((e) => e.number), [0, 1, 3]);
      expect(h.index, 2);
      expect(h.remove(2)!.path, 'c');
      expect(h.current.path, 'a');
      h.add(edit('d'));
      expect(h.current.number, 2);
      h.select(0);
      h.remove(2);
      expect(h.index, 0, reason: 'removing a later entry keeps the current one');
    });

    test('the count cap blocks adding but not rebuilding', () {
      final h = EditHistory('orig.wav');
      for (var i = 0; i < EditHistory.hardMaxEdits; i++) {
        h.add(edit('$i'));
      }
      expect(h.blockFor(100, 0), HistoryBlock.count);
      h.select(3);
      expect(h.blockFor(100, 0), HistoryBlock.count, reason: 'new edits always go at the end');
      expect(h.blockFor(100, 0, replacing: h.current), isNull);
    });

    test('the disk share counts the space a rebuilt entry gives back', () {
      final h = EditHistory('orig.wav');
      expect(h.blockFor(600, 1000), HistoryBlock.disk); // 600 > 1000 × 0.5
      expect(h.blockFor(500, 1000), isNull);
      h.add(edit('a', 400));
      expect(h.blockFor(600, 1000), HistoryBlock.disk);
      expect(h.blockFor(600, 1000, replacing: h.current), isNull); // (1000 + 400) × 0.5 = 700
      expect(h.maxEdits(100, 1000), 6); // 1 + 1000 × 0.5 / 100
      expect(h.maxEdits(1, 1 << 40), EditHistory.hardMaxEdits);
      expect(h.maxEdits(100, 0), EditHistory.hardMaxEdits, reason: 'unknown free space');
    });
  });
}
