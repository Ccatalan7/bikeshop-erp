import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/notification_deep_link.dart';
import '../services/team_people.dart';
import 'supplier_chat_strip.dart';

/// Bajo el nombre, en un chat directo del equipo: si la otra persona está en el
/// taller y si lo que se le escriba le va a sonar.
class TeamRingLine extends StatefulWidget {
  const TeamRingLine({
    super.key,
    required this.userId,
    required this.fallback,
    this.lastMessageAt,
    this.compact = false,
    this.hourBelow = false,
    this.now,
  });

  final String userId;

  /// Lo que va mientras no se sabe.
  final String fallback;

  /// Cambia con cada mensaje: entonces se vuelve a mirar.
  final DateTime? lastMessageAt;
  final bool compact;

  /// Lo último que escribí espera y dice bajo él cuándo llega: aquí, sólo si
  /// está en el taller.
  final bool hourBelow;

  @visibleForTesting
  final DateTime? now;

  @override
  State<TeamRingLine> createState() => _TeamRingLineState();
}

class _TeamRingLineState extends State<TeamRingLine> {
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _look();
    // Alguien llega, se va o el taller abre con el chat a la vista.
    _again = Timer.periodic(const Duration(minutes: 2), (_) {
      if (mounted && TickerMode.of(context)) _look();
    });
  }

  @override
  void didUpdateWidget(TeamRingLine old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId ||
        old.lastMessageAt != widget.lastMessageAt) {
      _look();
    }
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  void _look() => unawaited(
      TeamPeople.shared.refresh(freshFor: const Duration(seconds: 30)));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final style = TextStyle(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    return ListenableBuilder(
      listenable: TeamPeople.shared,
      builder: (context, _) {
        final person = TeamPeople.shared.of(widget.userId);
        if (person == null) {
          return Text(widget.fallback,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
        }
        final opening = person.rings == TeamRings.opening;
        final placeOnly = widget.hourBelow && opening && person.place != null;
        final words = [
          // En un teléfono cabe una de las dos: con el taller cerrado, la hora.
          if (person.place case final place?
              when !widget.compact || !opening || placeOnly)
            place,
          if (!placeOnly)
            person.ringWords(
                now: widget.now ?? DateTime.now(), short: widget.compact),
        ].join(' · ');
        final (icon, color) = switch (person.rings) {
          TeamRings.now => (
              Icons.notifications_active_outlined,
              roles.success.accent
            ),
          TeamRings.opening => (Icons.schedule_rounded, roles.warning.accent),
          TeamRings.no => (
              Icons.notifications_off_outlined,
              roles.danger.accent
            ),
        };
        return Row(
          key: const ValueKey('team-ring-line'),
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                words[0].toUpperCase() + words.substring(1),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A esa persona no le suena: qué le falta, y el enlace con los pasos para
/// mandárselo. Si le suena no ocupa lugar.
class TeamSilentStrip extends StatelessWidget {
  const TeamSilentStrip({
    super.key,
    required this.userId,
    this.compact = false,
  });

  final String userId;
  final bool compact;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: noticesHereLink));
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Enlace copiado')));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TeamPeople.shared,
        builder: (context, _) {
          final person = TeamPeople.shared.of(userId);
          if (person == null || person.rings != TeamRings.no) {
            return const SizedBox.shrink();
          }
          return SupplierChatStrip(
            name: 'team-silent',
            label: 'Los avisos de ${person.name}',
            heading: '${person.name} no recibe avisos',
            line: TextSpan(text: person.silenceWords),
            open: false,
            compact: compact,
            onToggle: null,
            action: 'Copiar enlace',
            actionName: 'copy',
            onAction: () => unawaited(_copy(context)),
          );
        },
      );
}
