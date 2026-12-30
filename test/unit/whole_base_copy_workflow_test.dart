import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/settings/services/settings_overview_service.dart';
import 'package:vinabike_erp/modules/settings/services/whole_base_copies.dart';

/// La copia de toda la base la hace GitHub y el ERP sólo dice cuándo quedó (R-328). Lo que
/// el ERP dice tiene que ser lo que el workflow hace.
void main() {
  final workflow =
      File('.github/workflows/database-backup.yml').readAsStringSync();
  final steps = workflow.split(RegExp(r'\n(?=      - )'));

  test('«cada 3 días» es lo que dice el calendario del workflow', () {
    final cron = RegExp(r"cron: '\S+ \S+ \*/(\d+) \* \*'").firstMatch(workflow);
    expect(cron, isNotNull, reason: 'cambió la forma del calendario');
    expect(int.parse(cron!.group(1)!), WholeBaseCopies.everyDays);
    expect(WholeBaseCopies.cadence, 'cada 3 días');
    expect(WholeBaseCopies.lateAfter.inDays,
        greaterThan(WholeBaseCopies.everyDays));
  });

  test('El último paso anota cómo salió, y no cambia cómo salió', () {
    final note = steps.last;
    expect(note, contains('scripts/db/backup_note.sh production'));
    // También cuando algo antes falló, y sin hacer fallar una copia que quedó.
    expect(note, contains('if: always()'));
    expect(note, contains('continue-on-error: true'));
    expect(note, contains("job.status == 'success' && 'kept' || 'failed'"));
    // Va después de guardar la copia.
    expect(steps[steps.length - 2], contains('backup_store_release.sh'));
    // De la copia no se dice ni dónde está ni con qué se abre.
    expect(note, isNot(contains('BACKUP_KEY')));
    expect(File('scripts/db/backup_note.sh').readAsStringSync(),
        contains('whole_base_copy_note_internal'));
  });

  final now = DateTime.utc(2026, 12, 30, 12);
  DateTime ago(Duration time) => now.subtract(time);

  test('Es tarde pasados cinco días sin una copia buena, de cualquiera', () {
    bool late(DateTime? automatic, [DateTime? inErp]) => SettingsBackupOverview(
          inErpAt: inErp,
          copies: WholeBaseCopies(lastAt: automatic),
        ).isStale(now);

    expect(late(ago(const Duration(days: 2))), isFalse);
    expect(late(ago(const Duration(days: 5))), isFalse);
    expect(late(ago(const Duration(days: 5, minutes: 1))), isTrue);
    expect(late(ago(const Duration(days: 9)), ago(const Duration(days: 1))),
        isFalse);
    expect(late(null, ago(const Duration(days: 40))), isTrue);
    expect(late(null), isTrue);
    // Lo que no se pudo leer no se da por faltante.
    expect(
        SettingsBackupOverview(inErpAt: ago(const Duration(days: 40)))
            .isStale(now),
        isFalse);
  });

  test('La antigüedad va por el calendario del taller, no por horas', () {
    // Miércoles 30, 09:00 en el taller.
    String age(DateTime at) => WholeBaseCopies.age(at, now);
    expect(age(DateTime.utc(2026, 12, 30, 4)), 'hoy');
    // 30 a las 02:00 UTC es todavía el 29 en el taller.
    expect(age(DateTime.utc(2026, 12, 30, 2)), 'ayer');
    expect(age(DateTime.utc(2026, 12, 28, 18, 11)), 'hace 2 días');
    expect(age(DateTime.utc(2026, 11, 29, 15)), 'hace un mes');
    expect(age(DateTime.utc(2026, 3, 1, 15)), 'hace 10 meses');
    expect(age(DateTime.utc(2025, 12, 1, 15)), 'hace más de un año');
  });

  test('Se lee lo que devuelve whole_base_copies_v1, también vacío', () {
    final read = WholeBaseCopies.fromJson(const {
      'last': '2026-12-28T18:11:00+00:00',
      'kilobytes': 69259,
      'failed': '2026-12-31T07:40:00+00:00',
    });
    expect(read.lastAt, DateTime.utc(2026, 12, 28, 18, 11));
    expect(read.failedAt, DateTime.utc(2026, 12, 31, 7, 40));
    expect(read.kilobytes, 69259);
    final empty = WholeBaseCopies.fromJson(const {});
    expect([empty.lastAt, empty.failedAt, empty.kilobytes], everyElement(null));
  });
}
