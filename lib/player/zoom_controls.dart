import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'axis_ticks.dart';
import 'selection.dart';
import 'view_range.dart';

/// 배율 글자: 1.0×, 12.5×, 340×.
String formatZoom(double zoom) => '${zoom < 10 ? zoom.toStringAsFixed(1) : zoom.round()}×';

/// 분석 영역(눈금자·파형·스펙트로그램·스크롤 막대)을 하나로 묶는 카드. 마우스를 올리면 테두리가 강조된다.
class AnalysisCard extends StatefulWidget {
  const AnalysisCard({super.key, required this.child});

  final Widget child;

  @override
  State<AnalysisCard> createState() => _AnalysisCardState();
}

class _AnalysisCardState extends State<AnalysisCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(AppRadius.button + 4),
          // 굵기는 그대로 두고 색만 바꿔 레이아웃이 움직이지 않게 한다.
          border: Border.all(color: _hover ? scheme.primary : scheme.outlineVariant, width: 1.5),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(AppRadius.button + 2), child: widget.child),
      ),
    );
  }
}

/// 눈금 전용 왼쪽 칸의 폭. 눈금자·스크롤 막대도 이만큼 비워 그림과 줄을 맞춘다.
const kGutterWidth = 44.0;

/// 창 머리줄: 아이콘·이름, 오른쪽에 그 창에 듣는 조절 단추들.
class PaneHeader extends StatelessWidget {
  const PaneHeader({super.key, required this.icon, required this.title, required this.actions});

  final AppIconData icon;
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      child: Row(
        children: [
          AppIcon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Text(title, style: theme.textTheme.titleSmall),
          const Spacer(),
          ...actions,
        ],
      ),
    );
  }
}

/// 한 축의 확대 단추 묶음: 축소 · 배율 · 확대 · 전체 보기. 키는 `{prefix}ZoomOut/In/Fit`, 배율 글자는 [labelKey].
class ZoomGroup extends StatelessWidget {
  const ZoomGroup({
    super.key,
    required this.prefix,
    required this.labelKey,
    required this.zoom,
    required this.max,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onFit,
  });

  final String prefix;
  final String labelKey;
  final double zoom, max;
  final VoidCallback onZoomOut, onZoomIn, onFit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final value = Theme.of(context).textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Widget btn(String key, String tip, AppIconData icon, VoidCallback? onPressed) => IconButton(
          key: ValueKey(key),
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          icon: AppIcon(icon),
          onPressed: onPressed,
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn('${prefix}ZoomOut', l10n.playerZoomOut, AppIcons.zoomOut, zoom > 1 ? onZoomOut : null),
        SizedBox(width: 52, child: Text(formatZoom(zoom), key: ValueKey(labelKey), textAlign: TextAlign.center, style: value)),
        btn('${prefix}ZoomIn', l10n.playerZoomIn, AppIcons.zoomIn, zoom < max ? onZoomIn : null),
        btn('${prefix}ZoomFit', l10n.playerZoomFit, AppIcons.zoomFit, zoom > 1 ? onFit : null),
      ],
    );
  }
}

/// 시간 축 확대 단추 (배율 글자 키 `zoomLabel`).
class TimeZoomGroup extends StatelessWidget {
  const TimeZoomGroup({super.key, required this.view});

  final ViewRange view;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: view,
        builder: (context, _) => ZoomGroup(
          prefix: 'time',
          labelKey: 'zoomLabel',
          zoom: view.zoom,
          max: view.maxZoom,
          onZoomOut: () => view.zoomTime(0.5),
          onZoomIn: () => view.zoomTime(2),
          onFit: view.resetTime,
        ),
      );
}

/// 주파수 축 확대 단추 (배율 글자 키 `freqZoomLabel`).
class FreqZoomGroup extends StatelessWidget {
  const FreqZoomGroup({super.key, required this.view});

  final ViewRange view;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: view,
        builder: (context, _) => ZoomGroup(
          prefix: 'freq',
          labelKey: 'freqZoomLabel',
          zoom: view.freqZoom,
          max: ViewRange.maxFreqZoom,
          onZoomOut: () => view.zoomFreq(0.5),
          onZoomIn: () => view.zoomFreq(2),
          onFit: view.resetFreq,
        ),
      );
}

/// 재생 위치 따라가기 켜고 끄기.
class FollowToggle extends StatelessWidget {
  const FollowToggle({super.key, required this.follow, required this.onChanged});

  final bool follow;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      key: const ValueKey('followToggle'),
      tooltip: AppLocalizations.of(context).playerFollow,
      isSelected: follow,
      visualDensity: VisualDensity.compact,
      icon: const AppIcon(AppIcons.follow),
      selectedIcon: AppIcon(AppIcons.follow, color: scheme.primary),
      onPressed: () => onChanged(!follow),
    );
  }
}

/// 파형 왼쪽의 진폭 눈금 (+1 · 0 · −1).
class AmplitudeGutter extends StatelessWidget {
  const AmplitudeGutter({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(color: scheme.onSurfaceVariant, fontSize: 12);
    return ExcludeSemantics(
      child: Container(
        width: kGutterWidth,
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.35), border: Border(right: BorderSide(color: scheme.outlineVariant))),
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [Text('+1', style: style), Text('0', style: style), Text('−1', style: style)],
        ),
      ),
    );
  }
}

/// 스펙트로그램 왼쪽의 주파수 눈금(Hz). 보이는 주파수 범위를 따라간다.
class FreqGutter extends StatelessWidget {
  const FreqGutter({super.key, required this.view, required this.nyquist});

  final ViewRange view;
  final double nyquist;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(color: scheme.onSurfaceVariant, fontSize: 12);
    return ExcludeSemantics(
      child: Container(
        width: kGutterWidth,
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.35), border: Border(right: BorderSide(color: scheme.outlineVariant))),
        child: AnimatedBuilder(
          animation: view,
          builder: (context, _) => CustomPaint(
            painter: _FreqGutterPainter(lo: view.freqLo * nyquist, hi: view.freqHi * nyquist, style: style),
          ),
        ),
      ),
    );
  }
}

class _FreqGutterPainter extends CustomPainter {
  _FreqGutterPainter({required this.lo, required this.hi, required this.style});

  final double lo, hi;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    if (hi <= lo || size.height <= 0) return;
    final step = niceStep(hi - lo, 6);
    for (var hz = (lo / step).ceil() * step; hz < hi; hz += step) {
      if (hz <= 0) continue;
      final tp = TextPainter(text: TextSpan(text: formatHz(hz), style: style), textDirection: TextDirection.ltr)..layout();
      final y = size.height * (1 - (hz - lo) / (hi - lo));
      final top = (y - tp.height / 2).clamp(0.0, size.height - tp.height);
      tp.paint(canvas, Offset(size.width - tp.width - 6, top));
    }
  }

  @override
  bool shouldRepaint(_FreqGutterPainter old) => old.lo != lo || old.hi != hi || old.style != style;
}

/// 지금 보는 구간의 시간 눈금 (파일 전체 기준 초).
class TimeRuler extends StatelessWidget {
  const TimeRuler({super.key, required this.view});

  final ViewRange view;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(
      color: scheme.onSurfaceVariant,
      fontSize: 12,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ExcludeSemantics(
      child: Container(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        padding: const EdgeInsets.only(left: kGutterWidth),
        child: AnimatedBuilder(
          animation: view,
          builder: (context, _) => CustomPaint(
            size: const Size(double.infinity, 22),
            painter: _RulerPainter(
              from: view.start * view.durationSec,
              span: view.span * view.durationSec,
              color: scheme.outline,
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({required this.from, required this.span, required this.color, required this.style});

  final double from, span;
  final Color color;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    if (span <= 0 || size.width <= 0) return;
    final maxCount = (size.width / 90).floor().clamp(2, 14);
    final step = timeStep(span, maxCount);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    var t = (from / step).ceil() * step;
    for (var i = 0; t <= from + span + 1e-9 && i < 200; i++, t = ((from / step).ceil() + i + 1) * step) {
      final x = (t - from) / span * size.width;
      canvas.drawLine(Offset(x, size.height - 5), Offset(x, size.height), paint);
      final tp = TextPainter(text: TextSpan(text: formatTick(t, step), style: style), textDirection: TextDirection.ltr)..layout();
      final left = (x - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(left, 0));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.from != from || old.span != span || old.color != color || old.style != style;
}

/// 전체 길이 속에서 지금 보는 구간을 보이고, 끌어서 옮긴다 (배율 1.0이면 가득 찬다).
class TimeScrollbar extends StatelessWidget {
  const TimeScrollbar({super.key, required this.view});

  final ViewRange view;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(left: kGutterWidth),
        child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          return AnimatedBuilder(
            animation: view,
            builder: (context, _) => GestureDetector(
              key: const ValueKey('timeScrollbar'),
              behavior: HitTestBehavior.opaque,
              // 눌러서 그 지점이 가운데로, 끌면 잡은 자리를 따라 옮긴다.
              onTapDown: (d) => view.centerOn(d.localPosition.dx / w),
              onHorizontalDragUpdate: (d) => view.setStart(view.start + d.delta.dx / w),
              child: SizedBox(
                height: 14,
                child: CustomPaint(
                  size: Size(w, 14),
                  painter: _ScrollbarPainter(start: view.start, span: view.span, track: scheme.outlineVariant, thumb: scheme.primary),
                ),
              ),
            ),
          );
        },
      ),
      ),
    );
  }
}

class _ScrollbarPainter extends CustomPainter {
  _ScrollbarPainter({required this.start, required this.span, required this.track, required this.thumb});

  final double start, span;
  final Color track, thumb;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2 - 2);
    final bar = Rect.fromLTWH(0, 3, size.width, size.height - 6);
    canvas.drawRRect(RRect.fromRectAndRadius(bar, r), Paint()..color = track.withValues(alpha: 0.5));
    final w = (span * size.width).clamp(8.0, size.width);
    final x = (start * size.width).clamp(0.0, size.width - w);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, 3, w, size.height - 6), r),
      Paint()..color = thumb.withValues(alpha: span >= 1 ? 0.18 : 0.3),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, 3, w, size.height - 6).deflate(0.5), r),
      Paint()
        ..color = thumb.withValues(alpha: span >= 1 ? 0.4 : 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_ScrollbarPainter old) => old.start != start || old.span != span || old.track != track || old.thumb != thumb;
}

/// 고른 구간이 있을 때 카드 아래에 나오는 줄: 시작–끝·길이, 구간 재생·반복, 노이즈로 사용, 선택 해제.
class SelectionBar extends StatelessWidget {
  const SelectionBar({
    super.key,
    required this.selection,
    required this.durationSec,
    required this.onPlay,
    required this.onUseAsNoise,
    required this.noiseBusy,
  });

  final SelectionRange selection;
  final double durationSec;
  final VoidCallback onPlay;
  final VoidCallback onUseAsNoise;

  /// 노이즈를 재는 중이면 [onUseAsNoise]를 막는다.
  final bool noiseBusy;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tabular = theme.textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return AnimatedBuilder(
      animation: selection,
      builder: (context, _) {
        if (selection.isEmpty) return const SizedBox.shrink();
        final from = selection.start * durationSec, to = selection.end * durationSec;
        return Container(
          key: const ValueKey('selectionBar'),
          decoration: BoxDecoration(
            color: selectionColor(theme.brightness).withValues(alpha: 0.1),
            border: Border(top: BorderSide(color: selectionColor(theme.brightness), width: 2)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Row(
            children: [
              Text('${formatTick(from, 0.001)} – ${formatTick(to, 0.001)}', key: const ValueKey('selectionRange'), style: tabular),
              const SizedBox(width: AppSpacing.sm),
              Text(
                l10n.playerSelectionLength((to - from).toStringAsFixed(2)),
                key: const ValueKey('selectionLength'),
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const Spacer(),
              IconButton(
                key: const ValueKey('selectionPlay'),
                tooltip: l10n.playerSelectionPlay,
                visualDensity: VisualDensity.compact,
                icon: const AppIcon(AppIcons.play),
                onPressed: onPlay,
              ),
              IconButton(
                key: const ValueKey('selectionLoop'),
                tooltip: l10n.playerSelectionLoop,
                isSelected: selection.loop,
                visualDensity: VisualDensity.compact,
                icon: const AppIcon(AppIcons.loop),
                selectedIcon: AppIcon(AppIcons.loop, color: scheme.primary),
                onPressed: () => selection.loop = !selection.loop,
              ),
              TextButton.icon(
                key: const ValueKey('selectionAsNoise'),
                icon: const AppIcon(AppIcons.selectNoise, size: 18),
                label: Text(l10n.playerSelectionAsNoise),
                onPressed: noiseBusy ? null : onUseAsNoise,
              ),
              IconButton(
                key: const ValueKey('selectionClear'),
                tooltip: l10n.playerSelectionClear,
                visualDensity: VisualDensity.compact,
                icon: const AppIcon(AppIcons.close),
                onPressed: selection.clear,
              ),
            ],
          ),
        );
      },
    );
  }
}
