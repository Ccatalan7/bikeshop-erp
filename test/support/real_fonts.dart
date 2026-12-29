import 'dart:io';

import 'package:flutter/services.dart';

/// Letras de verdad para medir una pantalla: la fuente de las pruebas es un
/// cuadrado por letra, casi el doble de ancha, y hace desbordar lo que en la
/// app cabe. Va en un `setUpAll`.
Future<void> loadRealFonts() async {
  final loader = FontLoader('Roboto');
  for (final asset in const <String>[
    'assets/fonts/Barlow-Regular.ttf',
    'assets/fonts/Barlow-Medium.ttf',
    'assets/fonts/Barlow-SemiBold.ttf',
  ]) {
    loader.addFont(rootBundle.load(asset));
  }
  await loader.load();
  final icons =
      File('${Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk'}'
          '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final bytes = icons.readAsBytesSync();
    await (FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
  // El ícono de WhatsApp, Instagram y Facebook en un chat.
  await (FontLoader('packages/font_awesome_flutter/FontAwesomeBrands')
        ..addFont(rootBundle
            .load('packages/font_awesome_flutter/lib/fonts/fa-brands-400.ttf')))
      .load();
}
