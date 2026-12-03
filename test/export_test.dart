import 'dart:async';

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
    expect(find.text('Export as WAV'), findsOneWidget);
    expect(find.byKey(const ValueKey('exportDenoise')), findsNothing, reason: 'noise reduction is off');
    expect(tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('exportScope'))).selected, {false});
    await _confirm(tester);

    expect(picker.names, ['take 01.wav']);
    final r = engine.exportRequests.single;
    expect((r.path, r.dest, r.start, r.span, r.bits, r.denoise), (_source, '/out/take 01.wav', 0.0, 0.0, 24, false));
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
  });

  testWidgets('with noise reduction on it is applied by default and can be turned off', (tester) async {
    final engine = FakeAudioEngine();
    final picker = _Picker('/out/x.wav');
    await _open(tester, engine, picker);
    await tester.tap(find.byKey(const ValueKey('noiseSwitch')));
    await tester.pump();
    await tester.pump();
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

  testWidgets('while exporting the button shows progress and cannot be pressed again', (tester) async {
    final engine = _SlowExportEngine();
    await _open(tester, engine, _Picker('/out/a.wav'));
    await _openDialog(tester);
    await tester.tap(find.byKey(const ValueKey('exportConfirm')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Exporting…'), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(const ValueKey('exportButton'))).onPressed, isNull);

    engine.finish.complete();
    await tester.pumpAndSettle();
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Exported a.wav'), findsOneWidget);
  });
}

class _SlowExportEngine extends FakeAudioEngine {
  final finish = Completer<void>();

  @override
  Future<ExportResult> exportWav(
    String path,
    String dest, {
    required double startSec,
    required double spanSec,
    required int bits,
    NoiseProfile? noise,
    double strength = 0.5,
  }) async {
    await finish.future;
    return super.exportWav(path, dest, startSec: startSec, spanSec: spanSec, bits: bits, noise: noise, strength: strength);
  }
}
