import 'package:flutter/material.dart';

import '../models/job_stage.dart';

/// La etapa de un trabajo de un vistazo (B4.2 del plan del ciclo del
/// trabajo, columna «Etapa» de la tabla en vez de «Flujo»): las cinco etapas
/// como cinco tramos, llenos hasta la actual, y su nombre debajo. El nombre
/// dice la etapa; los tramos sólo la ubican entre las cinco.
class JobStageIndicator extends StatelessWidget {
  const JobStageIndicator({
    super.key,
    required this.stage,
    this.width = 96,
    this.showLabel = true,
  });

  /// Nula: el estado no tiene etapa.
  final JobStage? stage;
  final double width;

  /// Sin el nombre: sólo los tramos, cuando el nombre va al lado (el detalle
  /// de «Etapa» y la tarjeta del teléfono).
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = stage;
    final reached = current?.index ?? -1;
    final total = JobStage.values.length;
    return Semantics(
      label: current == null
          ? 'Sin etapa'
          : 'Etapa ${current.label}, ${current.index + 1} de $total',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: width,
            child: Row(
              children: [
                for (var i = 0; i < total; i++) ...[
                  if (i > 0) const SizedBox(width: 3),
                  Expanded(
                    child: Container(
                      key: ValueKey('job-stage-step-$i-${i <= reached}'),
                      height: 4,
                      decoration: BoxDecoration(
                        color: i <= reached
                            ? scheme.primary
                            : scheme.outlineVariant.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (showLabel) ...[
            const SizedBox(height: 5),
            Text(
              current?.label ?? 'Sin etapa',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: current == null ? scheme.onSurfaceVariant : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
