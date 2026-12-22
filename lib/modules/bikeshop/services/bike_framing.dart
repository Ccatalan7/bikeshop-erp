import 'dart:math' as math;
import 'dart:typed_data';

import 'bike_wheels.dart';

/// Las tres fotos del ingreso. Sólo la primera hace falta: con ella basta para
/// llenar la ficha y hacer la imagen de la bici.
enum BikeShot {
  full('Bici completa', 'full'),
  drivetrain('Cambio trasero', 'drivetrain'),
  cockpit('Manubrio', 'cockpit');

  const BikeShot(this.label, this.file);
  final String label;

  /// Cómo se llama su archivo en el servidor.
  final String file;
}

/// Lo único que la cámara dice, una cosa a la vez (dueño, 2026-12-21: «no lo
/// hagas muy complicado… si es muy complicado no lo van a usar»).
enum FramingHint {
  aim('Apunta a la bici'),
  closer('Acércate'),
  back('Aléjate'),
  left('Más a la izquierda'),
  right('Más a la derecha'),
  up('Sube el teléfono'),
  down('Baja el teléfono'),
  level('Endereza'),
  light('Más luz'),
  still('Quieto');

  const FramingHint(this.label);
  final String label;
}

class FramingState {
  const FramingState(this.hint,
      {this.fits = false, this.hold = 0, this.wheels});
  final FramingHint hint;

  /// La foto sirve así como está.
  final bool fits;

  /// Cuánto falta para que salga sola: de 0 a 1.
  final double hold;
  final WheelPair? wheels;
  bool get shoot => hold >= 1;
}

/// Mira los cuadros de la cámara y dice qué falta para una buena foto. No sabe
/// de cámaras ni de pantallas: recibe grises y la hora de cada cuadro.
class BikeFramer {
  BikeFramer(this.shot, {this.previous});

  final BikeShot shot;

  /// El cuadro de la foto anterior: un acercamiento no parte hasta que la
  /// persona se movió de donde estaba.
  final LumaFrame? previous;

  /// Lo que se sostiene quieto antes de disparar.
  static const _holdFull = Duration(milliseconds: 650);
  static const _holdClose = Duration(milliseconds: 750);

  /// Un acercamiento en que no se reconoce el piñón igual sale, un poco después:
  /// un freno de tambor o un motor en la maza no tienen piñón a la vista.
  static const _holdUnseen = Duration(milliseconds: 1700);

  WheelFinder? _finder;
  LumaFrame? _last;
  WheelPair? _wheels;
  Duration? _started, _since, _hintSince;
  FramingHint _shown = FramingHint.aim, _wanted = FramingHint.aim;
  int _lost = 0;

  FramingState look(LumaFrame frame, Duration at) {
    _started ??= at;
    if (_finder?.width != frame.width || _finder?.height != frame.height) {
      _finder = WheelFinder(frame.width, frame.height);
      _last = null;
      _wheels = null;
    }
    final moved = _last == null ? 1.0 : change(_last!, frame);
    final dark = _mean(frame) < 34;
    _last = frame;
    final (hint, hold) = switch (shot) {
      BikeShot.full => _full(frame, dark),
      BikeShot.drivetrain => _close(frame, moved, dark, seek: true),
      BikeShot.cockpit => _close(frame, moved, dark, seek: false),
    };
    return _settle(hint, hold, at);
  }

  /// La bici completa: qué falta, o nulo y cuánto sostenerla si calza.
  (FramingHint?, Duration) _full(LumaFrame frame, bool dark) {
    final seen = _finder!.find(frame);
    final before = _wheels;
    if (seen == null || !seen.sure) {
      // Un cuadro perdido no borra lo que se venía viendo.
      if (++_lost > 2) _wheels = null;
      return (dark ? FramingHint.light : FramingHint.aim, _holdFull);
    }
    _lost = 0;
    final drift = before == null
        ? 1.0
        : math.max(
            _apart(before.left, seen.left), _apart(before.right, seen.right));
    _wheels = before == null || drift > .09 ? seen : _blend(before, seen);
    // Lo que ya calzaba no se suelta por un pelo: la mano siempre se mueve algo.
    final hint = fit(_wheels!, frame.height / frame.width,
        slack: _since == null ? 0 : .014);
    if (hint != null) return (hint, _holdFull);
    if (dark) return (FramingHint.light, _holdFull);
    return (drift > .016 ? FramingHint.still : null, _holdFull);
  }

  /// Qué le falta a la bici para quedar entera, grande y derecha en un cuadro de
  /// proporción [tall] (alto dividido por ancho). Nulo si está bien. Con [slack]
  /// perdona esa parte del ancho.
  static FramingHint? fit(WheelPair wheels, double tall, {double slack = 0}) {
    final r = wheels.radius.clamp(wheels.span / 3.9, wheels.span / 2.7);
    final from = wheels.left.x - r, to = wheels.right.x + r;
    final axle = (wheels.left.y + wheels.right.y) / 2;
    final low = .003 - slack, high = .997 + slack;
    if (from < low || to > high) {
      // Si no cabe de lado a lado, moverse no la arregla.
      if (to - from > high - low) return FramingHint.back;
      return from < low ? FramingHint.left : FramingHint.right;
    }
    // El manubrio y el sillín quedan a unos dos radios sobre los ejes.
    final top = axle - 2.2 * r, bottom = axle + 1.02 * r;
    if (bottom > tall + slack) {
      return bottom - top > tall ? FramingHint.back : FramingHint.down;
    }
    if (top < -slack) return FramingHint.up;
    if (wheels.tilt.abs() > 7 + slack * 100) return FramingHint.level;
    // Más chica que esto, las letras del cuadro no se leen.
    if (to - from < .72 - slack) return FramingHint.closer;
    return null;
  }

  (FramingHint?, Duration) _close(LumaFrame frame, double moved, bool dark,
      {required bool seek}) {
    final from = previous;
    if (from != null &&
        from.width == frame.width &&
        from.height == frame.height &&
        alike(from, frame) > .74) {
      return (FramingHint.closer, _holdClose);
    }
    if (dark) return (FramingHint.light, _holdClose);
    var hold = seek ? _holdUnseen : _holdClose;
    if (seek) {
      final center = _finder!.findCenter(frame);
      if (center != null && center.score >= centerEnough) {
        if (center.at.r < .15) return (FramingHint.closer, _holdClose);
        hold = _holdClose;
      }
    }
    return (moved > .42 ? FramingHint.still : null, hold);
  }

  static const centerEnough = 1.4;

  FramingState _settle(FramingHint? hint, Duration hold, Duration at) {
    if (hint == null) {
      // Lo que se mostraba no cuenta: a la foto le falta sólo que no se mueva.
      _shown = _wanted = FramingHint.still;
      _since ??= at;
      final waited = at - _since!;
      final settled = at - _started! >= const Duration(milliseconds: 600);
      return FramingState(FramingHint.still,
          fits: true,
          hold: settled
              ? (waited.inMicroseconds / hold.inMicroseconds).clamp(0.0, 1.0)
              : 0,
          wheels: _wheels);
    }
    _since = null;
    // Una pista cambia sólo si se mantiene: leer algo que parpadea marea.
    if (hint != _wanted) {
      _wanted = hint;
      _hintSince = at;
    }
    if (_shown != _wanted &&
        at - (_hintSince ?? at) >= const Duration(milliseconds: 280)) {
      _shown = _wanted;
    }
    return FramingState(_shown, wheels: _wheels);
  }

  static double _apart(Wheel a, Wheel b) =>
      math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

  static WheelPair _blend(WheelPair a, WheelPair b) {
    Wheel mix(Wheel p, Wheel q) => (
          x: (p.x + q.x) / 2,
          y: (p.y + q.y) / 2,
          r: p.r * .7 + q.r * .3,
        );
    return WheelPair(mix(a.left, b.left), mix(a.right, b.right), b.score,
        rim: b.rim);
  }

  static double _mean(LumaFrame f) {
    var sum = 0;
    for (var i = 0; i < f.luma.length; i += 7) {
      sum += f.luma[i];
    }
    return sum / (f.luma.length / 7);
  }

  /// Cuánto cambió entre dos cuadros, medido contra el contraste de la escena:
  /// una pared lisa y un taller lleno de cosas se juzgan igual.
  static double change(LumaFrame a, LumaFrame b) {
    if (a.luma.length != b.luma.length) return 1;
    var sum = 0.0, total = 0.0, squares = 0.0;
    var n = 0;
    for (var i = 0; i < a.luma.length; i += 3) {
      final v = b.luma[i];
      sum += (a.luma[i] - v).abs();
      total += v;
      squares += v * v;
      n++;
    }
    final mean = total / n;
    final spread = math.sqrt(math.max(0, squares / n - mean * mean));
    return sum / n / math.max(6, spread);
  }

  /// Cuánto se parecen dos escenas, de -1 a 1, mirando sólo manchas grandes: la
  /// mano que tiembla no la cambia y acercarse sí.
  static double alike(LumaFrame a, LumaFrame b) {
    Float64List grid(LumaFrame f) {
      const side = 12;
      final sums = Float64List(side * side), counts = Int32List(side * side);
      for (var y = 0; y < f.height; y += 2) {
        for (var x = 0; x < f.width; x += 2) {
          final cell = (y * side ~/ f.height) * side + x * side ~/ f.width;
          sums[cell] += f.luma[y * f.width + x];
          counts[cell]++;
        }
      }
      var mean = 0.0;
      for (var i = 0; i < sums.length; i++) {
        sums[i] /= math.max(1, counts[i]);
        mean += sums[i] / sums.length;
      }
      for (var i = 0; i < sums.length; i++) {
        sums[i] -= mean;
      }
      return sums;
    }

    final p = grid(a), q = grid(b);
    var pq = 0.0, pp = 0.0, qq = 0.0;
    for (var i = 0; i < p.length; i++) {
      pq += p[i] * q[i];
      pp += p[i] * p[i];
      qq += q[i] * q[i];
    }
    return pq / math.max(1e-6, math.sqrt(pp * qq));
  }
}
