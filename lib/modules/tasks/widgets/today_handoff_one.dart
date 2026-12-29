import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/device_identity.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../models/today_handoff.dart';
import '../models/today_turn.dart';
import '../services/today_handoff_service.dart';
import 'today_handoff_parts.dart';
import 'today_handoff_to.dart';

/// En qué quedó pasar una sola cosa: `Para Beto`, `hoy hasta las 19:00`, y cómo
/// se deshace.
@immutable
class TodayHandoffDone {
  const TodayHandoffDone({required this.title, this.detail, this.undo});

  final String title;
  final String? detail;

  /// Devuelve si se pudo. Nulo si no se deshace desde aquí.
  final Future<bool> Function()? undo;
}

/// «Pasar a alguien», para el pie de la ficha de una cosa: a quién, una nota y
/// un botón. Vacío mientras esté apagado ([isAvailable]).
class TodayHandoffOne extends StatefulWidget {
  const TodayHandoffOne({
    super.key,
    required this.card,
    required this.onDone,
    this.clock = DateTime.now,
  });

  final AgentTodayCard card;
  final ValueChanged<TodayHandoffDone> onDone;
  final DateTime Function() clock;

  /// ¿Se puede pasar a alguien? Apagado, o si no es algo que se pase, no.
  static bool isAvailable(AgentToday? today, AgentTodayCard card) =>
      today?.team != null &&
      today!.team!.people.length > 1 &&
      TodayTurn.canHand(card);

  @override
  State<TodayHandoffOne> createState() => _TodayHandoffOneState();
}

class _TodayHandoffOneState extends State<TodayHandoffOne> {
  late final DateTime _openedAt = widget.clock();
  late final _note = TextEditingController(text: todayNoteOf(widget.card.item));
  TodayHandoffTo? _to;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(TodayPerson? giver) async {
    final to = _to;
    if (to == null || _busy) return;
    final today = context.read<AgentTodayController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final now = widget.clock().toUtc();
    void say(String text) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    setState(() => _busy = true);
    try {
      final person = to.person;
      if (person == null) {
        await TodayHandoffService.shared.release([
          for (final item in widget.card.items)
            if (item.assignee?.id case final id?) id,
        ]);
        widget.onDone(const TodayHandoffDone(title: 'De todos'));
      } else {
        final note = _note.text.trim();
        final result = await TodayHandoffService.shared.assign(
          handoffId: const Uuid().v4(),
          employeeId: person.employeeId,
          day: to.day!,
          items: todayHandoffItems(
            [widget.card],
            noteOf: (_) => note.isEmpty ? null : note,
          ),
          source: TodayHandoffSource.row,
          fromId: giver?.employeeId,
          openedAt: _openedAt,
        );
        if (result.left.isEmpty) {
          final skipped = result.skipped.firstOrNull;
          final why = skipped == null
              ? 'ya está hecha'
              : todaySkipText(skipped, to: person.name);
          say('No quedó: $why');
        } else {
          widget.onDone(TodayHandoffDone(
            title: 'Para ${person.name}',
            detail: todayPersonWhen(person, day: to.day!, now: now),
            undo: () async {
              try {
                await TodayHandoffService.shared.undo(result.handoffId);
                unawaited(today.refresh());
                return true;
              } catch (_) {
                return false;
              }
            },
          ));
        }
      }
      unawaited(today.refresh());
    } catch (_) {
      say('No se pudo pasar');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = context.watch<AgentTodayController>().today;
    final team = today?.team;
    if (team == null) return const SizedBox.shrink();
    final giver = team.viewer(phone: DeviceIdentity.isPhone);
    final holder = widget.card.item.assignee;
    bool can(TodayPerson person) =>
        TodayTurn.canTake(person, widget.card) &&
        // A quien ya la tiene no se le pasa de nuevo.
        !(holder?.id != null && holder?.employeeId == person.employeeId);
    final to = _to ??= TodayHandoffTo.first(team, giver: giver, canPick: can);
    final person = to?.person;
    return TodayHandoffFooter(
      team: team,
      giver: giver,
      to: to,
      now: widget.clock().toUtc(),
      canPick: can,
      offersEveryone: holder?.id != null,
      onChanged: (to) => setState(() => _to = to),
      note: person == null
          ? null
          : TodayNoteField(
              key: const ValueKey('today-handoff-one-note'),
              controller: _note,
              about:
                  agentTodayLine(widget.card.item, now: widget.clock().toUtc())
                      .title,
            ),
      button: TodayBigButton(
        key: const ValueKey('today-handoff-one-send'),
        label: to == null
            ? 'Nadie disponible'
            : person == null
                ? 'Devolver a la lista'
                : person.employeeId == giver?.employeeId && person.isMe
                    ? 'Dejármela'
                    : 'Pasar a ${person.name}',
        busy: _busy,
        onPressed: to == null ? null : () => unawaited(_run(giver)),
      ),
    );
  }
}
