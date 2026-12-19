import 'dart:io';

import 'package:filmgo/controls.dart';
import 'package:filmgo/main.dart';
import 'package:filmgo/viewfinder.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final messenger =
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
final button = find.byKey(const ValueKey('meter-button'));
final dot = find.byKey(const ValueKey('locked-dot'));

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
      'timeNs': 488281,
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
  await tester.pump();
  return calls;
}

void main() {
  testWidgets('Drag either number to step through equivalent exposures',
      (tester) async {
    await launch(tester);
    await frame(tester);
    expect(find.text('1/250'), findsOneWidget);
    await tester.drag(find.text('ƒ/8'), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(find.text('ƒ/11'), findsOneWidget);
    expect(find.text('1/125'), findsOneWidget);
    await tester.drag(find.text('1/125'), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(find.text('ƒ/8'), findsOneWidget);
    expect(find.text('1/250'), findsOneWidget);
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
    expect(find.text('1/500'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.swap_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1/250'));
    await tester.pumpAndSettle();
    expect(find.text('ƒ/8'), findsOneWidget);
    await tester.tap(find.text('1/250'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1/125'));
    await tester.pumpAndSettle();
    expect(find.text('ƒ/11'), findsOneWidget);
    await tester.tap(find.text('ISO  200'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('250'));
    await tester.pumpAndSettle();
    expect(find.text('ISO  250'), findsOneWidget);
    expect(calls.last.method, 'setIso');
    expect(calls.last.arguments, 250);
  });

  testWidgets(
      'A scroll snaps to a pair, Android back cancels, tapping the view accepts',
      (tester) async {
    await launch(tester);
    await frame(tester);
    for (final cancel in [true, false]) {
      await tester.tap(find.byIcon(Icons.swap_horiz));
      await tester.pumpAndSettle();
      await tester.timedDrag(find.byType(PageView), const Offset(0, -70),
          const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      if (cancel) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tapAt(const Offset(200, 320));
      }
      await tester.pumpAndSettle();
      expect(find.byType(ValuePicker), findsNothing);
      expect(find.text(cancel ? 'ƒ/8' : 'ƒ/11'), findsOneWidget);
      expect(find.text(cancel ? '1/250' : '1/125'), findsOneWidget);
    }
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
    expect(find.text('1/250'), findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(calls.last.method, 'resume');
    expect(dot, findsNothing);
    expect(button, findsOneWidget);
    await frame(tester, code: 166);
    expect(find.text('1/500'), findsOneWidget);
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
    final split = Uint8List.fromList(List.filled(96 * 54, 117))
      ..fillRange(0, 96 * 27, 166);
    await frame(tester, bytes: File('logo.png').readAsBytesSync(), grid: split);
    await tester.tapAt(const Offset(300, 220));
    await tester.pump();
    expect(find.text('-0.6'), findsOneWidget);
    expect(find.text('+0.6'), findsOneWidget);
    expect(find.text('1/500'), findsOneWidget);
    expect(dot, findsOneWidget);
    await tester.tapAt(a);
    await tester.pumpAndSettle();
    await tester.tap(find.text('III'));
    await tester.pumpAndSettle();
    expect(find.text('-2.0'), findsOneWidget);
    expect(find.text('1/1000'), findsOneWidget);
    await tester.tapAt(a);
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除此点'));
    await tester.pumpAndSettle();
    expect(find.text('0.0'), findsOneWidget);
    expect(find.text('1/500'), findsOneWidget);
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
    expect(find.text('ƒ/11'), findsOneWidget);
    expect(find.text('1/125'), findsOneWidget);
    expect(find.text('专业测光'), findsNothing);
  });
  testWidgets(
      'ISO and calibration restore, adjust and reset through the logo menu',
      (tester) async {
    final calls = await launch(tester, iso: 100, calibration: 3);
    await frame(tester);
    expect(find.text('ISO  100'), findsOneWidget);
    expect(find.text('1/250'), findsOneWidget);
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
    expect(find.text('1/125'), findsOneWidget);
  });

  testWidgets('Tap a bright spot twice to switch back to the central area',
      (tester) async {
    await launch(tester);
    final grid = Uint8List.fromList(List.filled(96 * 54, 117))
      ..fillRange(0, 96 * 14, 166);
    await frame(tester, grid: grid);
    expect(find.text('1/250'), findsOneWidget);
    const spot = Offset(355, 300);
    await tester.tapAt(spot);
    await tester.pump();
    expect(find.text('1/500'), findsOneWidget);
    await tester.tapAt(spot);
    await tester.pump();
    expect(find.text('1/250'), findsOneWidget);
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
    expect(find.text('1/250'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('No fake numbers for missing permissions or clipped exposure',
      (tester) async {
    final calls = await launch(tester);
    await deliver(tester, 'status', 'denied');
    expect(find.byType(StopPicker), findsNothing);
    await tester.tap(find.text('允许使用相机'));
    expect(calls.last.method, 'retry');
    await frame(tester, code: 16);
    expect(find.text('测点过暗'), findsOneWidget);
    await frame(tester, code: 235);
    expect(find.text('测点过亮'), findsOneWidget);
    await frame(tester);
    expect(find.byType(StopPicker), findsNWidgets(2));
    await deliver(tester, 'status', 'paused');
    expect(find.byType(StopPicker), findsNothing);
  });
}
