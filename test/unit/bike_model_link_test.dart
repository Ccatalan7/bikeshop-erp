// La bici y su modelo en el catálogo (dueño, 2026-12-22: «¿todas estas bicicletas que
// yo vaya agregando van a enriquecer el catálogo?»). GPT, el mismo día: sólo 8 de las
// 590 bicis tenían año, así que la ficha de una Marlin 5 de 2026 no puede llenar sola
// la de otra Marlin 5.
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_model_link.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';
import 'package:vinabike_erp/shared/models/bike_catalog_models.dart';

import '../support/fake_bike_catalog.dart';
import '../support/fake_bike_intake.dart';

void main() {
  final gen3 = factorySheet('gen3', 'Marlin 5 Gen 3', '2026-2027', {
    'wheel': '29"',
    'speeds': '2x9',
    'brakes': 'hydraulic_disc',
    'fork': 'RST Gila',
    'color': 'Rojo'
  });
  final gen2 = factorySheet('gen2', 'Marlin 5 Gen 2', '2022',
      {'wheel': '29"', 'speeds': '3x7', 'tires': 'Bontrager 2.2'});
  final other = factorySheet('otra', 'Marlin 50', '2026', {'wheel': '26"'});

  /// Un formulario: lo escrito y lo que vino de una ficha.
  late Map<String, String> written;
  late Set<PhotoField> sheet;
  late FakeBikeCatalog catalog;
  late BikeModelLink link;
  setUp(() {
    written = {'brand': 'TREK', 'model': 'marlin-5'};
    sheet = {};
    catalog = FakeBikeCatalog([gen3, gen2, other]);
    link = BikeModelLink(
      form: () => written,
      fill: (fact) {
        written[fact.field.code] = fact.value;
        if (fact.fromSheet) sheet.add(fact.field);
        return true;
      },
      fromSheet: (field) => sheet.contains(field),
      clear: (field) {
        written.remove(field.code);
        sheet.remove(field);
      },
      catalog: catalog,
      pause: Duration.zero,
    );
    addTearDown(link.dispose);
  });
  Future<void> look() async {
    link.look();
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  List<String> offered() =>
      [for (final version in link.versions) link.label(version)];

  test('el nombre se reconoce escrito distinto', () {
    const names = ['Trek', 'S-Works', 'Génesis'];
    String same(String text) => bikeNamed(names, (name) => name, text) ?? '-';
    expect([
      same('TREK '),
      same('s works'),
      same('SWORKS'),
      same('genesis'),
      same('Trek 2'),
      same('')
    ], [
      'Trek',
      'S-Works',
      'S-Works',
      'Génesis',
      '-',
      '-'
    ]);
  });

  test('ofrece las versiones de ese modelo y no las de otro', () async {
    await look();
    expect(offered(), ['Gen 3 · 2026', 'Gen 2 · 2022'],
        reason: 'una Marlin 50 no es una Marlin 5');
    expect(link.id, isNull,
        reason: 'conocer una ficha no dice que la bici sea ésa');
    expect(written.keys, ['brand', 'model'], reason: 'ni llena nada sola');
  });

  test('una bici de 2019 no hereda la ficha de 2026', () async {
    written['years'] = '2019';
    await look();
    expect(offered(), isEmpty);
    written['years'] = '2027';
    await look();
    expect(offered(), ['Gen 3 · 2026'],
        reason: 'esa ficha vale para 2026 y 2027');
  });

  test('elegir una versión llena lo vacío y nunca lo que ya estaba', () async {
    written.addAll({'wheel': '27.5"', 'years': ''});
    await look();
    link.choose(gen3);
    expect(link.id, 'gen3');
    expect(
        written,
        {
          'brand': 'TREK',
          'model': 'marlin-5',
          'wheel': '27.5"',
          'years': '2026-2027',
          'speeds': '2x9',
          'brakes': 'hydraulic_disc',
          'fork': 'RST Gila',
        },
        reason: 'el color es de cada bici');

    // Otra versión se lleva lo de la anterior, salvo lo que alguien confirmó.
    sheet.remove(PhotoField.brakes);
    link.choose(gen2);
    expect(written, {
      'brand': 'TREK',
      'model': 'marlin-5',
      'wheel': '27.5"',
      'years': '2022',
      'speeds': '3x7',
      'brakes': 'hydraulic_disc',
      'tires': 'Bontrager 2.2',
    });
    link.choose(null);
    expect(link.id, isNull);
    expect(written, {
      'brand': 'TREK',
      'model': 'marlin-5',
      'wheel': '27.5"',
      'brakes': 'hydraulic_disc'
    });
  });

  test('cada ficha va con su modelo del taller', () {
    BikeModel model(String id, String name) =>
        BikeModel(id: id, tenantId: 't', brandId: 'trek', name: name);
    final of = sheetsByModel([
      gen3,
      gen2,
      other
    ], [
      model('m', 'Marlin'),
      model('m5', 'MARLIN 5'),
      model('fx', 'FX 1'),
    ]);
    expect(of['m5'], [gen3, gen2]);
    expect(of['m'], [other], reason: 'una Marlin 50 no es una Marlin 5');
    expect(sheetsByModel([gen3], [model('fx', 'FX 1')]), {
      null: [gen3]
    });
  });

  test('la ficha se lee entera, con los dos valores donde no coinciden', () {
    final sheet = factorySheet('d', 'Marlin 5', '2026', {
      'speeds': '2x9',
      'brakes': 'hydraulic_disc'
    }, disputed: {
      'drivetrain_speeds': [18, 10],
      'drivetrain_config': ['2x9', '1x10'],
    });
    expect(
        [for (final row in modelSheetRows(sheet)) '${row.label}: ${row.value}'],
        ['Frenos: Disco hidráulico', 'Velocidades: 2x9 o 1x10']);
  });

  test('lo que dos páginas dicen distinto no se sugiere', () {
    final doubt = factorySheet('d', 'Marlin 5', '2026', {
      'speeds': '2x9',
      'wheel': '29"'
    }, disputed: {
      'drivetrain_config': ['2x9', '1x10']
    });
    expect([for (final fact in modelSheetFacts(doubt)) fact.field],
        [PhotoField.years, PhotoField.wheel]);
  });

  test('otro nombre es otra bici', () async {
    await look();
    link.choose(gen3);
    await look();
    expect(link.id, 'gen3');
    written['model'] = 'Marlin 7';
    await look();
    expect(link.id, isNull);
    expect(written, {'brand': 'TREK', 'model': 'Marlin 7'});
  });

  test('lo guardado se abre como estaba, aunque el catálogo no lo explique',
      () async {
    await link.open('perdido');
    await look();
    expect(link.id, 'perdido');
    await link.open('gen2');
    await look();
    expect((link.id, offered().first), ('gen2', 'Gen 3 · 2026'));
    await link.open(null);
    expect(link.id, isNull);
  });

  test('una ficha vieja sin su página no se ofrece', () async {
    catalog.models
      ..clear()
      ..add(BikeCatalogEntry(
          id: 'x',
          brand: 'Trek',
          modelName: 'Marlin 5',
          modelYear: 2024,
          dataSource: 'bike_index'));
    await look();
    expect(offered(), isEmpty);
  });

  group('la foto', () {
    Future<BikeIntakeSession> read(Map<String, Object?> sheet) async {
      final server = FakeBikeIntake()
        ..answer = (stage) => {
              ...FakeBikeIntake.facts({'brand': 'Trek', 'model': 'Marlin 5'}),
              if (stage == 'lookup') 'modelSheet': sheet,
            };
      final session = BikeIntakeSession(gateway: server, prepare: plainPhotos);
      addTearDown(session.dispose);
      await session.begin(BikeCapture.single(server.remotePhoto),
          bikeId: 'b', form: () => written, fill: (_) => true);
      return session;
    }

    const page = {
      'id': 'gen3',
      'brand': 'Trek',
      'name': 'Marlin 5 Gen 3',
      'year': 2026
    };

    test('que prueba la versión la deja enlazada', () async {
      await look();
      link.hear(await read({...page, 'exact': true}));
      expect(link.id, 'gen3');
      await look();
      expect(catalog.asked, hasLength(2),
          reason: 'el catálogo pudo aprender una más');
      expect(offered(), ['Gen 3 · 2026', 'Gen 2 · 2022']);
    });

    test('que no la prueba sólo la ofrece', () async {
      link.hear(await read({...page, 'exact': false}));
      await look();
      expect(link.id, isNull);
      expect(offered(), contains('Gen 3 · 2026'));
    });

    test('no cambia lo que ya decidió una persona, ni enlaza otra bici',
        () async {
      final session = await read({...page, 'exact': true});
      link.choose(null);
      link.hear(session);
      expect(link.id, isNull);

      await link.open(null);
      written['years'] = '2019';
      link.hear(await read({...page, 'exact': true}));
      expect(link.id, isNull);
    });
  });
}
