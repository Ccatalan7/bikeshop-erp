import 'package:test/test.dart';
import 'package:vinabike_public_core/public_store/models/public_product_model.dart';
import 'package:vinabike_public_core/public_store/models/public_size_guide.dart';

/// 2026-12-15: the owner asked whether the frame sold by sizes had a size
/// guide (it did not) and approved the canvas this builds.
void main() {
  Map<String, Object?> variant(
    String id,
    Map<String, String> options, [
    Map<String, num>? fit,
  ]) => {'id': id, 'options': options, 'fit': ?fit};
  Map<String, num> fit(num min, num max, [num? reach]) => {
    'height_min_cm': min,
    'height_max_cm': max,
    'reach_mm': ?reach,
  };
  PublicProductModel model(
    List<String> sizes,
    List<Map<String, Object?>> variants, {
    String axis = 'Talla',
  }) => PublicProductModel.fromJson({
    'id': 'm',
    'name': 'Cuadro',
    'axes': [
      {
        'name': 'Color',
        'values': ['Negro', 'Azul'],
      },
      {'name': axis, 'values': sizes},
    ],
    'variants': variants,
  })!;
  final frame = model(
    ['S1', 'S2', 'S3'],
    [
      variant('n1', {'Color': 'Negro', 'Talla': 'S1'}, fit(160, 165, 440)),
      variant('n2', {'Color': 'Negro', 'Talla': 'S2'}, fit(165, 185, 470)),
      variant('a2', {'Color': 'Azul', 'Talla': 'S2'}, fit(165, 185, 470)),
      variant('a3', {'Color': 'Azul', 'Talla': 'S3'}, fit(180, 190, 490)),
    ],
  );
  PublicSizeGuide guide(List<(String, Map<String, num>)> rows) =>
      PublicSizeGuide(
        axis: 'Talla',
        rows: [
          for (final (size, json) in rows)
            (size: size, fit: PublicSizeFit.fromJson(json)!),
        ],
      );

  test('a height reads as it is said in Chile, in metres with a comma', () {
    final both = PublicSizeFit.fromJson(fit(165, 185, 470))!;
    expect(both.heightLabel, '1,65 a 1,85 m');
    expect(both.heightSpan, '1,65–1,85 m');
    expect(both.reachLabel, '470 mm');
    expect(const PublicSizeFit(heightMinCm: 180).heightLabel, 'desde 1,80 m');
    expect(const PublicSizeFit(heightMaxCm: 160).heightSpan, 'hasta 1,60 m');
    expect(
      const PublicSizeFit(heightMinCm: 170, heightMaxCm: 170).heightLabel,
      '1,70 m',
    );
    expect(
      const PublicSizeFit(heightMinCm: 92.5, heightMaxCm: 110).heightLabel,
      '0,925 a 1,10 m',
    );
    expect(const PublicSizeFit(reachMm: 472.5).reachLabel, '472,5 mm');
    expect(const PublicSizeFit(reachMm: 470).heightLabel, '');
    expect(const PublicSizeFit(heightMinCm: 165, reachMm: 472.5).toJson(), {
      'height_min_cm': 165,
      'reach_mm': 472.5,
    });
    expect(both.toJson()['height_max_cm'], isA<int>());
  });

  test('what says nothing is no fit', () {
    expect(PublicSizeFit.fromJson(null), isNull);
    expect(PublicSizeFit.fromJson(const <String, Object>{}), isNull);
    expect(PublicSizeFit.fromJson({'height_min_cm': 0}), isNull);
    expect(PublicSizeFit.fromJson({'height_min_cm': 'S'}), isNull);
    expect(
      PublicSizeFit.fromJson({'height_min_cm': '165.0', 'reach_mm': null}),
      const PublicSizeFit(heightMinCm: 165),
    );
  });

  test('the guide of the approved canvas', () {
    final found = PublicSizeGuide.of(frame, productId: 'n2')!;
    expect(found.axis, 'Talla');
    expect(
      [
        for (final row in found.rows)
          '${row.size} ${row.fit.heightLabel} ${row.fit.reachLabel}',
      ],
      [
        'S1 1,60 a 1,65 m 440 mm',
        'S2 1,65 a 1,85 m 470 mm',
        'S3 1,80 a 1,90 m 490 mm',
      ],
    );
    expect(found.showsReach, isTrue);
    expect(
      found.note,
      'Entre 1,80 y 1,85 m calzan dos tallas: S2 es más corta y ágil; S3, '
      'más larga y estable. Reach: largo del cuadro desde la caja de motor '
      'hasta la dirección.',
    );
    expect(found.fitOf('S3')!.heightSpan, '1,80–1,90 m');
    expect(found.fitOf('XL'), isNull);
  });

  test('every size is in it, also one the page’s color does not come in', () {
    final blue = PublicSizeGuide.of(frame, productId: 'a3')!;
    expect([for (final row in blue.rows) row.size], ['S1', 'S2', 'S3']);
  });

  test('where colors differ, the page’s own color speaks for the size', () {
    final uneven = model(
      ['M', 'L'],
      [
        variant('nm', {'Color': 'Negro', 'Talla': 'M'}, fit(160, 170)),
        variant('am', {'Color': 'Azul', 'Talla': 'M'}, fit(162, 172)),
        variant('nl', {'Color': 'Negro', 'Talla': 'L'}, fit(170, 180)),
        variant('al', {'Color': 'Azul', 'Talla': 'L'}),
      ],
    );
    String heights(String id) => [
      for (final row in PublicSizeGuide.of(uneven, productId: id)!.rows)
        row.fit.heightLabel,
    ].join(', ');
    expect(heights('nm'), '1,60 a 1,70 m, 1,70 a 1,80 m');
    // The blue L says nothing: the black one does for the size.
    expect(heights('am'), '1,62 a 1,72 m, 1,70 a 1,80 m');
  });

  test('without heights there is no guide, nor with a single size', () {
    expect(
      PublicSizeGuide.of(
        model(
          ['M', 'L'],
          [
            variant('m', {'Color': 'Negro', 'Talla': 'M'}),
            variant('l', {'Color': 'Negro', 'Talla': 'L'}),
          ],
        ),
        productId: 'm',
      ),
      isNull,
    );
    expect(
      PublicSizeGuide.of(
        model(
          ['M', 'L'],
          [
            variant('m', {'Color': 'Negro', 'Talla': 'M'}, fit(160, 170)),
            // A reach alone does not say who it is for.
            variant('l', {'Color': 'Negro', 'Talla': 'L'}, {'reach_mm': 470}),
          ],
        ),
        productId: 'm',
      ),
      isNull,
    );
  });

  test('a size without its height is left out, never invented', () {
    final partial = PublicSizeGuide.of(
      model(
        ['S', 'M', 'L'],
        [
          variant('s', {'Color': 'Negro', 'Talla': 'S'}, fit(155, 165)),
          variant('m', {'Color': 'Negro', 'Talla': 'M'}),
          variant('l', {'Color': 'Negro', 'Talla': 'L'}, fit(175, 185)),
        ],
      ),
      productId: 'm',
    )!;
    expect([for (final row in partial.rows) row.size], ['S', 'L']);
    expect(partial.note, isEmpty);
  });

  test('it is about sizes, not about any axis', () {
    expect(isPublicSizeAxis('Talla'), isTrue);
    expect(isPublicSizeAxis(' TALLAS '), isTrue);
    expect(isPublicSizeAxis('Tamaño de cuadro'), isTrue);
    expect(isPublicSizeAxis('Medida'), isFalse);
    expect(isPublicSizeAxis('Color'), isFalse);
    expect(isPublicSizeAxis(''), isFalse);
    expect(
      PublicSizeGuide.of(
        model(
          ['29', '27.5'],
          [
            variant('a', {'Color': 'Negro', 'Aro': '29'}, fit(160, 170)),
            variant('b', {'Color': 'Negro', 'Aro': '27.5'}, fit(150, 165)),
          ],
          axis: 'Aro',
        ),
        productId: 'a',
      ),
      isNull,
    );
  });

  test('the line between two sizes says only what the data says', () {
    // Gloves or pads: no reach, no talk of long and short.
    expect(
      guide([('M', fit(160, 175)), ('L', fit(172, 188))]).note,
      'Entre 1,72 y 1,75 m calzan dos tallas: M y L.',
    );
    // One ends where the next one starts: nobody is in two.
    expect(guide([('M', fit(160, 170)), ('L', fit(170, 180))]).note, isEmpty);
    // Nor across a gap between them.
    expect(guide([('M', fit(160, 168)), ('L', fit(172, 180))]).note, isEmpty);
    // Several pairs: one line for all of them.
    expect(
      guide([
        ('S', fit(155, 170, 420)),
        ('M', fit(165, 180, 445)),
        ('L', fit(175, 190, 470)),
      ]).note,
      'Cuando una estatura está en dos tallas, calzan las dos: la menor es '
      'más corta y ágil; la mayor, más larga y estable. Reach: largo del '
      'cuadro desde la caja de motor hasta la dirección.',
    );
    expect(
      guide([
        ('S', fit(155, 170)),
        ('M', fit(165, 180)),
        ('L', fit(175, 190)),
      ]).note,
      'Cuando una estatura está en dos tallas, calzan las dos.',
    );
    // The same reach in both: nothing to tell them apart by.
    expect(
      guide([
        ('M', fit(160, 175, 450)),
        ('L', fit(172, 188, 450)),
      ]).betweenSizes,
      'Entre 1,72 y 1,75 m calzan dos tallas: M y L.',
    );
    // An open end has no figure to name.
    expect(
      guide([
        ('L', {'height_min_cm': 175}),
        ('XL', {'height_min_cm': 185}),
      ]).betweenSizes,
      'Cuando una estatura está en dos tallas, calzan las dos.',
    );
  });

  test('the reach is a column only when every size has it', () {
    final partial = guide([('S1', fit(160, 165, 440)), ('S2', fit(165, 185))]);
    expect(partial.showsReach, isFalse);
    expect(partial.reachNote, isNull);
  });
}
