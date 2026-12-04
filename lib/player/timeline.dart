import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 구간 목록의 한 구간: 원본의 [start]부터 [end] 앞까지(프레임, [end]가 null이면 파일 끝까지 — 맨 뒤 구간만),
/// 또는 무음 [length]프레임.
@immutable
class TimelineSegment {
  const TimelineSegment.source(this.start, this.end) : silence = false;
  const TimelineSegment.silence(int frames) : start = 0, end = frames, silence = true;

  final int start;
  final int? end;
  final bool silence;

  /// 프레임 수 (끝을 모르는 원본 구간은 null).
  int? get length => silence ? end : (end == null ? null : end! - start);

  @override
  bool operator ==(Object other) => other is TimelineSegment && other.start == start && other.end == end && other.silence == silence;

  @override
  int get hashCode => Object.hash(start, end, silence);

  @override
  String toString() => silence ? 'silence($end)' : 'source($start, $end)';
}

/// 구간 편집: 원본의 어느 프레임을 어떤 순서로 쓰고 어디에 무음을 넣을지 적은 목록 (프레임은 원본 샘플레이트 기준).
///
/// 변경본은 늘 "원본 + 구간 목록 + 필터 설정"이다. 편집은 지금 칸의 시간(잘라 붙인 뒤의 위치)으로 고르고,
/// 여기서 원본 프레임으로 바꿔 새 목록을 만든다 — 그래서 몇 번을 잘라도 엔진은 원본에서 한 번에 읽는다.
/// 끝을 모르는 구간(파일 끝까지)은 맨 뒤에만 있고, 길이를 몰라도 그 안의 위치는 시작에서 센다.
@immutable
class Timeline {
  const Timeline(this.segments, {this.edits = 0});

  /// 편집하지 않은 원본 그대로.
  static const whole = Timeline([TimelineSegment.source(0, null)]);

  final List<TimelineSegment> segments;

  /// 지금까지 한 편집 수 (기록 설명용).
  final int edits;

  bool get isWhole => segments.length == 1 && segments.first == const TimelineSegment.source(0, null);

  /// [a]..[b] 프레임(지금 시간)을 잘라 내고 나머지를 이어 붙인다.
  Timeline cut(int a, int b) => _make([..._slice(0, a), ..._slice(b, null)]);

  /// [a]..[b]만 남긴다.
  Timeline keep(int a, int b) => _make(_slice(a, b));

  /// [a]..[b]를 같은 길이의 무음으로 바꾼다.
  Timeline silence(int a, int b) => _make([..._slice(0, a), TimelineSegment.silence(b - a), ..._slice(b, null)]);

  /// [at]에 무음 [frames]프레임을 끼워 넣는다.
  Timeline insertSilence(int at, int frames) => _make([..._slice(0, at), TimelineSegment.silence(frames), ..._slice(at, null)]);

  /// 여러 구간([cuts], 지금 시간 [start, end))을 한 번의 편집으로 잘라 낸다 (무음 정리). 겹치지 않아야 한다.
  Timeline cutAll(List<(int, int)> cuts) {
    final sorted = [...cuts]..sort((a, b) => a.$1.compareTo(b.$1));
    var parts = <TimelineSegment>[];
    var at = 0;
    for (final (a, b) in sorted) {
      parts = [...parts, ..._slice(at, a)];
      at = b;
    }
    return _make([...parts, ..._slice(at, null)]);
  }

  /// 끝을 모르는 맨 뒤 구간을 닫아 전체 길이가 [total]프레임이 되게 한다 (무음 찾기로 실제 길이를 안 뒤에;
  /// 끝까지 자르는 편집이 빈 구간을 남기지 않게). 편집 수는 그대로다.
  Timeline closedAt(int total) {
    final last = segments.last;
    if (last.silence || last.end != null) return this;
    final before = segments.take(segments.length - 1).fold(0, (a, s) => a + s.length!);
    final end = last.start + (total - before);
    if (end <= last.start) return this;
    return Timeline(List.unmodifiable([...segments.take(segments.length - 1), TimelineSegment.source(last.start, end)]), edits: edits);
  }

  /// 지금 시간 [a]..[b] 안에서 가장 긴 원본 조각 (원본 프레임 [start, end)). 무음뿐이면 null. 노이즈 기준을 원본에서 재려고 쓴다.
  ({int start, int end})? longestSourceIn(int a, int b) {
    ({int start, int end})? best;
    for (final s in _slice(a, b)) {
      if (s.silence) continue;
      final end = s.end ?? s.start + (b - a);
      if (best == null || end - s.start > best.end - best.start) best = (start: s.start, end: end);
    }
    return best;
  }

  Timeline _make(List<TimelineSegment> parts) {
    final out = <TimelineSegment>[];
    for (final s in parts) {
      if ((s.length ?? 1) <= 0) continue;
      final last = out.isEmpty ? null : out.last;
      if (last != null && !last.silence && !s.silence && last.end == s.start) {
        out[out.length - 1] = TimelineSegment.source(last.start, s.end);
      } else if (last != null && last.silence && s.silence) {
        out[out.length - 1] = TimelineSegment.silence(last.end! + s.end!);
      } else {
        out.add(s);
      }
    }
    if (out.isEmpty) throw StateError('the edit leaves nothing');
    return Timeline(List.unmodifiable(out), edits: edits + 1);
  }

  /// 지금 시간 [a]..[b](null이면 끝까지)에 해당하는 구간들.
  List<TimelineSegment> _slice(int a, int? b) {
    final out = <TimelineSegment>[];
    var t = 0;
    for (final s in segments) {
      final len = s.length; // null = 끝까지
      final segEnd = len == null ? null : t + len;
      final from = a > t ? a - t : 0;
      final int? to = b == null ? null : b - t;
      if (to != null && to <= 0) break;
      if (segEnd == null || a < segEnd) {
        final int? cap = to == null ? len : (len == null ? to : (to < len ? to : len));
        if (cap == null || cap > from) {
          out.add(
            s.silence ? TimelineSegment.silence(cap! - from) : TimelineSegment.source(s.start + from, cap == null ? null : s.start + cap),
          );
        }
      }
      if (segEnd == null) break;
      t = segEnd;
    }
    return out;
  }

  String toJson() => jsonEncode({
    'edits': edits,
    'segments': [
      for (final s in segments) s.silence ? {'z': s.end} : {'s': s.start, 'e': s.end},
    ],
  });

  /// [toJson]의 반대. 읽지 못하면 null.
  static Timeline? fromJson(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['segments'] is! List) return null;
      final segments = <TimelineSegment>[];
      for (final s in j['segments'] as List) {
        if (s is! Map) return null;
        final z = s['z'], start = s['s'], end = s['e'];
        if (z is int && z > 0) {
          segments.add(TimelineSegment.silence(z));
        } else if (start is int && (end == null || (end is int && end > start))) {
          segments.add(TimelineSegment.source(start, end as int?));
        } else {
          return null;
        }
      }
      if (segments.isEmpty || segments.take(segments.length - 1).any((s) => !s.silence && s.end == null)) return null;
      return Timeline(List.unmodifiable(segments), edits: j['edits'] is int ? j['edits'] as int : 0);
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is Timeline && listEquals(other.segments, segments);

  @override
  int get hashCode => Object.hashAll(segments);
}

/// 앞뒤 무음 자르기: 맨 앞·맨 뒤에 붙은 무음([silences], 무음 구간 [start, end) 프레임)을 자르되 소리 쪽에 [pad]프레임을 남긴다.
/// 파일 전체가 무음이면 null (남는 소리가 없다).
List<(int, int)>? trimSilenceCuts(List<(int, int)> silences, int total, {required int pad}) {
  if (silences.isEmpty) return const [];
  final first = silences.first, last = silences.last;
  if (first.$1 <= 0 && last.$2 >= total && silences.length == 1) return null;
  return [
    if (first.$1 <= 0 && first.$2 - pad > 0) (0, first.$2 - pad),
    if (last.$2 >= total && last.$1 + pad < total) (last.$1 + pad, total),
  ];
}

/// 긴 무음 줄이기: [longer]프레임보다 긴 무음을 [keep]프레임으로 줄인다 (가운데를 잘라 내 앞뒤 반씩 남긴다).
List<(int, int)> shortenSilenceCuts(List<(int, int)> silences, {required int longer, required int keep}) => [
  for (final (a, b) in silences)
    if (b - a > longer && b - a > keep) (a + keep ~/ 2, b - (keep - keep ~/ 2)),
];
