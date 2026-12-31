import 'conversation.dart';

/// Visibility contract for customer-facing interactive requests.
///
/// This is deliberately derived from immutable conversation capabilities and
/// operational context. UI surfaces can therefore hide invalid actions before
/// the user reaches their server-side validation, while the send command still
/// validates the canonical record as a second line of defence.
class ConversationSmartActionCapabilities {
  final bool isEligibleCustomerConversation;
  final bool supportsInteractiveTransport;
  final bool canRequestQuoteApproval;
  final bool canRequestPayment;
  final String? explanation;

  const ConversationSmartActionCapabilities({
    required this.isEligibleCustomerConversation,
    required this.supportsInteractiveTransport,
    required this.canRequestQuoteApproval,
    required this.canRequestPayment,
    required this.explanation,
  });

  factory ConversationSmartActionCapabilities.fromConversation(
    Conversation conversation,
  ) {
    final isEligibleCustomerConversation = conversation.isSupport &&
        conversation.isCustomerConversation &&
        !conversation.isInternal;

    if (!isEligibleCustomerConversation) {
      return const ConversationSmartActionCapabilities(
        isEligibleCustomerConversation: false,
        supportsInteractiveTransport: false,
        canRequestQuoteApproval: false,
        canRequestPayment: false,
        explanation: null,
      );
    }

    if (!conversation.isWhatsApp) {
      return const ConversationSmartActionCapabilities(
        isEligibleCustomerConversation: true,
        supportsInteractiveTransport: false,
        canRequestQuoteApproval: false,
        canRequestPayment: false,
        explanation:
            'Las solicitudes interactivas requieren abrir el WhatsApp del cliente.',
      );
    }

    final hint = conversation.contextHint;
    final hasJobContext =
        conversation.effectiveContextType == 'job' || hint?.hasJob == true;
    final hasInvoiceContext = conversation.effectiveContextType == 'invoice' ||
        hint?.hasInvoice == true;

    // Una venta pagada no tiene nada que cobrar; sin su saldo, se ofrece igual y
    // se mira al pedirlo.
    final isPaid = hasInvoiceContext && (hint?.invoiceBalance ?? 1) < 1;

    final explanation = switch ((hasJobContext, hasInvoiceContext)) {
      (false, false) => 'Sin un trabajo ni una venta vinculada.',
      (true, false) => 'Sin una venta vinculada: nada que cobrar todavía.',
      (false, true) => 'Sin un trabajo vinculado: no hay presupuesto.',
      _ => null,
    };

    return ConversationSmartActionCapabilities(
      isEligibleCustomerConversation: true,
      supportsInteractiveTransport: true,
      canRequestQuoteApproval: hasJobContext,
      canRequestPayment: hasInvoiceContext && !isPaid,
      explanation: explanation,
    );
  }

  bool get hasInteractiveActions =>
      canRequestQuoteApproval || canRequestPayment;
}
