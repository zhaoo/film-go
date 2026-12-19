import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'ruler.dart';

/// A continuous slider with familiar lens markings. Only the labels are rounded.
class ZoomRange {
  ZoomRange(Map<Object?, Object?> data)
      : baseMm = data['baseMm'] as double?,
        min = data['minZoom'] as double,
        max = data['maxZoom'] as double;

  final double? baseMm;
  final double min, max;
  bool get adjustable => max > min;

  String label(double zoom, {bool unit = true}) {
    if (baseMm == null) return '${zoom.toStringAsFixed(1)}×';
    final mm = (baseMm! * zoom).round();
    return unit ? '$mm mm' : '$mm';
  }

  late final marks = _markings();

  List<double> _markings() {
    const focalLengths = [
      12,
      14,
      18,
      21,
      24,
      28,
      35,
      50,
      70,
      85,
      105,
      135,
      200,
      300,
      400,
      600,
      800
    ];
    const ratios = <double>[.5, 1.5, 2, 3, 5, 8, 10, 15, 20, 30, 50];
    final presets =
        baseMm == null ? ratios : focalLengths.map((mm) => mm / baseMm!);
    // Give the real end stops and 1× priority over near-duplicate printed marks.
    return <double>[
      min,
      for (final z in presets)
        if (z > min * 1.06 && z < max / 1.06 && (z - 1).abs() > .06) z,
      if (min < 1 && max > 1) 1,
      max,
    ]..sort();
  }

  double position(double zoom) {
    final i = marks.lastIndexWhere((z) => z <= zoom);
    if (i == marks.length - 1) return i.toDouble();
    return i + (zoom - marks[i]) / (marks[i + 1] - marks[i]);
  }

  double at(double position) {
    final p = position.clamp(0.0, marks.length - 1.0);
    return marks[p.floor()] + (marks[p.ceil()] - marks[p.floor()]) * (p % 1);
  }

  double drag(double zoom, double dx, double width) =>
      at(position(zoom) - dx / (width * .2));
}

Widget zoomGesture(BuildContext context,
    {Key? key,
    required Widget child,
    required VoidCallback? onTap,
    required ValueChanged<double>? onDrag}) {
  return MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 3)),
    child: GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragUpdate: onDrag == null ? null : (e) => onDrag(e.delta.dx),
      onTap: onTap,
      child: child,
    ),
  );
}

class ZoomPicker extends StatelessWidget {
  const ZoomPicker(
      {super.key,
      required this.lens,
      required this.zoom,
      required this.onChanged,
      required this.onDrag,
      required this.onClose});
  final ZoomRange lens;
  final double zoom;
  final ValueChanged<double> onChanged, onDrag;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => zoomGesture(context,
      onTap: onClose,
      onDrag: onDrag,
      child: Ruler(
        count: lens.marks.length,
        position: lens.position(zoom),
        label: (i) => lens.label(lens.marks[i], unit: false),
        onTap: (i) => onChanged(lens.marks[i]),
        value: lens.label(zoom, unit: false),
        unit: lens.baseMm == null ? null : 'mm',
      ));
}
