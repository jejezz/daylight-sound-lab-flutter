import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_identity.dart';
import '../l10n/app_localizations.dart';
import '../player/audio_engine.dart';
import '../player/preview_player.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../window/focus_tint.dart';
import 'record_settings.dart';

/// 녹음 파일을 두는 기본 폴더: 문서 폴더 아래 앱 이름 폴더.
Future<Directory> defaultRecordingsDir() async =>
    Directory(p.join((await getApplicationDocumentsDirectory()).path, AppIdentity.displayName));

/// [dir]에 겹치지 않는 녹음 파일 경로: "녹음 2026-12-03 15-30-12.wav" (있으면 " (2)"…).
String recordingPath(Directory dir, String prefix, DateTime now) {
  final stem = '$prefix ${DateFormat('yyyy-MM-dd HH-mm-ss').format(now)}';
  var path = p.join(dir.path, '$stem.wav');
  for (var n = 2; File(path).existsSync() || File('$path.partial').existsSync(); n++) {
    path = p.join(dir.path, '$stem ($n).wav');
  }
  return path;
}

/// 운영체제 폴더 고르기 창 ([initial]에서 연다). 취소하면 null.
Future<String?> pickRecordingsFolder(String initial) => getDirectoryPath(initialDirectory: initial);

/// 녹음 화면: 고른 입력 장치를 열어 레벨부터 보여 주고(녹음 전 모니터), [녹음 시작]부터 파일에 쓴다.
/// 일시정지하면 같은 파일에 이어 쓰고, 멈추면 그 파일 경로를 돌려주며 닫힌다 (부른 쪽이 재생 화면으로 연다).
/// 녹음 중(일시정지 포함)에 뒤로 가면 버릴지 묻는다. 장치와 저장 폴더는 [settings]에 남는다.
class RecordScreen extends StatefulWidget {
  const RecordScreen({
    super.key,
    required this.engine,
    this.settings,
    this.defaultDir = defaultRecordingsDir,
    this.pickFolder = pickRecordingsFolder,
    this.pollInterval = const Duration(milliseconds: 50),
  });

  final AudioEngine engine;

  /// 고른 장치·폴더 (없으면 이 화면 안에서만 쓴다).
  final RecordSettings? settings;

  /// 폴더를 고르지 않았을 때 쓰는 폴더 (없으면 만든다). 테스트에서 바꾼다.
  final Future<Directory> Function() defaultDir;

  /// 저장 폴더 고르기. 테스트에서 바꾼다.
  final Future<String?> Function(String initial) pickFolder;

  /// 경과 시간·레벨을 읽는 간격.
  final Duration pollInterval;

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  late final RecordSettings _settings = widget.settings ?? RecordSettings();
  Directory? _defaultDir;
  List<InputDevice>? _devices;

  /// 열린 입력 (모니터·녹음·일시정지). 장치를 열지 못했으면 null.
  RecordingSession? _session;
  RecordingState _state = RecordingState.monitor;

  /// 녹음을 시작한 파일 (모니터 중에는 null).
  String? _path;
  bool _opening = false, _starting = false, _stopping = false;

  /// 일시정지 중 들어 보기: 쓰던 파일(`.partial`, 일시정지할 때 머리말까지 마무리된다)과 들을 시작 위치.
  late final PreviewPlayer _preview = PreviewPlayer(widget.engine, pollInterval: widget.pollInterval)
    ..addListener(_previewChanged);
  String? _partial;
  Duration _listenFrom = Duration.zero;
  bool _pausing = false;

  void _previewChanged() {
    if (!mounted) return;
    setState(() {
      // 듣다가 멈추면 멈춘 곳에서 다시 듣는다.
      if (_preview.playing) _listenFrom = _preview.position;
    });
  }

  /// 장치를 다시 열 때마다 늘린다: 늦게 온 옛 결과는 버린다.
  int _openSerial = 0;
  String? _error;
  Timer? _poll;

  Duration _elapsed = Duration.zero, _dropped = Duration.zero;

  /// 레벨 막대(빠르게 오르고 천천히 내린다)와 피크 표시(잠깐 머문다), 마지막으로 클립된 때.
  double _level = 0, _hold = 0;
  int _holdTicks = 0, _clipTicks = 0;

  /// 피크 표시가 머무는 틱 수 (약 1.5초)와 클립 표시가 남는 틱 수 (약 2초).
  int get _holdFor => (1500 / widget.pollInterval.inMilliseconds).ceil();
  int get _clipFor => (2000 / widget.pollInterval.inMilliseconds).ceil();

  bool get _recording => _state != RecordingState.monitor;

  @override
  void initState() {
    super.initState();
    widget.defaultDir().then((d) {
      if (mounted) setState(() => _defaultDir = d);
    });
    widget.engine.inputDevices().then(
      (list) {
        if (mounted) setState(() => _devices = list);
      },
      onError: (Object _) {
        if (mounted) setState(() => _devices = const []);
      },
    );
    _open();
  }

  /// 저장 폴더: 고른 폴더, 없으면 기본 폴더.
  Directory? get _dir => _settings.folder != null ? Directory(_settings.folder!) : _defaultDir;

  /// 설정의 장치(없으면 기본 장치)를 열어 모니터를 시작한다. 열려 있던 입력은 닫는다.
  Future<void> _open() async {
    final serial = ++_openSerial;
    _closeSession();
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final session = await widget.engine.openInput(deviceId: _settings.deviceId);
      if (!mounted || serial != _openSerial) {
        session.cancel();
        return;
      }
      setState(() {
        _session = session;
        _state = RecordingState.monitor;
        _resetMeter();
      });
      _poll = Timer.periodic(widget.pollInterval, (_) => _tick());
    } on AudioOpenException catch (e) {
      if (mounted && serial == _openSerial) {
        setState(() => _error = AppLocalizations.of(context).recordDeviceFailed(e.message));
      }
    } finally {
      if (mounted && serial == _openSerial) setState(() => _opening = false);
    }
  }

  void _closeSession() {
    _poll?.cancel();
    _poll = null;
    _preview.stop();
    _partial = null;
    _session?.cancel();
    _session = null;
  }

  void _resetMeter() {
    _elapsed = _dropped = Duration.zero;
    _level = _hold = 0;
    _clipTicks = 0;
  }

  void _selectDevice(String? id) {
    if (_recording || id == null) return;
    final device = _devices?.where((d) => d.id == id).firstOrNull;
    // 기본 장치는 id 대신 null로 둔다: 운영체제 기본이 바뀌면 따라간다.
    _settings.deviceId = device == null || device.isDefault ? null : id;
    _open();
  }

  Future<void> _changeFolder() async {
    final dir = _dir;
    if (dir == null || _recording) return;
    final picked = await widget.pickFolder(dir.path);
    if (picked == null || !mounted) return;
    setState(() => _settings.folder = p.equals(picked, _defaultDir?.path ?? '') ? null : picked);
  }

  Future<void> _start() async {
    if (_starting || _recording) return;
    if (_session == null) {
      await _open();
      if (!mounted || _session == null) return;
    }
    final l10n = AppLocalizations.of(context);
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final dir = _dir ?? await widget.defaultDir();
      dir.createSync(recursive: true);
      final path = recordingPath(dir, l10n.recordFilePrefix, DateTime.now());
      await _session!.record(path);
      if (!mounted) return;
      setState(() {
        _path = path;
        _state = RecordingState.recording;
        _resetMeter();
      });
    } on AudioOpenException catch (e) {
      if (mounted) setState(() => _error = l10n.recordStartFailed(e.message));
    } on FileSystemException catch (e) {
      if (mounted) setState(() => _error = l10n.recordStartFailed(e.message));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _togglePause() async {
    final s = _session;
    if (s == null || !_recording || _stopping || _pausing) return;
    if (_state == RecordingState.paused) {
      // 듣던 파일은 이어 쓰기 전에 닫는다.
      _preview.stop();
      s.resume();
      setState(() {
        _state = RecordingState.recording;
        _partial = null;
      });
      return;
    }
    setState(() {
      _state = RecordingState.paused;
      _pausing = true;
    });
    try {
      final partial = await s.pause();
      if (!mounted || _state != RecordingState.paused) return;
      setState(() {
        _partial = partial;
        // 긴 녹음이면 끝부분부터 듣는 일이 많다: 끝 5초 전에서 시작한다.
        final back = _elapsed - const Duration(seconds: 5);
        _listenFrom = back > Duration.zero ? back : Duration.zero;
      });
    } on AudioOpenException {
      // 들어 보기만 못 한다 — 녹음은 일시정지된 채 이어 갈 수 있다.
    } finally {
      if (mounted) setState(() => _pausing = false);
    }
  }

  Future<void> _toggleListen() async {
    final partial = _partial;
    if (partial == null) return;
    if (_preview.path != null) {
      _preview.stop();
      return;
    }
    // 끝까지 들었으면 처음부터.
    if (_listenFrom >= _elapsed - const Duration(milliseconds: 100)) _listenFrom = Duration.zero;
    try {
      await _preview.play(partial, from: _listenFrom);
    } on AudioOpenException catch (e) {
      if (mounted) setState(() => _error = AppLocalizations.of(context).recordListenFailed(e.message));
    }
  }

  void _tick() {
    final s = _session;
    if (s == null) return;
    final st = s.status();
    if (st.error != null && !_recording) {
      // 모니터 중에 장치가 사라졌다: 닫고 알린다 (장치를 다시 고르거나 [녹음 시작]으로 다시 연다).
      _closeSession();
      setState(() {
        _error = AppLocalizations.of(context).recordDeviceFailed(st.error!);
        _level = _hold = 0;
      });
      return;
    }
    setState(() {
      if (_recording) _state = st.state;
      _elapsed = st.elapsed;
      _dropped = st.dropped;
      _level = math.max(st.peak, _level * 0.85);
      if (st.peak >= _hold || --_holdTicks <= 0) {
        _hold = st.peak;
        _holdTicks = _holdFor;
      }
      if (st.peak >= 0.999) {
        _clipTicks = _clipFor;
      } else if (_clipTicks > 0) {
        _clipTicks--;
      }
    });
    // 장치가 사라졌거나 쓰지 못했다: 거기까지 저장하고 연다.
    if (st.error != null) _stop(deviceError: st.error);
  }

  Future<void> _stop({String? deviceError}) async {
    final s = _session, path = _path;
    if (s == null || path == null || _stopping) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    _poll?.cancel();
    _preview.stop();
    setState(() => _stopping = true);
    try {
      await s.stop();
      _session = null;
      if (!mounted) return;
      if (deviceError != null) messenger.showSnackBar(SnackBar(content: Text(l10n.recordDeviceStopped(deviceError))));
      Navigator.of(context).pop(path);
    } on AudioOpenException catch (e) {
      _session = null;
      if (!mounted) return;
      setState(() {
        _stopping = false;
        _state = RecordingState.monitor;
        _path = null;
        _error = l10n.recordStopFailed(e.message);
      });
    }
  }

  Future<void> _confirmDiscard() async {
    final l10n = AppLocalizations.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.recordDiscardTitle),
        content: Text(l10n.recordDiscardBody),
        actions: [
          TextButton(key: const ValueKey('recordKeep'), onPressed: () => Navigator.pop(context, false), child: Text(l10n.recordKeep)),
          FilledButton(
            key: const ValueKey('recordDiscard'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.recordDiscard),
          ),
        ],
      ),
    );
    if (discard != true || !mounted || !_recording || _stopping) return;
    _closeSession();
    setState(() => _state = RecordingState.monitor);
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _openSerial++;
    _preview.removeListener(_previewChanged);
    _closeSession();
    _preview.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = _session;
    final recording = _recording;
    final paused = _state == RecordingState.paused;
    final live = s != null;
    final tabular = const [FontFeature.tabularFigures()];
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final dir = _dir;
    return PopScope(
      canPop: !recording,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(flexibleSpace: const FocusTint(), title: Text(l10n.recordTitle)),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppIcon(
                    AppIcons.microphone,
                    size: 48,
                    color: recording && !paused ? scheme.error : scheme.primary,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    formatElapsed(_elapsed),
                    key: const ValueKey('recordElapsed'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontFeatures: tabular,
                      color: paused ? scheme.onSurfaceVariant : null,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    paused
                        ? l10n.recordPausedLabel
                        : recording && s != null
                        ? l10n.recordFormat(_khz(s.sampleRate), s.channels == 1 ? l10n.recordMono : l10n.recordStereo)
                        : l10n.recordIdleHint,
                    key: const ValueKey('recordFormat'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: paused ? scheme.tertiary : scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _deviceRow(l10n, theme, recording),
                  if (live && s.fellBack) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      l10n.recordFellBack(s.deviceName),
                      key: const ValueKey('recordFellBack'),
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.tertiary),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  LevelMeter(level: live ? _level : 0, hold: live ? _hold : 0, clipped: live && _clipTicks > 0),
                  if (_dropped > Duration.zero) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      l10n.recordDropped((_dropped.inMilliseconds / 1000).toStringAsFixed(1)),
                      key: const ValueKey('recordDropped'),
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      _error!,
                      key: const ValueKey('recordError'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: recording
                        ? [
                            if (paused)
                              FilledButton.icon(
                                key: const ValueKey('recordResume'),
                                style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                                onPressed: _stopping || _pausing ? null : _togglePause,
                                icon: AppIcon(AppIcons.record, size: 18, color: scheme.onError),
                                label: Text(l10n.recordResume),
                              )
                            else
                              OutlinedButton.icon(
                                key: const ValueKey('recordPause'),
                                onPressed: _stopping ? null : _togglePause,
                                icon: const AppIcon(AppIcons.pause, size: 18),
                                label: Text(l10n.recordPause),
                              ),
                            FilledButton.icon(
                              key: const ValueKey('recordStop'),
                              onPressed: _stopping ? null : () => _stop(),
                              icon: const AppIcon(AppIcons.stop, size: 18),
                              label: Text(l10n.recordStop),
                            ),
                          ]
                        : [
                            FilledButton.icon(
                              key: const ValueKey('recordStart'),
                              style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                              onPressed: _starting || _opening || dir == null ? null : _start,
                              icon: AppIcon(AppIcons.record, size: 18, color: scheme.onError),
                              label: Text(l10n.recordStart),
                            ),
                          ],
                  ),
                  if (paused && _partial != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    _listenPanel(l10n, theme),
                  ],
                  if (dir != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${l10n.recordSaveTo}: ${_path ?? dir.path}',
                            key: const ValueKey('recordSaveTo'),
                            style: AppFonts.userContent.merge(muted),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        TextButton.icon(
                          key: const ValueKey('recordChangeFolder'),
                          onPressed: recording ? null : _changeFolder,
                          icon: const AppIcon(AppIcons.openFile, size: 16),
                          label: Text(l10n.recordChangeFolder),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 일시정지 중 들어 보기: 재생/멈춤, 시작 위치 막대(듣는 동안은 재생 위치, 끌면 그리로 옮긴다), 위치/길이.
  Widget _listenPanel(AppLocalizations l10n, ThemeData theme) {
    final scheme = theme.colorScheme;
    final total = _elapsed;
    final listening = _preview.path != null;
    final at = listening ? _preview.position : _listenFrom;
    final max = total.inMilliseconds.toDouble();
    final value = at.inMilliseconds.clamp(0, total.inMilliseconds).toDouble();
    return Container(
      key: const ValueKey('recordListen'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.md, AppSpacing.xs),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('recordListenPlay'),
            tooltip: listening ? l10n.recordListenStop : l10n.recordListen,
            onPressed: total > Duration.zero ? _toggleListen : null,
            icon: AppIcon(listening ? AppIcons.stop : AppIcons.listen, size: 20, color: scheme.primary),
          ),
          Expanded(
            child: Slider(
              key: const ValueKey('recordListenSlider'),
              value: max > 0 ? value : 0,
              max: max > 0 ? max : 1,
              onChanged: max > 0
                  ? (v) {
                      final to = Duration(milliseconds: v.round());
                      if (listening) {
                        _preview.seek(to);
                      } else {
                        setState(() => _listenFrom = to);
                      }
                    }
                  : null,
            ),
          ),
          Text(
            '${formatElapsed(at)} / ${formatElapsed(total)}',
            key: const ValueKey('recordListenTime'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  /// 입력 장치 고르기 (녹음 중에는 잠근다). 고른 값은 설정의 장치, 없으면 기본 장치.
  Widget _deviceRow(AppLocalizations l10n, ThemeData theme, bool recording) {
    final devices = _devices;
    final scheme = theme.colorScheme;
    final Widget field;
    if (devices == null) {
      field = const Align(
        alignment: Alignment.centerLeft,
        child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (devices.isEmpty) {
      field = Text(l10n.recordNoDevices, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error));
    } else {
      final saved = devices.where((d) => d.id == _settings.deviceId).firstOrNull;
      final value = (saved ?? devices.where((d) => d.isDefault).firstOrNull ?? devices.first).id;
      field = DropdownButton<String>(
        key: const ValueKey('recordDevice'),
        value: value,
        isExpanded: true,
        onChanged: recording ? null : _selectDevice,
        items: [
          for (final d in devices)
            DropdownMenuItem(
              value: d.id,
              child: Text(
                d.isDefault ? l10n.recordDefaultDevice(d.name) : d.name,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.userContent,
              ),
            ),
        ],
      );
    }
    return Row(
      children: [
        Text(l10n.recordDevice, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: field),
      ],
    );
  }

  static String _khz(int rate) => (rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1);
}

/// 녹음 경과 시간: "0:12.3", 한 시간이 넘으면 "1:02:03.4".
String formatElapsed(Duration d) {
  final tenths = (d.inMilliseconds % 1000) ~/ 100;
  final s = d.inSeconds % 60, m = d.inMinutes % 60, h = d.inHours;
  final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
  return '${h > 0 ? '$h:' : ''}$mm:${s.toString().padLeft(2, '0')}.$tenths';
}

/// 입력 레벨 막대: −60..0 dBFS를 가로로, 피크 표시(세로선)와 클립 표시를 함께 그린다.
class LevelMeter extends StatelessWidget {
  const LevelMeter({super.key, required this.level, required this.hold, required this.clipped});

  /// 0..1 선형 진폭.
  final double level, hold;
  final bool clipped;

  static const floorDb = -60.0;

  /// 진폭 → 막대 위 비율 (0..1).
  static double fraction(double amplitude) {
    if (amplitude <= 0) return 0;
    final db = 20 * math.log(amplitude) / math.ln10;
    return ((db - floorDb) / -floorDb).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 11);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 14,
                child: CustomPaint(
                  key: const ValueKey('levelMeter'),
                  painter: _MeterPainter(
                    level: fraction(level),
                    hold: fraction(hold),
                    track: scheme.surfaceContainerHighest,
                    low: scheme.primary,
                    high: const Color(0xFFFFB300),
                    clip: scheme.error,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            SizedBox(
              width: 40,
              child: Text(
                l10n.recordClip,
                key: const ValueKey('recordClip'),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: clipped ? scheme.onError : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  backgroundColor: clipped ? scheme.error : null,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.only(right: 40 + AppSpacing.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final db in const [-60, -40, -20, -10, -6, 0]) Text('$db', style: small),
            ],
          ),
        ),
      ],
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter({required this.level, required this.hold, required this.track, required this.low, required this.high, required this.clip});

  final double level, hold;
  final Color track, low, high, clip;

  /// −12 dBFS와 −3 dBFS 위치: 여기서 색이 바뀐다.
  static final _warn = LevelMeter.fraction(math.pow(10, -12 / 20).toDouble());
  static final _hot = LevelMeter.fraction(math.pow(10, -3 / 20).toDouble());

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3));
    canvas.drawRRect(r, Paint()..color = track);
    canvas.save();
    canvas.clipRRect(r);
    void band(double from, double to, Color c) {
      final a = from.clamp(0.0, level), b = to.clamp(0.0, level);
      if (b > a) canvas.drawRect(Rect.fromLTRB(a * size.width, 0, b * size.width, size.height), Paint()..color = c);
    }

    band(0, _warn, low);
    band(_warn, _hot, high);
    band(_hot, 1, clip);
    if (hold > 0) {
      final x = hold * size.width;
      canvas.drawRect(
        Rect.fromLTWH(math.max(0, x - 2), 0, 2, size.height),
        Paint()..color = hold >= _hot ? clip : (hold >= _warn ? high : low),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MeterPainter old) => old.level != level || old.hold != hold || old.track != track;
}
