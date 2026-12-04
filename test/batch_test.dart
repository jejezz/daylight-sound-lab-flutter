import 'dart:io';

import 'package:daylight_sound_lab/batch/batch_runner.dart';
import 'package:daylight_sound_lab/batch/batch_screen.dart';
import 'package:daylight_sound_lab/batch/batch_settings.dart';
import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:daylight_sound_lab/home/home_screen.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/audio_engine.dart';
import 'package:daylight_sound_lab/player/filter_model.dart';
import 'package:daylight_sound_lab/player/loudness_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

void main() {
  late Directory tmp;
  late List<String> files;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('batch_');
    files = [
      for (final name in ['a.wav', 'b.mp3', 'c.flac'])
        (File(p.join(tmp.path, name))..writeAsBytesSync([1, 2, 3])).path,
    ];
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  BatchRecipe recipe({
    bool noise = false,
    String? folder,
    String suffix = '-processed',
    ExportFormat format = ExportFormat.wav,
  }) => BatchRecipe(
    filters: const [
      FilterStage(FilterKind.highPass, {'freq': 80, 'order': 4}),
    ],
    effects: const [
      FilterStage(FilterKind.normalizeLoudness, {'target': -16}),
    ],
    noise: noise,
    strength: 0.7,
    format: format,
    bits: 24,
    sampleRate: 48000,
    folder: folder,
    suffix: suffix,
  );

  group('destination', () {
    test('next to the original with the suffix, numbered when taken, never the source itself', () {
      final src = p.join('x', 'talk.wav');
      bool none(String _) => false;
      expect(
        batchDest(
          src,
          suffix: '-processed',
          format: ExportFormat.flac,
          taken: none,
        ),
        p.join('x', 'talk-processed.flac'),
      );
      expect(
        batchDest(
          src,
          folder: 'out',
          suffix: '',
          format: ExportFormat.flac,
          taken: none,
        ),
        p.join('out', 'talk.flac'),
      );
      final taken = {p.join('x', 'talk-p.wav'), p.join('x', 'talk-p (2).wav')};
      expect(
        batchDest(
          src,
          suffix: '-p',
          format: ExportFormat.wav,
          taken: taken.contains,
        ),
        p.join('x', 'talk-p (3).wav'),
      );
      expect(
        batchDest(src, suffix: '', format: ExportFormat.wav, taken: none),
        p.join('x', 'talk (2).wav'),
        reason: 'never the source',
      );
    });
  });

  group('runner', () {
    test('processes every file in turn with the same recipe and measures each result', () async {
      final engine = FakeAudioEngine()
        ..rangeLoudness = const LoudnessStats(
          sampleRate: 48000,
          frames: 48000,
          integratedLufs: -16.1,
          truePeakDb: -1.4,
        );
      final runner = BatchRunner(engine)..add([...files, files.first]);
      expect(runner.items, hasLength(3), reason: 'duplicates are skipped');
      await runner.run(recipe(noise: true));

      expect(
        engine.noiseProfileRequests,
        files,
        reason: 'noise is measured per file',
      );
      expect(engine.exportRequests.map((r) => r.path), files);
      final r = engine.exportRequests.first;
      expect(
        (r.format, r.bits, r.rate, r.denoise, r.strength, r.start, r.span),
        (ExportFormat.wav, 24, 48000, true, 0.7, 0.0, 0.0),
      );
      expect(r.filters.single.kind, FilterKind.highPass);
      expect(r.effects.single.kind, FilterKind.normalizeLoudness);
      expect(r.dest, p.join(tmp.path, 'a-processed.wav'));
      expect(engine.loudnessRequests.map((x) => x.$1), [
        for (final f in files)
          p.setExtension(
            p.join(tmp.path, '${p.basenameWithoutExtension(f)}-processed'),
            '.wav',
          ),
      ]);
      expect(
        runner.items.every(
          (i) =>
              i.status == BatchStatus.done &&
              i.loudness!.integratedLufs == -16.1,
        ),
        isTrue,
      );
      expect(runner.progress, 1);
      expect(runner.running, isFalse);
      runner.dispose();
    });

    test('a failed file does not stop the rest; a file with no noise-only part goes on without noise reduction', () async {
      final engine = FakeAudioEngine()
        ..exportErrorFor = ((path) =>
            path.endsWith('b.mp3') ? 'cannot decode' : null)
        ..noiseProfileError = 'too short';
      File(files.last).deleteSync();
      final runner = BatchRunner(engine)..add(files);
      await runner.run(recipe(noise: true));
      final [a, b, c] = runner.items;
      expect(a.status, BatchStatus.done);
      expect(a.noiseSkipped, isTrue);
      expect(engine.exportRequests.first.denoise, isFalse);
      expect((b.status, b.error), (BatchStatus.failed, 'cannot decode'));
      expect((c.status, c.error), (BatchStatus.failed, 'missing'));
      expect(
        engine.exportRequests,
        hasLength(2),
        reason: 'the missing file is not exported',
      );
      runner.dispose();
    });

    test(
      'two inputs with the same name going to one folder get different outputs',
      () async {
        final sub = Directory(p.join(tmp.path, 'sub'))..createSync();
        final twin = (File(
          p.join(sub.path, 'a.wav'),
        )..writeAsBytesSync([1])).path;
        final out = Directory(p.join(tmp.path, 'out'))..createSync();
        final engine = FakeAudioEngine();
        final runner = BatchRunner(engine)..add([files.first, twin]);
        await runner.run(recipe(folder: out.path, suffix: ''));
        expect(engine.exportRequests.map((r) => r.dest), [
          p.join(out.path, 'a.wav'),
          p.join(out.path, 'a (2).wav'),
        ]);
        runner.dispose();
      },
    );

    test('stop cancels the current file and leaves the rest waiting; running again picks them up', () async {
      final engine = FakeAudioEngine()..holdExport = true;
      final runner = BatchRunner(engine)..add(files);
      final run = runner.run(recipe());
      await Future<void>.delayed(Duration.zero);
      engine.lastExport!.report(0.5);
      expect(runner.items.first.progress, 0.5);
      expect(runner.progress, closeTo(0.5 / 3, 1e-9));
      runner.stop();
      await run;
      expect(engine.exportCancelRequested, isTrue);
      expect(runner.items.map((i) => i.status), [
        BatchStatus.cancelled,
        BatchStatus.waiting,
        BatchStatus.waiting,
      ]);
      expect(runner.hasPending, isTrue);

      engine.holdExport = false;
      await runner.run(recipe());
      expect(runner.items.every((i) => i.status == BatchStatus.done), isTrue);
      expect(engine.exportRequests, hasLength(4));
      // 다 끝났으면 [모두 다시 처리]가 처음부터 다시 한다.
      runner.resetAll();
      expect(
        runner.items.every((i) => i.status == BatchStatus.waiting),
        isTrue,
      );
      runner.dispose();
    });
  });

  test('settings remember the choices and drop unusable values', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = BatchSettings(prefs)
      ..presetId = 'voice'
      ..format = ExportFormat.flac
      ..bits = 16
      ..sampleRate = 48000
      ..folder = '/out'
      ..suffix = '-clean'
      ..noise = false
      ..strength = 0.3;
    final back = BatchSettings(prefs);
    expect(
      (
        back.presetId,
        back.format,
        back.bits,
        back.sampleRate,
        back.folder,
        back.suffix,
        back.noise,
        back.strength,
      ),
      ('voice', ExportFormat.flac, 16, 48000, '/out', '-clean', false, 0.3),
    );
    s
      ..format = ExportFormat.wav
      ..bits = 32
      ..format = ExportFormat.flac;
    expect(s.bits, 24, reason: 'FLAC has no 32-bit float');
    SharedPreferences.setMockInitialValues({
      BatchSettings.prefsKey: '{"bits": 7, "format": "ogg", "preset": 3}',
    });
    final odd = BatchSettings(await SharedPreferences.getInstance());
    expect(
      (odd.bits, odd.format, odd.presetId),
      (24, ExportFormat.wav, BatchSettings.defaultPreset),
    );
  });

  group('screen', () {
    Future<FakeAudioEngine> open(
      WidgetTester tester, {
      List<String> initial = const [],
      List<String> picked = const [],
    }) async {
      final engine = FakeAudioEngine();
      tester.view.physicalSize = const Size(1300, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BatchScreen(
            engine: engine,
            initialFiles: initial,
            pickFiles: (_) async => picked,
            pickFolder: (_) async => p.join(tmp.path, 'out'),
            revealFile: (_) async => true,
          ),
        ),
      );
      await tester.pump();
      return engine;
    }

    Future<void> tap(WidgetTester tester, String key) async {
      final f = find.byKey(ValueKey(key));
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'add files, run the default preset, and see each result with its loudness',
      (tester) async {
        final engine = await open(
          tester,
          picked: [...files, p.join(tmp.path, 'notes.txt')],
        );
        expect(find.byKey(const ValueKey('batchEmpty')), findsOneWidget);
        expect(find.text('Start processing'), findsOneWidget, reason: 'no count while the list is empty');
        await tap(tester, 'batchAddFiles');
        expect(
          find.text('3 files'),
          findsOneWidget,
          reason: 'non-audio files are left out',
        );
        expect(
          find.textContaining("Left out 1 files that aren't audio"),
          findsOneWidget,
        );
        expect(
          find.textContaining('LUFS'),
          findsWidgets,
          reason: 'the podcast preset summary lists its loudness target',
        );

        await tap(tester, 'batchStart');
        expect(engine.exportRequests, hasLength(3));
        expect(
          engine.exportRequests.first.denoise,
          isTrue,
          reason: 'the podcast preset turns noise reduction on',
        );
        expect(
          engine.exportRequests.first.effects.map((e) => e.kind),
          contains(FilterKind.normalizeLoudness),
        );
        expect(find.text('Finished — 3 done, 0 failed'), findsOneWidget);
        final result = tester
            .widget<Text>(find.byKey(const ValueKey('batchResult_a.wav')))
            .textSpan!
            .toPlainText();
        expect(result, contains('a-processed.wav'));
        expect(result, contains('−30.0 LUFS'));
        expect(find.byKey(const ValueKey('batchStart')), findsOneWidget);
        expect(find.text('Process all again'), findsOneWidget);
      },
    );

    testWidgets(
      'convert only sends no filters; one folder and the format are used',
      (tester) async {
        final engine = await open(tester, initial: files);
        await tap(tester, 'batchPreset');
        await tester.tap(find.text('Convert only (no filters)').last);
        await tester.pumpAndSettle();
        expect(find.text('No filters or effects'), findsOneWidget);
        expect(
          tester
              .widget<SwitchListTile>(find.byKey(const ValueKey('batchNoise')))
              .value,
          isFalse,
        );
        await tester.tap(find.text('FLAC'));
        await tester.pumpAndSettle();
        await tap(tester, 'batchWhere');
        await tester.tap(find.text('One folder'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('batchFolder')), findsOneWidget);
        Directory(p.join(tmp.path, 'out')).createSync();

        await tap(tester, 'batchStart');
        final r = engine.exportRequests.first;
        expect(r.filters, isEmpty);
        expect(r.effects, isEmpty);
        expect(r.denoise, isFalse);
        expect(r.format, ExportFormat.flac);
        expect(r.dest, p.join(tmp.path, 'out', 'a-processed.flac'));
      },
    );

    testWidgets('leaving while running asks first and stops', (tester) async {
      final engine = FakeAudioEngine()..holdExport = true;
      tester.view.physicalSize = const Size(1300, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Text('home')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => BatchScreen(engine: engine, initialFiles: files),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('batchStart')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('batchStop')), findsOneWidget);
      expect(find.textContaining('Processing 1 of 3'), findsOneWidget);

      // 처리 중에는 진행 막대가 계속 움직여 pumpAndSettle이 끝나지 않는다: 시간을 정해 넘긴다.
      await nav.currentState!.maybePop();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Stop processing?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('batchLeaveConfirm')));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(engine.exportCancelRequested, isTrue);
    });
  });

  testWidgets('the home screen opens it from its button and Ctrl+B', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final history = FileHistory(await SharedPreferences.getInstance());
    final settings = BatchSettings()..presetId = 'radio';
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: HomeScreen(
          history: history,
          engine: FakeAudioEngine(),
          onAbout: () {},
          batchSettings: settings,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('homeBatch')));
    await tester.pumpAndSettle();
    expect(find.byType(BatchScreen), findsOneWidget);
    expect(
      find.text('Radio voice'),
      findsWidgets,
      reason: 'the saved preset is used',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(BatchScreen), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(BatchScreen), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
