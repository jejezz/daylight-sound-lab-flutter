import 'package:flutter/foundation.dart';

import 'loudness_info.dart';

/// 왼쪽·오른쪽 채널 따로의 최솟값·최댓값 (L/R 따로 보기). 같은 칸 수의 배열 네 개다.
@immutable
class ChannelPeaks {
  const ChannelPeaks({required this.leftMins, required this.leftMaxs, required this.rightMins, required this.rightMaxs})
      : assert(leftMins.length == leftMaxs.length && leftMins.length == rightMins.length && leftMins.length == rightMaxs.length);

  final Float32List leftMins, leftMaxs, rightMins, rightMaxs;

  /// 엔진이 준 배열에서 만든다. 비어 있으면(모노) null.
  static ChannelPeaks? maybe(Float32List leftMins, Float32List leftMaxs, Float32List rightMins, Float32List rightMaxs, int length) {
    if (length == 0 || leftMins.length != length || leftMaxs.length != length || rightMins.length != length || rightMaxs.length != length) {
      return null;
    }
    return ChannelPeaks(leftMins: leftMins, leftMaxs: leftMaxs, rightMins: rightMins, rightMaxs: rightMaxs);
  }
}

/// 파일 전체의 파형 개요. 피크 i는 프레임 [i*framesPerPeak, (i+1)*framesPerPeak)의 최솟값·최댓값(-1..1)이다.
@immutable
class Waveform {
  const Waveform({
    required this.sampleRate,
    required this.framesPerPeak,
    required this.mins,
    required this.maxs,
    this.channels,
    this.floorDb,
    this.medianDb,
    this.loudness,
  }) : assert(mins.length == maxs.length);

  final int sampleRate;
  final int framesPerPeak;
  final Float32List mins;
  final Float32List maxs;

  /// 채널별 피크 (스테레오 이상일 때만, 모노는 null). 길이는 [mins]와 같다.
  final ChannelPeaks? channels;

  bool get isStereo => channels != null;

  /// 같은 읽기에서 잰 음량 분포 (10 ms 블록 RMS, dBFS): 하위 10%(바닥 잡음쯤)와 가운데 값(보통 크기). 디지털 무음뿐이면 null.
  /// 무음 정리 창이 권장 문턱을 보이는 데 쓴다.
  final double? floorDb, medianDb;

  /// 같은 읽기에서 잰 음량 정보 (재생 화면의 음량 줄; 모르면 null).
  final LoudnessStats? loudness;

  int get length => mins.length;

  bool get isEmpty => mins.isEmpty;

  /// 피크로 센 길이 (마지막 묶음은 짧을 수 있어 실제보다 최대 한 묶음 길다).
  Duration get duration => Duration(microseconds: length * framesPerPeak * 1000000 ~/ sampleRate);

  /// 가로 [count]칸에 맞춰 다시 묶는다. 칸 i는 피크 [i*N/count, (i+1)*N/count)의 최솟값·최댓값이다.
  /// 피크가 칸보다 적으면 칸마다 가장 가까운 피크 하나를 쓴다 (늘려 그리되 값은 바꾸지 않는다).
  ({Float32List mins, Float32List maxs}) columns(int count) => groupPeaks(mins, maxs, count, 0, 1);
}

/// 확대해서 볼 때 그 구간만 더 촘촘하게 다시 잰 파형. 칸 i는 [startSec + i*spanSec/length, …)의 프레임들이다.
@immutable
class WaveformDetail {
  const WaveformDetail({
    required this.sampleRate,
    required this.startSec,
    required this.spanSec,
    required this.mins,
    required this.maxs,
    this.channels,
  }) : assert(mins.length == maxs.length);

  final int sampleRate;
  final double startSec;
  final double spanSec;
  final Float32List mins;
  final Float32List maxs;

  /// 채널별 (스테레오 이상일 때만, 모노는 null). 길이는 [mins]와 같다.
  final ChannelPeaks? channels;

  int get length => mins.length;

  double get endSec => startSec + spanSec;

  /// 칸 하나가 담는 프레임 수 (1보다 작을 수는 없다: 프레임마다 한 칸이 끝이다).
  double get framesPerColumn => length == 0 ? double.infinity : spanSec * sampleRate / length;

  /// [fromSec]..[toSec]가 이 구간 안에 있다 (반올림 오차 한 칸쯤은 눈감는다).
  bool covers(double fromSec, double toSec) {
    final slack = length == 0 ? 0.0 : spanSec / length;
    return fromSec >= startSec - slack && toSec <= endSec + slack;
  }
}

/// [mins]/[maxs] 배열(전체 0..1) 가운데 [from]..[to] 비율 구간을 가로 [count]칸으로 묶는다.
/// 한 칸이 배열 칸 하나보다 좁으면 가장 가까운 칸 하나를 쓴다.
({Float32List mins, Float32List maxs}) groupPeaks(Float32List mins, Float32List maxs, int count, double from, double to) {
  final lo = Float32List(count), hi = Float32List(count);
  final n = mins.length;
  if (n == 0 || count <= 0 || to <= from) return (mins: lo, maxs: hi);
  final per = (to - from) * n / count; // 칸 하나가 덮는 배열 칸 수
  final base = from * n;
  for (var i = 0; i < count; i++) {
    var a = (base + i * per).floor().clamp(0, n - 1);
    var b = (base + (i + 1) * per).floor().clamp(0, n);
    if (b <= a) b = a + 1;
    var x = mins[a], y = maxs[a];
    for (var j = a + 1; j < b; j++) {
      if (mins[j] < x) x = mins[j];
      if (maxs[j] > y) y = maxs[j];
    }
    lo[i] = x;
    hi[i] = y;
  }
  return (mins: lo, maxs: hi);
}
