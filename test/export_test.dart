import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/audio_engine.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

const _source = '/music/take 01.flac';

class _Picker {
  _Picker(this.result);

  String? result;
  final names = <String>[];

  Future<String?> call(String suggestedName) async {
    names.add(suggestedName);
    return result;
  }
}

Widget _host(FakeAudioEngine engine, _Picker picker, {String path = _source}) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: PlayerScreen(path: path, engine: engine, pickSavePath: picker.call, pollInterval: const Duration(milliseconds: 10)),
);

Future<void> _open(WidgetTester tester, FakeAudioEngine engine, _Picker picker, {String path = _source}) async {
  tester.view.physicalSize = const Size(1000, 1300);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_host(engine, picker, path: path));
  await tester.pump();
  await tester.pump();
}

Future<void> _select(WidgetTester tester, double from, double to) async {
  final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  final g = await tester.startGesture(Offset(rect.left + rect.width * from, rect.center.dy));
  await g.moveBy(const Offset(30, 0));
  await g.moveTo(Offset(rect.left + rect.width * to, rect.center.dy));
  await g.up();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

Future<void> _openDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('exportButton')));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('exportConfirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('exports the whole file as 24-bit by default and says where it went', (tester) async {
    final engine = FakeAudioEngine();
    final picker = _Picker('/out/take 01.wav');
    await _open(tester, engine, picker);
    await _openDialog(tester);
    expect(find.byKey(const ValueKey('exportFormat')), findsOneWidget);
    expect(find.byKey(const ValueKey('exportDenoise')), findsNothing, reason: 'noise reduction is off');
    expect(tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('exportScope'))).selected, {false});
    await _confirm(tester);

    expect(picker.names, ['take 01.wav']);
    final r = engine.exportRequests.single;
    expect(
      (r.path, r.dest, r.format, r.start, r.span, r.bits, r.rate, r.denoise),
      (_source, '/out/take 01.wav', ExportFormat.wav, 0.0, 0.0, 24, 0, false),
    );
    expect(find.text('Exported take 01.wav'), findsOneWidget);
    expect(engine.last!.playing, isTrue, reason: 'playback is not interrupted');
  });

  testWidgets('the bit depth can be changed and ".wav" is added when the picker leaves it off', (tester) async {
    final engine = FakeAudioEngine();
    final picker = _Picker('/out/mix');
    await _open(tester, engine, picker);
    await _openDialog(tester);
    await tester.tap(find.text('16-bit'));
    await tester.pump();
    expect(find.textContaining('Dither'), findsOneWidget);
    await _confirm(tester);
    expect(engine.exportRequests.single.bits, 16);
    expect(engine.exportRequests.single.dest, '/out/mix.wav');
  });

  testWidgets('a selection is offered and chosen by default; only that range is exported', (tester) async {
    final engine = FakeAudioEngine();
    final picker = _Picker('/out/clip.wav');
    await _open(tester, engine, picker);
    await _select(tester, 0.2, 0.4);
    await _openDialog(tester);
    expect(tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('exportScope'))).selected, {true});
    expect(find.byKey(const ValueKey('exportSelectionLabel')), findsOneWidget);
    expect(find.textContaining('Selection: yes'), findsOneWidget);
    await _confirm(tester);

    expect(picker.names, ['take 01-clip.wav']);
    final r = engine.exportRequests.single;
    expect(r.start, closeTo(185 * 0.2, 1.0));
    expect(r.span, closeTo(185 * 0.2, 1.0));
    // 다시 열어 전체로 바꾸면 범위가 없다.
    await _openDialog(tester);
    await tester.tap(find.text('Whole file'));
    await tester.pump();
    await _confirm(tester);
    expect((engine.exportRequests.last.start, engine.exportRequests.last.span), (0.0, 0.0));
  });

  testWidgets('without a selection the selection option is disabled', (tester) async {
    await _open(tester, FakeAudioEngine(), _Picker(null));
    await _openDialog(tester);
    final scope = tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('exportScope')));
    expect(scope.segments.last.enabled, isFalse);
    expect(find.textContaining('Selection: none'), findsOneWidget);
  });

  testWidgets('with noise reduction on it is applied by default and can be turned off', (tester) async {
    final engine = FakeAudioEngine();
    final picker = _Picker('/out/x.wav');
    await _open(tester, engine, picker);
    // 노이즈 억제는 오른쪽 필터 독에 있다.
    await tester.tap(find.byKey(const ValueKey('dockToggleRight')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('noiseSwitch')));
    await tester.pump();
    await tester.pump();
    // 이 창 폭에서는 독이 내용 위에 떠 있으므로 접고 내보낸다.
    await tester.tap(find.byKey(const ValueKey('dockToggleRight')));
    await tester.pumpAndSettle();
    await _openDialog(tester);
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('exportDenoise'))).value, isTrue);
    await _confirm(tester);
    expect(picker.names, ['take 01-denoised.wav']);
    expect(engine.exportRequests.single.denoise, isTrue);
    expect(engine.exportRequests.single.strength, 0.5);

    await _openDialog(tester);
    await tester.tap(find.byKey(const ValueKey('exportDenoise')));
    await tester.pump();
    await _confirm(tester);
    expect(engine.exportRequests.last.denoise, isFalse);
    expect(picker.names.last, 'take 01.wav');
  });

  testWidgets('effects switched on in the dock are offered, on by default, and the gain is reported', (tester) async {
    final engine = FakeAudioEngine()..exportGainDb = -3.04;
    final picker = _Picker('/out/x.wav');
    await _open(tester, engine, picker);
    await _openDialog(tester);
    expect(find.byKey(const ValueKey('exportEffects')), findsNothing, reason: 'no effects switched on');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    Future<void> tap(String key) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    await tap('dockToggleRight');
    await tap('accordion_effects');
    await tap('stage_normalizePeak_switch');
    await tap('stage_fade_switch');
    await tap('dockToggleRight');
    await _openDialog(tester);
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('exportEffects'))).value, isTrue);
    expect(find.textContaining('Peak normalize −1 dB'), findsOneWidget);
    await _confirm(tester);
    expect(engine.exportRequests.single.effects.map((e) => e.kind.name), ['normalizePeak', 'fade']);
    expect(engine.exportRequests.single.filters, isEmpty);
    expect(find.text('Exported x.wav (normalized −3.0 dB)'), findsOneWidget);

    // 끄고 내보내면 이펙트 없이. (앞 알림이 사라진 뒤에 다음 알림이 뜬다.)
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await _openDialog(tester);
    await tester.tap(find.byKey(const ValueKey('exportEffects')));
    await tester.pump();
    await _confirm(tester);
    expect(engine.exportRequests.last.effects, isEmpty);
    expect(find.text('Exported x.wav'), findsOneWidget);

    // [변경 저장]으로 구워 넣은 칸을 내보낼 때는 처음부터 꺼 두고 그렇다고 알린다 (페이드가 겹치지 않게).
    await tap('dockToggleRight');
    await tap('filterApply');
    await tap('dockToggleLeft'); // 반영하면 기록 독이 떠서 열린다: 접는다.
    await _openDialog(tester);
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('exportEffects'))).value, isFalse);
    expect(find.textContaining('already in this version'), findsOneWidget);
    await _confirm(tester);
    expect(engine.exportRequests.last.effects, isEmpty);
  });

  testWidgets('cancelling either dialog exports nothing', (tester) async {
    final engine = FakeAudioEngine();
    final picker = _Picker(null);
    await _open(tester, engine, picker);
    await _openDialog(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(picker.names, isEmpty);

    await _openDialog(tester);
    await _confirm(tester); // 저장 창에서 취소
    expect(picker.names, hasLength(1));
    expect(engine.exportRequests, isEmpty);
  });

  testWidgets('refuses to overwrite the original file', (tester) async {
    final engine = FakeAudioEngine();
    await _open(tester, engine, _Picker('/music/take 01.wav'), path: '/music/take 01.wav');
    await _openDialog(tester);
    await _confirm(tester);
    expect(engine.exportRequests, isEmpty);
    expect(find.textContaining("can't overwrite"), findsOneWidget);
  });

  testWidgets('an engine failure is reported and the button works again', (tester) async {
    final engine = FakeAudioEngine()..exportError = 'disk full';
    await _open(tester, engine, _Picker('/out/a.wav'));
    await _openDialog(tester);
    await _confirm(tester);
    expect(find.text("Couldn't export: disk full"), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(const ValueKey('exportButton'))).onPressed, isNotNull);
  });

  testWidgets('FLAC: ".flac" is used, 32-bit float is not offered, and the rate can be changed', (tester) async {
    final engine = FakeAudioEngine();
    final picker = _Picker('/out/mix');
    await _open(tester, engine, picker);
    await _openDialog(tester);
    await tester.tap(find.text('32-bit float'));
    await tester.pump();
    await tester.tap(find.text('FLAC'));
    await tester.pump();
    expect(find.text('32-bit float'), findsNothing);
    expect(tester.widget<SegmentedButton<int>>(find.byKey(const ValueKey('exportBits'))).selected, {
      24,
    }, reason: '32-bit falls back to 24 for FLAC');
    expect(find.byKey(const ValueKey('exportRateHint')), findsOneWidget, reason: 'hints are always visible');
    expect(find.byKey(const ValueKey('exportFlacHint')), findsOneWidget);
    await tester.tap(find.text('48 kHz'));
    await tester.pump();
    await _confirm(tester);

    expect(picker.names, ['take 01.flac']);
    final r = engine.exportRequests.single;
    expect((r.dest, r.format, r.bits, r.rate), ('/out/mix.flac', ExportFormat.flac, 24, 48000));
  });

  testWidgets('while exporting the row shows progress and a stop button; the button is back afterwards', (tester) async {
    final engine = FakeAudioEngine()..holdExport = true;
    await _open(tester, engine, _Picker('/out/a.wav'));
    await _openDialog(tester);
    await tester.tap(find.byKey(const ValueKey('exportConfirm')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('exportButton')), findsNothing);
    expect(find.text('Exporting… 0%'), findsOneWidget);
    engine.lastExport!.report(0.42);
    await tester.pump();
    expect(find.text('Exporting… 42%'), findsOneWidget);

    engine.finishExport();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('exportProgress')), findsNothing);
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Exported a.wav'), findsOneWidget);
  });

  testWidgets('Stop cancels the export and says so', (tester) async {
    final engine = FakeAudioEngine()..holdExport = true;
    await _open(tester, engine, _Picker('/out/a.wav'));
    await _openDialog(tester);
    await tester.tap(find.byKey(const ValueKey('exportConfirm')));
    await tester.pump();
    await tester.pump(); // 진행 표시줄이 돌고 있어 pumpAndSettle은 못 쓴다
    await tester.tap(find.byKey(const ValueKey('exportStop')));
    await tester.pumpAndSettle();
    expect(engine.exportCancelRequested, isTrue);
    expect(find.text('Export stopped'), findsOneWidget);
    expect(find.byKey(const ValueKey('exportButton')), findsOneWidget);
    expect(find.textContaining("Couldn't export"), findsNothing);
  });

  testWidgets('leaving the screen mid-export cancels it', (tester) async {
    final engine = FakeAudioEngine()..holdExport = true;
    await _open(tester, engine, _Picker('/out/a.wav'));
    await _openDialog(tester);
    await tester.tap(find.byKey(const ValueKey('exportConfirm')));
    await tester.pump();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(engine.exportCancelRequested, isTrue);
  });
}
