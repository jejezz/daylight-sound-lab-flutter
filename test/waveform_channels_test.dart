import 'dart:io';
import 'dart:typed_data';

import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:daylight_sound_lab/player/waveform.dart';
import 'package:daylight_sound_lab/player/waveform_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fake_audio_engine.dart';

void main() {
  late Directory tmp;
  late String original;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('wave_channels_');
    original = (File(
      p.join(tmp.path, 'talk.wav'),
    )..writeAsBytesSync([1, 2, 3])).path;
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  Future<FakeAudioEngine> open(
    WidgetTester tester, {
    required bool stereo,
  }) async {
    final engine = FakeAudioEngine()..waveStereo = stereo;
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PlayerScreen(
          path: original,
          engine: engine,
          pollInterval: const Duration(milliseconds: 10),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return engine;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  bool split(WidgetTester tester) =>
      tester.widget<WaveformView>(find.byKey(const ValueKey('waveform'))).split;

  testWidgets(
    'a stereo file opens split into left and right; the button combines them',
    (tester) async {
      await open(tester, stereo: true);
      expect(split(tester), isTrue, reason: 'stereo starts split');
      await tester.tap(find.byKey(const ValueKey('channelSplitToggle')));
      await tester.pump();
      expect(split(tester), isFalse);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('channelSplitToggle')));
      await tester.pump();
      expect(split(tester), isTrue);
      await close(tester);
    },
  );

  testWidgets('a mono file has no such button', (tester) async {
    await open(tester, stereo: false);
    expect(find.byKey(const ValueKey('channelSplitToggle')), findsNothing);
    expect(split(tester), isFalse);
    await close(tester);
  });

  testWidgets('the split view still draws after zooming in on the detail', (
    tester,
  ) async {
    final engine = await open(tester, stereo: true);
    expect(split(tester), isTrue);
    final view = tester
        .widget<WaveformView>(find.byKey(const ValueKey('waveform')))
        .view;
    view.zoomTime(40);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(engine.waveformRangeRequests, isNotEmpty);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets(
    'dragging the splitter trades height between the waveform and the spectrogram',
    (tester) async {
      await open(tester, stereo: true);
      double h(String key) => tester.getSize(find.byKey(ValueKey(key))).height;
      final wave0 = h('waveform'), spec0 = h('spectrogram');
      // 시작: 스테레오를 나눠 보이면 파형이 절반쯤 쓴다 (모노는 2:3).
      expect(wave0 / (wave0 + spec0), closeTo(0.5, 0.03));

      final handle = find.byKey(const ValueKey('paneSplitter'));
      await tester.drag(handle, const Offset(0, 80));
      await tester.pump();
      // 끌기 시작 임계값(slop)만큼은 안 따라가므로 80 px보다 조금 덜 움직인다.
      expect(h('waveform'), greaterThan(wave0 + 40));
      expect(h('waveform') + h('spectrogram'), closeTo(wave0 + spec0, 1));

      // 끝까지 끌어도 두 칸 다 최소 높이는 남는다.
      await tester.drag(handle, const Offset(0, 2000));
      await tester.pump();
      expect(h('spectrogram'), greaterThanOrEqualTo(80));
      await tester.drag(handle, const Offset(0, -4000));
      await tester.pump();
      expect(h('waveform'), greaterThanOrEqualTo(120));

      // 두 번 누르면 처음대로.
      await tester.tap(handle);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(handle);
      await tester.pump();
      expect(h('waveform'), closeTo(wave0, 1));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 3)); // 툴팁·확대 구간 다시 재기 타이머
      await close(tester);
    },
  );

  test(
    'ChannelPeaks.maybe is null for mono (empty arrays) or mismatched lengths',
    () {
      Float32List z(int n) => Float32List(n);
      expect(ChannelPeaks.maybe(z(0), z(0), z(0), z(0), 5), isNull);
      expect(ChannelPeaks.maybe(z(5), z(5), z(5), z(4), 5), isNull);
      expect(ChannelPeaks.maybe(z(5), z(5), z(5), z(5), 5), isNotNull);
    },
  );
}
