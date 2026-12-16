import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// La suite de un commit corre una vez y entera (docs/development/RELEASES.md,
/// «Por qué volvió a tardar media hora»).
void main() {
  final workflows = {
    for (final file in Directory('.github/workflows').listSync())
      if (file is File && file.path.endsWith('.yml'))
        file.uri.pathSegments.last: file.readAsStringSync(),
  };
  const gate = 'uses: ./.github/workflows/erp-integrity-gate.yml';
  const shared = 'uses: ./.github/workflows/commit-integrity.yml';

  test('ninguna corrida de un push repite la suite de ese commit', () {
    final onPush = {
      for (final MapEntry(key: name, value: text) in workflows.entries)
        if (RegExp(r'^  push:', multiLine: true).hasMatch(text)) name: text,
    };
    expect(onPush, contains('erp-integrity-gate.yml'));
    expect(
      [
        for (final MapEntry(key: name, value: text) in onPush.entries)
          if (text.contains(gate)) name,
      ],
      isEmpty,
      reason: 'Cinco copias a la vez son 25 trabajos y la cuenta corre 20: '
          'la publicación queda en fila. Se usa commit-integrity.yml.',
    );
    for (final name in [
      'firebase-hosting-merge.yml',
      'firebase-hosting-store.yml',
      'macos-release.yml',
      'windows-release.yml',
    ]) {
      expect(workflows[name], contains(shared), reason: name);
      expect(workflows[name], contains('actions: read'), reason: name);
    }
  });

  test('el gate corre en cada push: las demás esperan ese resultado', () {
    final trigger = workflows['erp-integrity-gate.yml']!;
    final push = trigger.substring(
        trigger.indexOf('\n  push:'), trigger.indexOf('\npermissions:'));
    expect(push, contains('- main'));
    expect(push, isNot(contains('paths')));
  });

  test('un commit sin gate corre su propia copia', () {
    final text = workflows['commit-integrity.yml']!;
    expect(text, contains('scripts/releases/await_commit_integrity.mjs'));
    expect(text, contains("if: needs.shared.outputs.passed != 'true'"));
    expect(text, contains(gate));
  });

  test('las partes cubren todos los archivos de prueba, sin repetir', () async {
    final shards = RegExp(r'shard: \[([0-9, ]+)\]')
        .firstMatch(workflows['erp-integrity-gate.yml']!)!
        .group(1)!
        .split(',')
        .length;
    final all = [
      for (final file in Directory('test').listSync(recursive: true))
        if (file is File && file.path.endsWith('_test.dart')) file.path,
    ]..sort();

    final seen = <String>[];
    for (var index = 0; index < shards; index++) {
      final result = await Process.run(
        'bash',
        ['scripts/run_flutter_test_gate.sh'],
        environment: {
          'FLUTTER_TEST_SHARD_LIST': '1',
          'FLUTTER_TEST_SHARD_TOTAL': '$shards',
          'FLUTTER_TEST_SHARD_INDEX': '$index',
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final files = '${result.stdout}'.trim().split('\n');
      // Ninguna parte carga con más de una prueba extra.
      expect(files.length, closeTo(all.length / shards, 1));
      seen.addAll(files);
    }
    expect(seen..sort(), all);
  });

  test(
      'se reparten archivos: cortar dentro de cada uno compila todo en cada '
      'parte', () {
    final script = File('scripts/run_flutter_test_gate.sh').readAsStringSync();
    expect(script, isNot(contains('--total-shards "')));
    expect(script, contains('test --machine "\${shard_files['));
  });
}
