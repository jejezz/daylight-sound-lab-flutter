import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// 단축키 도움말 창을 연다 (F1 · 탭 줄의 키보드 단추).
Future<void> showShortcutsDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const ShortcutsDialog());

/// 한 줄: 키 조합(여러 조합은 `/`로 구분) + 설명.
class _Row {
  const _Row(this.keys, this.label);
  final List<String> keys;
  final String label;
}

class _Group {
  const _Group(this.title, this.rows);
  final String title;
  final List<_Row> rows;
}

/// 키보드·마우스 조작을 한곳에 보이는 표. 실제 바인딩은 각 화면에 있으니 바꾸면 여기도 고친다.
class ShortcutsDialog extends StatelessWidget {
  const ShortcutsDialog({super.key, this.mac});

  /// 테스트에서 플랫폼을 고정한다. null이면 실행 중인 플랫폼.
  final bool? mac;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isMac = mac ?? defaultTargetPlatform == TargetPlatform.macOS;
    final mod = isMac ? '⌘' : 'Ctrl';
    final groups = [
      _Group(l10n.shortcutsGroupApp, [
        _Row(['$mod+O'], l10n.scOpen),
        _Row(['$mod+R'], l10n.scRecord),
        _Row(['$mod+B'], l10n.scBatch),
        _Row(['$mod+,'], l10n.scSettings),
        _Row(['F1'], l10n.scShortcuts),
        _Row(['$mod+W'], l10n.scCloseTab),
        _Row(['Ctrl+Tab'], l10n.scNextTab),
        _Row(['Ctrl+Shift+Tab'], l10n.scPrevTab),
        _Row(['Esc'], l10n.scHome),
      ]),
      _Group(l10n.shortcutsGroupPlay, [
        _Row(['Space'], l10n.scPlayPause),
        _Row(['←'], l10n.scBack5),
        _Row(['→'], l10n.scFwd5),
        _Row(['Home'], l10n.scStart),
        _Row(['['], l10n.scSlower),
        _Row([']'], l10n.scFaster),
      ]),
      _Group(l10n.shortcutsGroupView, [
        _Row([l10n.scWheel], l10n.scZoomTime),
        _Row(['Shift+${l10n.scWheel}'], l10n.scPan),
        _Row(['Alt+${l10n.scWheel}'], l10n.scZoomFreq),
        _Row(['Alt+Shift+${l10n.scWheel}'], l10n.scPanFreq),
        _Row(const [], l10n.scPinch),
        _Row([l10n.scDrag], l10n.scDragPan),
      ]),
      _Group(l10n.shortcutsGroupSelect, [
        _Row(['Shift+${l10n.scDrag}'], l10n.scSelect),
        _Row([l10n.scDragEdge], l10n.scEdge),
        _Row(['Delete'], l10n.scCut),
      ]),
    ];
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.shortcutsTitle),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final g in groups) ...[
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
                  child: Text(g.title, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: scheme.primary)),
                ),
                for (final r in g.rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Text(r.label)),
                        const SizedBox(width: AppSpacing.md),
                        for (final k in r.keys) _Keys(k),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.commonClose))],
    );
  }
}

class _Keys extends StatelessWidget {
  const _Keys(this.combo);
  final String combo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // "Ctrl+Shift+Tab"처럼 +로 이어진 조합은 키마다 칩으로. 키 자체가 '+'·','인 경우는 없다.
    final parts = combo.split('+');
    return Wrap(
      spacing: 3,
      children: [
        for (final p in parts)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Text(p, style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}
