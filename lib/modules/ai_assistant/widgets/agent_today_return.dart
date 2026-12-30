import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/utils/shop_time.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart' show AgentTodayFact;
import '../models/agent_today_sheet_copy.dart' show agentTodayShownLine;
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart' show AgentTodayOutcome;
import 'agent_today_card.dart';
import 'ai_row_button.dart';

// Lo que vuelve solo (20261231211000): elegir qué espera una fila, en su ficha, y
// la lista de las que están esperando.

IconData _icon(AgentTodayWaitFor what) => switch (what) {
      AgentTodayWaitFor.reply => Icons.chat_bubble_outline,
      AgentTodayWaitFor.part => Icons.inventory_2_outlined,
      AgentTodayWaitFor.bank => Icons.account_balance_outlined,
      AgentTodayWaitFor.visit => Icons.directions_walk,
      AgentTodayWaitFor.day => Icons.wb_sunny_outlined,
    };

/// Un día elegido en el calendario. La base acepta hasta sesenta días.
Future<AgentTodayWait?> _pickDay(BuildContext context, DateTime now) async {
  final here = shopTime(now);
  final today = DateTime(here.year, here.month, here.day);
  final day = await showDatePicker(
    context: context,
    initialDate: today.add(const Duration(days: 2)),
    firstDate: today.add(const Duration(days: 1)),
    lastDate: today.add(const Duration(days: 59)),
    helpText: 'Que vuelva',
  );
  return day == null
      ? null
      : AgentTodayWait(
          what: AgentTodayWaitFor.day,
          // Temprano, para que esté al abrir.
          until: shopClockToUtc(day.year, day.month, day.day, 8),
        );
}

/// En qué queda una fila que se deja esperando.
AgentTodayOutcome agentTodayWaitOutcome(
  AgentTodayWait wait, {
  required DateTime now,
  required Future<String?> Function() undo,
}) =>
    AgentTodayOutcome(
      agentTodayWaitSaid(wait, now: now),
      detail: agentTodayWaitLimit(wait, now: now),
      undo: undo,
    );

/// «Que vuelva»: en la ficha, cada manera en su renglón y con su tope a la
/// derecha.
class AgentTodayReturnWays extends StatelessWidget {
  const AgentTodayReturnWays({
    super.key,
    required this.ways,
    required this.now,
    required this.onChoose,
  });

  final List<AgentTodayWait> ways;
  final DateTime now;
  final ValueChanged<AgentTodayWait> onChoose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 2, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 9),
            child: Text(
              'Que vuelva',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final (index, way) in ways.indexed) ...[
            if (index > 0) const SizedBox(height: 7),
            _Way(
              key: ValueKey(
                  'agent-today-return-${way.what.code}-${way.who ?? ''}'),
              icon: _icon(way.what),
              label: agentTodayWaitLabel(way, now: now),
              limit: agentTodayWaitLimit(way, now: now),
              onTap: () => onChoose(way),
            ),
          ],
          const SizedBox(height: 7),
          _Way(
            key: const ValueKey('agent-today-return-other'),
            icon: Icons.calendar_today_outlined,
            label: 'Otro día',
            onTap: () async {
              final way = await _pickDay(context, now);
              if (way != null) onChoose(way);
            },
          ),
        ],
      ),
    );
  }
}

class _Way extends StatelessWidget {
  const _Way({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.limit,
  });

  final IconData icon;
  final String label;
  final String? limit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Semantics(
      button: true,
      label: limit == null ? label : '$label, $limit',
      excludeSemantics: true,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: touch ? 48 : 42),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              child: Row(children: [
                Icon(icon, size: 19, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (limit case final limit?) ...[
                  const SizedBox(width: 10),
                  Text(
                    limit,
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Las que esperan: qué es cada una, qué espera, y «Traer».
class AgentTodayReturns extends StatelessWidget {
  const AgentTodayReturns({
    super.key,
    required this.cards,
    required this.now,
    required this.touch,
    required this.onOpen,
  });

  final List<AgentTodayCard> cards;
  final DateTime now;
  final bool touch;
  final ValueChanged<AgentTodayItem> onOpen;

  /// Vuelve con todo lo de su trabajo, como se dejó.
  Future<void> _bring(BuildContext context, AgentTodayCard card) async {
    final controller = context.read<AgentTodayController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final error = await controller.run<Object?>(card.item,
        () => controller.markAll(card.items, AgentTodayDecision.back));
    if (error == null) return;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('No se pudo traer')));
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, card) in cards.indexed) ...[
          if (index > 0) const AgentTodayRule(),
          _row(context, controller, card),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, AgentTodayController controller,
      AgentTodayCard card) {
    final item = card.item;
    final title = agentTodayShownLine(item, controller.today, now: now).title;
    final wait = item.wait;
    final row = agentTodayRow(
      context,
      icon: wait == null ? null : _icon(wait.what),
      title: title,
      facts: [
        if (wait != null) ...[
          AgentTodayFact(agentTodayWaitLabel(wait, now: now), step: true),
          if (agentTodayWaitLimit(wait, now: now) case final limit?)
            // «o el 19 ene» baja entero.
            AgentTodayFact(limit.replaceAll(' ', '\u00A0')),
        ],
      ],
      touch: touch,
      showAllText: false,
      button: AIRowButton(
        key: ValueKey('agent-today-bring-${item.key}'),
        label: 'Traer',
        busy: controller.isBusy(item.key),
        touch: touch,
        width: agentTodayButtonWidth(touch: touch),
        semanticLabel: 'Traer: $title',
        onPressed: () => unawaited(_bring(context, card)),
      ),
    );
    return agentTodayHasSheet(item)
        ? InkWell(onTap: () => onOpen(item), child: row)
        : row;
  }
}
