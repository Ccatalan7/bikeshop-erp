import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/shop_time.dart';

/// La copia de toda la base, que hace GitHub por su cuenta y guarda fuera de ella
/// (`.github/workflows/database-backup.yml`). Al terminar anota cuándo quedó
/// (20261231227000): el ERP sólo lo muestra.
///
/// No es el respaldo que se hace a mano en Configuración, que vive dentro de la misma
/// base y se restaura desde ahí.
@immutable
class WholeBaseCopies {
  const WholeBaseCopies({this.lastAt, this.failedAt, this.kilobytes});

  factory WholeBaseCopies.fromJson(Map<String, dynamic> json) =>
      WholeBaseCopies(
        lastAt: DateTime.tryParse('${json['last'] ?? ''}'),
        failedAt: DateTime.tryParse('${json['failed'] ?? ''}'),
        kilobytes: (json['kilobytes'] as num?)?.toInt(),
      );

  /// Cada cuántos días corre. Lo compara con el workflow
  /// `test/unit/whole_base_copy_workflow_test.dart`.
  static const everyDays = 3;

  /// GitHub parte con horas de atraso, pero no con días: pasado esto, algo falló.
  static const lateAfter = Duration(days: 5);

  static const cadence = 'cada $everyDays días';

  /// La última que quedó guardada.
  final DateTime? lastAt;

  /// Una que no salió, si después no ha habido una buena.
  final DateTime? failedAt;
  final int? kilobytes;

  /// Si a [now] lleva demasiado sin una copia buena, contando también [other], la última
  /// hecha a mano.
  bool isLate(DateTime now, {DateTime? other}) {
    final last = newest(lastAt, other);
    return last == null || now.difference(last) > lateAfter;
  }

  /// «ayer», «hace 2 días», «hace un mes», por el calendario del taller: contando horas,
  /// la del 28 en la tarde se leía «ayer» el 30 en la mañana.
  static String age(DateTime at, DateTime now) {
    final then = shopTime(at), today = shopTime(now);
    final days = DateTime.utc(today.year, today.month, today.day)
        .difference(DateTime.utc(then.year, then.month, then.day))
        .inDays;
    if (days < 1) return 'hoy';
    if (days == 1) return 'ayer';
    if (days < 30) return 'hace $days días';
    if (days >= 365) return 'hace más de un año';
    final months = days ~/ 30;
    return months == 1 ? 'hace un mes' : 'hace $months meses';
  }

  static DateTime? newest(DateTime? a, DateTime? b) => a == null || b == null
      ? a ?? b
      : b.isAfter(a)
          ? b
          : a;

  static Future<WholeBaseCopies> read([SupabaseClient? client]) async =>
      WholeBaseCopies.fromJson(Map<String, dynamic>.from(
          await (client ?? Supabase.instance.client)
              .rpc<dynamic>('whole_base_copies_v1') as Map));
}
