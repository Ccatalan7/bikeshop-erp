import 'dart:typed_data';
import 'dart:ui' as ui;

/// The same photo, in a format `package:image` reads right: ask for it
/// before handing uploaded bytes to `img.decodeImage`.
///
/// That package gets the transparency of some WebP wrong and says nothing
/// (4.5.4, and still 4.13.1): the home showed a bicycle broken for three
/// days because of it (2026-12-11 to 14). So the engine, which draws them on
/// the screen, reads a WebP, and its pixels travel as a PNG. Any other
/// format, a WebP that moves and one the engine refuses come back as they
/// were.
///
/// The engine reads only on the main isolate: before `compute`, not inside.
Future<Uint8List> readableImageBytes(Uint8List bytes) async {
  if (bytes.length < 12 || String.fromCharCodes(bytes, 8, 12) != 'WEBP') {
    return bytes;
  }
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    if (codec.frameCount != 1) return bytes;
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png == null ? bytes : Uint8List.sublistView(png);
  } on Object {
    return bytes;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}
