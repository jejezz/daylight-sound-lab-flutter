import 'package:daylight_sound_lab/player/timeline.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const src = TimelineSegment.source;
  const silence = TimelineSegment.silence;

  test('cut joins the rest and keeps the open end', () {
    final t = Timeline.whole.cut(1000, 3000);
    expect(t.segments, [src(0, 1000), src(3000, null)]);
    expect(t.edits, 1);
  });

  test('positions after an earlier cut map back to the original', () {
    // 0..1000 + 3000.. 에서 지금 시간 1500..2000은 원본 3500..4000이다.
    final t = Timeline.whole.cut(1000, 3000).cut(1500, 2000);
    expect(t.segments, [src(0, 1000), src(3000, 3500), src(4000, null)]);
    expect(t.edits, 2);
  });

  test('cutting across a seam takes from both sides', () {
    final t = Timeline.whole.cut(1000, 3000).cut(500, 1500);
    expect(t.segments, [src(0, 500), src(3500, null)]);
  });

  test('keep leaves only the range and closes the open end', () {
    expect(Timeline.whole.keep(200, 700).segments, [src(200, 700)]);
    expect(Timeline.whole.cut(1000, 3000).keep(900, 1100).segments, [src(900, 1000), src(3000, 3100)]);
  });

  test('silence keeps the length; insert adds to it; neighbouring silences merge', () {
    final t = Timeline.whole.silence(100, 300);
    expect(t.segments, [src(0, 100), silence(200), src(300, null)]);
    final u = t.insertSilence(300, 50);
    expect(u.segments, [src(0, 100), silence(250), src(300, null)]);
    expect(Timeline.whole.insertSilence(0, 10).segments, [silence(10), src(0, null)]);
  });

  test('re-joining a cut restores a contiguous segment', () {
    // 0..1000 + 무음 + 1000.. 에서 무음을 잘라 내면 원본 그대로 이어진다.
    final t = Timeline.whole.insertSilence(1000, 500).cut(1000, 1500);
    expect(t.segments, [src(0, null)]);
  });

  test('an edit that leaves nothing is refused', () {
    expect(() => Timeline.whole.keep(100, 700).cut(0, 600), throwsStateError);
  });

  test('longest source piece in a range', () {
    final t = Timeline.whole.cut(1000, 3000);
    expect(t.longestSourceIn(800, 1500), (start: 3000, end: 3500));
    expect(Timeline.whole.silence(0, 100).longestSourceIn(0, 100), isNull);
  });

  test('json round trip and broken input', () {
    final t = Timeline.whole.cut(1000, 3000).insertSilence(10, 5);
    final back = Timeline.fromJson(t.toJson())!;
    expect(back, t);
    expect(back.edits, 2);
    expect(Timeline.fromJson('nope'), isNull);
    expect(Timeline.fromJson('{"segments":[{"s":0},{"z":3}]}'), isNull);
    expect(Timeline.fromJson(null), isNull);
  });

  test('cutAll removes several ranges as one edit', () {
    final t = Timeline.whole.cut(100, 200).cutAll([(500, 600), (0, 50)]);
    // 지금 시간 500..600은 원본 600..700이다 (앞의 100..200을 이미 잘랐다).
    expect(t.segments, [src(50, 100), src(200, 600), src(700, null)]);
    expect(t.edits, 2);
  });

  test('closedAt closes the open end so cutting to the end leaves nothing behind', () {
    final t = Timeline.whole.cut(100, 200).closedAt(1000);
    expect(t.segments, [src(0, 100), src(200, 1100)]);
    expect(t.cutAll([(900, 1000)]).segments, [src(0, 100), src(200, 1000)]);
    expect(Timeline.whole.keep(0, 10).closedAt(5), Timeline.whole.keep(0, 10), reason: 'already closed');
  });

  test('trim cuts keep a little padding and refuse an all-silent file', () {
    expect(trimSilenceCuts([(0, 1000), (5000, 6000), (9000, 10000)], 10000, pad: 100), [(0, 900), (9100, 10000)]);
    expect(trimSilenceCuts([(3000, 4000)], 10000, pad: 100), isEmpty, reason: 'nothing at the ends');
    expect(trimSilenceCuts([(0, 50)], 10000, pad: 100), isEmpty, reason: 'shorter than the padding');
    expect(trimSilenceCuts([(0, 10000)], 10000, pad: 100), isNull);
  });

  test('shorten keeps half of the kept length on each side', () {
    expect(shortenSilenceCuts([(0, 500), (1000, 4000)], longer: 1000, keep: 400), [(1200, 3800)]);
  });
}
