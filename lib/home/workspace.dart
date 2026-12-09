import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../archive/edit_archive.dart';
import '../help/shortcuts_dialog.dart';
import '../l10n/app_localizations.dart';
import '../player/audio_engine.dart';
import '../player/player_screen.dart';
import '../player/spectrogram_options.dart';
import '../player/user_presets.dart';
import '../record/record_screen.dart' show defaultRecordingsDir;
import '../batch/batch_settings.dart';
import '../record/record_settings.dart';
import '../settings/settings_dialog.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../update/update_dialogs.dart' show formatBytes;
import '../window/focus_tint.dart';
import 'file_history.dart';
import 'home_screen.dart';

bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;

/// 앱의 바탕: 홈(Drop Zone + History) 탭과 연 파일마다 하나씩 붙는 재생 탭.
///
/// 파일을 놓거나 열면 재생 화면을 덮어 띄우지 않고 탭을 더한다 (이미 열린 파일이면 그 탭으로 간다).
/// 보이지 않는 탭도 그대로 살아 있어 재생이 이어지므로, 탭마다 재생 중 표시를 달아 어느 것이 소리를 내는지
/// 바로 알 수 있게 한다 (표시를 누르면 그 탭을 일시정지).
///
/// 탭 줄이 앱의 제목줄이다 (홈·재생 화면은 제목줄을 그리지 않는다): 왼쪽에 고정된 [홈], 그 옆에 파일 탭들,
/// 오른쪽 끝에 메모리 사용량 · [설정] · [정보]. 파일 탭이 많으면 먼저 좁아지고(최소 [_TabBar.minTabWidth]),
/// 그래도 넘치면 가로로 스크롤되며(휠로도 움직인다) [▾ 탭 목록]이 생긴다. 가려진 탭이 재생 중이면 그 단추에 점이 붙는다.
/// 단축키: Ctrl/⌘+W 탭 닫기, Ctrl+Tab·Ctrl+Shift+Tab 다음·이전 탭, Ctrl/⌘+, 설정.
class Workspace extends StatefulWidget {
  const Workspace({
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
    this.pollInterval = const Duration(milliseconds: 50),
    this.memoryInterval = const Duration(seconds: 2),
    this.openRequests,
  });

  /// 바깥에서 열어 달라고 온 경로 (처음 실행 인자, 다시 실행했을 때 넘어온 파일 — `OpenRequests`). 탭으로 연다.
  final Stream<List<String>>? openRequests;

  /// 탭 줄의 메모리 사용량을 다시 읽는 간격.
  final Duration memoryInterval;

  final FileHistory history;
  final AudioEngine engine;
  final VoidCallback onAbout;
  final UserPresets? presets;
  final EditArchive? archive;
  final SpectrogramOptions? spectrogramOptions;
  final RecordSettings? recordSettings;
  final BatchSettings? batchSettings;
  final Future<Directory> Function() recordingsDir;

  /// 재생 화면이 위치를 읽는 간격 (테스트에서 바꾼다).
  final Duration pollInterval;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

/// 열린 파일 탭 하나.
class _FileTab {
  _FileTab(this.id, this.path);

  final int id;
  final String path;
  final handle = PlayerHandle();
  final focus = FocusScopeNode();

  void dispose() {
    handle.dispose();
    focus.dispose();
  }
}

class _WorkspaceState extends State<Workspace> {
  final _tabs = <_FileTab>[];
  final _homeFocus = FocusScopeNode();
  int _nextId = 0;
  bool _dragging = false;

  /// 보이는 탭: 0은 홈, i+1은 [_tabs]의 i.
  int _active = 0;

  /// 이 프로세스의 메모리(RSS)와 최고치. [Workspace.memoryInterval]마다 읽는다.
  Timer? _memoryTimer;
  int _rss = 0, _peakRss = 0;
  StreamSubscription<List<String>>? _requests;

  @override
  void initState() {
    super.initState();
    _requests = widget.openRequests?.listen(_openFiles);
    _readMemory();
    _memoryTimer = Timer.periodic(widget.memoryInterval, (_) => _readMemory());
  }

  void _readMemory() {
    final rss = ProcessInfo.currentRss, peak = ProcessInfo.maxRss;
    if (!mounted || (rss == _rss && peak == _peakRss)) return;
    setState(() {
      _rss = rss;
      _peakRss = peak;
    });
  }

  @override
  void dispose() {
    _requests?.cancel();
    _memoryTimer?.cancel();
    for (final t in _tabs) {
      t.dispose();
    }
    _homeFocus.dispose();
    super.dispose();
  }

  /// 놓거나 고른 경로를 연다: 오디오만 기록에 넣고 탭으로 연다. 여러 개면 모두 탭이 되고 첫 탭을 보인다.
  /// 새 탭은 재생하지 않고 멈춘 채로 연다 (재생은 사용자가 시작한다).
  Future<void> _openFiles(List<String> paths) async {
    final audio = openableAudio(paths);
    final skipped = paths.length - audio.length;
    await widget.history.addAll(audio);
    if (!mounted) return;
    if (skipped > 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).homeSkippedNonAudio(skipped))));
    }
    if (audio.isEmpty) return;
    int? show;
    setState(() {
      for (final path in audio) {
        var i = _tabs.indexWhere((t) => p.equals(t.path, path));
        if (i < 0) {
          _tabs.add(_FileTab(_nextId++, p.normalize(path)));
          i = _tabs.length - 1;
        }
        show ??= i + 1;
      }
    });
    _activate(show!);
  }

  void _activate(int index) {
    if (index < 0 || index > _tabs.length) return;
    setState(() => _active = index);
    final node = index == 0 ? _homeFocus : _tabs[index - 1].focus;
    // 새 탭은 재생 화면이 스스로 포커스를 가져간다. 다녀온 탭은 마지막에 포커스가 있던 곳으로 돌아간다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) node.requestFocus();
    });
  }

  /// 탭을 닫는다 (재생 화면이 사라지며 재생·내보내기도 멈춘다). 보던 탭이면 오른쪽, 없으면 왼쪽 탭으로 간다.
  void _close(_FileTab tab) {
    final i = _tabs.indexOf(tab);
    if (i < 0) return;
    final wasActive = _active == i + 1;
    setState(() {
      _tabs.removeAt(i);
      if (_active > i + 1) _active--;
    });
    if (wasActive) _activate(_tabs.isEmpty ? 0 : (i < _tabs.length ? i + 1 : i));
    // 재생 화면이 손잡이를 놓은 뒤에 버린다.
    WidgetsBinding.instance.addPostFrameCallback((_) => tab.dispose());
  }

  void _closeActive() {
    if (_active > 0) _close(_tabs[_active - 1]);
  }

  void _cycle(int step) {
    final n = _tabs.length + 1;
    if (n > 1) _activate((_active + step) % n);
  }

  /// 녹음하러 가면 탭에서 나는 소리를 모두 멈춘다.
  void _pauseAll() {
    for (final t in _tabs) {
      t.handle.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = HomeScreen(
      history: widget.history,
      engine: widget.engine,
      presets: widget.presets,
      archive: widget.archive,
      spectrogramOptions: widget.spectrogramOptions,
      recordSettings: widget.recordSettings,
      batchSettings: widget.batchSettings,
      recordingsDir: widget.recordingsDir,
      onAbout: widget.onAbout,
      onOpenFiles: _openFiles,
      onRecordStart: _pauseAll,
      dropEnabled: _active == 0,
      showAppBar: false,
    );
    Widget page(int index, FocusScopeNode node, Widget child) => TickerMode(
          enabled: _active == index,
          child: FocusScope(node: node, child: child),
        );
    final stack = IndexedStack(
      index: _active,
      children: [
        page(0, _homeFocus, home),
        for (final (i, t) in _tabs.indexed)
          page(
            i + 1,
            t.focus,
            PlayerScreen(
              key: ValueKey('playerTab_${t.id}'),
              path: t.path,
              engine: widget.engine,
              userPresets: widget.presets,
              archive: widget.archive,
              spectrogramOptions: widget.spectrogramOptions,
              pollInterval: widget.pollInterval,
              handle: t.handle,
              autoPlay: false,
              onBack: () => _activate(0),
              showAppBar: false,
            ),
          ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.keyW, control: !_isMac, meta: _isMac): _closeActive,
        const SingleActivator(LogicalKeyboardKey.tab, control: true): () => _cycle(1),
        const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true): () => _cycle(-1),
        SingleActivator(LogicalKeyboardKey.comma, control: !_isMac, meta: _isMac): () => showSettingsDialog(context),
        const SingleActivator(LogicalKeyboardKey.f1): () => showShortcutsDialog(context),
      },
      child: Material(
        child: Column(
          children: [
            _TabBar(
              tabs: _tabs,
              active: _active,
              dragging: _dragging,
              onSelect: _activate,
              onClose: _close,
              trailing: [
                _memoryChip(context),
                const SizedBox(width: AppSpacing.sm),
                IconButton(
                  tooltip: AppLocalizations.of(context).settingsTooltip,
                  icon: const AppIcon(AppIcons.settings),
                  onPressed: () => showSettingsDialog(context),
                ),
                IconButton(
                  tooltip: AppLocalizations.of(context).shortcutsTooltip,
                  icon: const AppIcon(AppIcons.keyboard),
                  onPressed: () => showShortcutsDialog(context),
                ),
                IconButton(
                  tooltip: AppLocalizations.of(context).aboutTooltip,
                  icon: const AppIcon(AppIcons.info),
                  onPressed: widget.onAbout,
                ),
              ],
            ),
            Expanded(
              // 재생 탭을 보고 있을 때 놓은 파일도 탭으로 연다 (홈 탭에서는 홈 화면이 받아 Drop Zone을 강조한다).
              child: DropTarget(
                enable: _active != 0,
                onDragEntered: (_) => setState(() => _dragging = true),
                onDragExited: (_) => setState(() => _dragging = false),
                onDragDone: (details) {
                  setState(() => _dragging = false);
                  _openFiles([for (final f in details.files) f.path]);
                },
                child: stack,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 앱의 메모리 사용량 (이 프로세스의 RSS). 올리면 최고치와, 재생 탭을 보고 있으면 그 탭의 작업 사본 크기가 보인다.
extension on _WorkspaceState {
  Widget _memoryChip(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final used = _active > 0 ? _tabs[_active - 1].handle.workBytes : 0;
    final tip = [
      l10n.memoryTooltip(formatBytes(_rss), formatBytes(_peakRss)),
      if (used > 0) l10n.historyDisk(formatBytes(used)),
    ].join('\n');
    return Tooltip(
      message: tip,
      child: Row(
        key: const ValueKey('memoryInfo'),
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIcons.memory, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.xs),
          Text(
            l10n.memoryLabel(formatBytes(_rss)),
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]).merge(theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

/// 맨 위 탭 줄 (앱의 제목줄): [홈] [파일 탭…] [▾] · · · [메모리] [설정] [정보].
/// 재생 중인 탭은 주색 바탕과 스피커 표시가 붙고, 표시를 누르면 일시정지한다. 보고 있는 탭은 아래에 주색 선을 긋는다.
class _TabBar extends StatefulWidget {
  const _TabBar({
    required this.tabs,
    required this.active,
    required this.dragging,
    required this.onSelect,
    required this.onClose,
    required this.trailing,
  });

  final List<_FileTab> tabs;
  final int active;

  /// 재생 탭 위로 파일을 끌고 있다: 줄 아래에 주색 선을 그어 놓으면 탭이 생긴다는 것을 보인다.
  final bool dragging;
  final void Function(int index) onSelect;
  final void Function(_FileTab tab) onClose;

  /// 오른쪽 끝에 붙는 것들 (메모리 · 설정 · 정보).
  final List<Widget> trailing;

  static const height = 40.0;

  /// 파일 탭의 폭: 자리가 넉넉하면 [maxTabWidth], 모자라면 나눠 좁아지다가 [minTabWidth]에서 멈추고 스크롤한다.
  static const minTabWidth = 110.0, maxTabWidth = 220.0;
  static const _menuWidth = 40.0;

  @override
  State<_TabBar> createState() => _TabBarState();
}

class _TabBarState extends State<_TabBar> {
  final _scroll = ScrollController();

  /// 마지막으로 잰 파일 탭 폭과 보이는 폭 (보고 있는 탭을 화면 안으로 끌어올 때 쓴다).
  double _tabWidth = _TabBar.maxTabWidth, _viewWidth = 0;

  @override
  void didUpdateWidget(_TabBar old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active || old.tabs.length != widget.tabs.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 보고 있는 파일 탭이 가려져 있으면 보이게 옮긴다.
  void _reveal() {
    if (!mounted || !_scroll.hasClients || widget.active == 0) return;
    final left = (widget.active - 1) * _tabWidth, right = left + _tabWidth;
    final offset = _scroll.offset;
    double? to;
    if (left < offset) {
      to = left;
    } else if (right > offset + _viewWidth) {
      to = right - _viewWidth;
    }
    if (to == null) return;
    _scroll.animateTo(to.clamp(0.0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 160), curve: Curves.easeOut);
  }

  /// 마우스 휠(세로)로도 탭 줄을 가로로 민다.
  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    final delta = e.scrollDelta.dx != 0 ? e.scrollDelta.dx : e.scrollDelta.dy;
    _scroll.jumpTo((_scroll.offset + delta).clamp(0.0, _scroll.position.maxScrollExtent));
  }

  /// 화면 밖으로 밀려 안 보이는(일부만 보여도) 탭 가운데 재생 중인 것이 있는가.
  bool _hiddenPlaying() {
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    for (final (i, t) in widget.tabs.indexed) {
      if (!t.handle.playing) continue;
      final left = i * _tabWidth, right = left + _tabWidth;
      if (left < offset - 0.5 || right > offset + _viewWidth + 0.5) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tabs = widget.tabs;
    return ListenableBuilder(
      listenable: Listenable.merge([for (final t in tabs) t.handle]),
      builder: (context, _) => Material(
        key: const ValueKey('workspaceTabs'),
        color: theme.appBarTheme.backgroundColor ?? scheme.surface,
        child: Container(
          height: _TabBar.height,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: widget.dragging ? scheme.primary : scheme.outlineVariant, width: widget.dragging ? 2 : 1),
            ),
          ),
          child: Stack(
            children: [
              const Positioned.fill(child: FocusTint()),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(width: AppSpacing.sm),
                  // [홈]은 스크롤 밖에 고정해 탭이 많아도 늘 보인다.
                  _TabButton(
                    key: const ValueKey('tabHome'),
                    selected: widget.active == 0,
                    onTap: () => widget.onSelect(0),
                    leading: AppIcon(AppIcons.home, size: 16, color: widget.active == 0 ? scheme.primary : scheme.onSurfaceVariant),
                    label: Text(l10n.tabHome),
                  ),
                  Expanded(child: LayoutBuilder(builder: (context, box) => _fileTabs(context, box.maxWidth))),
                  const SizedBox(width: AppSpacing.md),
                  ...widget.trailing,
                  const SizedBox(width: AppSpacing.sm),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fileTabs(BuildContext context, double width) {
    final tabs = widget.tabs;
    if (tabs.isEmpty) return const SizedBox.shrink();
    final overflow = tabs.length * _TabBar.minTabWidth > width;
    final view = overflow ? width - _TabBar._menuWidth : width;
    _viewWidth = view;
    _tabWidth = overflow ? _TabBar.minTabWidth : (view / tabs.length).clamp(_TabBar.minTabWidth, _TabBar.maxTabWidth).floorToDouble();
    final row = Listener(
      onPointerSignal: _onWheel,
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final (i, t) in tabs.indexed) SizedBox(width: _tabWidth, child: _fileTab(context, i, t))],
        ),
      ),
    );
    // 넘치든 아니든 같은 구조로 둔다 (스크롤 뷰가 새로 만들어지며 컨트롤러가 두 번 붙지 않게).
    return Row(
      children: [
        SizedBox(width: view, child: row),
        if (overflow)
          SizedBox(width: _TabBar._menuWidth, child: ListenableBuilder(listenable: _scroll, builder: (context, _) => _overflowMenu(context))),
      ],
    );
  }

  Widget _fileTab(BuildContext context, int i, _FileTab t) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final playing = t.handle.playing;
    return _TabButton(
      key: ValueKey('tab_${t.path}'),
      selected: widget.active == i + 1,
      playing: playing,
      expand: true,
      onTap: () => widget.onSelect(i + 1),
      onMiddleClick: () => widget.onClose(t),
      tooltip: t.path,
      leading: playing
          ? IconButton(
              key: ValueKey('tabPlaying_${t.path}'),
              tooltip: l10n.tabPlaying,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 24, height: 24),
              icon: AppIcon(AppIcons.speakerHigh, size: 16, color: scheme.primary),
              onPressed: t.handle.pause,
            )
          : AppIcon(AppIcons.audioFile, size: 16, color: scheme.onSurfaceVariant),
      label: Text(
        p.basename(t.path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        // 파일 이름은 사용자 콘텐츠라 시스템 글꼴로 보인다 (fonts.md §3).
        style: AppFonts.userContent.copyWith(
          color: playing ? scheme.primary : null,
          fontWeight: playing ? FontWeight.w600 : null,
        ),
      ),
      trailing: IconButton(
        key: ValueKey('tabClose_${t.path}'),
        tooltip: l10n.tabClose(_isMac ? '⌘W' : 'Ctrl+W'),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 24, height: 24),
        icon: const AppIcon(AppIcons.close, size: 14),
        onPressed: () => widget.onClose(t),
      ),
    );
  }

  /// [▾ 탭 목록]: 열린 파일을 모두 보이고 고르면 그 탭으로 간다. 가려진 탭이 재생 중이면 점을 붙인다.
  Widget _overflowMenu(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final hiddenPlaying = _hiddenPlaying();
    return PopupMenuButton<int>(
      key: const ValueKey('tabOverflow'),
      tooltip: l10n.tabList,
      padding: EdgeInsets.zero,
      onSelected: widget.onSelect,
      itemBuilder: (context) => [
        for (final (i, t) in widget.tabs.indexed)
          PopupMenuItem<int>(
            key: ValueKey('tabListItem_${t.path}'),
            value: i + 1,
            child: Row(
              children: [
                AppIcon(
                  t.handle.playing ? AppIcons.speakerHigh : AppIcons.audioFile,
                  size: 16,
                  color: t.handle.playing ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    p.basename(t.path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.userContent.copyWith(
                      color: t.handle.playing ? scheme.primary : null,
                      fontWeight: widget.active == i + 1 ? FontWeight.w600 : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Center(
        child: Badge(
          key: hiddenPlaying ? const ValueKey('tabHiddenPlaying') : null,
          isLabelVisible: hiddenPlaying,
          smallSize: 8,
          backgroundColor: scheme.primary,
          child: AppIcon(AppIcons.chevronDown, size: 18, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    super.key,
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.label,
    this.playing = false,
    this.expand = false,
    this.trailing,
    this.tooltip,
    this.onMiddleClick,
  });

  final bool selected;
  final bool playing;

  /// 정해진 폭을 채운다 (파일 탭). 이름은 남는 자리에서 말줄임한다.
  final bool expand;
  final VoidCallback onTap;
  final VoidCallback? onMiddleClick;
  final Widget leading;
  final Widget label;
  final Widget? trailing;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final page = theme.scaffoldBackgroundColor;
    final Color background;
    if (selected) {
      // 보고 있는 탭은 아래 화면과 같은 바탕으로 이어진다.
      background = playing ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.10), page) : page;
    } else {
      background = playing ? scheme.primary.withValues(alpha: 0.14) : Colors.transparent;
    }
    final text = DefaultTextStyle.merge(
      style: theme.textTheme.bodyMedium!.copyWith(color: selected ? scheme.onSurface : scheme.onSurfaceVariant),
      child: label,
    );
    Widget tab = Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, right: 2),
      child: Material(
        color: background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.tile)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.tile)),
          child: Container(
            padding: EdgeInsets.only(left: AppSpacing.md, right: trailing == null ? AppSpacing.md : AppSpacing.xs),
            decoration: BoxDecoration(
              // 보고 있는 탭은 아래에 주색 선을 긋는다. 재생 중 표시(바탕·스피커)와는 따로다.
              border: Border(bottom: BorderSide(color: selected ? scheme.primary : Colors.transparent, width: 2)),
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              children: [
                leading,
                const SizedBox(width: AppSpacing.sm),
                if (expand) Expanded(child: text) else text,
                if (trailing != null) ...[const SizedBox(width: AppSpacing.xs), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
    if (onMiddleClick != null) {
      tab = Listener(
        onPointerDown: (e) {
          if (e.buttons == kMiddleMouseButton) onMiddleClick!();
        },
        child: tab,
      );
    }
    if (tooltip != null) tab = Tooltip(message: tooltip!, waitDuration: const Duration(milliseconds: 600), child: tab);
    return tab;
  }
}
