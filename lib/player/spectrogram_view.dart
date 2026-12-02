import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'spectrogram.dart';

/// 스펙트로그램을 그리고 재생 위치를 세로선으로 보인다 (가로 = 시간, 세로 = 주파수).
/// 눌러서 그 위치로 가고, 끌면 손을 뗄 때 한 번 간다 — 파형과 같은 동작이다.
class SpectrogramView extends StatefulWidget {
  const SpectrogramView({
    super.key,
    required this.spectrogram,
    required this.fraction,
    required this.onSeek,
    this.onScrub,
    this.height = 180,
    this.semanticLabel,
  });

  final Spectrogram spectrogram;
  final double fraction;
  final ValueChanged<double> onSeek;
  final ValueChanged<double>? onScrub;
  final double height;
  final String? semanticLabel;

  @override
  State<SpectrogramView> createState() => _SpectrogramViewState();
}

class _SpectrogramViewState extends State<SpectrogramView> {
  double? _drag;
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(SpectrogramView old) {
    super.didUpdateWidget(old);
    if (!identical(old.spectrogram, widget.spectrogram)) _build();
  }

  Future<void> _build() async {
    final source = widget.spectrogram;
    final image = await source.toImage();
    if (!mounted || !identical(source, widget.spectrogram)) {
      image.dispose();
      return;
    }
    final old = _image;
    setState(() => _image = image);
    old?.dispose();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  double _toFraction(double dx, double width) => width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

  void _scrub(double f) {
    setState(() => _drag = f);
    widget.onScrub?.call(f);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: widget.height,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _SpectrogramPainter(
                      image: _image,
                      nyquist: widget.spectrogram.nyquist,
                      fraction: _drag ?? widget.fraction,
                      labelStyle: (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                        color: Colors.white,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SpectrogramPainter extends CustomPainter {
  _SpectrogramPainter({
    required this.image,
    required this.nyquist,
    required this.fraction,
    required this.labelStyle,
  });

  final ui.Image? image;
  final double nyquist;
  final double fraction;
  final TextStyle labelStyle;

  /// 눈금 간격(Hz): 가로선이 대여섯 줄 안팎이 되게.
  static double tickStep(double nyquist) {
    for (final step in const [500.0, 1000.0, 2000.0, 5000.0, 10000.0]) {
      if (nyquist / step <= 6) return step;
    }
    return 10000;
  }

  /// "2k", "500" — 단위는 Hz.
  static String tickLabel(double hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}k' : '${hz.round()}';

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    final img = image;
    if (img != null) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    // 주파수 눈금: 옅은 가로선과 왼쪽 글자.
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    final labelBg = Paint()..color = Colors.black.withValues(alpha: 0.55);
    final step = tickStep(nyquist);
    for (var hz = step; hz < nyquist; hz += step) {
      final y = size.height * (1 - hz / nyquist);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      final tp = TextPainter(
        text: TextSpan(text: tickLabel(hz), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final top = (y - tp.height / 2).clamp(0.0, size.height - tp.height);
      final box = Rect.fromLTWH(2, top, tp.width + 6, tp.height);
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), labelBg);
      tp.paint(canvas, Offset(5, top));
    }
    final px = (fraction.clamp(0.0, 1.0) * size.width).clamp(1.0, size.width - 1);
    canvas.drawLine(
      Offset(px, 0),
      Offset(px, size.height),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SpectrogramPainter old) =>
      old.fraction != fraction ||
      !identical(old.image, image) ||
      old.nyquist != nyquist ||
      old.labelStyle != labelStyle;
}

/// 스펙트로그램을 계산하는 동안 보이는 자리표시: 같은 높이의 빈 상자.
class SpectrogramPlaceholder extends StatelessWidget {
  const SpectrogramPlaceholder({super.key, this.height = 180});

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
