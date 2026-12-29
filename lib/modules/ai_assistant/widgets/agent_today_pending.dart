import 'package:flutter/material.dart';

import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/agent_today_copy.dart';
import 'ai_row_button.dart';

/// Lo que le falta a la bicicleta: al retirarla, lo que quedó sin hacer, para
/// contárselo a su dueño en el mesón; antes, lo que pide el diagnóstico y el
/// presupuesto no trae. Qué, por qué y cuánto cuesta hoy, y el enlace que lo
/// agrega.
class AgentTodayPendingBox extends StatelessWidget {
  const AgentTodayPendingBox({
    super.key,
    required this.lack,
    required this.background,
    required this.foreground,
    required this.muted,
    required this.touch,
    required this.onAdd,
    this.linkColor,
    this.limit,
    this.side = 13,
  });

  final AgentTodayLack lack;
  final Color background;
  final Color foreground;
  final Color muted;

  /// El color del enlace sobre una superficie que no es la de la página.
  final Color? linkColor;
  final bool touch;
  final ValueChanged<AgentTodayButton>? onAdd;

  /// El margen de los lados: el de la superficie cuando la ocupa entera.
  final double side;

  /// Cuántas se ven; nulo, todas. Lo que tiene un motivo anotado viene primero.
  final int? limit;

  @override
  Widget build(BuildContext context) {
    const figures = [FontFeature.tabularFigures()];
    final pending = lack.lines;
    final lines = pending.lines;
    final rest = lines.length - (limit ?? lines.length);
    // Una sola de más se muestra: «y 1 más» ocupa lo mismo.
    final shown = rest <= 1 ? lines : lines.take(limit!).toList();
    final text = TextStyle(fontSize: 13, height: 1.35, color: foreground);
    return Container(
      key: const ValueKey('agent-today-pending'),
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
          side, side - 3, side, lack.add == null ? side - 3 : 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Line(
            left: Text(
              lack.title,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
            right: pending.total == 0
                ? null
                : Text(
                    jobStepMoney(pending.total),
                    style: text.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: figures,
                    ),
                  ),
          ),
          for (final line in shown) ...[
            const SizedBox(height: 5),
            _Line(
              left: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: agentTodayPendingName(line)),
                    if (agentTodayPendingDetail(pending, line) case final detail
                        when detail.isNotEmpty)
                      TextSpan(
                        text: ' · $detail',
                        style: TextStyle(color: muted),
                      ),
                  ],
                ),
                style: text,
              ),
              right: switch (line.total) {
                final total? => Text(
                    jobStepMoney(total),
                    style: text.copyWith(color: muted, fontFeatures: figures),
                  ),
                null => null,
              },
            ),
          ],
          if (rest > 1) ...[
            const SizedBox(height: 5),
            Text('y $rest más', style: text.copyWith(color: muted)),
          ],
          if (lack.add case final add?)
            Transform.translate(
              // El enlace trae su margen: así su texto parte donde lo demás.
              offset: const Offset(-AILink.padding, 0),
              child: AILink(
                key: const ValueKey('agent-today-add-pending'),
                label: add.label,
                touch: touch,
                color: linkColor,
                onPressed: onAdd == null ? null : () => onAdd!(add),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un renglón con su monto a la derecha, todos en la misma línea.
class _Line extends StatelessWidget {
  const _Line({required this.left, this.right});

  final Widget left;
  final Widget? right;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        if (right case final right?) ...[const SizedBox(width: 12), right],
      ],
    );
  }
}
