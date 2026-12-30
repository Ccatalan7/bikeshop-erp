import 'package:flutter/material.dart';

import '../../messaging/models/message.dart';
import '../../messaging/services/chat_media_cache.dart';
import '../../messaging/services/messaging_attachment_service.dart';
import '../../messaging/widgets/chat_attachment_viewer.dart';
import '../../messaging/widgets/chat_media_thumbnail.dart';

// Lo que llegó por un chat, a la vista en una ficha de «Hoy», con la misma copia
// del equipo que usa el chat.

/// Abre entera la foto o el archivo de [message].
Future<void> openChatFile(
  BuildContext context,
  Message message, {
  String? fileName,
}) async {
  final key = ChatMediaCache.keyFor(message);
  String? url;
  try {
    url = await MessagingAttachmentService()
        .createCachedPreviewSignedUrl(message);
  } catch (error) {
    debugPrint('[AgentToday] file url: $error');
  }
  if (!context.mounted) return;
  final metadata = message.metadata;
  final name = fileName ?? '${metadata['filename'] ?? 'Archivo'}';
  final ending = name.contains('.') ? name.split('.').last : '';
  await ChatAttachmentViewer.show(
    context,
    url: url ?? '',
    fileName: name,
    extension: '${metadata['extension'] ?? ending}',
    contentType: '${metadata['content_type'] ?? ''}',
    isImage: message.type == 'image',
    loadBytes: key == null ? null : () => ChatMediaCache.instance.read(key),
  );
}

/// Una foto del chat. Tocarla la abre entera.
class AgentTodayPhoto extends StatelessWidget {
  const AgentTodayPhoto({
    super.key,
    required this.message,
    required this.width,
    required this.height,
    this.radius = 0,
    this.fileName,
  });

  final Message message;
  final double width;
  final double height;
  final double radius;
  final String? fileName;

  @override
  Widget build(BuildContext context) {
    void open() => openChatFile(context, message, fileName: fileName);
    return Semantics(
      container: true,
      button: true,
      label: 'Ver la imagen entera',
      onTap: open,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: open,
        child: ChatMediaThumbnail(
          message: message,
          resolveUrl: () => MessagingAttachmentService()
              .createCachedPreviewSignedUrl(message),
          width: width,
          height: height,
          // La captura de un teléfono: lo que importa está arriba.
          alignment: Alignment.topCenter,
          borderRadius: radius,
          placeholderColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          unavailable: (retry) => ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: _Unavailable(width: width, height: height, onRetry: retry),
          ),
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({
    required this.width,
    required this.height,
    required this.onRetry,
  });

  final double width;
  final double height;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('No cargó la imagen'),
            ),
          ),
        ),
      );
}
