import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reading.dart';

/// El lector que la app inyecta en la tienda de un proveedor
/// (`assets/browser/supplier_store_reader.js`, R-81, 2026-12-13).
///
/// Si el archivo no viaja en la app, no compila o deja de exponer lo que
/// `SupplierStoreBrowserReader` llama, ninguna lectura falla con ruido: el
/// lector nunca lanza, y todas las tiendas pasan a decir «ilegible». Estas
/// guardias miran el archivo y a quien lo llama.
void main() {
  const assetPath = 'assets/browser/supplier_store_reader.js';
  const readerPath = 'lib/shared/services/supplier_store_browser_reader.dart';

  late String asset;
  late String reader;

  setUpAll(() {
    asset = File(assetPath).readAsStringSync();
    reader = File(readerPath).readAsStringSync();
  });

  test('viaja en la app: está declarado en pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- $assetPath'));
    expect(reader, contains("'$assetPath'"));
  });

  test('es ASCII puro: un escape pegado como carácter no se ve en el diff', () {
    // El 2026-12-13 la herramienta que escribe archivos convirtió el rango
    // de marcas combinantes de una expresión regular en los caracteres
    // mismos. El archivo se veía igual y el rango ya no era el que decía.
    final lines = asset.split('\n');
    final offending = <String>[
      for (var index = 0; index < lines.length; index++)
        if (lines[index].codeUnits.any((unit) => unit > 0x7e || unit == 0x7f))
          'línea ${index + 1}',
    ];
    expect(offending, isEmpty);
  });

  test('cada lectura viaja con la versión de este archivo', () {
    // El servidor sólo da por cierto un «no tiene» de una versión que lo
    // comprueba (`SUPPLIER_READER_THAT_CHECKS`): un número que no es el del
    // archivo le haría creer a un lector lo que no hace, o desconfiar de uno
    // bueno.
    final version =
        RegExp(r"const VERSION = '([^']+)';").firstMatch(asset)?.group(1);
    expect(supplierStoreReaderVersion, version);
    expect(supplierStoreReaderVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    expect(
      File('lib/modules/ai_assistant/services/'
              'ai_supplier_store_browser_tool.dart')
          .readAsStringSync(),
      contains("'p_reader_version': supplierStoreReaderVersion"),
    );
  });

  test('expone lo que el lector de la app llama', () {
    final exposed = RegExp(
      r'globalThis\.__vinabikeStoreReader\s*=\s*\{([^}]*)\}',
    ).firstMatch(asset);
    expect(exposed, isNotNull);
    final names = exposed!
        .group(1)!
        .split(',')
        .map((entry) => entry.split(':').first.trim())
        .where((entry) => entry.isNotEmpty)
        .toSet();

    final called = <String>{
      // `_readerCall(page, 'detect()')`.
      for (final match
          in RegExp(r"_readerCall\(\s*page,\s*'(\w+)\(").allMatches(reader))
        match.group(1)!,
      // `globalThis.__vinabikeStoreReader.readApi(kind, query)`.
      for (final match in RegExp(
        r'__vinabikeStoreReader\.(\w+)\(',
      ).allMatches(reader))
        match.group(1)!,
    };

    expect(called, isNotEmpty);
    expect(names, containsAll(called));
    for (final name in called) {
      expect(
        asset,
        matches(RegExp('(?:async\\s+)?function\\s+$name\\s*\\(')),
        reason: '$name no está definida en el archivo',
      );
    }
  });

  test('lo que pide a la tienda nunca sale de la caché del navegador', () {
    // «Revisa ahora» no puede contestar con una respuesta guardada, y la
    // misma dirección contesta otro precio según la sesión.
    final fetches = RegExp(r'\bfetch\(').allMatches(asset).length;
    final uncached = RegExp(r"cache: 'no-store'").allMatches(asset).length;
    expect(fetches, greaterThan(0));
    expect(uncached, fetches);
  });

  test('compila como JavaScript', () {
    final ProcessResult result;
    try {
      result = Process.runSync('node', <String>['--check', assetPath]);
    } on ProcessException {
      markTestSkipped('node no está instalado en este equipo');
      return;
    }
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });

  test('sus reglas que no miran la página pasan con los casos reales', () {
    // Precio, stock, «sin resultados», el buscador de una tienda Odoo y las
    // conexiones de WooCommerce y PrestaShop: corren en Node, sin navegador.
    const rulesTest = 'test/scripts/supplier_store_reader_rules_test.mjs';
    expect(File(rulesTest).existsSync(), isTrue);
    final ProcessResult result;
    try {
      result = Process.runSync('node', <String>[rulesTest]);
    } on ProcessException {
      markTestSkipped('node no está instalado en este equipo');
      return;
    }
    expect(
      result.exitCode,
      0,
      reason: '${result.stdout}\n${result.stderr}',
    );
  });

  test('sus tarjetas se leen en un navegador de verdad', () {
    // Precios con y sin signo, el tachado, la misma lista dos veces y la que
    // sigue en otra página. Sin `playwright-core` o sin Chrome no se puede.
    const pageTest = 'test/scripts/supplier_store_reader_page_test.mjs';
    expect(File(pageTest).existsSync(), isTrue);
    final ProcessResult result;
    try {
      result = Process.runSync('node', <String>[pageTest]);
    } on ProcessException {
      markTestSkipped('node no está instalado en este equipo');
      return;
    }
    if (result.exitCode == 77) {
      markTestSkipped('sin playwright-core o sin Google Chrome');
      return;
    }
    expect(
      result.exitCode,
      0,
      reason: '${result.stdout}\n${result.stderr}',
    );
  });
}
