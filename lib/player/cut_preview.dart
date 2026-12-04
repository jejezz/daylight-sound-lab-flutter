import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'edit_history.dart';
import 'timeline.dart';

/// 무음 정리로 찾은, 아직 자르지 않은 곳들. 파형·스펙트로그램에 칠해 보이고 [CutPreviewBar]에서 확정한다.
class PendingCuts {
  PendingCuts({
    required this.entry,
    required this.cuts,
    required this.totalFrames,
    required this.sampleRate,
    required this.after,
    required this.opLabel,
  });

  /// 찾은 칸. 다른 칸으로 가면 이 미리보기는 버린다.
  final EditEntry entry;

  /// 자를 곳 [start, end) — 지금 칸의 프레임, 앞에서부터.
  final List<(int, int)> cuts;
  final int totalFrames;
  final int sampleRate;

  /// 자르면 될 구간 목록.
  final Timeline after;

  /// 기록에 적을 설명.
  final String opLabel;

  double get removedSec => cuts.fold(0, (a, c) => a + c.$2 - c.$1) / sampleRate;

  double get totalSec => totalFrames / sampleRate;

  /// 파일 전체 기준 비율(0..1)로 바꾼 자를 곳들.
  late final List<(double, double)> fractions = [
    for (final (a, b) in cuts) (a / totalFrames, b / totalFrames),
  ];
}

/// 자를 곳을 칠하는 색 (선택 구간의 주황과 구별되게 붉은색).
Color cutMarkColor(Brightness brightness) => brightness == Brightness.dark
    ? const Color(0xFFFF6B6B)
    : const Color(0xFFD32F2F);

/// 자를 곳 미리보기 막대: 몇 군데·얼마나 줄어드는지, 앞뒤 자를 곳으로 가기, [취소]·[자르기].
class CutPreviewBar extends StatelessWidget {
  const CutPreviewBar({
    super.key,
    required this.pending,
    required this.index,
    required this.onGo,
    required this.onCancel,
    required this.onConfirm,
  });

  final PendingCuts pending;

  /// 지금 보고 있는 자를 곳 (없으면 null).
  final int? index;

  /// [i]번째 자를 곳으로 간다.
  final ValueChanged<int> onGo;
  final VoidCallback onCancel;

  /// null이면 막힌다 (반영 중).
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = cutMarkColor(theme.brightness);
    final n = pending.cuts.length;
    final i = index;
    final after = pending.totalSec - pending.removedSec;
    return Container(
      key: const ValueKey('cutPreviewBar'),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        border: Border(top: BorderSide(color: color, width: 2)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      child: Row(
        children: [
          AppIcon(AppIcons.editCut, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              l10n.cutPreviewSummary(
                '$n',
                pending.removedSec.toStringAsFixed(1),
                _clock(pending.totalSec),
                _clock(after),
              ),
              key: const ValueKey('cutPreviewSummary'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            key: const ValueKey('cutPreviewPrev'),
            tooltip: l10n.cutPreviewPrev,
            visualDensity: VisualDensity.compact,
            icon: const AppIcon(AppIcons.chevronLeft),
            onPressed: () => onGo(i == null || i == 0 ? n - 1 : i - 1),
          ),
          Text(
            i == null ? '– / $n' : '${i + 1} / $n',
            key: const ValueKey('cutPreviewIndex'),
          ),
          IconButton(
            key: const ValueKey('cutPreviewNext'),
            tooltip: l10n.cutPreviewNext,
            visualDensity: VisualDensity.compact,
            icon: const AppIcon(AppIcons.chevronRight),
            onPressed: () => onGo(i == null || i == n - 1 ? 0 : i + 1),
          ),
          const SizedBox(width: AppSpacing.sm),
          TextButton(
            key: const ValueKey('cutPreviewCancel'),
            onPressed: onCancel,
            child: Text(l10n.cutPreviewCancel),
          ),
          const SizedBox(width: AppSpacing.xs),
          FilledButton.icon(
            key: const ValueKey('cutPreviewConfirm'),
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
            ),
            icon: const AppIcon(
              AppIcons.editCut,
              size: 18,
              color: Colors.white,
            ),
            label: Text(l10n.cutPreviewConfirm),
            onPressed: onConfirm,
          ),
        ],
      ),
    );
  }

  static String _clock(double sec) {
    final s = sec.round();
    final h = s ~/ 3600, m = s % 3600 ~/ 60, r = s % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(r)}' : '$m:${two(r)}';
  }
}
