import 'package:flutter/material.dart';

import '../services/unsaved_work.dart';

/// Si la página se puede recargar. Vuelve donde estaba, pero lo escrito y sin
/// guardar no: con algo así pregunta, y [again] es lo que se iba a hacer.
Future<bool> confirmReload(
  BuildContext context, {
  required String again,
}) async {
  if (!UnsavedWork.any && !hasTouchedForm()) return true;
  // Un error dibujado fuera de toda pantalla no tiene dónde preguntar.
  if (Navigator.maybeOf(context, rootNavigator: true) == null) return true;
  final leave = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Hay cambios sin guardar'),
      content: Text('Al ${again.toLowerCase()} se pierden.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('$again igual'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Seguir editando'),
        ),
      ],
    ),
  );
  return leave ?? false;
}
