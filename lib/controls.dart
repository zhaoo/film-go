import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'meter.dart';

const accent = Color(0xffed3028);
const figures = TextStyle(
  color: Colors.white,
  fontWeight: FontWeight.w400,
  fontFeatures: [FontFeature.tabularFigures()],
  shadows: [Shadow(blurRadius: 7, color: Colors.black45)],
);

String reading(Control control, int index) =>
    control == Control.aperture ? 'ƒ/${apertures[index]}' : shutters[index];

class StopPicker extends StatefulWidget {
  const StopPicker(
      {super.key,
      required this.exposure,
      required this.control,
      required this.onChange,
      required this.onTap,
      required this.onDrag});
  final Exposure exposure;
  final Control control;
  final ValueChanged<int> onChange;
  final VoidCallback onTap;
  final ValueChanged<bool> onDrag;

  @override
  State<StopPicker> createState() => _StopPickerState();
}

class _StopPickerState extends State<StopPicker> {
  double? _position;
  int get index => widget.exposure.index(widget.control);
  int get low => widget.exposure.first(widget.control);
  int get high => widget.exposure.last(widget.control);

  void _move(double delta) {
    final value = ((_position ?? index.toDouble()) + delta)
        .clamp(low.toDouble(), high.toDouble());
    setState(() => _position = value);
    if (value.round() != index) {
      HapticFeedback.selectionClick();
      widget.onChange(value.round());
    }
  }

  void _end() {
    setState(() => _position = null);
    widget.onDrag(false);
  }

  Widget _number(int item) {
    final d = item - (_position ?? index.toDouble());
    final weight = d.abs().clamp(0.0, 1.0);
    final text = reading(widget.control, item);
    final size = text.length > 6
        ? 35.0
        : text.length > 5
            ? 41.0
            : 50.0;
    return Transform.translate(
      offset: Offset(0, 46 * d),
      child: Opacity(
        opacity: 1 - weight * .43,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              style: figures.copyWith(
                fontSize: size - (size - 19) * weight,
                letterSpacing: -1.6 + weight,
              )),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.control == Control.aperture ? '光圈' : '快门';
    final active = _position != null;
    return Semantics(
      label: label,
      value: reading(widget.control, index),
      increasedValue: index == high ? null : reading(widget.control, index + 1),
      decreasedValue: index == low ? null : reading(widget.control, index - 1),
      onIncrease: index == high ? null : () => widget.onChange(index + 1),
      onDecrease: index == low ? null : () => widget.onChange(index - 1),
      onTap: widget.onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onVerticalDragStart: (_) {
          widget.onDrag(true);
          setState(() => _position = index.toDouble());
        },
        onVerticalDragUpdate: (e) => _move(-e.delta.dy / 48),
        onVerticalDragEnd: (_) => _end(),
        onVerticalDragCancel: _end,
        child: ClipRect(
          child: Stack(
              alignment: Alignment.center,
              fit: StackFit.expand,
              children: [
                for (int i = index - 1; i <= index + 1; i++)
                  if (i == index || (active && i >= low && i <= high))
                    Center(child: _number(i)),
                if (active)
                  const Align(
                      alignment: Alignment.centerLeft,
                      child:
                          CircleAvatar(radius: 2.5, backgroundColor: accent)),
              ]),
        ),
      ),
    );
  }
}

enum OverlayMode { menu, iso, aperture, shutter, pairs, calibration }

class ValuePicker extends StatefulWidget {
  const ValuePicker(
      {super.key,
      required this.mode,
      required this.exposure,
      required this.rawEv,
      required this.onSelect});
  final OverlayMode mode;
  final Exposure exposure;
  final double? rawEv;
  final ValueChanged<int> onSelect;

  @override
  State<ValuePicker> createState() => _ValuePickerState();
}

class _ValuePickerState extends State<ValuePicker> {
  OverlayMode get mode => widget.mode;
  bool get pairs => mode == OverlayMode.pairs;
  bool get iso => mode == OverlayMode.iso;
  bool get calibrating => mode == OverlayMode.calibration;
  Control get control =>
      mode == OverlayMode.shutter ? Control.shutter : Control.aperture;
  int get start => switch (mode) {
        OverlayMode.iso => 0,
        OverlayMode.calibration => -9,
        _ => widget.exposure.first(control),
      };
  int get end => switch (mode) {
        OverlayMode.iso => filmSpeeds.length - 1,
        OverlayMode.calibration => 9,
        _ => widget.exposure.last(control),
      };
  int get current => switch (mode) {
        OverlayMode.iso => filmSpeeds.indexOf(widget.exposure.iso),
        OverlayMode.calibration => widget.exposure.calibration,
        _ => widget.exposure.index(control),
      };
  late final PageController controller = PageController(
      viewportFraction: switch (mode) {
        OverlayMode.pairs => .20,
        OverlayMode.shutter || OverlayMode.calibration => .24,
        _ => .21,
      },
      initialPage: current - start);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  double get position =>
      controller.hasClients && controller.position.hasContentDimensions
          ? controller.page!
          : controller.initialPage.toDouble();

  Widget _value(int i) {
    final distance = (i - position).abs();
    final emphasis = (1.0 - distance).clamp(0.0, 1.0);
    final n = i + start;
    Widget number(String text, double size) {
      return FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              style: figures.copyWith(
                  fontSize: 20 + (size - 20) * emphasis,
                  letterSpacing: -.6 - emphasis)));
    }

    final Widget child;
    if (pairs) {
      child = Row(children: [
        Expanded(
            child: Center(child: number(reading(Control.aperture, n), 39))),
        SizedBox(
            width: 32,
            child: emphasis > .5
                ? const Icon(Icons.swap_horiz,
                    color: Color(0xffff5046), size: 21)
                : null),
        Expanded(
            child: Center(
                child: number(
                    reading(Control.shutter, widget.exposure.total - n), 39))),
      ]);
    } else {
      final text = switch (mode) {
        OverlayMode.iso => filmSpeeds[n].toString(),
        OverlayMode.calibration =>
          '${n > 0 ? '+' : ''}${(n / 3).toStringAsFixed(1)}',
        _ => reading(control, n),
      };
      child = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Center(
              child: number(text, mode == OverlayMode.shutter ? 36 : 48)));
    }
    return Opacity(
        opacity: (1.0 - distance * .33).clamp(0.0, 1.0), child: child);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
          child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelect(start + position.round()),
        child: DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [
              Colors.transparent,
              pairs ? Colors.black87 : Colors.black38
            ]))),
      )),
      Align(
        alignment: Alignment(0, pairs ? .88 : .69),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (calibrating)
            AnimatedBuilder(
                animation: controller,
                builder: (context, _) {
                  final ev = widget.rawEv;
                  final offset = (start + position.round()) / 3;
                  return Text(
                      ev == null
                          ? '测光校准'
                          : '校准后 EV100  ${(ev + offset).toStringAsFixed(1)}',
                      style: figures.copyWith(
                          fontSize: 15, fontWeight: FontWeight.w500));
                }),
          if (iso || mode == OverlayMode.shutter)
            Text(iso ? 'ISO' : '快门',
                style: const TextStyle(
                    letterSpacing: 1.5,
                    fontSize: 14,
                    fontWeight: FontWeight.w500)),
          SizedBox(
            height: pairs
                ? math.min(280, MediaQuery.sizeOf(context).height * .36)
                : 84,
            child: PageView.builder(
              key: ValueKey(mode),
              controller: controller,
              scrollDirection: pairs ? Axis.vertical : Axis.horizontal,
              itemCount: end - start + 1,
              onPageChanged: (_) => HapticFeedback.selectionClick(),
              itemBuilder: (context, i) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onSelect(i + start),
                child: AnimatedBuilder(
                    animation: controller, builder: (context, _) => _value(i)),
              ),
            ),
          ),
          if (calibrating)
            TextButton(
                onPressed: () => widget.onSelect(0),
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
                child: const Text('归零')),
        ]),
      ),
    ]);
  }
}

class ModeMenu extends StatelessWidget {
  const ModeMenu(
      {super.key,
      required this.pro,
      required this.select,
      required this.calibrate});
  final bool pro;
  final ValueChanged<bool> select;
  final VoidCallback calibrate;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
          child: GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: () => select(pro))),
      Positioned(
          left: 20,
          top: MediaQuery.paddingOf(context).top + 61,
          child: Material(
            color: const Color(0xf0202122),
            borderRadius: BorderRadius.circular(17),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
                width: 192,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final advanced in [false, true])
                    ListTile(
                      leading: Icon(
                          advanced ? Icons.scatter_plot_outlined : Icons.adjust,
                          size: 21),
                      title: Text(advanced ? '专业测光' : '快速测光',
                          style: const TextStyle(fontSize: 15)),
                      trailing: pro == advanced
                          ? const Icon(Icons.check, size: 20, color: accent)
                          : null,
                      onTap: () => select(advanced),
                    ),
                  ListTile(
                    leading: const Icon(Icons.tune, size: 21),
                    title: const Text('测光校准', style: TextStyle(fontSize: 15)),
                    onTap: calibrate,
                  ),
                ])),
          )),
    ]);
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w600))),
        IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close, size: 21)),
      ]);
}

enum SpotAction { midpoint, remove }

Future<Object?> selectZone(BuildContext context, Spot point, int number,
    double reference, double correctedEv) {
  final placed = (5 + point.ev - reference).round();
  return showModalBottomSheet<Object>(
    context: context,
    backgroundColor: const Color(0xff171717),
    builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SheetHeader('分区测光'),
                const SizedBox(height: 12),
                Text('测点 $number　${correctedEv.toStringAsFixed(1)} EV'),
                const SizedBox(height: 24),
                Row(children: [
                  for (int i = 0; i < zones.length; i++)
                    Expanded(
                        child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.pop(context, i),
                      child: Column(children: [
                        CircleAvatar(
                            radius: 2,
                            backgroundColor:
                                placed == i ? accent : Colors.transparent),
                        Container(
                            height: 24,
                            margin: const EdgeInsets.symmetric(
                                vertical: 7, horizontal: .5),
                            color: Color.fromRGBO(
                                20 + 23 * i, 20 + 23 * i, 20 + 23 * i, 1)),
                        FittedBox(
                            child: Text(zones[i],
                                style: TextStyle(
                                    fontSize: 13,
                                    color:
                                        placed == i ? accent : Colors.white))),
                      ]),
                    )),
                ]),
                const SizedBox(height: 16),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                          onPressed: () =>
                              Navigator.pop(context, SpotAction.midpoint),
                          icon: const Icon(Icons.restart_alt, size: 18),
                          label: const Text('明暗中点'),
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.white)),
                      TextButton(
                          onPressed: () =>
                              Navigator.pop(context, SpotAction.remove),
                          style: TextButton.styleFrom(foregroundColor: accent),
                          child: const Text('移除此点')),
                    ]),
              ]),
        )),
  );
}
