import 'dart:io';

import 'package:filmgo/controls.dart';
import 'package:filmgo/main.dart';
import 'package:filmgo/depth_picker.dart';
import 'package:filmgo/framing.dart';
import 'package:filmgo/meter.dart';
import 'package:filmgo/optics.dart';
import 'package:filmgo/ruler.dart';
import 'package:filmgo/exposure_strip.dart';
import 'package:filmgo/viewfinder.dart';
import 'package:filmgo/zoom.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final messenger =
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
final button = find.byKey(const ValueKey('meter-button'));
final dot = find.byKey(const ValueKey('locked-dot'));
final focal = find.byKey(const ValueKey('focal-length'));

Future<void> deliver(WidgetTester tester, String method, Object data) async {
  await messenger.handlePlatformMessage(
      camera.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, data)),
      (_) {});
  await tester.pump();
}

Future<void> frame(WidgetTester tester,
        {int code = 117, Uint8List? bytes, Uint8List? grid}) =>
    deliver(tester, 'frame', {
      'texture': 1,
      'turns': 1,
      'width': 1280,
      'height': 720,
      'gridWidth': 96,
      'luma': grid ?? Uint8List.fromList(List.filled(96 * 54, code)),
      'aperture': 2.0,
      // Luma 117 and this exposure together give EV100 13.
      'timeNs': 487898,
      'sensitivity': 100.0,
      if (bytes != null) 'jpeg': bytes,
    });

Future<List<MethodCall>> launch(WidgetTester tester,
    {Size size = const Size(400, 866),
    int iso = 200,
    int calibration = 0}) async {
  final calls = <MethodCall>[];
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  messenger.setMockMethodCallHandler(camera, (call) async {
    calls.add(call);
    return call.method == 'connect'
        ? {'iso': iso, 'calibration': calibration}
        : null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(camera, null);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(const FilmGo());
  await deliver(
      tester, 'lens', {'minZoom': .5, 'maxZoom': 8.0, 'baseMm': 24.0});
  return calls;
}

void expectCurrent(WidgetTester tester, String label) {
  final strip = find.byType(ExposureStrip);
  final text = find.descendant(of: strip, matching: find.text(label));
  expect(text, findsOneWidget);
  expect(tester.getCenter(text).dx, closeTo(tester.getCenter(strip).dx, .1));
}

// At Y=166 the linear light ratio to the neutral Y=117 sample is 1.24679 stops.
void expectShutterOffset(WidgetTester tester, String text, double stops) {
  final strip = find.byType(ExposureStrip);
  final w = tester.getSize(strip).width;
  expect(tester.getCenter(find.text(text)).dx,
      closeTo(w / 2 + w * 96 / 400 * stops, .1));
}

void main() {
  testWidgets('Drag either number to step through equivalent exposures',
      (tester) async {
    await launch(tester);
    await frame(tester);
    expectCurrent(tester, '1/250');
    await tester.drag(find.text('ƒ/8'), const Offset(0, -84));
    await tester.pumpAndSettle();
    expectCurrent(tester, 'ƒ/11');
    expectCurrent(tester, '1/125');
    await tester.drag(find.text('1/125'), const Offset(0, -84));
    await tester.pumpAndSettle();
    expectCurrent(tester, 'ƒ/8');
    expectCurrent(tester, '1/250');
  });

  testWidgets(
      'Aperture, exposure pairs, shutter and ISO selectors work on small screens',
      (tester) async {
    final calls = await launch(tester, size: const Size(360, 667));
    await frame(tester);
    await tester.tap(find.text('ƒ/8'));
    await tester.pumpAndSettle();
    final picker = find.byType(ValuePicker);
    expect(picker, findsOneWidget);
    expect(
        find.descendant(of: picker, matching: find.byType(Icon)), findsNothing);
    await tester.tap(find.text('ƒ/5.6'));
    await tester.pumpAndSettle();
    expectCurrent(tester, '1/500');
    expect(find.byIcon(Icons.swap_horiz), findsNothing);
    await tester.tap(find.text('1/250'));
    await tester.pumpAndSettle();
    expectCurrent(tester, 'ƒ/8');
    await tester.tap(find.text('1/250'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1/125'));
    await tester.pumpAndSettle();
    expectCurrent(tester, 'ƒ/11');
    await tester.tap(find.text('ISO  200'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('250'));
    await tester.pumpAndSettle();
    expect(find.text('ISO  250'), findsOneWidget);
    expect(calls.last.method, 'setIso');
    expect(calls.last.arguments, 250);
  });

  testWidgets('The two rows are always visible. A fractional drag never snaps',
      (tester) async {
    await launch(tester);
    await frame(tester);
    final strip = find.byType(ExposureStrip);
    expect(strip, findsOneWidget);
    expect(find.byIcon(Icons.swap_horiz), findsNothing);
    expect(find.text('ƒ/4'), findsOneWidget);
    expect(find.text('ƒ/16'), findsOneWidget);
    await tester.drag(strip, const Offset(168, 0));
    await tester.pumpAndSettle();
    await tester.drag(strip, const Offset(168, 0));
    await tester.pumpAndSettle();
    expectCurrent(tester, 'ƒ/2');
    final drag = await tester.startGesture(tester.getCenter(strip));
    await drag.moveBy(const Offset(38, 0));
    await tester.pump();
    final center = tester.getCenter(strip).dx;
    double x(String value) => tester.getCenter(find.text(value)).dx;
    final left = x('ƒ/1.4');
    final right = x('ƒ/2');
    expect(left, lessThan(center));
    expect(right, greaterThan(center));
    expect(x('1/8000'), closeTo(left, .1));
    expect(x('1/4000'), closeTo(right, .1));
    expect(find.text('ƒ/1.7'), findsNothing);
    expect(find.text('1/5500'), findsNothing);
    void staysBetweenStops() {
      expect(x('ƒ/1.4'), closeTo(left, .1));
      expect(x('ƒ/2'), closeTo(right, .1));
      expect(find.text('ƒ/1.7'), findsNothing);
    }

    final stop = tester.widget<ExposureStrip>(strip).exposure.aperture;
    expect(stop, closeTo(2 - 38 / 84, 1e-8));
    await drag.up();
    await tester.pumpAndSettle();
    await frame(tester);
    expect(tester.widget<ExposureStrip>(strip).exposure.aperture, stop);
    expect(find.text('专业测光'), findsNothing);
    staysBetweenStops();
    await tester.tap(button);
    await frame(tester, bytes: File('logo.png').readAsBytesSync());
    expect(dot, findsOneWidget);
    staysBetweenStops();
    await tester.tap(find.text('ISO  200'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('250'));
    await tester.pumpAndSettle();
    staysBetweenStops();
    expect(dot, findsOneWidget);
    await tester.tap(find.text('ƒ/1.4'));
    await tester.pumpAndSettle();
    expectCurrent(tester, 'ƒ/1.4');
  });

  testWidgets('The strip handles sideways motion independently of mode changes',
      (tester) async {
    await launch(tester);
    await frame(tester);
    await tester.dragFrom(const Offset(300, 310), const Offset(-180, 0));
    await tester.pump();
    expect(find.text('专业测光'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(const Offset(160, 220));
    await frame(tester, bytes: File('logo.png').readAsBytesSync());
    await tester.drag(find.byType(ExposureStrip), const Offset(42, 0));
    await tester.pumpAndSettle();
    expect(find.text('ƒ/6.7'), findsNothing);
    expect(tester.getCenter(find.text('ƒ/5.6')).dx, closeTo(152, .1));
    expect(tester.getCenter(find.text('ƒ/8')).dx, closeTo(248, .1));
    expect(find.text('0.0'), findsOneWidget);
    expect(dot, findsOneWidget);
    expect(find.text('快速测光'), findsNothing);
  });

  testWidgets(
      'Red dot appears only on receipt of the frozen frame and clears on resume',
      (tester) async {
    final calls = await launch(tester);
    await frame(tester);
    expect(dot, findsNothing);
    expect(
        find.descendant(of: button, matching: find.byType(Icon)), findsNothing);
    await tester.tap(button);
    await tester.pump();
    expect(calls.last.method, 'freeze');
    expect(dot, findsNothing);
    await frame(tester, bytes: File('logo.png').readAsBytesSync());
    expect(dot, findsOneWidget);
    expect(tester.getCenter(dot), tester.getCenter(button));
    await frame(tester, code: 200);
    expectCurrent(tester, '1/250');
    await tester.tap(button);
    await tester.pump();
    expect(calls.last.method, 'resume');
    expect(dot, findsNothing);
    expect(button, findsOneWidget);
    await frame(tester, code: 166);
    expectShutterOffset(tester, '1/500', .24679);
  });

  testWidgets(
      'Swipe left, sample two points in the same frame, place, remove, swipe right',
      (tester) async {
    final calls = await launch(tester, size: const Size(412, 915));
    await frame(tester);
    const a = Offset(80, 380);
    await tester.dragFrom(const Offset(320, 300), const Offset(-190, 0));
    await tester.pump();
    expect(find.text('专业测光'), findsOneWidget);
    await tester.tapAt(a);
    await tester.pump();
    expect(calls.last.method, 'freeze');
    expect(calls.last.arguments['x'], closeTo(380 / 915, .001));
    expect(calls.last.arguments['y'],
        closeTo(.5 + 126 / (915 * 720 / 1280), .001));
    final before = calls.length;
    await tester.tap(focal);
    await tester.pump();
    expect(find.byType(ZoomPicker), findsNothing);
    final split = Uint8List.fromList(List.filled(96 * 54, 117))
      ..fillRange(0, 96 * 27, 166);
    await frame(tester, bytes: File('logo.png').readAsBytesSync(), grid: split);
    await tester.tapAt(const Offset(300, 220));
    await tester.pump();
    expect(calls, hasLength(before));
    expect(find.text('-0.6'), findsOneWidget);
    expect(find.text('+0.6'), findsOneWidget);
    expectShutterOffset(tester, '1/500', .623395 - 1);
    expect(dot, findsOneWidget);
    await tester.tapAt(a);
    await tester.pumpAndSettle();
    await tester.tap(find.text('III'));
    await tester.pumpAndSettle();
    expect(find.text('-2.0'), findsOneWidget);
    expectCurrent(tester, '1/1000');
    await tester.tapAt(a);
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除此点'));
    await tester.pumpAndSettle();
    expect(find.text('0.0'), findsOneWidget);
    expectShutterOffset(tester, '1/500', .24679);
    await tester.dragFrom(a, const Offset(160, 0));
    await tester.pump();
    expect(calls.last.method, 'resume');
    await frame(tester);
    expect(dot, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('FilmGo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('专业测光'));
    await tester.pumpAndSettle();
    expect(find.byType(ModeMenu), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Swiping the aperture row selects a stop without switching modes',
      (tester) async {
    await launch(tester);
    await frame(tester);
    await tester.tap(find.text('ƒ/8'));
    await tester.pumpAndSettle();
    await tester.timedDrag(find.byType(PageView), const Offset(-95, 0),
        const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(198, 300));
    await tester.pumpAndSettle();
    expectCurrent(tester, 'ƒ/11');
    expectCurrent(tester, '1/125');
    expect(find.text('专业测光'), findsNothing);
  });
  testWidgets(
      'ISO and calibration restore, adjust and reset through the logo menu',
      (tester) async {
    final calls = await launch(tester, iso: 100, calibration: 3);
    await frame(tester);
    expect(find.text('ISO  100'), findsOneWidget);
    expectCurrent(tester, '1/250');
    expect(find.text('测光校准'), findsNothing);

    Future<void> openCalibration() async {
      await tester.tap(find.text('FilmGo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('测光校准'));
      await tester.pumpAndSettle();
    }

    await openCalibration();
    expect(find.text('校准后 EV100  14.0'), findsOneWidget);
    await tester.tap(find.text('+0.7'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'setCalibration');
    expect(calls.last.arguments, 2);
    await openCalibration();
    expect(find.text('校准后 EV100  13.7'), findsOneWidget);
    await tester.tap(find.text('归零'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, 0);
    expectCurrent(tester, '1/125');
  });

  testWidgets('Point metering and AF share a cropped, rotated stream position',
      (tester) async {
    final calls = await launch(tester);
    final grid = Uint8List.fromList(List.filled(96 * 54, 117))
      ..fillRange(0, 96 * 14, 166);
    await frame(tester, grid: grid);
    expectCurrent(tester, '1/250');
    const spot = Offset(355, 300);
    await tester.tapAt(spot);
    await tester.pump();
    expectShutterOffset(tester, '1/500', .24679);
    expect(calls.last.method, 'focus');
    expect(calls.last.arguments['x'], closeTo(300 / 866, .001));
    expect(calls.last.arguments['y'],
        closeTo(.5 - 155 / (866 * 720 / 1280), .001));
    await tester.tapAt(spot);
    await tester.pump();
    expectCurrent(tester, '1/250');
    expect(calls.last.method, 'focus');
    expect(calls.last.arguments, isNull);
  });

  testWidgets('Live zoom is continuous and never swipes the metering mode',
      (tester) async {
    final calls = await launch(tester);
    await frame(tester);
    expect(find.text('24 mm'), findsOneWidget);
    expect(find.text('ISO  200'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
    await tester.tap(focal);
    await tester.pump();
    final picker = find.byType(ZoomPicker);
    expect(picker, findsOneWidget);
    expect(find.byType(ExposureStrip), findsNothing);
    await tester.drag(picker, const Offset(-8, 0));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, closeTo(24.4 / 24, 1e-6));
    await tester.drag(picker, const Offset(-32, 0));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'zoom');
    expect(calls.last.arguments, closeTo(26 / 24, 1e-6));
    await tester.tap(find.text('35'));
    await tester.pump();
    expect(calls.last.arguments, closeTo(35 / 24, 1e-6));
    await tester.tapAt(const Offset(250, 280));
    await tester.pump();
    expect(find.text('35 mm'), findsOneWidget);
    expect(find.text('专业测光'), findsNothing);
    expect(calls.last.method, 'zoom');
    await tester.tapAt(const Offset(100, 300));
    await tester.pump();
    expect(calls.last.method, 'focus');
    expect(calls.last.arguments['x'], closeTo(300 / 866, .001));
    expect(calls.last.arguments['y'],
        closeTo(.5 + 100 / (866 * 720 / 1280), .001));
    await tester.drag(focal, const Offset(-123, 0));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'zoom');
    expect(calls.last.arguments, greaterThan(35 / 24));
    expect(find.text('专业测光'), findsNothing);
    await tester.tapAt(const Offset(100, 300));
    expect(calls.last.method, 'focus');
    expect(calls.last.arguments, isNotNull);
    await tester.tap(button);
    await frame(tester, bytes: File('logo.png').readAsBytesSync());
    final count = calls.length;
    await tester.tap(focal);
    await tester.pump();
    expect(find.byType(FramingPicker), findsOneWidget);
    await tester.tapAt(const Offset(280, 300));
    await tester.pump();
    expect(calls, hasLength(count));
    expect(find.byType(ZoomPicker), findsNothing);
    expect(dot, findsOneWidget);
  });

  testWidgets(
      'Zoom follows hardware limits and falls back to ratios on small screens',
      (tester) async {
    final calls = await launch(tester, size: const Size(320, 600), iso: 6400);
    await deliver(tester, 'lens', {'minZoom': .6, 'maxZoom': 3.0});
    await frame(tester);
    expect(find.text('1.0×'), findsOneWidget);
    await tester.tap(focal);
    await tester.pump();
    final picker = find.byType(ZoomPicker);
    await tester.drag(picker, const Offset(800, 0));
    await tester.pump();
    expect(calls.last.arguments, .6);
    await tester.drag(picker, const Offset(-800, 0));
    await tester.pump();
    expect(calls.last.arguments, 3);
    await tester.tapAt(const Offset(160, 180));
    await tester.pump();
    expect(find.text('3.0×'), findsOneWidget);
    expect(find.text('ISO  6400'), findsOneWidget);
    await deliver(tester, 'status', 'paused');
    await deliver(
        tester, 'lens', {'minZoom': 1.0, 'maxZoom': 1.0, 'baseMm': 26.3});
    await frame(tester);
    expect(find.text('26 mm'), findsOneWidget);
    await tester.tap(focal);
    await tester.pump();
    expect(find.byType(ZoomPicker), findsNothing);
  });

  testWidgets(
      'ISO and compensation move only the unpinned row, even on a still',
      (tester) async {
    final calls = await launch(tester, iso: 160);
    await frame(tester);
    expectCurrent(tester, 'ƒ/8');
    expectShutterOffset(tester, '1/250', -log2(1.25));
    await tester.tap(button);
    await frame(tester, bytes: File('logo.png').readAsBytesSync());
    await tester.tap(find.text('ISO  160'));
    await tester.pump();
    await tester.tap(find.text('250'));
    await tester.pump();
    expectShutterOffset(tester, '1/250', log2(1.25));
    expect(calls.last.method, 'setIso');
    await tester.tap(find.text('ISO  250'));
    await tester.pump();
    await tester.tap(find.text('曝光补偿'));
    await tester.pump();
    await tester.drag(find.byType(StepRuler), const Offset(-60, 0));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(140, 280));
    await tester.pump();
    expect(find.text('+⅔'), findsOneWidget);
    expectCurrent(tester, 'ƒ/8');
    expectShutterOffset(tester, '1/250', log2(1.25) - 2 / 3);
    expect(dot, findsOneWidget);
    expect(calls.last.method, 'setIso');
    await tester.tap(find.text('1/250'));
    await tester.pump();
    expectCurrent(tester, '1/250');
    expect(tester.getCenter(find.text('ƒ/8')).dx, greaterThan(200));
  });

  testWidgets('Frame, grid and monochrome affect only the preview',
      (tester) async {
    final calls = await launch(tester, size: const Size(320, 568));
    await frame(tester);
    final guide = find.byType(GuidedPreview);
    GuidePainter painter() => tester
        .widget<CustomPaint>(find.descendant(
            of: guide,
            matching: find.byWidgetPredicate((w) =>
                w is CustomPaint && w.foregroundPainter is GuidePainter)))
        .foregroundPainter! as GuidePainter;
    await tester.tap(focal);
    await tester.pump();
    await tester.tap(find.text('取景'));
    await tester.pump();
    for (final f in FilmFormat.values) {
      await tester.tap(find.text(f.label));
      await tester.pump();
      final rect = painter().frame!;
      expect(rect.width / rect.height, closeTo(f.ratio, .0001));
    }
    await tester.tap(find.text('横幅'));
    await tester.pump();
    expect(painter().frame!.height, greaterThan(painter().frame!.width));
    for (final g in GridStyle.values) {
      await tester.tap(find.text(g.label));
      await tester.pump();
      expect(painter().grid, g);
    }
    await tester.tap(find.text('6×6'));
    await tester.tap(find.text('黑白'));
    await tester.pump();
    await tester.tapAt(const Offset(120, 190));
    await tester.pump();
    expect(find.descendant(of: guide, matching: find.byType(ColorFiltered)),
        findsOneWidget);
    expect(painter().frame!.width, painter().frame!.height);
    expectCurrent(tester, '1/250');
    expect(calls.last.method, 'connect');
    await tester.tap(button);
    await frame(tester, bytes: File('logo.png').readAsBytesSync());
    expect(dot, findsOneWidget);
    expect(find.descendant(of: guide, matching: find.byType(ColorFiltered)),
        findsOneWidget);
    expect(painter().grid, GridStyle.diagonals);
  });

  testWidgets(
      'Depth uses the film lens, follows aperture and can focus at infinity',
      (tester) async {
    final calls = await launch(tester, size: const Size(360, 640));
    await frame(tester);
    Future<void> tap(String value) async {
      await tester.tap(find.text(value).first);
      await tester.pump();
    }

    await tester.tap(focal);
    await tester.pump();
    await tap('景深');
    expect(find.text('1.90 – 7.16 m'), findsOneWidget);
    await tap('超焦距');
    expect(find.text('2.57 m – ∞'), findsOneWidget);
    await tap('超焦距');
    expect(find.text('1.90 – 7.16 m'), findsOneWidget);
    await tap('镜头');
    await tester.drag(find.byType(StepRuler), const Offset(-72, 0));
    await tester.pumpAndSettle();
    await tap('50');
    expect(find.text('50 mm'), findsOneWidget);
    await tap('画幅');
    await tap('645');
    await tap('光圈');
    await tap('11');
    await tap('对焦距离');
    await tester.drag(find.byType(StepRuler), const Offset(-1200, 0));
    await tester.pumpAndSettle();
    expect(find.text('∞'), findsWidgets);
    final optics = tester.widget<DepthPicker>(find.byType(DepthPicker)).optics;
    expect(optics.lensMm, 50);
    expect(optics.distance, double.infinity);
    expect(optics.format, FilmFormat.six45);
    await tester.tapAt(const Offset(180, 170));
    await tester.pump();
    expectCurrent(tester, 'ƒ/11');
    expect(find.text('24 mm'), findsOneWidget);
    expect(calls.last.method, 'connect');
  });

  testWidgets('Leaving hyperfocal during a drag keeps adjacent distance marks',
      (tester) async {
    await launch(tester, size: const Size(360, 640));
    await frame(tester);
    await tester.tap(focal);
    await tester.pump();
    await tester.tap(find.text('景深'));
    await tester.pump();
    await tester.tap(find.text('超焦距'));
    await tester.pump();
    expect(find.text('5.14 m'), findsNWidgets(2));
    final drag =
        await tester.startGesture(tester.getCenter(find.byType(StepRuler)));
    await drag.moveBy(const Offset(-72, 0));
    await tester.pump();
    expect(find.text('7 m'), findsOneWidget);
    await drag.moveBy(const Offset(-72, 0));
    await tester.pump();
    expect(find.text('10 m'), findsOneWidget);
    await drag.up();
  });

  testWidgets('Clipped areas cannot change the valid multi-spot recommendation',
      (tester) async {
    await launch(tester);
    await frame(tester);
    await tester.dragFrom(const Offset(300, 300), const Offset(-200, 0));
    await tester.pump();
    await tester.tapAt(const Offset(120, 300));
    final grid = Uint8List.fromList(List.filled(96 * 54, 117))
      ..fillRange(0, 96 * 14, 235);
    await frame(tester, bytes: File('logo.png').readAsBytesSync(), grid: grid);
    await tester.tapAt(const Offset(355, 300));
    await tester.pump();
    expect(find.text('测点过亮'), findsOneWidget);
    expect(find.text('0.0'), findsOneWidget);
    expectCurrent(tester, '1/250');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('No fake numbers for missing permissions or clipped exposure',
      (tester) async {
    final calls = await launch(tester);
    await deliver(tester, 'status', 'denied');
    expect(find.byType(ExposureStrip), findsNothing);
    await tester.tap(find.text('允许使用相机'));
    expect(calls.last.method, 'retry');
    await frame(tester, code: 16);
    expect(find.text('测点过暗'), findsOneWidget);
    await frame(tester, code: 235);
    expect(find.text('测点过亮'), findsOneWidget);
    await frame(tester);
    expect(find.byType(ExposureStrip), findsOneWidget);
    await deliver(tester, 'status', 'paused');
    expect(find.byType(ExposureStrip), findsNothing);
  });
}
