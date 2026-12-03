import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_identity.dart';
import '../l10n/app_localizations.dart';
import '../player/audio_engine.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../window/focus_tint.dart';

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

/// 녹음 화면: 기본 입력 장치로 녹음하고, 멈추면 그 파일 경로를 돌려주며 닫힌다 (부른 쪽이 재생 화면으로 연다).
/// 녹음 중에 뒤로 가면 버릴지 묻는다.
class RecordScreen extends StatefulWidget {
  const RecordScreen({
    super.key,
    required this.engine,
    this.recordingsDir = defaultRecordingsDir,
    this.pollInterval = const Duration(milliseconds: 50),
  });

  final AudioEngine engine;

  /// 녹음 파일을 둘 폴더 (없으면 만든다). 테스트에서 바꾼다.
  final Future<Directory> Function() recordingsDir;

  /// 경과 시간·레벨을 읽는 간격.
  final Duration pollInterval;

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  Directory? _dir;
  RecordingSession? _session;
  String? _path;
  bool _starting = false, _stopping = false;
  String? _startError;
  Timer? _poll;

  Duration _elapsed = Duration.zero, _dropped = Duration.zero;

  /// 레벨 막대(빠르게 오르고 천천히 내린다)와 피크 표시(잠깐 머문다), 마지막으로 클립된 때.
  double _level = 0, _hold = 0;
  int _holdTicks = 0, _clipTicks = 0;

  /// 피크 표시가 머무는 틱 수 (약 1.5초)와 클립 표시가 남는 틱 수 (약 2초).
  int get _holdFor => (1500 / widget.pollInterval.inMilliseconds).ceil();
  int get _clipFor => (2000 / widget.pollInterval.inMilliseconds).ceil();

  @override
  void initState() {
    super.initState();
    widget.recordingsDir().then((d) {
      if (mounted) setState(() => _dir = d);
    });
  }

  Future<void> _start() async {
    if (_session != null || _starting) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _starting = true;
      _startError = null;
    });
    try {
      final dir = _dir ?? await widget.recordingsDir();
      dir.createSync(recursive: true);
      final path = recordingPath(dir, l10n.recordFilePrefix, DateTime.now());
      final session = await widget.engine.startRecording(path);
      if (!mounted) {
        session.cancel();
        return;
      }
      setState(() {
        _dir = dir;
        _session = session;
        _path = path;
        _elapsed = _dropped = Duration.zero;
        _level = _hold = 0;
        _clipTicks = 0;
      });
      _poll = Timer.periodic(widget.pollInterval, (_) => _tick());
    } on AudioOpenException catch (e) {
      if (mounted) setState(() => _startError = l10n.recordStartFailed(e.message));
    } on FileSystemException catch (e) {
      if (mounted) setState(() => _startError = l10n.recordStartFailed(e.message));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _tick() {
    final s = _session;
    if (s == null) return;
    final st = s.status();
    setState(() {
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
        _startError = l10n.recordStopFailed(e.message);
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
    if (discard != true || !mounted || _session == null || _stopping) return;
    _poll?.cancel();
    _session!.cancel();
    setState(() => _session = null);
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _session?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = _session;
    final recording = s != null;
    final tabular = const [FontFeature.tabularFigures()];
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
                  AppIcon(AppIcons.microphone, size: 48, color: recording ? scheme.error : scheme.primary),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    formatElapsed(_elapsed),
                    key: const ValueKey('recordElapsed'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displayMedium?.copyWith(fontFeatures: tabular),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    recording
                        ? l10n.recordFormat(_khz(s.sampleRate), s.channels == 1 ? l10n.recordMono : l10n.recordStereo)
                        : l10n.recordIdleHint,
                    key: const ValueKey('recordFormat'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  LevelMeter(level: recording ? _level : 0, hold: recording ? _hold : 0, clipped: recording && _clipTicks > 0),
                  if (_dropped > Duration.zero) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      l10n.recordDropped((_dropped.inMilliseconds / 1000).toStringAsFixed(1)),
                      key: const ValueKey('recordDropped'),
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                    ),
                  ],
                  if (_startError != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      _startError!,
                      key: const ValueKey('recordError'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  Center(
                    child: recording
                        ? FilledButton.icon(
                            key: const ValueKey('recordStop'),
                            onPressed: _stopping ? null : () => _stop(),
                            icon: const AppIcon(AppIcons.stop, size: 18),
                            label: Text(l10n.recordStop),
                          )
                        : FilledButton.icon(
                            key: const ValueKey('recordStart'),
                            style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                            onPressed: _starting ? null : _start,
                            icon: AppIcon(AppIcons.record, size: 18, color: scheme.onError),
                            label: Text(l10n.recordStart),
                          ),
                  ),
                  if (_dir != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      '${l10n.recordSaveTo}: ${_path ?? _dir!.path}',
                      key: const ValueKey('recordSaveTo'),
                      textAlign: TextAlign.center,
                      style: AppFonts.userContent.merge(theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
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
