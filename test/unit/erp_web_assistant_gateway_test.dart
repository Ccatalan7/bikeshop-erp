import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// El ERP en el navegador usa el mismo asistente que Mac, Windows y Android:
/// el del servidor (`ai-agent-gateway`). El interruptor
/// `AI_AGENT_GATEWAY_ENABLED` se encendió plataforma por plataforma desde el
/// 2026-08-12 y la web quedó fuera: su asistente siguió por el camino viejo,
/// que pedía herramientas a Gemini a través de `gemini-proxy`. Sin saldo de
/// Gemini desde el 2026-11-06, y desde el 2026-12-04 con un traductor a Claude
/// que no acepta herramientas, el asistente de la web no respondía. Se
/// encontró al revisar qué funciones había perdido la salida de Gemini.
void main() {
  const gateway = '--dart-define=AI_AGENT_GATEWAY_ENABLED=true';

  /// Lo que publica o compila el ERP web: el sitio en vivo, sus vistas
  /// previas, la compuerta de integridad, el despliegue manual y
  /// `just build-erp`.
  const builders = [
    '.github/workflows/firebase-hosting-merge.yml',
    '.github/workflows/firebase-hosting-preview.yml',
    '.github/workflows/erp-integrity-gate.yml',
    'scripts/deploy.sh',
    'Justfile',
  ];

  /// Cada `flutter build web` de [source], con sus líneas de continuación
  /// juntas: `\` en shell y el bloque plegado `>-` de YAML.
  Iterable<String> buildCommands(String source) sync* {
    final lines = source.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].contains('build web')) continue;
      final command = StringBuffer(lines[i]);
      final indent = lines[i].length - lines[i].trimLeft().length;
      while (i + 1 < lines.length) {
        final next = lines[i + 1];
        final continuesShell = lines[i].trimRight().endsWith(r'\');
        final continuesFolded = next.trim().isNotEmpty &&
            next.trimLeft().startsWith('-') &&
            next.length - next.trimLeft().length == indent;
        if (!continuesShell && !continuesFolded) break;
        i++;
        command.write(' ${lines[i].trim()}');
      }
      yield command.toString();
    }
  }

  test('every ERP web build turns on the server assistant', () {
    final seen = <String>{};
    for (final path in builders) {
      for (final command in buildCommands(File(path).readAsStringSync())) {
        if (!RegExp(r'-o\s+build/web_erp(\s|$)').hasMatch(command)) continue;
        seen.add(path);
        expect(command, contains(gateway), reason: path);
      }
    }
    expect(seen, builders.toSet(), reason: 'each builder still builds the ERP web');
  });

  test('the Windows manual deploy builds the same assistant', () {
    final script = File('scripts/deploy.ps1').readAsStringSync();
    final erpBuild = script
        .split('\n')
        .singleWhere((line) => line.contains('-o build/web_erp'));
    expect(erpBuild, contains(gateway));
  });

  test('the production web preview runs the same assistant', () {
    final script = File('scripts/dev/web_preview.sh').readAsStringSync();
    final erp = script.substring(
      script.indexOf('    erp)\n'),
      script.indexOf('    store)\n'),
    );
    expect(erp, contains(gateway));
  });

  // El perfil local lleva todo en su archivo privado, nada en la línea.
  test('the local web preview runs the same assistant', () {
    final script = File('scripts/dev/web_preview.sh').readAsStringSync();
    expect(script, contains("defines['AI_AGENT_GATEWAY_ENABLED'] = 'true'"));
  });
}
