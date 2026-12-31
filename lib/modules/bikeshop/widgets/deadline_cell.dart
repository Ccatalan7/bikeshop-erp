import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../models/bikeshop_models.dart';

/// El plazo de un trabajo. Sin plazo, la celda ofrece agregarlo, siempre a la
/// vista.
class DeadlineCell extends StatelessWidget {
  final MechanicJob job;
  final VoidCallback? onTap;

  const DeadlineCell({
    super.key,
    required this.job,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final canEdit = onTap != null;

    // Check availability
    final hasDiagnostic = job.diagnosticDeadline != null;
    final hasDelivery = job.deliveryDeadline != null;

    if (!hasDiagnostic && !hasDelivery) {
      if (!canEdit) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: onTap,
          icon: const Icon(Icons.event_outlined, size: 15),
          label: const Text('Plazo'),
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    // Determine overdue status
    final isDiagOverdue = hasDiagnostic &&
        job.diagnosticDeadline!.isBefore(now) &&
        job.diagnosticSentAt == null &&
        job.status != JobStatus.entregado;

    final isDeliveryOverdue = hasDelivery &&
        job.deliveryDeadline!.isBefore(now) &&
        job.status != JobStatus.entregado;

    // Determine which deadline is "primary" (currently active)
    // If diagnostic is not sent yet (and deadline exists), it's the primary concern.
    // Otherwise, delivery is the primary concern.
    final bool showDiagnosticAsPrimary =
        hasDiagnostic && job.diagnosticSentAt == null;

    return MouseRegion(
      cursor: canEdit ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          // Con la letra grande o la columna angosta se achica: nada se corta.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildCompactView(
                    VinabikeThemeRoles.of(context),
                    showDiagnosticAsPrimary,
                    isDiagOverdue,
                    isDeliveryOverdue,
                    hasDiagnostic,
                    hasDelivery),
                // El plazo que Claude tomó del chat.
                if (ChangeMarksScope.alone(context, job.id, 'deadline')
                    case final change?) ...[
                  const SizedBox(width: 5),
                  Semantics(
                    label: changeSpoken(change, now: shopNow()),
                    excludeSemantics: true,
                    child: ChangeSign(change.actor, size: 12.5),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactView(
    VinabikeThemeRoles roles,
    bool showDiagnostic,
    bool isDiagOverdue,
    bool isDeliveryOverdue,
    bool hasDiagnostic,
    bool hasDelivery,
  ) {
    // If we should show diagnostic, but it doesn't exist, fallback to delivery
    if (showDiagnostic && !hasDiagnostic) {
      showDiagnostic = false;
    }
    // If we should show delivery (showDiagnostic is false), but it doesn't exist, fallback to diagnostic
    else if (!showDiagnostic && !hasDelivery) {
      showDiagnostic = true;
    }

    if (showDiagnostic) {
      return _buildChip(
        icon: Icons.search,
        label: DateFormat('dd/MM').format(job.diagnosticDeadline!),
        tone: isDiagOverdue ? roles.danger : roles.info,
        showIndicator: hasDiagnostic && hasDelivery,
      );
    } else {
      return _buildChip(
        icon: Icons.local_shipping_outlined,
        label: DateFormat('dd/MM').format(job.deliveryDeadline!),
        tone: isDeliveryOverdue ? roles.danger : roles.success,
        showIndicator: hasDiagnostic && hasDelivery,
      );
    }
  }

  Widget _buildChip({
    required IconData icon,
    required String label,
    required VinabikeSemanticTone tone,
    bool showIndicator = false,
  }) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: tone.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 12,
            color: tone.onContainer,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: tone.onContainer,
            ),
          ),
        ],
      ),
    );

    if (!showIndicator) return chip;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 4,
          height: 4,
          decoration: BoxDecoration(
            color: tone.accent,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        chip,
      ],
    );
  }
}
