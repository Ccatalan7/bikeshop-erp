import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/models/sold_items.dart';

void main() {
  Invoice sale(List<InvoiceItem> items) => Invoice(
        tenantId: 't1',
        customerId: 'c1',
        date: DateTime(2026, 12, 30),
        dueDate: DateTime(2026, 12, 30),
        status: InvoiceStatus.paid,
        subtotal: 0,
        ivaAmount: 0,
        total: 0,
        items: items,
      );
  InvoiceItem line(String? product, String? name, double quantity, double price,
          {String? description}) =>
      InvoiceItem(
        productId: product,
        productName: name,
        description: description,
        quantity: quantity,
        unitPrice: price,
      );

  test('lo escrito a mano se junta por su nombre, no todo en uno', () {
    final items = soldItemsIn([
      sale([
        line('', 'Adaptador de freno', 1, 9000),
        line('', 'Bodegaje', 2, 1000),
        line('p1', 'Cámara 29', 1, 7000),
      ]),
      sale([
        line(null, 'ADAPTADOR  de freno', 1, 11000),
        line(null, '  ', 1, 500, description: 'Bodegaje'),
        line('p1', 'Cámara 29 V/A', 2, 7000),
      ]),
    ]);

    expect(
      {for (final item in items) item.name: (item.quantity, item.total)},
      {
        'Adaptador de freno': (2.0, 20000.0),
        'Bodegaje': (3.0, 2500.0),
        'Cámara 29': (3.0, 21000.0),
      },
    );
    expect(items.first.averagePrice, 10000);
  });

  test('el detalle se busca con la misma llave que la fila', () {
    final written = line('', 'Bodegaje', 1, 1000);
    final key = soldItemsIn([
      sale([written])
    ]).single.key;
    expect(soldItemKey(line(null, 'BODEGAJE', 1, 1000)), key);
    expect(soldItemKey(line(' p1 ', 'x', 1, 1)), 'p1');
    expect(Uri.decodeComponent(Uri.encodeComponent(key)), key);
  });

  test('una venta sin ficha se junta por el nombre que se escribió', () {
    Invoice to(String? customer, String? name) =>
        sale(const []).copyWith(customerId: customer, customerName: name);
    expect(soldToKey(to('c9', 'Rosa Prueba')), 'c9');
    expect(
      soldToKey(to('', 'Rosa  PRUEBA')),
      soldToKey(to('', 'rosa prueba')),
    );
    expect(
      soldToKey(to('', 'Rosa Prueba')),
      isNot(soldToKey(to('', 'Cliente Mostrador'))),
    );
  });

  test('una cantidad va sin decimales si no los tiene', () {
    expect(soldQuantity(181), '181');
    expect(soldQuantity(2.5), '2,5');
    expect(soldQuantity(1204), '1.204');
  });
}
