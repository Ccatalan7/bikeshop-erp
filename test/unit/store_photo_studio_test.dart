import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/inventory/services/store_photo_studio.dart';

/// La foto de un producto sacada con el teléfono: con una hoja debajo queda sobre
/// blanco, entera y con su color; sin hoja, como salió. Todo dibujado aquí.
void main() {
  const width = 800, height = 600;

  /// Una pieza en el mesón, sobre una hoja si [sheet] la trae. La luz viene de la
  /// izquierda y todo tiene grano, como en una foto.
  PhotoPixels photo({
    math.Rectangle<int>? sheet = const math.Rectangle(90, 60, 620, 480),
    math.Rectangle<int>? piece = const math.Rectangle(340, 230, 120, 140),
    List<int> color = const [38, 40, 44],
    List<int> paper = const [240, 236, 226],
    double fall = .35,
    double grain = .03,
    double veins = .16,
  }) {
    final random = math.Random(7);
    final rgba = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      // La veta de la madera va a lo largo.
      final vein = math.sin(y / 5) * veins + math.sin(y / 17 + 1) * veins * .6;
      for (var x = 0; x < width; x++) {
        final at = math.Point(x, y);
        final light = 1 - fall * x / width;
        final noise = 1 + (random.nextDouble() - .5) * grain;
        final base = piece != null && piece.containsPoint(at)
            ? color
            : sheet != null && sheet.containsPoint(at)
                ? paper
                : [
                    for (final c in const [176, 160, 138])
                      (c * (1 + vein)).round()
                  ];
        final i = (y * width + x) * 4;
        for (var c = 0; c < 3; c++) {
          rgba[i + c] = (base[c] * light * noise).round().clamp(0, 255);
        }
        rgba[i + 3] = 255;
      }
    }
    return (rgba: rgba, width: width, height: height);
  }

  img.Image? clean(PhotoPixels pixels) =>
      switch (StorePhotoStudio.developPixels(pixels).clean) {
        final jpeg? => img.decodeJpg(jpeg),
        null => null,
      };

  List<int> at(img.Image image, double x, double y) {
    final p = image.getPixel(
        (x * (image.width - 1)).round(), (y * (image.height - 1)).round());
    return [p.r.toInt(), p.g.toInt(), p.b.toInt()];
  }

  bool isWhite(List<int> rgb) => rgb.every((c) => c >= 250);

  test('sobre una hoja queda en blanco, al centro y entera', () {
    final image = clean(photo())!;
    expect(image.width, image.height, reason: 'cuadrada, como las demás');
    for (final (x, y) in const [
      (.02, .02), (.98, .02), (.02, .98), (.98, .98), (.5, .02), (.02, .5) //
    ]) {
      expect(isWhite(at(image, x, y)), isTrue, reason: 'fondo en $x, $y');
    }
    // La pieza es más alta que ancha: ocupa el alto y no toca el borde.
    expect(at(image, .5, .5).every((c) => c < 70), isTrue);
    expect(at(image, .5, .1).every((c) => c < 70), isTrue);
    expect(isWhite(at(image, .5, .04)), isTrue);
  });

  test('el color sale como es, aunque la luz sea cálida y caiga', () {
    // Una pieza roja bajo una ampolleta: sobre la hoja amarillenta.
    final image =
        clean(photo(color: const [190, 40, 36], paper: const [244, 222, 180]))!;
    final [r, g, b] = at(image, .5, .5);
    expect(r, closeTo(190 / 244 * 255 / .93, 12));
    expect(g, closeTo(40 / 222 * 255 / .93, 12));
    expect(b, closeTo(36 / 180 * 255 / .93, 12));
  });

  test('la parte clara de una pieza no queda cortada', () {
    // Aluminio: apenas más oscuro que el papel, con una punta negra.
    final pixels = photo(
        piece: const math.Rectangle(300, 150, 60, 300),
        color: const [196, 194, 190]);
    for (var y = 400; y < 450; y++) {
      for (var x = 300; x < 360; x++) {
        pixels.rgba.fillRange((y * width + x) * 4, (y * width + x) * 4 + 3, 30);
      }
    }
    final image = clean(pixels)!;
    var top = 1.0;
    for (var y = 0.0; y < 1; y += .005) {
      if (!isWhite(at(image, .5, y))) {
        top = y;
        break;
      }
    }
    expect(top, inInclusiveRange(.04, .12), reason: 'entera y con su margen');
  });

  test('una hoja chica también sirve', () {
    expect(
        clean(photo(
            sheet: const math.Rectangle(260, 170, 280, 260),
            piece: const math.Rectangle(360, 260, 70, 80))),
        isNotNull);
  });

  test('sin hoja, la foto va como salió', () {
    final developed = StorePhotoStudio.developPixels(photo(sheet: null));
    expect(developed.clean, isNull);
    final plain = img.decodeJpg(developed.plain)!;
    expect((plain.width, plain.height), (width, height));
  });

  test('si se sale de la hoja no se recorta', () {
    expect(
        clean(photo(piece: const math.Rectangle(40, 230, 300, 140))), isNull);
  });

  test('una hoja vacía no es una foto', () {
    expect(clean(photo(piece: null)), isNull);
  });

  test('lo que se sube: la grande, una liviana y su huella', () async {
    final big = img.encodeJpg(img.Image(width: 1400, height: 1400)
      ..clear(img.ColorRgb8(255, 255, 255)));
    final finished = await StorePhotoStudio.finish(big);
    expect(finished.main, big);
    expect(img.decodeJpg(finished.light)!.width, 1200);
    expect(finished.fingerprint, containsPair('ar', 1.0));
  });

  testWidgets('abre una foto derecha y de un tamaño que se pueda trabajar',
      (tester) async {
    await tester.runAsync(() async {
      // Un teléfono guarda la foto acostada y dice cómo girarla.
      final lying = img.Image(width: 2400, height: 1600)
        ..clear(img.ColorRgb8(200, 40, 40));
      img.fillRect(lying,
          x1: 0, y1: 0, x2: 400, y2: 1599, color: img.ColorRgb8(20, 20, 200));
      lying.exif.imageIfd.orientation = 6;
      final pixels = await StorePhotoStudio.open(img.encodeJpg(lying));
      expect((pixels.width, pixels.height), (1200, 1800));
      expect(pixels.rgba[2], greaterThan(150), reason: 'lo azul queda arriba');
    });
  });
}
