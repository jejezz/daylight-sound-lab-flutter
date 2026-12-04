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
  insertSilence,

  /// 맨 앞·맨 뒤의 무음을 찾아 자른다 (파일 전체에서).
  trimSilence,

  /// 일정 길이보다 긴 무음을 모두 찾아 줄인다 (파일 전체에서).
  shortenSilence;

  bool get needsSelection => this == cut || this == keep || this == silence;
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
    SegmentEdit.trimSilence => AppIcons.editTrimSilence,
    SegmentEdit.shortenSilence => AppIcons.editShortenSilence,
  };

  static String nameOf(AppLocalizations l10n, SegmentEdit e) => switch (e) {
    SegmentEdit.cut => l10n.editCut,
    SegmentEdit.keep => l10n.editKeep,
    SegmentEdit.silence => l10n.editSilence,
    SegmentEdit.insertSilence => l10n.editInsertSilence,
    SegmentEdit.trimSilence => l10n.editTrimSilence,
    SegmentEdit.shortenSilence => l10n.editShortenSilence,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final onEdit = this.onEdit;
    return MenuAnchor(
      menuChildren: [
        for (final e in SegmentEdit.values) ...[
          // 파일 전체에서 무음을 찾는 두 항목은 선을 그어 나눈다.
          if (e == SegmentEdit.trimSilence) const Divider(height: 1),
          MenuItemButton(
            key: ValueKey('segmentEdit_${e.name}'),
            leadingIcon: AppIcon(iconOf(e), size: 18),
            // 잘라내기는 Delete 키로도 된다 (재생 화면의 단축키).
            shortcut: e == SegmentEdit.cut ? const SingleActivator(LogicalKeyboardKey.delete) : null,
            onPressed: onEdit == null || (e.needsSelection && !hasSelection) ? null : () => onEdit(e),
            child: Text(nameOf(l10n, e)),
          ),
        ],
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

/// 무음 정리 설정. 앞뒤 자르기는 [thresholdDb]·[padSec], 긴 무음 줄이기는 [thresholdDb]·[longerSec]·[keepSec]를 쓴다.
@immutable
class SilenceParams {
  const SilenceParams({this.thresholdDb = -45, this.padSec = 0.1, this.longerSec = 1.0, this.keepSec = 0.5});

  final double thresholdDb;
  final double padSec;
  final double longerSec;
  final double keepSec;
}

/// 권장 문턱 (dBFS, 정수): 바닥 잡음보다 6 dB 위, 단 보통 소리보다 10 dB 아래까지만 (말소리를 무음으로 보지 않게). −90..−10.
double suggestedSilenceThreshold(double floorDb, double medianDb) {
  final t = (floorDb + 6).clamp(double.negativeInfinity, medianDb - 10);
  return t.clamp(-90.0, -10.0).roundToDouble();
}

/// dB 값을 화면 글자로 ("−45").
String formatDb(double db) => '${db < -0.05 ? '−' : ''}${db.abs().toStringAsFixed(0)}';

/// 무음 정리 설정을 묻는다 ([shorten]이면 긴 무음 줄이기, 아니면 앞뒤 자르기). 취소하면 null.
/// [floorDb]·[medianDb]는 지금 소리의 음량 분포(파형을 잴 때 함께 잰 값)이고, 있으면 창 위에 보이며 권장 문턱을 넣는 단추를 준다.
/// [levelsPending]이면 아직 재는 중이라고 알린다.
Future<SilenceParams?> showSilenceDialog(
  BuildContext context, {
  required bool shorten,
  required SilenceParams initial,
  double? floorDb,
  double? medianDb,
  bool levelsPending = false,
}) {
  return showDialog<SilenceParams>(
    context: context,
    builder: (_) =>
        _SilenceDialog(shorten: shorten, initial: initial, floorDb: floorDb, medianDb: medianDb, levelsPending: levelsPending),
  );
}

class _SilenceDialog extends StatefulWidget {
  const _SilenceDialog({required this.shorten, required this.initial, this.floorDb, this.medianDb, this.levelsPending = false});

  final bool shorten;
  final SilenceParams initial;
  final double? floorDb, medianDb;
  final bool levelsPending;

  @override
  State<_SilenceDialog> createState() => _SilenceDialogState();
}

class _SilenceDialogState extends State<_SilenceDialog> {
  late final _threshold = TextEditingController(text: _fmt(widget.initial.thresholdDb));
  late final _pad = TextEditingController(text: _fmt(widget.initial.padSec));
  late final _longer = TextEditingController(text: _fmt(widget.initial.longerSec));
  late final _keep = TextEditingController(text: _fmt(widget.initial.keepSec));
  bool _invalid = false;

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(v.abs() < 10 ? 1 : 0) : '$v';

  static double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.').replaceAll('−', '-'));

  SilenceParams? get _value {
    final t = _num(_threshold), pad = _num(_pad), longer = _num(_longer), keep = _num(_keep);
    if (t == null || t < -90 || t > -10) return null;
    if (widget.shorten) {
      if (longer == null || keep == null || longer <= 0 || longer > 60 || keep < 0 || keep >= longer) return null;
    } else if (pad == null || pad < 0 || pad > 60) {
      return null;
    }
    final i = widget.initial;
    return SilenceParams(thresholdDb: t, padSec: pad ?? i.padSec, longerSec: longer ?? i.longerSec, keepSec: keep ?? i.keepSec);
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
    for (final c in [_threshold, _pad, _longer, _keep]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(String key, String label, TextEditingController c, String unit) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: TextField(
      key: ValueKey(key),
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(labelText: label, suffixText: unit),
      onChanged: (_) {
        if (_invalid) setState(() => _invalid = false);
      },
      onSubmitted: (_) => _submit(),
    ),
  );

  /// 창 위의 음량 분포 줄과 [권장 넣기] 단추 (모르면 아무것도 없다).
  List<Widget> _levels(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final floor = widget.floorDb, median = widget.medianDb;
    if (floor == null || median == null) {
      if (!widget.levelsPending) return const [];
      return [
        Text(l10n.silenceLevelsPending, key: const ValueKey('silenceLevelsPending'), style: muted),
        const SizedBox(height: AppSpacing.md),
      ];
    }
    final suggested = suggestedSilenceThreshold(floor, median);
    return [
      Text(l10n.silenceLevels(formatDb(floor), formatDb(median)), key: const ValueKey('silenceLevels'), style: muted),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey('silenceUseSuggested'),
          onPressed: () => setState(() {
            _threshold.text = _fmt(suggested);
            _invalid = false;
          }),
          child: Text(l10n.silenceUseSuggested(formatDb(suggested))),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = l10n.insertSilenceSeconds;
    return AlertDialog(
      title: Text(widget.shorten ? l10n.silenceShortenTitle : l10n.silenceTrimTitle),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._levels(context, l10n),
            _field('silenceThreshold', l10n.silenceThreshold, _threshold, 'dBFS'),
            if (widget.shorten) ...[
              _field('silenceLonger', l10n.silenceLonger, _longer, s),
              _field('silenceKeep', l10n.silenceKeep, _keep, s),
            ] else
              _field('silencePad', l10n.silencePad, _pad, s),
            if (_invalid)
              Text(
                l10n.silenceInvalid,
                key: const ValueKey('silenceInvalid'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.exportCancel)),
        FilledButton(key: const ValueKey('silenceConfirm'), onPressed: _submit, child: Text(l10n.silenceConfirm)),
      ],
    );
  }
}
