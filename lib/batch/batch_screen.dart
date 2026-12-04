import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../home/file_history.dart';
import '../home/home_screen.dart' show openableAudio, shortFolder;
import '../home/reveal_file.dart';
import '../l10n/app_localizations.dart';
import '../player/audio_engine.dart';
import '../player/export_dialog.dart' show exportRates, formatKHz;
import '../player/filter_model.dart';
import '../player/filter_panel.dart' show filterShortName, presetName;
import '../player/loudness_info.dart';
import '../player/user_presets.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../window/focus_tint.dart';
import 'batch_runner.dart';
import 'batch_settings.dart';

/// 오디오 파일 여러 개를 고르는 운영체제 창 (테스트에서 바꾼다).
Future<List<String>> pickBatchFiles(String label) async => [
  for (final f in await openFiles(
    acceptedTypeGroups: [
      XTypeGroup(label: label, extensions: kAudioExtensions.toList()),
    ],
  ))
    f.path,
];

/// 결과를 모을 폴더를 고르는 창.
Future<String?> pickBatchFolder(String? initial) =>
    getDirectoryPath(initialDirectory: initial);

/// 여러 파일 한꺼번에 처리: 파일 목록(놓기·고르기) + 프리셋 하나(필터·이펙트·노이즈 억제) + 형식·저장 위치 → 차례로 내보낸다.
/// 끝난 파일마다 만든 파일의 통합 음량·트루 피크를 보여 같은 프리셋이 파일마다 어떻게 나왔는지 견줄 수 있다.
class BatchScreen extends StatefulWidget {
  const BatchScreen({
    super.key,
    required this.engine,
    this.settings,
    this.userPresets,
    this.initialFiles = const [],
    this.pickFiles = pickBatchFiles,
    this.pickFolder = pickBatchFolder,
    this.revealFile = revealInFileManager,
  });

  final AudioEngine engine;

  /// 설정 저장소에 두는 처리 설정 (없으면 이 화면에서만 쓴다).
  final BatchSettings? settings;
  final UserPresets? userPresets;
  final List<String> initialFiles;
  final Future<List<String>> Function(String label) pickFiles;
  final Future<String?> Function(String? initial) pickFolder;
  final Future<bool> Function(String path) revealFile;

  @override
  State<BatchScreen> createState() => _BatchScreenState();
}

class _BatchScreenState extends State<BatchScreen> {
  late final BatchRunner _runner = BatchRunner(widget.engine)
    ..add(openableAudio(widget.initialFiles));
  late final BatchSettings _settings = widget.settings ?? BatchSettings();
  late final TextEditingController _suffix = TextEditingController(
    text: _settings.suffix,
  );
  bool _dragging = false;

  /// 이번 처리를 마쳤다 (끝 알림을 보인다).
  bool _ranOnce = false;

  @override
  void dispose() {
    _runner.dispose(); // 처리 중이면 멈춘다 (반쯤 쓴 파일은 엔진이 지운다)
    if (widget.settings == null) _settings.dispose();
    _suffix.dispose();
    super.dispose();
  }

  List<FilterPreset> get _presets => [
    ...filterPresets,
    ...?widget.userPresets?.presets,
  ];

  /// 고른 프리셋 (없어졌으면 기본 프리셋). [BatchSettings.convertOnly]면 null.
  FilterPreset? get _preset {
    final id = _settings.presetId;
    if (id == BatchSettings.convertOnly) return null;
    return _presets.firstWhere(
      (x) => x.id == id,
      orElse: () =>
          filterPresets.firstWhere((x) => x.id == BatchSettings.defaultPreset),
    );
  }

  BatchRecipe _recipe() {
    final f = FilterSettings();
    final preset = _preset;
    if (preset != null) f.applyPreset(preset);
    final r = BatchRecipe(
      filters: f.stages(),
      effects: f.effects(),
      noise: _settings.noise,
      strength: _settings.strength,
      format: _settings.format,
      bits: _settings.bits,
      sampleRate: _settings.sampleRate,
      folder: _settings.folder,
      suffix: _settings.suffix,
    );
    f.dispose();
    return r;
  }

  void _add(List<String> paths) {
    final l10n = AppLocalizations.of(context);
    final audio = openableAudio(paths);
    final added = _runner.add(audio);
    final skipped = paths.length - audio.length;
    if (skipped > 0) _snack(l10n.batchSkippedFiles('$skipped'));
    if (added > 0) setState(() => _ranOnce = false);
  }

  Future<void> _pick() async {
    final paths = await widget.pickFiles(
      AppLocalizations.of(context).fileTypeAudio,
    );
    if (mounted && paths.isNotEmpty) _add(paths);
  }

  Future<void> _pickFolder() async {
    final dir = await widget.pickFolder(_settings.folder);
    if (dir != null && mounted) _settings.folder = dir;
  }

  Future<void> _start() async {
    if (_runner.running || _runner.isEmpty) return;
    if (!_runner.hasPending) _runner.resetAll(); // 다 끝났으면 [다시 처리]
    setState(() => _ranOnce = false);
    await _runner.run(_recipe());
    if (mounted) setState(() => _ranOnce = true);
  }

  /// 처리 중에 나가려 하면 멈출지 묻는다.
  Future<void> _confirmLeave() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.batchLeaveTitle),
        content: Text(l10n.batchLeaveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.batchLeaveKeep),
          ),
          FilledButton(
            key: const ValueKey('batchLeaveConfirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.batchLeaveStop),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      _runner.stop();
      Navigator.of(context).pop();
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_runner, _settings, widget.userPresets]),
      builder: (context, _) => PopScope(
        canPop: !_runner.running,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmLeave();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                _pick,
            const SingleActivator(LogicalKeyboardKey.keyO, meta: true): _pick,
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              appBar: AppBar(
                flexibleSpace: const FocusTint(),
                title: Text(l10n.batchTitle),
              ),
              body: DropTarget(
                onDragEntered: (_) => setState(() => _dragging = true),
                onDragExited: (_) => setState(() => _dragging = false),
                onDragDone: (d) {
                  setState(() => _dragging = false);
                  if (!_runner.running) _add([for (final f in d.files) f.path]);
                },
                child: LayoutBuilder(
                  builder: (context, c) {
                    final files = _filesCard(context);
                    final options = _optionsCard(context);
                    if (c.maxWidth >= 900) {
                      return Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: files),
                            const SizedBox(width: AppSpacing.lg),
                            SizedBox(
                              width: 380,
                              child: SingleChildScrollView(child: options),
                            ),
                          ],
                        ),
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      children: [
                        SizedBox(height: 360, child: files),
                        const SizedBox(height: AppSpacing.lg),
                        options,
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _filesCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = _runner.items;
    final busy = _runner.running;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(
          color: _dragging ? scheme.primary : scheme.outlineVariant,
          width: _dragging ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.batchFileCount('${items.length}'),
                    key: const ValueKey('batchFileCount'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('batchAddFiles'),
                  icon: const AppIcon(AppIcons.add, size: 18),
                  label: Text(l10n.batchAddFiles),
                  onPressed: busy ? null : _pick,
                ),
                TextButton.icon(
                  key: const ValueKey('batchClear'),
                  icon: const AppIcon(AppIcons.clear, size: 18),
                  label: Text(l10n.batchClear),
                  onPressed: busy || items.isEmpty ? null : _runner.clear,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIcon(
                            AppIcons.drop,
                            size: 40,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            l10n.batchEmpty,
                            key: const ValueKey('batchEmpty'),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) => _row(context, items[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, BatchItem item) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final tabular = theme.textTheme.bodySmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final (icon, color) = switch (item.status) {
      BatchStatus.waiting => (AppIcons.waiting, scheme.onSurfaceVariant),
      BatchStatus.running => (AppIcons.waiting, scheme.primary),
      BatchStatus.done => (AppIcons.check, scheme.primary),
      BatchStatus.failed => (AppIcons.missing, scheme.error),
      BatchStatus.cancelled => (AppIcons.stop, scheme.onSurfaceVariant),
    };
    final name = p.basename(item.path);
    Widget? detail;
    switch (item.status) {
      case BatchStatus.running:
        detail = Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: LinearProgressIndicator(
            value: item.progress > 0 ? item.progress : null,
            minHeight: 3,
          ),
        );
      case BatchStatus.done:
        final l = item.loudness;
        final tp = l?.truePeakDb;
        detail = Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '→ ${p.basename(item.dest!)}',
                style: AppFonts.userContent.merge(muted),
              ),
              if (l != null) ...[
                TextSpan(
                  text: '   ${formatLevel(l.integratedLufs)} LUFS',
                  style: tabular,
                ),
                TextSpan(
                  text: '   ${formatLevel(tp, signed: true)} dBTP',
                  style: tabular?.copyWith(
                    color: tp != null && tp > truePeakCeilingDb
                        ? const Color(0xFFE67E22)
                        : null,
                  ),
                ),
                if (l.clipCount > 0)
                  TextSpan(
                    text: '   ${l10n.batchClips('${l.clipCount}')}',
                    style: tabular?.copyWith(color: scheme.error),
                  ),
              ],
              if (item.noiseSkipped)
                TextSpan(
                  text: '   ${l10n.batchNoiseSkipped}',
                  style: muted?.copyWith(color: const Color(0xFFE67E22)),
                ),
            ],
          ),
          key: ValueKey('batchResult_$name'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      case BatchStatus.failed:
        detail = Text(
          item.error == 'missing'
              ? l10n.batchMissing
              : l10n.batchFailed(item.error ?? ''),
          key: ValueKey('batchError_$name'),
          style: muted?.copyWith(color: scheme.error),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      case BatchStatus.cancelled:
        detail = Text(l10n.batchCancelledItem, style: muted);
      case BatchStatus.waiting:
        detail = null;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          AppIcon(icon, size: 20, color: color),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: name,
                        style: AppFonts.userContent.merge(
                          theme.textTheme.bodyMedium,
                        ),
                      ),
                      TextSpan(
                        text: '   ${shortFolder(item.path)}',
                        style: AppFonts.userContent.merge(muted),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                ?detail,
              ],
            ),
          ),
          if (item.status == BatchStatus.done)
            IconButton(
              key: ValueKey('batchReveal_$name'),
              tooltip: l10n.historyShowInFolder,
              visualDensity: VisualDensity.compact,
              icon: const AppIcon(AppIcons.openFile, size: 18),
              onPressed: () => widget.revealFile(item.dest!),
            ),
          IconButton(
            key: ValueKey('batchRemove_$name'),
            tooltip: l10n.batchRemove,
            visualDensity: VisualDensity.compact,
            icon: const AppIcon(AppIcons.remove, size: 18),
            onPressed: _runner.running ? null : () => _runner.remove(item),
          ),
        ],
      ),
    );
  }

  Widget _optionsCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final s = _settings;
    final busy = _runner.running;
    final preset = _preset;
    final recipe = _recipe();
    final summary = [
      for (final st in [...recipe.filters, ...recipe.effects])
        '${filterShortName(l10n, st.kind)} ${st.summary}',
    ].join(', ');
    Widget title(String t) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
      child: Text(t, style: theme.textTheme.titleSmall),
    );
    final done = _runner.count(BatchStatus.done),
        failed = _runner.count(BatchStatus.failed);
    final total = _runner.items.length;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.batchPreset, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            DropdownButtonFormField<String>(
              key: const ValueKey('batchPreset'),
              initialValue: preset?.id ?? BatchSettings.convertOnly,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(
                  value: BatchSettings.convertOnly,
                  child: Text(l10n.batchConvertOnly),
                ),
                for (final x in _presets)
                  DropdownMenuItem(
                    value: x.id,
                    child: Text(
                      presetName(l10n, x),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v == null) return;
                      s.presetId = v;
                      // 프리셋이 노이즈 억제를 켜는지를 따른다 (뒤에 따로 끌 수 있다).
                      s.noise =
                          v != BatchSettings.convertOnly &&
                          (_presets
                                  .where((x) => x.id == v)
                                  .firstOrNull
                                  ?.noise ??
                              false);
                    },
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                summary.isEmpty ? l10n.batchPresetNone : summary,
                key: const ValueKey('batchPresetSummary'),
                style: muted,
              ),
            ),
            SwitchListTile(
              key: const ValueKey('batchNoise'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.batchNoise),
              subtitle: Text(l10n.batchNoiseHint, style: muted),
              value: s.noise,
              onChanged: busy ? null : (v) => s.noise = v,
            ),
            if (s.noise)
              Row(
                children: [
                  Text(l10n.batchStrength, style: muted),
                  Expanded(
                    child: Slider(
                      key: const ValueKey('batchStrength'),
                      value: s.strength,
                      onChanged: busy ? null : (v) => s.strength = v,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${(s.strength * 100).round()}%',
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            title(l10n.exportFormat),
            SegmentedButton<ExportFormat>(
              key: const ValueKey('batchFormat'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ExportFormat.wav,
                  label: Text(l10n.exportFormatWav),
                ),
                ButtonSegment(
                  value: ExportFormat.flac,
                  label: Text(l10n.exportFormatFlac),
                ),
              ],
              selected: {s.format},
              onSelectionChanged: busy ? null : (v) => s.format = v.first,
            ),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<int>(
              key: const ValueKey('batchBits'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 16, label: Text(l10n.exportBits16)),
                ButtonSegment(value: 24, label: Text(l10n.exportBits24)),
                if (s.format == ExportFormat.wav)
                  ButtonSegment(value: 32, label: Text(l10n.exportBits32)),
              ],
              selected: {s.bits},
              onSelectionChanged: busy ? null : (v) => s.bits = v.first,
            ),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<int>(
              key: const ValueKey('batchRate'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 0, label: Text(l10n.exportRateOriginal)),
                for (final r in exportRates)
                  ButtonSegment(value: r, label: Text(formatKHz(r))),
              ],
              selected: {s.sampleRate},
              onSelectionChanged: busy ? null : (v) => s.sampleRate = v.first,
            ),
            title(l10n.batchSaveTo),
            SegmentedButton<bool>(
              key: const ValueKey('batchWhere'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(l10n.batchBesideOriginal),
                ),
                ButtonSegment(value: true, label: Text(l10n.batchOneFolder)),
              ],
              selected: {s.folder != null},
              onSelectionChanged: busy
                  ? null
                  : (v) {
                      if (v.first) {
                        _pickFolder();
                      } else {
                        s.folder = null;
                      }
                    },
            ),
            if (s.folder != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.folder!,
                        key: const ValueKey('batchFolder'),
                        style: AppFonts.userContent.merge(muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('batchChangeFolder'),
                      onPressed: busy ? null : _pickFolder,
                      child: Text(l10n.recordChangeFolder),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('batchSuffix'),
              controller: _suffix,
              enabled: !busy,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: l10n.batchSuffix,
                helperText: l10n.batchSuffixHint(
                  'talk${s.suffix}.${s.format.extension}',
                ),
              ),
              onChanged: (v) => s.suffix = v.trim(),
            ),
            const SizedBox(height: AppSpacing.xl),
            if (busy || _ranOnce) ...[
              LinearProgressIndicator(
                key: const ValueKey('batchProgress'),
                value: _runner.progress,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                busy
                    ? l10n.batchRunning(
                        '${done + failed + 1 > total ? total : done + failed + 1}',
                        '$total',
                      )
                    : l10n.batchDone('$done', '$failed'),
                key: const ValueKey('batchStatus'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (busy)
              OutlinedButton.icon(
                key: const ValueKey('batchStop'),
                icon: const AppIcon(AppIcons.stop, size: 18),
                label: Text(l10n.batchStop),
                onPressed: _runner.stop,
              )
            else
              FilledButton.icon(
                key: const ValueKey('batchStart'),
                icon: const AppIcon(AppIcons.play, size: 18),
                label: Text(
                  _runner.isEmpty
                      ? l10n.batchStartEmpty
                      : _runner.hasPending
                      ? l10n.batchStart(
                          '${_runner.items.where((i) => !i.finished).length}',
                        )
                      : l10n.batchRestart,
                ),
                onPressed: _runner.isEmpty ? null : _start,
              ),
          ],
        ),
      ),
    );
  }
}
