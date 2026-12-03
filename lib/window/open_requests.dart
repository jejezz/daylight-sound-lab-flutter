import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// 앱은 한 번에 하나만 뜬다 (싱글 인스턴스). 이미 떠 있을 때 다시 실행하면(파일을 넘겨서든 아니든)
/// 새 프로세스는 넘겨받은 경로를 이 창에 보내고 바로 끝나고, 이 창이 앞으로 나온다. 그 경로와 처음 실행할 때 받은
/// 경로가 이 스트림으로 온다 — 작업 탭이 받아 탭으로 연다.
///
/// 네이티브 쪽(Windows `windows/runner/single_instance.cpp`·`flutter_window.cpp`, Linux `my_application.cc`,
/// macOS `AppDelegate.swift`)은 Dart가 `ready`를 부르기 전에 온 경로를 쌓아 두었다가 그 응답으로 돌려주고, 그 뒤로는
/// `open`으로 바로 보낸다.
class OpenRequests {
  OpenRequests._();

  static const channel = MethodChannel('daylight_sound_lab/instance');

  // 한 명만 듣는다. 듣기 전에 온 것은 쌓아 두었다가 넘긴다.
  static final _controller = StreamController<List<String>>();

  /// 열어 달라고 온 경로 묶음. 한 번만 들을 수 있다.
  static Stream<List<String>> get stream => _controller.stream;

  /// 처음 실행할 때 받은 인자([args], Windows·Linux)를 넣고 네이티브와 잇는다. 네이티브 쪽이 없으면(테스트) 인자만 넘긴다.
  static Future<void> connect(List<String> args) async {
    final initial = [for (final a in args) if (!a.startsWith('-')) File(a).absolute.path];
    if (initial.isNotEmpty) _controller.add(initial);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'open') _add(call.arguments);
    });
    try {
      _add(await channel.invokeMethod<List<Object?>>('ready'));
    } on MissingPluginException {
      // 네이티브 쪽이 없다 (위젯 테스트 등).
    }
  }

  static void _add(Object? paths) {
    if (paths is! List) return;
    final list = [for (final p in paths) if (p is String && p.isNotEmpty) p];
    if (list.isNotEmpty) _controller.add(list);
  }
}
