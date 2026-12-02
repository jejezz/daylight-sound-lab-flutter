import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'waveform.dart';

/// 파형을 그리고 재생 위치를 세로선으로 보인다. 눌러서 그 위치로 가고, 끌면 손을 뗄 때 한 번 간다.
/// [fraction]은 0..1 (파일 길이에서의 위치). [onSeek]에는 눌렀거나 놓은 지점의 비율(0..1)을 준다.
class WaveformView extends StatefulWidget {
  const WaveformView({
    super.key,
    required this.waveform,
    required this.fraction,
    required this.onSeek,
    this.onScrub,
    this.height = 140,
    this.semanticLabel,
  });

  final Waveform waveform;
  final double fraction;
  final ValueChanged<double> onSeek;

  /// 끄는 동안 값이 바뀔 때마다 (위치 표시를 따라가게 하려고). 놓으면 [onSeek]가 불린다.
  final ValueChanged<double>? onScrub;
  final double height;
  final String? semanticLabel;

  @override
  State<WaveformView> createState() => _WaveformViewState();
}

class _WaveformViewState extends State<WaveformView> {
  double? _drag;

  double _toFraction(double dx, double width) => width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => widget.onSeek(_toFraction(d.localPosition.dx, width)),
              onHorizontalDragStart: (d) => _scrub(_toFraction(d.localPosition.dx, width)),
              onHorizontalDragUpdate: (d) => _scrub(_toFraction(d.localPosition.dx, width)),
              onHorizontalDragEnd: (_) {
                final f = _drag;
                setState(() => _drag = null);
                if (f != null) widget.onSeek(f);
              },
              onHorizontalDragCancel: () => setState(() => _drag = null),
              child: SizedBox(
                height: widget.height,
                width: double.infinity,
                child: CustomPaint(
                  painter: _WaveformPainter(
                    waveform: widget.waveform,
                    fraction: _drag ?? widget.fraction,
                    played: scheme.primary,
                    rest: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                    playhead: scheme.onSurface,
                    baseline: scheme.outlineVariant,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _scrub(double f) {
    setState(() => _drag = f);
    widget.onScrub?.call(f);
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.waveform,
    required this.fraction,
    required this.played,
    required this.rest,
    required this.playhead,
    required this.baseline,
  });

  final Waveform waveform;
  final double fraction;
  final Color played, rest, playhead, baseline;

  // 같은 폭에서 다시 그릴 때(재생 위치만 바뀔 때) 열 계산을 반복하지 않는다.
  static Waveform? _cachedFor;
  static int _cachedCount = 0;
  static ({Float32List mins, Float32List maxs})? _cached;

  ({Float32List mins, Float32List maxs}) _columns(int count) {
    if (!identical(_cachedFor, waveform) || _cachedCount != count || _cached == null) {
      _cached = waveform.columns(count);
      _cachedFor = waveform;
      _cachedCount = count;
    }
    return _cached!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cols = size.width.floor();
    if (cols <= 0 || size.height <= 0) return;
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = baseline..strokeWidth = 1);

    final c = _columns(cols);
    final split = (fraction.clamp(0.0, 1.0) * cols);
    final playedPaint = Paint()..color = played..strokeWidth = 1;
    final restPaint = Paint()..color = rest..strokeWidth = 1;
    for (var x = 0; x < cols; x++) {
      var top = mid - c.maxs[x].clamp(-1.0, 1.0) * mid;
      var bottom = mid - c.mins[x].clamp(-1.0, 1.0) * mid;
      // 무음도 가는 선으로 보이게 한다 (최소 1px).
      if (bottom - top < 1) {
        top = mid - 0.5;
        bottom = mid + 0.5;
      }
      canvas.drawLine(Offset(x + 0.5, top), Offset(x + 0.5, bottom), x < split ? playedPaint : restPaint);
    }
    final px = (fraction.clamp(0.0, 1.0) * size.width).clamp(1.0, size.width - 1);
    canvas.drawLine(Offset(px, 0), Offset(px, size.height), Paint()..color = playhead..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.fraction != fraction ||
      !identical(old.waveform, waveform) ||
      old.played != played ||
      old.rest != rest ||
      old.playhead != playhead ||
      old.baseline != baseline;
}

/// 파형 계산 중에 보이는 자리표시: 같은 높이의 빈 상자.
class WaveformPlaceholder extends StatelessWidget {
  const WaveformPlaceholder({super.key, this.height = 140});

  final double height;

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
