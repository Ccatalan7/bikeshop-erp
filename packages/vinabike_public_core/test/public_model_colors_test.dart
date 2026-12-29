import 'package:test/test.dart';
import 'package:vinabike_public_core/public_store/models/public_product_model.dart';

/// A short list gives each color of a model a card of its own (2026-12-28):
/// «Cuadros» was one card although the frame comes in three colors, and the
/// page was too thin to be offered to Google.
void main() {
  Map<String, dynamic> variant(
    String color,
    String size, {
    int stock = 1,
    num price = 249990,
  }) => {
    'id': '$color-$size',
    'name': 'Cuadro Enduro 29 $color Talla $size',
    'price': price,
    'stock_quantity': stock,
    'image_url': 'https://example.invalid/$color.jpg',
    'options': {'Color': color, 'Talla': size},
  };
  PublicProductModel model(List<Map<String, dynamic>> variants) =>
      PublicProductModel.fromJson({
        'id': 'm1',
        'name': 'Cuadro Enduro 29',
        'axes': [
          {
            'name': 'Color',
            'values': ['Negro', 'Blanco', 'Azul'],
          },
          {
            'name': 'Talla',
            'values': ['S1', 'S2', 'S3'],
          },
        ],
        'variants': variants,
      })!;

  /// The row a listing gives for the whole model.
  Map<String, dynamic> listed(String id) => {
    'id': id,
    'name': 'la que más se vende',
    'model_id': 'm1',
    'model_name': 'Cuadro Enduro 29',
    'model_summary': {
      'variants': 5,
      'axes': [
        {'name': 'Color', 'count': 3},
        {'name': 'Talla', 'count': 3},
      ],
      'priceMin': 249990,
      'priceMax': 249990,
    },
  };
  bool inStock(Map<String, dynamic> row) => (row['stock_quantity'] as int) > 0;

  test('each color is a card: which one it is, its sizes and the size the '
      'list chose', () {
    final rows = publicModelColorRows(
      listed('Azul-S2'),
      model([
        variant('Azul', 'S2'),
        variant('Azul', 'S3'),
        variant('Negro', 'S1'),
        variant('Negro', 'S2'),
        variant('Blanco', 'S1'),
      ]),
      available: inStock,
    );
    expect(
      [for (final row in rows) row['id']],
      ['Negro-S2', 'Blanco-S1', 'Azul-S2'],
      reason: 'in the model\'s order; the size of the listed one when there is',
    );
    expect(
      rows.last['name'],
      'la que más se vende',
      reason: 'the listed color keeps its own row',
    );
    final cards = [
      for (final row in rows) PublicProductModelSummary.fromRow(row),
    ];
    expect(cards.first!.name, 'Cuadro Enduro 29');
    expect(cards.first!.label, 'Negro · 2 tallas');
    expect(cards.first!.photoName, 'Cuadro Enduro 29 Negro');
    expect(cards.last!.label, 'Azul · 2 tallas');
    expect(
      cards[1],
      isNull,
      reason: 'a color with one size is that product, under its own name',
    );
  });

  test('a color that cannot be bought is left out, as the listing leaves '
      'it', () {
    final rows = publicModelColorRows(
      listed('Negro-S1'),
      model([
        variant('Negro', 'S1'),
        variant('Blanco', 'S1', stock: 0),
        variant('Azul', 'S1', stock: 0),
        variant('Azul', 'S2'),
      ]),
      available: inStock,
    );
    expect([for (final row in rows) row['id']], ['Negro-S1', 'Azul-S2']);
    // With one color left there is nothing to tell apart.
    final row = listed('Negro-S1');
    expect(
      publicModelColorRows(
        row,
        model([variant('Negro', 'S1'), variant('Azul', 'S2', stock: 0)]),
        available: inStock,
      ).single,
      same(row),
    );
  });

  test('a card says «Desde» only when its own color costs different '
      'amounts', () {
    final rows = publicModelColorRows(
      listed('Negro-S1'),
      model([
        variant('Negro', 'S1'),
        variant('Negro', 'S2', price: 259990),
        variant('Azul', 'S1'),
        variant('Azul', 'S2'),
      ]),
      available: inStock,
    );
    final negro = PublicProductModelSummary.fromRow(rows.first)!;
    final azul = PublicProductModelSummary.fromRow(rows.last)!;
    expect((negro.priceMin, negro.priceMax), (249990, 259990));
    expect(negro.pricesVary, isTrue);
    expect(azul.pricesVary, isFalse);
  });

  test('a model without colors, or a product that is not of it, stays as it '
      'is', () {
    final sizes = PublicProductModel.fromJson({
      'id': 'm2',
      'name': 'Casco',
      'axes': [
        {
          'name': 'Talla',
          'values': ['S', 'M'],
        },
      ],
      'variants': [
        {
          'id': 'a',
          'options': {'Talla': 'S'},
        },
        {
          'id': 'b',
          'options': {'Talla': 'M'},
        },
      ],
    })!;
    final row = {'id': 'a'};
    expect(
      publicModelColorRows(row, sizes, available: (_) => true).single,
      same(row),
    );
    final stranger = {'id': 'x'};
    expect(
      publicModelColorRows(
        stranger,
        model([variant('Negro', 'S1'), variant('Azul', 'S1')]),
        available: (_) => true,
      ).single,
      same(stranger),
    );
  });

  test('only a list that does not pass its first row counts colors', () {
    expect(publicShortListCards, 4);
    expect(publicListCardCount(models: 1, colors: 3), 3);
    expect(publicListCardCount(models: 4, colors: 7), 7);
    expect(publicListCardCount(models: 5, colors: 9), 5);
    expect(publicRowHasColors(listed('Negro-S1')), isTrue);
    expect(publicRowHasColors({'id': 'suelto'}), isFalse);
  });
}
