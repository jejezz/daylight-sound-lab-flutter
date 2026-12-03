import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../window/focus_tint.dart';
import 'audio_engine.dart';
import 'axis_ticks.dart';
import 'export_dialog.dart';
import 'selection.dart';
import 'spectrogram.dart';
import 'spectrogram_view.dart';
import 'view_range.dart';
import 'waveform.dart';
import 'waveform_view.dart';
import 'zoom_controls.dart';

/// 표의 숫자처럼 자릿수를 맞춘다 (fonts.md §4).
const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// 내보낼 파일의 저장 위치를 사용자에게 묻는다. 취소하면 null. 기본은 운영체제의 "저장" 창이다.
typedef SavePathPicker = Future<String?> Function(String suggestedName);

Future<String?> pickExportSavePath(String suggestedName) async {
  final ext = p.extension(suggestedName).replaceFirst('.', '').toLowerCase();
  final location = await getSaveLocation(
    suggestedName: suggestedName,
    acceptedTypeGroups: [XTypeGroup(label: ext.toUpperCase(), extensions: [ext])],
  );
  return location?.path;
}

/// 파일 하나를 재생하는 화면. 열기 → 정보·탐색 막대·재생 단추.
/// 단축키: Space 재생/일시정지, ←/→ 5초, Home 처음으로, Esc 돌아가기.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.path,
    required this.engine,
    this.pollInterval = const Duration(milliseconds: 50),
    this.pickSavePath = pickExportSavePath,
  });

  final String path;
  final AudioEngine engine;

  /// 내보낼 곳을 고르는 창. 테스트에서 바꾼다.
  final SavePathPicker pickSavePath;

  /// 위치를 읽는 간격. 테스트에서 줄이거나 늘린다.
  final Duration pollInterval;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _step = Duration(seconds: 5);

  /// 이 높이 이상이면 파형·스펙트로그램이 남는 높이를 다 쓴다. 미만이면 고정 높이로 그리고 스크롤한다.
  static const _expandMinHeight = 600.0;

  PlaybackSession? _session;
  String? _openError;
  PlaybackStatus _status = const PlaybackStatus(
    position: Duration.zero,
    playing: false,
    finished: false,
  );
  Timer? _poll;
  double _volume = 1.0;

  /// 탐색 막대·파형을 끄는 동안의 값(밀리초). 놓을 때 한 번만 seek한다.
  double? _dragMs;

  /// 파일 전체의 파형. 계산하는 동안은 같은 높이의 자리표시가 보이고, 실패하면 탐색 막대로 바뀐다.
  Waveform? _waveform;
  bool _waveformPending = true;

  /// 파일 전체의 스펙트로그램. 파형과 같이 따로 계산하며, 실패하면 그냥 안 보인다.
  Spectrogram? _spectrogram;
  bool _spectrogramPending = true;

  /// 파형·스펙트로그램이 함께 보는 확대 범위. 길이를 알면 만든다 (배율 1.0 = 전체).
  ViewRange? _view;

  /// Shift+끌기로 고른 구간. 반복·노이즈 기준으로 쓴다.
  final _selection = SelectionRange();

  /// 재생 위치가 화면 끝을 넘어가면 따라간다. 직접 옮겨 둔 화면은 되돌리지 않는다 (넘어가는 순간에만).
  bool _follow = true;
  bool _playheadInView = true;

  /// 노이즈 감소. 프로파일은 처음 켤 때 파일에서 재서 이어 쓴다.
  bool _noiseOn = false;
  bool _noiseMeasuring = false;
  bool _noiseFailed = false;
  double _noiseStrength = 0.5;

  /// 프로파일을 사용자가 고른 구간에서 쟀다 (아니면 파일에서 자동으로).
  bool _noiseFromSelection = false;
  bool _noiseRangeFailed = false;

  ExportTask? _exportTask;
  NoiseProfile? _noiseProfile;

  @override
  void initState() {
    super.initState();
    _selection.addListener(_syncLoop);
    _open();
  }

  Future<void> _open() async {
    try {
      final session = await widget.engine.open(widget.path);
      if (!mounted) {
        session.dispose();
        return;
      }
      setState(() => _session = session);
      session.setVolume(_volume);
      session.play();
      _poll = Timer.periodic(widget.pollInterval, (_) => _refresh());
      _refresh();
      unawaited(_loadWaveform());
      unawaited(_loadSpectrogram());
    } on AudioOpenException catch (e) {
      if (mounted) setState(() => _openError = e.message);
    }
  }

  /// 재생은 이미 시작했다. 파형은 따로 계산해 오는 대로 보인다. 실패해도 재생에는 영향이 없다.
  Future<void> _loadWaveform() async {
    try {
      final w = await widget.engine.waveform(widget.path);
      if (mounted) {
        setState(() {
          _waveform = w.isEmpty ? null : w;
          _waveformPending = false;
        });
      }
    } on AudioOpenException {
      // 파형 없이 탐색 막대로 계속한다.
      if (mounted) setState(() => _waveformPending = false);
    }
  }

  Future<void> _loadSpectrogram() async {
    try {
      final s = await widget.engine.spectrogram(widget.path);
      if (mounted) {
        setState(() {
          _spectrogram = s.isEmpty ? null : s;
          _spectrogramPending = false;
        });
      }
    } on AudioOpenException {
      if (mounted) setState(() => _spectrogramPending = false);
    }
  }

  Future<void> _setNoiseReduction(bool on) async {
    if (!on) {
      setState(() {
        _noiseOn = false;
        _noiseFailed = false;
      });
      _session?.setNoiseReduction(null, _noiseStrength);
      return;
    }
    setState(() {
      _noiseOn = true;
      _noiseFailed = false;
    });
    if (_noiseProfile == null) {
      setState(() => _noiseMeasuring = true);
      try {
        _noiseProfile = await widget.engine.noiseProfile(widget.path);
      } on AudioOpenException {
        if (mounted) {
          setState(() {
            _noiseMeasuring = false;
            _noiseOn = false;
            _noiseFailed = true;
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() => _noiseMeasuring = false);
    }
    // 측정하는 동안 다시 끈 경우는 걸지 않는다.
    if (_noiseOn) _applyNoiseReduction();
  }

  void _applyNoiseReduction() => _session?.setNoiseReduction(_noiseProfile, _noiseStrength);

  void _refresh() {
    final status = _session?.status();
    if (status != null && status != _status && mounted) {
      setState(() => _status = status);
    }
    if (status != null) {
      _followPlayhead(status);
    }
  }

  /// 내보내기: 범위·형식을 묻고, 저장 위치를 묻고, 엔진이 쓴다 (재생은 계속된다).
  /// 진행률은 도구 줄에 보이고 [중지]로 멈출 수 있다.
  Future<void> _export() async {
    final d = _duration;
    if (_exportTask != null || d == null) return;
    final secs = d.inMicroseconds / 1e6;
    final selection = _selection.isEmpty ? null : (from: _selection.start * secs, span: _selection.length * secs);
    final choice = await showExportDialog(
      context,
      selectionLabel: selection == null
          ? null
          : '${formatTick(selection.from, 0.001)} – ${formatTick(selection.from + selection.span, 0.001)}',
      noiseActive: _noiseOn && _noiseProfile != null,
      sourceRate: _session?.info.sampleRate,
    );
    if (choice == null || !mounted) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final base = p.basenameWithoutExtension(widget.path);
    final ext = '.${choice.format.extension}';
    final name = '$base${choice.denoise ? '-denoised' : ''}${choice.selectionOnly ? '-clip' : ''}$ext';
    final picked = await widget.pickSavePath(name);
    if (picked == null || !mounted) return;
    final dest = picked.toLowerCase().endsWith(ext) ? picked : '$picked$ext';
    if (p.equals(dest, widget.path)) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.playerExportSameFile)));
      return;
    }
    final task = widget.engine.exportAudio(
      widget.path,
      dest,
      format: choice.format,
      startSec: choice.selectionOnly && selection != null ? selection.from : 0,
      spanSec: choice.selectionOnly && selection != null ? selection.span : 0,
      bits: choice.bits,
      sampleRate: choice.sampleRate,
      noise: choice.denoise ? _noiseProfile : null,
      strength: _noiseStrength,
    );
    setState(() => _exportTask = task);
    String? message;
    try {
      await task.result;
      message = l10n.playerExported(p.basename(dest));
    } on ExportCancelled {
      message = l10n.playerExportCancelled;
    } on AudioOpenException catch (e) {
      message = l10n.playerExportFailed(e.message);
    }
    // 화면을 떠나며 멈춘 경우에는 알릴 곳이 없다.
    if (!mounted) return;
    setState(() => _exportTask = null);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// 내보내는 동안 도구 줄에 보이는 진행률과 [중지] 단추.
  Widget _exportProgress(AppLocalizations l10n, ExportTask task) {
    return ValueListenableBuilder<double>(
      valueListenable: task.progress,
      builder: (context, value, _) => Row(
        key: const ValueKey('exportProgress'),
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, value: value > 0 ? value : null)),
          const SizedBox(width: AppSpacing.sm),
          Flexible(child: Text(l10n.playerExportProgress((value * 100).floor()), overflow: TextOverflow.ellipsis)),
          const SizedBox(width: AppSpacing.xs),
          TextButton(key: const ValueKey('exportStop'), onPressed: task.cancel, child: Text(l10n.playerExportStop)),
        ],
      ),
    );
  }

  /// 엔진에 걸어 둔 반복 구간 (밀리초). 같은 구간을 다시 보내지 않으려고 기억한다.
  (int, int)? _loopApplied;
  Timer? _loopDebounce;

  /// 구간 반복: 선택·반복 단추가 바뀌면 엔진에 알린다. 되풀이는 엔진이 끊김 없이 한다.
  /// 켜거나 끌 때는 바로, 켠 채 구간 끝을 끄는 동안에는 손을 멈춘 뒤 한 번만 보낸다 (보낼 때마다 버퍼를 다시 채우므로).
  void _syncLoop() {
    final d = _duration;
    if (d == null || d.inMicroseconds <= 0) return;
    final want = _selection.loop && !_selection.isEmpty
        ? ((_selection.start * d.inMilliseconds).round(), (_selection.end * d.inMilliseconds).round())
        : null;
    if (want == _loopApplied) return;
    _loopDebounce?.cancel();
    if (want == null || _loopApplied == null) {
      _applyLoop(want);
    } else {
      _loopDebounce = Timer(const Duration(milliseconds: 150), () => _applyLoop(want));
    }
  }

  void _applyLoop((int, int)? range) {
    final s = _session;
    if (s == null) return;
    _loopApplied = range;
    if (range == null) {
      s.clearLoop();
    } else {
      s.setLoop(Duration(milliseconds: range.$1), Duration(milliseconds: range.$2));
    }
  }

  void _seekFraction(double f) {
    final d = _duration;
    if (d == null) return;
    _seek(Duration(microseconds: (f * d.inMicroseconds).round()));
  }

  /// 구간 재생: 구간 시작으로 가서 재생한다.
  void _playSelection() {
    if (_selection.isEmpty) return;
    _seekFraction(_selection.start);
    _session?.play();
    _refresh();
  }

  /// 고른 구간을 노이즈로 쓴다: 그 구간에서 프로파일을 새로 재서 켜고 건다.
  Future<void> _useSelectionAsNoise() async {
    final d = _duration;
    if (_selection.isEmpty || d == null || _noiseMeasuring) return;
    final secs = d.inMicroseconds / 1e6;
    final from = _selection.start * secs, span = _selection.length * secs;
    setState(() {
      _noiseMeasuring = true;
      _noiseRangeFailed = false;
    });
    try {
      final p = await widget.engine.noiseProfileRange(widget.path, startSec: from, spanSec: span);
      if (!mounted) return;
      setState(() {
        _noiseProfile = p;
        _noiseFromSelection = true;
        _noiseOn = true;
        _noiseFailed = false;
        _noiseMeasuring = false;
      });
      _applyNoiseReduction();
    } on AudioOpenException {
      if (mounted) {
        setState(() {
          _noiseMeasuring = false;
          _noiseRangeFailed = true;
        });
      }
    }
  }

  /// 선택 구간 기준을 버리고 파일에서 자동으로 다시 잰다.
  void _resetNoiseToAuto() {
    setState(() {
      _noiseProfile = null;
      _noiseFromSelection = false;
      _noiseRangeFailed = false;
      _noiseOn = false;
    });
    _setNoiseReduction(true);
  }

  /// 확대해 보는 중에 재생 위치가 화면 오른쪽 끝을 넘어가면 그 지점부터 다음 화면을 보인다.
  void _followPlayhead(PlaybackStatus status) {
    final v = _view, d = _duration;
    if (v == null || d == null || d.inMicroseconds <= 0) return;
    final f = (status.position.inMicroseconds / d.inMicroseconds).clamp(0.0, 1.0);
    final inView = v.contains(f);
    if (_follow && status.playing && v.zoom > 1 && _playheadInView && !inView && f > v.end) v.pageTo(f);
    _playheadInView = v.contains(f);
  }

  /// 길이를 알게 되면 만든다 (헤더에 길이가 없는 파일은 파형이 오고 나서).
  ViewRange? get _viewRange {
    if (_view != null) return _view;
    final d = _duration, s = _session;
    if (d == null || s == null || d.inMicroseconds <= 0) return null;
    return _view = ViewRange(durationSec: d.inMicroseconds / 1e6, sampleRate: s.info.sampleRate);
  }

  @override
  void dispose() {
    _view?.dispose();
    _loopDebounce?.cancel();
    _selection.removeListener(_syncLoop);
    _selection.dispose();
    _poll?.cancel();
    _exportTask?.cancel(); // 화면을 떠나면 내보내기도 멈춘다 (부분 파일은 엔진이 지운다)
    _session?.dispose();
    super.dispose();
  }

  Duration? get _duration => _session?.info.duration ?? _waveform?.duration;

  void _togglePlay() {
    final s = _session;
    if (s == null) return;
    _status.playing ? s.pause() : s.play();
    _refresh();
  }

  void _stop() {
    final s = _session;
    if (s == null) return;
    s.pause();
    s.seek(Duration.zero);
    _refresh();
  }

  void _seek(Duration to) {
    final s = _session;
    if (s == null) return;
    final max = _duration;
    var target = to < Duration.zero ? Duration.zero : to;
    if (max != null && target > max) target = max;
    s.seek(target);
    _refresh();
  }

  void _setVolume(double v) {
    setState(() => _volume = v);
    _session?.setVolume(v);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _seek(_status.position - _step),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _seek(_status.position + _step),
        const SingleActivator(LogicalKeyboardKey.home): () =>
            _seek(Duration.zero),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            flexibleSpace: const FocusTint(),
            title: Text(l10n.playerTitle),
          ),
          // 창 폭을 다 쓴다: 파형·스펙트로그램은 넓을수록 자세히 보인다.
          body: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: _openError != null
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 880),
                      child: _OpenError(path: widget.path, message: _openError!),
                    ),
                  )
                : _session == null
                ? const Center(child: CircularProgressIndicator())
                : _body(context, l10n, _session!),
          ),
        ),
      ),
    );
  }

  /// 노이즈 줄의 상태 칸: 재는 중 · 오류 · 선택 구간 기준([자동으로]) 가운데 하나, 아니면 빈 칸.
  Widget _noiseStatus(AppLocalizations l10n, ThemeData theme, ColorScheme scheme) {
    final muted = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final error = theme.textTheme.bodyMedium?.copyWith(color: scheme.error);
    if (_noiseMeasuring) {
      return Row(
        children: [
          const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: AppSpacing.sm),
          Flexible(child: Text(l10n.playerNoiseAnalyzing, key: const ValueKey('noiseMeasuring'), style: muted, overflow: TextOverflow.ellipsis)),
        ],
      );
    }
    if (_noiseRangeFailed) {
      return Text(l10n.playerNoiseRangeFailed, key: const ValueKey('noiseRangeFailed'), style: error, maxLines: 2, overflow: TextOverflow.ellipsis);
    }
    if (_noiseFailed) {
      return Text(l10n.playerNoiseFailed, key: const ValueKey('noiseFailed'), style: error, maxLines: 2, overflow: TextOverflow.ellipsis);
    }
    if (_noiseFromSelection) {
      return Row(
        children: [
          Flexible(child: Text(l10n.playerNoiseFromSelection, key: const ValueKey('noiseFromSelection'), style: muted, overflow: TextOverflow.ellipsis)),
          TextButton(
            key: const ValueKey('noiseAuto'),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: _resetNoiseToAuto,
            child: Text(l10n.playerNoiseAuto),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  /// 노이즈 감소 스위치와 강도. 켜면 파일의 가장 조용한 구간을 노이즈로 재고, 재생 소리에만 건다.
  Widget _noiseControl(AppLocalizations l10n, ThemeData theme, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Switch(
                key: const ValueKey('noiseSwitch'),
                value: _noiseOn,
                onChanged: _noiseMeasuring ? null : _setNoiseReduction,
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(l10n.playerNoiseReduction, style: theme.textTheme.titleMedium),
              const SizedBox(width: AppSpacing.md),
              // 상태는 한 칸에 번갈아 보인다: 줄이 늘고 줄어 화면이 출렁이지 않게 한다.
              Expanded(child: Align(alignment: Alignment.centerLeft, child: _noiseStatus(l10n, theme, scheme))),
              Text(l10n.playerNoiseStrength, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
              SizedBox(
                width: 160,
                child: Slider(
                  key: const ValueKey('noiseStrength'),
                  value: _noiseStrength,
                  label: '${(_noiseStrength * 100).round()}%',
                  semanticFormatterCallback: (v) => '${l10n.playerNoiseStrength} ${(v * 100).round()}%',
                  onChanged: _noiseOn ? (v) => setState(() => _noiseStrength = v) : null,
                  // 끄는 동안은 소리를 다시 채우지 않고 놓을 때 한 번만 건다.
                  onChangeEnd: _noiseOn && !_noiseMeasuring ? (_) => _applyNoiseReduction() : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AppLocalizations l10n,
    PlaybackSession session,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final info = session.info;
    final duration = _duration;
    final positionMs = _dragMs ?? _status.position.inMilliseconds.toDouble();
    final maxMs = (duration?.inMilliseconds ?? 0).toDouble();
    // 창이 낮아 내용이 넘치면 고정 높이로 그리고 스크롤한다. 넉넉하면 파형·스펙트로그램이 남는 높이를 나눠 쓴다.
    return LayoutBuilder(
      builder: (context, box) {
        final expand = box.maxHeight >= _expandMinHeight;
        final column = _column(context, l10n, session, theme, scheme, info, duration, positionMs, maxMs, expand);
        if (expand) return SizedBox(height: box.maxHeight, child: column);
        return SingleChildScrollView(child: column);
      },
    );
  }

  Widget _column(
    BuildContext context,
    AppLocalizations l10n,
    PlaybackSession session,
    ThemeData theme,
    ColorScheme scheme,
    AudioInfo info,
    Duration? duration,
    double positionMs,
    double maxMs,
    bool expand,
  ) {
    final view = maxMs > 0 ? _viewRange : null;
    final hasWave = _waveform != null && view != null;
    final hasSpec = _spectrogram != null && view != null;
    void seekFraction(double f) {
      _seek(Duration(milliseconds: (f * maxMs).round()));
      setState(() => _dragMs = null);
    }

    final seekSlider = Slider(
      key: const ValueKey('seek'),
      value: maxMs <= 0 ? 0 : positionMs.clamp(0, maxMs),
      max: maxMs <= 0 ? 1 : maxMs,
      onChanged: maxMs <= 0 ? null : (v) => setState(() => _dragMs = v),
      onChangeEnd: maxMs <= 0
          ? null
          : (v) {
              _seek(Duration(milliseconds: v.round()));
              setState(() => _dragMs = null);
            },
    );

    // 넉넉한 창에서는 남는 높이를 파형(2)·스펙트로그램(3)이 나눠 쓴다.
    Widget fill(Widget w, int flex) => expand ? Expanded(flex: flex, child: w) : w;
    // 눈금 칸과 그림을 한 줄로: 낮은 창에서는 고정 높이를 준다 (stretch는 높이가 정해져야 한다).
    // 카드 테두리에 그림이 붙지 않도록 양옆을 비운다 (머리줄은 카드 폭을 다 쓴다).
    Widget inset(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md), child: w);
    Widget pane(Widget row, double height, int flex) => expand ? Expanded(flex: flex, child: row) : SizedBox(height: height, child: row);
    return Column(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FileHeader(path: widget.path, info: info),
        SizedBox(height: expand ? AppSpacing.lg : AppSpacing.xxl),
        if (_status.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Text(
              l10n.playerError(_status.error!),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        // 파형을 못 만들었어도 탐색은 막대로 할 수 있어야 한다.
        if (!hasWave && !_waveformPending && hasSpec) seekSlider,
        if (hasWave || hasSpec)
          fill(
            AnalysisCard(
              child: Column(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasWave) ...[
                    PaneHeader(
                      icon: AppIcons.waveform,
                      title: l10n.playerWaveformTitle,
                      actions: [
                        TimeZoomGroup(view: view),
                        FollowToggle(follow: _follow, onChanged: (v) => setState(() => _follow = v)),
                      ],
                    ),
                    inset(TimeRuler(view: view)),
                    pane(
                      inset(Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const AmplitudeGutter(),
                          Expanded(
                            child: WaveformView(
                              key: const ValueKey('waveform'),
                              waveform: _waveform!,
                              view: view,
                              fraction: (positionMs / maxMs).clamp(0.0, 1.0),
                              semanticLabel: l10n.playerWaveform,
                              hint: l10n.playerHintTime,
                              selection: _selection,
                              onScrub: (f) => setState(() => _dragMs = f * maxMs),
                              onSeek: seekFraction,
                              loadDetail: (start, span, cols) =>
                                  widget.engine.waveformRange(widget.path, startSec: start, spanSec: span, columns: cols),
                            ),
                          ),
                        ],
                      )),
                      110,
                      2,
                    ),
                  ] else if (_waveformPending)
                    fill(WaveformPlaceholder(height: expand ? null : 110), 2),
                  if (hasSpec) ...[
                    PaneHeader(
                      icon: AppIcons.spectrogram,
                      title: l10n.playerSpectrogramTitle,
                      actions: [
                        if (!hasWave) TimeZoomGroup(view: view),
                        FreqZoomGroup(view: view),
                        if (!hasWave) FollowToggle(follow: _follow, onChanged: (v) => setState(() => _follow = v)),
                      ],
                    ),
                    if (!hasWave) inset(TimeRuler(view: view)),
                    pane(
                      inset(Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FreqGutter(view: view, nyquist: _spectrogram!.nyquist),
                          Expanded(
                            child: SpectrogramView(
                              key: const ValueKey('spectrogram'),
                              spectrogram: _spectrogram!,
                              view: view,
                              fraction: (positionMs / maxMs).clamp(0.0, 1.0),
                              semanticLabel: l10n.playerSpectrogram,
                              hint: l10n.playerHintFreq,
                              selection: _selection,
                              onScrub: (f) => setState(() => _dragMs = f * maxMs),
                              onSeek: seekFraction,
                              loadDetail: (start, span, cols, fft, lo, hi) => widget.engine.spectrogramRange(
                                widget.path,
                                startSec: start,
                                spanSec: span,
                                columns: cols,
                                fftSize: fft,
                                loHz: lo,
                                hiHz: hi,
                              ),
                            ),
                          ),
                        ],
                      )),
                      150,
                      3,
                    ),
                  ] else if (_spectrogramPending)
                    fill(SpectrogramPlaceholder(key: const ValueKey('spectrogramPending'), height: expand ? null : 150), 3),
                  inset(TimeScrollbar(view: view)),
                  const SizedBox(height: AppSpacing.sm),
                  SelectionBar(
                    selection: _selection,
                    durationSec: maxMs / 1000,
                    noiseBusy: _noiseMeasuring,
                    onPlay: _playSelection,
                    onUseAsNoise: _useSelectionAsNoise,
                  ),
                ],
              ),
            ),
            5,
          )
        else ...[
          if (_waveformPending)
            fill(WaveformPlaceholder(height: expand ? null : 110), 2)
          else
            seekSlider,
          if (_spectrogramPending) ...[
            const SizedBox(height: AppSpacing.sm),
            fill(SpectrogramPlaceholder(key: const ValueKey('spectrogramPending'), height: expand ? null : 150), 3),
          ],
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          child: Row(
            children: [
              Text(
                formatPosition(Duration(milliseconds: positionMs.round())),
                key: const ValueKey('position'),
                style: _tabular.merge(theme.textTheme.titleMedium),
              ),
              const Spacer(),
              Text(
                duration == null ? '--:--' : formatPosition(duration),
                key: const ValueKey('duration'),
                style: _tabular.merge(theme.textTheme.titleMedium),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _noiseControl(l10n, theme, scheme),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _exportTask == null
                    ? TextButton.icon(
                        key: const ValueKey('exportButton'),
                        icon: const AppIcon(AppIcons.export, size: 18),
                        label: Text(l10n.playerExport),
                        onPressed: _export,
                      )
                    : _exportProgress(l10n, _exportTask!),
              ),
            ),
            IconButton(
              tooltip: l10n.playerRestart,
              icon: const AppIcon(AppIcons.skipBack),
              onPressed: () => _seek(Duration.zero),
            ),
            const SizedBox(width: AppSpacing.sm),
            SizedBox.square(
              dimension: 56,
              child: IconButton.filled(
                key: const ValueKey('playPause'),
                tooltip: _status.playing ? l10n.playerPause : l10n.playerPlay,
                iconSize: 28,
                icon: AppIcon(_status.playing ? AppIcons.pause : AppIcons.play),
                onPressed: _togglePlay,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            IconButton(
              tooltip: l10n.playerStop,
              icon: const AppIcon(AppIcons.stop),
              onPressed: _stop,
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: _VolumeControl(volume: _volume, onChanged: _setVolume),
              ),
            ),
          ],
        ),
        SizedBox(height: expand ? AppSpacing.md : AppSpacing.xl),
        Text(
          l10n.playerShortcutsHint,
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _FileHeader extends StatelessWidget {
  const _FileHeader({required this.path, required this.info});

  final String path;
  final AudioInfo info;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final facts = [
      info.codec,
      l10n.playerSampleRate(
        (info.sampleRate / 1000).toStringAsFixed(
          info.sampleRate % 1000 == 0 ? 0 : 1,
        ),
      ),
      switch (info.channels) {
        1 => l10n.playerMono,
        2 => l10n.playerStereo,
        final n => l10n.playerChannels(n),
      },
      if (info.bitsPerSample != null) l10n.playerBits(info.bitsPerSample!),
    ];
    return Row(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppRadius.tile),
          ),
          child: Center(
            child: AppIcon(AppIcons.audioFile, size: 32, color: scheme.primary),
          ),
        ),
        const SizedBox(width: AppSpacing.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 파일 이름은 사용자 콘텐츠라 시스템 글꼴 (fonts.md §3).
              Text(
                p.basename(path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.userContent.merge(theme.textTheme.titleLarge),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                facts.join(' · '),
                key: const ValueKey('facts'),
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VolumeControl extends StatelessWidget {
  const _VolumeControl({required this.volume, required this.onChanged});

  final double volume;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final icon = volume == 0
        ? AppIcons.speakerMute
        : (volume < 0.5 ? AppIcons.speakerLow : AppIcons.speakerHigh);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(
          icon,
          size: 20,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        SizedBox(
          width: 140,
          child: Slider(
            key: const ValueKey('volume'),
            value: volume,
            label: l10n.playerVolume,
            semanticFormatterCallback: (v) =>
                '${l10n.playerVolume} ${(v * 100).round()}%',
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _OpenError extends StatelessWidget {
  const _OpenError({required this.path, required this.message});

  final String path;
  final String message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIcons.missing, size: 48, color: theme.colorScheme.error),
          const SizedBox(height: AppSpacing.lg),
          Text(
            l10n.playerOpenFailed(p.basename(path)),
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          SelectableText(
            message,
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(l10n.playerBack),
          ),
        ],
      ),
    );
  }
}

/// 재생 위치 표시: 1시간 미만은 m:ss, 그 이상은 h:mm:ss.
String formatPosition(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${d.inMinutes}:${two(s)}';
}
