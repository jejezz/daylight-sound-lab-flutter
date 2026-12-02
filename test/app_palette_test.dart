import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:daylight_sound_lab/main.dart';
import 'package:daylight_sound_lab/settings/app_settings.dart';
import 'package:daylight_sound_lab/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

void main() {
  // 창 밝기 맞추기(window_manager)는 테스트에 플러그인이 없으니 받아만 둔다.
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (_) async => null);
  });

  testWidgets('the saved color scheme reaches the app theme, and changes apply at once', (tester) async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark', AppSettings.accentPaletteKey: 'teal'});
    final settings = await AppSettings.load();
    final history = FileHistory(await SharedPreferences.getInstance());
    await tester.pumpWidget(App(settings: settings, history: history, engine: FakeAudioEngine()));
    await tester.pump();

    Color primary() => Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.primary;
    expect(primary(), AccentPalette.teal.primaryFor(Brightness.dark));

    await settings.setAccentPalette(AccentPalette.rose);
    await tester.pumpAndSettle();
    expect(primary(), AccentPalette.rose.primaryFor(Brightness.dark));
  });
}
