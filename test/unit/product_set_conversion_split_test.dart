import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/product_set_conversion.dart';

/// El reparto que la pantalla muestra es el mismo que hace la base
/// (`private.product_set_cost_split_v1`, 20261212200000): los mismos casos que
/// `supabase/tests/convert_product_to_set.sql`.
void main() {
  group('splitSetCost', () {
    test(r'dos piezas a medias: $8.990 son $4.495 y $4.495', () {
      expect(
        splitSetCost(8990, [
          (quantityInSet: 1, ratio: 0.5),
          (quantityInSet: 1, ratio: 0.5),
        ]),
        [4495.0, 4495.0],
      );
    });

    test('una pieza de 2 por juego: el resto va a la de 1 y suma exacto', () {
      final costs = splitSetCost(9999, [
        (quantityInSet: 1, ratio: 0.5),
        (quantityInSet: 2, ratio: 0.5),
      ]);
      expect(costs, [4999.5, 2499.75]);
      expect(costs[0] * 1 + costs[1] * 2, closeTo(9999, 1e-9));
    });

    test(r'porcentajes del juego: $6.000 al 60 y 40 son $3.600 y $2.400', () {
      expect(
        splitSetCost(6000, [
          (quantityInSet: 1, ratio: 0.6),
          (quantityInSet: 1, ratio: 0.4),
        ]),
        [3600.0, 2400.0],
      );
    });

    test('sin porcentajes, a partes iguales; tercios a 4 decimales', () {
      final costs = splitSetCost(10000, [
        (quantityInSet: 1, ratio: null),
        (quantityInSet: 1, ratio: null),
        (quantityInSet: 1, ratio: null),
      ]);
      expect(costs, [3333.3333, 3333.3333, 3333.3334]);
      expect(costs.fold<double>(0, (a, b) => a + b), closeTo(10000, 1e-9));
    });

    test('porcentajes que no suman 100 se toman en proporción', () {
      expect(
        splitSetCost(9000, [
          (quantityInSet: 1, ratio: 60),
          (quantityInSet: 1, ratio: 30),
        ]),
        [6000.0, 3000.0],
      );
    });

    test('el resto va a la última de las de menor cantidad', () {
      final costs = splitSetCost(1000, [
        (quantityInSet: 1, ratio: 1),
        (quantityInSet: 3, ratio: 1),
        (quantityInSet: 1, ratio: 1),
      ]);
      // 1000/3 = 333,3333 para la primera; 333,3333/3 = 111,1111 cada una de
      // la segunda; la tercera se lleva lo que falta.
      expect(costs, [333.3333, 111.1111, 333.3334]);
      expect(costs[0] + costs[1] * 3 + costs[2], closeTo(1000, 1e-9));
    });
  });

  group('lectura de la base', () {
    test('la vista previa trae ficha, juego parecido, reparto y códigos', () {
      final preview = ProductSetConversionPreview.fromJson({
        'product': {
          'id': 'p1',
          'sku': '0',
          'name': 'Juego Manillas Cambio Shimano Tourney TX50',
          'stock': 4,
          'average_cost': 8990.0,
          'price': 24000,
          'is_active': false,
          'updated_at': '2026-12-12T16:10:01.123456+00:00',
        },
        'blocker': null,
        'value': 35960.0,
        'last_purchase': {
          'invoice_number': '53976',
          'supplier_name': 'Comercial Ciclo',
        },
        'history': {'sales': 0, 'purchases': 1, 'movements': 1},
        'candidates': [
          {
            'id': 's1',
            'sku': '23325',
            'name': 'Juego Manillas Cambio Shimano Tourney TX50',
            'full_sets': 0,
            'same_name': true,
            'similarity': 1,
            'pieces': [
              {'id': 'l', 'sku': '23325-L', 'quantity_in_set': 1, 'stock': 0},
              {'id': 'r', 'sku': '23325-R', 'quantity_in_set': 1, 'stock': 0},
            ],
          },
        ],
        'selected_set': {
          'id': 's1',
          'sku': '23325',
          'name': 'Juego Manillas Cambio Shimano Tourney TX50',
          'full_sets': 0,
          'blocker': null,
          'split': [
            {
              'product_id': 'l',
              'sku': '23325-L',
              'quantity_in_set': 1,
              'unit_cost': 4495.0
            },
            {
              'product_id': 'r',
              'sku': '23325-R',
              'quantity_in_set': 1,
              'unit_cost': 4495.0
            },
          ],
        },
        'draft': null,
        'sku_conflicts': ['23325-L'],
      });
      expect(preview.product.isActive, isFalse);
      expect(preview.product.updatedAt, '2026-12-12T16:10:01.123456+00:00');
      expect(preview.value, 35960);
      expect(preview.lastPurchase?.invoiceNumber, '53976');
      expect(preview.sameSet?.sku, '23325');
      expect(preview.selectedSet?.split.map((l) => l.unitCost), [4495, 4495]);
      expect(preview.skuConflicts, {'23325-L'});
    });

    test('un juego apenas parecido no se ofrece como el mismo producto', () {
      final candidate = SetConversionCandidate.fromJson({
        'id': 's2',
        'sku': '19131',
        'name': 'Juego de Dirección Neco',
        'full_sets': 2,
        'similarity': 0.52,
        'same_name': false,
        'pieces': const [],
      });
      expect(candidate.looksSame, isFalse);
    });

    test('el resultado dice cuántos juegos quedan y qué recibió cada pieza',
        () {
      final result = ProductSetConversionResult.fromJson({
        'conversion_id': 'c1',
        'mode': 'join_existing',
        'set_product_id': 's1',
        'sets_moved': 4,
        'full_sets_available': 4,
        'value_in': 35960.0,
        'pieces': [
          {'sku': '23325-L', 'units': 4, 'stock_after': 4, 'unit_cost': 4495},
          {'sku': '23325-R', 'units': 4, 'stock_after': 4, 'unit_cost': 4495},
        ],
      });
      expect(result.mode, ProductSetConversionMode.joinExisting);
      expect(result.fullSetsAvailable, 4);
      expect(result.pieces.map((p) => p.stockAfter), [4, 4]);
    });

    test('el borrador manda costo y precio como los lee la base', () {
      const draft = SetPieceDraft(
        label: 'Izquierdo',
        name: ' Shifter Izquierdo ',
        sku: '23325-L ',
        costPercent: 50,
        price: 12000,
      );
      expect(draft.toJson(priceRatio: 0.5), {
        'label': 'Izquierdo',
        'name': 'Shifter Izquierdo',
        'sku': '23325-L',
        'quantity_in_set': 1,
        'cost_ratio': 0.5,
        'price': 12000.0,
        'price_ratio': 0.5,
      });
    });
  });
}
