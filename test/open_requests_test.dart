import 'dart:io';

import 'package:daylight_sound_lab/window/open_requests.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('first-launch arguments and paths held by the native side come through, then later ones as they arrive', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(OpenRequests.channel, (call) async {
      expect(call.method, 'ready');
      return ['/music/held.wav'];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(OpenRequests.channel, null));

    final got = <List<String>>[];
    final sub = OpenRequests.stream.listen(got.add);
    addTearDown(sub.cancel);
    await OpenRequests.connect(['--flag', 'take.wav']);
    await pumpEventQueue();
    expect(got, [
      [File('take.wav').absolute.path],
      ['/music/held.wav'],
    ]);

    // 그 뒤로 다시 실행하면 네이티브가 "open"으로 보낸다.
    await messenger.handlePlatformMessage(
      OpenRequests.channel.name,
      OpenRequests.channel.codec.encodeMethodCall(const MethodCall('open', ['/music/later.wav'])),
      (_) {},
    );
    await pumpEventQueue();
    expect(got.last, ['/music/later.wav']);
  });
}
