import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../window/focus_tint.dart';
import 'audio_engine.dart';
import 'spectrogram.dart';
import 'spectrogram_view.dart';
import 'waveform.dart';
import 'waveform_view.dart';

/// 표의 숫자처럼 자릿수를 맞춘다 (fonts.md §4).
const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// 파일 하나를 재생하는 화면. 열기 → 정보·탐색 막대·재생 단추.
/// 단축키: Space 재생/일시정지, ←/→ 5초, Home 처음으로, Esc 돌아가기.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.path,
    required this.engine,
    this.pollInterval = const Duration(milliseconds: 50),
  });

  final String path;
  final AudioEngine engine;

  /// 위치를 읽는 간격. 테스트에서 줄이거나 늘린다.
  final Duration pollInterval;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _step = Duration(seconds: 5);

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

  /// 노이즈 감소. 프로파일은 처음 켤 때 파일에서 재서 이어 쓴다.
  bool _noiseOn = false;
  bool _noiseMeasuring = false;
  bool _noiseFailed = false;
  double _noiseStrength = 0.5;
  NoiseProfile? _noiseProfile;

  @override
  void initState() {
    super.initState();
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
  }

  @override
  void dispose() {
    _poll?.cancel();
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
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: _openError != null
                    ? _OpenError(path: widget.path, message: _openError!)
                    : _session == null
                    ? const Center(child: CircularProgressIndicator())
                    : _body(context, l10n, _session!),
              ),
            ),
          ),
        ),
      ),
    );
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
              if (_noiseMeasuring) ...[
                const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  l10n.playerNoiseAnalyzing,
                  key: const ValueKey('noiseMeasuring'),
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              const Spacer(),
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
          if (_noiseFailed)
            Text(
              l10n.playerNoiseFailed,
              key: const ValueKey('noiseFailed'),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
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
    // 창이 낮아 내용이 넘치면 스크롤한다. 넉넉하면 세로 가운데.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: _column(context, l10n, session, theme, scheme, info, duration, positionMs, maxMs),
        ),
      ),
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
  ) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FileHeader(path: widget.path, info: info),
        const SizedBox(height: AppSpacing.xxl),
        if (_status.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Text(
              l10n.playerError(_status.error!),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        if (_waveform != null && maxMs > 0)
          WaveformView(
            key: const ValueKey('waveform'),
            waveform: _waveform!,
            fraction: (positionMs / maxMs).clamp(0.0, 1.0),
            semanticLabel: l10n.playerWaveform,
            onScrub: (f) => setState(() => _dragMs = f * maxMs),
            onSeek: (f) {
              _seek(Duration(milliseconds: (f * maxMs).round()));
              setState(() => _dragMs = null);
            },
          )
        else if (_waveformPending)
          const WaveformPlaceholder()
        else
          Slider(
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
          ),
        if (_spectrogram != null && maxMs > 0) ...[
          const SizedBox(height: AppSpacing.md),
          SpectrogramView(
            key: const ValueKey('spectrogram'),
            spectrogram: _spectrogram!,
            fraction: (positionMs / maxMs).clamp(0.0, 1.0),
            semanticLabel: l10n.playerSpectrogram,
            onScrub: (f) => setState(() => _dragMs = f * maxMs),
            onSeek: (f) {
              _seek(Duration(milliseconds: (f * maxMs).round()));
              setState(() => _dragMs = null);
            },
          ),
        ] else if (_spectrogramPending) ...[
          const SizedBox(height: AppSpacing.md),
          const SpectrogramPlaceholder(key: ValueKey('spectrogramPending')),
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
            const Spacer(),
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
        const SizedBox(height: AppSpacing.xl),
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
