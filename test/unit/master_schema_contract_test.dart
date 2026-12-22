import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// El Master Schema dice cómo se guarda y se usa lo que el taller sabe de una
/// bici. El anterior llegó a casi 12.000 líneas porque cada tarea anotaba ahí
/// su avance, y quedó afirmando cosas que ya no eran ciertas (2026-12-22). Esta
/// prueba cuida las dos fallas: que vuelva a crecer y que nombre algo que no
/// existe.
void main() {
  final doc = File('BIKE_WORKSHOP_MASTER_SCHEMA.md').readAsStringSync();
  final code = RegExp('`([^`\n]+)`')
      .allMatches(doc)
      .map((match) => match.group(1)!)
      .toSet();
  List<File> files(String path, String extension) => Directory(path)
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith(extension))
      .toList();

  test('it stays short and keeps no diary', () {
    expect(
      doc.split('\n').length,
      lessThan(1000),
      reason: 'El avance va en docs/development/AGENT_ROOT_FIX_PLAN.md y el '
          'detalle de un tema en su documento (§12).',
    );
    final dated = RegExp(r'^#+ .*\d{4}-\d{2}-\d{2}', multiLine: true)
        .allMatches(doc)
        .map((match) => match.group(0)!)
        .where((title) => !title.startsWith('### Lo que salió'))
        .toList();
    expect(dated, isEmpty, reason: 'Se corrige la sección, no se agrega otra.');
  });

  test('every file it names exists', () {
    final names = {
      for (final file in [
        ...files('lib', '.dart'),
        ...files('test', '.dart'),
        ...files('supabase/tests', '.sql'),
        ...files('docs', '.md'),
      ])
        file.uri.pathSegments.last,
    };
    final missing = code
        .where((name) => RegExp(r'^[\w./-]+\.(md|dart|sql)$').hasMatch(name))
        .where((name) => name.contains('/')
            ? !File(name).existsSync() &&
                !File('lib/modules/bikeshop/$name').existsSync() &&
                !File('docs/wiki/compatibilidad/$name').existsSync()
            : !names.contains(name) && !File(name).existsSync())
        .toList()
      ..sort();
    expect(missing, isEmpty);
  });

  test('every function and class it names exists', () {
    final sql = files('supabase/migrations', '.sql')
        .map((file) => file.readAsStringSync())
        .join('\n');
    final dart =
        files('lib', '.dart').map((file) => file.readAsStringSync()).join('\n');
    final functions = code
        .map((name) => name.replaceAll('()', ''))
        .where((name) =>
            RegExp(r'^[a-z][a-z0-9_]+_(v\d+|internal|internal_v\d+|enabled)$')
                .hasMatch(name) ||
            name == 'save_bike_aggregate' ||
            name == 'transition_mechanic_job_status')
        .where((name) => !sql.contains(RegExp('function \\w+\\.$name\\b')))
        .toList();
    expect(functions, isEmpty, reason: 'Función de la base que no existe.');
    final symbols = code
        .where((name) =>
            RegExp(r'^k?[A-Z][A-Za-z]+[a-z][A-Za-z]*$').hasMatch(name))
        .where((name) => name.contains(RegExp('[a-z][A-Z]')))
        .where((name) => !dart.contains(name))
        .toList();
    expect(symbols, isEmpty, reason: 'Clase o constante que no existe.');
  });

  test('every table and column it names is in the database', () {
    final sql = files('supabase/migrations', '.sql')
        .map((file) => file.readAsStringSync())
        .join('\n');
    final missing = code
        .where((name) => RegExp(r'^[a-z]+(_[a-z0-9]+)+$').hasMatch(name))
        .where((name) => !sql.contains(name))
        .toList();
    expect(missing, isEmpty);
  });
}
