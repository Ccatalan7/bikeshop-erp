import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `scripts/db/query.sh` no puede decir que terminó bien sin haber corrido el SQL. Un texto que
/// parte con una orden de la consola (`\set`) y no va por archivo en formato de tabla se quedaba
/// en esa línea y salía en 0: así «pasó» un ensayo en producción el 2026-12-31.
void main() {
  late Directory folder;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('db_query_tool');
  });
  tearDown(() => folder.delete(recursive: true));

  Future<ProcessResult> query(List<String> arguments) =>
      Process.run('bash', ['scripts/db/query.sh', 'local', ...arguments]);

  const script = '\\set shop 1\nselect :shop as shop;\n';

  for (final format in ['csv', 'json']) {
    test('un archivo que parte con \\set se rechaza en $format', () async {
      final file = File('${folder.path}/rehearsal.sql');
      await file.writeAsString(script);

      final result =
          await query(['--file', file.path, '--format', format, '--write']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('--format table'));
      expect(result.stdout, isEmpty);
    });
  }

  test('y también si llega escrito en la línea', () async {
    final result = await query(['--sql', script]);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('--format table'));
  });
}
