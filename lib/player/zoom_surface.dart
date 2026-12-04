import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cut_preview.dart';
import 'selection.dart';
import 'view_range.dart';

/// 파형·스펙트로그램이 함께 쓰는 확대 조작 면: 휠·트랙패드로 확대/이동, 눌러서 이동(끌면 놓을 때 한 번), 가리킨 곳의 읽기값.
///
/// - 휠 = 시간 확대/축소 (가리킨 지점 고정), Shift+휠 = 시간 이동, [frequency]가 켜져 있으면 Alt+휠 = 주파수 확대/축소
///   (Alt+Shift+휠 = 주파수 이동), [amplitude]가 켜져 있으면 Alt+휠 = 세로(진폭) 확대/축소. 트랙패드는 모으기 = 확대, 두 손가락 밀기 = 이동.
/// - 고른 구간의 양 끝은 Shift 없이 끌어 조절한다 (끝에서 [edgeGrab] 픽셀 안이면 잡히고 커서가 바뀐다).
/// - 위치는 항상 파일 전체 기준 비율(0..1)이다. [builder]는 지금 화면에 맞춰 그린다.
class ZoomSurface extends StatefulWidget {
  const ZoomSurface({
    super.key,
    required this.view,
    required this.fraction,
    required this.onSeek,
    required this.builder,
    this.onScrub,
    this.selection,
    this.onSelectionDone,
    this.cutMarks,
    this.clipMarks,
    this.frequency = false,
    this.amplitude = false,
    this.readout,
    this.hint,
    this.semanticLabel,
  });

  /// 올려 두면 오른쪽 아래에 뜨는 조작 안내.
  final String? hint;

  final ViewRange view;

  /// 재생 위치 (0..1). 끄는 동안은 끄는 위치로 바뀐다.
  final double fraction;
  final ValueChanged<double> onSeek;
  final ValueChanged<double>? onScrub;

  /// Shift+끌기로 고르는 구간. 있으면 이 면에 칠해 보인다.
  final SelectionRange? selection;

  /// 구간을 고르거나 끝을 끌다가 손을 뗐다 (0점 교차에 맞출 때).
  final VoidCallback? onSelectionDone;

  /// 아직 자르지 않은 자를 곳들 (파일 전체 기준 비율). 붉게 칠해 보인다.
  final List<(double, double)>? cutMarks;

  /// 클립 위치들 (파일 전체 기준 비율). 위쪽에 붉은 세모와 옅은 세로선으로 보인다.
  final List<double>? clipMarks;

  /// 주파수 축 확대를 받는다 (스펙트로그램).
  final bool frequency;

  /// Alt+휠로 세로(진폭)를 확대한다 (파형).
  final bool amplitude;

  /// 가리킨 곳의 읽기값. [fraction]은 파일 전체 기준 시간 비율, [fromBottom]은 아래에서부터의 높이 비율(0..1).
  final String? Function(double fraction, double fromBottom)? readout;

  /// 지금 화면 범위로 그린다. [playFraction]은 파일 전체 기준 재생(또는 끄는) 위치.
  final Widget Function(BuildContext context, Size size, double playFraction) builder;
  final String? semanticLabel;

  @override
  State<ZoomSurface> createState() => _ZoomSurfaceState();
}

/// 구간 끝을 잡을 수 있는 거리(픽셀).
const edgeGrab = 8.0;

class _ZoomSurfaceState extends State<ZoomSurface> {
  /// 누른 순간 잡은 구간 끝의 반대쪽 끝 (0..1). 이 지점을 고정하고 끝을 끈다.
  double? _grabAnchor;
  double? _drag;
  double? _selectAnchor;

  /// 누른 지점: 끌기로 인식되기까지 움직인 거리만큼 선택이 밀리지 않게 시작점으로 쓴다.
  double? _downDx;
  Offset? _hover;
  Size _size = Size.zero;
  double _lastScale = 1;
  Offset _lastPan = Offset.zero;

  ViewRange get _view => widget.view;

  /// [dx]에서 [edgeGrab] 안에 있는 구간 끝이면 그 반대쪽 끝(고정할 지점)을, 아니면 null.
  double? _anchorForEdgeAt(double dx) {
    final sel = widget.selection;
    if (sel == null || sel.isEmpty || _size.width <= 0) return null;
    double x(double f) => (f - _view.start) / _view.span * _size.width;
    final ds = (x(sel.start) - dx).abs(), de = (x(sel.end) - dx).abs();
    if (math.min(ds, de) > edgeGrab) return null;
    return ds <= de ? sel.end : sel.start;
  }

  double _toFraction(double dx) => (_view.start + (_size.width <= 0 ? 0 : (dx / _size.width).clamp(0.0, 1.0)) * _view.span).clamp(0.0, 1.0);

  void _scrub(double f) {
    setState(() => _drag = f);
    widget.onScrub?.call(f);
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final pos = e.localPosition;
    final delta = e.scrollDelta;
    // 같은 휠을 위의 스크롤 영역과 나눠 갖지 않도록 가져온다.
    GestureBinding.instance.pointerSignalResolver.register(e, (_) => _wheel(pos, delta));
  }

  void _wheel(Offset pos, Offset delta) {
    final kb = HardwareKeyboard.instance;
    final w = math.max(_size.width, 1.0), h = math.max(_size.height, 1.0);
    final factor = math.exp(-delta.dy * 0.003);
    if (kb.isAltPressed && widget.amplitude) {
      _view.zoomAmp(factor);
    } else if (kb.isAltPressed && widget.frequency) {
      if (kb.isShiftPressed) {
        _view.panFreq(-delta.dy / h);
      } else {
        _view.zoomFreq(factor, anchor: 1 - pos.dy / h);
      }
    } else if (kb.isShiftPressed || delta.dx.abs() > delta.dy.abs()) {
      _view.panTime((delta.dx != 0 ? delta.dx : delta.dy) / w);
    } else {
      _view.zoomTime(factor, anchor: pos.dx / w);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, box) {
          _size = Size(box.maxWidth, box.maxHeight.isFinite ? box.maxHeight : 0);
          return Listener(
            onPointerSignal: _onSignal,
            onPointerPanZoomStart: (_) {
              _lastScale = 1;
              _lastPan = Offset.zero;
            },
            onPointerPanZoomUpdate: (e) {
              final w = math.max(_size.width, 1.0), h = math.max(_size.height, 1.0);
              if (e.scale != _lastScale) {
                _view.zoomTime(e.scale / _lastScale, anchor: e.localPosition.dx / w);
                _lastScale = e.scale;
              }
              final d = e.pan - _lastPan;
              _lastPan = e.pan;
              if (d.dx != 0) _view.panTime(-d.dx / w);
              if (widget.frequency && d.dy != 0 && _view.freqZoom > 1) _view.panFreq(d.dy / h);
            },
            child: MouseRegion(
              cursor: _hover != null && _anchorForEdgeAt(_hover!.dx) != null ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.click,
              onHover: (e) => setState(() => _hover = e.localPosition),
              onExit: (_) => setState(() => _hover = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => widget.onSeek(_toFraction(d.localPosition.dx)),
                // Shift를 누르고 끌면 구간 선택, 그냥 끌면 위치 이동.
                onHorizontalDragDown: (d) {
                  _downDx = d.localPosition.dx;
                  _grabAnchor = _anchorForEdgeAt(d.localPosition.dx);
                },
                onHorizontalDragStart: (d) {
                  final f = _toFraction(d.localPosition.dx);
                  if (_grabAnchor != null) {
                    _selectAnchor = _grabAnchor;
                    widget.selection!.set(_selectAnchor!, f);
                  } else if (widget.selection != null && HardwareKeyboard.instance.isShiftPressed) {
                    _selectAnchor = _toFraction(_downDx ?? d.localPosition.dx);
                    widget.selection!.set(_selectAnchor!, f);
                  } else {
                    _scrub(f);
                  }
                },
                onHorizontalDragUpdate: (d) {
                  final f = _toFraction(d.localPosition.dx);
                  final a = _selectAnchor;
                  if (a != null) {
                    widget.selection!.set(a, f);
                  } else {
                    _scrub(f);
                  }
                },
                onHorizontalDragEnd: (_) {
                  _grabAnchor = null;
                  if (_selectAnchor != null) {
                    _selectAnchor = null;
                    widget.onSelectionDone?.call();
                    return;
                  }
                  final f = _drag;
                  setState(() => _drag = null);
                  if (f != null) widget.onSeek(f);
                },
                onHorizontalDragCancel: () {
                  _selectAnchor = null;
                  _grabAnchor = null;
                  setState(() => _drag = null);
                },
                child: AnimatedBuilder(
                  animation: Listenable.merge([_view, widget.selection]),
                  builder: (context, _) => Stack(
                    fit: StackFit.passthrough,
                    children: [
                      widget.builder(context, _size, _drag ?? widget.fraction),
                      if (widget.clipMarks != null && widget.clipMarks!.isNotEmpty)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              key: const ValueKey('clipMarks'),
                              painter: _ClipsPainter(
                                clips: widget.clipMarks!,
                                start: _view.start,
                                span: _view.span,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                      if (widget.cutMarks != null && widget.cutMarks!.isNotEmpty)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              key: const ValueKey('cutMarks'),
                              painter: _CutsPainter(
                                cuts: widget.cutMarks!,
                                start: _view.start,
                                span: _view.span,
                                color: cutMarkColor(Theme.of(context).brightness),
                              ),
                            ),
                          ),
                        ),
                      if (widget.selection != null && !widget.selection!.isEmpty)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _SelectionPainter(
                                from: (widget.selection!.start - _view.start) / _view.span,
                                to: (widget.selection!.end - _view.start) / _view.span,
                                color: selectionColor(Theme.of(context).brightness),
                              ),
                            ),
                          ),
                        ),
                      if (_hover != null && widget.readout != null) _hoverLayer(context),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// 가리킨 곳의 세로선과 읽기값 (오른쪽 위; 선이 오른쪽 절반이면 왼쪽 위로 피한다).
  Widget _hoverLayer(BuildContext context) {
    final h = _hover!;
    final text = widget.readout!(_toFraction(h.dx), 1 - (_size.height <= 0 ? 0 : (h.dy / _size.height).clamp(0.0, 1.0)));
    final scheme = Theme.of(context).colorScheme;
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            Positioned(left: h.dx, top: 0, bottom: 0, width: 1, child: ColoredBox(color: scheme.onSurface.withValues(alpha: 0.35))),
            if (widget.hint != null)
              Positioned(
                bottom: 4,
                right: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(4)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(widget.hint!, key: const ValueKey('paneHint'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ),
                ),
              ),
            if (text != null)
              Positioned(
                top: 4,
                left: h.dx > _size.width / 2 ? 6 : null,
                right: h.dx > _size.width / 2 ? null : 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(4)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      text,
                      key: const ValueKey('hoverReadout'),
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 고른 구간을 옅게 칠하고 양 끝에 선을 긋는다 ([from]·[to]는 화면 폭에 대한 비율, 화면 밖이면 잘린다).
class _SelectionPainter extends CustomPainter {
  _SelectionPainter({required this.from, required this.to, required this.color});

  final double from, to;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (to < 0 || from > 1) return;
    final x0 = from.clamp(0.0, 1.0) * size.width, x1 = to.clamp(0.0, 1.0) * size.width;
    canvas.drawRect(Rect.fromLTRB(x0, 0, x1, size.height), Paint()..color = color.withValues(alpha: 0.22));
    final edge = Paint()
      ..color = color
      ..strokeWidth = 2;
    if (from >= 0 && from <= 1) canvas.drawLine(Offset(x0, 0), Offset(x0, size.height), edge);
    if (to >= 0 && to <= 1) canvas.drawLine(Offset(x1, 0), Offset(x1, size.height), edge);
    // 끌 수 있다는 표시: 양 끝 위쪽의 작은 손잡이.
    final grip = Paint()..color = color;
    const gw = 8.0, gh = 18.0;
    if (from >= 0 && from <= 1) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x0 - gw / 2, 0, gw, gh), const Radius.circular(2)), grip);
    if (to >= 0 && to <= 1) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x1 - gw / 2, 0, gw, gh), const Radius.circular(2)), grip);
  }

  @override
  bool shouldRepaint(_SelectionPainter old) => old.from != from || old.to != to || old.color != color;
}

/// 자를 곳들: 옅게 칠하고 빗금을 긋는다. 화면에서 1 px보다 좁아도 보이게 최소 2 px로 그린다.
class _CutsPainter extends CustomPainter {
  _CutsPainter({required this.cuts, required this.start, required this.span, required this.color});

  final List<(double, double)> cuts;
  final double start, span;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = color.withValues(alpha: 0.28);
    final hatch = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    final edge = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (final (a, b) in cuts) {
      final from = (a - start) / span, to = (b - start) / span;
      if (to < 0 || from > 1) continue;
      var x0 = from.clamp(0.0, 1.0) * size.width, x1 = to.clamp(0.0, 1.0) * size.width;
      if (x1 - x0 < 2) {
        final mid = (x0 + x1) / 2;
        x0 = mid - 1;
        x1 = mid + 1;
      }
      final rect = Rect.fromLTRB(x0, 0, x1, size.height);
      canvas.drawRect(rect, fill);
      canvas.save();
      canvas.clipRect(rect);
      for (var x = x0 - size.height; x < x1; x += 8) {
        canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), hatch);
      }
      canvas.restore();
      canvas.drawLine(Offset(x0, 0), Offset(x0, size.height), edge);
      canvas.drawLine(Offset(x1, 0), Offset(x1, size.height), edge);
    }
  }

  @override
  bool shouldRepaint(_CutsPainter old) => old.cuts != cuts || old.start != start || old.span != span || old.color != color;
}

/// 클립 위치: 옅은 세로선과 위쪽의 아래로 향한 세모. 같은 화소에 여러 개면 한 번만 그린다.
class _ClipsPainter extends CustomPainter {
  _ClipsPainter({required this.clips, required this.start, required this.span, required this.color});

  final List<double> clips;
  final double start, span;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    final mark = Paint()..color = color;
    var last = -1;
    for (final c in clips) {
      final f = (c - start) / span;
      if (f < 0 || f > 1) continue;
      final x = f * size.width;
      if (x.round() == last) continue;
      last = x.round();
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      canvas.drawPath(
        Path()
          ..moveTo(x - 5, 0)
          ..lineTo(x + 5, 0)
          ..lineTo(x, 8)
          ..close(),
        mark,
      );
    }
  }

  @override
  bool shouldRepaint(_ClipsPainter old) => old.clips != clips || old.start != start || old.span != span || old.color != color;
}
