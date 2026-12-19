import 'package:flutter/material.dart';

import '../utils/row_search.dart';

/// En DropdownMenu el filtro y el resaltado de teclado son independientes.
/// Usar el mismo criterio evita que Enter seleccione otra opción.
List<DropdownMenuEntry<T>> filterDropdownRows<T>(
  List<DropdownMenuEntry<T>> entries,
  String query,
) {
  final search = RowSearch(query);
  if (search.isEmpty) return entries;
  return entries
      .where((e) => search.matches([e.label]))
      .toList(growable: false);
}

int? highlightDropdownRow<T>(
  List<DropdownMenuEntry<T>> entries,
  String query,
) {
  final search = RowSearch(query);
  if (search.isEmpty) return null;
  final index =
      entries.indexWhere((e) => e.enabled && search.matches([e.label]));
  return index < 0 ? null : index;
}
