import 'package:daylight_sound_lab/player/audio_engine.dart';

/// 네이티브 라이브러리 없이 화면을 시험하는 가짜 엔진. 호출을 기록하고 상태는 테스트가 정한다.
class FakeAudioEngine implements AudioEngine {
  FakeAudioEngine({this.info = defaultInfo, this.openError});

  static const defaultInfo = AudioInfo(
    codec: 'FLAC',
    sampleRate: 44100,
    channels: 2,
    bitsPerSample: 16,
    duration: Duration(minutes: 3, seconds: 5),
  );

  final AudioInfo info;
  final String? openError;
  final opened = <String>[];
  FakeSession? last;

  @override
  Future<PlaybackSession> open(String path) async {
    opened.add(path);
    if (openError != null) throw AudioOpenException(openError!);
    return last = FakeSession(info);
  }
}

class FakeSession implements PlaybackSession {
  FakeSession(this.info);

  @override
  final AudioInfo info;

  final calls = <String>[];
  Duration position = Duration.zero;
  bool playing = false;
  bool finished = false;
  double volume = 1;
  bool disposed = false;

  @override
  void play() {
    calls.add('play');
    playing = true;
  }

  @override
  void pause() {
    calls.add('pause');
    playing = false;
  }

  @override
  void seek(Duration to) {
    calls.add('seek ${to.inMilliseconds}');
    position = to;
  }

  @override
  void setVolume(double v) => volume = v;

  @override
  PlaybackStatus status() => PlaybackStatus(position: position, playing: playing, finished: finished);

  @override
  void dispose() => disposed = true;
}
