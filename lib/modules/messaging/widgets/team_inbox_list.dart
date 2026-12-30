import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../services/team_chats.dart';
import '../services/team_people.dart';
import 'team_chat_parts.dart';
import 'team_face.dart';

/// El equipo, una fila por persona. Quien espera una respuesta va arriba, con
/// su pregunta y su botón.
class TeamInboxList extends StatelessWidget {
  const TeamInboxList({
    super.key,
    required this.rows,
    required this.onOpen,
    this.openingId,
    this.now,
  });

  /// Todos, también la persona que mira: aquí no se muestra.
  final List<TeamRow> rows;
  final ValueChanged<TeamRow> onOpen;

  /// El chat que se está abriendo por primera vez.
  final String? openingId;

  @visibleForTesting
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final others = [
      for (final row in rows)
        if (!row.person.me) row
    ];
    final asking = [
      for (final row in others)
        if (row.asksMe.isNotEmpty) row
    ];
    final rest = [
      for (final row in others)
        if (row.asksMe.isEmpty) row
    ];
    final at = now ?? DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in asking) ...[
          _AskingCard(
            row: row,
            now: at,
            opening: openingId == row.person.userId,
            onOpen: () => onOpen(row),
          ),
          const SizedBox(height: 12),
        ],
        if (rest.isNotEmpty)
          TeamRows(children: [
            for (final row in rest)
              _PersonRow(
                row: row,
                now: at,
                opening: openingId == row.person.userId,
                onOpen: () => onOpen(row),
              ),
          ]),
      ],
    );
  }
}

/// Filas en una sola tarjeta.
class TeamRows extends StatelessWidget {
  const TeamRows({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0)
            Divider(
              height: 1,
              indent: 74,
              color: VinabikeThemeRoles.of(context).hairline,
            ),
          child,
        ],
      ]),
    );
  }
}

class _AskingCard extends StatelessWidget {
  const _AskingCard({
    required this.row,
    required this.now,
    required this.opening,
    required this.onOpen,
  });

  final TeamRow row;
  final DateTime now;
  final bool opening;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = VinabikeThemeRoles.of(context).warning;
    final question = row.asksMe.first;
    final more = row.asksMe.length - 1;
    return Material(
      key: ValueKey('team-asking-${row.person.userId}'),
      color: tone.container,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: opening ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                TeamFace(person: row.person, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.person.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: tone.onContainer,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Row(children: [
                        Icon(Icons.schedule_rounded,
                            size: 15, color: tone.onContainer),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            question.onItAt == null
                                ? 'Te espera ${changeSince(question.at, now: now)}'
                                : 'Lo estás viendo · espera ${changeSince(question.at, now: now)}',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: tone.onContainer,
                            ),
                          ),
                        ),
                      ]),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Text(
                question.words.isEmpty ? 'Nota de voz' : question.words,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18.5,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                  color: tone.onContainer,
                ),
              ),
              if (more > 0) ...[
                const SizedBox(height: 5),
                Text(
                  more == 1 ? 'Y otra más' : 'Y $more más',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tone.onContainer,
                  ),
                ),
              ],
              const SizedBox(height: 13),
              FilledButton(
                key: ValueKey('team-answer-${row.person.userId}'),
                onPressed: opening ? null : onOpen,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(kMinInteractiveDimension),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  textStyle: theme.textTheme.labelLarge
                      ?.copyWith(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                child: const Text('Contestar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.row,
    required this.now,
    required this.opening,
    required this.onOpen,
  });

  final TeamRow row;
  final DateTime now;
  final bool opening;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final person = row.person;
    final last = row.lastAt;
    final unread = row.unread > 0;
    // Sin nada escrito todavía: si está y si le suena.
    final line = last == null
        ? [
            if (person.place case final place?) place,
            person.ringWords(now: now, short: true),
          ].join(' · ')
        : row.lastWords.isEmpty
            ? 'Mensaje'
            : row.lastWords;
    return InkWell(
      key: ValueKey('team-row-${person.userId}'),
      onTap: opening ? null : onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TeamFace(person: person, size: 46),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        person.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (last != null)
                      Text(
                        changeWhen(last, now: now, short: true),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: unread ? FontWeight.w700 : null,
                          color:
                              unread ? scheme.primary : scheme.onSurfaceVariant,
                        ),
                      ),
                  ]),
                  const SizedBox(height: 2),
                  Row(children: [
                    if (row.lastMine) ...[
                      Icon(Icons.reply_rounded,
                          size: 15, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        line.isEmpty
                            ? line
                            : line[0].toUpperCase() + line.substring(1),
                        // Un mensaje se adelanta; cuándo le suena va entero.
                        maxLines: last == null ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: unread ? FontWeight.w700 : null,
                          color: unread
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (opening)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else if (unread)
                      TeamCount(row.unread),
                  ]),
                  if (row.iAsk.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TeamWaitsLabel(row.iAsk.length == 1
                        ? 'Sin contestar'
                        : '${row.iAsk.length} sin contestar'),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un chat de varios: el de todo el taller, el de las tareas.
class TeamGroupRow extends StatelessWidget {
  const TeamGroupRow({
    super.key,
    required this.title,
    required this.words,
    required this.unread,
    required this.onOpen,
    this.at,
    this.now,
  });

  final String title;
  final String words;
  final int unread;
  final DateTime? at;
  final VoidCallback onOpen;

  @visibleForTesting
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(children: [
          CircleAvatar(
            radius: 23,
            backgroundColor: scheme.surfaceContainerHighest,
            child: Icon(Icons.groups_outlined,
                size: 23, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (at case final at?)
                    Text(
                      changeWhen(at, now: now ?? DateTime.now(), short: true),
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                ]),
                const SizedBox(height: 2),
                Row(children: [
                  Expanded(
                    child: Text(
                      words,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: unread > 0 ? FontWeight.w700 : null,
                        color: unread > 0
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (unread > 0) TeamCount(unread),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Cuántos sin leer.
class TeamCount extends StatelessWidget {
  const TeamCount(this.count, {super.key, this.quiet = false});

  final int count;

  /// De otra persona: no llama a quien mira.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final tone = quiet ? roles.neutral : roles.success;
    return Container(
      margin: const EdgeInsets.only(left: 8),
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone.accent,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: TextStyle(
          fontSize: 12.5,
          height: 1,
          fontWeight: FontWeight.w800,
          color: tone.onAccent,
        ),
      ),
    );
  }
}

/// El computador del taller con la cuenta de alguien que ya salió: a quién le
/// escribieron y dónde lo lee. Nunca qué dice.
class TeamDeskList extends StatelessWidget {
  const TeamDeskList({super.key, required this.rows});

  final List<TeamRow> rows;

  @override
  Widget build(BuildContext context) {
    final here = [
      for (final row in rows)
        if (row.person.here && !row.person.me) row
    ];
    final owner = rows.where((row) => row.person.me).firstOrNull;
    final waiting = [
      for (final row in rows)
        if (!row.person.me) ...[row.unread]
    ].fold(0, (sum, count) => sum + count);
    return Column(children: [
      for (final row in here)
        _DeskRow(
          person: row.person,
          line: switch ((row.unseen, row.unseenFrom)) {
            (0, _) => 'Sin mensajes nuevos',
            (_, final from?) => '$from le escribió',
            _ => 'Le escribieron',
          },
          trailing: row.unseen > 0 && row.person.phone != null
              ? _OnPhone(phone: row.person.phone!)
              : null,
        ),
      if (owner != null)
        _DeskRow(
          person: owner.person,
          line: owner.person.place ?? 'Fuera del taller',
          trailing: waiting > 0 ? TeamCount(waiting, quiet: true) : null,
        ),
    ]);
  }
}

class _DeskRow extends StatelessWidget {
  const _DeskRow({required this.person, required this.line, this.trailing});

  final TeamPerson person;
  final String line;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(children: [
        TeamFace(person: person, size: 46),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                person.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              Text(
                line,
                style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (trailing case final trailing?) trailing,
      ]),
    );
  }
}

class _OnPhone extends StatelessWidget {
  const _OnPhone({required this.phone});

  final String phone;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.fromLTRB(9, 7, 12, 7),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.smartphone_rounded, size: 18, color: tone.onContainer),
        const SizedBox(width: 6),
        Text(
          'En su $phone',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: tone.onContainer,
          ),
        ),
      ]),
    );
  }
}
