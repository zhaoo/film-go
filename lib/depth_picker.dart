import 'package:flutter/material.dart';

import 'controls.dart';
import 'meter.dart';
import 'optics.dart';
import 'ruler.dart';

enum _Field { format, lens, aperture, distance }

class DepthPicker extends StatefulWidget {
  const DepthPicker(
      {super.key,
      required this.optics,
      required this.exposure,
      required this.onChanged});
  final Optics optics;
  final Exposure exposure;
  final VoidCallback onChanged;
  @override
  State<DepthPicker> createState() => _DepthPickerState();
}

class _DepthPickerState extends State<DepthPicker> {
  static const lenses = [
    18,
    21,
    24,
    28,
    35,
    40,
    45,
    50,
    55,
    58,
    65,
    75,
    80,
    85,
    90,
    100,
    105,
    120,
    135,
    150,
    180,
    200,
    250,
    300
  ];
  static const distances = <double>[
    .3,
    .4,
    .5,
    .7,
    1,
    1.2,
    1.5,
    2,
    2.5,
    3,
    4,
    5,
    7,
    10,
    15,
    20,
    30,
    50,
    100,
    double.infinity
  ];
  _Field field = _Field.distance;
  Optics get optics => widget.optics;
  Exposure get exposure => widget.exposure;

  String _distance(double m, {bool precise = false}) {
    if (m.isInfinite) return '∞';
    final s = m.toStringAsFixed(m < 10
        ? 2
        : m < 100
            ? 1
            : 0);
    return precise
        ? s
        : double.parse(s).toString().replaceFirst(RegExp(r'\.0$'), '');
  }

  Widget _ruler(DepthOfField d) {
    Widget choices(int count, int index, String Function(int) label,
            ValueChanged<int> change) =>
        StepRuler(
            key: ValueKey(field),
            compact: true,
            count: count,
            index: index,
            label: label,
            onChanged: (i) {
              change(i);
              widget.onChanged();
            });
    switch (field) {
      case _Field.format:
        return choices(
            FilmFormat.values.length,
            optics.format.index,
            (i) => FilmFormat.values[i].label,
            (i) => optics.setFrame(FilmFormat.values[i]));
      case _Field.lens:
        return choices(lenses.length, lenses.indexOf(optics.lensMm),
            (i) => lenses[i].toString(), (i) {
          optics.lensMm = lenses[i];
          if (optics.distance * 1000 <= optics.lensMm) optics.distance = .4;
        });
      case _Field.aperture:
        const c = Control.aperture;
        final first = exposure.first(c);
        return choices(exposure.last(c) - first + 1, exposure.index(c) - first,
            (i) => apertures[i + first], (i) => exposure.choose(c, i + first));
      case _Field.distance:
        final marks = distances.where((v) => v * 1000 > optics.lensMm).toList();
        if (optics.useHyperfocal) {
          marks.removeWhere((m) => _distance(m) == _distance(d.focus));
          marks.add(d.focus);
          marks.sort();
        }
        return choices(
            marks.length, marks.indexOf(d.focus), (i) => _distance(marks[i]),
            (i) {
          optics.useHyperfocal = false;
          optics.distance = marks[i];
        });
    }
  }

  Widget _input(_Field kind, String title, String value) {
    final active = field == kind;
    return Expanded(
        child: Semantics(
            button: true,
            selected: active,
            child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => field = kind),
                child: Opacity(
                    opacity: active ? 1 : .58,
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(title,
                                          style: const TextStyle(
                                              fontSize: 13,
                                              color: Colors.white70)))),
                              const SizedBox(height: 4),
                              Flexible(
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(value,
                                          style: figures.copyWith(
                                              fontSize: 21,
                                              letterSpacing: -.45)))),
                            ]))))));
  }

  Widget _result(String title, String text, {bool right = false}) {
    return Column(
        crossAxisAlignment:
            right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 13,
                          color: right && optics.useHyperfocal
                              ? const Color(0xffff6556)
                              : Colors.white70)))),
          const SizedBox(height: 3),
          Flexible(
              flex: 2,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(text,
                      style:
                          figures.copyWith(fontSize: 29, letterSpacing: -1)))),
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = optics.depth(exposure.aperture);
    final near = _distance(d.near, precise: true);
    final range = d.far.isInfinite
        ? '$near m – ∞'
        : '$near – ${_distance(d.far, precise: true)} m';
    final focus = d.focus.isInfinite ? '∞' : '${_distance(d.focus)} m';
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
          height: 76,
          margin: const EdgeInsets.symmetric(horizontal: 24),
          decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.white24))),
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(flex: 2, child: _result('景深范围', range)),
            const SizedBox(width: 12),
            Expanded(
                child: Semantics(
                    button: true,
                    toggled: optics.useHyperfocal,
                    child: GestureDetector(
                        key: const ValueKey('hyperfocus'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() {
                              optics.useHyperfocal = !optics.useHyperfocal;
                              field = _Field.distance;
                            }),
                        child: _result('超焦距', '${_distance(d.hyperfocal)} m',
                            right: true)))),
          ])),
      SizedBox(
          height: 74,
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                _input(_Field.format, '画幅', optics.format.label),
                _input(_Field.lens, '镜头', '${optics.lensMm} mm'),
                _input(_Field.aperture, '光圈',
                    'ƒ/${d.aperture.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}'),
                _input(_Field.distance, '对焦距离', focus),
              ]))),
      _ruler(d),
    ]);
  }
}
