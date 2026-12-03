import 'dart:io';

import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:daylight_sound_lab/home/home_screen.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:daylight_sound_lab/player/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

late Directory _dir;

/// 홈을 열고 [names] 파일을 만들어 기록에 넣는다 (마지막 것이 맨 위). 기록의 경로를 돌려준다.
Future<(FileHistory, List<String>)> _openHome(
  WidgetTester tester,
  FakeAudioEngine engine, {
  List<String> names = const ['a.wav', 'b.wav'],
  Future<bool> Function(String)? reveal,
}) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final history = FileHistory(await SharedPreferences.getInstance());
  final paths = [for (final n in names) (File(p.join(_dir.path, n))..writeAsStringSync('')).path];
  await history.addAll(paths);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomeScreen(
        history: history,
        engine: engine,
        onAbout: () {},
        recordingsDir: () async => _dir,
        revealFile: reveal ?? (_) async => true,
      ),
    ),
  );
  await tester.pump();
  return (history, [for (final e in history.entries) e.path]);
}

Finder _key(String prefix, String path) => find.byKey(ValueKey('${prefix}_$path'));

void main() {
  setUp(() => _dir = Directory.systemTemp.createTempSync('home_actions_test'));
  tearDown(() => _dir.deleteSync(recursive: true));

  testWidgets('play listens to one file at a time and stops on a second press', (tester) async {
    final engine = FakeAudioEngine();
    final (_, paths) = await _openHome(tester, engine);
    final [a, b] = paths;

    await tester.tap(_key('homePlay', a));
    await tester.pump();
    final first = engine.last!;
    expect(engine.opened, [a]);
    expect(first.calls, ['play']);
    expect(_key('homePlayProgress', a), findsOneWidget);

    first.position = const Duration(seconds: 37);
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      tester.widget<LinearProgressIndicator>(_key('homePlayProgress', a)).value,
      closeTo(37 / 185, 1e-3),
      reason: 'position over the 3:05 length',
    );

    // 다른 줄을 누르면 앞의 것은 닫고 그 파일을 처음부터.
    await tester.tap(_key('homePlay', b));
    await tester.pump();
    expect(first.disposed, isTrue);
    expect(engine.opened, [a, b]);
    expect(_key('homePlayProgress', a), findsNothing);
    expect(_key('homePlayProgress', b), findsOneWidget);

    await tester.tap(_key('homePlay', b));
    await tester.pump();
    expect(engine.last!.disposed, isTrue);
    expect(_key('homePlayProgress', b), findsNothing);
  });

  testWidgets('playing ends by itself at the end; opening the file stops it', (tester) async {
    final engine = FakeAudioEngine();
    final (_, paths) = await _openHome(tester, engine);
    await tester.tap(_key('homePlay', paths.first));
    await tester.pump();
    final listening = engine.last!..finished = true;
    await tester.pump(const Duration(milliseconds: 120));
    expect(listening.disposed, isTrue);
    expect(_key('homePlayProgress', paths.first), findsNothing);

    await tester.tap(_key('homePlay', paths.first));
    await tester.pump();
    final again = engine.last!;
    await tester.tap(find.text(p.basename(paths.first)));
    await tester.pumpAndSettle();
    expect(again.disposed, isTrue);
    expect(find.byType(PlayerScreen), findsOneWidget);
  });

  testWidgets('a missing file cannot be played; removing a playing row stops it', (tester) async {
    final engine = FakeAudioEngine();
    final (history, paths) = await _openHome(tester, engine);
    final [a, b] = paths;
    File(b).deleteSync();
    await tester.tap(_key('homePlay', a));
    await tester.pump();
    final listening = engine.last!;
    // 재생이 시작되며 줄을 다시 그렸다: 지운 파일은 재생 단추가 꺼진다.
    expect(tester.widget<IconButton>(_key('homePlay', b)).onPressed, isNull);

    await tester.tap(_key('homeRemove', a));
    await tester.pump();
    expect(listening.disposed, isTrue);
    expect(history.entries.map((e) => e.path), [b]);
  });

  testWidgets('show in folder hands the path to the file manager', (tester) async {
    final asked = <String>[];
    var found = true;
    final (_, paths) = await _openHome(
      tester,
      FakeAudioEngine(),
      reveal: (path) async {
        asked.add(path);
        return found;
      },
    );
    await tester.tap(_key('homeReveal', paths.last));
    await tester.pump();
    expect(asked, [paths.last]);
    expect(find.byType(SnackBar), findsNothing);

    found = false;
    await tester.tap(_key('homeReveal', paths.first));
    await tester.pump();
    expect(find.text('The folder is gone too'), findsOneWidget);
  });
}
