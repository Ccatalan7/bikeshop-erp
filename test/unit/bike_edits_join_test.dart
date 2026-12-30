import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_edits_join.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/workshop_command_outbox.dart';

/// Dos personas con la misma bici abierta: una le saca la foto con el celular y
/// la guarda, y la otra guarda tres segundos después (2026-12-29, 17:37).
void main() {
  Bike bike([Map<String, dynamic> changes = const {}]) => Bike.fromJson({
        'id': 'bici',
        'tenant_id': 't',
        'customer_id': 'c',
        'brand_id': 'b-trek',
        'brand': 'Trek',
        'model_id': 'm-marlin',
        'model': 'Marlin 5',
        'image_urls': <String>[],
        'is_active': true,
        'created_at': '2026-12-01T12:00:00Z',
        'updated_at': '2026-12-01T12:00:00Z',
        ...changes,
      });

  BikeProfile? sheet(Map<String, Object?> values,
          {Map<String, String> sources = const {},
          Set<String> confirmed = const {},
          Map<String, String> pieces = const {},
          Set<String> confirmedPieces = const {},
          Set<String> sheetPieces = const {},
          Map<String, String> intake = const {},
          String? catalog}) =>
      BikeProfile(
        id: 'ficha',
        tenantId: 't',
        bikeId: 'bici',
        catalogBikeId: catalog,
        intakeProfile: intake,
        technicalProfile: {
          'values': values,
          'sources': sources,
          'confirmed': {
            for (final key in {...values.keys, ...sources.keys})
              key: confirmed.contains(key),
          },
          if (pieces.isNotEmpty) ...{
            'photoObservations': pieces,
            'sheetObservations': [...sheetPieces],
            'confirmedObservations': [...confirmedPieces],
            'observedAt': {for (final key in pieces.keys) key: '2026-12-29'},
          },
        },
        updatedAt: DateTime.utc(2026, 12, 1, 12),
      );

  BikeEditsJoin join(
    BikeAggregate seen,
    BikeAggregate mine,
    BikeAggregate theirs, {
    BikeAggregate? opened,
  }) =>
      joinBikeEdits(
          seen: seen, opened: opened ?? seen, mine: mine, theirs: theirs);

  BikeAggregate of(Bike bike, [BikeProfile? profile]) =>
      BikeAggregate(bike: bike, profile: profile);

  test('queda lo que cambió cada uno', () {
    final both = join(
      of(bike({'notes': 'Vino sin luces'})),
      of(bike({'notes': 'Vino sin luces', 'serial_number': 'WTU123'})),
      of(bike({'notes': 'Vino sin luces', 'color': 'Negro', 'year': 2021})),
    );
    expect(both.bike.serialNumber, 'WTU123');
    expect(both.bike.color, 'Negro');
    expect(both.bike.year, 2021);
    expect(both.bike.notes, 'Vino sin luces');
    expect(both.clashes, isEmpty);
    expect(both.notice, 'Bici guardada, con el cambio que hizo otra persona');
  });

  test('lo que el formulario sugiere al abrirse no cuenta como un cambio', () {
    final seen = of(bike({'bike_type': 'road'}), sheet({}));
    final form = of(
        bike({'bike_type': 'road'}),
        sheet({'suspensionLayout': 'rigid'},
            sources: {'suspensionLayout': 'bike_type'}));
    final both = join(
      seen,
      of(bike({'bike_type': 'road', 'color': 'Rojo'}), form.profile),
      of(
          bike({'bike_type': 'gravel'}),
          sheet({'suspensionLayout': 'front_suspension'},
              sources: {'suspensionLayout': 'mechanic'},
              confirmed: {'suspensionLayout'})),
      opened: form,
    );
    expect(both.bike.color, 'Rojo');
    expect(both.bike.bikeType, BikeType.gravel);
    expect(
        both.profile!.technicalValues['suspensionLayout'], 'front_suspension');
    expect(both.profile!.technicalConfirmed['suspensionLayout'], isTrue);
    expect(both.clashes, isEmpty);
  });

  test('el mismo dato distinto: queda el de ahora y se dice cuál no', () {
    final both = join(of(bike()), of(bike({'color': 'Negro', 'year': 2022})),
        of(bike({'color': 'Gris', 'year': 2022})));
    expect(both.bike.color, 'Negro');
    expect(both.bike.year, 2022);
    expect(both.notice, endsWith('otra persona. Color: Negro, no Gris'));
  });

  test('lo que confirmó una persona le gana a lo leído en la foto', () {
    final seen = of(bike(), sheet({}));
    final both = join(
      seen,
      of(
          bike({'wheel_size': '27.5'}),
          sheet({
            'brakeType': 'rim',
            'frontSpokeHoles': 32
          }, sources: {
            'brakeType': 'photo',
            'wheelSize': 'photo',
            'frontSpokeHoles': 'mechanic'
          }, confirmed: {
            'frontSpokeHoles'
          })),
      of(
          bike({'wheel_size': '29'}),
          sheet({'brakeType': 'hydraulic_disc'},
              sources: {'brakeType': 'mechanic', 'wheelSize': 'mechanic'},
              confirmed: {'brakeType', 'wheelSize'})),
    );
    expect(both.bike.wheelSize, '29');
    final joined = both.profile!;
    expect(joined.technicalValues,
        {'brakeType': 'hydraulic_disc', 'frontSpokeHoles': 32});
    expect(joined.technicalSources['wheelSize'], 'mechanic');
    expect(joined.technicalSources['brakeType'], 'mechanic');
    expect(joined.technicalConfirmed,
        {'brakeType': true, 'wheelSize': true, 'frontSpokeHoles': true});
    expect([
      for (final clash in both.clashes) clash.text
    ], [
      'Aro: 29, no 27.5',
      'Tipo de freno: Disco hidráulico, no Llanta (rim)',
    ]);
  });

  test('los dos dicen lo mismo: basta que uno lo haya confirmado', () {
    final photo = {'brakeType': 'photo'}, mechanic = {'brakeType': 'mechanic'};
    final seen = of(bike(), sheet({}));
    for (final confirmedHere in [true, false]) {
      final one = of(bike(), sheet({'brakeType': 'rim'}, sources: photo));
      final other = of(
          bike(),
          sheet({'brakeType': 'rim'},
              sources: mechanic, confirmed: {'brakeType'}));
      final both =
          join(seen, confirmedHere ? other : one, confirmedHere ? one : other);
      expect(both.profile!.technicalConfirmed['brakeType'], isTrue);
      expect(both.profile!.technicalSources['brakeType'], 'mechanic');
      expect(both.clashes, isEmpty);
    }
  });

  test('un modelo no queda con la marca del otro', () {
    final both = join(
      of(bike(), sheet({}, catalog: 'c-marlin')),
      of(
          bike({
            'brand_id': 'b-giant',
            'brand': 'Giant',
            'model_id': null,
            'model': 'Talon 3'
          }),
          sheet({}, catalog: 'c-talon')),
      of(
          bike({
            'model_id': 'm-xcal',
            'model': 'X-Caliber 8',
          }),
          sheet({}, catalog: 'c-xcal')),
    );
    expect((both.bike.brandId, both.bike.brand), ('b-giant', 'Giant'));
    expect((both.bike.modelId, both.bike.model), (null, 'Talon 3'));
    expect(both.profile!.catalogBikeId, 'c-talon');

    final theirBrand = join(
      of(bike(), sheet({}, catalog: 'c-marlin')),
      of(bike({'color': 'Azul'}), sheet({}, catalog: 'c-marlin')),
      of(
          bike({
            'brand_id': 'b-giant',
            'brand': 'Giant',
            'model_id': 'm-talon',
            'model': 'Talon 3'
          }),
          sheet({}, catalog: 'c-talon')),
    );
    expect(theirBrand.bike.displayName, 'Giant Talon 3');
    expect(theirBrand.bike.color, 'Azul');
    expect(theirBrand.profile!.catalogBikeId, 'c-talon');
  });

  test('lo que puso la ficha de un modelo se va con él, si quedó otro', () {
    // Uno la enlazó a una versión del catálogo, que llenó lo que faltaba; el otro
    // dijo que es otro modelo.
    final linked = of(
        bike({'wheel_size': '29', 'color': 'Negro'}),
        sheet({
          'brakeType': 'hydraulic_disc',
          'freehubType': 'hg',
          'valveType': 'presta'
        }, sources: {
          'brakeType': 'catalog',
          'freehubType': 'catalog',
          'valveType': 'mechanic',
          'wheelSize': 'catalog'
        }, confirmed: {
          'freehubType',
          'valveType'
        }, pieces: {
          'fork': 'RockShox Judy',
          'tires': 'Bontrager XR2'
        }, sheetPieces: {
          'fork'
        }, catalog: 'c-marlin'));
    final renamed =
        of(bike({'model_id': 'm-xcal', 'model': 'X-Caliber 8'}), sheet({}));
    for (final (mine, theirs) in [(renamed, linked), (linked, renamed)]) {
      final both = join(of(bike(), sheet({})), mine, theirs);
      final here = identical(mine, renamed);
      expect(both.bike.color, 'Negro');
      expect(both.bike.model, 'X-Caliber 8');
      expect(both.profile!.catalogBikeId, isNull, reason: '$here');
      // Sin confirmar no es de esta bici; lo que dijo una persona, sí.
      expect(both.bike.wheelSize, isNull);
      expect(both.profile!.technicalValues,
          {'freehubType': 'hg', 'valveType': 'presta'});
      expect(both.profile!.technicalSources.keys,
          unorderedEquals(['freehubType', 'valveType']));
      expect(both.profile!.technicalProfile['photoObservations'],
          {'tires': 'Bontrager XR2'});
      expect(both.clashes, isEmpty);
    }
  });

  test('una marca que ya estaba escrita sin catálogo no es un cambio de nadie',
      () {
    final typed = {'brand_id': null, 'model_id': null};
    final both = join(
      of(bike(typed)),
      of(bike({
        'brand_id': 'b-giant',
        'brand': 'Giant',
        'model_id': null,
        'model': ''
      })),
      of(bike({...typed, 'color': 'Verde'})),
      opened: of(bike()),
    );
    expect(both.bike.brand, 'Giant');
    expect(both.bike.color, 'Verde');
    expect(both.clashes, isEmpty);
  });

  test('un modelo cambiado aquí no se pierde con la marca escrita sin catálogo',
      () {
    // El formulario la enlaza al abrirse; en el servidor sigue sólo escrita.
    final typed = {'brand_id': null, 'model_id': null};
    final both = join(
      of(bike(typed)),
      of(bike({'model_id': 'm-xcal', 'model': 'X-Caliber 8'})),
      of(bike({...typed, 'color': 'Verde'})),
      opened: of(bike({'model_id': null})),
    );
    expect((both.bike.modelId, both.bike.model), ('m-xcal', 'X-Caliber 8'));
    // El modelo del catálogo exige la marca del catálogo.
    expect((both.bike.brandId, both.bike.brand), ('b-trek', 'Trek'));
    expect(both.bike.color, 'Verde');
    expect(both.clashes, isEmpty);
  });

  test('un modelo que no quedó por ser de otra marca también se dice', () {
    final giant = {
      'brand_id': 'b-giant',
      'brand': 'Giant',
      'model_id': null,
      'model': 'Talon 3'
    };
    final xcal = {'model_id': 'm-xcal', 'model': 'X-Caliber 8'};
    final here = join(of(bike()), of(bike(giant)), of(bike(xcal)));
    expect(here.bike.displayName, 'Giant Talon 3');
    expect(here.clashes.single.text, 'Modelo: Talon 3, no X-Caliber 8');
    final there = join(of(bike()), of(bike(xcal)), of(bike(giant)));
    expect(there.bike.displayName, 'Giant Talon 3');
    expect(there.clashes.single.text, 'Modelo: Talon 3, no X-Caliber 8');
  });

  test('confirmar un dato sin cambiarlo también es decirlo', () {
    final photo = {'wheelSize': 'photo', 'brakeType': 'photo'};
    final mechanic = {'wheelSize': 'mechanic', 'brakeType': 'mechanic'};
    BikeAggregate state(String wheel, String brake, String fork,
            {bool sure = false}) =>
        of(
            bike({'wheel_size': wheel}),
            sheet({'brakeType': brake},
                sources: sure ? mechanic : photo,
                confirmed: sure ? {'wheelSize', 'brakeType'} : const {},
                pieces: {'fork': fork},
                confirmedPieces: sure ? {'fork'} : const {}));
    final seen = state('29', 'rim', 'RST Gila');
    final confirmed = state('29', 'rim', 'RST Gila', sure: true);
    final read = state('27.5', 'mechanical_disc', 'RST Blaze');
    for (final (mine, theirs) in [(confirmed, read), (read, confirmed)]) {
      final both = join(seen, mine, theirs);
      final technical = both.profile!;
      expect(both.bike.wheelSize, '29');
      expect(technical.technicalValues['brakeType'], 'rim');
      expect(technical.technicalProfile['photoObservations'],
          {'fork': 'RST Gila'});
      expect(
          technical.technicalConfirmed, {'wheelSize': true, 'brakeType': true});
      expect(technical.technicalSources, mechanic);
      expect(technical.technicalProfile['confirmedObservations'], ['fork']);
      expect([
        for (final clash in both.clashes) clash.text
      ], [
        'Aro: 29, no 27.5',
        'Tipo de freno: Llanta (rim), no Disco mecánico',
        'Horquilla: RST Gila, no RST Blaze',
      ]);
    }
  });

  test('si los dos confirmaron algo distinto, queda el de ahora y se dice', () {
    BikeAggregate says(String wheel, {bool sure = true}) => of(
        bike({'wheel_size': wheel}),
        sheet({},
            sources: {'wheelSize': 'mechanic'},
            confirmed: {if (sure) 'wheelSize'}));
    final seen = says('29', sure: false);
    for (final (mine, theirs) in [('29', '27.5'), ('27.5', '29')]) {
      final both = join(seen, says(mine), says(theirs));
      expect(both.bike.wheelSize, mine);
      expect(both.clashes.single.text, 'Aro: $mine, no $theirs');
    }
  });

  test('una medida que se fue con el freno del otro también se dice', () {
    final seen = of(bike(),
        sheet({'brakeType': 'hydraulic_disc', 'frontRotorSizeMm': 160}));
    final both = join(
      seen,
      of(
          bike(),
          sheet({'brakeType': 'hydraulic_disc', 'frontRotorSizeMm': 180},
              confirmed: {'frontRotorSizeMm'})),
      of(bike(), sheet({'brakeType': 'rim'}, confirmed: {'brakeType'})),
    );
    expect(both.profile!.technicalValues, {'brakeType': 'rim'});
    expect(both.clashes.single.text, 'Disco delantero: no 180 mm');
  });

  test('una foto que se alcanzó a subir en otro intento no se pierde', () {
    // Al recargar la ficha, el formulario ya la muestra; el servidor no la tiene.
    final here = of(bike({
      'image_urls': ['a', 'subida']
    }));
    final both = join(
      of(bike({
        'image_urls': ['a']
      })),
      here,
      of(bike({
        'image_urls': ['a', 'celular']
      })),
      opened: here,
    );
    expect(both.bike.imageUrls, ['a', 'celular', 'subida']);
  });

  test('las fotos se suman, y la que se quitó no vuelve', () {
    final both = join(
      of(bike({
        'image_urls': ['a', 'b']
      })),
      of(bike({
        'image_urls': ['b', 'mía']
      })),
      of(bike({
        'image_urls': ['a', 'b', 'celular']
      })),
    );
    expect(both.bike.imageUrls, ['b', 'celular', 'mía']);
    expect(both.bike.imageUrl, 'b');
    expect(both.clashes, isEmpty);
  });

  test('las dos notas quedan, sin repetir lo que ya estaba', () {
    String? notes(String? was, String? mine, String? theirs) => join(
        of(bike({'notes': was})),
        of(bike({'notes': mine})),
        of(bike({'notes': theirs}))).bike.notes;
    expect(
        notes('Vino sin luces', 'Vino sin luces. Sillín roto',
            'Vino sin luces\nLlave en la caja'),
        'Vino sin luces\nLlave en la caja\nSillín roto');
    expect(notes(null, 'Sillín roto', 'Llave en la caja'),
        'Llave en la caja\nSillín roto');
    expect(notes('Uno', 'Uno', 'Dos'), 'Dos');
    expect(notes('Uno', null, 'Uno'), null);
    expect(notes(null, 'Sillín roto', 'Sillín roto y sin luces'),
        'Sillín roto y sin luces');
  });

  test('con otro freno no quedan los discos del anterior', () {
    final seen = of(bike(), sheet({}));
    final rim = of(
        bike(),
        sheet({'brakeType': 'rim', 'rimBrakeFamily': 'v_brake'},
            sources: {'brakeType': 'mechanic', 'rimBrakeFamily': 'mechanic'},
            confirmed: {'brakeType', 'rimBrakeFamily'}));
    final discs = of(
        bike(),
        sheet({
          'brakeType': 'mechanical_disc',
          'frontRotorSizeMm': 160,
          'rearRotorSizeMm': 160
        }, sources: {
          'brakeType': 'photo',
          'frontRotorSizeMm': 'photo',
          'rearRotorSizeMm': 'photo'
        }));
    final joined = join(seen, rim, discs).profile!;
    expect(joined.technicalValues,
        {'brakeType': 'rim', 'rimBrakeFamily': 'v_brake'});
    expect(joined.technicalSources.keys, {'brakeType', 'rimBrakeFamily'});
    expect(joined.technicalConfirmed.keys, {'brakeType', 'rimBrakeFamily'});

    // Un disco medido por el otro, sin decir el freno, se queda si calza.
    final measured = of(bike(), sheet({'frontRotorSizeMm': 180}));
    final hydraulic = of(bike(), sheet({'brakeType': 'hydraulic_disc'}));
    expect(join(seen, hydraulic, measured).profile!.technicalValues,
        {'brakeType': 'hydraulic_disc', 'frontRotorSizeMm': 180});
    final gone = join(seen, of(bike(), sheet({'brakeType': 'rim'})), measured);
    expect(gone.profile!.technicalValues, {'brakeType': 'rim'});
    expect(gone.clashes.single.text, 'Disco delantero: no 180 mm');
  });

  test('la transmisión es de uno: platos, piñones y velocidades juntos', () {
    final both = join(
      of(bike(), sheet({'drivetrainConfig': '3x7', 'drivetrainSpeeds': 21})),
      of(
          bike(),
          sheet({'drivetrainConfig': '1x11', 'drivetrainSpeeds': 11},
              confirmed: {'drivetrainConfig'})),
      of(
          bike(),
          sheet({'drivetrainConfig': '2x10', 'drivetrainSpeeds': 20},
              confirmed: {'drivetrainConfig', 'drivetrainSpeeds'})),
    );
    expect(both.profile!.technicalValues,
        {'drivetrainConfig': '1x11', 'drivetrainSpeeds': 11});
    expect(both.clashes.single.text, 'Transmisión: 1x11, no 2x10');
  });

  test('las piezas vistas en las fotos se juntan con quien las confirmó', () {
    final both = join(
      of(bike(), sheet({})),
      of(
          bike(),
          sheet({},
              pieces: {'fork': 'RST Gila', 'tires': 'Maxxis Ardent'},
              confirmedPieces: {'fork'})),
      of(
          bike(),
          sheet({},
              pieces: {'fork': 'RST Blaze', 'shifters': 'Shimano Altus'},
              confirmedPieces: {'shifters'})),
    );
    final technical = both.profile!.technicalProfile;
    expect(technical['photoObservations'], {
      'fork': 'RST Gila',
      'tires': 'Maxxis Ardent',
      'shifters': 'Shimano Altus'
    });
    expect(technical['confirmedObservations'], ['fork', 'shifters']);
    expect(both.clashes.single.text, 'Horquilla: RST Gila, no RST Blaze');
  });

  test('una respuesta del ingreso que cambiaron los dos también se dice', () {
    BikeAggregate answered(Map<String, String> answers) =>
        of(bike(), sheet(const {}, intake: answers));
    final joined = join(
      answered({'primaryUse': 'urban', 'storageCondition': 'indoor'}),
      answered({'primaryUse': 'trail', 'storageCondition': 'indoor'}),
      answered({'primaryUse': 'commute', 'storageCondition': 'outdoor'}),
    );
    expect(joined.profile!.intakeProfile,
        {'primaryUse': 'trail', 'storageCondition': 'outdoor'});
    expect(joined.clashes.single.text, 'Uso principal: Trail, no Traslado');
  });

  test('con más de tres distintos dice cuántos faltan', () {
    Map<String, dynamic> all(String value, int year) => {
          'color': value,
          'serial_number': value,
          'frame_size': value,
          'wheel_size': value,
          'year': year
        };
    final both = join(
        of(bike()), of(bike(all('uno', 2020))), of(bike(all('dos', 2021))));
    expect(both.clashes, hasLength(5));
    expect(both.notice, endsWith(' · 2 más'));
  });

  test('sin ficha en ninguno de los dos no inventa una', () {
    expect(join(of(bike()), of(bike({'color': 'Azul'})), of(bike())).profile,
        isNull);
  });

  test('la ficha del otro no se pierde si aquí no había', () {
    final joined = join(
      of(bike()),
      of(bike({'color': 'Azul'})),
      of(bike({'year': 2020}),
          sheet({'valveType': 'presta'}, intake: {'primaryUse': 'commute'})),
    ).profile!;
    expect(joined.id, 'ficha');
    expect(joined.technicalValues, {'valveType': 'presta'});
    expect(joined.intakeProfile, {'primaryUse': 'commute'});
    expect(joined.identityLine, contains('2020'));
  });

  group('guardar lo de los dos', () {
    const conflict = PostgrestException(
        message: 'Bicycle changed since it was loaded', code: 'PT409');
    final seen = of(bike()), mine = of(bike({'color': 'Negro'}));
    Future<({BikeAggregateSaveResult saved, BikeEditsJoin join})> save(
            _Shop shop) =>
        saveJoinedBike(shop,
            conflict: conflict, seen: seen, opened: seen, mine: mine);

    test('se guarda sobre lo último, con una llave nueva', () async {
      final shop = _Shop([
        of(bike({'year': 2021, 'updated_at': '2026-12-29T20:37:42Z'}),
            sheet({'valveType': 'presta'}))
      ]);
      final done = await save(shop);
      expect(done.saved.bike.color, 'Negro');
      expect(done.saved.bike.year, 2021);
      expect(shop.expected.single, DateTime.utc(2026, 12, 29, 20, 37, 42));
      expect(shop.keys.single, isNotEmpty);
      expect(shop.cleared.single, {'brand_id', 'model_id'});
    });

    test('si la vuelven a guardar entremedio, se junta otra vez', () async {
      final shop = _Shop([
        of(bike({'year': 2021})),
        of(bike({'year': 2022, 'updated_at': '2026-12-29T20:38:00Z'}))
      ], refuse: 1);
      expect((await save(shop)).saved.bike.year, 2022);
      expect(shop.keys.toSet(), hasLength(2));
    });

    test('a la tercera no insiste, y sin leer lo del otro no escribe nada',
        () async {
      final busy = _Shop([
        of(bike({'year': 2021}))
      ], refuse: 9);
      await expectLater(save(busy), throwsA(isA<PostgrestException>()));
      expect(busy.keys, hasLength(2));
      final unread = _Shop(const []);
      await expectLater(save(unread), throwsA(same(conflict)));
      expect(unread.keys, isEmpty);
    });
  });
}

class _Shop extends ChangeNotifier implements BikeshopService {
  _Shop(this.versions, {this.refuse = 0});

  /// Lo que se lee cada vez; la última se repite.
  final List<BikeAggregate> versions;
  int refuse;
  var _reads = 0;
  final keys = <String>[];
  final expected = <DateTime?>[];
  final cleared = <Set<String>>[];

  @override
  Future<BikeAggregate> getBikeAggregate(String bikeId) async {
    if (versions.isEmpty) throw Exception('sin conexión');
    return versions[(_reads++).clamp(0, versions.length - 1)];
  }

  @override
  Future<BikeAggregateSaveResult> saveBikeAggregate({
    required Bike bike,
    required BikeProfile? profile,
    required String operationKey,
    DateTime? expectedBikeUpdatedAt,
    DateTime? expectedProfileUpdatedAt,
    WorkshopCommandTrigger trigger = WorkshopCommandTrigger.save,
    Set<String>? acknowledgedPendingCreations,
    Set<String> clearCatalogLinks = const {},
  }) async {
    keys.add(operationKey);
    expected.add(expectedBikeUpdatedAt);
    cleared.add(clearCatalogLinks);
    if (refuse-- > 0) {
      throw const PostgrestException(
          message: 'Bicycle changed since it was loaded', code: 'PT409');
    }
    return BikeAggregateSaveResult(
        bike: bike, profile: profile, operationId: 'o', replayed: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
