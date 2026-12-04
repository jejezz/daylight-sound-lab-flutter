import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'audio_engine.dart';
import 'axis_ticks.dart';
import 'selection.dart';
import 'spectrogram.dart';
import 'spectrogram_options.dart';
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
  SpectrogramWindow window,
);

/// 스펙트로그램을 그리고 재생 위치를 세로선으로 보인다 (가로 = 시간, 세로 = 주파수).
/// 눌러서 그 위치로 가고, 끌면 손을 뗄 때 한 번 간다 — 파형과 같은 동작이다.
/// [view]로 시간과 주파수를 따로 확대하고, 주파수 축은 선형·로그([ViewRange.freqScale])로 그린다. 계산해 둔 격자보다
/// 가까이 보거나 [options]로 FFT 길이·창 함수를 바꾸면 [loadDetail]로 보이는 구간·대역만 다시 재서 바꾼다.
class SpectrogramView extends StatefulWidget {
  const SpectrogramView({
    super.key,
    required this.spectrogram,
    required this.view,
    required this.fraction,
    required this.onSeek,
    this.onScrub,
    this.loadDetail,
    this.options,
    this.height,
    this.semanticLabel,
    this.hint,
    this.selection,
    this.onSelectionDone,
    this.cutMarks,
  });

  /// 마우스를 올렸을 때 구석에 뜨는 조작 안내.
  final String? hint;

  /// Shift+끌기로 고르는 구간 (null이면 선택 없음).
  final SelectionRange? selection;

  /// 구간을 고르거나 끝을 끌다가 손을 뗐다 ([ZoomSurface.onSelectionDone]).
  final VoidCallback? onSelectionDone;

  /// 아직 자르지 않은 자를 곳들 ([ZoomSurface.cutMarks]).
  final List<(double, double)>? cutMarks;
  final Spectrogram spectrogram;
  final ViewRange view;
  final double fraction;
  final ValueChanged<double> onSeek;
  final ValueChanged<double>? onScrub;
  final SpectrogramDetailLoader? loadDetail;

  /// FFT 길이·창 함수 (null이면 자동 · Hann).
  final SpectrogramOptions? options;

  /// null이면 주어진 높이를 다 쓴다.
  final double? height;
  final String? semanticLabel;

  /// 주파수 배율에 맞는 FFT 창 길이: 더 확대할수록 길게 (해상도 ↑, 시간 해상도 ↓).
  /// 보이는 구간보다 길어지지 않게 [visibleFrames]로 막는다.
  static int fftFor(double freqZoom, double visibleFrames) {
    var n = freqZoom < 2
        ? 2048
        : freqZoom < 4
        ? 4096
        : freqZoom < 8
        ? 8192
        : 16384;
    while (n > 256 && n > visibleFrames) {
      n ~/= 2;
    }
    return n;
  }

  /// 로그 축 전체 그림의 줄 수.
  static const logRows = 512;

  @override
  State<SpectrogramView> createState() => _SpectrogramViewState();
}

class _SpectrogramViewState extends State<SpectrogramView> {
  ui.Image? _image;
  ui.Image? _logImage;
  int _top = 255;
  SpectrogramDetail? _detail;
  ui.Image? _detailImage;
  SpectrogramWindow _detailWindow = SpectrogramWindow.hann;

  /// 그림을 만든 축과, 로그면 그림이 덮는 축 좌표 범위.
  FreqScale _detailScale = FreqScale.linear;
  double _detailU0 = 0, _detailU1 = 1;
  late FreqScale _scale = widget.view.freqScale;
  Timer? _debounce;
  int _token = 0;
  Size _size = Size.zero;

  SpectrogramWindow get _window => widget.options?.window ?? SpectrogramWindow.hann;

  @override
  void initState() {
    super.initState();
    widget.view.addListener(_onView);
    widget.options?.addListener(_onOptions);
    _build();
  }

  @override
  void didUpdateWidget(SpectrogramView old) {
    super.didUpdateWidget(old);
    if (!identical(old.view, widget.view)) {
      old.view.removeListener(_onView);
      widget.view.addListener(_onView);
      _scale = widget.view.freqScale;
      _dropDetail();
    }
    if (!identical(old.options, widget.options)) {
      old.options?.removeListener(_onOptions);
      widget.options?.addListener(_onOptions);
      _onOptions();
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
    final old = _image, oldLog = _logImage;
    setState(() {
      _image = image;
      _logImage = null;
      _top = top;
    });
    old?.dispose();
    oldLog?.dispose();
    _ensureLogImage();
  }

  /// 로그 축이면 전체 격자를 로그 줄로 다시 놓은 그림을 만든다 (한 번 만들면 축 범위와 상관없이 쓴다).
  Future<void> _ensureLogImage() async {
    if (_scale != FreqScale.log || _logImage != null || _image == null) return;
    final sg = widget.spectrogram, v = widget.view;
    if (sg.isEmpty) return;
    const rows = SpectrogramView.logRows;
    final image = await gridToImageRows(
      sg.data,
      sg.columns,
      sg.bins,
      _top,
      rows,
      (r) => v.hzAt(1 - (r + 0.5) / rows) * sg.fftSize / sg.sampleRate,
    );
    if (!mounted || !identical(sg, widget.spectrogram) || _scale != FreqScale.log || _logImage != null) {
      image.dispose();
      return;
    }
    setState(() => _logImage = image);
  }

  @override
  void dispose() {
    widget.view.removeListener(_onView);
    widget.options?.removeListener(_onOptions);
    _debounce?.cancel();
    _image?.dispose();
    _logImage?.dispose();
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

  void _onView() {
    if (widget.view.freqScale != _scale) {
      _scale = widget.view.freqScale;
      setState(_dropDetail);
      _ensureLogImage();
    }
    _schedule();
  }

  void _onOptions() {
    if (!mounted) return;
    setState(_dropDetail);
    _schedule();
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
    final options = widget.options;
    // 계산해 둔 격자로 충분한가: 시간 칸이 화소보다 드물어졌거나, 주파수 해상도가 두 배 넘게 모자라거나(로그 축은 낮은 쪽이
    // 펴지므로 거의 늘), FFT 길이·창을 직접 골랐을 때만 다시 잰다.
    final needTime = sg.columns * v.span < _size.width * 0.9;
    final needFreq = v.freqResolutionZoom >= 2;
    final custom = options?.customAnalysis ?? false;
    if (!needTime && !needFreq && !custom) {
      if (_detail != null) setState(_dropDetail);
      return;
    }
    final vs = v.start * dur, ve = v.end * dur;
    final lo = v.loHz, hi = v.hiHz;
    final fft = options?.fftSize ?? SpectrogramView.fftFor(v.freqResolutionZoom, v.span * v.totalFrames);
    final window = _window;
    final d = _detail;
    if (d != null &&
        d.fftSize == fft &&
        _detailWindow == window &&
        _detailScale == v.freqScale &&
        d.covers(vs, ve, lo, hi) &&
        d.secPerColumn <= (ve - vs) / _size.width * 1.1) {
      return;
    }
    // 보이는 범위 앞뒤·위아래로 반 화면씩 더 재서, 조금 밀어도 다시 재지 않는다 (위아래는 축 좌표로).
    final tm = (ve - vs) / 2, fm = v.freqSpan / 2;
    final from = (vs - tm).clamp(0.0, dur), to = (ve + tm).clamp(0.0, dur);
    final u0 = (v.freqLo - fm).clamp(0.0, 1.0), u1 = (v.freqHi + fm).clamp(0.0, 1.0);
    final reqLo = u0 <= 0 ? 0.0 : v.hzAt(u0), reqHi = v.hzAt(u1).clamp(0.0, nyq);
    final columns = ((to - from) / (ve - vs) * _size.width).ceil().clamp(1, 4096);
    final scale = v.freqScale;
    final token = ++_token;
    try {
      final r = await load(from, to - from, columns, fft, reqLo, reqHi, window);
      if (!mounted || token != _token) return;
      final binHz = r.sampleRate / r.fftSize;
      final ui.Image image;
      var du0 = 0.0, du1 = 1.0;
      if (scale == FreqScale.log) {
        // 받은 대역(칸 가장자리까지)을 축 좌표로 고르게 놓은 줄들.
        du0 = v.uAt(math.max(r.loHz - binHz / 2, 1));
        du1 = v.uAt(r.hiHz + binHz / 2);
        final rows = (_size.height * (du1 - du0) / v.freqSpan).round().clamp(64, 2048);
        image = await gridToImageRows(
          r.data,
          r.columns,
          r.bins,
          _top,
          rows,
          (row) => v.hzAt(du1 - (row + 0.5) / rows * (du1 - du0)) / binHz - r.firstBin,
        );
      } else {
        image = await r.toImage(_top);
      }
      if (!mounted || token != _token) {
        image.dispose();
        return;
      }
      final old = _detailImage;
      setState(() {
        _detail = r;
        _detailImage = image;
        _detailWindow = window;
        _detailScale = scale;
        _detailU0 = du0;
        _detailU1 = du1;
      });
      old?.dispose();
    } on AudioOpenException {
      // 계산해 둔 격자로 계속 그린다.
    }
  }

  /// 가리킨 곳의 읽기값: 시간 · 주파수 · 세기(dBFS).
  String? _readout(double f, double fromBottom) {
    final v = widget.view;
    final hz = v.hzAt(v.freqLo + fromBottom * v.freqSpan);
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

  /// 지금 축으로 그릴 그림과 그 그림이 덮는 범위.
  _Layer? _layer() {
    final view = widget.view, sg = widget.spectrogram;
    final dur = view.durationSec, nyq = sg.nyquist;
    final d = _detail, di = _detailImage;
    final log = view.freqScale == FreqScale.log;
    if (di != null && d != null && _detailScale == view.freqScale && d.covers(view.start * dur, view.end * dur, view.loHz, view.hiHz)) {
      final t0 = d.startSec / dur, t1 = d.endSec / dur;
      if (log) return _Layer(di, t0, t1, _detailU1, (_detailU1 - _detailU0) / di.height);
      final binHz = d.sampleRate / d.fftSize;
      return _Layer(di, t0, t1, (d.hiHz + binHz / 2) / nyq, binHz / nyq);
    }
    if (log) {
      final li = _logImage;
      return li == null ? null : _Layer(li, 0, 1, 1, 1 / li.height);
    }
    final img = _image;
    if (img == null) return null;
    final binHz = nyq / (sg.bins - 1);
    return _Layer(img, 0, 1, (nyq + binHz / 2) / nyq, binHz / nyq);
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
        onSelectionDone: widget.onSelectionDone,
        cutMarks: widget.cutMarks,
        builder: (context, size, play) {
          if ((size.width - _size.width).abs() > 0.5 || (size.height - _size.height).abs() > 0.5) {
            _size = size;
            WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
          }
          final ticks = [for (final hz in freqTickValues(view.loHz, view.hiHz, log: view.freqScale == FreqScale.log)) view.uAt(hz)];
          return CustomPaint(
            size: Size(size.width, size.height),
            painter: _SpectrogramPainter(
              layer: _layer(),
              start: view.start,
              span: view.span,
              freqLo: view.freqLo,
              freqHi: view.freqHi,
              ticks: ticks,
              fraction: play,
            ),
          );
        },
      ),
    );
  }
}

/// 그릴 그림과 그 그림이 덮는 범위: 가로는 시간 비율 [t0]..[t1], 세로는 맨 위 줄의 위쪽 가장자리가 축 좌표 [uTop]이고
/// 줄마다 [uPerRow]씩 내려간다.
class _Layer {
  const _Layer(this.image, this.t0, this.t1, this.uTop, this.uPerRow);

  final ui.Image image;
  final double t0, t1, uTop, uPerRow;
}

class _SpectrogramPainter extends CustomPainter {
  _SpectrogramPainter({
    required this.layer,
    required this.start,
    required this.span,
    required this.freqLo,
    required this.freqHi,
    required this.ticks,
    required this.fraction,
  });

  final _Layer? layer;
  final double start, span, freqLo, freqHi;

  /// 가로 눈금선의 축 좌표.
  final List<double> ticks;
  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    final l = layer;
    if (l != null) {
      final img = l.image;
      final w = img.width.toDouble(), h = img.height.toDouble();
      final x0 = (start - l.t0) / (l.t1 - l.t0) * w;
      final x1 = (start + span - l.t0) / (l.t1 - l.t0) * w;
      final y0 = (l.uTop - freqHi) / l.uPerRow;
      final y1 = (l.uTop - freqLo) / l.uPerRow;
      // 그림이 보이는 범위를 다 덮지 못하면(가장자리) 덮는 만큼만 그 자리에 그린다.
      final src = Rect.fromLTRB(math.max(0, x0), math.max(0, y0), math.min(w, x1), math.min(h, y1));
      if (src.width > 0 && src.height > 0) {
        final dst = Rect.fromLTRB(
          (src.left - x0) / (x1 - x0) * size.width,
          (src.top - y0) / (y1 - y0) * size.height,
          (src.right - x0) / (x1 - x0) * size.width,
          (src.bottom - y0) / (y1 - y0) * size.height,
        );
        canvas.drawImageRect(img, src, dst, Paint()..filterQuality = FilterQuality.medium);
      }
    }
    // 주파수 눈금: 옅은 가로선 (글자는 왼쪽 칸).
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (final u in ticks) {
      final y = size.height * (1 - (u - freqLo) / (freqHi - freqLo));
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
      old.layer?.uTop != layer?.uTop ||
      old.start != start ||
      old.span != span ||
      old.freqLo != freqLo ||
      old.freqHi != freqHi ||
      !_sameTicks(old.ticks, ticks);

  static bool _sameTicks(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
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
