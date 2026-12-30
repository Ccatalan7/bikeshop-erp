import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// El JPEG que arma el navegador, en su propio hilo. Nulo si no pudo.
Future<Uint8List?> browserJpeg(
    Uint8List rgba, int width, int height, int quality) async {
  final canvas = web.HTMLCanvasElement()
    ..width = width
    ..height = height;
  try {
    final points =
        rgba.buffer.asUint8ClampedList(rgba.offsetInBytes, rgba.length);
    (canvas.getContext('2d') as web.CanvasRenderingContext2D)
        .putImageData(web.ImageData(points.toJS, width, height.toJS), 0, 0);
    final ready = Completer<web.Blob?>();
    canvas.toBlob(((web.Blob? blob) => ready.complete(blob)).toJS, 'image/jpeg',
        (quality / 100).toJS);
    final blob = await ready.future;
    if (blob == null) return null;
    return (await blob.arrayBuffer().toDart).toDart.asUint8List();
  } catch (_) {
    return null;
  } finally {
    // Safari guarda el lienzo un buen rato: así suelta su memoria al tiro.
    canvas
      ..width = 0
      ..height = 0;
  }
}
