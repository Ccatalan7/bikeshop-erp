import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/utils/message_side.dart';

void main() {
  bool fromContact(String? direction, {String? sender, String type = 'text'}) =>
      cameFromContact(
        direction: direction,
        senderId: sender,
        type: type,
        content: 'Hola',
      );

  test('lo contestado desde la app de Instagram no abre la ventana', () {
    // Sale del taller y no dice quién lo escribió (20261225120000).
    expect(fromContact('outbound'), isFalse);
    expect(fromContact('inbound'), isTrue);
  });

  test('en el portal, sin dirección, un mensaje sin persona es del cliente',
      () {
    expect(fromContact(null), isTrue);
    expect(fromContact(null, sender: 'persona'), isFalse);
    expect(fromContact(null, type: 'system'), isFalse);
    expect(
      cameFromContact(
        direction: null,
        senderId: null,
        type: 'text',
        content: '  ',
      ),
      isFalse,
    );
  });
}
