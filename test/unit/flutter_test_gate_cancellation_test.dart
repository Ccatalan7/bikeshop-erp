import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Una parte de la revisión que se cuelga la corta GitHub por tiempo. Hasta el
/// 2026-12-05 eso no dejaba ni un nombre (la parte 0 de la 1.0.76 pasó de 45
/// minutos y Mac y Android se negaron a publicar). Desde entonces la revisión
/// nombra, al cortarse, las pruebas que empezaron y nunca terminaron.
void main() {
  test(
    'una parte cortada nombra la prueba que quedó colgada',
    () async {
      final dir = await Directory.systemTemp.createTemp('gate-cut-');
      addTearDown(() => dir.delete(recursive: true));
      final marker = File('${dir.path}/empezo');
      final fake = File('${dir.path}/fake_flutter.sh')
        ..writeAsStringSync(r'''#!/bin/bash
echo '{"type":"testStart","test":{"id":1,"name":"rapida","url":"file:///w/test/a_test.dart","line":3}}'
echo '{"type":"testDone","testID":1,"result":"success"}'
echo '{"type":"testStart","test":{"id":2,"name":"la tabla carga sin colgarse","url":"file:///w/test/widget/tabla_test.dart","line":12}}'
touch "$GATE_MARKER"
exec sleep 30
''');
      await Process.run('chmod', <String>['+x', fake.path]);

      final gate = await Process.start(
        'bash',
        <String>['scripts/run_flutter_test_gate.sh', fake.path],
        environment: <String, String>{'GATE_MARKER': marker.path},
      );
      final report = gate.stderr.transform(utf8.decoder).join();
      final output = gate.stdout.transform(utf8.decoder).join();
      for (var tick = 0; tick < 200 && !marker.existsSync(); tick++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(marker.existsSync(), isTrue, reason: 'the hanging test started');

      // Lo que hace GitHub al pasar el tiempo máximo de un trabajo.
      gate.kill(ProcessSignal.sigterm);
      final code = await gate.exitCode.timeout(const Duration(seconds: 20));
      await output;
      final text = await report;

      expect(code, 130);
      expect(text, contains('Empezadas sin terminar: 1.'));
      expect(text, contains('STILL RUNNING: la tabla carga sin colgarse'));
      expect(text, contains('/w/test/widget/tabla_test.dart:12'));
      expect(text, isNot(contains('STILL RUNNING: rapida')));
      expect(text, contains('Nothing was published.'));
    },
    skip: Platform.isWindows,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
