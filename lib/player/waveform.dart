import 'package:flutter/foundation.dart';

/// 파일 전체의 파형 개요. 피크 i는 프레임 [i*framesPerPeak, (i+1)*framesPerPeak)의 최솟값·최댓값(-1..1)이다.
@immutable
class Waveform {
  const Waveform({required this.sampleRate, required this.framesPerPeak, required this.mins, required this.maxs})
      : assert(mins.length == maxs.length);

  final int sampleRate;
  final int framesPerPeak;
  final Float32List mins;
  final Float32List maxs;

  int get length => mins.length;

  bool get isEmpty => mins.isEmpty;

  /// 피크로 센 길이 (마지막 묶음은 짧을 수 있어 실제보다 최대 한 묶음 길다).
  Duration get duration => Duration(microseconds: length * framesPerPeak * 1000000 ~/ sampleRate);

  /// 가로 [count]칸에 맞춰 다시 묶는다. 칸 i는 피크 [i*N/count, (i+1)*N/count)의 최솟값·최댓값이다.
  /// 피크가 칸보다 적으면 칸마다 가장 가까운 피크 하나를 쓴다 (늘려 그리되 값은 바꾸지 않는다).
  ({Float32List mins, Float32List maxs}) columns(int count) {
    final lo = Float32List(count), hi = Float32List(count);
    if (isEmpty || count <= 0) return (mins: lo, maxs: hi);
    final n = length;
    for (var i = 0; i < count; i++) {
      final from = i * n ~/ count;
      var to = (i + 1) * n ~/ count;
      if (to <= from) to = from + 1;
      var a = mins[from], b = maxs[from];
      for (var j = from + 1; j < to; j++) {
        if (mins[j] < a) a = mins[j];
        if (maxs[j] > b) b = maxs[j];
      }
      lo[i] = a;
      hi[i] = b;
    }
    return (mins: lo, maxs: hi);
  }
}
