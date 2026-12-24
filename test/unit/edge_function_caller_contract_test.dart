import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Una función del servidor sabe quién llama porque Auth se lo confirma, o
/// porque el pedido trae la llave o la firma vigente. Nunca porque el token
/// diga de sí mismo qué rol tiene: `whatsapp-template-manager` y
/// `whatsapp-catalog-sync` lo hacían así hasta el 2026-12-24.
void main() {
  test('no function decides who calls from the role written in the token', () {
    final roleRead = RegExp(
      r'''role\s*(?:===?|!==?)\s*['"`](?:service_role|supabase_admin)['"`]''',
    );
    final offenders = <String>[];
    final sources = Directory('supabase/functions')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) =>
            file.path.endsWith('.ts') && !file.path.endsWith('_test.ts'));
    var read = 0;
    for (final file in sources) {
      read++;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (roleRead.hasMatch(lines[i])) offenders.add('${file.path}:${i + 1}');
      }
    }
    expect(read, greaterThan(100), reason: 'No se leyeron las funciones.');
    expect(offenders, isEmpty);
  });
}
