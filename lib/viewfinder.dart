import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'controls.dart';
import 'meter.dart';

const camera = MethodChannel('filmgo/meter');

enum _Capture { live, requested, frozen }

class Viewfinder extends StatefulWidget {
  const Viewfinder({super.key});

  @override
  State<Viewfinder> createState() => _ViewfinderState();
}

class _ViewfinderState extends State<Viewfinder> {
  final exposure = Exposure();
  final multi = ZoneMeter();
  MeterFrame? frame;
  String status = 'starting';
  OverlayMode? overlay;
  bool pro = false, scrolling = false;
  _Capture capture = _Capture.live;
  bool get pending => capture == _Capture.requested;
  bool get frozen => capture == _Capture.frozen;
  bool get picking => overlay != null && overlay != OverlayMode.menu;
  Offset? target, pendingPoint;
  double? smoothed;
  int clipped = 0;
  double horizontal = 0;
  Timer? message;
  String? hint;

  Size get size => MediaQuery.sizeOf(context);

  @override
  void initState() {
    super.initState();
    camera.setMethodCallHandler(_receive);
    camera.invokeMapMethod<String, int>('connect').then((settings) {
      if (mounted && settings != null) {
        setState(() {
          exposure.iso = settings['iso']!;
          exposure.calibration = settings['calibration']!;
          _calculate();
        });
      }
    });
  }

  @override
  void dispose() {
    message?.cancel();
    camera.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _receive(MethodCall call) async {
    if (call.method == 'status') {
      setState(() {
        frame = null;
        status = call.arguments as String;
        capture = _Capture.live;
        pendingPoint = null;
        multi.clear();
        smoothed = null;
        overlay = null;
        scrolling = false;
      });
      return;
    }
    if (call.method != 'frame') return;
    final next = MeterFrame(call.arguments as Map<Object?, Object?>);
    if ((next.jpeg != null) != pending || frozen) return;
    setState(() {
      frame = next;
      if (next.jpeg != null) {
        capture = _Capture.frozen;
        if (pendingPoint != null) _addPoint(pendingPoint!);
        pendingPoint = null;
      }
      if (!scrolling && (!picking || overlay == OverlayMode.calibration)) {
        _calculate(smooth: !frozen && smoothed != null);
      }
    });
  }

  void _calculate({bool smooth = false}) {
    if (frame == null) return;
    final center = frame!
        .sample(target ?? const Offset(.5, .45), size, wide: target == null);
    final usePoints = pro && multi.points.isNotEmpty;
    clipped = usePoints ? 0 : center.clipped;
    if (clipped != 0) {
      smoothed = null;
      return;
    }
    final ev = usePoints ? multi.ev : center.ev;
    if (!smooth || (ev - smoothed!).abs() > 1.5) {
      smoothed = ev;
    } else {
      smoothed = smoothed! * .68 + ev * .32;
    }
    exposure.meter(smoothed!, smooth: smooth);
  }

  void _freeze([Offset? point]) {
    capture = _Capture.requested;
    pendingPoint = point;
    camera.invokeMethod<void>('freeze');
  }

  void _live() {
    multi.clear();
    if (frozen || pending) {
      // Leave the still visible until the first live frame arrives.
      capture = _Capture.live;
      pendingPoint = null;
      camera.invokeMethod<void>('resume');
    }
    smoothed = null;
  }

  void _switch(bool advanced) {
    setState(() {
      overlay = null;
      if (pro == advanced) return;
      pro = advanced;
      target = null;
      _live();
      _calculate();
      _notify(pro ? '专业测光' : '快速测光');
    });
  }

  void _notify(String text) {
    hint = text;
    message?.cancel();
    message = Timer(const Duration(milliseconds: 1000), () {
      if (mounted) setState(() => hint = null);
    });
  }

  void _addPoint(Offset position) {
    final point = frame!.sample(position, size);
    if (point.clipped != 0) {
      _notify(point.clipped < 0 ? '测点过暗' : '测点过亮');
      return;
    }
    multi.points.add(point);
  }

  void _tap(TapUpDetails details) {
    if (pending || frame == null) return;
    final p = Offset(details.localPosition.dx / size.width,
        details.localPosition.dy / size.height);
    setState(() {
      if (pro) {
        if (frozen) {
          _addPoint(p);
        } else {
          _freeze(p);
        }
      } else if (!frozen) {
        final reset = target != null &&
            (details.localPosition -
                        Offset(
                            target!.dx * size.width, target!.dy * size.height))
                    .distance <
                24;
        target = reset ? null : p;
      }
      _calculate();
    });
  }

  void _hold() {
    if (pending) return;
    HapticFeedback.lightImpact();
    setState(() {
      if (frozen) {
        _live();
      } else {
        _freeze();
      }
    });
  }

  Future<void> _editPoint(Spot spot) async {
    final choice = await selectZone(context, spot,
        multi.points.indexOf(spot) + 1, multi.ev, exposure.corrected(spot.ev));
    if (!mounted || !multi.points.contains(spot)) return;
    setState(() {
      if (choice is int) multi.place(spot, choice);
      if (choice == SpotAction.midpoint) multi.anchor = null;
      if (choice == SpotAction.remove) multi.remove(spot);
      _calculate();
    });
  }

  void _selected(int value) {
    setState(() {
      if (overlay == OverlayMode.iso) {
        exposure.iso = filmSpeeds[value];
        camera.invokeMethod<void>('setIso', exposure.iso);
      } else if (overlay == OverlayMode.calibration) {
        exposure.calibration = value;
        camera.invokeMethod<void>('setCalibration', value);
      } else {
        exposure.choose(
            overlay == OverlayMode.shutter ? Control.shutter : Control.aperture,
            value);
      }
      overlay = null;
      _calculate();
    });
  }

  Widget _control(Control control) => Expanded(
          child: StopPicker(
        exposure: exposure,
        control: control,
        onTap: () => setState(() => overlay = control == Control.aperture
            ? OverlayMode.aperture
            : OverlayMode.shutter),
        onChange: (value) => setState(() => exposure.choose(control, value)),
        onDrag: (active) => scrolling = active,
      ));

  Widget _readout() {
    if (clipped != 0) return Center(child: Text(clipped < 0 ? '测点过暗' : '测点过亮'));
    if (!exposure.inRange) {
      return Center(child: Text(exposure.total < 0 ? '光线过暗' : '光线过亮'));
    }
    return Row(children: [
      _control(Control.aperture),
      IconButton(
        tooltip: '等效曝光',
        icon: const Icon(Icons.swap_horiz, size: 23, color: Colors.white70),
        onPressed: () => setState(() => overlay = OverlayMode.pairs),
      ),
      _control(Control.shutter),
    ]);
  }

  Widget _key() {
    return Semantics(
      label: pro
          ? (frozen ? '重新测光' : '定格画面')
          : frozen
              ? '继续测光'
              : '锁定读数',
      button: true,
      toggled: frozen,
      child: GestureDetector(
        key: const ValueKey('meter-button'),
        behavior: HitTestBehavior.opaque,
        onTap: _hold,
        child: Container(
          width: 72,
          height: 72,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2)),
          child: DecoratedBox(
            decoration: const BoxDecoration(
                shape: BoxShape.circle, color: Colors.white),
            child: Center(
                child: frozen
                    ? const SizedBox.square(
                        key: ValueKey('locked-dot'),
                        dimension: 10,
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                shape: BoxShape.circle, color: accent)),
                      )
                    : null),
          ),
        ),
      ),
    );
  }

  Widget _spot(Spot point) {
    final pos = point.position;
    final diff = point.ev - multi.ev;
    final sign = diff >= .05 ? '+' : '';
    final color = diff > 1.5 ? Colors.black : Colors.white;
    final right = pos.dx < .78;
    return Positioned(
      left: pos.dx * size.width - (right ? 22 : 78),
      top: pos.dy * size.height - 22,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _editPoint(point),
        child: SizedBox(
            width: 100,
            height: 44,
            child: Row(
              textDirection: right ? TextDirection.ltr : TextDirection.rtl,
              children: [
                SizedBox(
                    width: 44,
                    child: Center(
                        child: Container(
                      width: 19,
                      height: 19,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: point == multi.anchor ? accent : color,
                              width: 1.6),
                          boxShadow: const [
                            BoxShadow(color: Colors.black12, blurRadius: 3)
                          ]),
                      child: Center(
                          child: Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                  shape: BoxShape.circle, color: color))),
                    ))),
                Flexible(
                    child: FittedBox(
                        child: Text(
                            '$sign${diff.abs() < .05 ? '0.0' : diff.toStringAsFixed(1)}',
                            style: TextStyle(
                                color: color,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                shadows: [
                                  Shadow(
                                      color: color == Colors.white
                                          ? Colors.black87
                                          : Colors.white,
                                      blurRadius: 5),
                                ])))),
              ],
            )),
      ),
    );
  }

  Widget _header() {
    return Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 15, 0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                        button: true,
                        label: '切换测光模式',
                        child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                setState(() => overlay = OverlayMode.menu),
                            child: SizedBox(
                                height: 48,
                                child: Row(children: [
                                  Image.asset('logo.png',
                                      width: 33,
                                      height: 33,
                                      filterQuality: FilterQuality.high),
                                  const SizedBox(width: 5),
                                  const Text('FilmGo',
                                      style: TextStyle(
                                          fontSize: 23,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -1.2,
                                          color: Colors.black)),
                                ])))))),
            if (!picking)
              TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.black),
                  onPressed: () => setState(() => overlay = OverlayMode.iso),
                  child: Row(children: [
                    Text('ISO  ${exposure.iso}',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    const Icon(Icons.keyboard_arrow_down, size: 17),
                  ])),
          ],
        ));
  }

  Widget _view() {
    final f = frame!;
    final p = target ?? const Offset(.5, .45);
    return Stack(fit: StackFit.expand, children: [
      GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _tap,
          child: Stack(fit: StackFit.expand, children: [
            FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox.fromSize(
                    size: f.upright,
                    child: Stack(fit: StackFit.expand, children: [
                      Texture(textureId: f.texture),
                      if (f.jpeg != null)
                        RotatedBox(
                            quarterTurns: f.turns,
                            child: Image.memory(f.jpeg!, fit: BoxFit.fill)),
                    ]))),
            const DecoratedBox(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xbbffffff),
                Colors.transparent,
                Colors.transparent,
                Color(0x99000000)
              ],
              stops: [0, .19, .56, 1],
            ))),
          ])),
      if (!picking && !pro)
        Positioned(
            left: p.dx * size.width - 27,
            top: p.dy * size.height - 27,
            child: const IgnorePointer(
                child: CustomPaint(
                    size: Size.square(54), painter: _FocusPainter()))),
      if (!picking && pro)
        for (final point in multi.points) _spot(point),
      SafeArea(
          child: Column(children: [
        _header(),
        const Spacer(),
        if (!picking) ...[
          SizedBox(
              height: math.min(120, size.height * .155),
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: _readout())),
          SizedBox(
              height: math.min(115, size.height * .14),
              child: Center(child: _key())),
        ],
      ])),
      if (hint != null && overlay == null)
        IgnorePointer(
            child: Align(
                alignment: const Alignment(0, -.68),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(24)),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 17, vertical: 8),
                      child: Text(hint!)),
                ))),
    ]);
  }

  Widget _waiting() {
    if (status == 'starting' || status == 'paused') {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    final denied = status == 'settings' || status == 'denied';
    return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.camera_alt_outlined, size: 36),
      const SizedBox(height: 15),
      Text(denied
          ? '允许使用相机以测光'
          : status == 'metadata'
              ? '无法读取相机曝光参数'
              : '无法打开后置相机'),
      TextButton(
        onPressed: () {
          final settings = status == 'settings';
          setState(() => status = 'starting');
          camera.invokeMethod<void>(settings ? 'settings' : 'retry');
        },
        child: Text(status == 'settings'
            ? '打开设置'
            : denied
                ? '允许使用相机'
                : '重试'),
      ),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            frame == null ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
          body: PopScope(
        canPop: overlay == null,
        onPopInvokedWithResult: (popped, result) {
          if (!popped) setState(() => overlay = null);
        },
        child: Stack(fit: StackFit.expand, children: [
          if (frame == null)
            _waiting()
          else
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => horizontal = 0,
              onHorizontalDragUpdate: (d) => horizontal += d.delta.dx,
              onHorizontalDragEnd: (e) {
                if (horizontal.abs() >= 40 ||
                    e.velocity.pixelsPerSecond.dx.abs() > 450) {
                  _switch((horizontal == 0
                          ? e.velocity.pixelsPerSecond.dx
                          : horizontal) <
                      0);
                }
              },
              child: _view(),
            ),
          if (overlay == OverlayMode.menu)
            ModeMenu(
                pro: pro,
                select: _switch,
                calibrate: () =>
                    setState(() => overlay = OverlayMode.calibration)),
          if (picking)
            ValuePicker(
                mode: overlay!,
                exposure: exposure,
                rawEv: smoothed,
                onSelect: _selected),
        ]),
      )),
    );
  }
}

class _FocusPainter extends CustomPainter {
  const _FocusPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.drawCircle(Offset.zero, 1, paint);
    for (int i = 0; i < 4; i++) {
      canvas.drawPath(
          Path()
            ..moveTo(-26, -14)
            ..lineTo(-26, -24)
            ..quadraticBezierTo(-26, -26, -24, -26)
            ..lineTo(-14, -26),
          paint);
      canvas.rotate(math.pi / 2);
    }
  }

  @override
  bool shouldRepaint(_FocusPainter oldDelegate) => false;
}
