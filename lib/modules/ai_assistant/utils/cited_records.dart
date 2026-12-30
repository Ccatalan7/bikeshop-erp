import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../shared/services/workspace_manager.dart';
import '../models/ai_assistant_reference.dart';

// Citar un registro con «#», igual en el asistente y en el chat del equipo: qué
// parte de lo escrito lo está buscando, cuáles están abiertos y cómo se abre.

/// Un número completo y la frase que sigue: «764 está», «PG-764 quedó». Ya no se
/// está eligiendo. «700 x 25» es una medida y se sigue buscando.
final RegExp _numberThenPhrase = RegExp(
  r'^(?:[A-Za-z]{2,4}[ -]?)?\d{3,}\s+(?![xX](?:\s|\d|$))\S',
);

/// Lo que hay entre un «#» y el cursor, y lo escrito antes de él; null si no se
/// está citando. El «#» abre una palabra: «C#» o «a#1» no cuentan. [isPiece]
/// dice qué carácter es una cita ya puesta.
({int start, String query, String before})? openCitationIn(
  TextEditingValue value, {
  bool Function(int unit)? isPiece,
}) {
  final caret = value.selection;
  if (!caret.isValid || !caret.isCollapsed) return null;
  bool piece(int unit) => isPiece?.call(unit) ?? false;
  final before = value.text.substring(0, caret.baseOffset);
  final start = before.lastIndexOf('#');
  if (start < 0) return null;
  if (start > 0) {
    final previous = before.codeUnitAt(start - 1);
    final opensWord = piece(previous) ||
        RegExp(r'[\s(¿¡"«]').hasMatch(String.fromCharCode(previous));
    if (!opensWord) return null;
  }
  final query = before.substring(start + 1);
  if (query.length > 40 ||
      query.startsWith(' ') ||
      query.contains('\n') ||
      _numberThenPhrase.hasMatch(query) ||
      query.codeUnits.any(piece)) {
    return null;
  }
  return (
    start: start,
    query: query,
    before: before.substring(math.max(0, start - 40), start),
  );
}

extension CitedRecords on WorkspaceManager {
  /// Los registros abiertos: el que se está mirando (la ficha dentro de la
  /// página primero) y después los de las otras pestañas.
  List<AIAssistantReference> get openRecords {
    final found = <AIAssistantReference>[];
    for (final workspace in [
      if (activeWorkspace case final active?) active,
      ...workspaces,
    ]) {
      for (final route in workspace.shownRoutes) {
        final record = AIAssistantReference.fromRoute(route);
        if (record != null && !found.any(record.sameRecord)) found.add(record);
        if (found.length == 6) return found;
      }
    }
    return found;
  }

  /// Abre lo citado encima de lo que se está viendo. Si ya es lo que está en
  /// pantalla —lo que más se cita es lo que está abierto— no se abre otra vez:
  /// dos fichas del mismo registro, una sobre otra, se pisan al guardar. En el
  /// teléfono, donde el asistente o el chat la tapan, se destapa.
  void openRecord(AIAssistantReference reference) {
    final shown = activeWorkspace?.shownRoutes ?? const <String>[];
    // Un pedido web se abre dentro de su lista, y la ruta guarda el primero que
    // se abrió: ése puede no ser el que se ve.
    if (reference.kind != AIAssistantReferenceKind.onlineOrder &&
        shown.any((route) =>
            AIAssistantReference.fromRoute(route)?.sameRecord(reference) ??
            false)) {
      uncoverWorkspace?.call();
      return;
    }
    unawaited(pushActiveWorkspace<void>(reference.route));
  }
}
