import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_quote.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_quote_copy.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';

import '../support/fake_supplier_dues_gateway.dart';

/// Lo que cotizó un proveedor, comparado con lo que se le pidió.
void main() {
  final now = DateTime.utc(2026, 12, 29, 18);
  SupplierQuote read(Map<String, Object?> row) => SupplierQuote.fromMap(row)!;

  const light = {'name': 'Luz delantera 350', 'quantity': 3};
  const tube = {'name': 'Cámara aro 29 auto', 'asked': 8, 'quantity': 5};
  const cover = {'name': 'Funda de  cambio', 'quantity': 1};

  test('dice de cuál es, cuánto pide y qué no viene', () {
    final quote = read(supplierQuote('a', missing: [light], less: [tube]));
    expect(supplierQuoteHeading(quote, now: now), 'Cotización 400123 · mar 29');
    expect(supplierQuoteState(quote), 'falta 1 de 7 · 1 en menor cantidad');
    expect(quote.hasGap, isTrue);
    expect(supplierQuoteLineValue(quote.less.single), '5 de 8');
    expect(supplierQuoteLineValue(quote.missing.single), '3');
  });

  test('una imagen que salió después no la da por pagada; anotarla, sí', () {
    expect(supplierQuoteHeading(read(supplierQuote('a', paid: true)), now: now),
        'Cotización 400123 · mar 29');
    expect(
        supplierQuoteHeading(read(supplierQuote('a', paid: true, noted: true)),
            now: now),
        'Cotización 400123 · mar 29 · pagada');
  });

  test('sin diferencias dice que viene todo y no hay nada que preguntar', () {
    final quote = read(supplierQuote('a'));
    expect(supplierQuoteState(quote), 'viene todo');
    expect(quote.hasGap, isFalse);
    expect(supplierQuoteQuestion(quote), isNull);
  });

  test('lo que subió o vino de más se muestra, y no es algo que falte', () {
    final quote = read(supplierQuote('a', extra: [
      cover
    ], raised: [
      {'name': 'Volante', 'was': 12800, 'now': 13700}
    ]));
    expect(quote.hasDetail, isTrue);
    expect(quote.hasGap, isFalse);
    expect(supplierQuoteLineBefore(quote.raised.single), 'antes \$12.800');
    expect(supplierQuoteLineValue(quote.raised.single), '\$13.700');
    expect(quote.extra.single.name, 'Funda de cambio');
  });

  test('si sólo dijo el total, se compara con lo que sumaba el pedido', () {
    final less = read(supplierQuote('a',
        ref: null, detailed: false, total: 180500, orderTotal: 221000));
    expect(supplierQuoteHeading(less, now: now), 'Pidió transferir · mar 29');
    expect(supplierQuoteState(less), '\$40.500 menos que lo pedido');
    expect(
        supplierQuoteQuestion(less),
        'Hola, buen día. El pedido sumaba \$221.000 y el total quedó en '
        '\$180.500. ¿Qué productos no vienen?');

    // Unos pesos son redondeo de ellos, y más plata no es algo que falte.
    final same = read(supplierQuote('a',
        ref: null, detailed: false, total: 220998, orderTotal: 221000));
    expect(supplierQuoteState(same), 'igual que lo pedido');
    expect(supplierQuoteQuestion(same), isNull);
    final more = read(supplierQuote('a',
        ref: null, detailed: false, total: 228000, orderTotal: 221000));
    expect(supplierQuoteState(more), '\$7.000 más que lo pedido');
    expect(more.hasGap, isFalse);

    // Sin nada con qué comparar no se inventa un estado.
    expect(
        supplierQuoteState(read(supplierQuote('a',
            ref: null, detailed: false, asked: 0, total: 9000))),
        isNull);
  });

  test('pregunta por lo que falta, y nunca con la forma de un pedido', () {
    final both = supplierQuoteQuestion(
      read(supplierQuote('a', missing: [light, cover], less: [tube])),
      greeting: 'Ana',
    )!;
    expect(
        both,
        'Hola Ana, buen día. En la cotización 400123 no aparecen Luz '
        'delantera 350 (3) ni Funda de cambio (1) y de Cámara aro 29 auto '
        'vienen 5 y pedimos 8. ¿Los puede agregar o ya no quedan?');
    // La base reconoce un pedido por «3 × …»: preguntar no es volver a pedir.
    expect(both, isNot(contains('×')));

    expect(
        supplierQuoteQuestion(read(supplierQuote('a', missing: [light])),
            greeted: true),
        'En la cotización 400123 no aparece Luz delantera 350 (3). '
        '¿Lo puede agregar o ya no queda?');
    expect(
        supplierQuoteQuestion(read(supplierQuote('a', ref: null, less: [tube])),
            greeted: true),
        'En la cotización de Cámara aro 29 auto vienen 5 y pedimos 8. '
        '¿Lo puede agregar o ya no queda?');
  });

  test('una fila que no trae lo básico no se muestra', () {
    expect(
        SupplierQuote.listFrom([
          supplierQuote('a'),
          {'id': 'b', 'supplier_id': 'norte'},
          'nada',
        ]).map((quote) => quote.id),
        ['a']);
    expect(SupplierQuote.listFrom(null), isEmpty);
  });

  test('el servicio la entrega por proveedor, y descartar se deshace',
      () async {
    final gateway = FakeSupplierDuesGateway(
      [],
      quotes: [
        supplierQuote('a', missing: [light]),
        supplierQuote('b', supplier: 'sur', ref: '700'),
      ],
    );
    final service = SupplierDuesService(gateway: gateway);
    addTearDown(service.dispose);
    await service.load();
    final quote = service.quoteOf('norte')!;
    expect(quote.ref, '400123');
    expect(service.quoteOf('sur')!.ref, '700');
    expect(service.quoteOf('otro'), isNull);
    expect(service.quoteOf(null), isNull);

    gateway.quotes = [gateway.quotes.first];
    expect(await service.dropQuote(quote), isTrue);
    expect(service.quoteOf('norte'), isNull);
    expect(service.quoteOf('sur'), isNotNull, reason: 'la del otro no se toca');
    expect(await service.dropQuote(quote, back: true), isTrue);
    expect(service.quoteOf('norte'), isNotNull);
    expect(gateway.dropped, ['a drop', 'a back']);

    gateway.failure = StateError('sin conexión');
    expect(await service.dropQuote(quote), isFalse);
    expect(service.quoteOf('norte'), isNotNull, reason: 'no se guardó');
  });
}
