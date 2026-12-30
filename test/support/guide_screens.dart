import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'frame_capture.dart';

/// Las pantallas de verdad que muestra una guía del ERP (`docs/guides/`).
///
/// En la suite compara lo que cada una dice con lo guardado en
/// `pantallas/<nombre>.txt`: si alguien cambia la pantalla, la guía no puede
/// quedar atrás sin que se note. Con `scripts/guides/guide.mjs screens` la
/// misma prueba saca las imágenes y guarda lo que dicen ahora.
class GuideScreens {
  const GuideScreens(this.folder);

  /// La carpeta de la guía dentro de `docs/guides/`.
  final String folder;

  static bool get _updates => Platform.environment['GUIDE_SCREENS'] == 'update';

  /// [of] recorta la imagen a esa parte, y [height], a su comienzo, si abajo
  /// no hay nada; [phone] la pone dentro de un celular.
  Future<void> screen(WidgetTester tester, String name,
      {Finder? of, double? height, bool phone = false}) async {
    if (frameCaptureDir case final dir?) {
      var part = of == null ? null : tester.getRect(of);
      if (part != null && height != null) {
        part = part.topLeft & Size(part.width, height);
      }
      await captureFrame(name);
      await tester
          .runAsync(() => _dress(File('$dir/$name.png'), part, phone: phone));
      return;
    }
    final file = File('docs/guides/$folder/pantallas/$name.txt');
    final now = '${textsOnScreen().join('\n')}\n';
    if (_updates) {
      file.createSync(recursive: true);
      file.writeAsStringSync(now);
      return;
    }
    expect(now, file.existsSync() ? file.readAsStringSync() : '',
        reason: '«$name» cambió y sale en la guía $folder: '
            '${stepsWith(folder, name).join(', ')}.\n'
            'Se corrige en la misma tarea: docs/guides/README.md, '
            '«Cuando cambia una pantalla».');
  }

  /// En qué pasos de la guía sale esa pantalla.
  static List<String> stepsWith(String folder, String screen) => [
        for (final line
            in File('docs/guides/$folder/fuente/historia.js').readAsLinesSync())
          if (line.contains('img: "$screen"'))
            RegExp('title: "([^"]*)"').firstMatch(line)?.group(1) ??
                line.trim(),
      ];
}

Future<void> _dress(File file, Rect? part, {required bool phone}) async {
  if (part == null && !phone) return;
  final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
  final image = (await codec.getNextFrame()).image;
  final scale =
      double.tryParse(Platform.environment['VINABIKE_CAPTURE_SCALE'] ?? '') ??
          1;
  final from = part == null
      ? Offset.zero & Size(image.width + 0.0, image.height + 0.0)
      : Rect.fromLTWH(part.left * scale, part.top * scale, part.width * scale,
          part.height * scale);
  final edge = phone ? 22.0 : 0.0;
  final size = Size(from.width + edge * 2, from.height + edge * 2);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final to = Offset(edge, edge) & from.size;
  if (phone) {
    canvas
      ..drawRRect(
          RRect.fromRectAndRadius(
              Offset.zero & size, const Radius.circular(76)),
          Paint()..color = const Color(0xFF080D14))
      ..clipRRect(RRect.fromRectAndRadius(to, const Radius.circular(58)));
  }
  canvas.drawImageRect(
      image, from, to, Paint()..filterQuality = FilterQuality.high);
  final dressed = await recorder
      .endRecording()
      .toImage(size.width.round(), size.height.round());
  final png = await dressed.toByteData(format: ui.ImageByteFormat.png);
  file.writeAsBytesSync(png!.buffer.asUint8List());
}

/// Lo que dice la pantalla, en el orden en que está armada y sin íconos. El
/// día, la hora, el saludo y lo que queda de un plazo cambian solos: se guardan
/// como «[día]», «[hora]», «[saludo]» y «[plazo]».
List<String> textsOnScreen() {
  final lines = <String>[];
  void add(String raw) {
    final text = raw
        .replaceAll(_icons, ' ')
        .replaceAll(_day, '[día]')
        .replaceAll(RegExp(r'\b\d{1,2}:\d{2}\b'), '[hora]')
        .replaceAll(RegExp('Buen[oa]s (días|tardes|noches)'), '[saludo]')
        .replaceAll(RegExp(r'\b\d{1,2}h( \d{1,2}m)?\b'), '[plazo]')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isNotEmpty && (lines.isEmpty || lines.last != text)) {
      lines.add(text);
    }
  }

  for (final element in find
      .byWidgetPredicate((w) => w is RichText || w is EditableText)
      .evaluate()) {
    final widget = element.widget;
    if (widget is RichText) add(widget.text.toPlainText());
    if (widget is EditableText) add('[${widget.controller.text}]');
  }
  return lines;
}

final _icons =
    RegExp('[\uE000-\uF8FF\uFFFC]|[\u{F0000}-\u{10FFFF}]', unicode: true);
final _day = RegExp(
    r'(lunes|martes|miércoles|jueves|viernes|sábado|domingo)( \d{1,2}(/\d{1,2}|'
    r' de [a-z]+)?)?|\b\d{2}/\d{2}/\d{4}\b|'
    r'\b(lun|mar|mié|jue|vie|sáb|dom) \d{1,2}\b',
    caseSensitive: false);

/// Una foto de la guía. Las de verdad no están en el repositorio, que es
/// público: `guide.mjs screens` dice dónde encontrarlas. Sin ellas va un
/// recuadro gris, que a los textos no les cambia nada.
Future<Uint8List> guidePhoto(WidgetTester tester, String name) async {
  final file = File('${Platform.environment['GUIDE_PHOTOS'] ?? ''}/$name');
  if (file.existsSync()) return file.readAsBytesSync();
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 1200, 900), Paint()..color = Colors.grey);
    final image = await recorder.endRecording().toImage(1200, 900);
    return image.toByteData(format: ui.ImageByteFormat.png);
  });
  return bytes!.buffer.asUint8List();
}

/// Lo que contestó la base para el ejemplo de la guía, guardado al lado.
Object? guideAnswer(String folder, String name) => jsonDecode(
    File('docs/guides/$folder/respuestas/$name.json').readAsStringSync());
