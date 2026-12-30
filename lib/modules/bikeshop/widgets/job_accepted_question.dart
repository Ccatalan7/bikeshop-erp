import 'package:flutter/material.dart';

import '../../../shared/utils/responsive_viewport.dart';
import '../models/job_move.dart';
import '../models/job_next_step.dart';

/// Antes de terminar o entregar: el cliente aceptó algo más por el chat y nadie
/// lo agregó al trabajo (20261231219000). Sin esto la factura salía sin eso.
///
/// Se ofrece y no detiene: «Terminar sin agregarlo» sigue igual, y la propuesta
/// queda en «Hoy». Agregarlo devuelve `amount: lines`, como «Cargar líneas».
class JobAcceptedQuestion extends StatelessWidget {
  const JobAcceptedQuestion({
    super.key,
    required this.extra,
    required this.delivers,
    required this.onDone,
  });

  final JobAccepted extra;

  /// Se la está llevando: es la última vez que se le puede cobrar.
  final bool delivers;
  final ValueChanged<JobMoveAnswers?> onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final amount = extra.amount;
    return SingleChildScrollView(
      key: const ValueKey('job-accepted-question'),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 0, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      'Aceptó y falta agregar',
                      if (amount != null) jobStepMoney(amount),
                    ].join(' · '),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    extra.names.join(' + '),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Cerrar',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => onDone(null),
          ),
        ]),
        _choice(context, 'add', 'Agregarlo',
            () => onDone(const JobMoveAnswers(amount: 'lines'))),
        _choice(
          context,
          'skip',
          delivers ? 'Entregar sin agregarlo' : 'Terminar sin agregarlo',
          () => onDone(const JobMoveAnswers()),
        ),
        const SizedBox(height: 8),
      ]),
    );
  }

  Widget _choice(
          BuildContext context, String key, String label, VoidCallback tap) =>
      InkWell(
        key: ValueKey('job-accepted-$key'),
        onTap: tap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: ResponsiveViewport.usesCompactShell(context) ? 48 : 38,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
              if (key == 'add')
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
            ]),
          ),
        ),
      );
}
