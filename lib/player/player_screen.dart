import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../archive/edit_archive.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../update/update_dialogs.dart' show formatBytes;
import '../window/focus_tint.dart';
import 'audio_engine.dart';
import 'axis_ticks.dart';
import 'dock.dart';
import 'edit_history.dart';
import 'export_dialog.dart';
import 'filter_model.dart';
import 'filter_panel.dart';
import 'history_panel.dart';
import 'segment_edit.dart';
import 'spectrum.dart';
import 'spectrum_dialog.dart';
import 'speed_menu.dart';
import 'selection.dart';
import 'spectrogram.dart';
import 'spectrogram_options.dart';
import 'cut_preview.dart';
import 'loudness_info.dart';
import 'spectrogram_view.dart';
import 'timeline.dart';
import 'user_presets.dart';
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
    acceptedTypeGroups: [
      XTypeGroup(label: ext.toUpperCase(), extensions: [ext]),
    ],
  );
  return location?.path;
}

/// 재생 화면 밖(작업 탭 줄)에서 이 화면이 재생 중인지 보고, 멈추게 하는 손잡이.
/// 화면이 재생 상태를 읽을 때마다 [playing]을 고친다. 만든 쪽이 dispose한다.
class PlayerHandle extends ChangeNotifier {
  bool _playing = false;
  VoidCallback? _pause;
  int _workBytes = 0;

  /// 지금 소리가 나고 있는가.
  bool get playing => _playing;

  /// 이 화면의 변경본(작업 사본)이 디스크에서 차지하는 크기. 탭 줄의 메모리 칩 툴팁에 보인다.
  int get workBytes => _workBytes;

  /// 재생 중이면 일시정지한다 (화면이 아직 열리지 않았으면 아무것도 하지 않는다).
  void pause() => _pause?.call();

  void _setPlaying(bool value) {
    if (value == _playing) return;
    _playing = value;
    notifyListeners();
  }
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
    this.userPresets,
    this.memoryInterval = const Duration(seconds: 2),
    this.archive,
    this.spectrogramOptions,
    this.handle,
    this.autoPlay = true,
    this.onBack,
    this.showAppBar = true,
  });

  /// 제목줄([← 재생] · 메모리)을 그린다. 작업 탭에서는 탭 줄이 제목줄을 대신하므로 끈다.
  final bool showAppBar;

  /// 탭 줄이 재생 중 표시·멈춤에 쓴다 (없으면 알리지 않는다).
  final PlayerHandle? handle;

  /// 열자마자 재생한다. 작업 탭(`Workspace`)은 끄고 연다 — 새 탭은 멈춘 채로 열린다.
  final bool autoPlay;

  /// [돌아가기]·Esc. 없으면 이 화면의 경로(route)를 닫는다. 작업 탭에서는 홈 탭으로 간다 (탭은 그대로 둔다).
  final VoidCallback? onBack;

  /// 내가 만든 필터 프리셋. 없으면 이 화면이 메모리에만 둔다 (테스트).
  final UserPresets? userPresets;

  /// 스펙트로그램 축·FFT·창 설정 (앱이 설정 저장소와 함께 준다). 없으면 이 화면이 메모리에만 둔다 (테스트).
  final SpectrogramOptions? spectrogramOptions;

  /// 변경본 보관함. 있으면 변경본을 그곳에 두고 다음에 원본을 열 때 기록을 되살린다.
  /// 없으면(테스트) 임시 폴더에 두고 화면을 떠날 때 지운다.
  final EditArchive? archive;

  /// 제목줄의 메모리 사용량을 다시 읽는 간격.
  final Duration memoryInterval;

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
  PlaybackStatus _status = const PlaybackStatus(position: Duration.zero, playing: false, finished: false);
  Timer? _poll;
  double _volume = 1.0;

  /// 재생 속도 (화면에 있는 동안만 기억한다 — 칸을 바꿔도 이어 간다).
  double _speed = 1.0;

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

  /// 재생 세션이 연 파일.
  String? _sessionPath;

  /// 프로파일을 사용자가 고른 구간에서 쟀다 (아니면 파일에서 자동으로).
  bool _noiseFromSelection = false;
  bool _noiseRangeFailed = false;

  ExportTask? _exportTask;
  NoiseProfile? _noiseProfile;

  /// 변경 기록: 원본과 [변경 저장]으로 만든 작업 사본들. 지금 칸의 파일을 재생·분석한다.
  late final EditHistory _history = EditHistory(widget.path);
  String get _workPath => _history.current.path;

  /// 오른쪽 독의 필터 설정과 프리셋.
  final _filters = FilterSettings();

  /// 필터 미리듣기가 켜져 있는가. [변경 저장]으로 구워 넣거나 기록 칸을 옮기면 끈다 (같은 필터가 두 번 걸리지 않게).
  bool _preview = false;

  /// 엔진에 걸린 미리듣기 필터가 있는가 (끈 상태를 거듭 보내지 않으려고).
  bool _previewSent = false;
  late final UserPresets _presets = widget.userPresets ?? UserPresets();
  final _accordion = AccordionController();

  /// 독을 펼쳤는가. 처음 그릴 때 창 폭을 보고 정한다 (넓으면 필터 독을 편다).
  bool? _leftOpen, _rightOpen;

  /// 마지막으로 펼친 독이 왼쪽(기록)인가. 독이 떠야 할 만큼 좁으면 이 독만 펼친 채로 둔다.
  bool _leftLast = false;

  /// 독을 펼치거나 접는다 (setState는 부르는 쪽이 한다).
  void _setDock({required bool left, required bool open}) {
    if (left) {
      _leftOpen = open;
    } else {
      _rightOpen = open;
    }
    if (open) _leftLast = left;
  }

  static const _wideWindow = 1280.0;
  static const _historyDockWidth = 240.0, _filterDockWidth = 340.0;

  /// 내용(파형·조작 줄)이 이보다 좁아지면 독을 내용 위에 띄운다.
  static const _minContentWidth = 720.0;

  /// [변경 저장] 중인 작업과 작업 사본을 두는 임시 폴더.
  ExportTask? _applyTask;
  Directory? _workDir;
  int _editSerial = 0;

  /// 구간을 편집한 칸에서 미리듣기를 켤 때 쓰는 "원본 + 구간 목록"만 건 사본 (필터 없음, 임시 폴더). 미리듣기는 이 위에 독의 설정을 건다.
  final _bases = <Timeline, String>{};

  /// 제목줄의 메모리(RSS)와 작업 사본 디스크의 남은 공간. [memoryInterval]마다 읽는다.
  Timer? _memoryTimer;
  int _rss = 0, _peakRss = 0, _freeDisk = 0;

  @override
  void initState() {
    super.initState();
    _specOptions.addListener(_syncFreqScale);
    _selection.addListener(_syncLoop);
    _selection.addListener(_measureSelection);
    _filters.addListener(_pushPreview);
    widget.handle?._pause = () {
      _session?.pause();
      _refresh();
    };
    _readMemory();
    _memoryTimer = Timer.periodic(widget.memoryInterval, (_) => _readMemory());
    _open();
  }

  void _readMemory() {
    final rss = ProcessInfo.currentRss, peak = ProcessInfo.maxRss;
    final free = widget.engine.freeDiskBytes(widget.archive?.root.path ?? _workDir?.path ?? Directory.systemTemp.path);
    if (!mounted || (rss == _rss && peak == _peakRss && free == _freeDisk)) return;
    setState(() {
      _rss = rss;
      _peakRss = peak;
      _freeDisk = free;
    });
  }

  /// 지금 소리를 32비트 float WAV로 쓴 크기 (모노는 모노, 나머지는 스테레오로 쓴다).
  int get _entryBytes {
    final s = _session, d = _duration;
    if (s == null || d == null) return 0;
    final ch = s.info.channels == 1 ? 1 : 2;
    return (d.inMicroseconds / 1e6 * s.info.sampleRate).ceil() * ch * 4 + 4096;
  }

  /// 변경 기록에 적을 설명: "노이즈 억제 50%, 하이패스 80 Hz · 24 dB/oct, 음량 정규화 −16 LUFS (+4.2 dB)".
  /// 정규화에는 엔진이 실제로 건 이득([result])을 덧붙인다.
  String _editLabel(AppLocalizations l10n, List<FilterStage> stages, bool noise, double strength, ExportResult result) => [
    if (noise) '${l10n.filterNoise.split(' (').first} ${(strength * 100).round()}%',
    for (final st in stages)
      [stageLabel(l10n, st), if (st.kind.isNormalize) ' (${_gainText(l10n, result)})'].join(),
  ].join(', ');

  static String _gainText(AppLocalizations l10n, ExportResult r) {
    final db = r.gainDb.abs() < 0.05 ? '0.0' : '${r.gainDb > 0 ? '+' : '−'}${r.gainDb.abs().toStringAsFixed(1)}';
    return r.gainLimited ? l10n.normalizeGainLimited(db) : l10n.normalizeGain(db);
  }

  /// [변경 저장]: 필터 독의 설정 한 벌(필터·이펙트·노이즈 억제)을 **원본에** 걸어 새 변경본을 만들고, 기록 맨 뒤에 붙여 그 칸으로 간다.
  /// 어느 칸에서 누르든 원본에서 만든다 — 변경본끼리 쌓지 않아서, 같은 설정을 프리셋으로 다른 파일에 걸면 같은 결과가 된다.
  /// 재생하지 않고 엔진이 파일로 처리하며, 끝나면 파형·스펙트로그램이 새 소리로 바뀐다.
  Future<void> _applyFilters() async {
    if (_applyTask != null || _session == null || _noiseMeasuring) return;
    final l10n = AppLocalizations.of(context);
    final stages = _filters.stages();
    final effects = _filters.effects();
    if (stages.isEmpty && effects.isEmpty && !_noiseOn) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.filterApplyNone)));
      return;
    }
    final noise = _noiseOn ? await _originalNoiseProfile() : null;
    if (!mounted || (_noiseOn && noise == null)) return;
    await _bake(
      stages: stages,
      effects: effects,
      noise: noise,
      strength: _noiseStrength,
      settings: _filters.snapshot('', noise: noise != null),
      timeline: _history.current.timeline,
    );
  }

  /// 변경본에서 노이즈 억제를 바꾼다 (켬/끔·강도·노이즈 기준): 이미 억제된 그 칸의 소리에 한 번 더 걸지 않고,
  /// 그 칸의 필터 설정은 그대로 두고 노이즈 억제만 바꿔 원본에서 다시 만들어 그 자리에 바꿔 넣는다.
  Future<void> _rebuildNoise({required bool on}) async {
    if (_applyTask != null || _noiseMeasuring) return;
    final entry = _history.current;
    if (entry.isOriginal) return;
    final recipe = FilterSettings();
    if (entry.settings != null) recipe.applyPreset(entry.settings!);
    final stages = recipe.stages(), effects = recipe.effects();
    final settings = recipe.snapshot('', noise: on);
    recipe.dispose();
    void revert() {
      if (!mounted || !identical(entry, _history.current)) return;
      setState(() {
        _noiseOn = entry.noiseBaked;
        _noiseStrength = entry.noiseStrength ?? _noiseStrength;
      });
    }

    if (!on && stages.isEmpty && effects.isEmpty && (entry.timeline?.isWhole ?? true)) {
      // 노이즈 억제만 있던 칸을 끄면 원본과 같은 소리라 만들 것이 없다.
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).filterApplyNone)));
      return revert();
    }
    final noise = on ? await _originalNoiseProfile() : null;
    if (!mounted || !identical(entry, _history.current)) return;
    if (on && noise == null) return revert();
    final made = await _bake(
      replace: entry,
      stages: stages,
      effects: effects,
      noise: noise,
      strength: _noiseStrength,
      settings: settings,
      timeline: entry.timeline,
    );
    if (!made) revert();
  }

  /// 원본의 노이즈 프로파일. 아직 재지 않았으면 원본 전체에서 잰다 (재지 못하면 알리고 null).
  Future<NoiseProfile?> _originalNoiseProfile() async {
    if (_noiseProfile != null) return _noiseProfile;
    setState(() {
      _noiseMeasuring = true;
      _noiseFailed = false;
    });
    try {
      final profile = await widget.engine.noiseProfile(widget.path);
      if (mounted) {
        setState(() {
          _noiseProfile = profile;
          _noiseMeasuring = false;
        });
      }
      return profile;
    } on AudioOpenException {
      if (mounted) {
        setState(() {
          _noiseMeasuring = false;
          _noiseFailed = true;
        });
      }
      return null;
    }
  }

  /// 원본에 구간 목록([timeline])과 설정 한 벌을 구워 변경본을 만든다. [replace]를 주면 그 칸을 바꾸고(번호 그대로),
  /// 아니면 맨 뒤에 붙인다. 기록 설명은 [describe]가 있으면 그것, 없으면 필터 설정에서 만든다.
  /// 만든 칸으로 가며, 만들었으면 true.
  Future<bool> _bake({
    EditEntry? replace,
    required List<FilterStage> stages,
    required List<FilterStage> effects,
    required NoiseProfile? noise,
    required double strength,
    required FilterPreset? settings,
    Timeline? timeline,
    String Function(ExportResult)? describe,
    Duration? seekTo,
  }) async {
    if (timeline != null && timeline.isWhole) timeline = null;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));
    final String dest;
    try {
      dest = _newEditPath();
    } on FileSystemException catch (e) {
      say(l10n.filterApplyFailed(e.message));
      return false;
    }
    final bytes = _entryBytes;
    _freeDisk = widget.engine.freeDiskBytes(p.dirname(dest));
    switch (_history.blockFor(bytes, _freeDisk, replacing: replace)) {
      case HistoryBlock.count:
        say(l10n.historyBlockedCount(EditHistory.hardMaxEdits));
        return false;
      case HistoryBlock.disk:
        say(l10n.historyBlockedDisk);
        return false;
      case null:
    }
    final task = widget.engine.exportAudio(
      widget.path,
      dest,
      format: ExportFormat.wav,
      startSec: 0,
      spanSec: 0,
      bits: 32,
      noise: noise,
      strength: strength,
      filters: stages,
      effects: effects,
      timeline: timeline,
    );
    setState(() => _applyTask = task);
    final ExportResult result;
    try {
      result = await task.result;
    } on ExportCancelled {
      if (mounted) {
        setState(() => _applyTask = null);
        say(l10n.filterApplyCancelled);
      }
      return false;
    } on AudioOpenException catch (e) {
      if (mounted) {
        setState(() => _applyTask = null);
        say(l10n.filterApplyFailed(e.message));
      }
      return false;
    }
    if (!mounted) return false;
    final label = describe != null
        ? describe(result)
        : [
            if (timeline != null) l10n.editTimelineCount(timeline.edits),
            _editLabel(l10n, [...stages, ...effects], noise != null, strength, result),
          ].where((s) => s.isNotEmpty).join(', ');
    final file = File(dest);
    final made = EditEntry(
      path: dest,
      bytes: file.existsSync() ? file.lengthSync() : bytes,
      label: label,
      settings: settings,
      noiseStrength: noise != null ? strength : null,
      timeline: timeline,
    );
    if (replace != null && _history.entries.contains(replace)) {
      _history.replace(replace, made);
    } else {
      _history.add(made);
    }
    // 새 칸을 먼저 적고 나서 바뀐 칸을 지운다 (번호가 같아도 파일로 구분한다).
    widget.archive?.addEdit(
      widget.path,
      number: made.number,
      label: label,
      file: dest,
      bytes: made.bytes,
      settings: settings,
      noiseStrength: made.noiseStrength,
      timeline: timeline,
    );
    if (replace != null) _removeEditFile(replace);
    // 보관함 용량 상한을 넘으면 오래된 다른 원본의 기록부터 지운다 (지금 파일의 기록은 남긴다).
    final pruned = widget.archive?.enforceLimit(keepPath: widget.path) ?? 0;
    if (pruned > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).archivePruned(pruned))));
    }
    setState(() {
      _applyTask = null;
      _setDock(left: true, open: true); // 반영하면 기록을 보인다
      // 이제 파일에 들어갔다: 만든 칸을 그대로 듣는다 (미리듣기는 원본에 거는 것이라 끈다).
      _preview = false;
      _noiseOn = made.noiseBaked;
    });
    say(replace != null ? l10n.noiseRebuilt(made.number) : l10n.filterApplied(made.number));
    await _switchSession(seekTo: seekTo);
    return true;
  }

  /// 새 변경본을 쓸 경로: 보관함이 있으면 그 안, 없으면 이 화면의 임시 폴더.
  String _newEditPath() {
    final archived = widget.archive?.newEditPath(widget.path);
    if (archived != null) return archived;
    final dir = _workDir ??= Directory.systemTemp.createTempSync('daylight-sound-lab-');
    return p.join(dir.path, 'edit-${++_editSerial}.wav');
  }

  /// 미리듣기용 "원본 + 구간 목록" 사본을 임시 폴더에 만든다 (필터·노이즈 억제 없음; 진행률은 [변경 저장] 자리에 보인다).
  /// 만들지 못하면 알리고 null.
  Future<String?> _makeBase(Timeline timeline) async {
    if (_applyTask != null) return null;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final String dest;
    try {
      final dir = _workDir ??= Directory.systemTemp.createTempSync('daylight-sound-lab-');
      dest = p.join(dir.path, 'base-${++_editSerial}.wav');
    } on FileSystemException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.filterPreviewFailed(e.message))));
      return null;
    }
    final task = widget.engine.exportAudio(
      widget.path,
      dest,
      format: ExportFormat.wav,
      startSec: 0,
      spanSec: 0,
      bits: 32,
      timeline: timeline,
    );
    setState(() => _applyTask = task);
    messenger.showSnackBar(SnackBar(content: Text(l10n.previewBaseMaking)));
    try {
      await task.result;
      return dest;
    } on ExportCancelled {
      return null;
    } on AudioOpenException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.filterPreviewFailed(e.message))));
      return null;
    } finally {
      if (mounted) setState(() => _applyTask = null);
    }
  }

  /// 구간 편집: 지금 칸의 시간으로 고른 구간을 원본 프레임으로 바꿔 새 구간 목록을 만들고, 지금 칸의 필터 설정
  /// (노이즈 억제 포함) 그대로 원본에서 새 변경본을 만든다. 원본과 앞 칸들은 그대로 남는다.
  Future<void> _editSegments(SegmentEdit op) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final session = _session, d = _duration;
    if (session == null || d == null || d.inMicroseconds <= 0 || _noiseMeasuring) return;
    if (_applyTask != null) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.editBusy)));
      return;
    }
    if (_pendingCuts != null) _cancelCuts();
    if (op == SegmentEdit.trimSilence || op == SegmentEdit.shortenSilence) return _editSilence(shorten: op == SegmentEdit.shortenSilence);
    if (op.needsSelection && _selection.isEmpty) return;
    final rate = session.info.sampleRate;
    final secs = d.inMicroseconds / 1e6;
    int frameAt(double sec) => (sec * rate).round();
    final aSec = _selection.isEmpty ? _status.position.inMicroseconds / 1e6 : _selection.start * secs;
    final bSec = _selection.end * secs;
    String time(double sec) => formatTick(sec, 0.001);
    final range = '${time(aSec)}–${time(bSec)}';
    final entry = _history.current;
    final before = entry.timeline ?? Timeline.whole;
    Timeline after;
    String opLabel;
    var landAt = aSec;
    try {
      switch (op) {
        case SegmentEdit.cut:
          after = before.cut(frameAt(aSec), frameAt(bSec));
          opLabel = l10n.editCutLabel(range);
        case SegmentEdit.keep:
          after = before.keep(frameAt(aSec), frameAt(bSec));
          opLabel = l10n.editKeepLabel(range);
          landAt = 0;
        case SegmentEdit.silence:
          after = before.silence(frameAt(aSec), frameAt(bSec));
          opLabel = l10n.editSilenceLabel(range);
        case SegmentEdit.insertSilence:
          final len = await showInsertSilenceDialog(context, at: time(aSec));
          if (len == null || !mounted || !identical(entry, _history.current)) return;
          after = before.insertSilence(frameAt(aSec), frameAt(len).clamp(1, 1 << 40));
          opLabel = l10n.editInsertLabel(time(aSec), len.toStringAsFixed(2));
        case SegmentEdit.trimSilence || SegmentEdit.shortenSilence:
          return; // 위에서 [_editSilence]로 보냈다
      }
    } on StateError {
      messenger.showSnackBar(SnackBar(content: Text(l10n.editNothingLeft)));
      return;
    }
    await _bakeTimeline(entry, after, opLabel, landAt);
  }

  /// 무음 정리 설정 (화면에 있는 동안 기억한다). 한 번 정하기 전에는 창이 지금 소리의 권장 문턱으로 시작한다.
  SilenceParams _silenceParams = const SilenceParams();
  bool _silenceParamsSet = false;

  /// 무음을 찾는 중 (구간 편집 메뉴를 막는다).
  bool _silenceScanning = false;

  /// 무음 정리로 찾아 그림에 칠해 둔, 아직 자르지 않은 곳들 ([_confirmCuts]로 자른다).
  PendingCuts? _pendingCuts;

  /// [_pendingCuts] 가운데 지금 보고 있는 곳.
  int? _cutIndex;

  /// 지금 칸의 미리보기만 (다른 칸으로 가면 버린 것으로 본다).
  PendingCuts? get _cutsShown {
    final p = _pendingCuts;
    return p != null && identical(p.entry, _history.current) ? p : null;
  }

  /// 무음 정리: 설정을 묻고 지금 칸의 파일에서 무음을 찾아, 앞뒤 무음([shorten]이 아니면) 또는 긴 무음을 한 번에 잘라 새 칸을 만든다.
  /// 지금 칸의 파일은 구간 목록과 시간이 같으므로 찾은 프레임을 그대로 지금 시간으로 쓴다.
  Future<void> _editSilence({required bool shorten}) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final entry = _history.current;
    // 음량 분포는 파일을 열 때 파형과 함께 잰 값이다 (창을 열 때 다시 재지 않는다).
    final wave = entry.waveform;
    final floor = wave?.floorDb, median = wave?.medianDb;
    // 아직 문턱을 고친 적이 없으면 이 소리에 맞춘 권장값으로 시작한다.
    var initial = _silenceParams;
    if (!_silenceParamsSet && floor != null && median != null) {
      final p = initial;
      initial = SilenceParams(
        thresholdDb: suggestedSilenceThreshold(floor, median),
        padSec: p.padSec,
        longerSec: p.longerSec,
        keepSec: p.keepSec,
      );
    }
    final params = await showSilenceDialog(
      context,
      shorten: shorten,
      initial: initial,
      floorDb: floor,
      medianDb: median,
      levelsPending: wave == null && _waveformPending,
    );
    if (params == null || !mounted || _applyTask != null || _silenceScanning) return;
    _silenceParams = params;
    _silenceParamsSet = true;
    final path = entry.path;
    setState(() => _silenceScanning = true);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(l10n.silenceScanning)));
    final SilenceScan scan;
    try {
      // 짧은 무음까지 모두 받아 둔다: 앞뒤 자르기는 맨 앞·맨 뒤만 쓰고, 줄이기는 기준보다 긴 것만 고른다
      // (아무것도 못 자르면 가장 긴 무음이 얼마였는지 알려 주려고).
      scan = await widget.engine.findSilences(path, thresholdDb: params.thresholdDb, minSec: 0.01);
    } on AudioOpenException catch (e) {
      if (mounted) {
        setState(() => _silenceScanning = false);
        messenger.clearSnackBars();
        messenger.showSnackBar(SnackBar(content: Text(l10n.filterApplyFailed(e.message))));
      }
      return;
    }
    if (!mounted) return;
    setState(() => _silenceScanning = false);
    messenger.clearSnackBars(); // "찾는 중" 알림이 (줄을 서 있어도) 결과 알림을 가리지 않게
    if (!identical(entry, _history.current)) return;
    final rate = scan.sampleRate;
    int frames(double sec) => (sec * rate).round();
    final cuts = shorten
        ? shortenSilenceCuts(scan.ranges, longer: frames(params.longerSec), keep: frames(params.keepSec))
        : trimSilenceCuts(scan.ranges, scan.totalFrames, pad: frames(params.padSec));
    if (cuts == null) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.editNothingLeft)));
      return;
    }
    final threshold = formatDb(params.thresholdDb);
    if (cuts.isEmpty) {
      // 왜 자를 것이 없는지 기능별로 알린다 (바닥 잡음보다 문턱이 높아도 무음이 맨 앞·뒤에 없거나 짧게 흩어져 있을 수 있다).
      final longest = scan.ranges.fold(0, (a, r) => r.$2 - r.$1 > a ? r.$2 - r.$1 : a) / rate;
      final message = shorten
          ? l10n.silenceNoneLong(threshold, params.longerSec.toStringAsFixed(1), longest.toStringAsFixed(2))
          : l10n.silenceNoneEnds(threshold);
      messenger.showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    final removed = (cuts.fold(0, (a, c) => a + c.$2 - c.$1) / rate).toStringAsFixed(1);
    final Timeline after;
    try {
      after = (entry.timeline ?? Timeline.whole).closedAt(scan.totalFrames).cutAll(cuts);
    } on StateError {
      messenger.showSnackBar(SnackBar(content: Text(l10n.editNothingLeft)));
      return;
    }
    final opLabel = shorten ? l10n.editShortenLabel('${cuts.length}', removed) : l10n.editTrimLabel(removed);
    final pending = PendingCuts(
      entry: entry,
      cuts: cuts,
      totalFrames: scan.totalFrames,
      sampleRate: rate,
      after: after,
      opLabel: opLabel,
    );
    // 그림이 없으면 보여 줄 곳이 없으니 바로 자른다.
    if (_waveform == null && _spectrogram == null) {
      await _bakeTimeline(entry, after, opLabel, 0);
      return;
    }
    // 바로 자르지 않고 자를 곳을 그림에 칠해 보인다 — 들어 보고 [자르기]로 확정한다.
    setState(() {
      _pendingCuts = pending;
      _cutIndex = null;
    });
    _goToCut(0);
  }

  /// [i]번째 자를 곳으로 간다: 화면에 보이게 옮기고(너무 좁으면 확대), 그 1초 앞에서 듣도록 재생 위치를 옮긴다.
  void _goToCut(int i) {
    final p = _cutsShown;
    final view = _view;
    if (p == null || i < 0 || i >= p.cuts.length) return;
    setState(() => _cutIndex = i);
    final (a, b) = p.fractions[i];
    _reveal(view, a, b, p.totalSec, around: 2);
  }

  /// 파일 비율 [a]..[b]가 화면에 보이게 옮기고(화면의 2%보다 좁으면 앞뒤 [around]초가 보이게 확대), 1초 앞부터 듣도록 재생 위치를 옮긴다.
  void _reveal(ViewRange? view, double a, double b, double totalSec, {required double around}) {
    if (view != null && totalSec > 0) {
      final want = ((b - a) + 2 * around / totalSec).clamp(0.0, 1.0);
      if (b - a < view.span * 0.02 && want < view.span) view.zoomTime(view.span / want);
      if (!view.contains(a) || !view.contains(b)) view.centerOn((a + b) / 2);
    }
    if (totalSec > 0) _seekFraction(((a * totalSec - 1) / totalSec).clamp(0.0, 1.0));
  }

  /// 음량 줄을 보인다 (파형 머리줄의 단추).
  bool _showLoudness = true;

  /// 파형을 왼쪽(위)·오른쪽(아래)으로 나눠 보인다. 스테레오는 처음부터 나눠 보이고(모노는 늘 한 줄),
  /// 단추로 합쳐 볼 수 있다 (스테레오 파일에서만 단추가 뜬다; 저장하지 않는다).
  bool _splitChannels = true;

  /// 선택 구간을 잰 음량 정보. [_selTarget]은 재고 있거나 잰 파일·구간 (같으면 다시 재지 않는다).
  LoudnessStats? _selLoudness;
  ({String path, double start, double end})? _selTarget;
  bool _selMeasuring = false;
  Timer? _selDebounce;
  int _selSerial = 0;

  /// 음량 줄에서 지금 보고 있는 클립.
  int? _clipIndex;

  /// 파형 위 클립 표시 (파일 전체 값의 클립을 비율로 바꾼 것; 같은 값이면 다시 만들지 않는다).
  List<double>? _clipFractions;
  LoudnessStats? _clipFractionsFor;

  List<double>? _clipMarks(LoudnessStats? s) {
    if (s == null || s.clips.isEmpty || s.frames <= 0) return null;
    if (!identical(s, _clipFractionsFor)) {
      _clipFractionsFor = s;
      _clipFractions = [for (final (a, _) in s.clips) a / s.frames];
    }
    return _clipFractions;
  }

  /// 음량 줄에 보일 값: 선택이 있으면 그 구간, 없으면 파일 전체 (파형과 함께 잰 값).
  LoudnessStats? get _shownLoudness => _selection.isEmpty ? _waveform?.loudness : _selLoudness;

  /// 선택(또는 칸)이 바뀌었다: 옛 값을 버리고 손을 뗀 뒤 300 ms에 그 구간을 지금 칸의 파일에서 잰다 (음량 줄이 보일 때만).
  void _measureSelection() {
    final d = _duration;
    final want = _selection.isEmpty || d == null || !_showLoudness
        ? null
        : (path: _workPath, start: _selection.start, end: _selection.end);
    if (want == _selTarget) return; // 반복·0점 맞춤 단추처럼 구간이 그대로인 알림
    _selTarget = want;
    _selDebounce?.cancel();
    final serial = ++_selSerial;
    setState(() {
      _selLoudness = null;
      _clipIndex = null;
      _selMeasuring = want != null;
    });
    if (want == null || d == null) return;
    _selDebounce = Timer(const Duration(milliseconds: 300), () async {
      final secs = d.inMicroseconds / 1e6;
      LoudnessStats? got;
      try {
        got = await widget.engine.measureLoudness(want.path, startSec: want.start * secs, spanSec: (want.end - want.start) * secs);
      } on AudioOpenException {
        got = null;
      }
      if (!mounted || serial != _selSerial) return;
      setState(() {
        _selMeasuring = false;
        _selLoudness = got;
      });
    });
  }

  // 파형·스펙트로그램 두 칸의 높이 나눔 (둘 사이 손잡이로 끈다; 저장하지 않는다).
  // 높이가 넉넉하면 파형이 두 칸 합의 몇 분의 몇인지(_waveShare), 낮은 창에서는 파형 고정 높이(_waveHeight). null이면 기본값.
  final _wavePaneKey = GlobalKey();
  final _specPaneKey = GlobalKey();
  double? _waveShare;
  double? _waveHeight;
  double _dragWave = 0, _dragSpec = 0, _dragMoved = 0;

  static const _minPane = 80.0;

  /// 파형 칸의 최소 높이: 나눠 보이면 줄 둘이 들어가므로 더 크게.
  double get _minWave => _waveSplit ? 120 : _minPane;

  bool get _waveSplit => _splitChannels && (_waveform?.isStereo ?? false);

  /// 스테레오를 나눠 보이면 파형 줄 둘이 들어가므로 기본으로 더 높게 준다.
  double get _defaultWaveShare => _waveSplit ? 0.5 : 0.4;
  double get _defaultWaveHeight => _waveSplit ? 200 : 110;

  void _paneSplitStart(DragStartDetails _) {
    _dragWave = _wavePaneKey.currentContext?.size?.height ?? _defaultWaveHeight;
    _dragSpec = _specPaneKey.currentContext?.size?.height ?? 150;
    _dragMoved = 0;
  }

  void _paneSplitUpdate(DragUpdateDetails d, bool expand) {
    _dragMoved += d.delta.dy;
    final total = _dragWave + _dragSpec;
    final lo = _minWave, hi = total - _minPane;
    final wave = (_dragWave + _dragMoved).clamp(lo, hi < lo ? lo : hi);
    setState(() {
      if (expand) {
        _waveShare = wave / total;
      } else {
        _waveHeight = wave.clamp(_minWave, 800.0);
      }
    });
  }

  /// 파형과 스펙트로그램 사이의 손잡이: 위아래로 끌어 높이를 나누고, 두 번 누르면 처음대로.
  Widget _paneSplitter(AppLocalizations l10n, ColorScheme scheme, bool expand) {
    return Tooltip(
      message: l10n.paneSplitterHint,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeRow,
        child: GestureDetector(
          key: const ValueKey('paneSplitter'),
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: _paneSplitStart,
          onVerticalDragUpdate: (d) => _paneSplitUpdate(d, expand),
          onDoubleTap: _paneSplitReset,
          child: SizedBox(
            height: 10,
            child: Center(
              child: Container(
                width: 48,
                height: 3,
                decoration: BoxDecoration(color: scheme.outline, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _paneSplitReset() => setState(() {
    _waveShare = null;
    _waveHeight = null;
  });

  void _toggleLoudness() {
    setState(() => _showLoudness = !_showLoudness);
    _measureSelection();
  }

  /// [i]번째 클립(음량 줄에 보이는 값의)으로 간다.
  void _goToClip(int i) {
    final s = _shownLoudness, d = _duration;
    if (s == null || d == null || i < 0 || i >= s.clips.length) return;
    setState(() => _clipIndex = i);
    final secs = d.inMicroseconds / 1e6;
    final (a, b) = s.clips[i];
    _reveal(_view, a / s.sampleRate / secs, b / s.sampleRate / secs, secs, around: 0.5);
  }

  void _cancelCuts() => setState(() {
    _pendingCuts = null;
    _cutIndex = null;
  });

  Future<void> _confirmCuts() async {
    final p = _cutsShown;
    if (p == null || _applyTask != null) return;
    _cancelCuts();
    await _bakeTimeline(p.entry, p.after, p.opLabel, 0);
  }

  /// [entry]의 필터 설정·노이즈 억제 그대로 새 구간 목록 [after]로 원본에서 새 칸을 만든다. 만든 뒤 [landAt]초로 간다.
  Future<void> _bakeTimeline(EditEntry entry, Timeline after, String opLabel, double landAt) async {
    // 지금 칸의 필터 설정을 그대로 다시 건다 (원본이면 없음).
    final recipe = FilterSettings();
    if (entry.settings != null) recipe.applyPreset(entry.settings!);
    final stages = recipe.stages(), effects = recipe.effects();
    recipe.dispose();
    final noise = entry.noiseBaked ? await _originalNoiseProfile() : null;
    if (!mounted || !identical(entry, _history.current) || (entry.noiseBaked && noise == null)) return;
    final made = await _bake(
      stages: stages,
      effects: effects,
      noise: noise,
      strength: entry.noiseStrength ?? _noiseStrength,
      settings: entry.settings,
      timeline: after,
      describe: (_) => entry.isOriginal ? opLabel : '$opLabel, ${entry.label}',
      seekTo: Duration(microseconds: (landAt * 1e6).round()),
    );
    if (made) _selection.clear();
  }

  /// 버리거나 지운 변경본의 파일과 보관함 기록을 지운다.
  void _removeEditFile(EditEntry e) {
    final archive = widget.archive;
    final inTemp = _workDir != null && p.isWithin(_workDir!.path, e.path);
    if (archive != null && !inTemp) {
      archive.removeEdit(widget.path, e.path);
    } else {
      _deleteQuietly(e.path);
    }
  }

  /// 보관함에 남은 이 원본의 변경본들을 기록에 되살리고 마지막 칸에서 이어 간다. 되살린 칸 수.
  /// initState에서 부르므로 setState 없이 값만 채운다.
  int _restoreFromArchive() {
    final archived = widget.archive?.lookup(widget.path) ?? const <ArchivedEdit>[];
    if (archived.isEmpty) return 0;
    _history.restore([
      for (final a in archived)
        EditEntry(
          path: a.path,
          bytes: a.bytes,
          label: a.label,
          settings: a.settings,
          noiseStrength: a.noiseStrength,
          timeline: a.timeline,
        )..number = a.number,
    ]);
    final last = _history.current;
    if (last.settings != null) _filters.applyPreset(last.settings!);
    if (last.noiseStrength != null) _noiseStrength = last.noiseStrength!;
    _noiseOn = last.noiseBaked;
    _setDock(left: true, open: true);
    return archived.length;
  }

  void _deleteQuietly(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // 열려 있으면 못 지울 수 있다 — 화면을 떠날 때 폴더째 지운다.
    }
  }

  /// 기록의 [i]번째 칸으로 간다.
  /// 필터 독의 값(노이즈 억제 켬/끔·강도 포함)도 그 칸을 만든 설정으로 바꾼다 (원본은 모두 끔).
  Future<void> _selectHistory(int i) async {
    if (_applyTask != null || i == _history.index) return;
    _history.select(i);
    _loadEntrySettings(_history.current);
    await _switchSession();
  }

  void _loadEntrySettings(EditEntry entry) {
    // 칸의 설정은 그 칸을 만든 필터라 미리듣기로 다시 걸면 두 번 걸린다: 끈다.
    if (_preview) setState(() => _preview = false);
    final settings = entry.settings;
    if (settings == null) {
      _filters.reset();
    } else {
      _filters.applyPreset(settings);
    }
    final strength = entry.noiseStrength;
    setState(() {
      if (strength != null) _noiseStrength = strength;
      _noiseOn = entry.noiseBaked;
    });
  }

  /// 변경본 하나를 지운다: 확인을 받고 기록에서 빼고 파일을 지운다. 지금 듣던 칸이면 바로 앞 칸으로 옮긴다.
  Future<void> _deleteEntry(int i) async {
    if (_applyTask != null || _exportTask != null || i <= 0 || i >= _history.entries.length) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final entry = _history.entries[i];
    final name = l10n.historyEditName(entry.number);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.historyDeleteTitle(name)),
        content: Text(l10n.historyDeleteBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.exportCancel)),
          FilledButton(
            key: const ValueKey('historyDeleteConfirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.historyDeleteConfirm),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _applyTask != null) return;
    final wasCurrent = identical(entry, _history.current);
    _history.remove(_history.entries.indexOf(entry));
    if (wasCurrent) {
      _loadEntrySettings(_history.current);
      await _switchSession();
    }
    _removeEditFile(entry);
    if (!mounted) return;
    setState(() {});
    messenger.showSnackBar(SnackBar(content: Text(l10n.historyDeleted(name))));
  }

  /// 들을 파일([_playPath])로 재생 세션을 바꾼다. 위치·재생 여부·음량·반복은 이어 가고, 파형·스펙트로그램은 칸에 남겨 둔 것을 쓴다.
  /// 원본을 들으면 필터 독의 설정을 재생에 건다 (미리듣기의 필터, 켜져 있으면 노이즈 억제). 변경본은 구운 그대로 듣는다.
  Future<void> _switchSession({Duration? seekTo}) async {
    final entry = _history.current;
    final path = _playPath;
    final pos = _status.position, playing = _status.playing;
    final PlaybackSession next;
    try {
      next = await widget.engine.open(path);
    } on AudioOpenException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).filterApplyFailed(e.message))));
      }
      return;
    }
    if (!mounted || !identical(entry, _history.current) || path != _playPath) {
      next.dispose();
      return;
    }
    final old = _session;
    // 구간 편집으로 길이가 바뀌었으면 보는 범위·선택은 옛 길이의 비율이라 버린다.
    final lengthChanged = next.info.duration != null && next.info.duration != old?.info.duration;
    final oldView = lengthChanged ? _view : null;
    if (lengthChanged) {
      _view = null;
      _selection.clear();
      // 옛 범위를 듣던 위젯이 이번 그리기에서 떨어져 나간 뒤에 버린다.
      if (oldView != null) WidgetsBinding.instance.addPostFrameCallback((_) => oldView.dispose());
    }
    setState(() {
      _session = next;
      _sessionPath = path;
      _waveform = entry.waveform;
      _waveformPending = entry.waveform == null;
      _spectrogram = entry.spectrogram;
      _spectrogramPending = entry.spectrogram == null;
      _noiseFailed = false;
      _noiseRangeFailed = false;
      _clipIndex = null;
    });
    // 칸이 바뀌면 선택 구간의 음량도 그 칸의 파일에서 다시 잰다.
    _measureSelection();
    old?.dispose();
    _previewSent = false;
    _pushPreview(); // 새 세션에는 필터가 없다: 미리듣기가 켜져 있으면 다시 건다.
    next.setVolume(_volume);
    if (_speed != 1) next.setSpeed(_speed);
    final at = seekTo ?? pos;
    if (at > Duration.zero) next.seek(at);
    _loopApplied = null;
    _syncLoop();
    if (playing) next.play();
    _refresh();
    if (entry.waveform == null) unawaited(_loadWaveform());
    if (entry.spectrogram == null) unawaited(_loadSpectrogram());
    if (_noiseOn && !_noiseBaked) unawaited(_setNoiseReduction(true));
  }

  /// 재생 세션이 여는 파일: 원본을 고른 때와 미리듣기 중에는 원본(독의 설정을 재생에 건다), 아니면 고른 변경본.
  /// 구간을 편집한 칸이면 원본 대신 "원본 + 그 구간 목록" 사본([_bases])이다 — 시간 축이 화면과 맞아야 한다.
  String get _playPath {
    if (_noiseBaked) return _history.current.path;
    final t = _history.current.timeline;
    if (t == null || t.isWhole) return widget.path;
    return _bases[t] ?? _history.current.path;
  }

  /// 지금 고른 변경본을 구운 그대로 듣고 있다. 이때 노이즈 억제 조작은 재생에 걸지 않고 그 칸을 원본에서 다시 만든다.
  bool get _noiseBaked => !_preview && !_history.current.isOriginal;

  /// 필터 미리듣기를 켜거나 끈다. 켜면 필터 독의 값이 바뀔 때마다 재생에 곧바로 걸린다 ([_pushPreview]).
  /// 미리듣기는 원본에 독의 설정을 거는 것이라, 변경본을 보고 있으면 원본으로 바꿔 듣고 끄면 그 변경본으로 돌아온다.
  Future<void> _setPreview(bool on) async {
    if (on == _preview) return;
    final t = _history.current.timeline;
    if (on && t != null && !t.isWhole && !_bases.containsKey(t)) {
      final entry = _history.current;
      final made = await _makeBase(t);
      if (!mounted || made == null || !identical(entry, _history.current)) return;
      _bases[t] = made;
    }
    if (!mounted) return;
    setState(() => _preview = on);
    if (_sessionPath != _playPath) {
      unawaited(_switchSession());
    } else {
      _pushPreview();
    }
  }

  /// 미리듣기 상태를 엔진에 보낸다: 켜져 있으면 지금 필터 값, 아니면 끔. 꺼진 채로 거듭 끄지는 않는다.
  void _pushPreview() {
    final session = _session;
    if (session == null) return;
    final stages = _preview ? _filters.stages() : const <FilterStage>[];
    if (stages.isEmpty && !_previewSent) return;
    try {
      session.setFilters(stages);
      _previewSent = stages.isNotEmpty;
    } on AudioOpenException catch (e) {
      if (!mounted) return;
      setState(() => _preview = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).filterPreviewFailed(e.message))));
    }
  }

  /// 프리셋을 고르면 필터 값을 채우고 노이즈 억제를 맞춘다 (미리듣기가 켜져 있으면 바로 들리고, 파일에는 [변경 저장]으로 들어간다).
  void _usePreset(FilterPreset preset) {
    _filters.applyPreset(preset);
    if (preset.noise == _noiseOn) return;
    if (_noiseBaked) {
      // 변경본을 구운 그대로 듣는 중: 프리셋은 독의 값만 채우고(다음 [변경 저장]에 쓰인다) 그 칸을 다시 만들지 않는다.
      setState(() => _noiseOn = preset.noise);
    } else {
      _setNoiseReduction(preset.noise);
    }
  }

  Future<void> _savePreset(String name) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!_filters.anyEnabled && !_noiseOn) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.presetNothingToSave)));
      return;
    }
    final ok = await _presets.save(name, _filters.snapshot(name, noise: _noiseOn));
    messenger.showSnackBar(SnackBar(content: Text(ok ? l10n.presetSaved(name.trim()) : l10n.presetFull(UserPresets.maxCount))));
  }

  Future<void> _open() async {
    final restored = _restoreFromArchive();
    try {
      final path = _playPath;
      final session = await widget.engine.open(path);
      if (!mounted) {
        session.dispose();
        return;
      }
      setState(() {
        _session = session;
        _sessionPath = path;
      });
      if (restored > 0) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).historyRestored(restored))));
      }
      session.setVolume(_volume);
      if (_speed != 1) session.setSpeed(_speed);
      if (widget.autoPlay) session.play();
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
    final entry = _history.current;
    try {
      final w = await widget.engine.waveform(entry.path);
      entry.waveform = w.isEmpty ? null : w;
      if (mounted && identical(entry, _history.current)) {
        setState(() {
          _waveform = w.isEmpty ? null : w;
          _waveformPending = false;
        });
      }
    } catch (e) {
      // 파형 없이 탐색 막대로 계속한다. 엔진이 못 읽은 경우(AudioOpenException)뿐 아니라 뜻밖의 오류도 자리표시에서 멈추지 않게 한다.
      if (e is! AudioOpenException) debugPrint('waveform failed: $e');
      if (mounted && identical(entry, _history.current)) setState(() => _waveformPending = false);
    }
  }

  Future<void> _loadSpectrogram() async {
    final entry = _history.current;
    try {
      final s = await widget.engine.spectrogram(entry.path);
      entry.spectrogram = s.isEmpty ? null : s;
      if (mounted && identical(entry, _history.current)) {
        setState(() {
          _spectrogram = s.isEmpty ? null : s;
          _spectrogramPending = false;
        });
      }
    } on AudioOpenException {
      if (mounted && identical(entry, _history.current)) setState(() => _spectrogramPending = false);
    }
  }

  Future<void> _setNoiseReduction(bool on) async {
    if (_noiseBaked) return _rebuildNoise(on: on);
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
    if (status != null) widget.handle?._setPlaying(status.playing);
    if (status != null) {
      _followPlayhead(status);
    }
  }

  /// 내보내기: 범위·형식을 묻고, 저장 위치를 묻고, 엔진이 쓴다 (재생은 계속된다).
  /// 진행률은 도구 줄에 보이고 [중지]로 멈출 수 있다. [entryIndex]를 주면 변경 기록의 그 칸 소리를 저장한다
  /// (없으면 지금 칸). 재생에 걸린 노이즈 억제는 지금 칸을 저장할 때만 고를 수 있다.
  Future<void> _export([int? entryIndex]) async {
    final d = _duration;
    if (_exportTask != null || d == null) return;
    final entry = entryIndex == null ? _history.current : _history.entries[entryIndex];
    final isCurrent = identical(entry, _history.current);
    final secs = d.inMicroseconds / 1e6;
    final selection = _selection.isEmpty ? null : (from: _selection.start * secs, span: _selection.length * secs);
    final effects = _filters.effects();
    final l10nNow = AppLocalizations.of(context);
    final choice = await showExportDialog(
      context,
      selectionLabel: selection == null
          ? null
          : '${formatTick(selection.from, 0.001)} – ${formatTick(selection.from + selection.span, 0.001)}',
      // 재생에 걸린 노이즈 억제는 원본에 거는 것이라, 원본 칸을 저장할 때만 고를 수 있다.
      noiseActive: isCurrent && entry.isOriginal && _noiseOn && _noiseProfile != null,
      sourceRate: _session?.info.sampleRate,
      effectsLabel: effects.isEmpty ? null : [for (final e in effects) stageLabel(l10nNow, e)].join(', '),
      // 이 칸을 만들 때 같은 종류의 이펙트를 이미 구워 넣었다: 다시 걸면 페이드가 겹친다.
      effectsBaked: effects.any((e) => entry.settings?.stages.containsKey(e.kind) ?? false),
    );
    if (choice == null || !mounted) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final base = p.basenameWithoutExtension(widget.path);
    final ext = '.${choice.format.extension}';
    final edit = entry.isOriginal ? '' : '-edit${entry.number}';
    final name = '$base$edit${choice.denoise ? '-denoised' : ''}${choice.selectionOnly ? '-clip' : ''}$ext';
    final picked = await widget.pickSavePath(name);
    if (picked == null || !mounted) return;
    final dest = picked.toLowerCase().endsWith(ext) ? picked : '$picked$ext';
    if (_history.entries.any((e) => p.equals(dest, e.path))) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.playerExportSameFile)));
      return;
    }
    final task = widget.engine.exportAudio(
      entry.path,
      dest,
      format: choice.format,
      startSec: choice.selectionOnly && selection != null ? selection.from : 0,
      spanSec: choice.selectionOnly && selection != null ? selection.span : 0,
      bits: choice.bits,
      sampleRate: choice.sampleRate,
      noise: isCurrent && choice.denoise ? _noiseProfile : null,
      strength: _noiseStrength,
      effects: choice.effects ? effects : const [],
    );
    setState(() => _exportTask = task);
    String? message;
    try {
      final result = await task.result;
      message = choice.effects && effects.any((e) => e.kind.isNormalize)
          ? l10n.playerExportedGain(p.basename(dest), _gainText(l10n, result))
          : l10n.playerExported(p.basename(dest));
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

  /// 엔진에 걸어 둔 반복 구간 (마이크로초 — 0점 교차에 맞춘 끝이 ms로 깎이지 않게). 같은 구간을 다시 보내지 않으려고 기억한다.
  (int, int)? _loopApplied;
  Timer? _loopDebounce;

  /// 구간 반복: 선택·반복 단추가 바뀌면 엔진에 알린다. 되풀이는 엔진이 끊김 없이 한다.
  /// 켜거나 끌 때는 바로, 켠 채 구간 끝을 끄는 동안에는 손을 멈춘 뒤 한 번만 보낸다 (보낼 때마다 버퍼를 다시 채우므로).
  void _syncLoop() {
    final d = _duration;
    if (d == null || d.inMicroseconds <= 0) return;
    final want = _selection.loop && !_selection.isEmpty
        ? ((_selection.start * d.inMicroseconds).round(), (_selection.end * d.inMicroseconds).round())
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
      s.setLoop(Duration(microseconds: range.$1), Duration(microseconds: range.$2));
    }
  }

  void _seekFraction(double f) {
    final d = _duration;
    if (d == null) return;
    _seek(Duration(microseconds: (f * d.inMicroseconds).round()));
  }

  /// 0점 교차 맞춤 요청 번호. 답이 오기 전에 다시 끌면 옛 답은 버린다.
  int _snapSerial = 0;

  /// 끌기를 마친 구간의 양 끝을 가까운 0점 교차(앞뒤 20 ms 안)로 옮긴다. 교차가 없거나 읽지 못하면 그대로 둔다.
  /// 맞춘 끝을 다시 맞춰도 그대로라 고정된 끝은 움직이지 않는다.
  Future<void> _snapSelection() async {
    final d = _duration;
    if (!_selection.snap || _selection.isEmpty || d == null || d.inMicroseconds <= 0) return;
    final secs = d.inMicroseconds / 1e6;
    final a = _selection.start, b = _selection.end;
    final serial = ++_snapSerial;
    final List<double> at;
    try {
      at = await Future.wait([
        widget.engine.nearestZeroCrossing(_workPath, a * secs),
        widget.engine.nearestZeroCrossing(_workPath, b * secs),
      ]);
    } on AudioOpenException {
      return;
    }
    // 그사이 다시 끌었거나 지웠거나 끄면 맞추지 않는다.
    if (!mounted || serial != _snapSerial || !_selection.snap || _selection.start != a || _selection.end != b) return;
    final s = (at[0] / secs).clamp(0.0, 1.0), e = (at[1] / secs).clamp(0.0, 1.0);
    if (e - s >= SelectionRange.minFraction) _selection.set(s, e);
  }

  void _toggleSnap() {
    _selection.snap = !_selection.snap;
    if (_selection.snap) _snapSelection();
  }

  /// 구간 재생: 구간 시작으로 가서 재생한다.
  void _playSelection() {
    if (_selection.isEmpty) return;
    _seekFraction(_selection.start);
    _session?.play();
    _refresh();
  }

  /// 고른 구간의 평균 스펙트럼을 보이고, 고른 주파수를 노치·피킹 EQ·험 제거에 넣는다 (지금 칸의 파일에서 잰다).
  Future<void> _openSpectrum() async {
    final d = _duration;
    if (_selection.isEmpty || d == null) return;
    final secs = d.inMicroseconds / 1e6;
    final from = _selection.start * secs, to = _selection.end * secs;
    final choice = await showSpectrumDialog(
      context,
      spectrum: widget.engine.measureSpectrum(_workPath, startSec: from, spanSec: to - from),
      range: '${formatTick(from, 0.001)} – ${formatTick(to, 0.001)}',
    );
    if (choice == null || !mounted) return;
    final hz = applySpectrumTarget(_filters, choice.target, choice.hz);
    _accordion.open('filters');
    setState(() => _setDock(left: false, open: true));
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.spectrumApplied(filterShortName(l10n, spectrumTargetKind(choice.target)), formatSpectrumHz(hz)))),
    );
  }

  /// 고른 구간을 노이즈로 쓴다: 그 구간에서 프로파일을 새로 재서 켜고 건다.
  Future<void> _useSelectionAsNoise() async {
    final d = _duration;
    if (_selection.isEmpty || d == null || _noiseMeasuring || _applyTask != null) return;
    final secs = d.inMicroseconds / 1e6;
    var from = _selection.start * secs, span = _selection.length * secs;
    // 구간을 편집한 칸이면 고른 곳을 원본 위치로 바꾼다 (여러 조각에 걸치면 가장 긴 조각).
    final t = _history.current.timeline;
    final rate = _session?.info.sampleRate ?? 0;
    if (t != null && !t.isWhole && rate > 0) {
      final piece = t.longestSourceIn((from * rate).round(), ((from + span) * rate).round());
      if (piece == null) {
        setState(() => _noiseRangeFailed = true);
        return;
      }
      from = piece.start / rate;
      span = (piece.end - piece.start) / rate;
    }
    _accordion.open('filters');
    setState(() {
      _setDock(left: false, open: true); // 노이즈 억제는 필터 독에 있다
      _noiseMeasuring = true;
      _noiseRangeFailed = false;
    });
    try {
      // 노이즈 기준은 늘 원본에서 잰다 (변경본은 이미 노이즈가 줄어 있다; 모든 변경본은 원본에서 만든다).
      final p = await widget.engine.noiseProfileRange(widget.path, startSec: from, spanSec: span);
      if (!mounted) return;
      setState(() {
        _noiseProfile = p;
        _noiseFromSelection = true;
        _noiseOn = true;
        _noiseFailed = false;
        _noiseMeasuring = false;
      });
      if (_noiseBaked) {
        await _rebuildNoise(on: true);
      } else {
        _applyNoiseReduction();
      }
    } on AudioOpenException {
      if (mounted) {
        setState(() {
          _noiseMeasuring = false;
          _noiseRangeFailed = true;
        });
      }
    }
  }

  /// 선택 구간 기준을 버리고 원본 전체에서 자동으로 다시 잰다 (변경본을 듣는 중이면 그 칸을 다시 만든다).
  void _resetNoiseToAuto() {
    setState(() {
      _noiseProfile = null;
      _noiseFromSelection = false;
      _noiseRangeFailed = false;
    });
    if (_noiseBaked) {
      _rebuildNoise(on: true);
      return;
    }
    setState(() => _noiseOn = false);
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
    return _view = ViewRange(durationSec: d.inMicroseconds / 1e6, sampleRate: s.info.sampleRate, freqScale: _specOptions.scale);
  }

  late final SpectrogramOptions _specOptions = widget.spectrogramOptions ?? SpectrogramOptions();

  /// 축 설정이 바뀌면 보는 범위에도 건다.
  void _syncFreqScale() => _view?.setFreqScale(_specOptions.scale);

  @override
  void dispose() {
    _view?.dispose();
    _specOptions.removeListener(_syncFreqScale);
    if (widget.spectrogramOptions == null) _specOptions.dispose();
    _loopDebounce?.cancel();
    _selection.removeListener(_syncLoop);
    _selection.removeListener(_measureSelection);
    _selDebounce?.cancel();
    _selection.dispose();
    _poll?.cancel();
    _exportTask?.cancel(); // 화면을 떠나면 내보내기도 멈춘다 (부분 파일은 엔진이 지운다)
    _applyTask?.cancel();
    _memoryTimer?.cancel();
    _session?.dispose();
    widget.handle?._pause = null;
    _filters.removeListener(_pushPreview);
    _filters.dispose();
    _accordion.dispose();
    if (widget.userPresets == null) _presets.dispose();
    // 작업 사본은 이 화면의 것이다. 엔진이 아직 쥐고 있으면 못 지우므로 조용히 넘긴다 (다음 실행 때 운영체제 임시 폴더 정리에 맡긴다).
    try {
      _workDir?.deleteSync(recursive: true);
    } on FileSystemException {
      // 무시
    }
    super.dispose();
  }

  Duration? get _duration => _session?.info.duration ?? _waveform?.duration;

  void _back() => widget.onBack != null ? widget.onBack!() : Navigator.of(context).maybePop();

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

  void _setSpeed(double v) {
    final speed = v.clamp(kMinSpeed, kMaxSpeed).toDouble();
    if (speed == _speed) return;
    setState(() => _speed = speed);
    _session?.setSpeed(speed);
  }

  /// [ / ] 키: 빠르기 단계를 하나씩 옮긴다.
  void _stepSpeed(int by) {
    final i = kSpeedSteps.indexWhere((s) => s >= _speed - 1e-9);
    final at = (i < 0 ? kSpeedSteps.length - 1 : i) + by;
    _setSpeed(kSpeedSteps[at.clamp(0, kSpeedSteps.length - 1)]);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    widget.handle?._workBytes = _history.usedBytes;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seek(_status.position - _step),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seek(_status.position + _step),
        const SingleActivator(LogicalKeyboardKey.home): () => _seek(Duration.zero),
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () => _stepSpeed(-1),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () => _stepSpeed(1),
        const SingleActivator(LogicalKeyboardKey.escape): _back,
        const SingleActivator(LogicalKeyboardKey.delete): () {
          if (!_selection.isEmpty) _editSegments(SegmentEdit.cut);
        },
      },
      child: Focus(
        autofocus: true,
        // 알림은 창 가운데 좁게 띄운다 (창 폭 전체로 깔리면 필터 독의 [변경 저장]을 가린다).
        child: Theme(
          data: Theme.of(context)
              .copyWith(snackBarTheme: Theme.of(context).snackBarTheme.copyWith(behavior: SnackBarBehavior.floating, width: 440)),
          child: Scaffold(
            appBar: !widget.showAppBar
                ? null
                : AppBar(
              flexibleSpace: const FocusTint(),
              leading: widget.onBack == null
                  ? null
                  : IconButton(
                      key: const ValueKey('playerBack'),
                      tooltip: l10n.playerBack,
                      icon: const AppIcon(AppIcons.back),
                      onPressed: widget.onBack,
                    ),
              title: Text(l10n.playerTitle),
              actions: [
                _memoryChip(l10n),
                const SizedBox(width: AppSpacing.md),
              ],
            ),
            // 창 폭을 다 쓴다: 파형·스펙트로그램은 넓을수록 자세히 보인다. 양옆에 기록·필터 독이 붙는다.
            body: LayoutBuilder(
              builder: (context, box) {
                _leftOpen ??= false;
                _rightOpen ??= box.maxWidth >= _wideWindow;
                final content = _content(context, l10n);
                if (_session == null) return content;
                // 펼친 독이 내용 폭을 [_minContentWidth]보다 좁히면 독은 내용 위에 떠서 열린다 (내용은 띠 폭만 비킨다).
                const rail = CollapsibleDock.railWidth;
                double room() => box.maxWidth - (_leftOpen! ? _historyDockWidth : rail) - (_rightOpen! ? _filterDockWidth : rail);
                // 둘 다 펼쳐 내용이 가려질 만큼 좁으면 마지막으로 펼친 독만 남긴다 (떠 있는 독 둘이 내용을 다 덮지 않게).
                if (_leftOpen! && _rightOpen! && room() < _minContentWidth) {
                  if (_leftLast) {
                    _rightOpen = false;
                  } else {
                    _leftOpen = false;
                  }
                }
                final leftW = _leftOpen! ? _historyDockWidth : rail, rightW = _rightOpen! ? _filterDockWidth : rail;
                final float = room() < _minContentWidth;
                final floating = float && (_leftOpen! || _rightOpen!);
                // 뜨든 붙든 같은 위젯 구조를 유지해 독 안의 상태(열린 칸 등)가 사라지지 않게 한다.
                Widget side(Widget dock, bool open) => Material(elevation: float && open ? 8 : 0, child: dock);
                return Stack(
                  children: [
                    Positioned.fill(left: float ? rail : leftW, right: float ? rail : rightW, child: content),
                    // 떠 있는 독 바깥(내용)을 누르면 독을 접는다.
                    if (floating)
                      Positioned.fill(
                        left: rail,
                        right: rail,
                        child: GestureDetector(
                          key: const ValueKey('dockScrim'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _leftOpen = _rightOpen = false),
                          child: ColoredBox(color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.32)),
                        ),
                      ),
                    Positioned(left: 0, top: 0, bottom: 0, child: side(_historyDock(l10n), _leftOpen!)),
                    Positioned(right: 0, top: 0, bottom: 0, child: side(_filterDock(l10n), _rightOpen!)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: _openError != null
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: _OpenError(path: widget.path, message: _openError!, onBack: _back),
              ),
            )
          : _session == null
          ? const Center(child: CircularProgressIndicator())
          : _body(context, l10n, _session!),
    );
  }

  /// 제목줄의 메모리 사용량 (이 프로세스의 RSS). 올리면 최고치와 작업 사본 크기가 보인다.
  Widget _memoryChip(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final used = _history.usedBytes;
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
          Text(l10n.memoryLabel(formatBytes(_rss)), style: _tabular.merge(theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }

  Widget _historyDock(AppLocalizations l10n) {
    final open = _leftOpen ?? false;
    return CollapsibleDock(
      left: true,
      expanded: open,
      width: _historyDockWidth,
      title: l10n.editHistoryTitle,
      toggleTooltip: open ? l10n.dockCollapse : l10n.dockExpand,
      onToggle: () => setState(() => _setDock(left: true, open: !open)),
      rail: [
        IconButton(
          tooltip: l10n.editHistoryTitle,
          icon: Badge(isLabelVisible: _history.editCount > 0, label: Text('${_history.editCount}'), child: const AppIcon(AppIcons.edited)),
          onPressed: () => setState(() => _setDock(left: true, open: true)),
        ),
      ],
      child: HistoryPanel(
        history: _history,
        maxEdits: _history.maxEdits(_entryBytes, _freeDisk),
        // 반영·내보내기 중에는 칸을 고르거나 저장·삭제하지 않는다 (엔진이 쥔 파일을 지우지 않게).
        enabled: _applyTask == null && _exportTask == null,
        onSelect: _selectHistory,
        onSave: _export,
        onDelete: _deleteEntry,
      ),
    );
  }

  Widget _filterDock(AppLocalizations l10n) {
    final open = _rightOpen ?? false;
    void openAt(String id) {
      _accordion.open(id);
      setState(() => _setDock(left: false, open: true));
    }

    return CollapsibleDock(
      left: false,
      expanded: open,
      width: _filterDockWidth,
      title: l10n.dockTitle,
      toggleTooltip: open ? l10n.dockCollapse : l10n.dockExpand,
      onToggle: () => setState(() => _setDock(left: false, open: !open)),
      rail: [
        IconButton(tooltip: l10n.dockPresets, icon: const AppIcon(AppIcons.presets), onPressed: () => openAt('presets')),
        IconButton(tooltip: l10n.dockFilters, icon: const AppIcon(AppIcons.filters), onPressed: () => openAt('filters')),
        IconButton(tooltip: l10n.dockEffects, icon: const AppIcon(AppIcons.effects), onPressed: () => openAt('effects')),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Accordion(
              controller: _accordion,
              items: [
                AccordionItem(
                  id: 'presets',
                  title: l10n.dockPresets,
                  icon: AppIcons.presets,
                  builder: (_) => PresetsSection(userPresets: _presets, onPreset: _usePreset, onSave: _savePreset),
                ),
                AccordionItem(
                  id: 'filters',
                  title: l10n.dockFilters,
                  icon: AppIcons.filters,
                  initiallyOpen: true,
                  builder: (_) => FiltersSection(
                    settings: _filters,
                    noiseOn: _noiseOn,
                    noiseStrength: _noiseStrength,
                    noiseBusy: _noiseMeasuring || _applyTask != null,
                    onNoise: _setNoiseReduction,
                    onNoiseStrength: (v) => setState(() => _noiseStrength = v),
                    // 끄는 동안은 소리를 다시 채우지 않고 놓을 때 한 번만 건다.
                    // 구워 넣은 칸이면 바탕 칸에서 새 강도로 다시 만든다 (이미 억제된 소리에 또 걸지 않는다).
                    onNoiseStrengthEnd: (_) {
                      if (!_noiseBaked) return _applyNoiseReduction();
                      if (_noiseStrength != _history.current.noiseStrength) _rebuildNoise(on: true);
                    },
                    noiseStatus: _noiseStatus(l10n),
                    // 필터는 원본에 걸리므로 험도 원본에서 찾는다.
                    onDetectHum: () => widget.engine.detectHum(widget.path),
                  ),
                ),
                AccordionItem(
                  id: 'effects',
                  title: l10n.dockEffects,
                  icon: AppIcons.effects,
                  builder: (_) => EffectsSection(settings: _filters, preview: _preview),
                ),
              ],
            ),
          ),
          ApplyFooter(
            onApply: _applyFilters,
            progress: _applyTask?.progress,
            onStop: () => _applyTask?.cancel(),
            preview: _preview,
            onPreview: _setPreview,
          ),
        ],
      ),
    );
  }

  /// 필터 독의 노이즈 억제 줄 아래 상태: 재는 중 · 오류 · 선택 구간 기준([자동으로]) 가운데 하나, 없으면 null.
  Widget? _noiseStatus(AppLocalizations l10n) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final error = theme.textTheme.bodySmall?.copyWith(color: scheme.error);
    if (_noiseMeasuring) {
      return Row(
        children: [
          const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(l10n.playerNoiseAnalyzing, key: const ValueKey('noiseMeasuring'), style: muted, overflow: TextOverflow.ellipsis),
          ),
        ],
      );
    }
    if (_noiseRangeFailed) {
      return Text(
        l10n.playerNoiseRangeFailed,
        key: const ValueKey('noiseRangeFailed'),
        style: error,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }
    if (_noiseFailed) {
      return Text(l10n.playerNoiseFailed, key: const ValueKey('noiseFailed'), style: error, maxLines: 2, overflow: TextOverflow.ellipsis);
    }
    if (_noiseBaked && _noiseOn && !_noiseFromSelection) {
      return Text(l10n.noiseBakedHint, key: const ValueKey('noiseBaked'), style: muted, maxLines: 2, overflow: TextOverflow.ellipsis);
    }
    if (_noiseFromSelection) {
      return Row(
        children: [
          Flexible(
            child: Text(
              l10n.playerNoiseFromSelection,
              key: const ValueKey('noiseFromSelection'),
              style: muted,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // 양옆 독이 붙어 좁아져도 넘치지 않게 단추 글자도 줄어들 수 있게 한다.
          Flexible(
            child: TextButton(
              key: const ValueKey('noiseAuto'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: _resetNoiseToAuto,
              child: Text(l10n.playerNoiseAuto, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
      );
    }
    return null;
  }

  Widget _body(BuildContext context, AppLocalizations l10n, PlaybackSession session) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final info = session.info;
    final duration = _duration;
    final positionMs = _dragMs ?? _status.position.inMilliseconds.toDouble();
    final maxMs = (duration?.inMilliseconds ?? 0).toDouble();
    // 창이 낮으면 분석 카드를 고정 높이로 그리고 그 칸만 스크롤한다(재생 단추 줄은 늘 보인다). 넉넉하면 파형·스펙트로그램이 남는 높이를 나눠 쓴다.
    return LayoutBuilder(
      builder: (context, box) {
        final expand = box.maxHeight >= _expandMinHeight;
        final column = _column(context, l10n, session, theme, scheme, info, duration, positionMs, maxMs, expand);
        return SizedBox(height: box.maxHeight, child: column);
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
    Widget inset(Widget w) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: w,
    );
    Widget pane(Widget row, double height, int flex) => expand ? Expanded(flex: flex, child: row) : SizedBox(height: height, child: row);
    // 위: 파일 정보와 분석 카드. 아래: 위치·재생 단추 줄 (낮은 창에서도 늘 보이게 스크롤 밖에 둔다).
    // 파형:스펙트로그램 높이 나눔 (flex 합 1000). 손잡이로 바꾼다.
    final waveFlex = ((_waveShare ?? _defaultWaveShare) * 1000).round().clamp(100, 900);
    final top = <Widget>[
      _FileHeader(path: widget.path, info: info),
      SizedBox(height: expand ? AppSpacing.lg : AppSpacing.xxl),
      if (_status.error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Text(l10n.playerError(_status.error!), style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error)),
        ),
      // 파형을 못 만들었어도 탐색은 막대로 할 수 있어야 한다.
      if (!hasWave && !_waveformPending && hasSpec) seekSlider,
      if (hasWave || hasSpec)
        fill(
          KeyedSubtree(
            key: ValueKey('analysis_$_workPath'),
            child: AnalysisCard(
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
                        AmpZoomGroup(view: view),
                        if (_waveform!.isStereo)
                          IconButton(
                            key: const ValueKey('channelSplitToggle'),
                            tooltip: l10n.waveChannelsToggle,
                            isSelected: _splitChannels,
                            visualDensity: VisualDensity.compact,
                            icon: const AppIcon(AppIcons.channels),
                            selectedIcon: AppIcon(AppIcons.channels, color: theme.colorScheme.primary),
                            onPressed: () => setState(() => _splitChannels = !_splitChannels),
                          ),
                        IconButton(
                          key: const ValueKey('loudnessToggle'),
                          tooltip: l10n.loudnessToggle,
                          isSelected: _showLoudness,
                          visualDensity: VisualDensity.compact,
                          icon: const AppIcon(AppIcons.loudness),
                          selectedIcon: AppIcon(AppIcons.loudness, color: theme.colorScheme.primary),
                          onPressed: _toggleLoudness,
                        ),
                        FollowToggle(follow: _follow, onChanged: (v) => setState(() => _follow = v)),
                      ],
                    ),
                    inset(TimeRuler(view: view)),
                    pane(
                      inset(
                        Row(
                          key: _wavePaneKey,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AmplitudeGutter(view: view, split: _splitChannels && _waveform!.isStereo),
                            Expanded(
                              child: WaveformView(
                                key: const ValueKey('waveform'),
                                split: _splitChannels && _waveform!.isStereo,
                                cutMarks: _cutsShown?.fractions,
                                clipMarks: _showLoudness ? _clipMarks(_waveform!.loudness) : null,
                                waveform: _waveform!,
                                view: view,
                                fraction: (positionMs / maxMs).clamp(0.0, 1.0),
                                semanticLabel: l10n.playerWaveform,
                                hint: l10n.playerHintTime,
                                selection: _selection,
                                onSelectionDone: _snapSelection,
                                onScrub: (f) => setState(() => _dragMs = f * maxMs),
                                onSeek: seekFraction,
                                loadDetail: (start, span, cols) =>
                                    widget.engine.waveformRange(_workPath, startSec: start, spanSec: span, columns: cols),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _waveHeight ?? _defaultWaveHeight,
                      waveFlex,
                    ),
                    if (hasSpec) _paneSplitter(l10n, scheme, expand),
                  ] else if (_waveformPending)
                    fill(WaveformPlaceholder(height: expand ? null : 110), 2),
                  if (hasSpec) ...[
                    PaneHeader(
                      icon: AppIcons.spectrogram,
                      title: l10n.playerSpectrogramTitle,
                      actions: [
                        if (!hasWave) TimeZoomGroup(view: view),
                        SpectrogramSettingsButtons(options: _specOptions),
                        FreqZoomGroup(view: view),
                        if (!hasWave) FollowToggle(follow: _follow, onChanged: (v) => setState(() => _follow = v)),
                      ],
                    ),
                    if (!hasWave) inset(TimeRuler(view: view)),
                    pane(
                      inset(
                        Row(
                          key: _specPaneKey,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FreqGutter(view: view),
                            Expanded(
                              child: SpectrogramView(
                                key: const ValueKey('spectrogram'),
                                cutMarks: _cutsShown?.fractions,
                                spectrogram: _spectrogram!,
                                view: view,
                                fraction: (positionMs / maxMs).clamp(0.0, 1.0),
                                semanticLabel: l10n.playerSpectrogram,
                                hint: l10n.playerHintFreq,
                                selection: _selection,
                                onSelectionDone: _snapSelection,
                                onScrub: (f) => setState(() => _dragMs = f * maxMs),
                                onSeek: seekFraction,
                                options: _specOptions,
                                loadDetail: (start, span, cols, fft, lo, hi, window) => widget.engine.spectrogramRange(
                                  _workPath,
                                  startSec: start,
                                  spanSec: span,
                                  columns: cols,
                                  fftSize: fft,
                                  loHz: lo,
                                  hiHz: hi,
                                  window: window,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      150,
                      1000 - waveFlex,
                    ),
                  ] else if (_spectrogramPending)
                    fill(SpectrogramPlaceholder(key: const ValueKey('spectrogramPending'), height: expand ? null : 150), 3),
                  inset(TimeScrollbar(view: view)),
                  if (_showLoudness && hasWave)
                    AnimatedBuilder(
                      animation: _selection,
                      builder: (context, _) => LoudnessBar(
                        stats: _shownLoudness,
                        selection: !_selection.isEmpty,
                        measuring: _selection.isEmpty ? _waveformPending : _selMeasuring,
                        clipIndex: _clipIndex,
                        onGoToClip: _goToClip,
                      ),
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  if (_cutsShown case final cuts?)
                    CutPreviewBar(
                      pending: cuts,
                      index: _cutIndex,
                      onGo: _goToCut,
                      onCancel: _cancelCuts,
                      onConfirm: _applyTask == null ? _confirmCuts : null,
                    ),
                  SelectionBar(
                    selection: _selection,
                    durationSec: maxMs / 1000,
                    noiseBusy: _noiseMeasuring || _applyTask != null,
                    onPlay: _playSelection,
                    onUseAsNoise: _useSelectionAsNoise,
                    onToggleSnap: _toggleSnap,
                    onEdit: _applyTask == null && !_silenceScanning ? _editSegments : null,
                    onSpectrum: _openSpectrum,
                  ),
                ],
              ),
            ),
          ),
          5,
        )
      else ...[
        if (_waveformPending) fill(WaveformPlaceholder(height: expand ? null : 110), 2) else seekSlider,
        if (_spectrogramPending) ...[
          const SizedBox(height: AppSpacing.sm),
          fill(SpectrogramPlaceholder(key: const ValueKey('spectrogramPending'), height: expand ? null : 150), 3),
        ],
      ],
    ];
    final bottom = <Widget>[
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
      LayoutBuilder(
        builder: (context, controls) {
          // 양옆 칸이 넉넉해야 [내보내기] 옆에 "구간 편집" 글자까지 들어간다.
          final wideControls = controls.maxWidth >= 760;
          return Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: _exportTask == null
                            ? TextButton.icon(
                                key: const ValueKey('exportButton'),
                                icon: const AppIcon(AppIcons.export, size: 18),
                                label: Text(l10n.playerExport),
                                onPressed: _export,
                              )
                            : _exportProgress(l10n, _exportTask!),
                      ),
                      AnimatedBuilder(
                        animation: _selection,
                        builder: (context, _) => SegmentEditMenu(
                          buttonKey: const ValueKey('segmentEditMenu'),
                          // 좁은 창에서는 아이콘만 (재생 단추 줄이 넘치지 않게).
                          label: wideControls,
                          hasSelection: !_selection.isEmpty,
                          onEdit: _applyTask == null && !_silenceScanning ? _editSegments : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(tooltip: l10n.playerRestart, icon: const AppIcon(AppIcons.skipBack), onPressed: () => _seek(Duration.zero)),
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
              IconButton(tooltip: l10n.playerStop, icon: const AppIcon(AppIcons.stop), onPressed: _stop),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SpeedMenu(speed: _speed, onChanged: _setSpeed),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(child: _VolumeControl(volume: _volume, onChanged: _setVolume)),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
      SizedBox(height: expand ? AppSpacing.md : AppSpacing.xl),
      Text(
        l10n.playerShortcutsHint,
        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
    ];
    if (expand) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...top, ...bottom]);
    }
    // 낮은 창: 파형·스펙트로그램은 고정 높이로 그리고 그 칸만 스크롤한다 — 재생 단추가 창 밖으로 밀려나지 않게.
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            key: const ValueKey('playerScroll'),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
          ),
        ),
        ...bottom,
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
      l10n.playerSampleRate((info.sampleRate / 1000).toStringAsFixed(info.sampleRate % 1000 == 0 ? 0 : 1)),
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
          decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(AppRadius.tile)),
          child: Center(child: AppIcon(AppIcons.audioFile, size: 32, color: scheme.primary)),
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
    final icon = volume == 0 ? AppIcons.speakerMute : (volume < 0.5 ? AppIcons.speakerLow : AppIcons.speakerHigh);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
        // 좁은 창에서는 속도 단추에 자리를 내주고 줄어든다.
        Flexible(
          child: SizedBox(
            width: 140,
            child: Slider(
              key: const ValueKey('volume'),
              value: volume,
              label: l10n.playerVolume,
              semanticFormatterCallback: (v) => '${l10n.playerVolume} ${(v * 100).round()}%',
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _OpenError extends StatelessWidget {
  const _OpenError({required this.path, required this.message, required this.onBack});

  final String path;
  final String message;
  final VoidCallback onBack;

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
          Text(l10n.playerOpenFailed(p.basename(path)), style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xs),
          SelectableText(message, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(onPressed: onBack, child: Text(l10n.playerBack)),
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
