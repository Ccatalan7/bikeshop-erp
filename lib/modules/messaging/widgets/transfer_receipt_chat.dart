import '../../../shared/services/right_toolbar_service.dart';
import '../../accounting/transfer_receipts/models/transfer_receipt.dart';
import '../../accounting/transfer_receipts/services/transfer_receipt_service.dart';
import '../models/chat_attachment_draft.dart';
import '../providers/chat_provider.dart';

/// Deja el comprobante de un pago puesto en el chat de quien lo recibió: el del
/// equipo si es un trabajador, el de WhatsApp si es un proveedor. **No sale
/// solo**: queda en el compositor, como cualquier archivo compartido.
///
/// Falso si no se pudo abrir ese chat.
Future<bool> openTransferReceiptChat({
  required ChatProvider chat,
  required RightToolbarService toolbar,
  required NotedReceipt receipt,
  required ReceiptImage image,
}) async {
  var conversationId = receipt.sendToChat;
  final user = receipt.sendToUser;
  if (conversationId == null && user != null) {
    try {
      // El que ya existe, o uno nuevo.
      await chat.createInternalChat(user);
      conversationId = chat.activeConversationId;
    } catch (_) {
      return false;
    }
  }
  if (conversationId == null) return false;
  final dot = image.name.lastIndexOf('.');
  chat.offerComposerAttachments(conversationId, [
    PendingChatAttachment(
      id: 'receipt-${receipt.id}',
      fileName: image.name,
      bytes: image.bytes,
      extension: dot < 0
          ? image.mimeType.split('/').last
          : image.name.substring(dot + 1).toLowerCase(),
      isImage: image.mimeType.startsWith('image/'),
    ),
  ]);
  toolbar.openChat(
    conversationId,
    supplier: receipt.sendToChat != null,
    team: receipt.sendToChat == null,
  );
  return true;
}
