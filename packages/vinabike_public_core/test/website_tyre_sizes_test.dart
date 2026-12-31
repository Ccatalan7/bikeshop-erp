import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';

/// The finder by size of the products block (2026-12-31, guide «Medidas de
/// neumáticos»): what fits what is the rim first and the width after, and it
/// is the same rule in the store and on the canvas.
void main() {
  WebsiteTyreSize size(String text) => WebsiteTyreSizes.parse(text)!;

  WebsiteProductSizes tube(int rim, double min, double max, [String? valve]) =>
      WebsiteProductSizes.byProduct([
        {
          'product_id': 'p',
          'rim_mm': rim,
          'width_min_mm': min,
          'width_max_mm': max,
          'valve': valve,
        },
      ])['p']!;

  test('every size has one name, one key and the rim of its wheel', () {
    final keys = [for (final size in WebsiteTyreSizes.all) size.key];
    expect(keys.toSet(), hasLength(keys.length));
    // A key goes in a page's markup, in a list split by spaces.
    expect(keys.where((key) => key.contains(' ')), isEmpty);
    for (final MapEntry(key: wheel, value: sizes)
        in WebsiteTyreSizes.byWheel.entries) {
      expect(sizes, isNotEmpty);
      for (final size in sizes) {
        expect(size.wheel, wheel);
        expect(WebsiteTyreSizes.parse(size.label), same(size));
      }
    }
  });

  test('a size is read as people write it', () {
    expect(size('29 x 2.25').rim, 622);
    expect(size('29x2.25'), same(size('29 X 2.25')));
    expect(size('700 × 35C').rim, 622);
    expect(size('12 1/2 x 2 1/4').rim, 203);
    expect(WebsiteTyreSizes.parse('30 x 2.25'), isNull);
    expect(WebsiteTyreSizes.parse(''), isNull);
    expect(WebsiteTyreSizes.parse(null), isNull);
  });

  test('two tyres that say the same wheel can be two rims', () {
    // 26 x 1.75 is 559 and 26 x 1 3/8 is 590: no width makes up for it.
    expect(size('26 x 1.75').rim, 559);
    expect(size('26 x 1 3/8').rim, 590);
    expect(size('20 x 1.75').rim, isNot(size('20 x 1 3/8').rim));
    expect(size('24 x 1.75').rim, isNot(size('24 x 1 3/8').rim));
    expect(size('28 x 1.75').rim, isNot(size('28 x 1 1/2').rim));
    // And 29, 28 and 700 can be the same one.
    expect(size('29 x 2.10').rim, size('700 x 35C').rim);

    final wide = tube(559, 30, 65);
    expect(wide.fit(size('26 x 1.75')), isTrue);
    expect(wide.fit(size('26 x 1 3/8')), isFalse);
  });

  test('a tube fits the widths of its range, give or take a millimetre '
      'and a half', () {
    // The sheet of a 29 x 1.75/2.10 tube: 44 to 53 mm.
    final narrow = tube(622, 44.5, 53.3);
    expect(narrow.fit(size('29 x 1.95')), isTrue);
    expect(narrow.fit(size('29 x 2.10')), isTrue);
    expect(narrow.fit(size('29 x 2.25')), isFalse);
    expect(narrow.fit(size('700 x 45C')), isTrue);
    expect(narrow.fit(size('700 x 40C')), isFalse);
    // A tyre is one width.
    final tyre = tube(622, 57, 57);
    expect(tyre.fit(size('29 x 2.20')), isTrue);
    expect(tyre.fit(size('29 x 2.25')), isTrue);
    expect(tyre.fit(size('29 x 2.35')), isFalse);
  });

  test('a read keeps every range of a product and drops what says nothing', () {
    final read = WebsiteProductSizes.byProduct([
      {
        'product_id': 'doble',
        'rim_mm': 622,
        'width_min_mm': '37',
        'width_max_mm': '47',
        'valve': 'Francesa (Presta)',
      },
      {
        'product_id': 'doble',
        'rim_mm': 584,
        'width_min_mm': 44,
        'width_max_mm': 57,
        'valve': 'Francesa (Presta)',
      },
      {'product_id': 'sin-ancho', 'rim_mm': 622, 'width_min_mm': 40},
      {
        'product_id': 'al-reves',
        'rim_mm': 622,
        'width_min_mm': 50,
        'width_max_mm': 40,
      },
      'nada',
      {'rim_mm': 622, 'width_min_mm': 40, 'width_max_mm': 50},
    ]);
    expect(read.keys, ['doble']);
    expect(read['doble']!.fits, hasLength(2));
    expect(read['doble']!.valve, WebsiteValve.presta);
    expect(read['doble']!.fit(size('700 x 38C')), isTrue);
    expect(read['doble']!.fit(size('27.5 x 2.10')), isTrue);
    expect(read['doble']!.fit(size('26 x 2.10')), isFalse);
  });

  test('the valve is the one the sheet names, in the shop\'s words', () {
    expect(WebsiteValve.of('Auto (Schrader / americana)'), WebsiteValve.car);
    expect(WebsiteValve.of('Francesa (Presta)'), WebsiteValve.presta);
    expect(WebsiteValve.of('Dunlop'), isNull);
    expect(WebsiteValve.of(null), isNull);
    expect(WebsiteValve.car.label, 'De auto');
  });

  group('WebsiteSizeFinder', () {
    test('a wheel opens with the width more products fit', () {
      final sizes = WebsiteTyreSizes.byWheel['26']!;
      final products = [
        tube(559, 47, 57),
        tube(559, 52, 60),
        tube(590, 35, 40),
      ];
      // 2.10 is the first that two of them take.
      expect(WebsiteSizeFinder.usual(sizes, products).width, '2.10');
      expect(WebsiteSizeFinder.usual(sizes, const []).width, sizes.first.width);
    });

    test('the valve is asked only when there are two', () {
      final car = tube(559, 40, 60, 'Auto (Schrader / americana)');
      final presta = tube(559, 40, 60, 'Francesa (Presta)');
      expect(WebsiteSizeFinder.valves([car, car]), isEmpty);
      expect(WebsiteSizeFinder.valves([presta, car]), WebsiteValve.values);
      expect(WebsiteSizeFinder.valves([tube(559, 40, 60)]), isEmpty);
    });

    test('a phone puts them in rows that fit', () {
      for (final sizes in WebsiteTyreSizes.byWheel.values) {
        final cells = WebsiteSizeFinder.phoneCells(sizes);
        expect(cells, inInclusiveRange(2, 5));
        expect(cells, lessThanOrEqualTo(sizes.length));
      }
      // Two fractions need half a phone.
      expect(WebsiteSizeFinder.phoneCells(WebsiteTyreSizes.byWheel['28']!), 2);
    });

    test('a size the shop does not have is asked for by its name', () {
      expect(
        WebsiteSizeFinder.question('cámaras', '26 x 2.10', WebsiteValve.presta),
        'Hola, busco cámaras 26 x 2.10, válvula francesa.',
      );
      expect(
        WebsiteSizeFinder.question('', '29 x 2.25'),
        'Hola, busco 29 x 2.25.',
      );
      expect(WebsiteSizeFinder.count(0), 'Sin stock');
      expect(WebsiteSizeFinder.count(1), '1 producto en stock');
      expect(WebsiteSizeFinder.count(3), '3 productos en stock');
    });
  });
}
