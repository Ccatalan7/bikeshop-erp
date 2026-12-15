import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../models/job_next_step.dart';

/// El paso tocado y el botón donde se tocó, para anclar lo que pregunte.
typedef JobNextStepTap = void Function(
    JobStepOption option, BuildContext anchorContext);

/// El paso que sigue en un trabajo: un botón lleno y hasta dos salidas a la
/// vista, como texto (flujo del trabajo, bloque 1). El mismo en la tabla, el
/// formulario, el chat y el teléfono. El avión marca los pasos que le
/// escriben al cliente.
///
/// No decide nada: muestra el plan que leyó [JobNextStepService] y avisa qué
/// paso se tocó. Mientras uno corre ([busyStep]) los demás quedan quietos.
class JobNextStepBar extends StatelessWidget {
  const JobNextStepBar({
    super.key,
    required this.plan,
    required this.onStep,
    this.busyStep,
    this.density,
    this.maxExits = 2,
    this.wrap = false,
  });

  final JobNextPlan plan;
  final JobNextStepTap onStep;
  final JobStepCode? busyStep;

  /// Compacta en una fila de la tabla; táctil (48) en el teléfono.
  final VbDensity? density;
  final int maxExits;

  /// Las salidas bajan de línea si no caben (tarjeta del teléfono, franja
  /// del chat). En la tabla van en una línea y se cortan.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final primary = plan.primary;
    if (primary == null) return const SizedBox.shrink();
    final busy = busyStep != null;
    final exits = plan.exits.take(maxExits).toList();

    Widget exitButton(JobStepOption option) => Builder(
          builder: (anchor) => VbButton(
            key: ValueKey('job-next-step-exit-${option.step.code}'),
            label: jobStepButtonLabel(option, plan, asExit: true),
            variant: VbButtonVariant.text,
            density: density,
            busy: busyStep == option.step,
            icon: option.step.messagesCustomer ? Icons.send_rounded : null,
            semanticLabel: _semantics(option, asExit: true),
            onPressed: busy ? null : () => onStep(option, anchor),
          ),
        );

    final main = Builder(
      builder: (anchor) => VbButton(
        key: ValueKey('job-next-step-${primary.step.code}'),
        label: jobStepButtonLabel(primary, plan),
        density: density,
        busy: busyStep == primary.step,
        icon: primary.step.messagesCustomer ? Icons.send_rounded : null,
        semanticLabel: _semantics(primary),
        onPressed: busy ? null : () => onStep(primary, anchor),
      ),
    );

    if (wrap) {
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [main, for (final exit in exits) exitButton(exit)],
      );
    }
    // En una línea: el botón va entero y cada salida entra sólo si cabe
    // entera; repartir el ancho cortaba «Armar presupuesto» con espacio de
    // sobra al lado.
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final resolvedDensity = density ?? VbButton.densityOf(context);
        double widthOf(JobStepOption option, {bool asExit = false}) =>
            _buttonWidth(
              context,
              jobStepButtonLabel(option, plan, asExit: asExit),
              hasIcon: option.step.messagesCustomer,
              busy: busyStep == option.step,
              density: resolvedDensity,
            );
        var used = widthOf(primary);
        final shown = <JobStepOption>[];
        for (final exit in exits) {
          final width = _exitGap + widthOf(exit, asExit: true);
          if (used + width > maxWidth) break;
          used += width;
          shown.add(exit);
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: main,
            ),
            for (final exit in shown) ...[
              const SizedBox(width: _exitGap),
              // La última se ajusta a lo que quede: una diferencia de
              // medida la corta, nunca desborda la fila.
              if (identical(exit, shown.last))
                Flexible(child: exitButton(exit))
              else
                exitButton(exit),
            ],
          ],
        );
      },
    );
  }

  static const double _exitGap = 2;

  /// El ancho que pide un [VbButton] con esa etiqueta: la letra del botón,
  /// su relleno y el ícono si lo lleva.
  static double _buttonWidth(
    BuildContext context,
    String label, {
    required bool hasIcon,
    required bool busy,
    required VbDensity density,
  }) {
    final theme = Theme.of(context);
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: (theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
          fontSize: VbButton.fontSize,
          fontWeight: VbButton.fontWeight,
          height: 1.2,
        ),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    // Ocupado, el botón muestra el círculo de carga (14) en vez del ícono.
    final leading = busy
        ? 14 + VbButton.iconGap
        : hasIcon
            ? VbButton.iconSize + VbButton.iconGap
            : 0;
    return width.ceilToDouble() +
        VbButton.horizontalPadding(density) * 2 +
        leading +
        2;
  }

  String _semantics(JobStepOption option, {bool asExit = false}) {
    final label = jobStepButtonLabel(option, plan, asExit: asExit);
    final target = option.targetName;
    final parts = <String>[
      asExit ? label : 'Siguiente: $label',
      if (option.step.messagesCustomer) 'por WhatsApp',
      if (target != null && option.step.effect != JobStepEffect.messages)
        'queda en $target',
    ];
    return parts.join(', ');
  }
}
