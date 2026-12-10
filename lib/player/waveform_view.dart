import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'audio_engine.dart';
import 'axis_ticks.dart';
import 'selection.dart';
import 'view_range.dart';
import 'waveform.dart';
import 'zoom_surface.dart';

/// 확대한 구간의 파형을 엔진에 다시 잰다. [startSec]부터 [spanSec]초를 [columns]칸으로.
typedef WaveformDetailLoader = Future<WaveformDetail> Function(double startSec, double spanSec, int columns);

/// 파형을 그리고 재생 위치를 세로선으로 보인다. 눌러서 그 위치로 가고, 끌면 손을 뗄 때 한 번 간다.
/// [view]로 확대·이동한다 (배율 1.0이 전체). 피크보다 가까이 보면 [loadDetail]로 그 구간만 다시 재서
/// 프레임 하나하나까지 그린다. [fraction]은 0..1 (파일 길이에서의 위치), [onSeek]에는 파일 전체 기준 비율을 준다.
class WaveformView extends StatefulWidget {
  const WaveformView({
    super.key,
    required this.waveform,
    required this.view,
    required this.fraction,
    required this.onSeek,
    this.onScrub,
    this.loadDetail,
    this.height,
    this.semanticLabel,
    this.hint,
    this.selection,
    this.onSelectionDone,
    this.cutMarks,
    this.clipMarks,
    this.split = false,
  });

  /// L/R 따로 보기 (스테레오 파형일 때만 뜻이 있다): 위 절반 왼쪽, 아래 절반 오른쪽.
  final bool split;

  /// 마우스를 올렸을 때 구석에 뜨는 조작 안내.
  final String? hint;

  /// Shift+끌기로 고르는 구간 (null이면 선택 없음).
  final SelectionRange? selection;

  /// 구간을 고르거나 끝을 끌다가 손을 뗐다 ([ZoomSurface.onSelectionDone]).
  final VoidCallback? onSelectionDone;

  /// 아직 자르지 않은 자를 곳들 ([ZoomSurface.cutMarks]).
  final List<(double, double)>? cutMarks;

  /// 클립 위치들 ([ZoomSurface.clipMarks]).
  final List<double>? clipMarks;
  final Waveform waveform;
  final ViewRange view;
  final double fraction;
  final ValueChanged<double> onSeek;

  /// 끄는 동안 값이 바뀔 때마다 (위치 표시를 따라가게 하려고). 놓으면 [onSeek]가 불린다.
  final ValueChanged<double>? onScrub;
  final WaveformDetailLoader? loadDetail;

  /// null이면 주어진 높이를 다 쓴다.
  final double? height;
  final String? semanticLabel;

  @override
  State<WaveformView> createState() => _WaveformViewState();
}

class _WaveformViewState extends State<WaveformView> {
  WaveformDetail? _detail;
  Timer? _debounce;
  int _token = 0;
  double _width = 0;

  @override
  void initState() {
    super.initState();
    widget.view.addListener(_schedule);
  }

  @override
  void didUpdateWidget(WaveformView old) {
    super.didUpdateWidget(old);
    if (!identical(old.view, widget.view)) {
      old.view.removeListener(_schedule);
      widget.view.addListener(_schedule);
      _detail = null;
    }
    if (!identical(old.waveform, widget.waveform)) _detail = null;
  }

  @override
  void dispose() {
    widget.view.removeListener(_schedule);
    _debounce?.cancel();
    super.dispose();
  }

  /// 확대·이동이 멈추면 (손을 뗀 뒤 잠깐) 보이는 구간을 다시 잰다.
  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _fetch);
  }

  Future<void> _fetch() async {
    final load = widget.loadDetail;
    if (!mounted || load == null || _width <= 0) return;
    final v = widget.view, wf = widget.waveform;
    final dur = v.durationSec;
    final framesPerPixel = v.span * v.totalFrames / _width;
    if (framesPerPixel >= wf.framesPerPeak) {
      // 피크로 충분하다: 가까이 본 구간의 격자는 놓는다.
      _token++;
      if (_detail != null) setState(() => _detail = null);
      return;
    }
    final vs = v.start * dur, ve = v.end * dur;
    final d = _detail;
    if (d != null && d.covers(vs, ve) && (d.framesPerColumn <= framesPerPixel * 1.1 || d.framesPerColumn <= 1.0001)) return;
    // 보이는 구간 앞뒤로 반 화면씩 더 재서, 조금 밀어도 다시 재지 않는다.
    final margin = (ve - vs) / 2;
    final from = (vs - margin).clamp(0.0, dur), to = (ve + margin).clamp(0.0, dur);
    final columns = ((to - from) / (ve - vs) * _width).ceil().clamp(1, 8192);
    final token = ++_token;
    try {
      final r = await load(from, to - from, columns);
      if (mounted && token == _token) setState(() => _detail = r);
    } on AudioOpenException {
      // 피크로 계속 그린다.
    }
  }

  String _readout(double f) {
    final v = widget.view;
    final span = v.span * v.durationSec;
    return formatTick(f * v.durationSec, timeStep(span, 8) / 20);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final view = widget.view;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ZoomSurface(
        view: view,
        fraction: widget.fraction,
        onSeek: widget.onSeek,
        onScrub: widget.onScrub,
        amplitude: true,
        semanticLabel: widget.semanticLabel,
        readout: (f, _) => _readout(f),
        hint: widget.hint,
        selection: widget.selection,
        onSelectionDone: widget.onSelectionDone,
        cutMarks: widget.cutMarks,
        clipMarks: widget.clipMarks,
        builder: (context, size, play) {
          if ((size.width - _width).abs() > 0.5) {
            _width = size.width;
            WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
          }
          return CustomPaint(
            size: Size(size.width, size.height),
            painter: _WaveformPainter(
              waveform: widget.waveform,
              detail: _detail,
              durationSec: view.durationSec,
              start: view.start,
              span: view.span,
              amp: view.ampZoom,
              split: widget.split,
              fraction: play,
              played: scheme.primary,
              rest: scheme.onSurfaceVariant.withValues(alpha: 0.45),
              playhead: scheme.onSurface,
              baseline: scheme.outlineVariant,
            ),
          );
        },
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.waveform,
    required this.detail,
    required this.durationSec,
    required this.start,
    required this.span,
    required this.amp,
    required this.split,
    required this.fraction,
    required this.played,
    required this.rest,
    required this.playhead,
    required this.baseline,
  });

  final Waveform waveform;
  final WaveformDetail? detail;
  final double durationSec;

  /// 보이는 시간 구간 (파일 전체를 0..1로 본 시작과 폭).
  final double start, span;

  /// 세로 배율: 값에 곱해 그리고 화면 밖은 가장자리에서 자른다.
  final double amp;

  /// L/R 따로 보기: 위 절반 왼쪽, 아래 절반 오른쪽 (채널 값이 없으면 합친 파형으로 그린다).
  final bool split;
  final double fraction;
  final Color played, rest, playhead, baseline;

  // 재생 위치만 바뀔 때(같은 구간·폭) 열 계산을 반복하지 않는다. 칸(0 합침, 1 왼쪽, 2 오른쪽)마다 하나씩.
  static final List<_Grouped?> _cache = <_Grouped?>[null, null, null];

  static _Grouped _group(int slot, Object source, Float32List mins, Float32List maxs, int count, double from, double to) {
    final c = _cache[slot];
    if (c != null && identical(c.source, source) && c.count == count && c.from == from && c.to == to) return c;
    final r = groupPeaks(mins, maxs, count, from, to);
    final g = _Grouped(source, count, from, to, r.mins, r.maxs);
    _cache[slot] = g;
    return g;
  }

  /// [slot] 채널의 최솟값·최댓값 배열. 0은 두 채널을 합친 것.
  static Float32List _minsOf(int slot, Float32List mins, ChannelPeaks? ch) {
    if (ch == null) return mins;
    if (slot == 1) return ch.leftMins;
    if (slot == 2) return ch.rightMins;
    return mins;
  }

  static Float32List _maxsOf(int slot, Float32List maxs, ChannelPeaks? ch) {
    if (ch == null) return maxs;
    if (slot == 1) return ch.leftMaxs;
    if (slot == 2) return ch.rightMaxs;
    return maxs;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cols = size.width.floor();
    if (cols <= 0 || size.height <= 0) return;

    final end = start + span;
    final d = detail;
    final useDetail = d != null && d.covers(start * durationSec, end * durationSec);
    final lanes = split && (useDetail ? d.channels != null : waveform.channels != null);
    final playX = (fraction - start) / span * size.width;
    final playedPaint = Paint()..color = played..strokeWidth = 1;
    final restPaint = Paint()..color = rest..strokeWidth = 1;
    final linePaint = Paint()..color = baseline..strokeWidth = 1;

    final half = size.height / 2;
    final dd = useDetail ? d : null;
    if (lanes) {
      _paintLane(canvas, Rect.fromLTWH(0, 0, size.width, half), 1, dd, cols, start, end, playedPaint, restPaint, linePaint, playX);
      _paintLane(canvas, Rect.fromLTWH(0, half, size.width, half), 2, dd, cols, start, end, playedPaint, restPaint, linePaint, playX);
      canvas.drawLine(Offset(0, half), Offset(size.width, half), Paint()..color = baseline..strokeWidth = 1.5);
      _paintLabel(canvas, 'L', Offset(4, 2));
      _paintLabel(canvas, 'R', Offset(4, half + 2));
    } else {
      _paintLane(canvas, Rect.fromLTWH(0, 0, size.width, size.height), 0, dd, cols, start, end, playedPaint, restPaint, linePaint, playX);
    }

    if (playX >= 0 && playX <= size.width) {
      final px = playX.clamp(1.0, size.width - 1);
      canvas.drawLine(Offset(px, 0), Offset(px, size.height), Paint()..color = playhead..strokeWidth = 2);
    }
  }

  /// 칸 하나([rect])를 그린다. [slot] 0은 합친 파형, 1은 왼쪽, 2는 오른쪽. [d]가 있으면 확대해서 다시 잰 값을 쓴다.
  void _paintLane(Canvas canvas, Rect rect, int slot, WaveformDetail? d, int cols, double from0, double to0, Paint playedPaint, Paint restPaint, Paint linePaint, double playX) {
    canvas.drawLine(Offset(0, rect.center.dy), Offset(rect.width, rect.center.dy), linePaint);
    if (d != null) {
      final mins = _minsOf(slot, d.mins, d.channels);
      final maxs = _maxsOf(slot, d.maxs, d.channels);
      final from = (from0 * durationSec - d.startSec) / d.spanSec;
      final to = (to0 * durationSec - d.startSec) / d.spanSec;
      final inView = (to - from) * d.length;
      if (inView * 2 <= cols) {
        _paintSamples(canvas, rect, d, mins, maxs, playedPaint, restPaint, playX);
      } else {
        final g = _group(slot, mins, mins, maxs, cols, from, to);
        _paintColumns(canvas, rect, g.mins, g.maxs, playedPaint, restPaint, playX);
      }
    } else {
      final mins = _minsOf(slot, waveform.mins, waveform.channels);
      final maxs = _maxsOf(slot, waveform.maxs, waveform.channels);
      final g = _group(slot, mins, mins, maxs, cols, from0, to0);
      _paintColumns(canvas, rect, g.mins, g.maxs, playedPaint, restPaint, playX);
    }
  }

  void _paintLabel(Canvas canvas, String text, Offset at) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: rest, fontSize: 11, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  void _paintColumns(Canvas canvas, Rect rect, Float32List cmins, Float32List cmaxs, Paint playedPaint, Paint restPaint, double playX) {
    final mid = rect.center.dy, h = rect.height / 2;
    for (var x = 0; x < cmins.length; x++) {
      var top = mid - (cmaxs[x] * amp).clamp(-1.0, 1.0) * h;
      var bottom = mid - (cmins[x] * amp).clamp(-1.0, 1.0) * h;
      // 무음도 가는 선으로 보이게 한다 (최소 1px).
      if (bottom - top < 1) {
        top = mid - 0.5;
        bottom = mid + 0.5;
      }
      canvas.drawLine(Offset(x + 0.5, top), Offset(x + 0.5, bottom), x < playX ? playedPaint : restPaint);
    }
  }

  /// 칸이 화소보다 드문 끝까지 확대한 모습: 프레임들을 선으로 잇고, 넉넉하면 점을 찍는다.
  void _paintSamples(Canvas canvas, Rect rect, WaveformDetail d, Float32List mins, Float32List maxs, Paint playedPaint, Paint restPaint, double playX) {
    final mid = rect.center.dy, h = rect.height / 2, width = rect.width;
    final n = d.length;
    final perColumnPx = width / (span * durationSec / d.spanSec * n);
    final first = ((start * durationSec - d.startSec) / d.spanSec * n).floor() - 1;
    final last = ((start + span) * durationSec - d.startSec) / d.spanSec * n;
    double xOf(int j) => ((d.startSec + (j + 0.5) / n * d.spanSec) / durationSec - start) / span * width;
    double yOf(double v) => mid - (v * amp).clamp(-1.0, 1.0) * h;
    final hiPath = Path(), loPath = Path();
    var started = false;
    for (var j = first.clamp(0, n - 1); j <= last.ceil() + 1 && j < n; j++) {
      final x = xOf(j);
      final yHi = yOf(maxs[j]), yLo = yOf(mins[j]);
      if (!started) {
        hiPath.moveTo(x, yHi);
        loPath.moveTo(x, yLo);
        started = true;
      } else {
        hiPath.lineTo(x, yHi);
        loPath.lineTo(x, yLo);
      }
    }
    for (final path in [hiPath, loPath]) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, rect.top, playX.clamp(0.0, width), rect.height));
      canvas.drawPath(path, Paint()..color = played..style = PaintingStyle.stroke..strokeWidth = 1.5);
      canvas.restore();
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(playX.clamp(0.0, width), rect.top, width, rect.height));
      canvas.drawPath(path, Paint()..color = rest.withValues(alpha: 0.9)..style = PaintingStyle.stroke..strokeWidth = 1.5);
      canvas.restore();
    }
    if (perColumnPx >= 6) {
      for (var j = first.clamp(0, n - 1); j <= last.ceil() + 1 && j < n; j++) {
        final x = xOf(j);
        final p = x < playX ? playedPaint : restPaint;
        canvas.drawCircle(Offset(x, yOf(maxs[j])), 2.5, p);
        if (mins[j] != maxs[j]) canvas.drawCircle(Offset(x, yOf(mins[j])), 2.5, p);
      }
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.fraction != fraction ||
      old.start != start ||
      old.span != span ||
      old.amp != amp ||
      old.split != split ||
      !identical(old.waveform, waveform) ||
      !identical(old.detail, detail) ||
      old.played != played ||
      old.rest != rest ||
      old.playhead != playhead ||
      old.baseline != baseline;
}

class _Grouped {
  const _Grouped(this.source, this.count, this.from, this.to, this.mins, this.maxs);

  final Object source;
  final int count;
  final double from, to;
  final Float32List mins, maxs;
}

/// 파형 계산 중에 보이는 자리표시: 같은 높이의 빈 상자.
class WaveformPlaceholder extends StatelessWidget {
  const WaveformPlaceholder({super.key, this.height});

  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadius.button),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: const Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
    );
  }
}
