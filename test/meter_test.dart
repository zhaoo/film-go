import 'dart:typed_data';
import 'dart:ui';
import 'package:filmgo/meter.dart';
import 'package:flutter_test/flutter_test.dart';

MeterFrame frame({int turns = 1, int code = 117}) => MeterFrame({
      'texture': 1,
      'width': 1280,
      'height': 720,
      'gridWidth': 96,
      'turns': turns,
      'luma': Uint8List.fromList(List.filled(96 * 54, code)),
      'aperture': 2.0,
      'timeNs': 488281,
      'sensitivity': 100.0,
    });

void main() {
  test('EV100 13, ISO 200: f/8 at 1/250. Choosing either control preserves EV',
      () {
    final e = Exposure()..meter(13);
    expect(apertures[e.index(Control.aperture)], '8');
    expect(shutters[e.index(Control.shutter)], '1/250');
    e.choose(Control.aperture, 7);
    expect(shutters[e.index(Control.shutter)], '1/125');
    e.choose(Control.shutter, 14);
    expect(apertures[e.index(Control.aperture)], '5.6');
    e.iso = 400;
    e.meter(13);
    expect(shutters[e.index(Control.shutter)], '1/500');
    expect(apertures[e.index(Control.aperture)], '8');
  });
  test(
      'Intermediate aperture positions survive metering, ISO changes and clipping',
      () {
    final e = Exposure()..meter(13);
    const between = 1.54;
    e.choose(Control.aperture, between);
    expect(e.aperture, between);
    expect(e.shutter + e.aperture, closeTo(19, 1e-10));
    e.meter(22);
    expect(e.aperture, greaterThan(between));
    e.iso = 100;
    e.meter(13);
    expect(e.aperture, closeTo(between, 1e-10));
    expect(e.shutter, closeTo(18 - between, 1e-10));
    e.choose(Control.shutter, 6.5);
    expect(e.shutter, 6.5);
    e.meter(12);
    expect(e.shutter, 6.5);
  });

  test('Every selectable pair is in the table and preserves the full-stop sum',
      () {
    final e = Exposure()..iso = 100;
    for (var ev = -6; ev <= 28; ev++) {
      e.meter(ev.toDouble());
      if (ev < -5 || ev > 27) {
        expect(e.inRange, isFalse);
        continue;
      }
      expect(e.inRange, isTrue);
      for (final c in Control.values) {
        for (var i = e.first(c) - 1; i <= e.last(c) + 1; i++) {
          e.choose(c, i);
          expect(e.aperture + e.shutter, ev + 5);
          expect(e.aperture, inInclusiveRange(0, apertures.length - 1));
          expect(e.shutter, inInclusiveRange(0, shutters.length - 1));
        }
      }
    }
  });
  test('Passing through extreme light keeps the manually selected stop', () {
    final e = Exposure()..meter(13);
    e.choose(Control.aperture, 8);
    e.meter(-4);
    expect(e.aperture, lessThan(8));
    e.meter(13);
    expect(e.aperture, 8);
    e.choose(Control.shutter, 10);
    e.meter(24);
    expect(e.shutter, greaterThan(10));
    e.meter(13);
    expect(e.shutter, 10);
  });
  test('Calibration is additive in EV100, independent of film ISO', () {
    final e = Exposure()
      ..calibration = 3
      ..meter(13);
    expect(e.corrected(13), 14);
    expect(shutters[e.index(Control.shutter)], '1/500');
    e.iso = 100;
    e.meter(13);
    expect(shutters[e.index(Control.shutter)], '1/250');
    e.calibration = -1;
    expect(e.corrected(13), closeTo(12.667, .001));
    e.meter(13);
    expect(shutters[e.index(Control.shutter)], '1/125');
  });
  test('ISO and exposure correction preserve fractional stops at f/8', () {
    final e = Exposure();
    for (final iso in [160, 200, 250]) {
      e.iso = iso;
      e.meter(13);
      expect(e.aperture, 6);
      expect(e.shutter, closeTo(13 + log2(iso / 200), 1e-10));
    }
    e.iso = 200;
    for (int bias = -9; bias <= 9; bias++) {
      e.compensation = bias;
      e.meter(13);
      expect(e.shutter, closeTo(13 - bias / 3, 1e-10));
      expect(e.corrected(13), 13);
    }
    e.compensation = 1;
    e.calibration = 1;
    e.meter(13);
    expect(e.shutter, closeTo(13, 1e-10));
  });
  test('Live changes and fractional limits retain priority without jumps', () {
    final e = Exposure()..meter(13.49);
    e.choose(Control.shutter, 13);
    e.meter(13.51);
    expect(e.aperture, closeTo(6.51, 1e-10));
    e.meter(-5.75);
    expect(e.shutter, .25);
    expect(e.aperture, 0);
    expect(e.last(Control.shutter), 0);
    e.meter(25.75);
    expect(e.aperture, 12);
    expect(e.shutter, 19.75);
    expect(e.first(Control.shutter), 20);
    expect(e.index(Control.shutter), 20);
    e.meter(13.47);
    expect(e.shutter, 13);
    expect(e.aperture, closeTo(6.47, 1e-10));
    // The upper aperture mark must remain in bounds at fractional EVs.
    e.iso = 100;
    e.meter(10.999999999999995);
    e.choose(Control.shutter, 0);
    expect(e.aperture, 12);
  });
  test('Shadow on III adds one stop without changing the spread', () {
    final m = ZoneMeter();
    const shadow = Spot(Offset(.1, .1), 10);
    m.points.addAll([
      shadow,
      const Spot(Offset(.4, .3), 13),
      const Spot(Offset(.8, .6), 16)
    ]);
    expect(m.ev, 13);
    m.place(shadow, 3);
    expect(m.ev, 12);
    expect(m.points.map((p) => p.ev - m.ev), [-2, 1, 4]);
    final exposure = Exposure()..meter(m.ev);
    expect(shutters[exposure.index(Control.shutter)], '1/125');
    m.remove(shadow);
    expect(m.anchor, isNull);
    expect(m.ev, 14.5);
  });
  test('Full-screen portrait crop is inverted for all four sensor rotations',
      () {
    const view = Size(360, 800);
    for (final (turns, p) in [
      (0, const Offset(.3734375, 0)),
      (1, const Offset(0, .9)),
      (2, const Offset(.6265625, 1)),
      (3, const Offset(1, .1))
    ]) {
      final f = frame(turns: turns);
      expect(
          (f.sensorPosition(Offset.zero, view) - p).distance, lessThan(1e-6));
      expect(
          f.sensorPosition(const Offset(.5, .5), view), const Offset(.5, .5));
    }
  });
  test(
      'Middle grey matches metadata, brighter samples increase EV, clipping is marked',
      () {
    const view = Size(360, 800);
    const center = Offset(.5, .5);
    final neutral = frame();
    expect(neutral.ev100, closeTo(13, .001));
    expect(neutral.sample(center, view).ev, closeTo(13, .02));
    expect(frame(code: 166).sample(center, view).ev, greaterThan(14));
    expect(frame(code: 16).sample(Offset.zero, view).clipped, -1);
    expect(frame(code: 235).sample(const Offset(1, 1), view).clipped, 1);
    final pattern = frame();
    for (int i = 0; i < 96 * 27; i++) {
      pattern.luma[i] = 200;
    }
    expect(pattern.sample(const Offset(.8, .5), view).ev,
        greaterThan(pattern.sample(const Offset(.2, .5), view).ev));
  });
}
