import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/bike_finder_search.dart';

void main() {
  const oxfordFelipe = [
    BikeFinderSearchField('Oxford South Mountain Soul', weight: 125),
    BikeFinderSearchField('Gonzalo Villagra', weight: 120),
    BikeFinderSearchField('+56 9 1019 2019', weight: 128),
    BikeFinderSearchField('OX-SOUTH-2024', weight: 135),
  ];

  test('combines bicycle, customer, and telephone tokens', () {
    expect(
      bikeFinderRelationalSearchScore(
        query: 'oxford gonzalo',
        fields: oxfordFelipe,
      ),
      greaterThan(0),
    );
    expect(
      bikeFinderRelationalSearchScore(
        query: 'oxford gonzalo 2019',
        fields: oxfordFelipe,
      ),
      greaterThan(0),
    );
    expect(
      bikeFinderRelationalSearchScore(
        query: 'oxford luciano',
        fields: oxfordFelipe,
      ),
      0,
    );
  });

  test('tolerates one small spelling mistake without broadening numbers', () {
    const voltta = [
      BikeFinderSearchField('Voltta Prato', weight: 125),
      BikeFinderSearchField('Bastian Kramer', weight: 120),
      BikeFinderSearchField('+569 10152015', weight: 128),
    ];

    expect(
      bikeFinderRelationalSearchScore(query: 'volta', fields: voltta),
      greaterThan(0),
    );
    expect(
      bikeFinderRelationalSearchScore(query: 'bastain volta', fields: voltta),
      greaterThan(0),
    );
    expect(
      bikeFinderRelationalSearchScore(query: '94845975', fields: voltta),
      0,
    );
  });

  test('normalizes accents, punctuation, serials, and formatted phones', () {
    const fields = [
      BikeFinderSearchField('Damián Escárate'),
      BikeFinderSearchField('+56 9 1014 2014'),
      BikeFinderSearchField('DBG-DRIVETRAIN-NO-PROFILE-1777'),
    ];

    expect(
      bikeFinderRelationalSearchScore(
        query: 'damian 1014 2014',
        fields: fields,
      ),
      greaterThan(0),
    );
    expect(
      bikeFinderRelationalSearchScore(
        query: '56910142014',
        fields: fields,
      ),
      greaterThan(0),
    );
    expect(
      bikeFinderRelationalSearchScore(
        query: 'dbgdrivetrainnoprofile1777',
        fields: fields,
      ),
      greaterThan(0),
    );
  });

  test('exact matches rank above fuzzy matches', () {
    final exact = bikeFinderRelationalSearchScore(
      query: 'volta',
      fields: const [BikeFinderSearchField('Volta Urban')],
    );
    final fuzzy = bikeFinderRelationalSearchScore(
      query: 'volta',
      fields: const [BikeFinderSearchField('Voltta Urban')],
    );

    expect(exact, greaterThan(fuzzy));
  });
}
