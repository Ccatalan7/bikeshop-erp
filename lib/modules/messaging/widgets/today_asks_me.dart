import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../../../shared/widgets/person_face.dart';
import '../../ai_assistant/widgets/agent_today_card.dart'
    show agentTodayButtonWidth;
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../tasks/widgets/today_faces.dart' show todayFaceIndent;
import '../services/team_chats.dart';
import '../services/team_desk.dart';

/// En «Hoy», lo que un compañero preguntó y todavía espera: una fila por
/// persona, con lo que lleva más tiempo esperando. Vacía no ocupa lugar.
class TodayAsksMe extends StatefulWidget {
  const TodayAsksMe({super.key, required this.touch, this.clock});

  final bool touch;
  final DateTime Function()? clock;

  @override
  State<TodayAsksMe> createState() => _TodayAsksMeState();
}

class _TodayAsksMeState extends State<TodayAsksMe> {
  final _changes = Listenable.merge([TeamChats.shared, TeamDesk.shared]);

  /// Un compañero por fila, primero el que lleva más tiempo esperando.
  List<TeamRow> get _rows => [
        for (final row in TeamChats.shared.rows)
          if (row.asksMe.isNotEmpty) row
      ]..sort((a, b) => a.asksMe.first.at.compareTo(b.asksMe.first.at));

  @override
  void initState() {
    super.initState();
    _changes.addListener(_changed);
    _askWhoIsHere();
  }

  @override
  void dispose() {
    _changes.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    _askWhoIsHere();
    if (mounted) setState(() {});
  }

  /// Antes de mostrar lo de alguien en el computador del taller: si ya salió, lo
  /// suyo está en su celular.
  void _askWhoIsHere() {
    if (_rows.isNotEmpty) unawaited(TeamDesk.shared.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final desk = TeamDesk.shared;
    final rows = desk.away || !desk.known ? const <TeamRow>[] : _rows;
    if (rows.isEmpty) return const SizedBox.shrink();
    final now = (widget.clock ?? DateTime.now)();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AISurface.rows(
        key: const ValueKey('today-asks-me'),
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            _AsksMe(row: row, touch: widget.touch, now: now),
          ],
        ],
      ),
    );
  }
}

class _AsksMe extends StatelessWidget {
  const _AsksMe({required this.row, required this.touch, required this.now});

  final TeamRow row;
  final bool touch;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warning = VinabikeThemeRoles.of(context).warning;
    final person = row.person;
    final oldest = row.asksMe.first;
    final many = row.asksMe.length;
    void open() =>
        context.read<RightToolbarService>().openChat(oldest.chatId, team: true);
    final said = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          many == 1 ? person.name : '${person.name} · $many por contestar',
          style: TextStyle(
            fontSize: touch ? 15 : 14.5,
            height: 1.25,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        // Lo preguntado se corta antes de irse: sin él la fila no dice nada.
        Text(
          oldest.words,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.4,
            height: 1.35,
            color: scheme.onSurfaceVariant,
          ),
        ),
        Text(
          'Espera ${changeSince(oldest.at, now: now)}',
          style: TextStyle(
            fontSize: 12.8,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: scheme.brightness == Brightness.dark
                ? warning.accent
                : warning.onContainer,
          ),
        ),
      ],
    );
    final button = AIRowButton(
      key: ValueKey('today-answer-${person.userId}'),
      label: 'Contestar',
      busy: false,
      touch: touch,
      width: agentTodayButtonWidth(touch: touch),
      semanticLabel: 'Contestarle a ${person.name}',
      onPressed: open,
    );
    // Con letra grande el botón baja, como en las demás filas.
    final isLarge = MediaQuery.textScalerOf(context).scale(100) > 115;
    return InkWell(
      onTap: open,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AISurface.inset,
          vertical: touch ? 9 : 11,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Row(children: [
            SizedBox(
              width: todayFaceIndent,
              child: Align(
                alignment: Alignment.centerLeft,
                child: PersonFace(
                  id: person.userId,
                  name: person.name,
                  photo: person.photo,
                  size: 34,
                  here: person.here,
                ),
              ),
            ),
            Expanded(child: said),
            if (!isLarge) ...[const SizedBox(width: 12), button],
          ]),
          if (isLarge) ...[const SizedBox(height: 6), button],
        ]),
      ),
    );
  }
}
