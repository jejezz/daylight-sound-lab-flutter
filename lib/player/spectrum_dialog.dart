import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'axis_ticks.dart';
import 'filter_model.dart';
import 'spectrum.dart';

/// 스펙트럼 창에서 고른 것: 어느 필터에 어떤 주파수를.
@immutable
class SpectrumChoice {
  const SpectrumChoice(this.target, this.hz);

  final SpectrumTarget target;
  final double hz;
}

/// 선택 구간의 평균 스펙트럼을 보이고, 고른 주파수를 노치·피킹 EQ·험 제거에 넘긴다 (넘길 것을 돌려준다).
Future<SpectrumChoice?> showSpectrumDialog(
  BuildContext context, {
  required Future<AverageSpectrum> spectrum,
  required String range,
}) {
  return showDialog<SpectrumChoice>(
    context: context,
    builder: (_) => _SpectrumDialog(spectrum: spectrum, range: range),
  );
}

/// "49.9 Hz", "120 Hz", "2.5 kHz" (필터 값과 같은 표기).
String formatSpectrumHz(double hz) =>
    _hzSpec.format(_hzSpec.fromUnit(_hzSpec.toUnit(hz)));

const _hzSpec = ParamSpec('freq', ParamUnit.hz, 0, 1e6, 0);

/// "−20.3".
String _formatDb(double db) => db.toStringAsFixed(1).replaceFirst('-', '−');

class _SpectrumDialog extends StatelessWidget {
  const _SpectrumDialog({required this.spectrum, required this.range});

  final Future<AverageSpectrum> spectrum;
  final String range;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Dialog(
      key: const ValueKey('spectrumDialog'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const AppIcon(AppIcons.spectrum),
                  const SizedBox(width: AppSpacing.sm),
                  Text(l10n.spectrumTitle, style: theme.textTheme.titleLarge),
                  const SizedBox(width: AppSpacing.md),
                  Flexible(
                    child: Text(
                      range,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              FutureBuilder<AverageSpectrum>(
                future: spectrum,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return SizedBox(
                      height: 120,
                      child: Center(
                        child: Text(
                          l10n.spectrumFailed,
                          key: const ValueKey('spectrumFailed'),
                        ),
                      ),
                    );
                  }
                  final s = snap.data;
                  if (s == null) {
                    return SizedBox(
                      height: 300,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(height: AppSpacing.md),
                            Text(l10n.spectrumMeasuring),
                          ],
                        ),
                      ),
                    );
                  }
                  return _SpectrumBody(spectrum: s);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey('spectrumClose'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    MaterialLocalizations.of(context).closeButtonLabel,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpectrumBody extends StatefulWidget {
  const _SpectrumBody({required this.spectrum});

  final AverageSpectrum spectrum;

  @override
  State<_SpectrumBody> createState() => _SpectrumBodyState();
}

class _SpectrumBodyState extends State<_SpectrumBody> {
  /// 가장 솟은 봉우리를 먼저 골라 둔다.
  late double? _picked = widget.spectrum.peaks.isEmpty
      ? null
      : widget.spectrum.peaks.first.hz;
  double? _hover;

  static const _chartHeight = 280.0;

  /// 눌렀을 때 이 거리(px) 안의 봉우리로 맞춘다.
  static const _snapPx = 10.0;

  double _hzFromX(double x, double width) => widget.spectrum.hzAt(x / width);

  void _pick(double x, double width) {
    final s = widget.spectrum;
    var hz = _hzFromX(x, width);
    for (final p in s.peaks) {
      if ((s.xOf(p.hz) * width - x).abs() <= _snapPx) {
        hz = p.hz;
        break;
      }
    }
    setState(() => _picked = hz);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = widget.spectrum;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final readHz = _hover ?? _picked;
    final picked = _picked;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                readHz == null
                    ? ''
                    : l10n.spectrumReadout(
                        formatSpectrumHz(readHz),
                        _formatDb(s.dbAt(readHz)),
                      ),
                key: const ValueKey('spectrumReadout'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              l10n.spectrumResolution(s.fftSize, s.hzPerBin.toStringAsFixed(1)),
              style: small,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: _chartHeight,
          child: LayoutBuilder(
            builder: (context, box) {
              final plotWidth = math.max(
                1.0,
                box.maxWidth - _SpectrumPainter.gutter,
              );
              double plotX(Offset p) =>
                  (p.dx - _SpectrumPainter.gutter).clamp(0.0, plotWidth);
              return MouseRegion(
                cursor: SystemMouseCursors.precise,
                onHover: (e) => setState(
                  () => _hover = _hzFromX(plotX(e.localPosition), plotWidth),
                ),
                onExit: (_) => setState(() => _hover = null),
                child: GestureDetector(
                  key: const ValueKey('spectrumChart'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _pick(plotX(d.localPosition), plotWidth),
                  child: CustomPaint(
                    size: Size(box.maxWidth, _chartHeight),
                    painter: _SpectrumPainter(
                      spectrum: s,
                      picked: picked,
                      curve: scheme.primary,
                      grid: scheme.outlineVariant.withValues(alpha: 0.5),
                      label: small ?? const TextStyle(fontSize: 11),
                      peak: scheme.tertiary,
                      pick: scheme.error,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          l10n.spectrumHint,
          key: const ValueKey('spectrumHint'),
          style: small,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(l10n.spectrumPeaks, style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        if (s.peaks.isEmpty)
          Text(
            l10n.spectrumNoPeaks,
            key: const ValueKey('spectrumNoPeaks'),
            style: small,
          )
        else
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final (i, p) in s.peaks.indexed)
                ChoiceChip(
                  key: ValueKey('spectrumPeak_$i'),
                  label: Text(
                    '${formatSpectrumHz(p.hz)} · +${p.prominence.toStringAsFixed(0)} dB',
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  tooltip: l10n.spectrumPeakTip(_formatDb(p.db)),
                  selected: picked == p.hz,
                  onSelected: (_) => setState(() => _picked = p.hz),
                ),
            ],
          ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            Text(
              picked == null
                  ? l10n.spectrumPickFirst
                  : l10n.spectrumPicked(formatSpectrumHz(picked)),
              key: const ValueKey('spectrumPicked'),
              style: theme.textTheme.bodyMedium,
            ),
            for (final (t, key, label) in [
              (SpectrumTarget.notch, 'spectrumToNotch', l10n.spectrumToNotch),
              (
                SpectrumTarget.peak,
                'spectrumToPeak',
                l10n.spectrumToPeak(
                  _formatDb(spectrumCutDb).replaceFirst('.0', ''),
                ),
              ),
              (SpectrumTarget.humRemove, 'spectrumToHum', l10n.spectrumToHum),
            ])
              FilledButton.tonal(
                key: ValueKey(key),
                onPressed: picked != null && spectrumTargetFits(t, picked)
                    ? () => Navigator.of(context).pop(SpectrumChoice(t, picked))
                    : null,
                child: Text(label),
              ),
          ],
        ),
      ],
    );
  }
}

/// 로그 주파수 축(20 Hz..나이퀴스트) 위의 평균 스펙트럼 곡선. 왼쪽 [gutter]에 dB, 아래에 Hz 눈금.
class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.spectrum,
    required this.picked,
    required this.curve,
    required this.grid,
    required this.label,
    required this.peak,
    required this.pick,
  });

  static const gutter = 44.0;
  static const bottom = 18.0;

  /// 위쪽 끝에서 아래로 보이는 범위 (dB).
  static const rangeDb = 90.0;

  final AverageSpectrum spectrum;
  final double? picked;
  final Color curve, grid, peak, pick;
  final TextStyle label;

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    bool right = false,
    bool center = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: label),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = right
        ? at.dx - tp.width
        : (center ? at.dx - tp.width / 2 : at.dx);
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = spectrum;
    final w = size.width - gutter, h = size.height - bottom;
    if (w <= 1 || h <= 1) return;
    final top = s.topDb;
    double y(double db) => ((top - db) / rangeDb).clamp(0.0, 1.0) * h;
    double x(double hz) => gutter + s.xOf(hz) * w;
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;

    for (var db = top; db >= top - rangeDb; db -= 10) {
      canvas.drawLine(Offset(gutter, y(db)), Offset(size.width, y(db)), line);
      if ((top - db) % 20 == 0) {
        _text(
          canvas,
          _formatDb(db).replaceFirst('.0', ''),
          Offset(gutter - 4, y(db)),
          right: true,
        );
      }
    }
    for (final hz in freqTickValues(
      AverageSpectrum.lowHz,
      s.nyquist,
      log: true,
      maxCount: 12,
    )) {
      canvas.drawLine(Offset(x(hz), 0), Offset(x(hz), h), line);
      _text(canvas, formatHz(hz), Offset(x(hz), h + bottom / 2), center: true);
    }

    final cols = s.columns(w.floor());
    final path = Path();
    for (var c = 0; c < cols.length; c++) {
      final p = Offset(gutter + c + 0.5, y(cols[c]));
      c == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = curve
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    for (final p in s.peaks) {
      final at = Offset(x(p.hz), y(p.db));
      canvas.drawCircle(at, 3.5, Paint()..color = peak);
      _text(canvas, formatSpectrumHz(p.hz), at.translate(0, -12), center: true);
    }
    final sel = picked;
    if (sel != null) {
      canvas.drawLine(
        Offset(x(sel), 0),
        Offset(x(sel), h),
        Paint()
          ..color = pick
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.spectrum != spectrum ||
      old.picked != picked ||
      old.curve != curve ||
      old.grid != grid;
}
