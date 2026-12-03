enum WhatsAppDeliveryMethod {
  cloudApi,
  manualFallback,
  failed,
}

/// Immutable result for one WhatsApp dispatch attempt.
///
/// Keeping every provider and persistence receipt on the returned value avoids
/// cross-talk when the process-wide [WhatsAppService] handles concurrent sends.
class WhatsAppSendReceipt {
  static const int reengagementErrorCode = 131047;
  static const int expiredAccessTokenErrorCode = 190;

  final WhatsAppDeliveryMethod deliveryMethod;
  final int? errorCode;
  final bool usedFirstContactTemplate;
  final String? resolvedMessageText;
  final String? messageId;
  final String? externalMessageId;
  final String? deliveryStrategy;
  final bool unsafeToFallback;

  /// Database acceptance is durable even before Meta supplies its identifier.
  final bool isQueued;
  final String externalStatus;

  const WhatsAppSendReceipt({
    required this.deliveryMethod,
    this.errorCode,
    this.usedFirstContactTemplate = false,
    this.resolvedMessageText,
    this.messageId,
    this.externalMessageId,
    this.deliveryStrategy,
    this.unsafeToFallback = false,
    this.isQueued = false,
    this.externalStatus = 'accepted',
  });

  bool get isSuccess =>
      deliveryMethod == WhatsAppDeliveryMethod.cloudApi ||
      deliveryMethod == WhatsAppDeliveryMethod.manualFallback;

  bool get isDurable =>
      deliveryMethod == WhatsAppDeliveryMethod.cloudApi &&
      messageId != null &&
      messageId!.isNotEmpty &&
      (isQueued ||
          (externalMessageId != null && externalMessageId!.isNotEmpty));

  bool get errorRequiresServerFix => errorCode == expiredAccessTokenErrorCode;

  bool get errorRequiresCustomerReply => errorCode == reengagementErrorCode;

  WhatsAppSendReceipt copyWith({
    WhatsAppDeliveryMethod? deliveryMethod,
    int? errorCode,
    bool clearErrorCode = false,
    bool? usedFirstContactTemplate,
    String? resolvedMessageText,
    String? messageId,
    String? externalMessageId,
    String? deliveryStrategy,
    bool? unsafeToFallback,
    bool? isQueued,
    String? externalStatus,
  }) {
    return WhatsAppSendReceipt(
      deliveryMethod: deliveryMethod ?? this.deliveryMethod,
      errorCode: clearErrorCode ? null : errorCode ?? this.errorCode,
      usedFirstContactTemplate:
          usedFirstContactTemplate ?? this.usedFirstContactTemplate,
      resolvedMessageText: resolvedMessageText ?? this.resolvedMessageText,
      messageId: messageId ?? this.messageId,
      externalMessageId: externalMessageId ?? this.externalMessageId,
      deliveryStrategy: deliveryStrategy ?? this.deliveryStrategy,
      unsafeToFallback: unsafeToFallback ?? this.unsafeToFallback,
      isQueued: isQueued ?? this.isQueued,
      externalStatus: externalStatus ?? this.externalStatus,
    );
  }
}

bool isDurableWhatsAppSendPayload(Object? data) {
  if (data is! Map || data['ok'] != true || data['accepted'] != true) {
    return false;
  }
  final messageId = data['message_id']?.toString().trim() ?? '';
  final externalMessageId =
      data['external_message_id']?.toString().trim() ?? '';
  return messageId.isNotEmpty &&
      (externalMessageId.isNotEmpty ||
          (data['queued'] == true &&
              const {
                'queued',
                'accepted',
                'sent',
                'delivered',
                'read',
                'failed',
                'outcome_unknown'
              }.contains(data['external_status'])));
}

WhatsAppSendReceipt parseDurableWhatsAppSendReceipt(
  Object? data, {
  String? resolvedMessageText,
}) {
  if (!isDurableWhatsAppSendPayload(data)) {
    throw const FormatException('Malformed durable WhatsApp send receipt');
  }
  final payload = data! as Map;
  return WhatsAppSendReceipt(
    deliveryMethod: WhatsAppDeliveryMethod.cloudApi,
    resolvedMessageText: resolvedMessageText,
    messageId: payload['message_id']!.toString().trim(),
    externalMessageId: payload['external_message_id']?.toString().trim(),
    deliveryStrategy: payload['delivery_strategy']?.toString().trim(),
    isQueued: payload['queued'] == true,
    externalStatus: payload['external_status']?.toString() ?? 'accepted',
    unsafeToFallback: payload['queued'] == true,
  );
}

bool isUnsafeWhatsAppManualFallback(Object? data) {
  if (data is! Map) return false;
  return data['provider_accepted'] == true ||
      data['outcome_unknown'] == true ||
      data['retry_safe'] == false;
}

/// What `send_job_quote_v1` answered: the workshop quote went out to the
/// customer by WhatsApp, or the reason it could not, in the workshop's words.
///
/// It is the one way to send a quote on a person's request (2026-12-03). The
/// chat's old «Aprobación de presupuesto» sent a card with two buttons and no
/// PDF, lines or total; customers approved blind or wrote that they could not
/// read it. This send is the notice of «Esperando aprobación» itself: same
/// template, PDF and buttons.
class JobQuoteSendResult {
  const JobQuoteSendResult._({
    required this.sent,
    required this.resent,
    required this.outcomeUnknown,
    this.reason,
    this.message,
    this.messageId,
  });

  /// The answer could not be read: the send may or may not have happened.
  /// The database never sends the same quote twice within two minutes, so
  /// looking at the chat and trying again is safe.
  const JobQuoteSendResult.unknown()
      : this._(
          sent: false,
          resent: false,
          outcomeUnknown: true,
          reason: 'outcome_unknown',
          message: unknownMessage,
        );

  /// The database rejected the caller, or the request never got an answer
  /// that says the quote went out.
  const JobQuoteSendResult.refused(String message, {String? reason})
      : this._(
          sent: false,
          resent: false,
          outcomeUnknown: false,
          reason: reason,
          message: message,
        );

  factory JobQuoteSendResult.fromResponse(Object? data) {
    if (data is! Map) return const JobQuoteSendResult.unknown();
    final messageId = data['message_id']?.toString().trim() ?? '';
    if (data['ok'] == true && data['accepted'] == true && messageId.isNotEmpty) {
      return JobQuoteSendResult._(
        sent: true,
        resent: data['resent'] == true,
        outcomeUnknown: false,
        messageId: messageId,
      );
    }
    final message = data['message']?.toString().trim() ?? '';
    return JobQuoteSendResult.refused(
      message.isEmpty ? fallbackMessage : message,
      reason: data['reason']?.toString(),
    );
  }

  static const fallbackMessage = 'No se pudo enviar el presupuesto.';
  static const unknownMessage =
      'No pudimos confirmar el envío. Mira el chat antes de enviarlo de nuevo.';

  final bool sent;

  /// The customer already had this job's quote: this is a newer one.
  final bool resent;
  final bool outcomeUnknown;

  /// The database's code: `no_lines`, `quote_approved`, `sent_just_now`…
  final String? reason;

  /// Why it did not go out, to show as it comes. Null when it went out.
  final String? message;
  final String? messageId;

  /// What the chat says when it went out.
  String get sentMessage => sentMessageFor(null);

  /// The same, naming the job when the chat knows it: a customer with two
  /// open jobs has one chat, and the sender must see which quote went out.
  String sentMessageFor(String? jobNumber) {
    final number = jobNumber?.trim() ?? '';
    final quote = number.isEmpty ? 'Presupuesto' : 'Presupuesto de $number';
    return resent
        ? '$quote enviado de nuevo, con el PDF como está ahora'
        : '$quote enviado por WhatsApp, con el PDF y los botones para aprobar';
  }
}
