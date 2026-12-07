import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../services/conversation_job_events.dart';

/// Un hecho del trabajo como una línea centrada en la conversación (B2.3):
/// «Presupuesto enviado · $43.000 · 12:33», «Aprobado · WhatsApp · $43.000
/// · 12:36», «Estado: Terminado · 14:49». No es un mensaje: no se responde ni
/// se reenvía, y el cliente no lo ve.
class ConversationJobEventLine extends StatelessWidget {
  const ConversationJobEventLine({
    super.key,
    required this.event,
    this.withJobNumber = false,
    this.withDate = false,
  });

  final ConversationJobEvent event;

  /// Con más de un trabajo en el chat, la línea dice de cuál es.
  final bool withJobNumber;

  /// El hecho es de otro día que el mensaje que lo precede: va con el día.
  final bool withDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final text = event.line(withJobNumber: withJobNumber, withDate: withDate);
    final (IconData icon, Color iconColor) = switch (event.kind) {
      ConversationJobEventKind.quoteSent => (
          Icons.request_quote_outlined,
          scheme.onSurfaceVariant,
        ),
      ConversationJobEventKind.approved ||
      ConversationJobEventKind.changeApproved =>
        (Icons.verified_outlined, roles.success.accent),
      ConversationJobEventKind.approvalUndone => (
          Icons.undo_rounded,
          roles.warning.accent,
        ),
      ConversationJobEventKind.status => (
          Icons.timeline_rounded,
          scheme.onSurfaceVariant,
        ),
    };
    return Semantics(
      container: true,
      label: text,
      excludeSemantics: true,
      child: Padding(
        key: ValueKey<String>('conversation-job-event-${event.eventId}'),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 14, color: iconColor),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
