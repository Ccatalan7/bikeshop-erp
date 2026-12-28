import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/utils/conversation_activity.dart';

/// Qué compra se muestra arriba del chat de un proveedor.
void main() {
  bool open(String status, DateTime? date, DateTime? latest) =>
      ConversationActivity.isPurchaseInProgress(
          status: status, date: date, latest: latest);

  final september = DateTime(2026, 9, 2), december = DateTime(2026, 12, 3);

  test('un borrador que quedó atrás de otras compras no está en curso', () {
    expect(open('draft', september, december), isFalse);
    expect(open('borrador', september, december), isFalse);
  });

  test('el borrador de estos días sí, aunque haya otra compra después', () {
    expect(open('draft', DateTime(2026, 11, 20), december), isTrue);
    expect(open('draft', december, december), isTrue);
  });

  test('lo que ya se mandó o se confirmó sigue en curso hasta que llega', () {
    expect(open('sent', september, december), isTrue);
    expect(open('confirmed', september, december), isTrue);
    expect(open('received', december, december), isFalse);
    expect(open('paid', december, december), isFalse);
  });

  test('sin fecha no se da por abandonado', () {
    expect(open('draft', null, december), isTrue);
    expect(open('draft', september, null), isTrue);
  });
}
