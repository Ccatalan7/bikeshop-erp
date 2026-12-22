import 'dart:async';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_identity_draft.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_photo_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_studio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => BikePhotoSession.enabled = true);
  tearDown(() => BikePhotoSession.enabled = false);

  test('apagada, la foto se adjunta y nadie la lee', () async {
    BikePhotoSession.enabled = false;
    var reads = 0, attached = 0;
    final session = BikePhotoSession(read: (_, __) async {
      reads++;
      return const BikePhotoReading(true, [
        BikePhotoFact(PhotoField.color, 'Rojo', true, 'Cuadro'),
      ]);
    });
    await session.ingest(img.encodePng(img.Image(width: 160, height: 120)),
        refresh: () {},
        current: () => true,
        contextFacts: () => {},
        attach: (_) => attached++,
        accept: (_) => fail('no hay nada que aceptar'));
    expect((reads, attached), (0, 1));
    expect(session.reading, isFalse);
    expect(session.status, 'Foto lista');
  });

  for (final scenario in ['quitada', 'sin conexión', 'borrosa', 'salió']) {
    test('foto $scenario no cambia campos ante una respuesta tardía', () async {
      var live = true;
      final remote = Completer<BikePhotoReading>();
      final local = Completer<void>();
      final session = BikePhotoSession(read: (_, __) => remote.future);
      final writes = <String>[];
      final job =
          session.ingest(img.encodePng(img.Image(width: 160, height: 120)),
              refresh: () {},
              current: () => live,
              contextFacts: () => {},
              attach: (_) => local.complete(),
              accept: (fact) {
                writes.add(fact.value);
                return true;
              });
      await local.future;
      expect(session.photo, isNotNull);
      if (scenario == 'quitada') session.invalidate();
      if (scenario == 'salió') live = false;
      if (scenario == 'sin conexión') {
        remote.completeError(StateError('network'));
      } else {
        remote.complete(BikePhotoReading(scenario != 'borrosa',
            const [BikePhotoFact(PhotoField.color, 'Rojo', true, 'Cuadro')]));
      }
      await job;
      expect(writes, isEmpty);
      if (scenario == 'quitada') expect(session.photo, isNull);
      if (scenario == 'borrosa') expect(session.status, 'Foto poco clara');
      if (scenario == 'sin conexión') expect(session.photo, isNotNull);
    });
  }
  test('si el taller guardó un dato en paralelo la lectura no lo reemplaza',
      () {
    final bike = Bike(tenantId: 't', customerId: 'c');
    final draft = BikeIdentityDraft.fromBike(bike)
      ..setText(BikeIdentityField.bikeType, 'folding')
      ..setText(BikeIdentityField.wheelSize, '20')
      ..setText(BikeIdentityField.color, 'Azul');
    final next = draft.rebasedOn(bike.copyWith(color: 'Negro'),
        fromPhoto: draft.changedFields);
    final saved = next.build().bike;
    expect(saved.color, 'Negro');
    expect(saved.bikeType, BikeType.folding);
    expect(saved.wheelSize, '20');
  });
  final facts = {
    'brand': {
      'value': 'Trek',
      'confidence': 'high',
      'evidence': 'Texto en cuadro'
    },
    'years': {'value': '2019-2022', 'confidence': 'high', 'evidence': 'Serie'},
    'wheel': {'value': '29"', 'confidence': 'low', 'evidence': 'Cubierta'},
    'model': {'value': 'Marlin', 'confidence': 'high', 'evidence': null}
  };
  test('Foto poco clara no trae valores aunque el proveedor los mande', () {
    final answer = BikePhotoReading.parse({'clear': false, ...facts});
    expect(answer.clear, isFalse);
    expect(answer.values, isEmpty);
  });
  test('intervalo, evidencia ausente y certeza baja nunca se aplican solos',
      () {
    final answer = BikePhotoReading.parse({'clear': true, ...facts});
    expect(answer.values.where((f) => f.automatic).map((f) => f.field),
        [PhotoField.brand]);
    expect(
        answer.values.where((f) => f.value.contains('2019')).single.automatic,
        isFalse);
  });
  test(
      'una respuesta vieja, un campo escrito o borrado y otra marca no se pisan',
      () {
    final edit = PhotoRevision();
    edit.start({'color': 'Rojo'});
    final revision = edit.generation;
    edit.edited('model');
    expect(edit.canFill('model', {}), isFalse);
    expect(edit.canFill('color', {}), isFalse);
    expect(edit.canFill('brand', {'brand': 'Kona'}), isFalse);
    expect(edit.canFill('wheel', {}), isTrue);
    edit.start({});
    expect(edit.generation, isNot(revision));
  });
  test(
      '3:2, fondo blanco entre los tubos, color y recorte sin alterar geometría',
      () {
    final source = img.Image(width: 640, height: 480);
    img.fill(source, color: img.ColorRgb8(190, 190, 190));
    img.drawRect(source,
        x1: 100,
        y1: 140,
        x2: 540,
        y2: 340,
        color: img.ColorRgb8(170, 25, 35),
        thickness: 14);
    final result = studioFrame(img.encodePng(source));
    final output = img.decodeJpg(result.jpeg)!;
    expect((output.width, output.height), (1200, 800));
    expect(output.exif.isEmpty, isTrue);
    expect(output.getPixel(600, 400).g, greaterThan(245));
    expect(output.getPixel(600, 30).r, greaterThan(245));
    expect(output.getPixel(600, 145).g, lessThan(75));
    expect(result.removed, isTrue);
  });
}
