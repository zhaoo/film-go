import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'controls.dart';
import 'meter.dart';

/// The red index is fixed. The reference pairs move freely underneath it.
class ExposureStrip extends StatefulWidget {
  const ExposureStrip({
    super.key,
    required this.exposure,
    required this.onChanged,
    required this.onDrag,
    required this.onSelect,
  });

  final Exposure exposure;
  final void Function(Control, double) onChanged;
  final ValueChanged<bool> onDrag;
  final ValueChanged<Control> onSelect;

  @override
  State<ExposureStrip> createState() => _ExposureStripState();
}

class _ExposureStripState extends State<ExposureStrip> {
  Exposure get exposure => widget.exposure;
  Control vertical = Control.aperture;

  void _move(Control control, double delta, double step) {
    final current =
        control == Control.aperture ? exposure.aperture : exposure.shutter;
    widget.onChanged(control, current + delta / step);
  }

  Widget _number(String text, double size) {
    return Center(
      child: FractionallySizedBox(
        widthFactor: .90,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              style: figures.copyWith(
                  fontSize: size, letterSpacing: -.032 * size)),
        ),
      ),
    );
  }

  Iterable<Widget> _row(Control control, double width) sync* {
    final p = exposure.position(control);
    final first = math.max(exposure.first(control), (p - 2.48).ceil());
    final last = math.min(exposure.last(control), (p + 2.48).floor());
    for (int i = first; i <= last; i++) {
      yield _mark(control, i, width);
    }
  }

  Widget _mark(Control control, int stop, double width) {
    final upper = control == Control.aperture;
    final delta = (stop - exposure.position(control)) * (upper ? 1 : -1);
    final distance = delta.abs();
    final focus = (1.0 - distance).clamp(0.0, 1.0);
    final offset = 64 * delta + 32 * delta.clamp(-1.0, 1.0);
    final span = 64 + 53 * focus;
    final opacity =
        (1 - .245 * distance) * ((2.48 - distance) / .45).clamp(0.0, 1.0);
    final text = reading(control, stop);
    final size = 18 - 2 * (distance - 1).clamp(0.0, 1.0) + 14 * focus;
    return Positioned(
      left: width * (.5 + (offset - span / 2) / 400),
      width: width * span / 400,
      top: 0,
      bottom: 0,
      child: Align(
        alignment: upper ? Alignment.topCenter : Alignment.bottomCenter,
        child: FractionallySizedBox(
          heightFactor: .5,
          child: Opacity(
            opacity: opacity,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (distance < .04) {
                  widget.onSelect(control);
                } else {
                  widget.onChanged(control, stop.toDouble());
                }
              },
              child: Stack(alignment: Alignment.center, children: [
                _number(
                    text,
                    size *
                        (text.length >= 7
                            ? .79
                            : text.length == 6
                                ? .91
                                : 1)),
                if (distance > .015)
                  Align(
                    alignment:
                        upper ? Alignment.bottomCenter : Alignment.topCenter,
                    child: const SizedBox(
                        width: 1,
                        height: 4,
                        child: ColoredBox(color: Colors.white60)),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final step = w * .21;
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(
            gestureSettings: const DeviceGestureSettings(touchSlop: 3)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (_) => widget.onDrag(true),
          onHorizontalDragUpdate: (e) => _move(
              exposure.priority,
              exposure.priority == Control.aperture ? -e.delta.dx : e.delta.dx,
              step),
          onHorizontalDragEnd: (_) => widget.onDrag(false),
          onHorizontalDragCancel: () => widget.onDrag(false),
          onVerticalDragStart: (e) {
            vertical = e.localPosition.dy < box.maxHeight / 2
                ? Control.aperture
                : Control.shutter;
            widget.onDrag(true);
          },
          onVerticalDragUpdate: (e) => _move(vertical, -e.delta.dy, step),
          onVerticalDragEnd: (_) => widget.onDrag(false),
          onVerticalDragCancel: () => widget.onDrag(false),
          child: Stack(alignment: Alignment.center, children: [
            const SizedBox(
                height: 1,
                width: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.white30,
                      Colors.white30,
                      Colors.transparent
                    ],
                    stops: [0, .15, .85, 1],
                  )),
                )),
            ..._row(Control.aperture, w),
            ..._row(Control.shutter, w),
            const IgnorePointer(
                child: SizedBox(
                    width: 2.5,
                    height: 14,
                    child: ColoredBox(color: Color(0xffff493c)))),
          ]),
        ),
      );
    });
  }
}
