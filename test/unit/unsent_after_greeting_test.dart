import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/utils/unsent_after_greeting.dart';

/// Pasadas las 24 horas sale un saludo y lo que se escribió espera. Las
/// personas y lo que dicen son inventados.
void main() {
  var minute = 0;
  Message message(String text,
          {bool ours = true, Map<String, dynamic> metadata = const {}}) =>
      Message(
        id: 'm${++minute}',
        conversationId: 'chat',
        content: text,
        type: 'text',
        metadata: {
          'message_direction': ours ? 'outbound' : 'inbound',
          ...metadata,
        },
        createdAt: DateTime.utc(2026, 12, 30, 12, minute),
      );
  Message greeting({String? text = 'Llegó el cassette', String? status}) =>
      message('Hola Benjamín, hablas con Simona de Viñabike.', metadata: {
        'source': 'flutter_erp',
        'template_name': 'seguimiento_servicio_bicicleta',
        'client_message_id': 'llave',
        if (text != null) unsentTextKey: text,
        if (status != null) 'external_status': status,
      });
  Message theirs(String text) => message(text, ours: false);

  test('espera a que conteste, y después se puede enviar', () {
    final chat = [theirs('Hola'), greeting()];
    expect(unsentAfterGreeting(chat),
        (key: 'llave', text: 'Llegó el cassette', answered: false));
    expect(
        unsentAfterGreeting([...chat, theirs('Sí, dime')])!.answered, isTrue);
  });

  test('deja de esperar cuando una persona escribe, desde donde sea', () {
    for (final metadata in [
      {'source': 'flutter_erp'},
      {'source': 'meta_app'},
      const <String, dynamic>{},
    ]) {
      expect(
        unsentAfterGreeting([
          greeting(),
          theirs('Sí, dime'),
          message('Te lo guardo', metadata: metadata),
        ]),
        isNull,
        reason: '$metadata',
      );
    }
  });

  test('lo que sale solo no cuenta como haberle dicho', () {
    for (final metadata in [
      {'source': 'workshop_notice', 'template_name': 'aviso'},
      {'source': 'review_request', 'template_name': 'resena'},
      {'source': 'workshop_card_reply'},
      {'source': 'claude_after_hours'},
      // Otra plantilla elegida a mano, sin nada escrito.
      {'source': 'flutter_erp', 'template_name': 'actualizacion'},
    ]) {
      expect(
        unsentAfterGreeting([greeting(), message('…', metadata: metadata)])
            ?.text,
        'Llegó el cassette',
        reason: '$metadata',
      );
    }
  });

  test('un segundo saludo se queda con lo último que se escribió', () {
    expect(
      unsentAfterGreeting([greeting(), greeting(text: 'Sale 24 mil')])!.text,
      'Sale 24 mil',
    );
  });

  test('sin nada pendiente, o si el saludo no salió, no dice nada', () {
    expect(unsentAfterGreeting(const []), isNull);
    expect(unsentAfterGreeting([theirs('Hola')]), isNull);
    expect(unsentAfterGreeting([greeting(text: null)]), isNull);
    expect(unsentAfterGreeting([greeting(text: '  ')]), isNull);
    expect(unsentAfterGreeting([greeting(status: 'failed')]), isNull);
  });

  test('mientras el servidor lo guarda, vale lo que se escribió aquí', () {
    expect(
      unsentAfterGreeting([greeting(text: null)],
              written: const {'llave': 'Llegó el cassette'})!
          .text,
      'Llegó el cassette',
    );
  });
}
