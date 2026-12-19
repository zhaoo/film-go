import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

const filmSpeeds = [
  25,
  50,
  100,
  125,
  160,
  200,
  250,
  320,
  400,
  500,
  800,
  1600,
  3200,
  6400
];
const apertures = [
  '1',
  '1.4',
  '2',
  '2.8',
  '4',
  '5.6',
  '8',
  '11',
  '16',
  '22',
  '32',
  '45',
  '64'
];
const shutters = [
  '30″',
  '15″',
  '8″',
  '4″',
  '2″',
  '1″',
  '1/2',
  '1/4',
  '1/8',
  '1/15',
  '1/30',
  '1/60',
  '1/125',
  '1/250',
  '1/500',
  '1/1000',
  '1/2000',
  '1/4000',
  '1/8000',
  '1/16000',
  '1/32000',
];
const zones = [
  '0',
  'I',
  'II',
  'III',
  'IV',
  'V',
  'VI',
  'VII',
  'VIII',
  'IX',
  'X'
];

double log2(double x) => math.log(x) / math.ln2;

enum Control { aperture, shutter }

/// The origin is f/1 and 1 s, five stops from the slowest shutter.
class Exposure {
  int iso = 200;
  // A device offset in thirds of a stop applies to EV100, independently of film ISO.
  int calibration = 0;
  // Also in thirds. Positive compensation admits more light at the film.
  int compensation = 0;
  // Position in stops on the continuous scale. Only the labels use whole stops.
  double aperture = 6;
  double get shutter => total - aperture;
  Control _priority = Control.aperture;
  double _preferred = 6;
  double total = 19;
  Control get priority => _priority;
  bool get inRange =>
      total >= 0 && total <= apertures.length + shutters.length - 2;

  double corrected(double ev100) => ev100 + calibration / 3;

  void meter(double ev100) {
    total = corrected(ev100) + log2(iso / 100) - compensation / 3 + 5;
    if (inRange) _pair();
  }

  double position(Control control) =>
      control == Control.aperture ? aperture : shutter;

  double _min(Control control) => math.max(
      0.0,
      total -
          ((control == Control.aperture ? shutters : apertures).length - 1));
  double _max(Control control) => math.min(
      total, (control == Control.aperture ? apertures : shutters).length - 1.0);

  // Only the printed marks and discrete pickers require integer indices.
  int first(Control control) => inRange ? _min(control).ceil() : 0;
  int last(Control control) => inRange
      ? _max(control).floor()
      : (control == Control.aperture ? apertures : shutters).length - 1;
  int index(Control control) =>
      position(control).round().clamp(first(control), last(control));

  void choose(Control control, num value) {
    _priority = control;
    if (!inRange) {
      // The depth calculator is also usable beyond the meter's limits.
      _preferred = value.clamp(0, last(control)).toDouble();
      if (control == Control.aperture) aperture = _preferred;
      return;
    }
    _preferred = value.clamp(_min(control), _max(control)).toDouble();
    _pair();
  }

  // An excursion beyond the lens or shutter range shouldn't lose the user's stop.
  void _pair() {
    final i = _preferred.clamp(_min(_priority), _max(_priority)).toDouble();
    aperture = _priority == Control.aperture ? i : total - i;
  }
}

class Spot {
  final Offset position;
  final double ev;
  final int clipped;
  const Spot(this.position, this.ev, {this.clipped = 0});
}

class ZoneMeter {
  final points = <Spot>[];
  Spot? anchor;
  int zone = 5;

  double get ev {
    if (anchor != null) return anchor!.ev - (zone - 5);
    final levels = points.map((p) => p.ev);
    return (levels.reduce(math.min) + levels.reduce(math.max)) / 2;
  }

  void place(Spot spot, int target) {
    anchor = spot;
    zone = target;
  }

  void remove(Spot spot) {
    if (anchor == spot) anchor = null;
    points.remove(spot);
  }

  void clear() {
    anchor = null;
    points.clear();
  }
}

class MeterFrame {
  MeterFrame(Map<Object?, Object?> data)
      : texture = data['texture'] as int,
        turns = data['turns'] as int,
        width = data['width'] as int,
        height = data['height'] as int,
        gridWidth = data['gridWidth'] as int,
        luma = data['luma'] as Uint8List,
        jpeg = data['jpeg'] as Uint8List?,
        ev100 = log2(math.pow(data['aperture'] as double, 2) *
            1e9 /
            (data['timeNs'] as int) *
            100 /
            (data['sensitivity'] as double));

  final int texture, turns, width, height, gridWidth;
  final Uint8List luma;
  final Uint8List? jpeg;
  final double ev100;

  Size get upright => turns.isOdd
      ? Size(height.toDouble(), width.toDouble())
      : Size(width.toDouble(), height.toDouble());

  // Invert the very same centered BoxFit.cover crop and sensor rotation as the preview.
  Offset sensorPosition(Offset normalized, Size view) {
    final scale =
        math.max(view.width / upright.width, view.height / upright.height);
    final x = .5 + (normalized.dx - .5) * view.width / (upright.width * scale);
    final y =
        .5 + (normalized.dy - .5) * view.height / (upright.height * scale);
    return switch (turns) {
      1 => Offset(y, 1 - x),
      2 => Offset(1 - x, 1 - y),
      3 => Offset(1 - y, x),
      _ => Offset(x, y),
    };
  }

  // The phone's processed luma is an estimate, not RAW radiometry.
  static final _linear = List<double>.generate(256, (code) {
    final x = ((code - 16) / 219).clamp(0.0, 1.0);
    return x < .04045
        ? x / 12.92
        : math.pow((x + .055) / 1.055, 2.4).toDouble();
  });

  Spot sample(Offset position, Size view, {bool wide = false}) {
    final p = sensorPosition(position, view);
    final rows = luma.length ~/ gridWidth;
    final cx = (p.dx * gridWidth).floor().clamp(0, gridWidth - 1);
    final cy = (p.dy * rows).floor().clamp(0, rows - 1);
    final r = wide ? 5 : 1;
    var light = 0.0;
    var count = 0;
    for (var y = math.max(0, cy - r); y <= math.min(rows - 1, cy + r); y++) {
      for (var x = math.max(0, cx - r);
          x <= math.min(gridWidth - 1, cx + r);
          x++) {
        light += _linear[luma[y * gridWidth + x]];
        count++;
      }
    }
    light /= count;
    final clip = light <= _linear[18]
        ? -1
        : light >= _linear[234]
            ? 1
            : 0;
    return Spot(position, ev100 + log2(math.max(light, .001) / .18),
        clipped: clip);
  }
}
