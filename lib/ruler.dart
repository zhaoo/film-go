import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'controls.dart';

String compensationLabel(int thirds) {
  final whole = thirds.abs() ~/ 3;
  final fraction = const ['', '⅓', '⅔'][thirds.abs() % 3];
  final sign = thirds < 0
      ? '−'
      : thirds > 0
          ? '+'
          : '';
  return '$sign${whole == 0 && thirds != 0 ? '' : whole}$fraction';
}

class Ruler extends StatelessWidget {
  const Ruler(
      {super.key,
      required this.count,
      required this.position,
      required this.label,
      required this.onTap,
      this.value,
      this.unit,
      this.thirds = false});
  final int count;
  final double position;
  final String Function(int) label;
  final ValueChanged<int> onTap;
  final String? value, unit;
  final bool thirds;
  bool get compact => value == null;

  Widget _tick(int index, int offset) {
    if (index == 0 && offset < 0 || index == count - 1 && offset > 0) {
      return const SizedBox(width: 1);
    }
    final long = offset == 0 && (!thirds || index % 3 == 0);
    return Container(
        width: 1,
        height: long ? 11 : 5,
        color: long ? Colors.white : Colors.white54);
  }

  Widget _mark(int index, double step, double width) {
    final dx = (index - position) * step;
    final name = label(index);
    final printed = !thirds || index % 3 == 0;
    return Positioned(
      left: (width - step) / 2 + dx,
      width: step,
      top: 0,
      bottom: 0,
      child: Opacity(
        opacity: (1 - dx.abs() / (width * .59)).clamp(.1, 1.0),
        child: Semantics(
          button: true,
          selected: (index - position).abs() < .001,
          label: printed ? null : name,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(index),
            child: Column(children: [
              SizedBox(
                  height: 17,
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        if (thirds)
                          _tick(index, 0)
                        else
                          for (int j = -2; j <= 2; j++) _tick(index, j)
                      ])),
              SizedBox(height: compact ? 3 : 6),
              if (printed)
                Flexible(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(name,
                            style: figures.copyWith(
                                fontSize: compact ? 14 : 16,
                                letterSpacing: -.35)))),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final stride = width * (thirds ? .075 : .2);
    final radius = (width / stride / 2).ceil();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (value != null)
        SizedBox(
            height: 68,
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(TextSpan(
                    style: figures.copyWith(fontSize: 44, letterSpacing: -1.6),
                    children: [
                      TextSpan(text: value),
                      if (unit != null)
                        TextSpan(
                            text: ' $unit',
                            style: figures.copyWith(
                                fontSize: 17, letterSpacing: 0)),
                    ])))),
      SizedBox(
          width: double.infinity,
          height: compact ? 48 : 60,
          child: Stack(alignment: Alignment.topCenter, children: [
            for (int i = math.max(0, position.floor() - radius);
                i <= math.min(count - 1, position.ceil() + radius);
                i++)
              _mark(i, stride, width),
            const IgnorePointer(
                child: SizedBox(
                    width: 2.5,
                    height: 17,
                    child: ColoredBox(color: Color(0xffff493c)))),
          ])),
    ]);
  }
}

class StepRuler extends StatefulWidget {
  const StepRuler(
      {super.key,
      required this.count,
      required this.index,
      required this.label,
      required this.onChanged,
      this.onTap,
      this.compact = false,
      this.thirds = false});
  final int count, index;
  final String Function(int) label;
  final ValueChanged<int> onChanged;
  final ValueChanged<int>? onTap;
  final bool compact, thirds;
  @override
  State<StepRuler> createState() => _StepRulerState();
}

class _StepRulerState extends State<StepRuler> {
  double offset = 0;

  @override
  void didUpdateWidget(StepRuler oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The temporary hyperfocal mark disappears as the user drags away.
    if (widget.count != oldWidget.count) {
      offset += widget.index - offset.round();
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
          gestureSettings: const DeviceGestureSettings(touchSlop: 3)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) => offset = widget.index.toDouble(),
        onHorizontalDragUpdate: (e) {
          final step = media.size.width * (widget.thirds ? .075 : .2);
          final next =
              (offset - e.delta.dx / step).clamp(0.0, widget.count - 1.0);
          if (next.round() != offset.round()) {
            HapticFeedback.selectionClick();
            widget.onChanged(next.round());
          }
          offset = next;
        },
        child: Ruler(
            count: widget.count,
            position: widget.index.toDouble(),
            label: widget.label,
            value: widget.compact ? null : widget.label(widget.index),
            unit: widget.thirds ? 'EV' : null,
            thirds: widget.thirds,
            onTap: widget.onTap ?? widget.onChanged),
      ),
    );
  }
}
