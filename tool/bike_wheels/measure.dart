// Mide qué tan separadas quedan las bicis de lo que no lo es, foto por foto.
//
//   .fvm/flutter_sdk/bin/dart run tool/bike_wheels/measure.dart <carpeta con bicis> <carpeta sin bicis>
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
  for (final (i, folder) in args.indexed) {
    stdout.writeln(i == 0 ? 'CON BICI' : 'SIN BICI');
    final files = Directory(folder).listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final photo = img.decodeImage(file.readAsBytesSync());
      if (photo == null) continue;
      final frame = small(img.bakeOrientation(photo));
      final pair = WheelFinder(frame.width, frame.height).find(frame);
      stdout.writeln('${file.uri.pathSegments.last.padRight(34)}'
          '${pair == null ? 'nada' : '${pair.score.toStringAsFixed(2).padLeft(6)}  borde ${pair.rim.toStringAsFixed(2)}  entre ${pair.span.toStringAsFixed(2)}'}');
    }
  }
}
