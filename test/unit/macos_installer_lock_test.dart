@TestOn('mac-os')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

/// El candado del instalador de Mac. Un Mac que se apaga a medio bajar una
/// versión deja el candado puesto: antes, cada intento siguiente salía sin
/// hacer nada y ese Mac no se actualizaba nunca más.
void main() {
  late Directory home;
  late Directory support;
  late Directory lock;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('instalador-mac');
    support = Directory(
      path.join(home.path, 'Library', 'Application Support', 'VinabikeERP'),
    );
    lock = Directory(path.join(support.path, 'update.lock'));
    await support.create(recursive: true);
  });

  tearDown(() async {
    if (await home.exists()) await home.delete(recursive: true);
  });

  // Sin nada preparado, instalar termina al tiro y sin salir a la red.
  Future<String> runInstaller() async {
    final result = await Process.run(
      '/bin/bash',
      ['scripts/install_vinabike_erp_macos.sh', '--apply-prepared', '--quiet'],
      environment: {
        'VINABIKE_TEST_MODE': 'YES',
        'VINABIKE_USER_HOME': home.path,
        'VINABIKE_SKIP_LAUNCH': 'YES',
      },
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return File(path.join(support.path, 'updater.log')).readAsString();
  }

  const worked = 'No prepared macOS release was requested';
  const refused = 'already active';
  const tookOver = 'Took over the lock';

  Future<void> age(Duration duration) async {
    final at = DateTime.now().subtract(duration);
    final stamp = [at.year, at.month, at.day, at.hour, at.minute]
        .map((part) => part.toString().padLeft(2, '0'))
        .join();
    final touched =
        await Process.run('/usr/bin/touch', ['-t', stamp, lock.path]);
    expect(touched.exitCode, 0);
  }

  test('sin candado trabaja y lo suelta al terminar', () async {
    final log = await runInstaller();

    expect(log, contains(worked));
    expect(log, isNot(contains(tookOver)));
    expect(await lock.exists(), isFalse);
  });

  test('el candado de un instalador que ya no existe se toma', () async {
    await lock.create();
    // Un proceso que terminó: su número ya no es de ningún instalador.
    final gone = await Process.start('/usr/bin/true', const []);
    await gone.exitCode;
    await File(path.join(lock.path, 'owner')).writeAsString('${gone.pid}');

    final log = await runInstaller();

    expect(log, contains(tookOver));
    expect(log, contains(worked));
    expect(await lock.exists(), isFalse);
  });

  test('el de una versión anterior, que no decía de quién era, por su edad',
      () async {
    await lock.create();
    await age(const Duration(minutes: 5));
    expect(await runInstaller(), contains(refused));
    expect(await lock.exists(), isTrue);

    await age(const Duration(hours: 2));
    final log = await runInstaller();
    expect(log, contains(tookOver));
    expect(log, contains(worked));
    expect(await lock.exists(), isFalse);
  });
}
