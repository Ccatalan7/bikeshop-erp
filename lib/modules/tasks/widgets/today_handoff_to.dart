import 'package:flutter/material.dart';

import '../models/today_handoff.dart';
import '../models/today_turn.dart';
import 'today_handoff_parts.dart';

/// A quién se le pasa y para qué día. Sin [person], vuelve a la lista de todos.
@immutable
class TodayHandoffTo {
  const TodayHandoffTo({required TodayPerson this.person, required this.day});
  const TodayHandoffTo.everyone()
      : person = null,
        day = null;

  final TodayPerson? person;
  final DateTime? day;

  bool get isEveryone => person == null;

  /// Quien sigue a [giver], o el primero que pueda recibir.
  static TodayHandoffTo? first(
    TodayTeam team, {
    required TodayPerson? giver,
    bool Function(TodayPerson person)? canPick,
  }) {
    bool can(TodayPerson person) => canPick?.call(person) ?? true;
    final next = team.person(giver?.nextId);
    if (next != null && can(next)) {
      return TodayHandoffTo(person: next, day: giver!.nextDay ?? team.day);
    }
    for (final person in team.people) {
      if (person.employeeId != giver?.employeeId &&
          person.day != null &&
          can(person)) {
        return TodayHandoffTo(person: person, day: person.day);
      }
    }
    return null;
  }

  /// Los días en que [person] podría: hoy si está, y los que suele venir.
  static List<DateTime> daysOf(TodayPerson person, {required DateTime today}) =>
      [
        if (person.isHere || person.isRemote) today,
        if (!person.isRemote)
          for (final shift in person.shifts)
            if (!(person.isHere && shift.day == today)) shift.day,
      ];
}

/// El pie de pasar pendientes: a quién y el botón que lo hace. Es el mismo para
/// varias cosas y para una sola.
///
/// Quien sigue ya viene elegido, con el día de su turno, y casi nunca se
/// cambia: va en una línea, y al tocarla salen los demás y los otros días.
class TodayHandoffFooter extends StatefulWidget {
  const TodayHandoffFooter({
    super.key,
    required this.team,
    required this.giver,
    required this.to,
    required this.now,
    required this.onChanged,
    required this.button,
    this.note,
    this.canPick,
    this.offersEveryone = false,
  });

  final TodayTeam team;

  /// Quien las pasa. También se las puede quedar para otro turno: va al final.
  final TodayPerson? giver;
  final TodayHandoffTo? to;
  final DateTime now;
  final ValueChanged<TodayHandoffTo> onChanged;
  final Widget button;

  /// La nota, cuando es una sola cosa.
  final Widget? note;

  /// ¿Puede con lo que se está pasando? Nulo: cualquiera.
  final bool Function(TodayPerson person)? canPick;

  /// Algo de lo marcado ya lo tiene alguien: se puede devolver.
  final bool offersEveryone;

  @override
  State<TodayHandoffFooter> createState() => _TodayHandoffFooterState();
}

class _TodayHandoffFooterState extends State<TodayHandoffFooter> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final team = widget.team;
    final to = widget.to;
    final giverId = widget.giver?.employeeId;
    final days = to?.person == null
        ? const <DateTime>[]
        : TodayHandoffTo.daysOf(to!.person!, today: team.day);
    if (!_open && to != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _Chosen(
            name: _nameOf(to),
            when: _whenOf(to),
            onTap: () => setState(() => _open = true),
          ),
          if (widget.note case final note?)
            Padding(padding: const EdgeInsets.only(top: 9), child: note),
          SizedBox(height: widget.note == null ? 6 : 10),
          widget.button,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Choices(
          children: [
            for (final person in team.people)
              if (person.employeeId != giverId) _choiceOf(person),
            if (widget.giver case final giver?) _choiceOf(giver, isGiver: true),
            if (widget.offersEveryone)
              TodayChoice(
                key: const ValueKey('today-handoff-to-everyone'),
                label: 'Todos',
                detail: 'sin nadie',
                selected: to?.isEveryone ?? false,
                onTap: () => widget.onChanged(const TodayHandoffTo.everyone()),
              ),
          ],
        ),
        if (days.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final day in days)
                  TodayChoice(
                    key: ValueKey('today-handoff-day-${day.day}'),
                    label: _capital(todayDayName(day, now: widget.now)),
                    selected: day == to!.day,
                    onTap: () => widget.onChanged(
                      TodayHandoffTo(person: to.person!, day: day),
                    ),
                  ),
              ],
            ),
          ),
        if (widget.note case final note?)
          Padding(padding: const EdgeInsets.only(top: 9), child: note),
        const SizedBox(height: 10),
        widget.button,
      ],
    );
  }

  String _nameOf(TodayHandoffTo to) => switch (to.person) {
        null => 'Todos',
        final person =>
          person.employeeId == widget.giver?.employeeId && person.isMe
              ? 'Yo'
              : person.name,
      };

  String _whenOf(TodayHandoffTo to) => switch (to.person) {
        null => 'sin nadie',
        final person => todayPersonWhen(person, day: to.day!, now: widget.now),
      };

  Widget _choiceOf(TodayPerson person, {bool isGiver = false}) {
    final to = widget.to;
    final selected = to?.person?.employeeId == person.employeeId;
    final day = selected
        ? to!.day
        : person.employeeId == widget.giver?.nextId
            ? widget.giver!.nextDay ?? person.day
            : person.day;
    final can = widget.canPick?.call(person) ?? true;
    return TodayChoice(
      key: ValueKey('today-handoff-to-${person.employeeId}'),
      label: isGiver && person.isMe ? 'Yo' : person.name,
      detail: !can
          ? 'no puede abrirla'
          : day == null
              ? 'sin turno'
              : todayPersonWhen(person, day: day, now: widget.now, short: true),
      selected: selected,
      onTap: !can || day == null
          ? null
          : () => widget.onChanged(TodayHandoffTo(person: person, day: day)),
    );
  }

  static String _capital(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
}

/// A quién va, en una línea que se abre para cambiarlo.
class _Chosen extends StatelessWidget {
  const _Chosen({required this.name, required this.when, required this.onTap});

  final String name;
  final String when;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      label: 'A quién: $name, $when. Cambiar',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('today-handoff-change'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: todayTouch(context) ? 48 : 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: name,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      TextSpan(text: '  $when'),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.6,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.expand_more,
                    size: 22, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Todas del mismo ancho, hasta tres por fila; con más gente bajan. Con letra
/// grande, de a dos.
class _Choices extends StatelessWidget {
  const _Choices({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 7.0;
        final fits = ((constraints.maxWidth + gap) / (106 * scale + gap))
            .floor()
            .clamp(1, 3);
        // Cuatro quedan de a dos: tres y una sola abajo se ve cojo.
        final wanted = children.length == 4 ? 2 : children.length;
        final columns = wanted < fits ? wanted : fits;
        final width =
            (constraints.maxWidth - gap * (columns - 1)) / columns - 0.01;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}
