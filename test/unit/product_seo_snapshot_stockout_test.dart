import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/models/public_product_visibility_policy.dart';

import '../../scripts/generate_product_seo_snapshots.dart' as snapshots;

/// Una ficha agotada conserva su snapshot; los listados (catálogo y
/// categorías) siguen el ajuste de stock del sitio, igual que la tienda.
void main() {
  Map<String, dynamic> row({
    String type = 'product',
    bool track = true,
    int quantity = 0,
  }) =>
      {
        'product_type': type,
        'track_stock': track,
        'stock_quantity': quantity,
      };

  test('con «sólo disponibles» un agotado sale de los listados', () {
    const policy = PublicCatalogStockPolicy.availableOnly;
    expect(
        snapshots.isSeoListingStockEligible(row(quantity: 3), policy), isTrue);
    expect(snapshots.isSeoListingStockEligible(row(), policy), isFalse);
    expect(
        snapshots.isSeoListingStockEligible(row(track: false), policy), isTrue,
        reason: 'sin control de stock siempre se lista');
    expect(snapshots.isSeoListingStockEligible(row(type: 'service'), policy),
        isTrue);
  });

  test('con «todos» se lista también el agotado', () {
    expect(
      snapshots.isSeoListingStockEligible(
        row(),
        PublicCatalogStockPolicy.all,
      ),
      isTrue,
    );
  });

  // La tienda suma lo que se vende a pedido a lo que su ajuste deja pasar
  // (`get_public_products_faceted_v2`, 20261120140000), esté como esté el
  // stock. La fila lo dice con la misma clave que las filas de la tienda.
  test('lo que se vende a pedido se lista aunque esté en cero', () {
    Map<String, dynamic> onOrder({int quantity = 0}) => {
          ...row(quantity: quantity),
          'sold_out_offer': 'on_order',
        };
    for (final policy in PublicCatalogStockPolicy.values) {
      expect(
        snapshots.isSeoListingStockEligible(onOrder(), policy),
        isTrue,
        reason: '$policy',
      );
      expect(
        snapshots.isSeoListingStockEligible(onOrder(quantity: 4), policy),
        isTrue,
        reason: '$policy, con stock',
      );
    }
    // «Se cotiza» no es un listado: sin stock sigue fuera.
    expect(
      snapshots.isSeoListingStockEligible(
        {...row(), 'sold_out_offer': 'quote'},
        PublicCatalogStockPolicy.availableOnly,
      ),
      isFalse,
    );
  });

  test('qué se vende a pedido se pregunta de a 200, como responde la lectura',
      () async {
    final asked = <List<String>>[];
    final ids = [
      for (var i = 0; i < 450; i++) 'p-${i.toString().padLeft(3, '0')}'
    ];
    final onOrder = await snapshots.fetchSeoSnapshotOnOrderProductIds(
      supabaseUrl: 'https://project.example',
      tenantId: 'tenant-1',
      serviceRoleKey: 'not-used-by-loader',
      // Repetidos y vacíos no gastan una pregunta.
      productIds: [...ids.reversed, 'p-000', ' ', ''],
      loader: (batch) async {
        asked.add(batch);
        return {
          for (final id in batch)
            if (id == 'p-007' || id == 'p-399')
              id: {'mode': 'on_order', 'leadDaysMin': 3, 'leadDaysMax': 5}
            else if (id == 'p-200')
              id: {'mode': 'quote'},
          // Lo que nadie preguntó no entra.
          'p-otro': {'mode': 'on_order'},
        };
      },
    );
    expect(asked.map((batch) => batch.length), [200, 200, 50]);
    expect(asked.expand((batch) => batch).toList(), ids);
    expect(onOrder, {'p-007', 'p-399'});

    expect(
      await snapshots.fetchSeoSnapshotOnOrderProductIds(
        supabaseUrl: 'https://project.example',
        tenantId: 'tenant-1',
        serviceRoleKey: 'not-used-by-loader',
        productIds: const [],
        loader: (batch) async => fail('nothing to ask'),
      ),
      isEmpty,
    );
  });

  test('con «sólo agotados» se lista sólo lo que no tiene stock', () {
    const policy = PublicCatalogStockPolicy.outOfStockOnly;
    expect(snapshots.isSeoListingStockEligible(row(), policy), isTrue);
    expect(
        snapshots.isSeoListingStockEligible(row(quantity: 2), policy), isFalse);
  });
}
