import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/navigation/settings_destinations.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_destination_names.dart';
import 'package:vinabike_erp/shared/utils/bike_finder_search.dart';

/// Renombrar una pantalla no puede romper la búsqueda en silencio.
///
/// El 2026-10 «Facturas de compra» pasó a llamarse «Documentos de compra» y
/// escribir el nombre de siempre dejó de encontrarla. Esta prueba lee los
/// títulos del menú (`lib/shared/widgets/main_layout.dart`) y los compara con
/// los guardados: si uno cambió, el anterior tiene que quedar entre los otros
/// nombres de esa ruta (`kGlobalSearchDestinationNames`), y después se
/// actualiza la foto (`kGlobalSearchMenuTitlesSnapshot`).
void main() {
  final source = File('lib/shared/widgets/main_layout.dart').readAsStringSync();
  final current = <String, String>{
    for (final match in RegExp(
      r"MenuSubItem\(\s*(?:icon:[^,]+,\s*)?title:\s*'([^']+)',\s*route:\s*'([^']+)'",
    ).allMatches(source))
      match.group(2)!: match.group(1)!,
    for (final section in kSettingsSections)
      for (final page in section.pages) page.route: page.title,
  };

  test('el menú se lee', () {
    expect(current.length, greaterThan(40));
  });

  for (final entry in kGlobalSearchMenuTitlesSnapshot.entries) {
    test('«${entry.value}» (${entry.key}) sigue encontrándose', () {
      final title = current[entry.key];
      if (title == null || title == entry.value) return;
      final others = <String>{
        for (final name
            in kGlobalSearchDestinationNames[entry.key] ?? const <String>[])
          normalizeBikeFinderSearch(name),
      };
      expect(
        others.contains(normalizeBikeFinderSearch(entry.value)),
        isTrue,
        reason: '«${entry.value}» ahora se llama «$title». Agrega '
            '«${entry.value}» a kGlobalSearchDestinationNames[${entry.key}] '
            'y actualiza kGlobalSearchMenuTitlesSnapshot.',
      );
    });
  }

  test('ningún otro nombre es el título de otra pantalla', () {
    final titles = <String, String>{
      for (final entry in current.entries)
        normalizeBikeFinderSearch(entry.value): entry.key,
    };
    for (final entry in kGlobalSearchDestinationNames.entries) {
      for (final name in entry.value) {
        final owner = titles[normalizeBikeFinderSearch(name)];
        // «WhatsApp» es la mensajería y también una página de Configuración: el
        // buscador pone el panel primero.
        final panelBeforeItsSettings = entry.key.startsWith('tool:') &&
            owner != null &&
            owner.startsWith('/settings/');
        expect(
          owner == null || owner == entry.key || panelBeforeItsSettings,
          isTrue,
          reason: '«$name» es el título de $owner, no de ${entry.key}.',
        );
      }
    }
  });
}
