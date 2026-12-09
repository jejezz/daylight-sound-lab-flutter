import 'package:daylight_sound_lab/help/shortcuts_dialog.dart';
import 'package:daylight_sound_lab/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Locale locale, {bool mac = false}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: ShortcutsDialog(mac: mac)),
    );

void main() {
  testWidgets('lists the groups and keys (ko, Windows)', (tester) async {
    await tester.pumpWidget(_host(const Locale('ko')));
    expect(find.text('단축키'), findsOneWidget);
    expect(find.text('재생 / 일시정지'), findsOneWidget);
    expect(find.text('Space'), findsOneWidget);
    expect(find.text('Ctrl'), findsWidgets);
    expect(find.text('⌘'), findsNothing);
  });

  testWidgets('uses ⌘ on macOS (en)', (tester) async {
    await tester.pumpWidget(_host(const Locale('en'), mac: true));
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    expect(find.text('⌘'), findsWidgets);
  });
}
