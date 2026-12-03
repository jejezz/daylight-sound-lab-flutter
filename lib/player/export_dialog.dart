import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// 내보내기 창에서 고른 것.
@immutable
class ExportChoice {
  const ExportChoice({required this.selectionOnly, required this.bits, required this.denoise});

  /// 선택 구간만 (아니면 파일 전체).
  final bool selectionOnly;

  /// 16, 24, 32(float).
  final int bits;

  /// 노이즈 감소를 적용한다.
  final bool denoise;
}

/// 내보낼 범위·형식·노이즈 감소를 고르는 창. 취소하면 null.
/// [selectionLabel]이 null이면 선택 구간이 없는 것이고, [noiseActive]가 거짓이면 노이즈 감소 항목을 보이지 않는다.
Future<ExportChoice?> showExportDialog(
  BuildContext context, {
  required String? selectionLabel,
  required bool noiseActive,
}) {
  return showDialog<ExportChoice>(
    context: context,
    builder: (_) => _ExportDialog(selectionLabel: selectionLabel, noiseActive: noiseActive),
  );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.selectionLabel, required this.noiseActive});

  final String? selectionLabel;
  final bool noiseActive;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  late bool _selectionOnly = widget.selectionLabel != null;
  int _bits = 24;
  late bool _denoise = widget.noiseActive;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final hint = switch (_bits) { 16 => l10n.exportHint16, 24 => l10n.exportHint24, _ => l10n.exportHint32 };
    return AlertDialog(
      title: Text(l10n.exportTitle),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.exportScope, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<bool>(
              key: const ValueKey('exportScope'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, label: Text(l10n.exportScopeAll)),
                ButtonSegment(value: true, label: Text(l10n.exportScopeSelection), enabled: widget.selectionLabel != null),
              ],
              selected: {_selectionOnly},
              onSelectionChanged: (v) => setState(() => _selectionOnly = v.first),
            ),
            if (widget.selectionLabel != null && _selectionOnly)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(widget.selectionLabel!, key: const ValueKey('exportSelectionLabel'), style: muted),
              ),
            const SizedBox(height: AppSpacing.lg),
            Text(l10n.exportFormat, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<int>(
              key: const ValueKey('exportBits'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 16, label: Text(l10n.exportBits16)),
                ButtonSegment(value: 24, label: Text(l10n.exportBits24)),
                ButtonSegment(value: 32, label: Text(l10n.exportBits32)),
              ],
              selected: {_bits},
              onSelectionChanged: (v) => setState(() => _bits = v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(hint, style: muted),
            ),
            if (widget.noiseActive) ...[
              const SizedBox(height: AppSpacing.md),
              CheckboxListTile(
                key: const ValueKey('exportDenoise'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(l10n.exportDenoise),
                value: _denoise,
                onChanged: (v) => setState(() => _denoise = v ?? false),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.exportCancel)),
        FilledButton(
          key: const ValueKey('exportConfirm'),
          onPressed: () => Navigator.of(context).pop(
            ExportChoice(selectionOnly: _selectionOnly && widget.selectionLabel != null, bits: _bits, denoise: widget.noiseActive && _denoise),
          ),
          child: Text(l10n.exportAction),
        ),
      ],
    );
  }
}
