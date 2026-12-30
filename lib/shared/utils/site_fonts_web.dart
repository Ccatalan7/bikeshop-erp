import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Oswald y Barlow, las letras del sitio, que también llevan la ficha de una
/// bici y la de un cliente.
///
/// El motor de Flutter baja antes de la primera pantalla todas las letras que
/// nombra `FontManifest.json`. En el ERP web éstas no van ahí
/// (`scripts/erp_web/finish_build.py`): eran 0,3 MB que esperaba todo el que
/// entra. Llegan con el primer pedazo del programa que las usa.
Future<void> loadSiteFonts() => _loading ??= _load();

Future<void>? _loading;

const _fonts = {
  'Oswald': ['Oswald-wght'],
  'Barlow': [
    'Barlow-Regular',
    'Barlow-Medium',
    'Barlow-SemiBold',
    'Barlow-Bold',
    'Barlow-ExtraBold',
  ],
};

Future<void> _load() async {
  try {
    await Future.wait([
      for (final MapEntry(key: family, value: files) in _fonts.entries)
        _loadFamily(family, files),
    ]);
  } catch (error) {
    // Sin ellas el texto sale con la letra del ERP; la próxima vez se intenta.
    _loading = null;
    debugPrint('Sin las letras del sitio: $error');
  }
}

Future<void> _loadFamily(String family, List<String> files) {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
  }
  return loader.load();
}
