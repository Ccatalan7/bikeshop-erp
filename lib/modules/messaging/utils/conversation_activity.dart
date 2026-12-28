import 'package:flutter/foundation.dart';

import '../models/conversation.dart';

class ConversationActivity {
  static const activeOnlyPreferenceKey = 'messaging_show_only_active_chats';
  static final ValueNotifier<bool> showOnlyActiveChats = ValueNotifier(true);

  /// Supplier conversation lifecycle and purchase lifecycle are independent.
  ///
  /// A received purchase stops being active work, but it must not hide a
  /// WhatsApp thread that contains real message activity. Standalone open
  /// threads remain active as before; a completed purchase by itself does not
  /// revive an old empty binding.
  static bool hasActiveSupplierWork({
    required Conversation? conversation,
    required Iterable<String?> purchaseInvoiceStatuses,
  }) {
    var hasPurchaseInvoices = false;
    for (final status in purchaseInvoiceStatuses) {
      hasPurchaseInvoices = true;
      if (isActivePurchaseInvoiceStatus(status)) return true;
    }

    if (conversation == null ||
        isClosedConversationStatus(conversation.status)) {
      return false;
    }
    if (!hasPurchaseInvoices) return true;

    return conversation.unreadCount > 0 ||
        conversation.lastMessageId != null ||
        conversation.lastMessageSequence != null ||
        (conversation.lastMessageContent?.trim().isNotEmpty ?? false) ||
        (conversation.lastMessageType?.trim().isNotEmpty ?? false) ||
        (conversation.lastMessageDirection?.trim().isNotEmpty ?? false);
  }

  static bool isActiveConversation(Conversation conversation) {
    if (conversation.isInternal) return true;
    if (isClosedConversationStatus(conversation.status)) return false;

    final hint = conversation.contextHint;
    if (hint == null) return true;

    if (hint.hasPurchaseInvoice) {
      return isActivePurchaseInvoiceStatus(hint.purchaseInvoiceStatus);
    }
    if (hint.hasSupplier) return true;
    if (hint.hasJob) return isActiveJobStatus(hint.jobStatus);
    if (hint.hasInvoice) return isActiveSalesInvoiceStatus(hint.invoiceStatus);

    return true;
  }

  static bool isClosedConversationStatus(String? status) {
    final value = normalizeStatus(status);
    return value == 'resolved' || value == 'rejected' || value == 'closed';
  }

  static bool isActivePurchaseInvoiceStatus(String? status) {
    final value = normalizeStatus(status);
    return value == 'draft' ||
        value == 'borrador' ||
        value == 'sent' ||
        value == 'enviada' ||
        value == 'enviado' ||
        value == 'confirmed' ||
        value == 'confirmada' ||
        value == 'confirmado';
  }

  /// Si una compra sigue en curso con su proveedor. [latest] es la fecha de la
  /// última compra que se le hizo.
  ///
  /// Un borrador que quedó atrás no lo está: lo que pedía se compró de otra
  /// forma y nadie lo borró. Uno de septiembre seguía arriba del chat en
  /// diciembre, con cinco compras pagadas después (2026-12-28).
  static bool isPurchaseInProgress({
    required String? status,
    required DateTime? date,
    required DateTime? latest,
  }) {
    if (!isActivePurchaseInvoiceStatus(status)) return false;
    final value = normalizeStatus(status);
    if (value != 'draft' && value != 'borrador') return true;
    if (date == null || latest == null) return true;
    return latest.difference(date) <= _draftLeftBehind;
  }

  static const _draftLeftBehind = Duration(days: 30);

  static bool isActiveSalesInvoiceStatus(String? status) {
    final value = normalizeStatus(status);
    if (value.isEmpty) return true;
    return value != 'paid' &&
        value != 'pagada' &&
        value != 'pagado' &&
        value != 'cancelled' &&
        value != 'canceled' &&
        value != 'cancelada' &&
        value != 'cancelado' &&
        value != 'anulada' &&
        value != 'anulado' &&
        value != 'delivered' &&
        value != 'entregada' &&
        value != 'entregado';
  }

  static bool isActiveJobStatus(String? status) {
    final value = normalizeStatus(status);
    if (value.isEmpty) return true;
    return value != 'delivered' &&
        value != 'entregada' &&
        value != 'entregado' &&
        value != 'cancelled' &&
        value != 'canceled' &&
        value != 'cancelada' &&
        value != 'cancelado' &&
        value != 'anulada' &&
        value != 'anulado';
  }

  static String normalizeStatus(String? status) {
    final value = status?.trim().toLowerCase() ?? '';
    return value
        .replaceAll(RegExp(r'[áàäâãåā]'), 'a')
        .replaceAll(RegExp(r'[éèëêē]'), 'e')
        .replaceAll(RegExp(r'[íìïîī]'), 'i')
        .replaceAll(RegExp(r'[óòöôõøō]'), 'o')
        .replaceAll(RegExp(r'[úùüûū]'), 'u')
        .replaceAll('ñ', 'n')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[\s_-]+'), ' ');
  }
}
