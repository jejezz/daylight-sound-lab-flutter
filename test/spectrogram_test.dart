import 'dart:typed_data';

import 'package:daylight_sound_lab/player/spectrogram.dart';
import 'package:flutter_test/flutter_test.dart';

Spectrogram _grid(List<int> data, {int bins = 2, int columns = 2}) => Spectrogram(
      sampleRate: 8000,
      fftSize: 2048,
      hop: 4000,
      bins: bins,
      columns: columns,
      data: Uint8List.fromList(data),
    );

void main() {
  test('nyquist and duration follow the grid', () {
    final s = _grid([0, 0, 0, 0]);
    expect(s.nyquist, 4000);
    expect(s.duration, const Duration(seconds: 1)); // 2칸 × 4000프레임 ÷ 8 kHz
  });

  test('the top level tracks the loudest region, not a single click', () {
    // 2000칸 중 하나만 255, 나머지는 200: 0.1%(=2개)를 건너뛰어 200이 위쪽 끝이 된다.
    final data = Uint8List(2000)..fillRange(0, 2000, 200);
    data[7] = 255;
    final s = Spectrogram(sampleRate: 8000, fftSize: 2048, hop: 4000, bins: 2, columns: 1000, data: data);
    expect(s.topLevel, 200);
  });

  test('a quiet file sets the top as long as it is above the minimum', () {
    // -40 dBFS 언저리 (값 170): 그대로 위쪽 끝이 된다.
    final s = _grid([170, 170, 20, 20]);
    expect(s.topLevel, 170);
  });

  test('a near-silent file does not pull the top below the minimum, so it stays dark', () {
    expect(Spectrogram.minTopLevel, 149); // -50 dBFS
    // 디더뿐인 녹음 (-103 dBFS ≈ 값 36)과 디지털 무음 (0).
    final s = _grid([36, 36, 0, 0]);
    expect(s.topLevel, Spectrogram.minTopLevel);
    final span = Spectrogram.rangeDb / -Spectrogram.floorDb * 255;
    final table = colorTable(s.topLevel - span, s.topLevel.toDouble());
    double t(int v) => (v - (s.topLevel - span)) / span;
    expect(t(0), lessThan(0.25)); // 무음은 거의 검정 (첫 구간 안)
    expect(t(36), lessThan(0.5)); // 디더는 어두운 쪽 (아래 절반)
    expect(table[36], isNot(0xfcfdbf));
  });

  test('a quiet file still reaches the brightest color', () {
    final table = colorTable(20, 60);
    expect(table[0], 0x000004); // 바닥 아래는 검정
    expect(table[20], 0x000004);
    expect(table[60], 0xfcfdbf); // 위쪽 끝은 가장 밝은 색
    expect(table[255], 0xfcfdbf);
    expect(table[40], isNot(table[20]));
  });

  testWidgets('toImage puts low frequencies at the bottom', (tester) async {
    // 1열, 3칸: 주파수 0(낮음)만 센 값.
    final s = _grid([255, 0, 0], bins: 3, columns: 1);
    final image = await tester.runAsync(s.toImage);
    expect(image!.width, 1);
    expect(image.height, 3);
    final bytes = (await tester.runAsync(() => image.toByteData()))!;
    int rgb(int y) => (bytes.getUint8(y * 4) << 16) | (bytes.getUint8(y * 4 + 1) << 8) | bytes.getUint8(y * 4 + 2);
    expect(rgb(2), 0xfcfdbf); // 맨 아래 = 낮은 주파수 = 센 값
    expect(rgb(0), 0x000004);
    image.dispose();
  });
}
