import 'package:flutter/material.dart';

import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/widgets/agent_today_card.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/today_handoff.dart';
import '../models/today_turn.dart';
import 'today_handoff_parts.dart';

/// Al que le queda poco de turno se le ofrece pasar lo que queda, en una línea:
/// no desplaza lo que no espera.
class TodayHandoffStrip extends StatelessWidget {
  const TodayHandoffStrip({
    super.key,
    required this.viewer,
    required this.next,
    required this.count,
    required this.onOpen,
  });

  final TodayPerson viewer;
  final TodayPerson next;
  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final at = viewer.leavesAt ?? viewer.until;
    final touch = todayTouch(context);
    return AISurface(
      child: agentTodayRow(
        context,
        icon: Icons.schedule,
        title:
            at == null ? 'Fin de turno' : 'Turno hasta ${agentTodayClock(at)}',
        facts: [
          AgentTodayFact(count == 1 ? 'queda 1' : 'quedan $count'),
          AgentTodayFact('sigue ${next.name}'),
        ],
        touch: touch,
        button: AIRowButton(
          key: const ValueKey('today-handoff-open'),
          label: 'Pasar',
          busy: false,
          touch: touch,
          width: agentTodayButtonWidth(touch: touch),
          semanticLabel: 'Pasar lo que queda a ${next.name}',
          onPressed: onOpen,
        ),
      ),
    );
  }
}

/// Lo que le dejaron a quien mira: primero, con quién y a qué hora.
class TodayMine extends StatelessWidget {
  const TodayMine({super.key, required this.turn, required this.handlers});

  final TodayTurn turn;
  final AgentTodayHandlers handlers;

  @override
  Widget build(BuildContext context) {
    final viewer = turn.viewer!;
    // En el orden de la lista; el encabezado cambia con quien la dejó.
    final givers = <String?, List<int>>{};
    for (final (index, card) in turn.mine.indexed) {
      final by = card.item.assignee?.byName;
      givers.putIfAbsent(by == viewer.name ? null : by, () => []).add(index);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AISurfaceTitle(
          title: viewer.isMe ? 'Para ti' : 'Para ${viewer.name}',
          trailing: '${turn.mine.length}',
        ),
        for (final (position, giver) in givers.keys.indexed) ...[
          if (position > 0) const SizedBox(height: 10),
          AISurface.rows(
            children: [
              if (giver != null) ...[
                _From(
                  text: todayGivenBy(
                    turn.mine[givers[giver]!.last].item,
                    viewerId: viewer.employeeId,
                    now: handlers.now,
                  )!,
                ),
                const AISurfaceRule(),
              ],
              for (final (index, at) in givers[giver]!.indexed) ...[
                if (index > 0) const AISurfaceRule(),
                AgentTodayCardRows(card: turn.mine[at], handlers: handlers),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _From extends StatelessWidget {
  const _From({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AISurface.inset,
          vertical: 9,
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Lo que tiene un compañero que está en el taller, en una línea por persona.
class TodayOthers extends StatefulWidget {
  const TodayOthers({super.key, required this.turn, required this.handlers});

  final TodayTurn turn;
  final AgentTodayHandlers handlers;

  @override
  State<TodayOthers> createState() => _TodayOthersState();
}

class _TodayOthersState extends State<TodayOthers> {
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final turn = widget.turn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AISurfaceTitle(title: 'Las tiene otro'),
        AISurface.rows(
          children: [
            for (final (index, other) in turn.others.indexed) ...[
              if (index > 0) const AISurfaceRule(),
              _person(context, other.person, other.cards.length),
              if (_open.contains(other.person.employeeId))
                for (final card in other.cards) ...[
                  const AISurfaceRule.inner(indent: agentTodayTextIndent),
                  AgentTodayCardRows(card: card, handlers: widget.handlers),
                ],
            ],
          ],
        ),
      ],
    );
  }

  Widget _person(BuildContext context, TodayPerson person, int left) {
    final scheme = Theme.of(context).colorScheme;
    final open = _open.contains(person.employeeId);
    final done = person.given - person.left;
    final detail = [
      if (done > 0) '$done de ${person.given} resueltas',
      if (person.until case final until?) 'hasta las ${agentTodayClock(until)}',
    ].join(' · ');
    return Semantics(
      expanded: open,
      child: InkWell(
        key: ValueKey('today-others-${person.employeeId}'),
        onTap: () => setState(() => open
            ? _open.remove(person.employeeId)
            : _open.add(person.employeeId)),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: todayTouch(context) ? 56 : 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AISurface.inset,
              vertical: 9,
            ),
            child: Row(
              children: [
                Icon(Icons.person_outline,
                    size: 19, color: scheme.onSurfaceVariant),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        person.name,
                        style: TextStyle(
                          fontSize: 14.8,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (detail.isNotEmpty)
                        Text(
                          detail,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  '$left',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
