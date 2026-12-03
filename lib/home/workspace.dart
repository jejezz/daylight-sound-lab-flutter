import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../archive/edit_archive.dart';
import '../l10n/app_localizations.dart';
import '../player/audio_engine.dart';
import '../player/player_screen.dart';
import '../player/spectrogram_options.dart';
import '../player/user_presets.dart';
import '../record/record_screen.dart' show defaultRecordingsDir;
import '../record/record_settings.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'file_history.dart';
import 'home_screen.dart';

bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;

/// 앱의 바탕: 홈(Drop Zone + History) 탭과 연 파일마다 하나씩 붙는 재생 탭.
///
/// 파일을 놓거나 열면 재생 화면을 덮어 띄우지 않고 탭을 더한다 (이미 열린 파일이면 그 탭으로 간다).
/// 보이지 않는 탭도 그대로 살아 있어 재생이 이어지므로, 탭마다 재생 중 표시를 달아 어느 것이 소리를 내는지
/// 바로 알 수 있게 한다 (표시를 누르면 그 탭을 일시정지). 파일 탭이 없으면 탭 줄을 숨겨 홈만 보인다.
/// 단축키: Ctrl/⌘+W 탭 닫기, Ctrl+Tab·Ctrl+Shift+Tab 다음·이전 탭.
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
    this.recordingsDir = defaultRecordingsDir,
    this.pollInterval = const Duration(milliseconds: 50),
  });

  final FileHistory history;
  final AudioEngine engine;
  final VoidCallback onAbout;
  final UserPresets? presets;
  final EditArchive? archive;
  final SpectrogramOptions? spectrogramOptions;
  final RecordSettings? recordSettings;
  final Future<Directory> Function() recordingsDir;

  /// 재생 화면이 위치를 읽는 간격 (테스트에서 바꾼다).
  final Duration pollInterval;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

/// 열린 파일 탭 하나.
class _FileTab {
  _FileTab(this.id, this.path, {required this.autoPlay});

  final int id;
  final String path;
  final bool autoPlay;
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

  @override
  void dispose() {
    for (final t in _tabs) {
      t.dispose();
    }
    _homeFocus.dispose();
    super.dispose();
  }

  /// 놓거나 고른 경로를 연다: 오디오만 기록에 넣고 탭으로 연다. 여러 개면 모두 탭이 되고 첫 파일만 재생한다.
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
          _tabs.add(_FileTab(_nextId++, p.normalize(path), autoPlay: show == null));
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
      recordingsDir: widget.recordingsDir,
      onAbout: widget.onAbout,
      onOpenFiles: _openFiles,
      onRecordStart: _pauseAll,
      dropEnabled: _active == 0,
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
              autoPlay: t.autoPlay,
              onBack: () => _activate(0),
            ),
          ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.keyW, control: !_isMac, meta: _isMac): _closeActive,
        const SingleActivator(LogicalKeyboardKey.tab, control: true): () => _cycle(1),
        const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true): () => _cycle(-1),
      },
      child: Material(
        child: Column(
          children: [
            if (_tabs.isNotEmpty)
              _TabStrip(
                tabs: _tabs,
                active: _active,
                dragging: _dragging,
                onSelect: _activate,
                onClose: _close,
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

/// 위쪽 탭 줄: [홈] [파일…]. 재생 중인 탭은 주색 바탕과 스피커 표시가 붙고, 표시를 누르면 일시정지한다.
class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.tabs,
    required this.active,
    required this.dragging,
    required this.onSelect,
    required this.onClose,
  });

  final List<_FileTab> tabs;
  final int active;

  /// 재생 탭 위로 파일을 끌고 있다: 줄 아래에 주색 선을 그어 놓으면 탭이 생긴다는 것을 보인다.
  final bool dragging;
  final void Function(int index) onSelect;
  final void Function(_FileTab tab) onClose;

  static const height = 40.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([for (final t in tabs) t.handle]),
      builder: (context, _) => Container(
        key: const ValueKey('workspaceTabs'),
        height: height,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          border: Border(bottom: BorderSide(color: dragging ? scheme.primary : scheme.outlineVariant, width: dragging ? 2 : 1)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TabButton(
                key: const ValueKey('tabHome'),
                selected: active == 0,
                onTap: () => onSelect(0),
                leading: AppIcon(AppIcons.home, size: 16, color: active == 0 ? scheme.primary : scheme.onSurfaceVariant),
                label: Text(l10n.tabHome),
              ),
              for (final (i, t) in tabs.indexed)
                _TabButton(
                  key: ValueKey('tab_${t.path}'),
                  selected: active == i + 1,
                  playing: t.handle.playing,
                  onTap: () => onSelect(i + 1),
                  onMiddleClick: () => onClose(t),
                  tooltip: t.path,
                  leading: t.handle.playing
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
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      p.basename(t.path),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // 파일 이름은 사용자 콘텐츠라 시스템 글꼴로 보인다 (fonts.md §3).
                      style: AppFonts.userContent.copyWith(
                        color: t.handle.playing ? scheme.primary : null,
                        fontWeight: t.handle.playing ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  trailing: IconButton(
                    key: ValueKey('tabClose_${t.path}'),
                    tooltip: l10n.tabClose(_isMac ? '⌘W' : 'Ctrl+W'),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 24, height: 24),
                    icon: const AppIcon(AppIcons.close, size: 14),
                    onPressed: () => onClose(t),
                  ),
                ),
            ],
          ),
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
    this.trailing,
    this.tooltip,
    this.onMiddleClick,
  });

  final bool selected;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback? onMiddleClick;
  final Widget leading;
  final Widget label;
  final Widget? trailing;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Color background;
    if (selected) {
      background = playing ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.10), scheme.surface) : scheme.surface;
    } else {
      background = playing ? scheme.primary.withValues(alpha: 0.14) : Colors.transparent;
    }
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
              mainAxisSize: MainAxisSize.min,
              children: [
                leading,
                const SizedBox(width: AppSpacing.sm),
                DefaultTextStyle.merge(
                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                        color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                      ),
                  child: label,
                ),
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
