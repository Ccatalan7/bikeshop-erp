import 'dart:typed_data';
import 'dart:ui' as ui;

import 'bike_wheels.dart';

/// Una foto en grises y chica, ya derecha. La achica el decodificador del
/// teléfono al abrirla: 12 megapixeles decodificados en Dart toman segundos.
Future<LumaFrame?> lumaOfPhoto(Uint8List photo, {int short = 200}) async {
  // El decodificador se queda con el búfer y lo cierra él.
  final buffer = await ui.ImmutableBuffer.fromUint8List(photo);
  final codec = await ui.instantiateImageCodecWithSize(buffer,
      getTargetSize: (width, height) => width <= height
          ? ui.TargetImageSize(width: short, height: short * height ~/ width)
          : ui.TargetImageSize(width: short * width ~/ height, height: short));
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final data = await image.toByteData();
      if (data == null) return null;
      final rgba = data.buffer.asUint8List();
      final luma = Uint8List(image.width * image.height);
      for (var i = 0, p = 0; i < luma.length; i++, p += 4) {
        luma[i] = (rgba[p] * 77 + rgba[p + 1] * 150 + rgba[p + 2] * 29) >> 8;
      }
      return LumaFrame(image.width, image.height, luma);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// Las ruedas de una foto ya tomada, o nulo si no hay una bici de lado entera.
Future<WheelPair?> wheelsInPhoto(Uint8List photo) async {
  final frame = await lumaOfPhoto(photo);
  if (frame == null) return null;
  final pair = WheelFinder(frame.width, frame.height).find(frame);
  return pair != null && pair.sure ? pair : null;
}
