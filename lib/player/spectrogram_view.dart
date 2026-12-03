import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'audio_engine.dart';
import 'axis_ticks.dart';
import 'spectrogram.dart';
import 'selection.dart';
import 'view_range.dart';
import 'zoom_surface.dart';

/// 확대한 구간·주파수 대역의 스펙트로그램을 엔진에 다시 잰다.
typedef SpectrogramDetailLoader = Future<SpectrogramDetail> Function(
  double startSec,
  double spanSec,
  int columns,
  int fftSize,
  double loHz,
  double hiHz,
);

/// 스펙트로그램을 그리고 재생 위치를 세로선으로 보인다 (가로 = 시간, 세로 = 주파수).
/// 눌러서 그 위치로 가고, 끌면 손을 뗄 때 한 번 간다 — 파형과 같은 동작이다.
/// [view]로 시간과 주파수를 따로 확대한다. 계산해 둔 격자보다 가까이 보면 [loadDetail]로 그 구간·대역만
/// 더 촘촘하게(시간 간격) 그리고 더 긴 창(주파수 해상도)으로 다시 재서 바꾼다.
class SpectrogramView extends StatefulWidget {
  const SpectrogramView({
    super.key,
    required this.spectrogram,
    required this.view,
    required this.fraction,
    required this.onSeek,
    this.onScrub,
    this.loadDetail,
    this.height,
    this.semanticLabel,
    this.hint,
    this.selection,
  });

  /// 마우스를 올렸을 때 구석에 뜨는 조작 안내.
  final String? hint;

  /// Shift+끌기로 고르는 구간 (null이면 선택 없음).
  final SelectionRange? selection;
  final Spectrogram spectrogram;
  final ViewRange view;
  final double fraction;
  final ValueChanged<double> onSeek;
  final ValueChanged<double>? onScrub;
  final SpectrogramDetailLoader? loadDetail;

  /// null이면 주어진 높이를 다 쓴다.
  final double? height;
  final String? semanticLabel;

  /// 주파수 배율에 맞는 FFT 창 길이: 더 확대할수록 길게 (해상도 ↑, 시간 해상도 ↓).
  /// 보이는 구간보다 길어지지 않게 [visibleFrames]로 막는다.
  static int fftFor(double freqZoom, double visibleFrames) {
    var n = freqZoom < 2 ? 2048 : freqZoom < 4 ? 4096 : freqZoom < 8 ? 8192 : 16384;
    while (n > 256 && n > visibleFrames) {
      n ~/= 2;
    }
    return n;
  }

  @override
  State<SpectrogramView> createState() => _SpectrogramViewState();
}

class _SpectrogramViewState extends State<SpectrogramView> {
  ui.Image? _image;
  int _top = 255;
  SpectrogramDetail? _detail;
  ui.Image? _detailImage;
  Timer? _debounce;
  int _token = 0;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    widget.view.addListener(_schedule);
    _build();
  }

  @override
  void didUpdateWidget(SpectrogramView old) {
    super.didUpdateWidget(old);
    if (!identical(old.view, widget.view)) {
      old.view.removeListener(_schedule);
      widget.view.addListener(_schedule);
      _dropDetail();
    }
    if (!identical(old.spectrogram, widget.spectrogram)) {
      _dropDetail();
      _build();
    }
  }

  Future<void> _build() async {
    final source = widget.spectrogram;
    final top = source.topLevel;
    final image = await source.toImage();
    if (!mounted || !identical(source, widget.spectrogram)) {
      image.dispose();
      return;
    }
    final old = _image;
    setState(() {
      _image = image;
      _top = top;
    });
    old?.dispose();
  }

  @override
  void dispose() {
    widget.view.removeListener(_schedule);
    _debounce?.cancel();
    _image?.dispose();
    _detailImage?.dispose();
    super.dispose();
  }

  void _dropDetail() {
    _token++;
    _detail = null;
    final old = _detailImage;
    _detailImage = null;
    old?.dispose();
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _fetch);
  }

  Future<void> _fetch() async {
    final load = widget.loadDetail;
    if (!mounted || load == null || _size.width <= 0) return;
    final v = widget.view, sg = widget.spectrogram;
    final dur = v.durationSec, nyq = sg.nyquist;
    // 계산해 둔 격자로 충분한가: 시간 칸이 화소보다 드물어졌거나 주파수를 두 배 넘게 확대했을 때만 다시 잰다.
    final needTime = sg.columns * v.span < _size.width * 0.9;
    final needFreq = v.freqZoom >= 2;
    if (!needTime && !needFreq) {
      if (_detail != null) setState(_dropDetail);
      return;
    }
    final vs = v.start * dur, ve = v.end * dur;
    final lo = v.freqLo * nyq, hi = v.freqHi * nyq;
    final fft = SpectrogramView.fftFor(v.freqZoom, v.span * v.totalFrames);
    final d = _detail;
    if (d != null && d.fftSize == fft && d.covers(vs, ve, lo, hi) && d.secPerColumn <= (ve - vs) / _size.width * 1.1) return;
    // 보이는 범위 앞뒤·위아래로 반 화면씩 더 재서, 조금 밀어도 다시 재지 않는다.
    final tm = (ve - vs) / 2, fm = (hi - lo) / 2;
    final from = (vs - tm).clamp(0.0, dur), to = (ve + tm).clamp(0.0, dur);
    final columns = ((to - from) / (ve - vs) * _size.width).ceil().clamp(1, 4096);
    final token = ++_token;
    try {
      final r = await load(from, to - from, columns, fft, (lo - fm).clamp(0.0, nyq), (hi + fm).clamp(0.0, nyq));
      if (!mounted || token != _token) return;
      final image = await r.toImage(_top);
      if (!mounted || token != _token) {
        image.dispose();
        return;
      }
      final old = _detailImage;
      setState(() {
        _detail = r;
        _detailImage = image;
      });
      old?.dispose();
    } on AudioOpenException {
      // 계산해 둔 격자로 계속 그린다.
    }
  }

  /// 가리킨 곳의 읽기값: 시간 · 주파수 · 세기(dBFS).
  String? _readout(double f, double fromBottom) {
    final v = widget.view, sg = widget.spectrogram;
    final hz = (v.freqLo + fromBottom * v.freqSpan) * sg.nyquist;
    final sec = f * v.durationSec;
    final time = formatTick(sec, timeStep(v.span * v.durationSec, 8) / 20);
    final level = _levelAt(sec, hz);
    final dbText = level == null ? '' : ' · ${level.toStringAsFixed(0)} dB';
    return '$time · ${hz.round()} Hz$dbText';
  }

  double? _levelAt(double sec, double hz) {
    final d = _detail;
    int? value;
    if (d != null && sec >= d.startSec && sec < d.endSec && hz >= d.loHz && hz <= d.hiHz) {
      final c = ((sec - d.startSec) / d.spanSec * d.columns).floor().clamp(0, d.columns - 1);
      final b = (hz * d.fftSize / d.sampleRate).round() - d.firstBin;
      if (b >= 0 && b < d.bins) value = d.data[c * d.bins + b];
    } else {
      final sg = widget.spectrogram;
      if (sg.isEmpty) return null;
      final c = (sec * sg.sampleRate / sg.hop - 0.5 * sg.fftSize / sg.hop).floor().clamp(0, sg.columns - 1);
      final b = (hz * sg.fftSize / sg.sampleRate).round().clamp(0, sg.bins - 1);
      value = sg.data[c * sg.bins + b];
    }
    return value == null ? null : value / 255 * -Spectrogram.floorDb + Spectrogram.floorDb;
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    return SizedBox(
        height: widget.height,
        width: double.infinity,
        child: ZoomSurface(
          view: view,
          fraction: widget.fraction,
          onSeek: widget.onSeek,
          onScrub: widget.onScrub,
          frequency: true,
          semanticLabel: widget.semanticLabel,
          readout: _readout,
          hint: widget.hint,
          selection: widget.selection,
          builder: (context, size, play) {
            if ((size.width - _size.width).abs() > 0.5 || (size.height - _size.height).abs() > 0.5) {
              _size = size;
              WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
            }
            final sg = widget.spectrogram;
            final d = _detail;
            final dur = view.durationSec;
            _Layer? layer;
            final di = _detailImage;
            if (di != null && d != null && d.covers(view.start * dur, view.end * dur, view.freqLo * sg.nyquist, view.freqHi * sg.nyquist)) {
              final binHz = d.sampleRate / d.fftSize;
              layer = _Layer(di, d.startSec / dur, d.endSec / dur, d.hiHz + binHz / 2, binHz);
            } else if (_image != null) {
              final binHz = sg.nyquist / (sg.bins - 1);
              layer = _Layer(_image!, 0, 1, sg.nyquist + binHz / 2, binHz);
            }
            return CustomPaint(
              size: Size(size.width, size.height),
              painter: _SpectrogramPainter(
                layer: layer,
                nyquist: sg.nyquist,
                start: view.start,
                span: view.span,
                freqLo: view.freqLo,
                freqHi: view.freqHi,
                fraction: play,
              ),
            );
          },
        ),
    );
  }
}

/// 그릴 그림과 그 그림이 덮는 범위: 가로는 시간 비율 [t0]..[t1], 세로는 맨 위 줄의 위쪽 가장자리 [topHz]에서
/// 줄마다 [binHz]씩 내려간다.
class _Layer {
  const _Layer(this.image, this.t0, this.t1, this.topHz, this.binHz);

  final ui.Image image;
  final double t0, t1, topHz, binHz;
}

class _SpectrogramPainter extends CustomPainter {
  _SpectrogramPainter({
    required this.layer,
    required this.nyquist,
    required this.start,
    required this.span,
    required this.freqLo,
    required this.freqHi,
    required this.fraction,
  });

  final _Layer? layer;
  final double nyquist;
  final double start, span, freqLo, freqHi;
  final double fraction;

  /// 눈금 간격(Hz): 가로선이 대여섯 줄 안팎이 되게.
  static double tickStep(double range) => niceStep(range, 6);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    final l = layer;
    if (l != null) {
      final img = l.image;
      final w = img.width.toDouble(), h = img.height.toDouble();
      final x0 = (start - l.t0) / (l.t1 - l.t0) * w;
      final x1 = (start + span - l.t0) / (l.t1 - l.t0) * w;
      final y0 = (l.topHz - freqHi * nyquist) / l.binHz;
      final y1 = (l.topHz - freqLo * nyquist) / l.binHz;
      canvas.drawImageRect(
        img,
        Rect.fromLTRB(math.max(0, x0), math.max(0, y0), math.min(w, x1), math.min(h, y1)),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    // 주파수 눈금: 옅은 가로선과 왼쪽 글자.
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    final loHz = freqLo * nyquist, hiHz = freqHi * nyquist;
    final step = tickStep(hiHz - loHz);
    for (var hz = (loHz / step).ceil() * step; hz < hiHz; hz += step) {
      if (hz <= 0) continue;
      final y = size.height * (1 - (hz - loHz) / (hiHz - loHz));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    final playX = (fraction - start) / span * size.width;
    if (playX >= 0 && playX <= size.width) {
      final px = playX.clamp(1.0, size.width - 1);
      canvas.drawLine(
        Offset(px, 0),
        Offset(px, size.height),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_SpectrogramPainter old) =>
      old.fraction != fraction ||
      !identical(old.layer?.image, layer?.image) ||
      old.start != start ||
      old.span != span ||
      old.freqLo != freqLo ||
      old.freqHi != freqHi ||
      old.nyquist != nyquist;
}

/// 스펙트로그램을 계산하는 동안 보이는 자리표시: 같은 높이의 빈 상자.
class SpectrogramPlaceholder extends StatelessWidget {
  const SpectrogramPlaceholder({super.key, this.height});

  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadius.button),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: const Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
    );
  }
}
