import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../../shared/utils/readable_image_bytes.dart';
import 'product_image_fingerprint_service.dart';

/// Los puntos de una foto, ya derecha: rojo, verde, azul y transparencia.
typedef PhotoPixels = ({Uint8List rgba, int width, int height});

/// Una foto lista para mirarla: como salió, y con el fondo blanco si debajo del
/// producto había una hoja.
typedef DevelopedPhoto = ({Uint8List plain, Uint8List? clean});

/// Lo que se sube de una foto: la grande, su copia liviana y su huella.
typedef FinishedPhoto = ({
  Uint8List main,
  Uint8List light,
  Map<String, dynamic>? fingerprint,
});

/// Revela la foto de un producto sacada con el teléfono. Con una hoja blanca
/// debajo, el fondo queda blanco y el producto al centro, como los del proveedor.
/// No recorta el producto ni inventa nada: divide cada punto por la luz que
/// había en la hoja, así que la sombra y el color quedan. Sin hoja, la foto va
/// como salió.
abstract final class StorePhotoStudio {
  static const int _longest = 1800, _mainSide = 1400, _lightSide = 1200;

  /// Abre la foto con el decodificador del equipo, derecha y de un tamaño que se
  /// pueda trabajar: doce megapíxeles en Dart toman segundos.
  static Future<PhotoPixels> open(Uint8List photo,
      {int longest = _longest}) async {
    final buffer =
        await ui.ImmutableBuffer.fromUint8List(await readableImageBytes(photo));
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final scale = math.min(1.0, longest / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final data = await image.toByteData();
        if (data == null || math.min(image.width, image.height) < 80) {
          throw const FormatException();
        }
        return (
          rgba: Uint8List.sublistView(data),
          width: image.width,
          height: image.height,
        );
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  @visibleForTesting
  static Future<DevelopedPhoto> Function(Uint8List photo)? debugDevelop;

  static Future<DevelopedPhoto> develop(Uint8List photo) async =>
      debugDevelop?.call(photo) ?? compute(developPixels, await open(photo));

  static DevelopedPhoto developPixels(PhotoPixels photo) {
    final clean = _onWhite(photo);
    return (
      plain: _jpeg(_fit(_imageOf(photo), _mainSide), 88),
      clean: clean == null ? null : _jpeg(_fit(clean, _mainSide), 90),
    );
  }

  /// Una foto entera, derecha y sin sus datos de dónde y con qué se sacó.
  static Future<Uint8List> whole(Uint8List photo) async =>
      compute(_wholeJpeg, await open(photo, longest: 2400));

  static Uint8List _wholeJpeg(PhotoPixels photo) => _jpeg(_imageOf(photo), 90);

  static Future<FinishedPhoto> finish(Uint8List jpeg) => compute(_finish, jpeg);

  static FinishedPhoto _finish(Uint8List jpeg) => (
        main: jpeg,
        light: _jpeg(_fit(img.decodeJpg(jpeg)!, _lightSide), 80),
        fingerprint: ProductImageFingerprintService.computeStorageJson(jpeg),
      );

  static Uint8List _jpeg(img.Image image, int quality) =>
      img.encodeJpg(image, quality: quality);

  static img.Image _fit(img.Image image, int side) =>
      math.max(image.width, image.height) <= side
          ? image
          : img.copyResize(
              image,
              width: image.width >= image.height ? side : null,
              height: image.height > image.width ? side : null,
              interpolation: img.Interpolation.average,
            );

  static img.Image _imageOf(PhotoPixels photo) => img.Image.fromBytes(
        width: photo.width,
        height: photo.height,
        bytes: photo.rgba.buffer,
        bytesOffset: photo.rgba.offsetInBytes,
        numChannels: 4,
      ).convert(numChannels: 3);

  /// El producto sobre blanco, o nulo si no hay una hoja que lo rodee.
  static img.Image? _onWhite(PhotoPixels photo) {
    final grid = _Grid.of(photo);
    for (final sheet in grid.smoothParts()) {
      final paper = grid.paperFrom(sheet);
      final product = paper == null ? null : grid.productOn(paper);
      if (product != null) return _print(photo, grid, paper!, product);
    }
    return null;
  }

  static img.Image _print(
      PhotoPixels photo, _Grid grid, _Paper paper, _Product product) {
    final cell = grid.cell;
    final longest = math.max(product.width, product.height);
    final side = (longest * cell * 1.16).round();
    final left = ((product.left + product.right) / 2 * cell - side / 2).round();
    final top = ((product.top + product.bottom) / 2 * cell - side / 2).round();
    final out = img.Image(width: side, height: side);
    final bytes = out.buffer.asUint8List()..fillRange(0, side * side * 3, 255);
    final light = Float64List(3);
    final lastRow = math.min(grid.height * cell, top + side);
    for (var y = math.max(0, top); y < lastRow; y++) {
      final span = paper.rowAt(y / cell);
      if (span == null) continue;
      final from = math.max(math.max(0, left), (span.$1 * cell).ceil());
      final to = math.min(
          math.min(grid.width * cell, left + side), (span.$2 * cell).floor());
      final row = (y ~/ cell) * grid.width;
      for (var x = from; x < to; x++) {
        if (product.strays[row + x ~/ cell] == 1) continue;
        paper.light.at(x / cell, y / cell, light);
        final source = (y * photo.width + x) * 4;
        final target = ((y - top) * side + x - left) * 3;
        for (var c = 0; c < 3; c++) {
          final share = photo.rgba[source + c] / (light[c] * _white);
          bytes[target + c] = share >= 1 ? 255 : (share * 255).round();
        }
      }
    }
    return out;
  }

  /// Desde aquí ya es la hoja: su grano y su sombra más suave quedan blancos.
  static const double _white = .93;
}

/// La foto en cuadros de unos pocos puntos: ahí se busca la hoja.
class _Grid {
  _Grid(this.width, this.height, this.cell, this.rgb);

  factory _Grid.of(PhotoPixels photo) {
    final cell = math.max(1, math.max(photo.width, photo.height) ~/ 240);
    final width = photo.width ~/ cell, height = photo.height ~/ cell;
    final rgb = Float64List(width * height * 3);
    for (var y = 0; y < height * cell; y++) {
      final row = (y ~/ cell) * width;
      var at = y * photo.width * 4;
      for (var x = 0; x < width * cell; x++, at += 4) {
        final i = (row + x ~/ cell) * 3;
        rgb[i] += photo.rgba[at];
        rgb[i + 1] += photo.rgba[at + 1];
        rgb[i + 2] += photo.rgba[at + 2];
      }
    }
    final area = cell * cell;
    for (var i = 0; i < rgb.length; i++) {
      rgb[i] /= area;
    }
    return _Grid(width, height, cell, rgb);
  }

  final int width, height, cell;
  final Float64List rgb;

  int get _cells => width * height;

  /// Claro y sin color propio: puede ser papel.
  bool _pale(int i) {
    final r = rgb[i * 3], g = rgb[i * 3 + 1], b = rgb[i * 3 + 2];
    final most = math.max(r, math.max(g, b));
    return most >= 105 && (most - math.min(r, math.min(g, b))) / most <= .32;
  }

  /// Las partes parejas más grandes: de un cuadro al siguiente cambia poco, aunque
  /// de una punta a la otra la luz caiga. La hoja suele ser la mayor; con una
  /// chica, el mesón.
  List<List<int>> smoothParts() {
    final seen = Uint8List(_cells);
    final parts = <List<int>>[];
    for (var start = 0; start < _cells; start++) {
      if (seen[start] != 0 || !_pale(start)) continue;
      final part = _flood(start, seen, (from, to) {
        if (!_pale(to)) return false;
        for (var c = 0; c < 3; c++) {
          if ((rgb[from * 3 + c] - rgb[to * 3 + c]).abs() > 5.5) return false;
        }
        return true;
      });
      if (part.length >= _cells * .05) parts.add(part);
    }
    parts.sort((a, b) => b.length.compareTo(a.length));
    return parts.take(4).toList();
  }

  /// La hoja a la que pertenece [sheet], con su contorno y su luz.
  _Paper? paperFrom(List<int> sheet) {
    var light = _Light.fit(this, sheet);
    _Hull? edge;
    // Primero con lo parejo y después con todo lo que calza; y sin lo que se le
    // haya pegado del mesón por una punta.
    for (var turn = 0; turn < 4 && light != null; turn++) {
      final fits = Uint8List(_cells);
      for (var i = 0; i < _cells; i++) {
        final (low, high) = light.share(this, i);
        if (low > .93 && high < 1.07) fits[i] = 1;
      }
      final whole = _largestPart(_opened(fits));
      edge = _Hull.around(whole, width);
      if (edge == null || whole.length < _cells * .04) return null;
      sheet = [
        for (var y = 0; y < height; y++)
          if (edge.rowAt(y + .5) case (final from, final to))
            // También la que se ve por dentro de un disco o entre dos piezas.
            for (var x = from.ceil(); x < math.min(width, to.floor()); x++)
              if (fits[y * width + x] == 1) y * width + x,
      ];
      light = _Light.fit(this, sheet);
    }
    if (light == null || edge == null) return null;

    // Una cubierta de madera también es clara y pareja de lejos, pero tiene veta.
    var spread = 0.0;
    for (final i in sheet) {
      final (low, high) = light.share(this, i);
      spread += math.pow((low + high) / 2 - 1, 2);
    }
    if (math.sqrt(spread / sheet.length) > .02) return null;
    return _Paper(edge.inset(1.5, width, height), light);
  }

  /// Sin los puentes delgados: lo que se borra al angostar no vuelve al ensanchar.
  Uint8List _opened(Uint8List mask) =>
      _spread(_spread(mask, 2, grow: false), 2, grow: true);

  Uint8List _spread(Uint8List mask, int by, {required bool grow}) {
    final past = grow ? 1 : 0;
    var from = mask;
    for (final sideways in [true, false]) {
      final to = Uint8List(_cells);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          var value = from[y * width + x];
          for (var d = -by; d <= by && value != past; d++) {
            final u = sideways ? x + d : x, v = sideways ? y : y + d;
            // Fuera de la foto no hay borde: la hoja sigue.
            if (u < 0 || v < 0 || u >= width || v >= height) continue;
            if (from[v * width + u] == past) value = past;
          }
          to[y * width + x] = value;
        }
      }
      from = to;
    }
    return from;
  }

  List<int> _largestPart(Uint8List mask) {
    var best = const <int>[];
    final seen = Uint8List(_cells);
    for (var start = 0; start < _cells; start++) {
      if (mask[start] != 1 || seen[start] != 0) continue;
      final part = _flood(start, seen, (_, to) => mask[to] == 1);
      if (part.length > best.length) best = part;
    }
    return best;
  }

  /// Todo lo unido a [start] por cuadros que [joins] acepta.
  List<int> _flood(
      int start, Uint8List seen, bool Function(int from, int to) joins) {
    final part = <int>[start];
    seen[start] = 1;
    for (var next = 0; next < part.length; next++) {
      final i = part[next];
      final x = i % width;
      void take(int j) {
        if (seen[j] != 0 || !joins(i, j)) return;
        seen[j] = 1;
        part.add(j);
      }

      if (x > 0) take(i - 1);
      if (x < width - 1) take(i + 1);
      if (i >= width) take(i - width);
      if (i < _cells - width) take(i + width);
    }
    return part;
  }

  /// El producto en la hoja, sin contar motas. Nulo si no hay, o si se sale de
  /// ella: quedaría cortado.
  _Product? productOn(_Paper paper) {
    // Dos es producto con seguridad; uno, una parte clara de él o su sombra.
    final ink = Uint8List(_cells);
    var inside = 0;
    for (var y = 0; y < height; y++) {
      final span = paper.rowAt(y + .5);
      if (span == null) continue;
      for (var x = span.$1.ceil(); x < math.min(width, span.$2.floor()); x++) {
        inside++;
        final i = y * width + x;
        final (low, high) = paper.light.share(this, i);
        final color = high - low;
        ink[i] = low < .74 || color > .09
            ? 2
            : low < .88 || color > .05
                ? 1
                : 0;
      }
    }
    var left = width, top = height, right = -1, bottom = -1, total = 0;
    final strays = Uint8List(_cells);
    final seen = Uint8List(_cells);
    for (var start = 0; start < _cells; start++) {
      if (ink[start] != 2 || seen[start] != 0) continue;
      final part = _flood(start, seen, (_, to) => ink[to] != 0);
      final sure = part.where((i) => ink[i] == 2);
      if (sure.length < 7) continue;
      // Hasta dónde se mete lo que toca el canto de la hoja: el mesón que asoma
      // por un papel ondulado apenas; una pieza que se sale, harto.
      var near = double.infinity, deep = 0.0;
      for (final i in sure) {
        final away = paper.fromEdge(i % width + .5, i ~/ width + .5, this);
        near = math.min(near, away);
        deep = math.max(deep, away);
      }
      if (near < 1.5) {
        if (deep > 5) return null;
        for (final i in part) {
          _around(i, (j) => strays[j] = 1);
        }
        continue;
      }
      total += sure.length;
      for (final i in part) {
        left = math.min(left, i % width);
        right = math.max(right, i % width + 1);
        top = math.min(top, i ~/ width);
        bottom = math.max(bottom, i ~/ width + 1);
      }
    }
    // Una hoja vacía, o casi: no hay a qué sacarle la foto.
    if (total < inside * .004) return null;
    return _Product(left, top, right, bottom, strays);
  }

  void _around(int i, void Function(int) each) {
    final x = i % width, y = i ~/ width;
    for (var v = math.max(0, y - 2); v < math.min(height, y + 3); v++) {
      for (var u = math.max(0, x - 2); u < math.min(width, x + 3); u++) {
        each(v * width + u);
      }
    }
  }
}

/// Dónde está el producto, y lo que asoma del mesón y no va.
class _Product {
  _Product(this.left, this.top, this.right, this.bottom, this.strays);

  final int left, top, right, bottom;
  final Uint8List strays;
  int get width => right - left;
  int get height => bottom - top;
}

/// La hoja: hasta dónde llega y cuánta luz recibe en cada punto.
class _Paper {
  _Paper(this._edge, this.light);

  final _Hull _edge;
  final _Light light;

  (double, double)? rowAt(double y) => _edge.rowAt(y);

  /// A cuánto está del canto de la hoja. El borde de la foto no es canto.
  double fromEdge(double x, double y, _Grid grid) {
    var nearest = double.infinity;
    final points = _edge.points;
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      if ((a.$1 <= 0 && b.$1 <= 0) ||
          (a.$2 <= 0 && b.$2 <= 0) ||
          (a.$1 >= grid.width && b.$1 >= grid.width) ||
          (a.$2 >= grid.height && b.$2 >= grid.height)) {
        continue;
      }
      final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
      final along = dx * dx + dy * dy;
      final t = along == 0
          ? 0.0
          : (((x - a.$1) * dx + (y - a.$2) * dy) / along).clamp(0.0, 1.0);
      final u = a.$1 + dx * t - x, v = a.$2 + dy * t - y;
      nearest = math.min(nearest, math.sqrt(u * u + v * v));
    }
    return nearest;
  }
}

/// El contorno de la hoja. Vista de cualquier ángulo no tiene entradas.
class _Hull {
  _Hull(this.points);

  final List<(double, double)> points;

  static _Hull? around(List<int> cells, int width) {
    // De cada fila bastan las puntas.
    final ends = <int, (int, int)>{};
    for (final i in cells) {
      final x = i % width, y = i ~/ width;
      final row = ends[y];
      ends[y] =
          row == null ? (x, x) : (math.min(row.$1, x), math.max(row.$2, x));
    }
    final corners = <(double, double)>[
      for (final MapEntry(key: y, value: (from, to)) in ends.entries) ...[
        (from.toDouble(), y.toDouble()),
        (from.toDouble(), y + 1.0),
        (to + 1.0, y.toDouble()),
        (to + 1.0, y + 1.0),
      ],
    ]..sort(
        (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    double turn((double, double) a, (double, double) b, (double, double) c) =>
        (b.$1 - a.$1) * (c.$2 - a.$2) - (b.$2 - a.$2) * (c.$1 - a.$1);
    List<(double, double)> half(Iterable<(double, double)> from) {
      final line = <(double, double)>[];
      for (final point in from) {
        while (line.length > 1 &&
            turn(line[line.length - 2], line.last, point) <= 0) {
          line.removeLast();
        }
        line.add(point);
      }
      return line..removeLast();
    }

    final points = [...half(corners), ...half(corners.reversed)];
    return points.length < 3 ? null : _Hull(points);
  }

  /// Un poco más adentro, sin contar el borde de la foto: el canto del papel no
  /// es papel.
  _Hull inset(double by, int width, int height) {
    var x = 0.0, y = 0.0;
    for (final point in points) {
      x += point.$1;
      y += point.$2;
    }
    x /= points.length;
    y /= points.length;
    return _Hull([
      for (final (px, py) in points)
        () {
          final away = math.sqrt(math.pow(px - x, 2) + math.pow(py - y, 2));
          final keep = away <= by ? 0.0 : (away - by * 1.5) / away;
          return (
            px <= 0 || px >= width ? px : x + (px - x) * keep,
            py <= 0 || py >= height ? py : y + (py - y) * keep,
          );
        }(),
    ]);
  }

  /// De dónde a dónde llega en esa fila.
  (double, double)? rowAt(double y) {
    double? from, to;
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      if ((a.$2 <= y) == (b.$2 <= y)) continue;
      final x = a.$1 + (b.$1 - a.$1) * (y - a.$2) / (b.$2 - a.$2);
      from = from == null ? x : math.min(from, x);
      to = to == null ? x : math.max(to, x);
    }
    return from == null || to == null ? null : (from, to);
  }
}

/// La luz sobre la hoja: una superficie suave por color, que sigue a la ventana de
/// un lado y a la sombra de quien saca la foto.
class _Light {
  _Light(this._width, this._height, this._of);

  final int _width, _height;

  /// Seis números por color.
  final List<Float64List> _of;

  static void _terms(double x, double y, Float64List into) {
    into[0] = 1;
    into[1] = x;
    into[2] = y;
    into[3] = x * x;
    into[4] = x * y;
    into[5] = y * y;
  }

  void at(double x, double y, Float64List into) {
    final u = x / _width * 2 - 1, v = y / _height * 2 - 1;
    for (var c = 0; c < 3; c++) {
      final k = _of[c];
      into[c] = math.max(
          24, k[0] + u * (k[1] + k[3] * u + k[4] * v) + v * (k[2] + k[5] * v));
    }
  }

  /// Cuánto de esa luz devuelve un cuadro, en su color más oscuro y en el más
  /// claro. La hoja, uno.
  (double, double) share(_Grid grid, int i) {
    final light = _scratch;
    at(i % grid.width + .5, i ~/ grid.width + .5, light);
    var low = double.infinity, high = 0.0;
    for (var c = 0; c < 3; c++) {
      final share = grid.rgb[i * 3 + c] / light[c];
      low = math.min(low, share);
      high = math.max(high, share);
    }
    return (low, high);
  }

  static final _scratch = Float64List(3);

  static _Light? fit(_Grid grid, List<int> cells) {
    final sums = Float64List(36);
    final sides = [for (var c = 0; c < 3; c++) Float64List(6)];
    final t = Float64List(6);
    for (final i in cells) {
      _terms((i % grid.width + .5) / grid.width * 2 - 1,
          (i ~/ grid.width + .5) / grid.height * 2 - 1, t);
      for (var a = 0; a < 6; a++) {
        for (var b = 0; b < 6; b++) {
          sums[a * 6 + b] += t[a] * t[b];
        }
        for (var c = 0; c < 3; c++) {
          sides[c][a] += t[a] * grid.rgb[i * 3 + c];
        }
      }
    }
    // Un pelo de freno: con la hoja en una franja no se dispara al otro lado.
    for (var a = 3; a < 6; a++) {
      sums[a * 7] += cells.length * .002;
    }
    return _solve(sums, sides) ? _Light(grid.width, grid.height, sides) : null;
  }

  /// Seis ecuaciones, tres veces. Deja la respuesta en [sides].
  static bool _solve(Float64List sums, List<Float64List> sides) {
    for (var p = 0; p < 6; p++) {
      var best = p;
      for (var r = p + 1; r < 6; r++) {
        if (sums[r * 6 + p].abs() > sums[best * 6 + p].abs()) best = r;
      }
      if (sums[best * 6 + p].abs() < 1e-9) return false;
      for (var k = 0; k < 6 && best != p; k++) {
        final kept = sums[p * 6 + k];
        sums[p * 6 + k] = sums[best * 6 + k];
        sums[best * 6 + k] = kept;
      }
      for (final side in sides) {
        final kept = side[p];
        side[p] = side[best];
        side[best] = kept;
      }
      for (var r = 0; r < 6; r++) {
        if (r == p) continue;
        final times = sums[r * 6 + p] / sums[p * 6 + p];
        for (var k = p; k < 6; k++) {
          sums[r * 6 + k] -= times * sums[p * 6 + k];
        }
        for (final side in sides) {
          side[r] -= times * side[p];
        }
      }
    }
    for (final side in sides) {
      for (var p = 0; p < 6; p++) {
        side[p] /= sums[p * 7];
      }
    }
    return true;
  }
}
