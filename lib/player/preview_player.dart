import 'dart:async';

import 'package:flutter/foundation.dart';

import 'audio_engine.dart';

/// 파일 하나를 간단히 들어 보는 재생기 (홈 기록 줄의 [재생], 녹음 일시정지 중 듣기).
/// 한 번에 한 파일만 연다: 다른 파일을 열면 앞의 것은 닫는다. 끝까지 들으면 닫힌다.
class PreviewPlayer extends ChangeNotifier {
  PreviewPlayer(this.engine, {this.pollInterval = const Duration(milliseconds: 100)});

  final AudioEngine engine;
  final Duration pollInterval;

  PlaybackSession? _session;
  String? _path;
  Timer? _poll;
  Duration _position = Duration.zero;
  bool _opening = false;

  /// 늦게 열린 옛 요청은 버린다.
  int _serial = 0;

  /// 열려 있는(또는 여는 중인) 파일.
  String? get path => _path;
  bool get playing => _session != null;
  bool get opening => _opening;
  Duration get position => _position;

  /// 파일 길이 (머리말에 없으면 null).
  Duration? get duration => _session?.info.duration;

  /// [path]를 [from]부터 재생한다. 열지 못하면 [AudioOpenException].
  Future<void> play(String path, {Duration from = Duration.zero}) async {
    final serial = ++_serial;
    _close();
    _path = path;
    _opening = true;
    _position = from;
    notifyListeners();
    try {
      final session = await engine.open(path);
      if (serial != _serial) {
        session.dispose();
        return;
      }
      _session = session;
      if (from > Duration.zero) session.seek(from);
      session.play();
      _poll = Timer.periodic(pollInterval, (_) => _tick());
    } catch (_) {
      if (serial == _serial) _path = null;
      rethrow;
    } finally {
      if (serial == _serial) {
        _opening = false;
        notifyListeners();
      }
    }
  }

  /// 같은 파일이면 멈추고, 아니면 처음부터 재생한다.
  Future<void> toggle(String path) => _path == path ? Future.sync(stop) : play(path);

  /// 재생 중이면 [to]로 옮긴다.
  void seek(Duration to) {
    final s = _session;
    if (s == null) return;
    s.seek(to);
    _position = to;
    notifyListeners();
  }

  void stop() {
    _serial++;
    final had = _path != null;
    _close();
    _opening = false;
    if (had) notifyListeners();
  }

  void _tick() {
    final s = _session;
    if (s == null) return;
    final st = s.status();
    if (st.finished || st.error != null) {
      stop();
      return;
    }
    if (st.position != _position) {
      _position = st.position;
      notifyListeners();
    }
  }

  void _close() {
    _poll?.cancel();
    _poll = null;
    _session?.dispose();
    _session = null;
    _path = null;
  }

  @override
  void dispose() {
    _serial++;
    _close();
    super.dispose();
  }
}
