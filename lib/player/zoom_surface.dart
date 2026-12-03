import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'view_range.dart';

/// 파형·스펙트로그램이 함께 쓰는 확대 조작 면: 휠·트랙패드로 확대/이동, 눌러서 이동(끌면 놓을 때 한 번), 가리킨 곳의 읽기값.
///
/// - 휠 = 시간 확대/축소 (가리킨 지점 고정), Shift+휠 = 시간 이동, [frequency]가 켜져 있으면 Alt+휠 = 주파수 확대/축소
///   (Alt+Shift+휠 = 주파수 이동). 트랙패드는 모으기 = 확대, 두 손가락 밀기 = 이동.
/// - 위치는 항상 파일 전체 기준 비율(0..1)이다. [builder]는 지금 화면에 맞춰 그린다.
class ZoomSurface extends StatefulWidget {
  const ZoomSurface({
    super.key,
    required this.view,
    required this.fraction,
    required this.onSeek,
    required this.builder,
    this.onScrub,
    this.frequency = false,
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

  /// 주파수 축 확대를 받는다 (스펙트로그램).
  final bool frequency;

  /// 가리킨 곳의 읽기값. [fraction]은 파일 전체 기준 시간 비율, [fromBottom]은 아래에서부터의 높이 비율(0..1).
  final String? Function(double fraction, double fromBottom)? readout;

  /// 지금 화면 범위로 그린다. [playFraction]은 파일 전체 기준 재생(또는 끄는) 위치.
  final Widget Function(BuildContext context, Size size, double playFraction) builder;
  final String? semanticLabel;

  @override
  State<ZoomSurface> createState() => _ZoomSurfaceState();
}

class _ZoomSurfaceState extends State<ZoomSurface> {
  double? _drag;
  Offset? _hover;
  Size _size = Size.zero;
  double _lastScale = 1;
  Offset _lastPan = Offset.zero;

  ViewRange get _view => widget.view;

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
    if (kb.isAltPressed && widget.frequency) {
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
              cursor: SystemMouseCursors.click,
              onHover: (e) => setState(() => _hover = e.localPosition),
              onExit: (_) => setState(() => _hover = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => widget.onSeek(_toFraction(d.localPosition.dx)),
                onHorizontalDragStart: (d) => _scrub(_toFraction(d.localPosition.dx)),
                onHorizontalDragUpdate: (d) => _scrub(_toFraction(d.localPosition.dx)),
                onHorizontalDragEnd: (_) {
                  final f = _drag;
                  setState(() => _drag = null);
                  if (f != null) widget.onSeek(f);
                },
                onHorizontalDragCancel: () => setState(() => _drag = null),
                child: AnimatedBuilder(
                  animation: _view,
                  builder: (context, _) => Stack(
                    fit: StackFit.passthrough,
                    children: [
                      widget.builder(context, _size, _drag ?? widget.fraction),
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
