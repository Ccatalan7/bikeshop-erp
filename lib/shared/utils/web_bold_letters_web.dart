import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Las negritas de la web.
///
/// Ahí el motor baja una sola Roboto, la normal, y dibuja las negritas
/// engordándola con el ancho de la normal: títulos y botones salían apretados
/// (2026-12-30). Son las que trae Flutter para Android (Apache 2.0), con las
/// mismas medidas, y llegan después de la primera pantalla.
Future<void> loadWebBoldLetters() async {
  try {
    final letters = FontLoader('Roboto');
    for (final weight in const ['Medium', 'Bold']) {
      letters.addFont(_read('/fonts/Roboto-$weight.ttf'));
    }
    await letters.load();
  } catch (error) {
    debugPrint('Sin las negritas de la web: $error');
  }
}

Future<ByteData> _read(String path) async {
  final answer = await http.get(Uri.base.resolve(path));
  if (answer.statusCode != 200) throw StateError('$path ${answer.statusCode}');
  return ByteData.sublistView(answer.bodyBytes);
}
