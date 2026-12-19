import 'dart:math' as math;

import 'meter.dart';

/// Nominal exposed area and conventional circle of confusion, all in mm.
enum FilmFormat {
  full('135', 36, 24, .030),
  half('半格', 18, 24, .020),
  six45('645', 56, 42, .045),
  six6('6×6', 56, 56, .050),
  six7('6×7', 69, 56, .060),
  six9('6×9', 84, 56, .065);

  const FilmFormat(this.label, this.width, this.height, this.circle);
  final String label;
  final double width, height, circle;
  double get ratio => width / height;
}

enum GridStyle {
  off('关闭'),
  thirds('九宫格'),
  squares('方格'),
  diagonals('对角线');

  const GridStyle(this.label);
  final String label;
}

class Optics {
  FilmFormat? frame;
  bool rotated = false;
  GridStyle grid = GridStyle.off;
  bool monochrome = false;

  // Film lens and estimated subject distance, independent of the phone's zoom/AF.
  int lensMm = 35;
  double distance = 3;
  bool useHyperfocal = false;

  FilmFormat get format => frame ?? FilmFormat.full;
  double get ratio => rotated ? 1 / format.ratio : format.ratio;

  void setFrame(FilmFormat? value) {
    frame = value;
    rotated = false;
  }

  DepthOfField depth(double apertureStop) {
    // Interpolate in stops between the rounded f-numbers printed on the lens.
    final lower = apertureStop.floor();
    final a = double.parse(apertures[lower]);
    final b = double.parse(apertures[apertureStop.ceil()]);
    final n = a * math.pow(b / a, apertureStop - lower);
    return DepthOfField(
        lensMm.toDouble(), n, format.circle, useHyperfocal ? null : distance);
  }
}

/// Distances are in metres. A null subject selects hyperfocal focus.
class DepthOfField {
  DepthOfField(double lensMm, this.aperture, double circleMm, double? subject) {
    final f = lensMm / 1000;
    final h = lensMm * lensMm / (aperture * circleMm * 1000);
    hyperfocal = h + f;
    focus = subject ?? hyperfocal;
    near = focus.isInfinite ? h : h * focus / (h + focus - f);
    far = focus >= hyperfocal
        ? double.infinity
        : h * focus / (hyperfocal - focus);
  }
  final double aperture;
  late final double hyperfocal, focus, near, far;
}
