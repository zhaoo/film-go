import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'controls.dart';
import 'optics.dart';

class GuidedPreview extends StatelessWidget {
  const GuidedPreview(
      {super.key,
      required this.optics,
      required this.adjusting,
      required this.child});
  final Optics optics;
  final bool adjusting;
  final Widget child;

  static const monochrome = ColorFilter.matrix([
    .2126,
    .7152,
    .0722,
    0,
    0,
    .2126,
    .7152,
    .0722,
    0,
    0,
    .2126,
    .7152,
    .0722,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final bottom = size.height - pad.bottom - 300;
    final maxH =
        math.min(size.height * .52, math.max(100.0, bottom - pad.top - 64));
    final w = math.min(size.width * .9, maxH * optics.ratio);
    final h = w / optics.ratio;
    final y =
        math.min(size.height * .49, size.height * .70 - pad.bottom - h / 2);
    final frame = optics.frame == null
        ? null
        : Rect.fromCenter(
            center: Offset(size.width / 2, y), width: w, height: h);
    // The same translation applies to the image and guides, only while the
    // settings panel is intercepting taps. Metering always uses the full view.
    final dy =
        adjusting && frame != null ? math.min(0.0, bottom - frame.bottom) : 0.0;
    return Transform.translate(
      offset: Offset(0, dy),
      child: CustomPaint(
        foregroundPainter: GuidePainter(frame, optics.grid),
        child: optics.monochrome
            ? ColorFiltered(colorFilter: monochrome, child: child)
            : child,
      ),
    );
  }
}

class GuidePainter extends CustomPainter {
  const GuidePainter(this.frame, this.grid);
  final Rect? frame;
  final GridStyle grid;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final box = frame ?? full;
    final line = Paint()
      ..color = Colors.white70
      ..strokeWidth = .8
      ..style = PaintingStyle.stroke;
    if (frame != null) {
      canvas.drawPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(full)
            ..addRect(box),
          Paint()..color = Colors.black.withOpacity(.22));
      canvas.drawRect(
          box,
          line
            ..strokeWidth = 1.15
            ..color = Colors.white.withOpacity(.88));
      final corners = Path();
      for (final p in [
        box.topLeft,
        box.topRight,
        box.bottomLeft,
        box.bottomRight
      ]) {
        corners.moveTo(p.dx + (p.dx < box.center.dx ? 12 : -12), p.dy);
        corners.lineTo(p.dx, p.dy);
        corners.lineTo(p.dx, p.dy + (p.dy < box.center.dy ? 12 : -12));
      }
      canvas.drawPath(
          corners,
          line
            ..strokeWidth = 2
            ..color = Colors.white);
    }
    if (grid == GridStyle.off) return;
    final path = Path();
    void vertical(double x) {
      path.moveTo(x, box.top);
      path.lineTo(x, box.bottom);
    }

    void horizontal(double y) {
      path.moveTo(box.left, y);
      path.lineTo(box.right, y);
    }

    switch (grid) {
      case GridStyle.thirds:
        for (int i = 1; i <= 2; i++) {
          vertical(box.left + box.width * i / 3);
          horizontal(box.top + box.height * i / 3);
        }
      case GridStyle.squares:
        final step = box.shortestSide / 6;
        for (double x = box.center.dx; x < box.right - .1; x += step) {
          vertical(x);
          if (x > box.center.dx) vertical(2 * box.center.dx - x);
        }
        for (double y = box.center.dy; y < box.bottom - .1; y += step) {
          horizontal(y);
          if (y > box.center.dy) horizontal(2 * box.center.dy - y);
        }
      case GridStyle.diagonals:
        path.moveTo(box.left, box.top);
        path.lineTo(box.right, box.bottom);
        path.moveTo(box.left, box.bottom);
        path.lineTo(box.right, box.top);
      case GridStyle.off:
        return;
    }
    canvas.drawPath(
        path,
        line
          ..strokeWidth = 1.5
          ..color = Colors.black12);
    canvas.drawPath(
        path,
        line
          ..strokeWidth = .8
          ..color = Colors.white60);
  }

  @override
  bool shouldRepaint(GuidePainter oldDelegate) =>
      oldDelegate.frame != frame || oldDelegate.grid != grid;
}

class FramingPicker extends StatelessWidget {
  const FramingPicker(
      {super.key, required this.optics, required this.onChanged});
  final Optics optics;
  final VoidCallback onChanged;

  Widget _option(String label, bool active, VoidCallback select,
      {Widget? icon}) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          select();
          onChanged();
        },
        child: Opacity(
          opacity: active ? 1 : .56,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[
              SizedBox(
                  height: 8,
                  child: active
                      ? const Center(
                          child:
                              CircleAvatar(radius: 2, backgroundColor: accent))
                      : null),
              const SizedBox(height: 6),
              SizedBox(height: 22, child: Center(child: icon)),
              const SizedBox(height: 6)
            ],
            Flexible(
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label,
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: icon == null ? 14 : 13,
                                fontWeight: FontWeight.w500))))),
          ]),
        ),
      ),
    );
  }

  Widget _format(FilmFormat? f) {
    final ratio = f?.ratio ?? 1;
    final chosen = f == optics.frame;
    return Expanded(
        child: _option(f?.label ?? '全屏', chosen, () => optics.setFrame(f),
            icon: f == null
                ? const Icon(Icons.crop_free, size: 22, color: Colors.white)
                : Container(
                    width: math.min(30, 21 * ratio),
                    height: math.min(21, 30 / ratio),
                    decoration: BoxDecoration(
                        border: Border.all(
                            color: Colors.white, width: chosen ? 1.7 : 1.2)))));
  }

  Widget _row(String label, List<Widget> options) {
    return Container(
      height: 49,
      margin: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white12))),
      child: Row(children: [
        Expanded(
            child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(label,
                    style:
                        const TextStyle(fontSize: 14, color: Colors.white70)))),
        if (options.length < 4) const Spacer(),
        for (final item in options)
          Expanded(child: SizedBox.expand(child: item)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
          height: 74,
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                _format(null),
                for (final format in FilmFormat.values) _format(format),
              ]))),
      const SizedBox(height: 10),
      _row('网格', [
        for (final g in GridStyle.values)
          _option(g.label, optics.grid == g, () => optics.grid = g)
      ]),
      _row('取景', [
        if (optics.frame != null && optics.ratio != 1)
          _option(optics.ratio > 1 ? '横幅' : '竖幅', true,
              () => optics.rotated = !optics.rotated),
        _option('彩色', !optics.monochrome, () => optics.monochrome = false),
        _option('黑白', optics.monochrome, () => optics.monochrome = true),
      ]),
    ]);
  }
}
