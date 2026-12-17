import 'package:flutter/material.dart';

import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import 'ai_row_button.dart';

/// Lo que quedó sin hacer en la bicicleta que se retira, para contárselo a su
/// dueño en el mesón: qué, por qué y cuánto cuesta hoy. Si quiere hacerlo
/// altiro, «Agregar al trabajo».
class AgentTodayPendingBox extends StatelessWidget {
  const AgentTodayPendingBox({
    super.key,
    required this.pending,
    required this.background,
    required this.foreground,
    required this.muted,
    required this.touch,
    required this.onAdd,
    this.linkColor,
    this.limit,
  });

  final AgentTodayPending pending;
  final Color background;
  final Color foreground;
  final Color muted;

  /// El color del enlace sobre una superficie que no es la de la página.
  final Color? linkColor;
  final bool touch;
  final VoidCallback? onAdd;

  /// Cuántas se ven; nulo, todas. Lo que tiene un motivo anotado viene primero.
  final int? limit;

  @override
  Widget build(BuildContext context) {
    const figures = [FontFeature.tabularFigures()];
    final lines = pending.lines;
    final rest = lines.length - (limit ?? lines.length);
    // Una sola de más se muestra: «y 1 más» ocupa lo mismo.
    final shown = rest <= 1 ? lines : lines.take(limit!).toList();
    final text = TextStyle(fontSize: 13, height: 1.35, color: foreground);
    return Container(
      key: const ValueKey('agent-today-pending'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Line(
            left: Text(
              agentTodayPendingTitle(pending),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
            right: Text(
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
              right: Text(
                jobStepMoney(line.total),
                style: text.copyWith(color: muted, fontFeatures: figures),
              ),
            ),
          ],
          if (rest > 1) ...[
            const SizedBox(height: 5),
            Text('y $rest más', style: text.copyWith(color: muted)),
          ],
          Transform.translate(
            // El enlace trae su margen: así su texto parte donde lo demás.
            offset: const Offset(-AILink.padding, 0),
            child: AILink(
              key: const ValueKey('agent-today-add-pending'),
              label: 'Agregar al trabajo',
              touch: touch,
              color: linkColor,
              onPressed: onAdd,
            ),
          ),
        ],
      ),
    );
  }
}

/// Un renglón con su monto a la derecha, todos en la misma línea.
class _Line extends StatelessWidget {
  const _Line({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 12),
        right,
      ],
    );
  }
}
