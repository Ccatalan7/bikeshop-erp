import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/models/payment_request_text.dart';

void main() {
  test('dice cuánto falta, de qué y a dónde transferir', () {
    expect(
      paymentRequestText(
        owed: 14000,
        greeting: 'Camila',
        about: 'tu Oxford Jade (PG-00123)',
        account: const ['Banco: Banco de Prueba', 'N° de cuenta: 000'],
      ),
      '''
Hola Camila, quedan \$14.000 por pagar de tu Oxford Jade (PG-00123).

Puedes pagarlos en el taller o transferir a:

Banco: Banco de Prueba
N° de cuenta: 000

Si transfieres, mándanos el comprobante por aquí.''',
    );
  });

  test('sin nombre, sin de qué y sin cuenta, igual se entiende', () {
    expect(
      paymentRequestText(owed: 1500),
      '''
Hola, quedan \$1.500 por pagar.

Puedes pagarlos en el taller, con efectivo o tarjeta.''',
    );
  });
}
