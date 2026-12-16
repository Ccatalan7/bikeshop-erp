import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// La app se actualiza sola cuando nadie la usa, y para no botar el trabajo de
/// nadie cada editor dice si tiene algo sin guardar (`UnsavedWork`). Uno nuevo
/// que lleva su propia cuenta y no la dice perdería lo escrito en silencio.
void main() {
  final keepsTrack = RegExp(
    r'\bbool (get )?_?(isDirty|dirty|hasUnsaved\w*|hasUnapplied\w*|'
    r'hasDraft(Content|Changes)|hasPendingEdits|inlineDraftHasUnsavedChanges)'
    r'\b',
  );
  final answers = RegExp(r'\bHoldsUnsavedWork<|\bUnsavedWork\.watch\(');

  const others = {
    'lib/shared/services/unsaved_work.dart': 'es la pregunta misma',
    'lib/modules/spreadsheets/models/spreadsheet_model.dart':
        'la fila; contesta la página que la edita',
    'lib/modules/hr/payroll/payment_workspace/payroll_payment_workspace_models.dart':
        'el modelo; contesta el espacio de pagos',
    'lib/modules/hr/payroll/payment_workspace/payroll_payment_workspace_controller.dart':
        'su estado; contesta el espacio de pagos, que es quien se cierra',
    'lib/modules/website/widgets/editor_panel/backups_dialog.dart':
        'lee la cuenta del editor del sitio, que contesta por su cuenta',
  };

  test('todo editor que sabe si tiene algo sin guardar lo dice', () {
    final silent = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final name = file.path.replaceAll(r'\', '/');
      // La tienda es la web de los clientes: no se instala.
      if (name.startsWith('lib/public_store/') || others.containsKey(name)) {
        continue;
      }
      final source = file.readAsStringSync();
      if (keepsTrack.hasMatch(source) && !answers.hasMatch(source)) {
        silent.add(name);
      }
    }
    expect(
      silent,
      isEmpty,
      reason: 'Falta HoldsUnsavedWork (lib/shared/services/unsaved_work.dart)',
    );
  });

  test('las excepciones siguen existiendo', () {
    for (final name in others.keys) {
      expect(File(name).existsSync(), isTrue, reason: name);
    }
  });
}
