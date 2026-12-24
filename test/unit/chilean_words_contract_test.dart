import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Lo que se lee en el ERP, la tienda y los documentos se escribe como se
/// habla en un taller chileno (dueño, 2026-12-23: «deja de usar lenguaje que no
/// se usa en chile», por «zapatas»; lo había corregido el 2026-10-24 y volvió).
/// La lista y su medición: docs/wiki/compatibilidad/paginas/palabras-del-taller.md.
void main() {
  const chilean = {
    'zapata': 'patín',
    'pedalier': 'motor',
    'manillar': 'manubrio',
    'sillín': 'asiento',
    'sillin': 'asiento',
    'descarrilador': 'cambio o desviador',
    'guardabarro': 'tapabarro',
    'balata': 'patín o pastilla',
    'cazoleta': 'taza o cubeta',
    'latiguillo': 'manguera',
    'arandela': 'golilla',
    'bidón': 'caramayola',
    'bidon': 'caramayola',
    'portabidón': 'portabotella',
    'casquillo': 'reducción',
    'rotor': 'disco',
    'headset': 'dirección',
    'freehub': 'núcleo',
    'driver': 'núcleo',
  };
  // En BMX sí se dice driver. Lo que va entre llaves es código.
  final notRead = RegExp(r'\$\{[^}]*\}|\$\w+|driver BMX|BMX \(?driver\)?',
      caseSensitive: false);
  // Aquí la palabra de afuera es un dato: lo que escribe un proveedor de otro
  // país o lo que alguien busca, no lo que mostramos.
  const reads = {
    'lib/modules/inventory/services/product_identity/bike_part_taxonomy.dart',
    'lib/modules/inventory/services/product_identity/product_category_resolver.dart',
    'lib/modules/inventory/services/product_identity/product_identity_extractor.dart',
    'lib/modules/inventory/services/product_catalog_semantic_resolver.dart',
    'lib/shared/widgets/ocr_upload_widget.dart',
    'lib/modules/ai_assistant/services/ai_service.dart',
  };
  final word = RegExp(
      '(?<![\\wáéíóúñ/_.-])(${chilean.keys.join('|')})(?:e?s)?(?![\\wáéíóúñ_-])',
      caseSensitive: false);
  final literal = RegExp(r"'((?:[^'\\]|\\.)*)'" '|' r'"((?:[^"\\]|\\.)*)"');

  Iterable<String> foreign(String path, String source) sync* {
    var number = 0;
    for (final line in source.split('\n')) {
      number++;
      final code = line.trimLeft();
      if (code.startsWith('//') || code.startsWith('*')) continue;
      for (final match in literal.allMatches(line)) {
        final text = match.group(1) ?? match.group(2) ?? '';
        // Una clave o un término suelto en minúsculas no es un texto a la vista.
        if (!text.contains(' ') && !text.startsWith(RegExp('[A-ZÁÉÍÓÚÑ]'))) {
          continue;
        }
        final found = word
            .firstMatch(text.replaceAll(notRead, ''))
            ?.group(1)
            ?.toLowerCase();
        if (found != null) {
          yield '$path:$number «$text»: se dice ${chilean[found]}';
        }
      }
    }
  }

  test('ningún texto a la vista usa palabras que no se usan en Chile', () {
    final wrong = [
      for (final root in ['lib', 'packages', 'services'])
        for (final file in Directory(root).listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              !file.path.contains('/test/') &&
              !file.path.contains('/.dart_tool/') &&
              !file.path.contains('/build/') &&
              !reads.contains(file.path))
            ...foreign(file.path, file.readAsStringSync()),
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('distingue lo que se ve de una clave', () {
    expect(foreign('x', "label: 'Pastillas / zapatas',"), hasLength(1));
    expect(foreign('x', "title: 'Pedalier',"), hasLength(1));
    expect(foreign('x', "'pedalier' => 'motor',"), isEmpty);
    expect(foreign('x', "// el pedalier va aquí"), isEmpty);
    expect(foreign('x', "'Patines de freno'"), isEmpty);
  });
}
