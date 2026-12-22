import 'package:flutter/material.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/quick_review_service.dart';

/// Paso posterior al recibo de un alta. La tarea ya existe en Hoy, aunque
/// se cierre el aviso, falle la consulta o sólo se revise una de las bicis.
Future<void> offerIntakeQuickReview(
  BuildContext context, {
  required String jobId,
  required Future<List<QuickReviewTask>> Function(String) pendingForJob,
  required Future<void> Function(BuildContext, String) open,
}) async {
  try {
    final tasks = await pendingForJob(jobId);
    final pending = <QuickReviewTask>[
      for (final task in tasks)
        if (task.jobId == jobId && task.missing > 0) task,
    ];
    while (pending.isNotEmpty) {
      if (!context.mounted) return;
      final id = await _ask(context, pending);
      if (!context.mounted || id == null) return;
      await open(context, id);
      pending.removeWhere((task) => task.jobBikeId == id);
    }
  } on AuthorityScopeChangedException {
    return;
  } catch (error) {
    // Esta lectura nunca debe llevar al reintento de la creación.
    debugPrint('Diagnóstico rápido al recibir: $error');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Trabajo recibido · Revisión no disponible')),
      );
    }
  }
}

/// En el teléfono sube desde abajo, al alcance del dedo. En el mesón es un
/// cuadro: una franja de toda la ventana dejaba la bici en una punta y su
/// botón en la otra.
Future<String?> _ask(BuildContext context, List<QuickReviewTask> pending) {
  final surface = Theme.of(context).colorScheme.surface;
  Widget offer(BuildContext host) => _QuickReviewOffer(
        tasks: pending,
        choose: (id) {
          // La animación de cierre todavía puede recibir otro toque.
          if (ModalRoute.isCurrentOf(host) == true) {
            Navigator.of(host).pop(id);
          }
        },
      );
  if (MediaQuery.sizeOf(context).width < 690) {
    return showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(minWidth: double.infinity),
      backgroundColor: surface,
      builder: offer,
    );
  }
  return showDialog<String>(
    context: context,
    builder: (host) => Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(padding: const EdgeInsets.all(8), child: offer(host)),
      ),
    ),
  );
}

class _QuickReviewOffer extends StatelessWidget {
  const _QuickReviewOffer({required this.tasks, required this.choose});

  final List<QuickReviewTask> tasks;
  final ValueChanged<String?> choose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final width =
        MediaQuery.textScalerOf(context).scale(12) > 15 ? 142.0 : 116.0;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // El alta ya tiene su recibo: lo que sigue es opcional.
            Row(children: [
              Icon(Icons.check_circle_outline,
                  size: 16, color: roles.success.accent),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Trabajo recibido',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    )),
              ),
            ]),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Diagnóstico rápido',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        )),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: VbButton(
                    label: 'Saltar',
                    density: VbDensity.touch,
                    variant: VbButtonVariant.text,
                    onPressed: () => choose(null),
                  ),
                ),
              ],
            ),
            for (final task in tasks) ...[
              Divider(height: 24, color: roles.hairline),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(task.bikeName,
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(
                          '${task.missing == 1 ? 'Falta' : 'Faltan'} '
                          '${task.missing} de ${task.total}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: width,
                    child: VbButton(
                      key: ValueKey('intake-review-${task.jobBikeId}'),
                      label: 'Hacer ahora',
                      semanticLabel: 'Hacer ahora · ${task.bikeName}',
                      density: VbDensity.touch,
                      onPressed: () => choose(task.jobBikeId),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
