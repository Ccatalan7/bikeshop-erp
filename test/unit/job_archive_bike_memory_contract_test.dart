import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Borrar un trabajo olvida lo que dejó en la memoria de sus bicis; lo hace la
/// base, en el mismo comando que lo borra (`20261209093000`, cubierto por
/// `supabase/tests/mechanic_job_archive.sql`). Restaurarlo la tiene que
/// rearmar, y eso sólo lo puede hacer la app: el plan de la memoria
/// (`planBikeMemoryForJob`) es suyo. Inspección del 2026-12-09: 9 trabajos
/// borrados seguían escritos en la ficha de sus bicis.
void main() {
  final service = File(
    'lib/modules/bikeshop/services/bikeshop_service.dart',
  ).readAsStringSync();

  String bodyOf(String signature) {
    final start = service.indexOf(signature);
    expect(start, isNonNegative, reason: '$signature no está');
    final next = service.indexOf('\n  Future<', start + signature.length);
    return service.substring(start, next < 0 ? service.length : next);
  }

  test('restaurar un trabajo vuelve a escribir la memoria de sus bicis', () {
    final archive = bodyOf('Future<Map<String, dynamic>> _setJobArchived(');
    final call = archive.indexOf("'set_mechanic_job_archived'");
    final resync = archive.indexOf('await _safeSyncBikeMemoryForJob(jobId);');
    expect(call, isNonNegative);
    expect(resync, greaterThan(call),
        reason: 'la memoria se rearma después de que la base confirmó');
    expect(
      archive.substring(call, resync),
      contains('if (!archived) {'),
      reason: 'sólo al restaurar: al borrar, la base ya la olvidó',
    );
  });

  test('rearmar la memoria no frena el restaurar', () {
    final safe = bodyOf('Future<List<String>> _safeSyncBikeMemoryForJob(');
    expect(safe, contains('catch (e)'));
    expect(safe, isNot(contains('rethrow')));
  });
}
