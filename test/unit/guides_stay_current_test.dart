import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/guides/app_guide.dart';

/// Una guía que dice algo que la app ya no dice enseña mal (dueño, 2026-12-23:
/// «que cualquier cambio en los sistemas y procesos sean actualizados en esos
/// helpers, para que la ayuda quede al día»). Lo que cada pantalla dice lo
/// compara `test/guides/`; aquí, que la guía cite lo que existe y que lo escrito
/// sea lo publicado. Cómo se corrige: docs/guides/README.md.
void main() {
  final folders = [
    for (final entry in Directory('docs/guides').listSync())
      if (entry is Directory) entry,
  ];
  String name(Directory folder) =>
      folder.uri.pathSegments.lastWhere((segment) => segment.isNotEmpty);

  test('cada botón tiene su guía, y cada guía su botón', () {
    expect(folders.map(name).toSet(),
        AppGuide.values.map((guide) => guide.folder).toSet());
    for (final guide in AppGuide.values) {
      final tests =
          Directory('test/guides/${guide.folder.replaceAll('-', '_')}');
      expect(tests.existsSync(), isTrue,
          reason: '«${guide.label}» no tiene quien mire sus pantallas');
    }
  });

  // Los botones de un mensaje de WhatsApp los toca el cliente: viven en su
  // plantilla, no en la app.
  final app = [
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart')) file.readAsStringSync(),
    File('supabase/functions/_shared/whatsapp_templates.ts').readAsStringSync(),
  ].join('\n');

  for (final folder in folders) {
    final card = jsonDecode(File('${folder.path}/guia.json').readAsStringSync())
        as Map<String, dynamic>;
    // Escrita y todavía sin publicar: no tiene enlace, y sin enlace no hay
    // botón. Lo demás se le exige igual.
    final waiting = card['publicada'] == null ? 'por publicar' : null;
    final story = File('${folder.path}/fuente/historia.js').readAsStringSync();
    final screens = {
      for (final file
          in Directory('${folder.path}/pantallas').listSync().cast<File>())
        file.uri.pathSegments.last.replaceAll('.txt', ''):
            file.readAsLinesSync(),
    };

    test('${name(folder)}: cada pantalla que muestra tiene su prueba', () {
      final shown = {
        for (final match in RegExp('img: "([^"]+)"').allMatches(story))
          match.group(1)!,
      };
      expect(screens.keys.toSet(), shown);
    });

    // Lo mismo, contado al asistente del ERP: quien le pregunta cómo se hace
    // recibe estos pasos.
    final told = File('${folder.path}/asistente.json');

    test('${name(folder)}: lo que nombra existe en la app', () {
      final said = {
        for (final match in RegExp('«([^»]+)»')
            .allMatches('$story\n${told.readAsStringSync()}'))
          match.group(1)!,
      }..removeAll((card['dichos'] as List).cast<String>());
      final everywhere = screens.values.expand((lines) => lines).toSet();
      expect([
        for (final label in said)
          if (!everywhere.any((line) => line.contains(label)) &&
              !app.contains(label))
            label,
      ], isEmpty,
          reason: 'la guía nombra botones o textos que la app no tiene');
    });

    test('${name(folder)}: lo escrito es lo publicado', () {
      final sources = [
        for (final file in Directory('${folder.path}/fuente').listSync())
          if (file is File) file,
      ]..sort((a, b) => a.path.compareTo(b.path));
      final fingerprint = sha256
          .convert([for (final file in sources) ...file.readAsBytesSync()]);
      expect('$fingerprint', card['publicada']['huella'],
          reason: 'la guía cambió y falta publicarla y anotarlo: '
              'node scripts/guides/guide.mjs published '
              '${name(folder)} <versión>');
    }, skip: waiting);

    test('${name(folder)}: el asistente la sabe como está publicada', () {
      expect(
          card['asistente'],
          {
            'version': card['publicada']['version'],
            'dia': isA<String>(),
            'huella': '${sha256.convert(told.readAsBytesSync())}',
          },
          reason: 'la guía cambió: se revisa asistente.json y se le cuenta con '
              'node scripts/guides/guide.mjs assistant ${name(folder)}');
    }, skip: waiting);
  }

  // El asistente averigua solo, con lo que la base explica de cada tabla y cada
  // cálculo. Si ahí se nombra un botón que ya no existe, manda a la gente a
  // buscarlo.
  test('lo que la base explica de un pedido web nombra botones que existen',
      () {
    final migrations = [
      for (final file in Directory('supabase/migrations').listSync())
        if (file is File && file.path.endsWith('.sql')) file,
    ]..sort((a, b) => a.path.compareTo(b.path));
    final explained = RegExp(
        r"comment on function public\.get_online_order_transfer_v1\(uuid\) is\s+'([^']+)'");
    final last = migrations.reversed
        .map((file) => explained.firstMatch(file.readAsStringSync())?.group(1))
        .nonNulls
        .first;
    final buttons = [
      for (final match in RegExp('«([^»]+)»').allMatches(last)) match.group(1)!,
    ];
    expect(buttons, contains('Confirmar pedido'));
    expect([
      for (final button in buttons)
        if (!app.contains("'$button'")) button,
    ], isEmpty);
  });
}
