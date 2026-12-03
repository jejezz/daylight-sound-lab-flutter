import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import 'audio_engine.dart';

/// 내보내기 창에서 고른 것.
@immutable
class ExportChoice {
  const ExportChoice({
    required this.selectionOnly,
    required this.format,
    required this.bits,
    required this.sampleRate,
    required this.denoise,
  });

  /// 선택 구간만 (아니면 파일 전체).
  final bool selectionOnly;

  final ExportFormat format;

  /// WAV는 16·24·32(float), FLAC은 16·24.
  final int bits;

  /// 출력 샘플레이트(Hz). 0이면 원본 그대로.
  final int sampleRate;

  /// 노이즈 감소를 적용한다.
  final bool denoise;
}

/// 내보낼 범위·형식·노이즈 감소를 고르는 창. 취소하면 null.
/// [selectionLabel]이 null이면 선택 구간이 없는 것이고, [noiseActive]가 거짓이면 노이즈 감소 항목을 보이지 않는다.
Future<ExportChoice?> showExportDialog(
  BuildContext context, {
  required String? selectionLabel,
  required bool noiseActive,
  int? sourceRate,
}) {
  return showDialog<ExportChoice>(
    context: context,
    builder: (_) => _ExportDialog(selectionLabel: selectionLabel, noiseActive: noiseActive, sourceRate: sourceRate),
  );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.selectionLabel, required this.noiseActive, required this.sourceRate});

  final String? selectionLabel;
  final bool noiseActive;
  final int? sourceRate;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  late bool _selectionOnly = widget.selectionLabel != null;
  ExportFormat _format = ExportFormat.wav;
  int _bits = 24;
  int _rate = 0;
  late bool _denoise = widget.noiseActive;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final hint = switch (_bits) { 16 => l10n.exportHint16, 24 => l10n.exportHint24, _ => l10n.exportHint32 };
    final src = widget.sourceRate;
    return AlertDialog(
      title: Text(l10n.exportTitle),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                text: l10n.exportScope,
                children: [
                  TextSpan(
                    text: '  ·  ${widget.selectionLabel != null ? l10n.exportScopeHas : l10n.exportScopeNone}',
                    style: muted,
                  ),
                ],
              ),
              key: const ValueKey('exportScopeTitle'),
              style: theme.textTheme.titleSmall,
            ),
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
            SegmentedButton<ExportFormat>(
              key: const ValueKey('exportFormat'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: ExportFormat.wav, label: Text(l10n.exportFormatWav)),
                ButtonSegment(value: ExportFormat.flac, label: Text(l10n.exportFormatFlac)),
              ],
              selected: {_format},
              onSelectionChanged: (v) => setState(() {
                _format = v.first;
                // FLAC에는 32비트 float가 없다.
                if (_format == ExportFormat.flac && _bits == 32) _bits = 24;
              }),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(l10n.exportFlacHint, key: const ValueKey('exportFlacHint'), style: muted),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(l10n.exportBitDepth, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<int>(
              key: const ValueKey('exportBits'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 16, label: Text(l10n.exportBits16)),
                ButtonSegment(value: 24, label: Text(l10n.exportBits24)),
                if (_format == ExportFormat.wav) ButtonSegment(value: 32, label: Text(l10n.exportBits32)),
              ],
              selected: {_bits},
              onSelectionChanged: (v) => setState(() => _bits = v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(hint, style: muted),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text.rich(
              TextSpan(
                text: l10n.exportRate,
                children: [
                  if (src != null)
                    TextSpan(
                      text: '  ·  ${l10n.exportRateCurrent(_kHz(src))}',
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
              key: const ValueKey('exportRateTitle'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<int>(
              key: const ValueKey('exportRate'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 0, label: Text(l10n.exportRateOriginal)),
                for (final r in _rates) ButtonSegment(value: r, label: Text('${_kHz(r)} kHz')),
              ],
              selected: {_rate},
              onSelectionChanged: (v) => setState(() => _rate = v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(l10n.exportRateHint, key: const ValueKey('exportRateHint'), style: muted),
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
            ExportChoice(
              selectionOnly: _selectionOnly && widget.selectionLabel != null,
              format: _format,
              bits: _bits,
              sampleRate: _rate,
              denoise: widget.noiseActive && _denoise,
            ),
          ),
          child: Text(l10n.exportAction),
        ),
      ],
    );
  }
}

const _rates = [44100, 48000, 96000];

/// 44100 → "44.1", 48000 → "48".
String _kHz(int hz) {
  final k = hz / 1000;
  return k == k.roundToDouble() ? k.round().toString() : k.toStringAsFixed(1);
}
