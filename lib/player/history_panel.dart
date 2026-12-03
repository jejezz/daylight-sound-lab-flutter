import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../update/update_dialogs.dart' show formatBytes;
import 'edit_history.dart';

/// 왼쪽 독의 변경 기록: 원본, 변경1(설명), 변경2(설명)… 지금 칸을 강조하고, 누르면 그 소리로 돌아간다.
class HistoryPanel extends StatelessWidget {
  const HistoryPanel({
    super.key,
    required this.history,
    required this.maxEdits,
    required this.onSelect,
    required this.onSave,
    required this.onDelete,
    this.enabled = true,
  });

  final EditHistory history;

  /// 지금 디스크 여유로 쌓을 수 있는 전체 상한.
  final int maxEdits;
  final ValueChanged<int> onSelect;

  /// 그 칸의 소리를 파일로 저장한다 (내보내기와 같은 창).
  final ValueChanged<int> onSave;

  /// 그 변경본을 지운다 (원본에는 없다).
  final ValueChanged<int> onDelete;

  /// 반영하는 동안은 고를 수 없다.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final entries = history.entries;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                itemCount: entries.length,
                itemBuilder: (context, i) {
                  final e = entries[i];
                  final selected = i == history.index;
                  // 지금 칸보다 뒤의 칸은 "되돌린" 상태 — 새로 반영하면 사라진다.
                  final ahead = i > history.index;
                  return ListTile(
                    key: ValueKey('historyEntry_$i'),
                    dense: true,
                    selected: selected,
                    selectedTileColor: scheme.secondaryContainer.withValues(alpha: 0.6),
                    enabled: enabled,
                    leading: AppIcon(e.isOriginal ? AppIcons.original : AppIcons.edited, size: 18),
                    title: Text(
                      e.isOriginal ? l10n.historyOriginal : l10n.historyEditName(e.number),
                      style: ahead ? TextStyle(color: scheme.onSurfaceVariant) : null,
                    ),
                    // 독이 좁아 설명이 잘리므로 올리면 전부 보인다.
                    subtitle: e.label == null
                        ? null
                        : Tooltip(
                            message: e.label!,
                            waitDuration: const Duration(milliseconds: 400),
                            child: Text(e.label!, maxLines: 2, overflow: TextOverflow.ellipsis),
                          ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('historySave_$i'),
                          tooltip: l10n.historySave,
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          icon: const AppIcon(AppIcons.export),
                          onPressed: enabled ? () => onSave(i) : null,
                        ),
                        if (!e.isOriginal)
                          IconButton(
                            key: ValueKey('historyDelete_$i'),
                            tooltip: l10n.historyDelete,
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            icon: const AppIcon(AppIcons.clear),
                            onPressed: enabled ? () => onDelete(i) : null,
                          ),
                      ],
                    ),
                    onTap: selected ? null : () => onSelect(i),
                  );
                },
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.historyCount(history.editCount, maxEdits),
                    key: const ValueKey('historyCount'),
                    style: theme.textTheme.labelMedium,
                  ),
                  if (history.usedBytes > 0) Text(l10n.historyDisk(formatBytes(history.usedBytes)), style: muted),
                  const SizedBox(height: AppSpacing.xs),
                  Text(l10n.historyHint, style: muted),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
