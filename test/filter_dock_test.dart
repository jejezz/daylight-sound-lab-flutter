import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/audio_engine.dart';
import 'package:daylight_sound_lab/player/edit_history.dart';
import 'package:daylight_sound_lab/player/dock.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/user_presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

const _source = '/music/take 01.flac';

/// 저장 위치 창 대신: 고른 이름을 기록하고 정해 둔 경로를 돌려준다.
final _savedNames = <String>[];
Future<String?> _pickSave(String name) async {
  _savedNames.add(name);
  return '/out/$name';
}

Future<void> _open(WidgetTester tester, FakeAudioEngine engine, {Size size = const Size(1400, 1100), UserPresets? presets}) async {
  _savedNames.clear();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PlayerScreen(
        path: _source,
        engine: engine,
        pollInterval: const Duration(milliseconds: 10),
        userPresets: presets,
        pickSavePath: _pickSave,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await _reach(tester, f);
  // 가운데로 끌어온다: 맨 위로 붙이면 독의 머리줄 밑에 가려 누르지 못한다.
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
  await tester.pump();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// 독 목록은 보이는 곳 근처만 만든다: [f]가 아직 없으면 목록을 아래로, 그래도 없으면 위로 굴려 만들게 한다.
Future<void> _reach(WidgetTester tester, Finder f) async {
  if (f.evaluate().isNotEmpty) return;
  final accordion = find.byType(Accordion);
  if (accordion.evaluate().isEmpty) return;
  final list = find.descendant(of: accordion, matching: find.byType(Scrollable)).first;
  for (final delta in [200.0, -200.0]) {
    try {
      await tester.scrollUntilVisible(f, delta, scrollable: list, maxScrolls: 60);
      return;
    } on StateError {
      // 이 방향에는 없다.
    }
  }
}

/// 단계 스위치가 켜져 있는가.
Future<bool> _switchOn(WidgetTester tester, String kind) async {
  final f = find.byKey(ValueKey('stage_${kind}_switch'));
  await _reach(tester, f);
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
  await tester.pump();
  return tester.widget<Switch>(f).value;
}

/// 위젯 트리를 내려 화면을 떠난다 (임시 폴더 정리와 타이머 해제).
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  testWidgets('a wide window opens the filter dock; a narrow one keeps both docks as rails', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    expect(find.byKey(const ValueKey('filterApply')), findsOneWidget);
    expect(find.byKey(const ValueKey('historyCount')), findsNothing, reason: 'history opens on the first edit');
    await _close(tester);

    await _open(tester, FakeAudioEngine(), size: const Size(1000, 1100));
    expect(find.byKey(const ValueKey('filterApply')), findsNothing);
    await _tap(tester, 'dockToggleRight');
    expect(find.byKey(const ValueKey('filterApply')), findsOneWidget);

    // 떠 있는 독은 하나만: 기록 독을 펴면 필터 독은 접힌다. 바깥을 누르면 접힌다.
    await _tap(tester, 'dockToggleLeft');
    expect(find.byKey(const ValueKey('historyCount')), findsOneWidget);
    expect(find.byKey(const ValueKey('filterApply')), findsNothing);
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('dockScrim'))) + const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('historyCount')), findsNothing);
    expect(find.byKey(const ValueKey('dockScrim')), findsNothing);
    await _close(tester);
  });

  testWidgets('the title bar shows memory use', (tester) async {
    await _open(tester, FakeAudioEngine());
    expect(find.descendant(of: find.byKey(const ValueKey('memoryInfo')), matching: find.textContaining('Memory')), findsOneWidget);
    await _close(tester);
  });

  testWidgets('apply with nothing switched on says so and does not touch the engine', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'filterApply');
    expect(engine.exportRequests, isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
    await _close(tester);
  });

  testWidgets('apply renders the filters into a working copy, switches to it, and history can go back', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'stage_highPass_switch');
    await _tap(tester, 'filterApply');

    final req = engine.exportRequests.single;
    expect(req.path, _source);
    expect(req.format, ExportFormat.wav);
    expect(req.bits, 32);
    expect((req.start, req.span), (0.0, 0.0));
    expect(req.filters.single.kind, FilterKind.highPass);
    expect(engine.opened.last, req.dest, reason: 'playback now uses the working copy');
    expect(engine.waveformRequests.last, req.dest);
    expect(engine.spectrogramRequests.last, req.dest);

    // 기록이 열리고 "원본 / 변경1(하이패스 80 Hz …)"이 보인다.
    expect(find.byKey(const ValueKey('historyEntry_0')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('historyEntry_1')), matching: find.textContaining('80 Hz')), findsOneWidget);
    expect(find.text('1 / max ${EditHistory.hardMaxEdits}'), findsOneWidget);

    // 두 번째 반영도 원본에서 만든다 (변경본끼리 쌓지 않는다).
    await _tap(tester, 'filterApply');
    expect(engine.exportRequests.last.path, _source);
    final second = engine.exportRequests.last.dest;

    // 원본으로 돌아가면 원본 파일로 다시 열고, 이미 잰 파형은 다시 재지 않는다.
    final waveforms = engine.waveformRequests.length;
    await _tap(tester, 'historyEntry_0');
    expect(engine.opened.last, _source);
    expect(engine.waveformRequests.length, waveforms);

    // 원본을 고르면 필터도 모두 꺼진다. 다시 켜고 새로 반영하면 맨 뒤에 붙고 앞의 두 칸은 남는다 (설정끼리 견주어 듣는다).
    expect(await _switchOn(tester, 'highPass'), isFalse);
    await _tap(tester, 'stage_highPass_switch');
    await _tap(tester, 'filterApply');
    expect(engine.exportRequests.last.path, _source);
    expect(engine.exportRequests.last.dest, isNot(second));
    expect(find.byKey(const ValueKey('historyEntry_3')), findsOneWidget);
    expect(find.text('3 / max ${EditHistory.hardMaxEdits}'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('preview puts the filter settings on playback as they change, and turns off once baked in', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    final first = engine.last!;
    Switch preview() => tester.widget<Switch>(find.byKey(const ValueKey('filterPreview')));

    // 꺼져 있으면 필터를 바꿔도 재생에는 아무것도 걸지 않는다.
    await _tap(tester, 'stage_highPass_switch');
    expect(first.filterCalls, isEmpty);

    await _tap(tester, 'filterPreview');
    expect(preview().value, isTrue);
    expect(first.filters.single.kind, FilterKind.highPass);
    await _tap(tester, 'stage_notch_switch');
    expect(first.filters.map((f) => f.kind), [FilterKind.highPass, FilterKind.notch]);
    await _tap(tester, 'stage_highPass_switch');
    expect(first.filters.map((f) => f.kind), [FilterKind.notch]);

    // 끄면 필터를 뗀다.
    await _tap(tester, 'filterPreview');
    expect(first.filters, isEmpty);
    final calls = first.filterCalls.length;
    await _tap(tester, 'stage_lowPass_switch');
    expect(first.filterCalls.length, calls, reason: 'off: changes are not sent');

    // 다시 켜고 반영하면 파일에 들어갔으므로 미리듣기는 꺼지고, 새 세션에는 필터가 없다.
    await _tap(tester, 'filterPreview');
    await _tap(tester, 'filterApply');
    expect(preview().value, isFalse);
    expect(engine.last, isNot(same(first)));
    expect(engine.last!.filterCalls, isEmpty);

    // 켠 채로 기록 칸을 옮기면 그 칸의 설정이 다시 걸리지 않게 꺼진다.
    await _tap(tester, 'filterPreview');
    expect(engine.last!.filters, isNotEmpty);
    await _tap(tester, 'historyEntry_0');
    expect(preview().value, isFalse);
    expect(engine.last!.filterCalls, isEmpty);
    await _close(tester);
  });

  testWidgets('effects are applied with the filters (not previewed) and the history shows the gain used', (tester) async {
    final engine = FakeAudioEngine()..exportGainDb = 4.24;
    await _open(tester, engine);
    final first = engine.last!;
    await _tap(tester, 'filterPreview');
    await _tap(tester, 'accordion_effects');
    expect(find.text('Not heard in the preview. Press Save change to apply them.'), findsOneWidget);
    await _tap(tester, 'stage_normalizeLoudness_switch');
    await _tap(tester, 'stage_fade_switch');
    expect(first.filters, isEmpty, reason: 'effects are not put on playback');

    // 이펙트만 켜도 반영할 것이 있다.
    await _tap(tester, 'filterApply');
    final req = engine.exportRequests.single;
    expect(req.filters, isEmpty);
    expect(req.effects.map((e) => e.kind), [FilterKind.normalizeLoudness, FilterKind.fade]);
    expect(req.effects.first['target'], -16);
    expect(
      find.descendant(of: find.byKey(const ValueKey('historyEntry_1')), matching: find.textContaining('−16 LUFS (+4.2 dB)')),
      findsOneWidget,
    );

    // 칸을 고르면 이펙트 설정도 돌아온다.
    await _tap(tester, 'historyEntry_0');
    expect(await _switchOn(tester, 'fade'), isFalse);
    await _tap(tester, 'historyEntry_1');
    expect(await _switchOn(tester, 'fade'), isTrue);
    await _close(tester);
  });

  testWidgets('a value the engine refuses turns preview off and says why', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'stage_highPass_switch');
    engine.last!.filterError = 'frequency out of range';
    await _tap(tester, 'filterPreview');
    expect(tester.widget<Switch>(find.byKey(const ValueKey('filterPreview'))).value, isFalse);
    expect(find.textContaining('frequency out of range'), findsOneWidget);
    await _close(tester);
  });

  bool noiseSwitch(WidgetTester tester) => tester.widget<Switch>(find.byKey(const ValueKey('noiseSwitch'))).value;

  testWidgets('noise reduction stays on after apply but is not put on the baked copy again', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'noiseSwitch');
    expect(engine.noiseProfileRequests, [_source]);
    expect(engine.last!.noiseCalls.last.$1, isTrue, reason: 'heard live on the original');
    await _tap(tester, 'filterApply');
    final req = engine.exportRequests.single;
    expect(req.path, _source);
    expect(req.denoise, isTrue);
    expect(req.filters, isEmpty);
    expect(engine.opened.last, req.dest);
    expect(noiseSwitch(tester), isTrue, reason: 'the switch shows what this edit was made with');
    expect(engine.last!.noiseCalls, isEmpty, reason: 'not reduced a second time');
    expect(find.byKey(const ValueKey('noiseBaked')), findsOneWidget);
    await _close(tester);
  });

  testWidgets('changing the strength on an edit rebuilds that edit from the original, in place', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'stage_gain_switch');
    await _tap(tester, 'noiseSwitch');
    await _tap(tester, 'filterApply');
    final first = engine.exportRequests.single;

    final slider = find.descendant(of: find.byKey(const ValueKey('noiseStrength')), matching: find.byType(Slider));
    if (slider.evaluate().isEmpty) await _tap(tester, 'stage_noise_open');
    await tester.ensureVisible(slider);
    await tester.drag(slider, const Offset(60, 0));
    await tester.pumpAndSettle();

    final rebuilt = engine.exportRequests.last;
    expect(engine.exportRequests, hasLength(2));
    expect(rebuilt.path, _source, reason: 'made from the original, not from the noise-reduced edit');
    expect(rebuilt.denoise, isTrue);
    expect(rebuilt.strength, greaterThan(first.strength));
    expect(rebuilt.filters.single.kind, FilterKind.gain, reason: 'the edit keeps its filter settings');
    expect(engine.noiseProfileRequests, [_source], reason: 'the original profile is reused');
    expect(find.byKey(const ValueKey('historyEntry_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('historyEntry_2')), findsNothing, reason: 'replaced, not added');
    expect(engine.opened.last, rebuilt.dest);
    expect(engine.last!.noiseCalls, isEmpty);
    expect(noiseSwitch(tester), isTrue);

    // 끄면 노이즈 억제만 뺀 같은 설정으로 원본에서 다시 만든다.
    await _tap(tester, 'noiseSwitch');
    expect(engine.exportRequests, hasLength(3));
    expect(engine.exportRequests.last.path, _source);
    expect(engine.exportRequests.last.denoise, isFalse);
    expect(noiseSwitch(tester), isFalse);
    expect(find.byKey(const ValueKey('historyEntry_2')), findsNothing);
    await _close(tester);
  });

  testWidgets('each history entry brings back its own noise switch; the original has none', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'noiseSwitch');
    await _tap(tester, 'filterApply');
    final edit = engine.exportRequests.single.dest;

    await _tap(tester, 'historyEntry_0');
    expect(engine.opened.last, _source);
    expect(noiseSwitch(tester), isFalse);
    expect(engine.last!.noiseCalls, isEmpty);

    await _tap(tester, 'historyEntry_1');
    expect(engine.opened.last, edit);
    expect(noiseSwitch(tester), isTrue);
    expect(engine.last!.noiseCalls, isEmpty);
    await _close(tester);
  });

  testWidgets('preview on an edit plays the original with the dock settings, and goes back to the edit when off', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'stage_gain_switch');
    await _tap(tester, 'noiseSwitch');
    await _tap(tester, 'filterApply');
    final edit = engine.exportRequests.single.dest;

    await _tap(tester, 'filterPreview');
    expect(engine.opened.last, _source);
    expect(engine.last!.filters.single.kind, FilterKind.gain);
    expect(engine.last!.noiseCalls.last.$1, isTrue);

    await _tap(tester, 'filterPreview');
    expect(engine.opened.last, edit);
    expect(engine.last!.noiseCalls, isEmpty);
    await _close(tester);
  });

  testWidgets('each history entry can be saved like an export: the edit or the original', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'stage_highPass_switch');
    await _tap(tester, 'filterApply');
    final copy = engine.exportRequests.single.dest;

    await _tap(tester, 'historySave_1');
    await _tap(tester, 'exportConfirm');
    expect(_savedNames.last, 'take 01-edit1.wav');
    expect(engine.exportRequests.last.path, copy);
    expect(engine.exportRequests.last.dest, '/out/take 01-edit1.wav');

    await _tap(tester, 'historySave_0');
    await _tap(tester, 'exportConfirm');
    expect(_savedNames.last, 'take 01.wav');
    expect(engine.exportRequests.last.path, _source, reason: 'the original, even while the edit is playing');
    expect(engine.opened.last, copy, reason: 'saving does not switch');
    await _close(tester);
  });

  testWidgets('deleting the current edit asks first, removes it, and goes back to the one before', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    await _tap(tester, 'stage_gain_switch');
    await _tap(tester, 'filterApply');
    final first = engine.exportRequests.last.dest;
    await _tap(tester, 'filterApply');
    expect(find.text('Edit 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('historyDelete_0')), findsNothing, reason: 'the original cannot be deleted');

    // 취소하면 그대로다.
    await _tap(tester, 'historyDelete_2');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Edit 2'), findsOneWidget);

    await _tap(tester, 'historyDelete_2');
    await _tap(tester, 'historyDeleteConfirm');
    expect(find.text('Edit 2'), findsNothing);
    expect(engine.opened.last, first);
    expect(find.text('1 / max ${EditHistory.hardMaxEdits}'), findsOneWidget);

    // 지운 뒤 새로 만들면 번호가 이어진다 (Edit 2).
    await _tap(tester, 'filterApply');
    expect(find.text('Edit 2'), findsOneWidget);

    // 가운데 칸을 지워도 뒤 칸은 남고 이름도 그대로다.
    await _tap(tester, 'historyDelete_1');
    await _tap(tester, 'historyDeleteConfirm');
    expect(find.text('Edit 1'), findsNothing);
    expect(find.text('Edit 2'), findsOneWidget);
    expect(engine.opened.last, isNot(first));
    await _close(tester);
  });

  testWidgets('choosing an entry puts the settings that made it back into the filter dock', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine);
    bool on(String kind) => tester.widget<Switch>(find.byKey(ValueKey('stage_${kind}_switch'))).value;
    await _tap(tester, 'stage_highPass_switch');
    await _tap(tester, 'filterApply'); // Edit 1: HPF
    await _tap(tester, 'stage_lowPass_switch');
    await _tap(tester, 'filterApply'); // Edit 2: HPF + LPF
    expect(engine.exportRequests.last.filters.map((f) => f.kind), [FilterKind.highPass, FilterKind.lowPass]);

    await _tap(tester, 'historyEntry_1');
    expect((on('highPass'), on('lowPass')), (true, false));
    await _tap(tester, 'historyEntry_0');
    expect((on('highPass'), on('lowPass')), (false, false));
    await _tap(tester, 'historyEntry_2');
    expect((on('highPass'), on('lowPass')), (true, true));
    await _close(tester);
  });

  testWidgets('apply shows progress and can be stopped; nothing is added', (tester) async {
    final engine = FakeAudioEngine()..holdExport = true;
    await _open(tester, engine);
    await _tap(tester, 'stage_gain_switch');
    await tester.tap(find.byKey(const ValueKey('filterApply')));
    await tester.pump();
    engine.lastExport!.progress.value = 0.42;
    await tester.pump();
    expect(find.text('Applying… 42%'), findsOneWidget);
    await _tap(tester, 'filterStop');
    expect(engine.exportCancelRequested, isTrue);
    expect(find.byKey(const ValueKey('filterApply')), findsOneWidget);
    expect(engine.opened, [_source]);
    await _close(tester);
  });

  testWidgets('not enough disk space blocks the edit before anything is written', (tester) async {
    final engine = FakeAudioEngine()..freeDisk = 1000;
    await _open(tester, engine);
    await _tap(tester, 'stage_gain_switch');
    await _tap(tester, 'filterApply');
    expect(engine.exportRequests, isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a built-in preset fills the filters; the current settings can be saved as my preset', (tester) async {
    final presets = UserPresets();
    await _open(tester, FakeAudioEngine(), presets: presets);
    await _tap(tester, 'accordion_presets');
    expect(find.byKey(const ValueKey('presetsEmpty')), findsOneWidget);
    await _tap(tester, 'preset_radio');
    expect(await _switchOn(tester, 'lowPass'), isTrue);
    expect(await _switchOn(tester, 'gain'), isFalse);

    await _tap(tester, 'presetSave');
    await tester.enterText(find.byKey(const ValueKey('presetName')), 'Phone call');
    await _tap(tester, 'presetNameConfirm');
    expect(presets.presets.single.id, 'Phone call');
    expect(presets.presets.single.stages.keys, containsAll([FilterKind.highPass, FilterKind.lowPass]));
    expect(find.byKey(const ValueKey('userPreset_Phone call')), findsOneWidget);

    // 모두 끈 뒤 내 프리셋을 누르면 되살아난다.
    await _tap(tester, 'filterReset');
    expect(await _switchOn(tester, 'lowPass'), isFalse);
    await _tap(tester, 'userPreset_Phone call');
    expect(await _switchOn(tester, 'lowPass'), isTrue);
    await _close(tester);
  });

  testWidgets('saving with nothing switched on is refused', (tester) async {
    final presets = UserPresets();
    await _open(tester, FakeAudioEngine(), presets: presets);
    await _tap(tester, 'accordion_presets');
    await _tap(tester, 'presetSave');
    await tester.enterText(find.byKey(const ValueKey('presetName')), 'Empty');
    await _tap(tester, 'presetNameConfirm');
    expect(presets.presets, isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
    await _close(tester);
  });
}
