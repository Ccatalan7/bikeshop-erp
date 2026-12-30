import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ninguna pantalla pega la excepción en su texto: el motivo lo dice
/// `errorWords` (`lib/shared/utils/error_words.dart`). Se leía
/// «PostgrestException(message: Not authorized for this tenant, code: 42501,
/// details: …)» (2026-12-30).
void main() {
  // `'… $e'`, `'… ${error}'`, `'… ${e.toString()}'`.
  final pasted = RegExp(
    r"'(?:[^'\\]|\\.)*(?:\$(?:e|error|err|exception)\b(?!\w)|"
    r"\$\{(?:e|error|err|exception|snapshot\.error)(?:\.toString\(\)[^}]*)?\})"
    r"(?:[^'\\]|\\.)*'",
  );
  // Un registro para quien programa, una excepción que se vuelve a lanzar, o
  // el texto leído para decidir.
  final notOnScreen = RegExp(
    r'debugPrint|\bprint\(|\blog\(|developer\.|\bthrow\b|Exception\(|'
    r'StateError\(|ArgumentError|ErrorReportingService|\w*[dD]ebug\(|'
    r'_debug\w*\(|DndLog\(|_trace|_logger|recordError|details:|'
    r'_reportError\(|_handleBridgeError\(|firstMatch\(|'
    r'final (?:text|raw|detail|message|data)\b',
  );
  // Quien traduce, y dos herramientas que no son pantallas del ERP.
  const elsewhere = {
    'lib/shared/services/error_reporting_service.dart',
    'lib/shared/utils/error_words.dart',
    'lib/modules/inventory/services/zoho_image_import_service.dart',
    // Los errores que manda Google, no una excepción.
    'lib/modules/website/presence/presence_models.dart',
  };

  test('un error en pantalla va en palabras', () {
    final found = <String>[];
    for (final root in const [
      'lib/modules',
      'lib/shared',
      'lib/public_store',
    ]) {
      for (final file in Directory(root).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        if (elsewhere.contains(file.path)) continue;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//')) continue;
          final match = pasted.firstMatch(line);
          if (match == null) continue;
          if (match[0]!.contains('errorWords(')) continue;
          // La misma instrucción, desde su comienzo.
          var from = i;
          while (from > 0 && !RegExp(r'[;{}]$').hasMatch(lines[from - 1])) {
            from--;
          }
          final statement = lines.sublist(from, i).join('\n') +
              line.substring(0, match.start);
          if (notOnScreen.hasMatch(statement)) continue;
          if (RegExp(r'\((?:e|error)\) (?:=>|\{)').hasMatch(line)) continue;
          if (line.substring(match.end).startsWith('.contains(')) continue;
          found.add('${file.path}:${i + 1} ${line.trim()}');
        }
      }
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
