import 'package:flutter/material.dart';

import '../../messaging/models/chat_reply_sheet.dart';
import '../../messaging/models/message.dart';
import '../../messaging/services/messaging_attachment_service.dart';
import '../../messaging/widgets/chat_audio_message.dart';
import '../models/agent_today_reply_copy.dart';
import 'agent_today_media.dart';
import 'ai_assistant_surfaces.dart';

/// Lo último que se conversó: a la izquierda quien escribe, a la derecha el
/// taller. La hora va una vez por cada seguidilla.
class ReplyThread extends StatelessWidget {
  const ReplyThread({super.key, required this.messages, required this.now});

  final List<ChatReplyMessage> messages;
  final DateTime now;

  /// Seguidos y de la misma persona se leen como uno solo.
  static bool _together(ChatReplyMessage one, ChatReplyMessage next) =>
      one.fromCustomer == next.fromCustomer &&
      one.by == next.by &&
      one.isAutomatic == next.isAutomatic &&
      next.message.createdAt.difference(one.message.createdAt).inMinutes < 30;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(
      fontSize: 12,
      height: 1.3,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AISurface.inset - 2, 13, AISurface.inset - 2, 12),
      child: LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth * 0.86;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, message) in messages.indexed) ...[
              Align(
                alignment: message.fromCustomer
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: _Said(message: message, width: width),
                ),
              ),
              if (index == messages.length - 1 ||
                  !_together(message, messages[index + 1]))
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      4, 3, 4, index == messages.length - 1 ? 0 : 11),
                  child: Text(
                    agentTodayReplyStamp(message, now: now),
                    textAlign:
                        message.fromCustomer ? TextAlign.left : TextAlign.right,
                    style: muted,
                  ),
                )
              else
                const SizedBox(height: 4),
            ],
          ],
        );
      }),
    );
  }
}

/// Un mensaje, con su foto o su audio como llegó.
class _Said extends StatelessWidget {
  const _Said({required this.message, required this.width});

  final ChatReplyMessage message;
  final double width;

  static const _radius = 14.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ours = !message.fromCustomer && !message.isAutomatic;
    final fill = ours ? scheme.primaryContainer : scheme.surfaceContainerHigh;
    final ink = ours
        ? scheme.onPrimaryContainer
        : message.isAutomatic
            ? scheme.onSurfaceVariant
            : scheme.onSurface;
    final sent = message.message;
    final text = agentTodayReplyText(message);

    Widget bubble(Widget child, {EdgeInsets? padding}) => DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(_radius),
          ),
          child: Padding(
            padding: padding ??
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: child,
          ),
        );
    Widget words(String text) => bubble(Text(
          text,
          // Un aviso del ERP se reconoce por su comienzo; lo que alguien
          // escribió va entero.
          maxLines: message.isAutomatic ? 3 : null,
          overflow: message.isAutomatic ? TextOverflow.ellipsis : null,
          style: TextStyle(fontSize: 14.2, height: 1.36, color: ink),
        ));

    if (message.isPhoto || message.isSticker) {
      final side =
          message.isSticker ? 88.0 : (width * 0.72).clamp(120.0, 220.0);
      return Column(
        crossAxisAlignment: message.fromCustomer
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          AgentTodayPhoto(
            message: sent,
            width: side,
            height: side,
            radius: _radius,
          ),
          if (text != null) ...[const SizedBox(height: 4), words(text)],
        ],
      );
    }
    if (message.isAudio) {
      return bubble(
        ChatAudioMessage(
          message: sent,
          // Los colores del otro lado: esta burbuja es clara en los dos.
          isMe: false,
          width: width - 24,
          resolveUrl: () => _audioUrl(sent),
        ),
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 8),
      );
    }
    if (sent.type == 'file' || sent.type == 'video') {
      return Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(_radius),
          onTap: () => openChatFile(context, sent),
          child: bubble(Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
              sent.type == 'video'
                  ? Icons.play_circle_outline
                  : Icons.insert_drive_file_outlined,
              size: 19,
              color: ink,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text ??
                    '${sent.metadata['filename'] ?? (sent.type == 'video' ? 'Video' : 'Archivo')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, height: 1.35, color: ink),
              ),
            ),
          ])),
        ),
      );
    }
    return words(text ?? message.text ?? 'Mensaje sin texto');
  }

  /// La copia que se puede escuchar en cualquier equipo, si ya se hizo.
  static Future<String?> _audioUrl(Message message) {
    final files = MessagingAttachmentService();
    final playable = MessagingAttachmentService.playbackStoragePath(message);
    return playable == null
        ? files.createCachedPreviewSignedUrl(message)
        : files.createSignedUrlForPath(playable);
  }
}
