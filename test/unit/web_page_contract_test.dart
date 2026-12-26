import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/config/supabase_config.dart';

/// Lo que en la página web del ERP se cae sin que el Mac ni Android lo noten.
void main() {
  test('ninguna compilación sale sin la llave del asistente', () {
    // La web se compilaba sin pasarla y el asistente mostraba «Algo salió mal».
    expect(SupabaseConfig.publishableKey, isNotEmpty);
    expect(SupabaseConfig.publishableKey, SupabaseConfig.anonKey);
  });

  test('nadie pregunta por el sistema con Platform sin descartar la web', () {
    // `Platform` de dart:io no existe en la web: preguntarle bota la función.
    // Se usa `defaultTargetPlatform`, o `kIsWeb` antes.
    final asks = RegExp(r'(?<![A-Za-z_])Platform\.(is[A-Z]|operatingSystem)');
    final guarded = <String>[];
    for (final file in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))) {
      final path = file.path;
      // Estos no llegan a la web: se eligen por la importación condicional, son
      // guiones de consola o la página los abre sólo fuera de ella.
      if (path.endsWith('_io.dart') ||
          path.endsWith('_stub.dart') ||
          path.startsWith('lib/scripts/') ||
          path.endsWith('/whatsapp_web_viewer.dart')) {
        continue;
      }
      final lines = file.readAsLinesSync();
      for (final (index, line) in lines.indexed) {
        if (!asks.hasMatch(line)) continue;
        final around = lines.sublist(index < 2 ? 0 : index - 2, index + 1);
        if (!around.any((line) => line.contains('kIsWeb'))) {
          guarded.add('$path:${index + 1}');
        }
      }
    }
    expect(guarded, isEmpty);
  });
}
