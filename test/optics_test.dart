import 'package:filmgo/optics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('35 mm, f/8 at three metres and at the hyperfocal distance', () {
    final optics = Optics();
    final d = optics.depth(6);
    expect(d.near, closeTo(1.90, .005));
    expect(d.far, closeTo(7.16, .005));
    expect(d.hyperfocal, closeTo(5.13917, .00001));
    optics.useHyperfocal = true;
    final h = optics.depth(6);
    expect(h.focus, h.hyperfocal);
    expect(h.near, closeTo(d.hyperfocal / 2, .000001));
    expect(h.far, double.infinity);
    optics.lensMm = 50;
    expect(optics.depth(6).focus, closeTo(10.46667, .00001));
    optics.useHyperfocal = false;
    expect(optics.depth(6).focus, 3);
  });
  test('Format, orientation, continuous aperture and focus at infinity', () {
    final o = Optics()
      ..setFrame(FilmFormat.six7)
      ..rotated = true;
    expect(o.ratio, closeTo(56 / 69, 1e-10));
    expect(o.depth(6).hyperfocal, closeTo(2.58708, .00001));
    expect(o.depth(6).far, double.infinity);
    o.setFrame(FilmFormat.six6);
    expect(o.rotated, isFalse);
    expect(o.depth(1.54).aperture, closeTo(1.7, .005));
    o.distance = double.infinity;
    final d = o.depth(6);
    expect(d.near, closeTo(3.0625, .000001));
    expect(d.far, double.infinity);
  });

  test('Depth changes continuously through labelled aperture marks', () {
    final o = Optics();
    expect(o.depth(0).aperture, 1);
    expect(o.depth(12).aperture, 64);
    for (var i = 1; i < 12; i++) {
      final h = o.depth(i.toDouble()).hyperfocal;
      expect(o.depth(i - .00001).hyperfocal, inInclusiveRange(h, h * 1.00001));
      expect(o.depth(i + .00001).hyperfocal, inInclusiveRange(h * .99999, h));
    }
  });
}
