import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'jpeg_bytes_stub.dart'
    if (dart.library.js_interop) 'jpeg_bytes_web.dart';

/// Un JPEG de estos puntos (RGBA, sin transparencia), sin parar la pantalla.
///
/// En la app se hace aparte (`compute`). En la web no hay otro hilo y `compute`
/// corre en el mismo: comprimir las ocho fotos de una bici ingresada lo ocupaba
/// unos 3 segundos (2026-12-30). Ahí lo hace el navegador.
Future<Uint8List> jpegBytes(Uint8List rgba, int width, int height,
        {int quality = 88}) async =>
    await browserJpeg(rgba, width, height, quality) ??
    await compute(_encode, (rgba, width, height, quality));

Uint8List _encode((Uint8List, int, int, int) photo) => img.encodeJpg(
    img.Image.fromBytes(
        width: photo.$2,
        height: photo.$3,
        bytes: photo.$1.buffer,
        numChannels: 4),
    quality: photo.$4);
