import 'dart:math' as math;
import 'dart:typed_data';

/// Un cuadro de la cámara, o una foto, en grises, derecho y chico: unos 200
/// pixeles por el lado corto. Con eso se ven las ruedas y sobra tiempo para
/// mirar diez cuadros por segundo en el teléfono.
class LumaFrame {
  const LumaFrame(this.width, this.height, this.luma);
  final int width, height;
  final Uint8List luma;
}

/// Una rueda del cuadro. Todo en fracciones del ANCHO, también lo vertical: así
/// un círculo sigue siendo un círculo en vertical y en horizontal.
typedef Wheel = ({double x, double y, double r});

/// Las dos ruedas de la bici que está adelante, de izquierda a derecha.
class WheelPair {
  const WheelPair(this.left, this.right, this.score, {this.rim = 1});
  final Wheel left, right;

  /// Qué parte del contorno de la rueda menos clara se ve de verdad, de 0 a 1.
  final double rim;

  /// Las dos son ruedas, no un librero y un televisor.
  bool get sure => score >= WheelFinder.enough && rim >= WheelFinder.whole;

  /// Cuánto de los dos círculos se vio. Bajo [WheelFinder.enough] no es una bici.
  final double score;

  double get span =>
      math.sqrt(math.pow(right.x - left.x, 2) + math.pow(right.y - left.y, 2));
  double get radius => (left.r + right.r) / 2;
  double get tilt =>
      math.atan2(right.y - left.y, right.x - left.x) * 180 / math.pi;
}

/// Encuentra ruedas por su forma, sin modelo ni internet.
///
/// Cada borde de la imagen vota por los centros que tendría si fuera parte de un
/// círculo. Una rueda junta los votos de tres círculos con el mismo centro (el
/// neumático por fuera, la llanta por fuera y la llanta por dentro), y una reja,
/// el pasto o una pared los reparten. Después se busca el par: dos ruedas de un
/// tamaño parecido, a la misma altura y separadas como en una bicicleta.
class WheelFinder {
  WheelFinder(this.width, this.height)
      : _gx = Float32List(width * height),
        _gy = Float32List(width * height),
        _mag = Float32List(width * height),
        _soft = Float32List(width * height),
        _cw = (width + _cell - 1) ~/ _cell,
        _ch = (height + _cell - 1) ~/ _cell {
    // El neumático de la bici de adelante mide entre un 9 % y un 31 % del ancho.
    minRadius = math.max(9, (width * .075).floor());
    maxRadius = math.min((width * .31).ceil(), (height * .52).ceil());
    _votes = List.generate(
        maxRadius - minRadius + 1, (_) => Float32List(_cw * _ch),
        growable: false);
  }

  static const _cell = 2;

  /// Calibrado con las fotos de `test/fixtures/bike_camera`. De las bicis, la que
  /// menos junta es una negra a contraluz (1,6 puntos y 0,97 del contorno); de lo
  /// que no es bici, lo que más, un cuarto con un televisor (1,6 y 0,72).
  static const enough = 1.2, whole = .8;

  final int width, height;
  late final int minRadius, maxRadius;
  final Float32List _gx, _gy, _mag, _soft;
  final int _cw, _ch;
  late final List<Float32List> _votes;

  void _edges(Uint8List luma) {
    final w = width, h = height;
    // Un promedio de 3 x 3 antes de derivar: el grano del sensor no es un borde.
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final i = y * w + x;
        _soft[i] = (luma[i - w - 1] +
                luma[i - w] +
                luma[i - w + 1] +
                luma[i - 1] +
                luma[i] * 2 +
                luma[i + 1] +
                luma[i + w - 1] +
                luma[i + w] +
                luma[i + w + 1]) /
            10;
      }
    }
    for (var y = 2; y < h - 2; y++) {
      for (var x = 2; x < w - 2; x++) {
        final i = y * w + x;
        final gx = (_soft[i - w + 1] + 2 * _soft[i + 1] + _soft[i + w + 1]) -
            (_soft[i - w - 1] + 2 * _soft[i - 1] + _soft[i + w - 1]);
        final gy = (_soft[i + w - 1] + 2 * _soft[i + w] + _soft[i + w + 1]) -
            (_soft[i - w - 1] + 2 * _soft[i - w] + _soft[i - w + 1]);
        _gx[i] = gx;
        _gy[i] = gy;
        _mag[i] = math.sqrt(gx * gx + gy * gy);
      }
    }
  }

  /// El contraste que ya es borde: deja votar al 14 % más marcado del cuadro.
  double _threshold() {
    final bins = Int32List(256);
    var total = 0;
    for (var y = 2; y < height - 2; y++) {
      for (var x = 2; x < width - 2; x++) {
        bins[math.min(255, _mag[y * width + x] ~/ 3)]++;
        total++;
      }
    }
    var above = 0;
    for (var bin = 255; bin > 0; bin--) {
      above += bins[bin];
      if (above > total * .14) return math.max(18, bin * 3);
    }
    return 18;
  }

  void _vote() {
    for (final votes in _votes) {
      votes.fillRange(0, votes.length, 0);
    }
    final least = _threshold();
    for (var y = 2; y < height - 2; y++) {
      for (var x = 2; x < width - 2; x++) {
        final i = y * width + x;
        final mag = _mag[i];
        if (mag < least) continue;
        final dx = _gx[i] / mag, dy = _gy[i] / mag;
        for (var r = minRadius; r <= maxRadius; r++) {
          final votes = _votes[r - minRadius];
          // Hacia los dos lados: el neumático es oscuro por fuera y por dentro.
          final ax = x + dx * r, ay = y + dy * r;
          if (ax >= 0 && ay >= 0 && ax < width && ay < height) {
            votes[(ay ~/ _cell) * _cw + ax ~/ _cell] += 1;
          }
          final bx = x - dx * r, by = y - dy * r;
          if (bx >= 0 && by >= 0 && bx < width && by < height) {
            votes[(by ~/ _cell) * _cw + bx ~/ _cell] += 1;
          }
        }
      }
    }
  }

  /// Los votos de una rueda de radio [outer]: del borde de adentro de la llanta
  /// (0,78) al de afuera del neumático, cada círculo por su perímetro.
  Float32List _scale(double outer, double inner) {
    final sum = Float32List(_cw * _ch);
    final from = math.max(minRadius, (outer * inner).floor());
    final to = math.min(maxRadius, (outer * 1.05).ceil());
    for (var r = from; r <= to; r++) {
      final votes = _votes[r - minRadius];
      final weight = 1 / (2 * math.pi * r * 2.2);
      for (var i = 0; i < sum.length; i++) {
        sum[i] += votes[i] * weight;
      }
    }
    // Una rueda real no es un círculo perfecto en la foto: sus votos caen juntos,
    // no en un punto.
    final smooth = Float32List(sum.length);
    for (var y = 1; y < _ch - 1; y++) {
      for (var x = 1; x < _cw - 1; x++) {
        var total = 0.0;
        for (var j = -1; j <= 1; j++) {
          for (var i = -1; i <= 1; i++) {
            total += sum[(y + j) * _cw + x + i];
          }
        }
        smooth[y * _cw + x] = total;
      }
    }
    return smooth;
  }

  List<_Peak> _peaks(Float32List map, double outer, int count) {
    final found = <_Peak>[];
    final apart = math.max(2, (outer * .7 / _cell).round());
    final taken = Uint8List(map.length);
    for (var n = 0; n < count; n++) {
      var best = 0.0, at = -1;
      for (var i = 0; i < map.length; i++) {
        if (taken[i] == 0 && map[i] > best) {
          best = map[i];
          at = i;
        }
      }
      if (at < 0) break;
      final cx = at % _cw, cy = at ~/ _cw;
      for (var y = math.max(0, cy - apart);
          y <= math.min(_ch - 1, cy + apart);
          y++) {
        for (var x = math.max(0, cx - apart);
            x <= math.min(_cw - 1, cx + apart);
            x++) {
          taken[y * _cw + x] = 1;
        }
      }
      // El centro, con el peso de sus vecinos: la celda es de dos pixeles.
      var sx = 0.0, sy = 0.0, sw = 0.0;
      for (var y = math.max(0, cy - 2); y <= math.min(_ch - 1, cy + 2); y++) {
        for (var x = math.max(0, cx - 2); x <= math.min(_cw - 1, cx + 2); x++) {
          final v = map[y * _cw + x];
          sx += x * v;
          sy += y * v;
          sw += v;
        }
      }
      found.add(
          _Peak((sx / sw + .5) * _cell, (sy / sw + .5) * _cell, outer, best));
    }
    return found;
  }

  /// La parte del contorno en que el neumático es más oscuro que lo que lo rodea.
  double _darkRing(Uint8List luma, _Peak p) {
    var darker = 0, seen = 0;
    for (var a = 0; a < 48; a++) {
      final t = a * math.pi / 24;
      double ring(double from, double to) {
        var sum = 0.0, n = 0;
        for (var k = 0; k < 3; k++) {
          final r = p.r * (from + (to - from) * k / 2);
          final x = (p.x + r * math.cos(t)).round();
          final y = (p.y + r * math.sin(t)).round();
          if (x < 0 || y < 0 || x >= width || y >= height) return -1;
          sum += luma[y * width + x];
          n++;
        }
        return sum / n;
      }

      final tire = ring(.88, .97), out = ring(1.08, 1.2);
      if (tire < 0 || out < 0) continue;
      seen++;
      if (tire < out - 7) darker++;
    }
    return seen < 12 ? .5 : darker / seen;
  }

  /// Qué parte de la vuelta tiene un borde que mira al centro. Una reja o un
  /// tablero juntan votos en un punto con pocos lados; una rueda, con casi todos.
  double _rim(_Peak p, double least) {
    var seen = 0, total = 0;
    for (var a = 0; a < 64; a++) {
      final t = a * math.pi / 32, cx = math.cos(t), cy = math.sin(t);
      var inside = false, found = false;
      for (var r = p.r * .8; r <= p.r * 1.06 && !found; r += 1) {
        final x = (p.x + r * cx).round(), y = (p.y + r * cy).round();
        if (x < 2 || y < 2 || x >= width - 2 || y >= height - 2) continue;
        inside = true;
        final i = y * width + x, mag = _mag[i];
        found = mag >= least && (_gx[i] * cx + _gy[i] * cy).abs() > mag * .87;
      }
      if (!inside) continue;
      total++;
      if (found) seen++;
    }
    return total < 24 ? 0 : seen / total;
  }

  /// Las dos ruedas, o nulo si no hay una bicicleta de lado.
  WheelPair? find(LumaFrame frame) {
    assert(frame.width == width && frame.height == height);
    _edges(frame.luma);
    _vote();
    WheelPair? best;
    for (var outer = math.max(minRadius / .8, width * .1);
        outer <= maxRadius;
        outer *= 1.11) {
      final peaks = _peaks(_scale(outer, .78), outer, 7);
      for (final a in peaks) {
        for (final b in peaks) {
          if (b.x <= a.x) continue;
          final dx = b.x - a.x, dy = b.y - a.y;
          final span = math.sqrt(dx * dx + dy * dy);
          // Entre centros: 2,6 radios en una bici corta vista de lado, 4 en una
          // plegable. Una MTB aro 29 da 3.
          final ratio = span / outer;
          if (ratio < 2.45 || ratio > 4.3 || dy.abs() > span * .34) continue;
          final weak = math.min(a.score, b.score);
          final strong = math.max(a.score, b.score);
          if (weak < enough * .5) continue;
          final dark =
              (_darkRing(frame.luma, a) + _darkRing(frame.luma, b)) / 2;
          final score = (weak * .75 + strong * .25) * (.55 + .6 * dark) -
              (ratio - 3.05).abs() * .05;
          if (best == null || score > best.score) {
            best = WheelPair((x: a.x / width, y: a.y / width, r: a.r / width),
                (x: b.x / width, y: b.y / width, r: b.r / width), score);
          }
        }
      }
    }
    if (best == null) return null;
    final least = _threshold() * .6;
    double rim(Wheel w) =>
        _rim(_Peak(w.x * width, w.y * width, w.r * width, 0), least);
    final a = rim(best.left), b = rim(best.right);
    return WheelPair(best.left, best.right, best.score, rim: math.min(a, b));
  }

  /// Un solo juego de círculos con el mismo centro, cerca del medio: el piñón,
  /// cuando la cámara se acerca al cambio.
  ({Wheel at, double score})? findCenter(LumaFrame frame) {
    _edges(frame.luma);
    _vote();
    ({Wheel at, double score})? best;
    for (var outer = math.max(minRadius / .5, width * .13);
        outer <= maxRadius;
        outer *= 1.15) {
      for (final p in _peaks(_scale(outer, .45), outer, 3)) {
        final off = math.sqrt(math.pow(p.x / width - .5, 2) +
            math.pow((p.y - height / 2) / width, 2));
        if (off > .34) continue;
        final score = p.score * (1 - off * .6);
        if (best == null || score > best.score) {
          best = (
            at: (x: p.x / width, y: p.y / width, r: p.r / width),
            score: score
          );
        }
      }
    }
    return best;
  }
}

class _Peak {
  const _Peak(this.x, this.y, this.r, this.score);
  final double x, y, r, score;
}
