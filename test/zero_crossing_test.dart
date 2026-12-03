import 'dart:async';

import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_engine.dart';

const _rate = 44100;

/// 가짜 0점 교차: 가까운 프레임에서 17프레임 뒤 (프레임 경계).
double _crossing(double sec) => ((sec * _rate).round() + 17) / _rate;

Future<void> _open(WidgetTester tester, FakeAudioEngine engine) async {
  tester.view.physicalSize = const Size(1000, 1300);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PlayerScreen(path: '/music/take 01.flac', engine: engine, pollInterval: const Duration(milliseconds: 10)),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// 파형의 [from]..[to](가로 비율)를 Shift를 누르고 끌어 고른다. [whileDragging]은 손을 떼기 직전에 부른다.
Future<void> _select(WidgetTester tester, double from, double to, {void Function()? whileDragging}) async {
  final rect = tester.getRect(find.byKey(const ValueKey('waveform')));
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  final g = await tester.startGesture(Offset(rect.left + rect.width * from, rect.center.dy));
  await g.moveBy(const Offset(30, 0));
  await g.moveTo(Offset(rect.left + rect.width * to, rect.center.dy));
  await tester.pump();
  whileDragging?.call();
  await g.up();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

Future<void> _loopOn(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('selectionLoop')));
  await tester.pump();
}

/// 엔진에 걸린 반복 구간의 양 끝 (프레임).
(int, int) _loopFrames(FakeAudioEngine engine) {
  final (a, b) = engine.last!.loopCallsUs.last;
  return ((a / 1e6 * _rate).round(), (b / 1e6 * _rate).round());
}

void main() {
  testWidgets('letting go of a selection snaps both ends to zero crossings, and the loop keeps the exact frames', (tester) async {
    final engine = FakeAudioEngine()..zeroCrossingAt = _crossing;
    await _open(tester, engine);
    await _select(tester, 0.2, 0.3, whileDragging: () => expect(engine.zeroCrossingRequests, isEmpty, reason: 'not while dragging'));
    expect(engine.zeroCrossingRequests, hasLength(2));
    final [a, b] = engine.zeroCrossingRequests;
    expect(a, closeTo(185 * 0.2, 0.5));
    expect(b, closeTo(185 * 0.3, 0.5));

    await _loopOn(tester);
    // 반복은 ms가 아니라 마이크로초로 넘어가 프레임이 그대로 지켜진다.
    expect(_loopFrames(engine), ((a * _rate).round() + 17, (b * _rate).round() + 17));
    expect(tester.widget<IconButton>(find.byKey(const ValueKey('selectionSnap'))).isSelected, isTrue);
  });

  testWidgets('with snapping off nothing is asked; switching it on snaps the current selection', (tester) async {
    final engine = FakeAudioEngine()..zeroCrossingAt = _crossing;
    await _open(tester, engine);
    await _select(tester, 0.2, 0.3); // 구간이 있어야 단추가 보인다
    engine.zeroCrossingRequests.clear();
    await tester.tap(find.byKey(const ValueKey('selectionSnap')));
    await tester.pump();
    expect(tester.widget<IconButton>(find.byKey(const ValueKey('selectionSnap'))).isSelected, isFalse);
    await _select(tester, 0.4, 0.5);
    expect(engine.zeroCrossingRequests, isEmpty);
    await _loopOn(tester);
    final unsnapped = _loopFrames(engine);

    await tester.tap(find.byKey(const ValueKey('selectionSnap')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(engine.zeroCrossingRequests, hasLength(2));
    final snapped = _loopFrames(engine);
    expect(snapped.$1 - unsnapped.$1, inInclusiveRange(16, 18));
    expect(snapped.$2 - unsnapped.$2, inInclusiveRange(16, 18));
  });

  testWidgets('an answer that arrives after the selection moved on is thrown away', (tester) async {
    final gate = Completer<void>();
    final engine = FakeAudioEngine()
      ..zeroCrossingAt = _crossing
      ..zeroCrossingGate = gate;
    await _open(tester, engine);
    await _select(tester, 0.2, 0.3);
    await _select(tester, 0.6, 0.7); // 첫 답이 오기 전에 다시 고른다
    gate.complete();
    await tester.pump();
    await _loopOn(tester);
    final [_, _, a, b] = engine.zeroCrossingRequests;
    expect(_loopFrames(engine), ((a * _rate).round() + 17, (b * _rate).round() + 17), reason: 'the second selection, snapped');
  });

  testWidgets('if the file cannot be read the selection stays where it was let go', (tester) async {
    final engine = FakeAudioEngine()
      ..zeroCrossingAt = _crossing
      ..zeroCrossingError = 'gone';
    await _open(tester, engine);
    await _select(tester, 0.2, 0.3);
    await _loopOn(tester);
    final [a, b] = engine.zeroCrossingRequests;
    final (s, e) = _loopFrames(engine);
    expect((s - a * _rate).abs(), lessThan(2));
    expect((e - b * _rate).abs(), lessThan(2));
  });
}
