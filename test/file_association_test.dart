import 'dart:io';

import 'package:daylight_sound_lab/home/file_history.dart';
import 'package:flutter_test/flutter_test.dart';

/// 파일 연결 목록은 앱이 여는 형식(kAudioExtensions)과 같아야 한다 — 열지 못하는 파일을 "연결 프로그램"에 내놓지 않게.
void main() {
  test('the Windows installer offers "Open with" for exactly the formats the app reads', () {
    final iss = File('installer/windows/app.iss').readAsStringSync();
    Set<String> extsIn(RegExp re) => {for (final m in re.allMatches(iss)) m.group(1)!};
    final supported = extsIn(RegExp(r'SupportedTypes"; ValueType: string; ValueName: "\.(\w+)"'));
    // "Software\Classes\.wav\OpenWithProgids" — 백슬래시 이스케이프를 피해 문자열로 자른다.
    const head = 'Subkey: "Software' r'\Classes\.';
    const tail = r'\OpenWithProgids"';
    final openWith = {
      for (final line in iss.split('\n'))
        if (line.contains(head) && line.contains(tail)) line.substring(line.indexOf(head) + head.length, line.indexOf(tail)),
    };
    expect(supported, kAudioExtensions);
    expect(openWith, kAudioExtensions);
    expect(iss, contains('ChangesAssociations=yes'));
    expect(iss, isNot(contains(r'\.wav"; ValueType: string; ValueName: ""')), reason: 'never sets the default app for a type');
  });

  test('macOS declares every format as an alternate handler', () {
    final plist = File('macos/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<key>CFBundleDocumentTypes</key>'));
    expect(plist, contains('<string>Alternate</string>'));
    for (final uti in ['com.microsoft.waveform-audio', 'public.mp3', 'org.xiph.flac', 'org.xiph.ogg-audio', 'com.apple.m4a-audio',
        'public.aac-audio', 'public.aiff-audio', 'com.apple.coreaudio-format']) {
      expect(plist, contains('<string>$uti</string>'));
    }
  });
}
