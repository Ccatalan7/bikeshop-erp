import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../services/chat_review_service.dart' show chatReviewMoney;
import '../services/job_approval_service.dart';
import 'job_approval_block.dart' show JobApprovalRegisterMenu;

/// «Aprobado · Actual · diferencia», arriba de las líneas (B3.2 del plan del
/// ciclo del trabajo): aparece cuando lo de hoy supera lo aprobado. Si baja
/// o queda igual, no pregunta nada: va en el aviso de «listo». Sin monto fijo:
/// decide quien atiende, y el sí al cambio se registra aquí mismo.
class JobApprovalDifferenceBar extends StatelessWidget {
  const JobApprovalDifferenceBar({
    super.key,
    required this.approvedTotal,
    required this.currentTotal,
    this.onRegister,
    this.busy = false,
  });

  final double approvedTotal;
  final double currentTotal;
  final ValueChanged<JobApprovalChannel>? onRegister;
  final bool busy;

  /// Sólo cuando sube: un peso de redondeo no es un cambio.
  static bool shows({
    required double? approvedTotal,
    required double currentTotal,
  }) =>
      approvedTotal != null && currentTotal - approvedTotal >= 1;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final tone = roles.warning;
    final difference = currentTotal - approvedTotal;
    final approved = chatReviewMoney(approvedTotal);
    final current = chatReviewMoney(currentTotal);
    final increase = '+${chatReviewMoney(difference)}';
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: tone.onContainer.withValues(alpha: 0.78),
    );
    final figureStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w800,
      color: tone.onContainer,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      container: true,
      label: 'Aprobado $approved · Actual $current · $increase',
      child: Container(
        key: const ValueKey('job-approval-difference-bar'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tone.border),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            ExcludeSemantics(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Aprobado ', style: labelStyle),
                    TextSpan(text: approved, style: figureStyle),
                    TextSpan(text: '  ·  ', style: labelStyle),
                    TextSpan(text: 'Actual ', style: labelStyle),
                    TextSpan(text: current, style: figureStyle),
                    TextSpan(text: '  ·  ', style: labelStyle),
                    TextSpan(
                      text: increase,
                      style: figureStyle?.copyWith(color: tone.accent),
                    ),
                  ],
                ),
              ),
            ),
            if (onRegister != null)
              JobApprovalRegisterMenu(
                busy: busy,
                onRegister: onRegister!,
              ),
          ],
        ),
      ),
    );
  }
}
