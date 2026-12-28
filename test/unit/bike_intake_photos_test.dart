import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';

import '../support/fake_bike_intake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = BikeCapture.single(Uint8List.fromList([1, 2, 3]));

  late FakeBikeIntake server;
  late Map<String, String> form;
  late BikeIntakeSession session;
  bool fill(BikePhotoFact fact) {
    form[fact.field.code] = fact.value;
    return true;
  }

  /// Lo que hace el formulario cuando una persona escribe.
  void write(PhotoField field, String value) {
    form[field.code] = value;
    session.edited(field);
  }

  Future<void> begin() =>
      session.begin(capture, bikeId: 'bici', form: () => form, fill: fill);

  setUp(() {
    server = FakeBikeIntake();
    form = {};
    session = BikeIntakeSession(
        gateway: server, prepare: plainPhotos, patience: Duration.zero);
  });

  test('llena lo vacío; la ficha del modelo completa y corrige a la foto',
      () async {
    server.answer = (stage) => stage == 'see'
        ? FakeBikeIntake.facts({'brand': 'Specialized', 'model': 'Carve'})
        : FakeBikeIntake.facts({'brand': 'Specialized'},
            low: {'model': 'Carve Comp 29', 'years': '2013'});
    await begin();
    expect(form,
        {'brand': 'Specialized', 'model': 'Carve Comp 29', 'years': '2013'});
    expect(session.step, BikeIntakeStep.done);
    expect(session.facts[PhotoField.years]!.high, isFalse);
    // Lo que puso la foto no se le cuenta de vuelta como escrito por alguien.
    expect(server.asked.map((call) => call.$1), ['see', 'lookup']);
    expect(server.asked.map((call) => call.$2), everyElement(isEmpty));
  });

  test('lo que escribió una persona no se toca, antes ni durante la lectura',
      () async {
    final seen = Completer<Map<String, dynamic>>();
    server.answer = (stage) async => stage == 'see'
        ? await seen.future
        : FakeBikeIntake.facts({'color': 'Rojo', 'wheel': '29"'});
    write(PhotoField.years, '2020');
    final job = begin();
    await pumpEventQueue();
    expect(session.step, BikeIntakeStep.seeing);
    write(PhotoField.color, 'Naranja');
    write(PhotoField.wheel, '');
    seen.complete(FakeBikeIntake.facts(
        {'color': 'Rojo', 'years': '2013', 'wheel': '29"', 'fork': 'Recon'}));
    await job;
    expect(form,
        {'years': '2020', 'color': 'Naranja', 'wheel': '', 'fork': 'Recon'});
    expect(server.asked.first.$2, {'years': '2020'});
    expect(server.asked.last.$2, {'years': '2020', 'color': 'Naranja'});
  });

  test('un modelo no se pone sin su marca, ni con otra escrita', () async {
    server.answer =
        (_) => FakeBikeIntake.facts({'model': 'Marlin 7', 'brand': 'Trek'});
    write(PhotoField.brand, 'Oxford');
    await begin();
    expect(form, {'brand': 'Oxford'});
  });

  test('si la foto no llega, lo dice, la conserva y deja reintentar', () async {
    server.onUpload = () async => throw const SocketException('sin red');
    await begin();
    expect(session.problem, 'No se pudo enviar la foto');
    expect(session.photo, isNotNull);
    expect(session.working, isFalse);
    expect(server.asked, isEmpty);
    server.onUpload = null;
    server.answer = (_) => FakeBikeIntake.facts({'color': 'Rojo'});
    await begin();
    expect(session.problem, isNull);
    expect(form, {'color': 'Rojo'});
  });

  test('reintentar una lectura que falló no vuelve a subir las fotos',
      () async {
    var falls = 2;
    server.answer = (_) => falls-- > 0
        ? throw StateError('memoria')
        : FakeBikeIntake.facts({'color': 'Rojo'});
    var told = 0;
    Future<void> send(BikeCapture photos) => session.begin(photos,
        bikeId: 'bici',
        form: () => form,
        fill: fill,
        onStarted: (_) async => told++);
    await send(capture);
    expect(session.problem, 'No se pudo leer la foto');
    final set = session.setId;
    await send(session.capture!);
    expect(session.problem, 'No se pudo leer la foto');
    await send(session.capture!);
    expect(form, {'color': 'Rojo'});
    expect(session.problem, isNull);
    expect(session.setId, set);
    expect([
      server.started,
      server.uploads.keys,
      told
    ], [
      [set],
      [set],
      1
    ]);
    // Otra foto sí es otro juego.
    await send(BikeCapture.single(Uint8List.fromList([4, 5, 6])));
    expect([server.started.length, told], [2, 2]);
  });

  test('con el teléfono en un bolsillo, lo leído se recoge al volver',
      () async {
    var looks = 0;
    server.answer = (_) => throw const SocketException('conexión cortada');
    server.onLook = () => switch (++looks) {
          1 => throw const SocketException('todavía sin red'),
          2 => {'readingStatus': 'pending', 'reading': null},
          3 => {
              'readingStatus': 'seen',
              'reading': FakeBikeIntake.facts({'color': 'Rojo'})
            },
          _ => {
              'readingStatus': 'done',
              'reading': FakeBikeIntake.facts({'color': 'Rojo'},
                  low: {'years': '2013'})
            },
        };
    await begin();
    expect(form, {'color': 'Rojo', 'years': '2013'});
    expect([session.problem, session.step], [null, BikeIntakeStep.done]);
    expect(server.started, hasLength(1));
  });

  test('si el servidor no pudo leerlas, tampoco se espera', () async {
    server.answer = (_) => throw const SocketException('conexión cortada');
    server.set = {'readingStatus': 'failed', 'reading': null};
    await begin();
    expect(session.problem, 'No se pudo leer la foto');
  });

  test('si el computador no se enteró de las fotos, reintentar las manda',
      () async {
    var online = false;
    Future<void> send() => session.begin(capture,
        bikeId: 'bici',
        form: () => form,
        fill: fill,
        onStarted: (_) async => online ? null : throw StateError('sin red'));
    await send();
    expect(session.problem, 'No se pudo enviar la foto');
    online = true;
    server.answer = (_) => FakeBikeIntake.facts({'color': 'Rojo'});
    await send();
    expect(session.problem, isNull);
    expect(server.started, hasLength(2));
  });

  test('una foto poco clara pide otra y no busca ficha', () async {
    server.answer = (_) => {'clear': false, 'facts': {}, 'source': null};
    await begin();
    expect(session.unclear, isTrue);
    expect(session.problem, 'Foto poco clara');
    expect(server.asked, hasLength(1));
  });

  test('si la búsqueda falla, queda lo que se vio y no se avisa nada',
      () async {
    server.answer = (stage) => stage == 'see'
        ? FakeBikeIntake.facts({'color': 'Rojo'})
        : throw StateError('too_many_readings');
    await begin();
    expect(form, {'color': 'Rojo'});
    expect(session.problem, isNull);
    expect(session.step, BikeIntakeStep.done);
  });

  test('una búsqueda larga se espera en el servidor', () async {
    server.answer = (stage) => stage == 'see'
        ? FakeBikeIntake.facts({'color': 'Rojo'})
        : {'pending': true};
    server.set = {
      'readingStatus': 'done',
      'reading': FakeBikeIntake.facts({'color': 'Rojo'}, low: {'years': '2013'})
    };
    await begin();
    expect(form, {'color': 'Rojo', 'years': '2013'});
  });

  test('guardar antes de que lleguen las fotos no las pierde', () async {
    final arrive = Completer<void>();
    server.onUpload = () => arrive.future;
    final job = begin();
    await pumpEventQueue();
    await session.attach('bici-1');
    session.dispose(); // el formulario se cerró al guardar
    expect(server.attached, isEmpty);
    arrive.complete();
    await job;
    expect(server.attached.single.$2, 'bici-1');
    expect(server.asked.map((call) => call.$1), ['see', 'lookup']);
    expect(form, isEmpty, reason: 'ya no hay formulario que llenar');
  });

  test('salir sin guardar corta lo que venía', () async {
    final arrive = Completer<void>();
    server.onUpload = () => arrive.future;
    final job = begin();
    await pumpEventQueue();
    session.dispose();
    arrive.complete();
    await job;
    expect(server.started, isEmpty);
    expect(server.asked, isEmpty);
  });

  Map<String, dynamic> portrait(String status) => {
        'portraitStatus': status,
        'portraitPath': status == 'done' ? 'taller/bici/portrait-1.jpg' : null
      };

  test('la imagen se espera aparte: ni guardar ni la lectura la necesitan',
      () async {
    final states = ['queued', 'making', 'making', 'done'];
    final seen = <bool>[];
    server.onLook = () => portrait(states.removeAt(0));
    session.addListener(() => seen.add(session.drawing));
    final arrived = <(String, int)?>[];
    void note() => arrived.add(BikeIntakeSession.portraits.value);
    BikeIntakeSession.portraits.addListener(note);
    addTearDown(() => BikeIntakeSession.portraits.removeListener(note));
    await begin();
    expect(server.startedFor, ['bici'], reason: 'su carpeta se sabe al partir');
    await pumpEventQueue();
    expect(states, isEmpty);
    expect(seen, contains(true));
    expect(session.drawing, isFalse);
    expect(session.portrait, isNotNull);
    expect(arrived, isEmpty, reason: 'todavía no hay bici que mostrar');
    await session.attach('bici');
    expect(arrived.single!.$1, 'bici');
  });

  test('si la bici ya se guardó y la ficha se cerró, igual se avisa que llegó',
      () async {
    var ready = false;
    server.onLook = () => portrait(ready ? 'done' : 'making');
    BikeIntakeSession.portraits.value = null;
    await begin();
    await session.attach('otra-bici');
    session.dispose();
    expect(BikeIntakeSession.portraits.value, isNull);
    ready = true;
    await pumpEventQueue();
    expect(BikeIntakeSession.portraits.value!.$1, 'otra-bici');
  });

  test('sin saldo, o si no sale, no se avisa nada: queda la foto', () async {
    for (final status in ['waiting_credit', 'failed']) {
      server.onLook = () => portrait(status);
      await begin();
      await pumpEventQueue();
      expect(session.drawing, isFalse);
      expect(session.portrait, isNull);
      expect(session.problem, isNull);
      expect(session.photo, isNotNull);
    }
  });

  test('un corte mientras se espera la imagen no la pierde', () async {
    var asked = 0;
    server.onLook = () => ++asked < 3
        ? throw StateError('sin conexión')
        : portrait(asked < 4 ? 'making' : 'done');
    await begin();
    await pumpEventQueue();
    expect(session.portrait, isNotNull);
  });

  test('el computador adopta las fotos del teléfono y se llena igual',
      () async {
    final states = <Map<String, dynamic>>[
      {'readingStatus': 'pending'},
      {
        'readingStatus': 'seen',
        'reading': FakeBikeIntake.facts({'brand': 'Trek', 'model': 'Marlin'})
      },
      {
        'readingStatus': 'done',
        'reading': FakeBikeIntake.facts({'brand': 'Trek'},
            low: {'model': 'Marlin 5', 'years': '2021'})
      },
    ];
    server.onLook = () => states.length > 1 ? states.removeAt(0) : states.first;
    write(PhotoField.color, 'Azul');
    await session.follow('del-telefono', form: () => form, fill: fill);
    await pumpEventQueue();
    expect(form, {
      'color': 'Azul',
      'brand': 'Trek',
      'model': 'Marlin 5',
      'years': '2021'
    });
    expect(session.step, BikeIntakeStep.done);
    expect(session.photo, server.remotePhoto);
    expect(server.asked, isEmpty, reason: 'lo manda a leer quien la sacó');
    await session.attach('bici');
    expect(server.attached, [('del-telefono', 'bici')]);
  });

  test('el computador reintenta con las fotos del teléfono, no con una copia',
      () async {
    server.set = {'readingStatus': 'failed'};
    await session.follow('juego', form: () => form, fill: fill);
    await pumpEventQueue();
    expect(session.problem, 'No se pudo leer la foto');
    server.answer = (_) => FakeBikeIntake.facts({'color': 'Rojo'});
    await session.begin(session.capture!,
        bikeId: 'bici', form: () => form, fill: fill);
    expect(form, {'color': 'Rojo'});
    expect([session.setId, server.uploads, server.started], ['juego', {}, []]);
  });

  test('una foto del teléfono que no sirve pide otra', () async {
    server.onLook = () => {
          'readingStatus': 'done',
          'reading': {'clear': false, 'facts': <String, dynamic>{}}
        };
    await session.follow('x', form: () => form, fill: fill);
    expect(session.unclear, isTrue);
    expect(form, isEmpty);
  });

  test('el teléfono termina de leer aunque la persona ya haya salido',
      () async {
    final seen = Completer<Map<String, dynamic>>();
    server.answer = (stage) async => stage == 'see'
        ? await seen.future
        : FakeBikeIntake.facts({'brand': 'Trek'});
    final told = <String>[];
    final reading = session.begin(capture,
        bikeId: 'bici',
        form: () => form,
        fill: fill,
        onStarted: (set) async => told.add(set),
        outlives: true);
    await pumpEventQueue();
    expect(told, server.started);
    session.dispose();
    seen.complete(FakeBikeIntake.facts({'brand': 'Trek'}));
    await reading;
    expect(server.asked.map((call) => call.$1), ['see', 'lookup']);
    expect(form, isEmpty, reason: 'su pantalla ya no está');
    session = BikeIntakeSession(gateway: server);
  });

  test('otra foto deja atrás la respuesta de la anterior', () async {
    final slow = Completer<Map<String, dynamic>>();
    var calls = 0;
    server.answer = (stage) async => stage == 'see' && calls++ == 0
        ? await slow.future
        : FakeBikeIntake.facts({'color': 'Azul'});
    final first = begin();
    await pumpEventQueue();
    await begin();
    slow.complete(FakeBikeIntake.facts({'color': 'Rojo'}));
    await first;
    expect(form, {'color': 'Azul'});
    expect(session.facts[PhotoField.color]!.value, 'Azul');
  });

  test('las fotos salen derechas, chicas, sin datos del lugar y con recortes',
      () async {
    final scene = img.copyResize(
        img.decodeJpg(File('test/fixtures/bike_camera/mtb-oxford.jpg')
            .readAsBytesSync())!,
        width: 2400);
    scene.exif.gpsIfd['GPSLatitudeRef'] = 'S';
    final files = await bikePhotoFiles(BikeCapture({
      BikeShot.full: img.encodeJpg(scene),
      BikeShot.cockpit: img.encodeJpg(img.Image(width: 900, height: 600)),
    }));
    expect(files.jpegs.keys,
        ['full', 'zoom-1', 'zoom-2', 'zoom-3', 'zoom-4', 'zoom-5', 'cockpit']);
    final full = img.decodeJpg(files.jpegs['full']!)!;
    expect((full.width, full.height), (1600, 1067));
    expect(full.exif.isEmpty, isTrue);
    expect(files.wheels, isNotNull);
    for (final photo in files.jpegs.values) {
      expect(photo.length, lessThan(1500000));
    }
  });

  test('de una foto chica no salen recortes: no tienen nada que agregar',
      () async {
    final files = await bikePhotoFiles(BikeCapture.single(
        File('test/fixtures/bike_camera/nino.jpg').readAsBytesSync()));
    expect(files.jpegs.keys, ['full']);
  });

  test('los recortes nunca se salen de la foto', () {
    for (final size in const [ui.Size(3000, 4000), ui.Size(4000, 3000)]) {
      for (final zoom in bikeCloseUps(null, size)) {
        expect(zoom.left, greaterThanOrEqualTo(0));
        expect(zoom.top, greaterThanOrEqualTo(0));
        expect(zoom.right, lessThanOrEqualTo(size.width));
        expect(zoom.bottom, lessThanOrEqualTo(size.height));
        expect(zoom.shortestSide, greaterThan(300));
      }
    }
  });

  test('el interruptor: apagada, sólo en la app de prueba, o para todos', () {
    expect(BikeCameraSwitch.shows(null, debug: true), isFalse);
    expect(BikeCameraSwitch.shows('off', debug: true), isFalse);
    expect(BikeCameraSwitch.shows('test', debug: true), isTrue);
    expect(BikeCameraSwitch.shows('test', debug: false), isFalse);
    expect(BikeCameraSwitch.shows('on', debug: false), isTrue);
  });
}
