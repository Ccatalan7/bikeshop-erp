import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/whatsapp_send_receipt.dart';

void main() {
  test('explicit database acceptance is durable without a Meta identifier', () {
    final receipt = parseDurableWhatsAppSendReceipt({
      'ok': true,
      'accepted': true,
      'queued': true,
      'message_id': 'database-message',
      'external_status': 'queued',
    });
    expect(receipt.isDurable, isTrue);
    expect(receipt.isQueued, isTrue);
    expect(receipt.externalStatus, 'queued');
    expect(receipt.externalMessageId, isNull);
    expect(receipt.unsafeToFallback, isTrue);
    expect(receipt.copyWith(resolvedMessageText: 'Hola').isQueued, isTrue);
    expect(
        isDurableWhatsAppSendPayload({
          'ok': true,
          'accepted': true,
          'queued': true,
          'message_id': 'database-message',
        }),
        isFalse);
  });
  test('2xx contract needs explicit acceptance and both durable identifiers',
      () {
    expect(isDurableWhatsAppSendPayload(null), isFalse);
    expect(isDurableWhatsAppSendPayload({'ok': true}), isFalse);
    expect(
      isDurableWhatsAppSendPayload({
        'ok': true,
        'accepted': true,
        'message_id': 'message-1',
      }),
      isFalse,
    );
    expect(
      isDurableWhatsAppSendPayload({
        'ok': true,
        'accepted': true,
        'message_id': 'message-1',
        'external_message_id': 'wamid.1',
        'delivery_strategy': 'direct_send_utility',
      }),
      isTrue,
    );
  });

  test('ambiguous or provider-accepted failures prohibit manual fallback', () {
    expect(isUnsafeWhatsAppManualFallback({'outcome_unknown': true}), isTrue);
    expect(isUnsafeWhatsAppManualFallback({'provider_accepted': true}), isTrue);
    expect(isUnsafeWhatsAppManualFallback({'retry_safe': false}), isTrue);
    expect(isUnsafeWhatsAppManualFallback({'accepted': false}), isFalse);
  });

  test('durable payload becomes an immutable per-call receipt', () {
    final receipt = parseDurableWhatsAppSendReceipt(
      {
        'ok': true,
        'accepted': true,
        'message_id': 'message-1',
        'external_message_id': 'wamid.1',
        'delivery_strategy': 'direct_send_utility',
      },
      resolvedMessageText: 'hola',
    );

    expect(receipt.isSuccess, isTrue);
    expect(receipt.isDurable, isTrue);
    expect(receipt.deliveryMethod, WhatsAppDeliveryMethod.cloudApi);
    expect(receipt.messageId, 'message-1');
    expect(receipt.externalMessageId, 'wamid.1');
    expect(receipt.deliveryStrategy, 'direct_send_utility');
    expect(receipt.resolvedMessageText, 'hola');

    final second = receipt.copyWith(
      messageId: 'message-2',
      externalMessageId: 'wamid.2',
    );
    expect(receipt.messageId, 'message-1');
    expect(receipt.externalMessageId, 'wamid.1');
    expect(second.messageId, 'message-2');
    expect(second.externalMessageId, 'wamid.2');
  });

  test('failure policy belongs to the returned receipt', () {
    const tokenFailure = WhatsAppSendReceipt(
      deliveryMethod: WhatsAppDeliveryMethod.failed,
      errorCode: WhatsAppSendReceipt.expiredAccessTokenErrorCode,
    );
    const windowFailure = WhatsAppSendReceipt(
      deliveryMethod: WhatsAppDeliveryMethod.failed,
      errorCode: WhatsAppSendReceipt.reengagementErrorCode,
    );

    expect(tokenFailure.isSuccess, isFalse);
    expect(tokenFailure.errorRequiresServerFix, isTrue);
    expect(windowFailure.errorRequiresCustomerReply, isTrue);
  });

  group('the one way to send a workshop quote', () {
    test('an accepted send is read like any queued message', () {
      final result = JobQuoteSendResult.fromResponse({
        'ok': true,
        'accepted': true,
        'queued': true,
        'retry_safe': false,
        'external_status': 'queued',
        'message_id': 'database-message',
        'template_name': 'taller_presupuesto_pdf_v4',
        'resent': false,
      });
      expect(result.sent, isTrue);
      expect(result.resent, isFalse);
      expect(result.outcomeUnknown, isFalse);
      expect(result.messageId, 'database-message');
      expect(result.message, isNull);
      expect(result.sentMessage,
          'Presupuesto enviado por WhatsApp, con el PDF y los botones para aprobar');
    });

    test('a newer quote for the same job says it went again', () {
      final result = JobQuoteSendResult.fromResponse({
        'ok': true,
        'accepted': true,
        'message_id': 'database-message-2',
        'resent': true,
      });
      expect(result.sent, isTrue);
      expect(result.resent, isTrue);
      expect(result.sentMessage,
          'Presupuesto enviado de nuevo, con el PDF como está ahora');
      // The chat of a customer with two open jobs says which quote went.
      expect(result.sentMessageFor(' PG-00123 '),
          'Presupuesto de PG-00123 enviado de nuevo, con el PDF como está ahora');
      expect(result.sentMessageFor('  '), result.sentMessage);
    });

    test('a refusal shows the database reason as it comes', () {
      final result = JobQuoteSendResult.fromResponse({
        'ok': false,
        'accepted': false,
        'retry_safe': false,
        'reason': 'no_lines',
        'message': 'El presupuesto todavía no tiene trabajos ni repuestos.',
      });
      expect(result.sent, isFalse);
      expect(result.outcomeUnknown, isFalse);
      expect(result.reason, 'no_lines');
      expect(result.message,
          'El presupuesto todavía no tiene trabajos ni repuestos.');
    });

    test('an accepted answer without its message is not a send', () {
      final result =
          JobQuoteSendResult.fromResponse({'ok': true, 'accepted': true});
      expect(result.sent, isFalse);
      expect(result.message, JobQuoteSendResult.fallbackMessage);
    });

    test('an unreadable answer is unknown, never a send nor a refusal', () {
      for (final data in <Object?>[null, 'ok', 12, const <Object?>[]]) {
        final result = JobQuoteSendResult.fromResponse(data);
        expect(result.sent, isFalse);
        expect(result.outcomeUnknown, isTrue);
        expect(result.message, JobQuoteSendResult.unknownMessage);
      }
    });
  });
}
