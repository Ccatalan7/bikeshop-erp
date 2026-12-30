import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Un comprobante inventado, del porte de un pantallazo: sólo para ver su
/// miniatura.
Uint8List receiptPicture() {
  final page = img.Image(width: 270, height: 585);
  img.fill(page, color: img.ColorRgb8(255, 255, 255));
  img.fillRect(page,
      x1: 0, y1: 0, x2: 270, y2: 96, color: img.ColorRgb8(38, 70, 160));
  img.fillCircle(page,
      x: 135, y: 150, radius: 26, color: img.ColorRgb8(56, 158, 92));
  void bar(int y, int width, int shade, [int height = 10]) => img.fillRect(page,
      x1: (270 - width) ~/ 2,
      y1: y,
      x2: (270 + width) ~/ 2,
      y2: y + height,
      color: img.ColorRgb8(shade, shade, shade));
  bar(200, 170, 60, 14);
  bar(232, 120, 40, 22);
  for (var line = 0; line < 6; line++) {
    bar(292 + line * 40, 210, line.isEven ? 205 : 225);
  }
  return img.encodePng(page);
}
