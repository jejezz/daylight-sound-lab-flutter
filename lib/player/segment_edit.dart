import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// 구간 편집 종류. 하나를 고르면 원본 + 새 구간 목록 + 지금 칸의 필터 설정으로 새 변경본을 만든다.
enum SegmentEdit {
  /// 선택 구간을 잘라 내고 나머지를 이어 붙인다.
  cut,

  /// 선택 구간만 남긴다.
  keep,

  /// 선택 구간을 같은 길이의 무음으로 바꾼다.
  silence,

  /// 선택 구간 시작(없으면 재생 위치)에 무음을 끼워 넣는다.
  insertSilence;

  bool get needsSelection => this != insertSilence;
}

/// "구간 편집" 메뉴 단추: 잘라내기 · 선택 구간만 남기기 · 무음으로 바꾸기 · 무음 넣기….
/// 선택이 없으면 앞의 셋은 막힌다. [onEdit]이 null이면(반영 중) 단추 전체가 막힌다.
class SegmentEditMenu extends StatelessWidget {
  const SegmentEditMenu({
    super.key,
    required this.hasSelection,
    required this.onEdit,
    this.label = false,
    this.buttonKey = const ValueKey('selectionEditMenu'),
  });

  /// 단추의 키 (테스트가 찾는다).
  final Key buttonKey;

  final bool hasSelection;
  final ValueChanged<SegmentEdit>? onEdit;

  /// 아이콘 옆에 "구간 편집" 글자를 붙인다 (조작 줄). 아니면 아이콘만 (선택 막대).
  final bool label;

  static AppIconData iconOf(SegmentEdit e) => switch (e) {
    SegmentEdit.cut => AppIcons.editCut,
    SegmentEdit.keep => AppIcons.editKeep,
    SegmentEdit.silence => AppIcons.editSilence,
    SegmentEdit.insertSilence => AppIcons.editInsertSilence,
  };

  static String nameOf(AppLocalizations l10n, SegmentEdit e) => switch (e) {
    SegmentEdit.cut => l10n.editCut,
    SegmentEdit.keep => l10n.editKeep,
    SegmentEdit.silence => l10n.editSilence,
    SegmentEdit.insertSilence => l10n.editInsertSilence,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final onEdit = this.onEdit;
    return MenuAnchor(
      menuChildren: [
        for (final e in SegmentEdit.values)
          MenuItemButton(
            key: ValueKey('segmentEdit_${e.name}'),
            leadingIcon: AppIcon(iconOf(e), size: 18),
            // 잘라내기는 Delete 키로도 된다 (재생 화면의 단축키).
            shortcut: e == SegmentEdit.cut ? const SingleActivator(LogicalKeyboardKey.delete) : null,
            onPressed: onEdit == null || (e.needsSelection && !hasSelection) ? null : () => onEdit(e),
            child: Text(nameOf(l10n, e)),
          ),
      ],
      builder: (context, menu, _) {
        void toggle() => menu.isOpen ? menu.close() : menu.open();
        if (label) {
          return TextButton.icon(
            key: buttonKey,
            icon: const AppIcon(AppIcons.editCut, size: 18),
            label: Text(l10n.editMenu),
            onPressed: onEdit == null ? null : toggle,
          );
        }
        return IconButton(
          key: buttonKey,
          tooltip: l10n.editMenu,
          visualDensity: VisualDensity.compact,
          icon: const AppIcon(AppIcons.editCut),
          onPressed: onEdit == null ? null : toggle,
        );
      },
    );
  }
}

/// 무음 길이(초)를 묻는다. [at]은 넣을 위치를 보이는 글자다. 취소하면 null.
Future<double?> showInsertSilenceDialog(BuildContext context, {required String at, double initial = 1.0}) {
  return showDialog<double>(
    context: context,
    builder: (_) => _InsertSilenceDialog(at: at, initial: initial),
  );
}

class _InsertSilenceDialog extends StatefulWidget {
  const _InsertSilenceDialog({required this.at, required this.initial});

  final String at;
  final double initial;

  @override
  State<_InsertSilenceDialog> createState() => _InsertSilenceDialogState();
}

class _InsertSilenceDialogState extends State<_InsertSilenceDialog> {
  static const minSec = 0.01, maxSec = 600.0;

  late final _text = TextEditingController(text: _format(widget.initial));
  bool _invalid = false;

  static String _format(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : '$v';

  double? get _value {
    final v = double.tryParse(_text.text.trim().replaceAll(',', '.'));
    return v != null && v >= minSec && v <= maxSec ? v : null;
  }

  void _submit() {
    final v = _value;
    if (v == null) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.insertSilenceTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.insertSilenceBody(widget.at)),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: 160,
            child: TextField(
              key: const ValueKey('insertSilenceSeconds'),
              controller: _text,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(suffixText: l10n.insertSilenceSeconds, errorText: _invalid ? l10n.insertSilenceInvalid : null),
              onChanged: (_) {
                if (_invalid) setState(() => _invalid = false);
              },
              onSubmitted: (_) => _submit(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.exportCancel)),
        FilledButton(key: const ValueKey('insertSilenceConfirm'), onPressed: _submit, child: Text(l10n.insertSilenceConfirm)),
      ],
    );
  }
}
