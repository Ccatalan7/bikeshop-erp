// Mira cómo ve las ruedas el teléfono en una foto o en una carpeta de fotos.
//
//   .fvm/flutter_sdk/bin/dart run tool/bike_wheels/look.dart <foto|carpeta> <carpeta de salida>
//
// Escribe cada foto con los dos círculos encima y dice el puntaje, el tamaño y la demora.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/bikeshop/services/bike_wheels.dart';

LumaFrame small(img.Image photo, {int side = 200}) {
  final k = side / math.min(photo.width, photo.height);
  final s = img.copyResize(photo,
      width: (photo.width * k).round(),
      height: (photo.height * k).round(),
      interpolation: img.Interpolation.average);
  final luma = Uint8List(s.width * s.height);
  for (final p in s) {
    luma[p.y * s.width + p.x] = p.luminance.round().clamp(0, 255);
  }
  return LumaFrame(s.width, s.height, luma);
}

void main(List<String> args) {
  final source = args[0], out = Directory(args[1])..createSync(recursive: true);
  final files = FileSystemEntity.isDirectorySync(source)
      ? (Directory(source).listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
      : [File(source)];
  for (final file in files) {
    final photo = img.decodeImage(file.readAsBytesSync());
    if (photo == null) continue;
    final frame = small(img.bakeOrientation(photo));
    final finder = WheelFinder(frame.width, frame.height);
    finder.find(frame);
    final clock = Stopwatch()..start();
    final pair = finder.find(frame);
    clock.stop();
    final name = file.uri.pathSegments.last;
    stdout.writeln('${name.padRight(38)} ${frame.width}x${frame.height} '
        '${pair == null ? 'NADA' : '${pair.sure ? 'BICI ' : 'poco '} ${pair.score.toStringAsFixed(2)}  borde ${pair.rim.toStringAsFixed(2)}  entre ruedas ${pair.span.toStringAsFixed(2)}  radio ${pair.radius.toStringAsFixed(2)}  giro ${pair.tilt.toStringAsFixed(1)}'}'
        '  ${clock.elapsedMilliseconds} ms');
    final view = img.copyResize(img.bakeOrientation(photo), width: 700);
    if (pair != null) {
      final color =
          pair.sure ? img.ColorRgb8(0, 255, 90) : img.ColorRgb8(255, 80, 0);
      for (final w in [pair.left, pair.right]) {
        for (var k = -1; k <= 1; k++) {
          img.drawCircle(view,
              x: (w.x * 700).round(),
              y: (w.y * 700).round(),
              radius: (w.r * 700).round() + k,
              color: color);
        }
        img.fillCircle(view,
            x: (w.x * 700).round(),
            y: (w.y * 700).round(),
            radius: 4,
            color: color);
      }
    }
    File('${out.path}/${name.split('.').first}.jpg')
        .writeAsBytesSync(img.encodeJpg(view, quality: 85));
  }
}
