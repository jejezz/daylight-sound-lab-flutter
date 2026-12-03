import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../update/update_dialogs.dart' show formatBytes;
import 'edit_archive.dart';

/// 설정 창의 "변경 보관함" 구역: 전체 크기, 원본별 변경본 수·크기, 지우기.
class ArchiveSection extends StatelessWidget {
  const ArchiveSection({super.key, required this.archive});

  final EditArchive archive;

  Future<bool> _confirm(BuildContext context, String title) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(l10n.archiveDeleteBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.exportCancel)),
          FilledButton(
            key: const ValueKey('archiveDeleteConfirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.historyDeleteConfirm),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return ListenableBuilder(
      listenable: archive,
      builder: (context, _) {
        final sources = archive.sources();
        final missing = sources.where((s) => !s.exists).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.archiveHint, style: muted),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.archiveUsage(formatBytes(archive.usedBytes), sources.length),
              key: const ValueKey('archiveUsage'),
              style: theme.textTheme.titleSmall,
            ),
            SelectableText(l10n.archiveFolder(archive.root.path), style: muted),
            const SizedBox(height: AppSpacing.sm),
            if (sources.isEmpty)
              Text(l10n.archiveEmpty, style: muted)
            else
              for (final s in sources)
                ListTile(
                  key: ValueKey('archiveSource_${s.id}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: AppIcon(s.exists ? AppIcons.audioFile : AppIcons.missing, size: 20),
                  // 파일 이름은 사용자 콘텐츠라 시스템 글꼴.
                  title: Text(p.basename(s.path), style: AppFonts.userContent, overflow: TextOverflow.ellipsis),
                  subtitle: Text([l10n.archiveSourceEdits(s.edits, formatBytes(s.bytes)), if (!s.exists) l10n.archiveMissing].join(' · ')),
                  trailing: IconButton(
                    key: ValueKey('archiveDelete_${s.id}'),
                    tooltip: l10n.archiveDeleteSource,
                    icon: const AppIcon(AppIcons.clear, size: 18),
                    onPressed: () async {
                      if (await _confirm(context, l10n.archiveDeleteTitle(p.basename(s.path), s.edits))) archive.deleteSource(s.id);
                    },
                  ),
                ),
            if (missing > 0) ...[
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const ValueKey('archiveDeleteMissing'),
                icon: const AppIcon(AppIcons.clear, size: 18),
                label: Text(l10n.archiveDeleteMissing),
                onPressed: () async {
                  if (await _confirm(context, l10n.archiveDeleteMissingTitle(missing))) archive.deleteMissing();
                },
              ),
            ],
          ],
        );
      },
    );
  }
}
