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

enum OverlayMode {
  menu,
  iso,
  compensation,
  zoom,
  framing,
  depth,
  aperture,
  shutter,
  calibration
}

class ToolPanel extends StatelessWidget {
  const ToolPanel(
      {super.key,
      required this.mode,
      required this.tabs,
      required this.onTab,
      required this.close,
      required this.child});
  final OverlayMode mode;
  final Map<OverlayMode, String> tabs;
  final ValueChanged<OverlayMode> onTab;
  final VoidCallback close;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final deep = mode == OverlayMode.framing || mode == OverlayMode.depth;
    return Stack(fit: StackFit.expand, children: [
      GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: close,
          child: DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: deep
                ? const [
                    Colors.transparent,
                    Color(0x55050505),
                    Color(0xe0050505)
                  ]
                : const [
                    Colors.transparent,
                    Color(0x30050505),
                    Color(0xaa050505)
                  ],
            stops: deep ? const [.46, .59, .82] : const [.5, .67, .98],
          )))),
      SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              child,
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final tab in tabs.entries)
                  Semantics(
                    selected: tab.key == mode,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTab(tab.key),
                      child: SizedBox(
                          width: 86,
                          height: 48,
                          child: Stack(alignment: Alignment.center, children: [
                            Text(tab.value,
                                style: TextStyle(
                                    color: tab.key == mode
                                        ? Colors.white
                                        : Colors.white60,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500)),
                            if (tab.key == mode)
                              const Align(
                                  alignment: Alignment.bottomCenter,
                                  child: SizedBox(
                                      width: 14,
                                      height: 2,
                                      child: ColoredBox(color: accent))),
                          ])),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      ),
    ]);
  }
}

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
  bool get calibrating => mode == OverlayMode.calibration;
  Control get control =>
      mode == OverlayMode.shutter ? Control.shutter : Control.aperture;
  int get start => switch (mode) {
        OverlayMode.calibration => -9,
        _ => widget.exposure.first(control),
      };
  int get end => switch (mode) {
        OverlayMode.calibration => 9,
        _ => widget.exposure.last(control),
      };
  int get current => switch (mode) {
        OverlayMode.calibration => widget.exposure.calibration,
        _ => widget.exposure.index(control),
      };
  late final PageController controller = PageController(
      viewportFraction: switch (mode) {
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

    final text = switch (mode) {
      OverlayMode.calibration =>
        '${n > 0 ? '+' : ''}${(n / 3).toStringAsFixed(1)}',
      _ => reading(control, n),
    };
    final child = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child:
            Center(child: number(text, mode == OverlayMode.shutter ? 36 : 48)));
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
        child: const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black38]))),
      )),
      Align(
        alignment: const Alignment(0, .69),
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
          if (mode == OverlayMode.shutter)
            const Text('快门',
                style: TextStyle(
                    letterSpacing: 1.5,
                    fontSize: 14,
                    fontWeight: FontWeight.w500)),
          SizedBox(
            height: 84,
            child: PageView.builder(
              key: ValueKey(mode),
              controller: controller,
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
