import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'filter_model.dart';
import 'user_presets.dart';

String filterName(AppLocalizations l10n, FilterKind k) => switch (k) {
  FilterKind.dcRemove => l10n.filterDcRemove,
  FilterKind.aiDenoise => l10n.filterAiDenoise,
  FilterKind.gain => l10n.filterGain,
  FilterKind.highPass => l10n.filterHighPass,
  FilterKind.lowPass => l10n.filterLowPass,
  FilterKind.bandPass => l10n.filterBandPass,
  FilterKind.notch => l10n.filterNotch,
  FilterKind.peak => l10n.filterPeak,
  FilterKind.lowShelf => l10n.filterLowShelf,
  FilterKind.highShelf => l10n.filterHighShelf,
  FilterKind.tilt => l10n.filterTilt,
  FilterKind.deEsser => l10n.filterDeEsser,
  FilterKind.humRemove => l10n.filterHumRemove,
  FilterKind.gate => l10n.filterGate,
  FilterKind.compressor => l10n.filterCompressor,
  FilterKind.limiter => l10n.filterLimiter,
  FilterKind.normalizePeak => l10n.filterNormalizePeak,
  FilterKind.normalizeLoudness => l10n.filterNormalizeLoudness,
  FilterKind.fade => l10n.filterFade,
};

/// 기록에 적는 짧은 이름 (괄호 설명 없이): "하이패스", "컴프레서".
String filterShortName(AppLocalizations l10n, FilterKind k) => filterName(l10n, k).split(' (').first;

/// 기록·요약에 적는 한 단계: "하이패스 80 Hz · 24 dB/oct" (값이 없는 단계는 이름만).
String stageLabel(AppLocalizations l10n, FilterStage st) =>
    [filterShortName(l10n, st.kind), st.summary].where((s) => s.isNotEmpty).join(' ');

String _paramLabel(AppLocalizations l10n, String key) => switch (key) {
  'freq' => l10n.paramFreq,
  'order' => l10n.paramOrder,
  'q' => l10n.paramQ,
  'gain' => l10n.paramGain,
  'threshold' => l10n.paramThreshold,
  'ratio' => l10n.paramRatio,
  'attack' => l10n.paramAttack,
  'release' => l10n.paramRelease,
  'knee' => l10n.paramKnee,
  'makeup' => l10n.paramMakeup,
  'ceiling' => l10n.paramCeiling,
  'reduction' => l10n.paramReduction,
  'amount' => l10n.paramAmount,
  'harmonics' => l10n.paramHarmonics,
  'hold' => l10n.paramHold,
  'target' => l10n.paramTarget,
  'in' => l10n.paramFadeIn,
  'out' => l10n.paramFadeOut,
  _ => key,
};

/// 프리셋 이름: 기본 프리셋은 번역하고, 내가 만든 것은 이름 그대로.
String presetName(AppLocalizations l10n, FilterPreset p) => switch (p.id) {
  'voice' => l10n.presetVoice,
  'hum50' => l10n.presetHum50,
  'hum60' => l10n.presetHum60,
  'radio' => l10n.presetRadio,
  'muffled' => l10n.presetMuffled,
  'level' => l10n.presetLevel,
  'podcast' => l10n.presetPodcast,
  'voiceEnhance' => l10n.presetVoiceEnhance,
  'voiceAi' => l10n.presetVoiceAi,
  _ => p.id,
};

/// 프리셋 칸: 기본 프리셋 칩과 내가 만든 프리셋 칩, 현재 설정 저장 단추.
class PresetsSection extends StatelessWidget {
  const PresetsSection({super.key, required this.userPresets, required this.onPreset, required this.onSave});

  final UserPresets userPresets;
  final ValueChanged<FilterPreset> onPreset;

  /// 이름을 받아 현재 설정을 저장하라고 알린다.
  final ValueChanged<String> onSave;

  Future<void> _askName(BuildContext context) async {
    final name = await showDialog<String>(context: context, builder: (_) => const _PresetNameDialog());
    if (name != null && name.trim().isNotEmpty) onSave(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListenableBuilder(
      listenable: userPresets,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.presetHint, style: muted),
          const SizedBox(height: AppSpacing.sm),
          Text(l10n.presetsBuiltIn, style: theme.textTheme.labelMedium),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final p in filterPresets)
                ActionChip(key: ValueKey('preset_${p.id}'), label: Text(presetName(l10n, p)), onPressed: () => onPreset(p)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(l10n.presetsYours, style: theme.textTheme.labelMedium),
          const SizedBox(height: AppSpacing.xs),
          if (userPresets.presets.isEmpty)
            Text(l10n.presetsEmpty, key: const ValueKey('presetsEmpty'), style: muted)
          else
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final p in userPresets.presets)
                  InputChip(
                    key: ValueKey('userPreset_${p.id}'),
                    label: Text(p.id),
                    deleteButtonTooltipMessage: l10n.presetDelete,
                    onPressed: () => onPreset(p),
                    onDeleted: () => userPresets.delete(p.id),
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            key: const ValueKey('presetSave'),
            icon: const AppIcon(AppIcons.add, size: 18),
            label: Text(l10n.presetSave),
            onPressed: () => _askName(context),
          ),
        ],
      ),
    );
  }
}

/// 프리셋 이름을 묻는 창. 입력 칸의 컨트롤러는 창이 닫히는 애니메이션이 끝날 때까지 살아 있어야 하므로 창이 쥔다.
class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog();

  @override
  State<_PresetNameDialog> createState() => _PresetNameDialogState();
}

class _PresetNameDialogState extends State<_PresetNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.presetSave),
      content: TextField(
        key: const ValueKey('presetName'),
        controller: _controller,
        autofocus: true,
        maxLength: UserPresets.maxNameLength,
        decoration: InputDecoration(labelText: l10n.presetNameLabel),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.exportCancel)),
        FilledButton(
          key: const ValueKey('presetNameConfirm'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.presetSaveAction),
        ),
      ],
    );
  }
}

/// 필터 칸: 노이즈 억제 + 단계별 켬/끔과 값. 순서는 고정(노이즈 → 게인 → EQ → 컴프레서 → 리미터)이다.
class FiltersSection extends StatelessWidget {
  const FiltersSection({
    super.key,
    required this.settings,
    required this.noiseOn,
    required this.noiseStrength,
    required this.noiseBusy,
    required this.onNoise,
    required this.onNoiseStrength,
    required this.onNoiseStrengthEnd,
    this.noiseStatus,
    this.onDetectHum,
  });

  /// 험 기본 주파수를 파일에서 찾는다 (null이면 [자동으로 찾기]를 숨긴다). 답이 null이면 뚜렷한 험이 없다.
  final Future<double?> Function()? onDetectHum;

  final FilterSettings settings;
  final bool noiseOn;
  final double noiseStrength;

  /// 노이즈 프로파일을 재는 중.
  final bool noiseBusy;
  final ValueChanged<bool> onNoise;
  final ValueChanged<double> onNoiseStrength;

  /// 강도 슬라이더를 놓았을 때 (재생 소리에 한 번만 다시 건다).
  final ValueChanged<double> onNoiseStrengthEnd;

  /// 노이즈 줄 아래에 늘 보이는 상태: 재는 중 · 오류 · 선택 구간 기준([자동으로]).
  final Widget? noiseStatus;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StageTile(
            id: 'noise',
            title: l10n.filterNoise,
            summary: noiseOn ? '${(noiseStrength * 100).round()}%' : null,
            enabled: noiseOn,
            busy: noiseBusy,
            switchKey: const ValueKey('noiseSwitch'),
            onEnabled: noiseBusy ? null : onNoise,
            extra: noiseStatus,
            body: [
              _StageHint(key: const ValueKey('noiseHint'), text: l10n.filterNoiseHint),
              _SliderRow(
                key: const ValueKey('noiseStrength'),
                label: l10n.paramStrength,
                valueText: '${(noiseStrength * 100).round()}%',
                position: noiseStrength,
                onChanged: noiseOn ? onNoiseStrength : null,
                onChangeEnd: noiseOn && !noiseBusy ? onNoiseStrengthEnd : null,
              ),
            ],
          ),
          for (final k in FilterKind.values)
            if (!k.isEffect) _kindTile(l10n, settings, k, onDetectHum: onDetectHum),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const ValueKey('filterReset'),
              onPressed: () {
                settings.reset();
                if (noiseOn) onNoise(false);
              },
              child: Text(l10n.filterReset),
            ),
          ),
        ],
      ),
    );
  }
}

/// 이펙트 칸: 정규화(피크·음량, 둘 중 하나)와 페이드 인·아웃. 파일 전체를 재야 하므로 미리듣기로는 들리지 않고
/// [변경 저장]·내보내기에서만 걸린다.
class EffectsSection extends StatelessWidget {
  const EffectsSection({super.key, required this.settings, this.preview = false});

  final FilterSettings settings;

  /// 미리듣기가 켜져 있으면 안내를 강조한다 (들리는 소리에 이펙트가 빠져 있다).
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (preview) ...[AppIcon(AppIcons.listen, size: 16, color: scheme.tertiary), const SizedBox(width: AppSpacing.xs)],
              Expanded(
                child: Text(
                  preview ? l10n.effectsPreviewHint : l10n.effectsHint,
                  key: const ValueKey('effectsHint'),
                  style: theme.textTheme.bodySmall?.copyWith(color: preview ? scheme.tertiary : scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final k in FilterKind.values)
            if (k.isEffect) _kindTile(l10n, settings, k),
        ],
      ),
    );
  }
}

Widget _kindTile(AppLocalizations l10n, FilterSettings settings, FilterKind k, {Future<double?> Function()? onDetectHum}) =>
    _StageTile(
  id: k.name,
  title: filterName(l10n, k),
  summary: settings.isEnabled(k) && filterParams[k]!.isNotEmpty
      ? FilterStage(k, {for (final p in filterParams[k]!) p.key: settings.value(k, p.key)}).summary
      : null,
  enabled: settings.isEnabled(k),
  onEnabled: (v) => settings.setEnabled(k, v),
  body: [
    if (k == FilterKind.dcRemove) _StageHint(key: const ValueKey('dcRemoveHint'), text: l10n.filterDcRemoveHint),
    if (k == FilterKind.aiDenoise) _StageHint(key: const ValueKey('aiDenoiseHint'), text: l10n.filterAiDenoiseHint),
    if (k == FilterKind.humRemove && onDetectHum != null) _HumDetect(settings: settings, detect: onDetectHum),
    if (k == FilterKind.gate) _StageHint(key: const ValueKey('gateHint'), text: l10n.filterGateHint),
    if (k == FilterKind.limiter) _StageHint(key: const ValueKey('limiterHint'), text: l10n.filterLimiterHint),
    if (k == FilterKind.normalizeLoudness)
      _StageHint(key: const ValueKey('normalizeLoudnessHint'), text: l10n.normalizeLoudnessHint),
    for (final spec in filterParams[k]!)
      _SliderRow(
        key: ValueKey('param_${k.name}_${spec.key}'),
        label: _paramLabel(l10n, spec.key),
        valueText: spec.format(settings.value(k, spec.key)),
        position: spec.toUnit(settings.value(k, spec.key)),
        divisions: switch (spec.unit) {
          ParamUnit.order => 3,
          ParamUnit.count => (spec.max - spec.min).round(),
          _ => null,
        },
        onChanged: (t) => settings.setValue(k, spec.key, spec.fromUnit(t)),
      ),
  ],
);

class _StageTile extends StatefulWidget {
  _StageTile({
    required this.id,
    required this.title,
    required this.summary,
    required this.enabled,
    required this.onEnabled,
    required this.body,
    this.busy = false,
    this.switchKey,
    this.extra,
  }) : super(key: ValueKey('stage_$id'));

  final Key? switchKey;

  /// 접혀 있어도 머리줄 아래에 보이는 줄 (상태 안내 등).
  final Widget? extra;

  final String id;
  final String title;
  final String? summary;
  final bool enabled;
  final bool busy;

  /// null이면 스위치를 잠근다 (재는 중).
  final ValueChanged<bool>? onEnabled;
  final List<Widget> body;

  @override
  State<_StageTile> createState() => _StageTileState();
}

class _StageTileState extends State<_StageTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Transform.scale(
                scale: 0.8,
                child: Switch(
                  key: widget.switchKey ?? ValueKey('stage_${widget.id}_switch'),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  value: widget.enabled,
                  onChanged: widget.onEnabled,
                ),
              ),
              Expanded(
                child: InkWell(
                  key: ValueKey('stage_${widget.id}_open'),
                  onTap: () => setState(() => _open = !_open),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.title, style: theme.textTheme.bodyMedium, overflow: TextOverflow.ellipsis),
                              if (widget.summary != null)
                                Text(
                                  widget.summary!,
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        if (widget.busy) const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                        AppIcon(_open ? AppIcons.chevronDown : AppIcons.chevronRight, size: 16, color: scheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (widget.extra != null)
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.md, bottom: AppSpacing.sm),
              child: widget.extra,
            ),
          if (_open)
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.md, bottom: AppSpacing.sm),
              child: Column(children: widget.body),
            ),
        ],
      ),
    );
  }
}

/// 험 제거의 [자동으로 찾기]: 파일에서 기본 주파수를 재서 넣는다.
class _HumDetect extends StatefulWidget {
  const _HumDetect({required this.settings, required this.detect});

  final FilterSettings settings;
  final Future<double?> Function() detect;

  @override
  State<_HumDetect> createState() => _HumDetectState();
}

class _HumDetectState extends State<_HumDetect> {
  bool _busy = false;

  /// 지난 결과: null이면 아직 안 잼, NaN이면 뚜렷한 험이 없었음.
  double? _found;
  bool _failed = false;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    double? hz;
    var failed = false;
    try {
      hz = await widget.detect();
    } on Exception {
      failed = true;
    }
    if (!mounted) return;
    if (hz != null) {
      widget.settings.setValue(FilterKind.humRemove, 'freq', hz);
    }
    setState(() {
      _busy = false;
      _failed = failed;
      _found = hz ?? double.nan;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final found = _found;
    final status = _busy
        ? l10n.humDetecting
        : _failed
        ? l10n.humDetectFailed
        : found == null
        ? l10n.humDetectHint
        : found.isNaN
        ? l10n.humNotFound
        : l10n.humFound(filterParams[FilterKind.humRemove]!.first.format(found));
    return Row(
      children: [
        Expanded(
          child: Text(
            status,
            key: const ValueKey('humStatus'),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        TextButton(
          key: const ValueKey('humDetect'),
          onPressed: _busy ? null : _run,
          child: Text(l10n.humDetect),
        ),
      ],
    );
  }
}

/// 단계를 펼쳤을 때 값 위에 보이는 설명.
class _StageHint extends StatelessWidget {
  const _StageHint({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    super.key,
    required this.label,
    required this.valueText,
    required this.position,
    required this.onChanged,
    this.onChangeEnd,
    this.divisions,
  });

  final String label, valueText;

  /// 0..1.
  final double position;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(label, style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 2, overlayShape: SliderComponentShape.noOverlay),
            child: Slider(value: position.clamp(0.0, 1.0), divisions: divisions, onChanged: onChanged, onChangeEnd: onChangeEnd),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(
            valueText,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }
}

/// 독 아래쪽의 [변경 저장] 단추. 반영하는 동안은 진행률과 [중지]로 바뀐다.
class ApplyFooter extends StatelessWidget {
  const ApplyFooter({super.key, required this.onApply, required this.progress, required this.onStop, this.preview = false, this.onPreview});

  final VoidCallback onApply;

  /// 반영 중이면 진행률(0..1), 아니면 null.
  final ValueListenable<double>? progress;
  final VoidCallback onStop;

  /// 필터 미리듣기: 켜져 있으면 재생에 지금 필터 값이 바로 걸린다. [onPreview]가 null이면 스위치를 보이지 않는다.
  final bool preview;
  final ValueChanged<bool>? onPreview;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onPreview != null) ...[
            Row(
              children: [
                AppIcon(AppIcons.listen, size: 18, color: preview ? scheme.primary : scheme.onSurfaceVariant),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.filterPreview, style: theme.textTheme.titleSmall),
                      Text(preview ? l10n.filterPreviewOn : l10n.filterPreviewHint, style: muted),
                    ],
                  ),
                ),
                Switch(key: const ValueKey('filterPreview'), value: preview, onChanged: progress == null ? onPreview : null),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (progress == null) ...[
            FilledButton(key: const ValueKey('filterApply'), onPressed: onApply, child: Text(l10n.filterApply)),
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.filterApplyHint, style: muted),
          ] else
            ValueListenableBuilder<double>(
              valueListenable: progress!,
              builder: (context, v, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(l10n.filterApplying((v * 100).floor()), key: const ValueKey('filterProgress'))),
                      TextButton(key: const ValueKey('filterStop'), onPressed: onStop, child: Text(l10n.playerExportStop)),
                    ],
                  ),
                  LinearProgressIndicator(value: v > 0 ? v : null),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
