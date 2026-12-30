import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../services/whole_base_copies.dart';

/// Configuración › Respaldo: el último que hay, sea de la copia de toda la base, que se
/// hace sola y se guarda fuera del ERP, o de los hechos en el ERP, que salen en la lista
/// de la misma página. En naranjo sólo si ya es tarde ([WholeBaseCopies.isLate]).
class LastBackupCard extends StatelessWidget {
  const LastBackupCard({
    super.key,
    required this.copies,
    required this.now,
    this.unread = false,
    this.inErpAt,
  });

  /// Null mientras no se leen, y también si no se pudo: eso lo dice [unread].
  final WholeBaseCopies? copies;
  final bool unread;

  /// El último hecho en el ERP que terminó bien.
  final DateTime? inErpAt;
  final DateTime now;

  static String _when(DateTime at) =>
      DateFormat('d MMM y, HH:mm', 'es').format(shopTime(at));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final warning = VinabikeThemeRoles.of(context).warning.accent;

    final automatic = copies?.lastAt, failed = copies?.failedAt;
    final kilobytes = copies?.kilobytes;
    final size = kilobytes == null ? '' : ' · ${(kilobytes / 1024).round()} MB';
    final last = WholeBaseCopies.newest(automatic, inErpAt);
    final late = copies?.isLate(now, other: inErpAt) ?? false;
    const itself = 'Automático, ${WholeBaseCopies.cadence}';

    final reading = copies == null && !unread;
    final value = reading
        ? '…'
        : last == null
            ? (unread ? 'No se pudo leer' : 'Nunca')
            : '${_when(last)} · ${WholeBaseCopies.age(last, now)}';
    final notes = [
      if (reading)
        itself
      else if (last != null && last == automatic)
        '$itself$size'
      else ...[
        if (last != null) 'Hecho en el ERP',
        if (automatic != null)
          '$itself: ${_when(automatic)}$size'
        else
          unread ? '$itself: no se pudo leer' : itself,
      ],
      if (failed != null) 'No salió el del ${_when(failed)}',
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              late ? Icons.warning_amber_rounded : Icons.cloud_done_outlined,
              color: late ? warning : scheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Último respaldo',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    value,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: late ? warning : null,
                    ),
                  ),
                  for (final note in notes) ...[
                    const SizedBox(height: 2),
                    Text(
                      note,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
