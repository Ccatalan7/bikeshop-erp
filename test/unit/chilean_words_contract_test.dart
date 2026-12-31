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
    // Las preguntas de «Configurar» como quedaron en las líneas de antes.
    'lib/modules/bikeshop/config/service_questions_before.dart',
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

  // Lo que se le escapa a quien programa: la pantalla de servicios explicaba el
  // «backbone» y la «verdad upstream», y lo contestado salía en la factura como
  // «Pinones traseros» y «Danio severo» (2026-12-30).
  final careless = RegExp(
      '(?<![\\wáéíóúñÁÉÍÓÚÑ/_.-])(backbone|upstream|downstream|derailleur|'
      'auditables?|auditad[oa]s?|idempotente|trazabilidad|trazables?|'
      '[a-zñ]+cion|pinon|pinones|danio|corrosion|suspension|transmision|'
      'tension|sesion|sintomas?|telefono|codigo|numero|valvulas?|diametro|'
      'categorias?|paginas?|ultim[oa]s?|tambien|todavia|modulo|liquido|'
      'aspero|guias?|estandar|garantia|miercoles|sabado|razon|pais|boton|'
      'hidraulic[oa]s?|mecanic[oa]s?|encontro)'
      '(?![\\wáéíóúñÁÉÍÓÚÑ_/(\\[:=-]|\\.[a-z])',
      caseSensitive: false);
  // Al equipo no se le habla de usted.
  final formal = RegExp(r'(?<![\wáéíóúñ])(Seleccione|Ingrese|Escriba|Elija|'
      r'Presione|Verifique|Intente|Revise|Consulte|Guarde|Mueva|usted|'
      r'(?:[Pp]or favor,? )(?:seleccione|ingrese|intente|confirme|configure))'
      r'(?![\wáéíóúñ])');

  // Opciones guardadas así en las fichas: cambiarlas es cambiar el dato.
  const stored = {
    'Friccion / universal',
    'Friccion/universal',
    'Generico compatible',
    'Universal / generico',
    'Derailleur',
  };

  Iterable<String> carelessIn(String path, String source) sync* {
    for (final (index, line) in source.split('\n').indexed) {
      if (line.trimLeft().startsWith(RegExp(r'//|\*')) ||
          line.contains(RegExp(r'RegExp|contains\(|print\(|log\('))) {
        continue;
      }
      for (final match in literal.allMatches(line)) {
        final text = match.group(1) ?? match.group(2) ?? '';
        if ((text.contains(' ') || text.startsWith(RegExp('[A-Z]'))) &&
            !stored.contains(text) &&
            // GARANTIA y APROBACION son estados de la base.
            text != text.toUpperCase() &&
            (careless.hasMatch(text.replaceAll(notRead, '')) ||
                formal.hasMatch(text) ||
                text.startsWith('DEBUG'))) {
          yield '$path:${index + 1} «$text»';
        }
      }
    }
  }

  test('ningún texto a la vista habla como programador ni pierde las tildes',
      () {
    // Lo que alguien escribe o busca, sin tildes a propósito, y las bicis de
    // prueba de la tabla de trabajos.
    const typed = {
      ...reads,
      'lib/modules/bikeshop/config/brake_canonical_data.dart',
      'lib/modules/bikeshop/pages/pegas_table_page.dart',
      'lib/modules/bikeshop/services/bike_search.dart',
      'lib/modules/bikeshop/services/job_line_systems.dart',
      'lib/modules/hr/services/payroll_bank_statement_parser.dart',
      'lib/modules/inventory/services/product_import_service.dart',
      'lib/modules/inventory/utils/product_spec_persistence_utils.dart',
      'lib/modules/inventory/widgets/bulk_product_edit_dialog.dart',
      'lib/modules/mail/work/mail_reply_drafter.dart',
      'lib/modules/messaging/widgets/chat_window.dart',
      'lib/shared/services/invoice_parser_service.dart',
      'lib/shared/services/quick_expense_receipt_parser.dart',
      'lib/shared/services/stock_cart_purchase.dart',
      'lib/shared/services/global_search/global_search_index.dart',
      'packages/vinabike_public_core/lib/public_store/documents/workshop_paper.dart',
    };
    final wrong = [
      for (final root in ['lib', 'packages', 'services'])
        for (final file in Directory(root).listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              !file.path.contains('/test/') &&
              !file.path.contains('/.dart_tool/') &&
              !file.path.contains('/build/') &&
              !typed.contains(file.path))
            ...carelessIn(file.path, file.readAsStringSync()),
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
    expect(carelessIn('x', "label: 'Pinones traseros',"), hasLength(1));
    expect(carelessIn('x', "'Miercoles',"), hasLength(1));
    // El selector de bicicleta de una factura mostraba esto (2026-12-30).
    expect(carelessIn('x', "hint = 'DEBUG: Init state';"), hasLength(1));
    expect(carelessIn('x', "Text('Por favor ingrese un monto')"), hasLength(1));
    expect(carelessIn('x', "'Se envía cuando vuelva la conexión'"), isEmpty);
    expect(carelessIn('x', "title: 'Mapa del backbone',"), hasLength(1));
    expect(carelessIn('x', "'Emite documentos auditables.'"), hasLength(1));
    expect(carelessIn('x', "'pinon' => 'Piñón de 9',"), isEmpty);
    expect(carelessIn('x', "'Piñones traseros'"), isEmpty);
  });

  test('distingue lo que se ve de una clave', () {
    expect(foreign('x', "label: 'Pastillas / zapatas',"), hasLength(1));
    expect(foreign('x', "title: 'Pedalier',"), hasLength(1));
    expect(foreign('x', "'pedalier' => 'motor',"), isEmpty);
    expect(foreign('x', "// el pedalier va aquí"), isEmpty);
    expect(foreign('x', "'Patines de freno'"), isEmpty);
  });
}
