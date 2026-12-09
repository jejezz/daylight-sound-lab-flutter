import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../app_identity.dart';
import '../help/shortcuts_dialog.dart';
import '../l10n/app_localizations.dart';
import '../archive/edit_archive.dart';
import '../player/audio_engine.dart';
import '../player/player_screen.dart';
import '../player/preview_player.dart';
import '../player/spectrogram_options.dart';
import '../player/user_presets.dart';
import '../batch/batch_screen.dart';
import '../batch/batch_settings.dart';
import '../record/record_screen.dart';
import '../record/record_settings.dart';
import '../settings/settings_dialog.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../window/focus_tint.dart';
import 'file_history.dart';
import 'reveal_file.dart';

bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;

/// 메인 화면은 항상 위 Drop Zone + 아래 History 두 칸이다 (History가 비어 있어도 칸은 남는다).
/// 창 어디에 놓아도 받는다 (ui-ux.md §7). 연 파일은 History 맨 위에 오르고, 첫 파일이 재생 화면으로 열린다.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.history,
    required this.engine,
    required this.onAbout,
    this.presets,
    this.archive,
    this.spectrogramOptions,
    this.recordSettings,
    this.batchSettings,
    this.recordingsDir = defaultRecordingsDir,
    this.revealFile = revealInFileManager,
    this.onOpenFiles,
    this.onRecordStart,
    this.dropEnabled = true,
    this.showAppBar = true,
  });

  /// 제목줄(앱 이름 · [설정] · [정보])을 그린다. 작업 탭에서는 탭 줄이 제목줄을 대신하므로 끈다.
  final bool showAppBar;

  /// 파일을 놓거나 고르면 부른다 (걸러지지 않은 경로 그대로). 있으면 재생 화면을 직접 띄우지 않고 맡긴다 —
  /// 작업 탭([Workspace])이 기록에 넣고 탭으로 연다. 없으면(테스트) 기록에 넣고 재생 화면을 경로로 띄운다.
  final void Function(List<String> paths)? onOpenFiles;

  /// 녹음 화면에 들어가기 직전에 부른다 (탭에서 나는 소리가 마이크로 들어가지 않게 멈춘다).
  final VoidCallback? onRecordStart;

  /// 이 화면이 드롭을 받는가. 작업 탭에서 다른 탭을 보고 있으면 끈다 (뒤에 깔린 화면이 받지 않게).
  final bool dropEnabled;

  /// 기록 줄의 [폴더 열기]: 파일 관리자에서 보인다 (테스트에서 바꾼다).
  final Future<bool> Function(String path) revealFile;

  /// 녹음 장치·폴더 설정 (없으면 녹음 화면이 메모리에만 둔다).
  final RecordSettings? recordSettings;

  /// 여러 파일 처리 설정.
  final BatchSettings? batchSettings;

  /// 녹음 파일을 두는 폴더 (테스트에서 바꾼다).
  final Future<Directory> Function() recordingsDir;

  /// 스펙트로그램 보기 설정 (재생 화면에 넘긴다).
  final SpectrogramOptions? spectrogramOptions;

  final FileHistory history;
  final AudioEngine engine;

  /// 재생 화면의 "내 프리셋". 없으면(테스트) 재생 화면이 메모리에만 둔다.
  final UserPresets? presets;

  /// 변경본 보관함. 재생 화면에 넘긴다.
  final EditArchive? archive;
  final VoidCallback onAbout;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _dragging = false;

  /// 기록 줄의 [재생]: 한 번에 한 파일만 처음부터 끝까지 들어 본다.
  late final PreviewPlayer _preview = PreviewPlayer(widget.engine);

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  Future<void> _togglePreview(HistoryEntry entry) async {
    if (_preview.path != entry.path && !File(entry.path).existsSync()) {
      _snack(AppLocalizations.of(context).historyMissingSnack(p.basename(entry.path)));
      return;
    }
    try {
      await _preview.toggle(entry.path);
    } on AudioOpenException catch (e) {
      if (mounted) _snack(AppLocalizations.of(context).historyPlayFailed(e.message));
    }
  }

  Future<void> _reveal(HistoryEntry entry) async {
    final shown = await widget.revealFile(entry.path);
    if (!shown && mounted) _snack(AppLocalizations.of(context).historyFolderMissing);
  }

  Future<void> _pick() async {
    final l10n = AppLocalizations.of(context);
    final files = await openFiles(acceptedTypeGroups: [
      XTypeGroup(label: l10n.fileTypeAudio, extensions: kAudioExtensions.toList()),
    ]);
    if (files.isNotEmpty) await _open([for (final f in files) f.path]);
  }

  /// 오디오가 아닌 것(폴더 포함)은 건너뛰고 알린다.
  Future<void> _open(List<String> paths) async {
    _preview.stop();
    if (widget.onOpenFiles != null) return widget.onOpenFiles!(paths);
    final audio = openableAudio(paths);
    final skipped = paths.length - audio.length;
    await widget.history.addAll(audio);
    if (!mounted) return;
    if (skipped > 0) _snack(AppLocalizations.of(context).homeSkippedNonAudio(skipped));
    // 여러 개를 놓으면 모두 History에 넣고 첫 파일만 연다 (재생 목록은 아직 없다).
    if (audio.isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => PlayerScreen(
            path: audio.first,
            engine: widget.engine,
            userPresets: widget.presets,
            archive: widget.archive,
            spectrogramOptions: widget.spectrogramOptions,
          )),
      );
    }
  }

  /// 녹음 화면을 열고, 녹음을 마치면 그 파일을 기록에 넣고 재생 화면으로 연다.
  Future<void> _record() async {
    _preview.stop();
    widget.onRecordStart?.call();
    final path = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => RecordScreen(engine: widget.engine, settings: widget.recordSettings, defaultDir: widget.recordingsDir)),
    );
    if (path != null && mounted) await _open([path]);
  }

  /// 여러 파일 처리 화면이 떠 있다 (그동안 이 화면은 파일을 받지 않는다 — 놓은 파일은 그 화면의 목록으로 간다).
  bool _batchOpen = false;

  /// 여러 파일 처리 화면을 연다.
  Future<void> _batch() async {
    _preview.stop();
    setState(() => _batchOpen = true);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BatchScreen(engine: widget.engine, settings: widget.batchSettings, userPresets: widget.presets),
      ),
    );
    if (mounted) setState(() => _batchOpen = false);
  }

  Future<void> _openEntry(HistoryEntry entry) async {
    if (!File(entry.path).existsSync()) {
      _snack(AppLocalizations.of(context).historyMissingSnack(p.basename(entry.path)));
      return;
    }
    await _open([entry.path]);
  }

  Future<void> _clear() async {
    final l10n = AppLocalizations.of(context);
    final before = await widget.history.clear();
    // 기록 목록만 지우고 파일은 건드리지 않으므로 확인 창 대신 되돌리기를 준다 (ui-ux.md §6).
    _snack(l10n.historyCleared, action: SnackBarAction(label: l10n.historyUndo, onPressed: () => widget.history.restore(before)));
  }

  void _snack(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action, duration: const Duration(seconds: 4)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.comma, control: !_isMac, meta: _isMac): () => showSettingsDialog(context),
        SingleActivator(LogicalKeyboardKey.keyO, control: !_isMac, meta: _isMac): _pick,
        SingleActivator(LogicalKeyboardKey.keyR, control: !_isMac, meta: _isMac): _record,
        SingleActivator(LogicalKeyboardKey.keyB, control: !_isMac, meta: _isMac): _batch,
        const SingleActivator(LogicalKeyboardKey.f1): () => showShortcutsDialog(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: !widget.showAppBar
              ? null
              : AppBar(
            flexibleSpace: const FocusTint(),
            title: const Text(AppIdentity.displayName),
            actions: [
              IconButton(
                tooltip: l10n.settingsTooltip,
                icon: const AppIcon(AppIcons.settings),
                onPressed: () => showSettingsDialog(context),
              ),
              IconButton(
                tooltip: l10n.shortcutsTooltip,
                icon: const AppIcon(AppIcons.keyboard),
                onPressed: () => showShortcutsDialog(context),
              ),
              IconButton(
                tooltip: l10n.aboutTooltip,
                icon: const AppIcon(AppIcons.info),
                onPressed: widget.onAbout,
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
          ),
          body: DropTarget(
            enable: widget.dropEnabled && !_batchOpen,
            onDragEntered: (_) => setState(() => _dragging = true),
            onDragExited: (_) => setState(() => _dragging = false),
            onDragDone: (details) {
              setState(() => _dragging = false);
              _open([for (final f in details.files) f.path]);
            },
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _DropZone(highlighted: _dragging, onOpen: _pick, onRecord: _record, onBatch: _batch),
                      const SizedBox(height: AppSpacing.xl),
                      Expanded(
                        child: ListenableBuilder(
                          // 보관함이 바뀌면(재생 화면에서 반영·삭제) 줄의 변경 기록 표시도 다시 그린다.
                          listenable: Listenable.merge([widget.history, widget.archive, _preview]),
                          builder: (context, _) => _HistoryView(
                            entries: widget.history.entries,
                            archive: widget.archive,
                            preview: _preview,
                            onOpen: _openEntry,
                            onPlay: _togglePreview,
                            onReveal: _reveal,
                            onRemove: (e) {
                              if (_preview.path == e.path) _preview.stop();
                              widget.history.remove(e.path);
                            },
                            onClear: _clear,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 점선 테두리 상자. 파일을 끌고 창에 들어오면 주색으로 강조된다.
class _DropZone extends StatelessWidget {
  const _DropZone({required this.highlighted, required this.onOpen, required this.onRecord, required this.onBatch});

  final bool highlighted;
  final VoidCallback onOpen;
  final VoidCallback onRecord;
  final VoidCallback onBatch;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return CustomPaint(
      key: const ValueKey('dropZone'),
      painter: _DashedBorderPainter(
        color: highlighted ? scheme.primary : scheme.onSurfaceVariant.withValues(alpha: 0.5),
        strokeWidth: highlighted ? 2 : 1.5,
        radius: AppRadius.card,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        constraints: const BoxConstraints(minHeight: 180),
        padding: const EdgeInsets.all(AppSpacing.xl),
        decoration: BoxDecoration(
          color: highlighted ? scheme.primary.withValues(alpha: 0.08) : scheme.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon(AppIcons.drop, size: 48, color: scheme.primary),
            const SizedBox(height: AppSpacing.md),
            Text(l10n.homeEmptyTitle, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.homeDropFormats, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                Tooltip(
                  message: _isMac ? '⌘O' : 'Ctrl+O',
                  child: FilledButton.icon(
                    onPressed: onOpen,
                    icon: const AppIcon(AppIcons.openFile, size: 18),
                    label: Text(l10n.homeEmptyAction),
                  ),
                ),
                Tooltip(
                  message: _isMac ? '⌘R' : 'Ctrl+R',
                  // 녹음 단추는 어디서나 붉은색이다 (녹음 화면의 [녹음 시작]·[이어서 녹음]과 같게).
                  child: FilledButton.icon(
                    key: const ValueKey('homeRecord'),
                    style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                    onPressed: onRecord,
                    icon: AppIcon(AppIcons.record, size: 18, color: scheme.onError),
                    label: Text(l10n.homeRecordAction),
                  ),
                ),
                Tooltip(
                  message: _isMac ? '⌘B' : 'Ctrl+B',
                  child: OutlinedButton.icon(
                    key: const ValueKey('homeBatch'),
                    onPressed: onBatch,
                    icon: const AppIcon(AppIcons.batch, size: 18),
                    label: Text(l10n.batchHomeAction),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.strokeWidth, required this.radius});

  final Color color;
  final double strokeWidth;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(strokeWidth / 2));
    const dash = 7.0, gap = 5.0;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + gap) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.strokeWidth != strokeWidth || old.radius != radius;
}

/// 제목 줄(지우기 버튼) + 목록. 비어 있어도 제목 줄과 칸은 남기고 안내 문구를 둔다.
class _HistoryView extends StatelessWidget {
  const _HistoryView({
    required this.entries,
    required this.preview,
    required this.onOpen,
    required this.onPlay,
    required this.onReveal,
    required this.onRemove,
    required this.onClear,
    this.archive,
  });

  final List<HistoryEntry> entries;
  final PreviewPlayer preview;
  final void Function(HistoryEntry) onPlay;
  final void Function(HistoryEntry) onReveal;

  /// 줄마다 변경 기록 수·크기를 보이려고 읽는다.
  final EditArchive? archive;
  final void Function(HistoryEntry) onOpen;
  final void Function(HistoryEntry) onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AppIcon(AppIcons.history, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: AppSpacing.sm),
            Text(l10n.historyTitle, style: theme.textTheme.titleMedium),
            if (entries.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Text('${entries.length}', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
            const Spacer(),
            TextButton.icon(
              onPressed: entries.isEmpty ? null : onClear,
              icon: const AppIcon(AppIcons.clear, size: 18),
              label: Text(l10n.historyClear),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(AppRadius.tile),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Text(l10n.historyEmpty, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
                    ),
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => Divider(height: 1, indent: AppSpacing.lg, endIndent: AppSpacing.lg, color: scheme.outlineVariant),
                      itemBuilder: (context, i) => _HistoryRow(
                        entry: entries[i],
                        edits: archive?.summaryFor(entries[i].path),
                        preview: preview.path == entries[i].path ? preview : null,
                        onOpen: () => onOpen(entries[i]),
                        onPlay: () => onPlay(entries[i]),
                        onReveal: () => onReveal(entries[i]),
                        onRemove: () => onRemove(entries[i]),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.entry,
    required this.onOpen,
    required this.onPlay,
    required this.onReveal,
    required this.onRemove,
    this.edits,
    this.preview,
  });

  final HistoryEntry entry;

  /// 이 줄을 듣고 있으면 그 재생기 (아니면 null).
  final PreviewPlayer? preview;
  final VoidCallback onPlay;
  final VoidCallback onReveal;

  /// 이 파일의 보관된 변경 기록 (없으면 null).
  final ({int count, int bytes})? edits;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final file = File(entry.path);
    final exists = file.existsSync();
    final locale = Localizations.localeOf(context).toString();
    final when = DateFormat.yMMMd(locale).add_Hm().format(entry.openedAt);
    final playing = preview != null;
    final meta = exists ? '${formatFileSize(file.lengthSync())} · $when' : '${l10n.historyMissing} · $when';
    // 파일 이름·경로는 사용자 콘텐츠라 시스템 글꼴로 보인다 (fonts.md §3).
    final nameStyle = AppFonts.userContent.merge(theme.textTheme.bodyLarge).copyWith(
          color: exists ? scheme.onSurface : scheme.onSurfaceVariant,
        );
    return Tooltip(
      message: entry.path,
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        onTap: onOpen,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.lg, right: AppSpacing.xs, top: AppSpacing.sm, bottom: AppSpacing.sm),
              // 좁으면(변경 칩·단추 셋이 함께 들어가지 않으면) 연 날짜는 빼고 크기만 보인다 — 날짜는 툴팁 경로처럼 덜 중요하다.
              child: LayoutBuilder(
                builder: (context, box) => Row(
                    children: [
                      AppIcon(
                        exists ? AppIcons.audioFile : AppIcons.missing,
                        size: 22,
                        color: exists ? scheme.primary : scheme.error,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.basename(entry.path), maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
                            Text(
                              shortFolder(entry.path),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.userContent.merge(theme.textTheme.bodyMedium).copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      if (edits != null) ...[
                        Container(
                          key: ValueKey('homeEdits_${entry.path}'),
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(AppRadius.tile),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(AppIcons.edited, size: 14, color: scheme.onSecondaryContainer),
                              const SizedBox(width: AppSpacing.xs),
                              Text(
                                l10n.archiveSourceEdits(edits!.count, formatFileSize(edits!.bytes)),
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSecondaryContainer),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                      ],
                      Text(
                        box.maxWidth < (edits != null ? 820 : 640) ? meta.split(' · ').first : meta,
                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      IconButton(
                        key: ValueKey('homeReveal_${entry.path}'),
                        tooltip: l10n.historyShowInFolder,
                        visualDensity: VisualDensity.compact,
                        icon: const AppIcon(AppIcons.openFile, size: 16),
                        onPressed: onReveal,
                      ),
                      IconButton(
                        key: ValueKey('homePlay_${entry.path}'),
                        tooltip: playing ? l10n.historyStopPreview : l10n.historyPlayPreview,
                        visualDensity: VisualDensity.compact,
                        icon: AppIcon(playing ? AppIcons.stop : AppIcons.play, size: 16, color: playing ? scheme.primary : null),
                        onPressed: exists || playing ? onPlay : null,
                      ),
                      IconButton(
                        key: ValueKey('homeRemove_${entry.path}'),
                        tooltip: l10n.historyRemove,
                        visualDensity: VisualDensity.compact,
                        icon: const AppIcon(AppIcons.remove, size: 16),
                        onPressed: onRemove,
                      ),
                    ],
                  ),
              ),
            ),
            // 듣고 있는 줄은 아래에 진행 막대를 깐다 (위치를 옮기는 기능은 없다).
            if (playing)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  key: ValueKey('homePlayProgress_${entry.path}'),
                  minHeight: 2,
                  value: _fraction(preview!),
                  backgroundColor: Colors.transparent,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 재생 위치 비율 (길이를 모르거나 여는 중이면 null = 흐르는 막대).
  static double? _fraction(PreviewPlayer preview) {
    final total = preview.duration;
    if (preview.opening || total == null || total <= Duration.zero) return null;
    return (preview.position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
  }
}

/// 열 수 있는 오디오 파일만 고른다 (폴더·다른 형식·없는 파일은 뺀다).
List<String> openableAudio(List<String> paths) =>
    [for (final path in paths) if (isAudioPath(path) && File(path).existsSync()) path];

/// 폴더 표시: 홈 폴더는 `~`로 줄이고, 세 단계보다 깊으면 마지막 두 폴더만 `…/`로 보인다.
String shortFolder(String filePath, {String? home}) {
  var dir = p.dirname(filePath);
  final homeDir = home ?? Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  if (homeDir != null && homeDir.isNotEmpty && (p.equals(dir, homeDir) || p.isWithin(homeDir, dir))) {
    dir = '~${dir.substring(homeDir.length)}';
  }
  final parts = p.split(dir).where((x) => x != p.separator && x.isNotEmpty).toList();
  if (parts.length <= 3) return dir;
  return '…${p.separator}${parts.sublist(parts.length - 2).join(p.separator)}';
}

/// 파일 크기를 "1.2 MB"처럼 짧게.
String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(bytes < 10 * 1024 ? 1 : 0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
