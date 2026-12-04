import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// 음량 정보 (엔진 `stats.rs`): 통합·순간 최대·단기 최대 음량(LUFS), 음량 범위(LU), 샘플·트루 피크(dBFS·dBTP), 클립.
/// 너무 짧거나(순간 0.4초·단기 3초) 무음이면 그 값은 null이다.
@immutable
class LoudnessStats {
  const LoudnessStats({
    required this.sampleRate,
    required this.frames,
    this.integratedLufs,
    this.momentaryMaxLufs,
    this.shortTermMaxLufs,
    this.rangeLu,
    this.samplePeakDb,
    this.truePeakDb,
    this.clips = const [],
    this.clipCount = 0,
  });

  final int sampleRate;

  /// 잰 프레임 수.
  final int frames;
  final double? integratedLufs,
      momentaryMaxLufs,
      shortTermMaxLufs,
      rangeLu,
      samplePeakDb,
      truePeakDb;

  /// 클립 [start, end) — 파일 안 프레임, 앞에서부터 (최대 5000개; [clipCount]는 모두 센 수).
  final List<(int, int)> clips;
  final int clipCount;
}

/// 트루 피크가 이보다 높으면 경고 색으로 보인다 (EBU R128·스트리밍 권장 −1 dBTP).
const truePeakCeilingDb = -1.0;

/// 트루 피크가 천장을 넘는가 — 보이는 값(0.1 dB 단위)으로 견준다: "−1.0 dBTP"가 경고 색이면 헷갈린다.
bool truePeakOver(double? tp) => tp != null && (tp * 10).round() / 10 > truePeakCeilingDb;

/// −18.34 → "−18.3", 0.26 → "+0.3" ([signed]일 때). null은 "—".
String formatLevel(double? v, {bool signed = false}) {
  if (v == null) return '—';
  final s = v.toStringAsFixed(1);
  if (s == '-0.0' || s == '0.0') return signed ? '±0.0' : '0.0';
  return v < 0 ? '−${s.substring(1)}' : (signed ? '+$s' : s);
}

/// 재생 화면 분석 카드 아래의 음량 정보 줄. 값마다 짧은 이름과 숫자, 올리면 설명이 뜬다.
/// 클립이 있으면 [◀ n / N ▶]로 그 곳을 차례로 찾아간다.
class LoudnessBar extends StatelessWidget {
  const LoudnessBar({
    super.key,
    required this.stats,
    required this.selection,
    required this.measuring,
    required this.clipIndex,
    required this.onGoToClip,
  });

  /// 보일 값 (null이면 재는 중이거나 모른다).
  final LoudnessStats? stats;

  /// 선택 구간을 잰 값이다 (아니면 파일 전체).
  final bool selection;

  /// 선택 구간을 재는 중.
  final bool measuring;

  /// 지금 보고 있는 클립 (없으면 null).
  final int? clipIndex;
  final ValueChanged<int> onGoToClip;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = stats;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final value = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const warn = Color(0xFFE67E22);
    final danger = scheme.error;

    Widget metric(
      String key,
      String label,
      String text,
      String tip, {
      Color? color,
    }) => Tooltip(
      message: tip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(label, style: muted),
            const SizedBox(width: AppSpacing.xs),
            Text(
              text,
              key: ValueKey('loudness_$key'),
              style: value?.copyWith(
                color: color,
                fontWeight: color != null ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );

    final scope = Padding(
      padding: const EdgeInsets.only(right: AppSpacing.xs),
      child: Text(
        selection ? l10n.loudnessScopeSelection : l10n.loudnessScopeFile,
        key: const ValueKey('loudnessScope'),
        style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary),
      ),
    );

    final List<Widget> items;
    if (s == null) {
      items = [
        scope,
        if (measuring)
          const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        Padding(
          padding: const EdgeInsets.only(left: AppSpacing.sm),
          child: Text(
            measuring ? l10n.loudnessMeasuring : l10n.loudnessUnknown,
            key: const ValueKey('loudnessEmpty'),
            style: muted,
          ),
        ),
      ];
    } else {
      final tp = s.truePeakDb;
      final n = s.clipCount;
      items = [
        scope,
        if (measuring)
          const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        metric(
          'integrated',
          l10n.loudnessIntegrated,
          '${formatLevel(s.integratedLufs)} LUFS',
          l10n.loudnessIntegratedTip,
        ),
        metric(
          'shortTerm',
          l10n.loudnessShortTerm,
          formatLevel(s.shortTermMaxLufs),
          l10n.loudnessShortTermTip,
        ),
        metric(
          'momentary',
          l10n.loudnessMomentary,
          formatLevel(s.momentaryMaxLufs),
          l10n.loudnessMomentaryTip,
        ),
        metric(
          'range',
          l10n.loudnessRange,
          '${formatLevel(s.rangeLu)} LU',
          l10n.loudnessRangeTip,
        ),
        metric(
          'samplePeak',
          l10n.loudnessSamplePeak,
          '${formatLevel(s.samplePeakDb, signed: true)} dBFS',
          l10n.loudnessSamplePeakTip,
        ),
        metric(
          'truePeak',
          l10n.loudnessTruePeak,
          '${formatLevel(tp, signed: true)} dBTP',
          l10n.loudnessTruePeakTip(formatLevel(truePeakCeilingDb)),
          color: truePeakOver(tp) ? warn : null,
        ),
        metric(
          'clips',
          l10n.loudnessClips,
          n == 0 ? l10n.loudnessNoClips : l10n.loudnessClipCount('$n'),
          l10n.loudnessClipsTip,
          color: n > 0 ? danger : null,
        ),
        if (s.clips.isNotEmpty) ...[
          IconButton(
            key: const ValueKey('clipPrev'),
            tooltip: l10n.loudnessClipPrev,
            visualDensity: VisualDensity.compact,
            icon: const AppIcon(AppIcons.chevronLeft, size: 18),
            onPressed: () {
              final i = clipIndex;
              onGoToClip(i == null || i == 0 ? s.clips.length - 1 : i - 1);
            },
          ),
          Text(
            clipIndex == null
                ? '– / ${s.clips.length}'
                : '${clipIndex! + 1} / ${s.clips.length}',
            key: const ValueKey('clipIndex'),
            style: value,
          ),
          IconButton(
            key: const ValueKey('clipNext'),
            tooltip: l10n.loudnessClipNext,
            visualDensity: VisualDensity.compact,
            icon: const AppIcon(AppIcons.chevronRight, size: 18),
            onPressed: () {
              final i = clipIndex;
              onGoToClip(i == null || i == s.clips.length - 1 ? 0 : i + 1);
            },
          ),
        ],
      ];
    }

    return Container(
      key: const ValueKey('loudnessBar'),
      constraints: const BoxConstraints(minHeight: 40),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      alignment: Alignment.centerLeft,
      // 좁으면 옆으로 민다 (넘치지 않게).
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            AppIcon(
              AppIcons.loudness,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.sm),
            ...items,
          ],
        ),
      ),
    );
  }
}

/// 클립 위치를 칠하는 색.
Color clipMarkColor(ColorScheme scheme) => scheme.error;
