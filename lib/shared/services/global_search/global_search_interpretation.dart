import 'package:flutter/material.dart';

import 'global_search_engine.dart';
import 'global_search_entry.dart';
import 'global_search_query.dart';

/// Lo que Claude leyó en una búsqueda que el buscador no entendió
/// (`global-search-interpret`, 2026-12-18).
///
/// Nunca abre ni filtra nada por su cuenta: son a lo más dos filas que la
/// persona elige con Enter. Una pantalla del catálogo que esa persona ve, o
/// una búsqueda escrita en la gramática del buscador («gastos arriendo
/// diciembre») que, al elegirla, queda escrita en el campo y la contesta el
/// motor de siempre.
@immutable
class GlobalSearchInterpretation {
  const GlobalSearchInterpretation({
    required this.text,
    this.destinationKey,
    this.destinationConfident = false,
    this.searchText,
    this.searchConfident = false,
  });

  /// Lo que se escribió.
  final String text;

  /// El id de un destino del catálogo que se mandó.
  final String? destinationKey;
  final bool destinationConfident;

  /// La búsqueda, escrita como la entiende el buscador.
  final String? searchText;
  final bool searchConfident;
}

/// La etiqueta de una fila que propuso Claude.
const String kGlobalSearchInterpretedLabel = 'Interpretado con IA';

/// Una fila que propuso Claude: una pantalla, o una búsqueda para escribir.
@immutable
class GlobalSearchSuggestion {
  GlobalSearchSuggestion.destination(
    GlobalSearchEntry this.destination, {
    required this.confident,
  })  : searchText = null,
        display = GlobalSearchEntry(
          kind: destination.kind,
          id: 'ai:${destination.id}',
          title: destination.title,
          route: destination.route,
          subtitle: <String>[
            if (destination.subtitle case final String subtitle
                when subtitle.isNotEmpty)
              subtitle,
            kGlobalSearchInterpretedLabel,
          ].join(' · '),
          icon: Icons.auto_awesome_rounded,
        );

  GlobalSearchSuggestion.search(
    String this.searchText, {
    required this.confident,
  })  : destination = null,
        display = GlobalSearchEntry(
          kind: GlobalSearchKind.action,
          id: 'ai:search:$searchText',
          title: searchText,
          route: '',
          subtitle: kGlobalSearchInterpretedLabel,
          icon: Icons.auto_awesome_rounded,
        );

  final GlobalSearchEntry? destination;
  final String? searchText;
  final bool confident;

  /// Cómo se dibuja: como cualquier fila, con la chispa del asistente.
  final GlobalSearchEntry display;

  String get key => display.id;
}

/// ¿Vale la pena preguntarle a Claude por lo escrito?
///
/// Sólo una frase —dos palabras o más— que el buscador no contestó con nada
/// mejor que un parecido. Una sola palabra mal escrita la resuelve la
/// tolerancia del motor, y lo que tiene forma de dato (RUT, teléfono, monto,
/// número de documento, correo) se busca como dato, no se interpreta: ni
/// siquiera sale del equipo hacia Claude.
bool globalSearchDeservesInterpretation(
  GlobalSearchQuery query,
  GlobalSearchOutcome outcome,
) {
  final normalized = query.normalized;
  if (normalized.length < 6) return false;
  if (normalized.split(' ').where((word) => word.isNotEmpty).length < 2) {
    return false;
  }
  if (normalized.startsWith('/')) return false;
  if (query.rut != null ||
      query.phone != null ||
      query.amount != null ||
      query.documentNumber != null) {
    return false;
  }
  // Un dato dentro de una frase también: un RUT, un teléfono o un número
  // largo traen seis dígitos o más; un correo, su arroba; un monto, su signo.
  final raw = query.raw;
  if (RegExp(r'\d').allMatches(raw).length >= 6 ||
      raw.contains('@') ||
      raw.contains(r'$')) {
    return false;
  }
  final results = outcome.flattened;
  return results.isEmpty || results.first.tier == GlobalSearchTier.tolerant;
}

/// La forma de la clave que acepta `global-search-interpret`.
final RegExp _catalogKey = RegExp(r'^(?:menu|action|tool):[\w/:.?=&-]{1,150}$');

String? _bounded(String? value, int max) {
  if (value == null) return null;
  final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || text.length > max) return null;
  return text;
}

/// El catálogo que se le manda a Claude: los destinos que **esta persona** ve
/// (su menú, sus paneles y sus acciones), en el orden de su menú. Lo que no
/// tiene la forma que el servidor acepta se queda afuera, para que una sola
/// fila rara no anule la pregunta.
List<Map<String, Object?>> globalSearchInterpretCatalog(
  List<GlobalSearchEntry> entries,
) {
  final catalog = <Map<String, Object?>>[];
  final seen = <String>{};
  for (final entry in entries) {
    if (entry.fromServer) continue;
    if (entry.kind != GlobalSearchKind.menu &&
        entry.kind != GlobalSearchKind.action) {
      continue;
    }
    if (!_catalogKey.hasMatch(entry.id) || !seen.add(entry.id)) continue;
    final title = _bounded(entry.title, 120);
    if (title == null) continue;
    final module = _bounded(entry.subtitle, 80);
    final names = <String>[
      for (final name in entry.names.skip(1))
        if (_bounded(name, 80) case final String value) value,
    ].take(12).toList();
    catalog.add(<String, Object?>{
      'key': entry.id,
      'title': title,
      if (module != null) 'module': module,
      if (names.isNotEmpty) 'names': names,
    });
    if (catalog.length >= 320) break;
  }
  return catalog;
}

/// Lee la respuesta de `global-search-interpret`. Cualquier cosa sin forma es
/// «no hay lectura»: el buscador sigue con lo suyo.
GlobalSearchInterpretation? parseGlobalSearchInterpretation(
  String text,
  dynamic data,
) {
  if (data is! Map || data['ok'] != true) return null;
  final interpretation = data['interpretation'];
  if (interpretation is! Map) return null;

  String? destinationKey;
  var destinationConfident = false;
  final destination = interpretation['destination'];
  if (destination is Map && destination['key'] is String) {
    destinationKey = destination['key'] as String;
    destinationConfident = destination['confidence'] == 'alta';
  }

  String? searchText;
  var searchConfident = false;
  final search = interpretation['search'];
  if (search is Map && search['text'] is String) {
    final value = (search['text'] as String).trim();
    if (value.isNotEmpty && value.length <= 80) {
      searchText = value;
      searchConfident = search['confidence'] == 'alta';
    }
  }

  if (destinationKey == null && searchText == null) return null;
  return GlobalSearchInterpretation(
    text: text.trim(),
    destinationKey: destinationKey,
    destinationConfident: destinationConfident,
    searchText: searchText,
    searchConfident: searchConfident,
  );
}
