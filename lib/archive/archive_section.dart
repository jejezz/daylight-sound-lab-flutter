import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../update/update_dialogs.dart' show formatBytes;
import 'edit_archive.dart';

/// 묶음을 저장할 곳 고르기 (운영체제 저장 창). 취소하면 null.
Future<String?> pickBundleSavePath(String suggestedName) async => (await getSaveLocation(
  suggestedName: suggestedName,
  acceptedTypeGroups: const [
    XTypeGroup(label: 'zip', extensions: ['zip']),
  ],
))?.path;

/// 들여올 묶음 고르기. 취소하면 null.
Future<String?> pickBundleZip() async => (await openFile(
  acceptedTypeGroups: const [
    XTypeGroup(label: 'zip', extensions: ['zip']),
  ],
))?.path;

/// 설정 창의 "변경 보관함" 구역: 전체 크기, 용량 상한, 원본별 변경본 수·크기, 지우기,
/// 다른 컴퓨터로 옮기는 묶음(zip) 내보내기·가져오기.
class ArchiveSection extends StatefulWidget {
  const ArchiveSection({super.key, required this.archive, this.pickSavePath = pickBundleSavePath, this.pickZip = pickBundleZip});

  final EditArchive archive;

  /// 저장 창·열기 창 (테스트에서 바꾼다).
  final Future<String?> Function(String suggestedName) pickSavePath;
  final Future<String?> Function() pickZip;

  /// 고를 수 있는 상한 (GB). null = 없음.
  static const limitChoicesGb = [null, 2, 5, 10, 20, 50];

  @override
  State<ArchiveSection> createState() => _ArchiveSectionState();
}

class _ArchiveSectionState extends State<ArchiveSection> {
  EditArchive get archive => widget.archive;

  /// 내보내거나 들여오는 중이면 그 진행률 문구와 값 (0..1).
  String? _busy;
  double _progress = 0;

  /// 지금 하는 일을 멈추는 표 ([중지]).
  BundleCancel? _cancel;

  /// 마지막으로 끝난 일의 결과 (오류면 [_statusError]).
  String? _status;
  bool _statusError = false;

  Future<bool> _confirm(String title, {String? body, String? confirm}) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body ?? l10n.archiveDeleteBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.exportCancel)),
          FilledButton(
            key: const ValueKey('archiveDeleteConfirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirm ?? l10n.historyDeleteConfirm),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  void dispose() {
    // 설정 창을 닫으면 하던 일도 멈춘다 (표는 그 일이 끝난 뒤 [_run]이 돌려준다).
    _cancel?.cancel();
    super.dispose();
  }

  void _done(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _busy = null;
      _status = message;
      _statusError = error;
    });
  }

  /// [label]을 진행 막대에 걸고 [work]를 멈출 수 있게 돌린다. 끝나면(멈춤·오류 포함) 표를 돌려준다.
  Future<void> _run(String label, Future<void> Function(BundleCancel cancel) work) async {
    final cancel = BundleCancel();
    setState(() {
      _busy = label;
      _progress = 0;
      _status = null;
      _cancel = cancel;
    });
    try {
      await work(cancel);
    } finally {
      if (identical(_cancel, cancel)) _cancel = null;
      cancel.dispose();
    }
  }

  void _onProgress(double v) {
    if (mounted) setState(() => _progress = v);
  }

  Future<void> _export(ArchivedSource s) async {
    final l10n = AppLocalizations.of(context);
    final name = p.basename(s.path);
    final include = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ExportDialog(source: s, name: name),
    );
    if (include == null || !mounted) return;
    var dest = await widget.pickSavePath(l10n.archiveBundleName(p.basenameWithoutExtension(name)));
    if (dest == null || !mounted) return;
    if (p.extension(dest).toLowerCase() != '.zip') dest = '$dest.zip';
    final out = dest;
    await _run(l10n.archiveExporting, (cancel) async {
      try {
        await archive.exportSource(s.id, out, includeSource: include, onProgress: _onProgress, cancel: cancel);
        _done(l10n.archiveExported(out));
      } on BundleCancelled {
        _done(l10n.playerExportCancelled);
      } on BundleException catch (e) {
        _done(l10n.archiveExportFailed(e.message), error: true);
      } on FileSystemException catch (e) {
        _done(l10n.archiveExportFailed(e.osError?.message ?? e.message), error: true);
      } on Object catch (e) {
        // 다른 isolate에서 온 뜻밖의 오류도 막대에 남겨 두지 않는다.
        _done(l10n.archiveExportFailed('$e'), error: true);
      }
    });
  }

  Future<void> _import() async {
    final l10n = AppLocalizations.of(context);
    final zip = await widget.pickZip();
    if (zip == null || !mounted) return;
    await _run(l10n.archiveImporting, (cancel) async {
      try {
        final r = await archive.importBundle(zip, onProgress: _onProgress, cancel: cancel);
        _done(
          [
            l10n.archiveImported(r.sourceName, r.added),
            if (r.skipped > 0) l10n.archiveImportSkipped(r.skipped),
            if (r.extractedSource != null)
              l10n.archiveImportExtracted(r.extractedSource!)
            else if (r.sourcePath != null)
              l10n.archiveImportLinked(r.sourcePath!)
            else
              l10n.archiveImportNoSource,
          ].join('\n'),
        );
      } on BundleCancelled {
        _done(l10n.archiveImportCancelled);
      } on BundleException catch (e) {
        _done(l10n.archiveImportFailed(e.message), error: true);
      } on FileSystemException catch (e) {
        _done(l10n.archiveImportFailed(e.osError?.message ?? e.message), error: true);
      } on Object catch (e) {
        _done(l10n.archiveImportFailed('$e'), error: true);
      }
    });
  }

  Future<void> _setLimit(int? gb) async {
    final l10n = AppLocalizations.of(context);
    final bytes = gb == null ? null : gb * (1 << 30);
    if (bytes != null) {
      final gone = archive.overLimit(bytes);
      if (gone.isNotEmpty) {
        final size = gone.fold<int>(0, (a, s) => a + s.bytes);
        final ok = await _confirm(
          l10n.archiveLimitConfirmTitle(formatBytes(bytes)),
          body: l10n.archiveLimitConfirmBody(gone.length, formatBytes(size)),
          confirm: l10n.archiveLimitApply,
        );
        if (!ok || !mounted) return;
      }
    }
    archive.limitBytes = bytes;
    archive.enforceLimit();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final busy = _busy != null;
    return ListenableBuilder(
      listenable: archive,
      builder: (context, _) {
        final sources = archive.sources();
        final missing = sources.where((s) => !s.exists).length;
        final limit = archive.limitBytes;
        final limitGb = limit == null ? null : limit ~/ (1 << 30);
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
            Row(
              children: [
                Text(l10n.archiveLimit),
                const SizedBox(width: AppSpacing.md),
                DropdownButton<int?>(
                  key: const ValueKey('archiveLimit'),
                  value: ArchiveSection.limitChoicesGb.contains(limitGb) ? limitGb : null,
                  onChanged: busy ? null : _setLimit,
                  items: [
                    for (final gb in ArchiveSection.limitChoicesGb)
                      DropdownMenuItem(value: gb, child: Text(gb == null ? l10n.archiveLimitNone : '$gb GB')),
                  ],
                ),
                const Spacer(),
                OutlinedButton.icon(
                  key: const ValueKey('archiveImport'),
                  icon: const AppIcon(AppIcons.archiveImport, size: 18),
                  label: Text(l10n.archiveImport),
                  onPressed: busy ? null : _import,
                ),
              ],
            ),
            Text(l10n.archiveLimitHint, style: muted),
            if (busy) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: Text('${_busy!} ${(_progress * 100).round()}%', key: const ValueKey('archiveBusy'), style: muted),
                  ),
                  TextButton(
                    key: const ValueKey('archiveStop'),
                    onPressed: _cancel == null || _cancel!.isCancelled ? null : () => setState(() => _cancel!.cancel()),
                    child: Text(l10n.playerExportStop),
                  ),
                ],
              ),
              LinearProgressIndicator(key: const ValueKey('archiveProgress'), value: _progress),
            ],
            if (_status != null) ...[
              const SizedBox(height: AppSpacing.sm),
              SelectableText(
                _status!,
                key: const ValueKey('archiveStatus'),
                style: theme.textTheme.bodySmall?.copyWith(color: _statusError ? scheme.error : scheme.primary),
              ),
            ],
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
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: ValueKey('archiveExport_${s.id}'),
                        tooltip: l10n.archiveExport,
                        icon: const AppIcon(AppIcons.export, size: 18),
                        onPressed: busy ? null : () => _export(s),
                      ),
                      IconButton(
                        key: ValueKey('archiveDelete_${s.id}'),
                        tooltip: l10n.archiveDeleteSource,
                        icon: const AppIcon(AppIcons.clear, size: 18),
                        onPressed: busy
                            ? null
                            : () async {
                                if (await _confirm(l10n.archiveDeleteTitle(p.basename(s.path), s.edits))) archive.deleteSource(s.id);
                              },
                      ),
                    ],
                  ),
                ),
            if (missing > 0) ...[
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const ValueKey('archiveDeleteMissing'),
                icon: const AppIcon(AppIcons.clear, size: 18),
                label: Text(l10n.archiveDeleteMissing),
                onPressed: busy
                    ? null
                    : () async {
                        if (await _confirm(l10n.archiveDeleteMissingTitle(missing))) archive.deleteMissing();
                      },
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 내보내기 확인: 무엇을 묶는지 보이고 원본을 함께 넣을지 고른다. 내보내면 원본 포함 여부, 취소하면 null.
class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.source, required this.name});

  final ArchivedSource source;
  final String name;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  bool _include = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = widget.source;
    final sourceBytes = s.exists ? File(s.path).lengthSync() : 0;
    return AlertDialog(
      title: Text(l10n.archiveExportTitle(widget.name)),
      // 본문이 길어 한 줄로 펼치면 창이 지나치게 넓어진다.
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.archiveExportBody(l10n.archiveSourceEdits(s.edits, formatBytes(s.bytes)))),
            const SizedBox(height: AppSpacing.sm),
            CheckboxListTile(
              key: const ValueKey('archiveIncludeSource'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _include && s.exists,
              onChanged: s.exists ? (v) => setState(() => _include = v ?? false) : null,
              title: Text(s.exists ? l10n.archiveIncludeSource(formatBytes(sourceBytes)) : l10n.archiveIncludeSourceMissing),
              subtitle: Text(l10n.archiveIncludeSourceHint),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.exportCancel)),
        FilledButton(
          key: const ValueKey('archiveExportConfirm'),
          onPressed: () => Navigator.of(context).pop(_include && s.exists),
          child: Text(l10n.archiveExportAction),
        ),
      ],
    );
  }
}
