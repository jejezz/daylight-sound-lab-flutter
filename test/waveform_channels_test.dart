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
    'a stereo file gets a button that splits the waveform into left and right',
    (tester) async {
      await open(tester, stereo: true);
      expect(split(tester), isFalse, reason: 'starts combined');
      await tester.tap(find.byKey(const ValueKey('channelSplitToggle')));
      await tester.pump();
      expect(split(tester), isTrue);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('channelSplitToggle')));
      await tester.pump();
      expect(split(tester), isFalse);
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
    await tester.tap(find.byKey(const ValueKey('channelSplitToggle')));
    await tester.pump();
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
