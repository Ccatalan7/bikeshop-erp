// La tarjeta de la foto del ingreso: lo que se lee, y la imagen de catálogo que
// llega después y reemplaza a la foto (lámina 2 de GPT, 2026-12-21).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_intake_card.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_part_rows.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_bike_intake.dart';
import '../support/frame_capture.dart';

void main() {
  setUpAll(prepareFrameCapture);
  Uint8List fixture(String name) =>
      File('test/fixtures/bike_camera/$name.jpg').readAsBytesSync();

  Future<(FakeBikeIntake, BikeIntakeSession)> show(WidgetTester tester,
      {Size size = const Size(400, 900),
      Brightness brightness = Brightness.light,
      bool still = false}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeBikeIntake()
      ..portraitBytes = fixture('ruta')
      ..answer = (_) => FakeBikeIntake.facts({
            'brand': 'Oxford',
            'model': 'Merak',
            'type': 'mtb_hardtail',
            'color': 'Rojo y negro',
            'wheel': '27.5',
          });
    final session = BikeIntakeSession(
        gateway: server,
        prepare: plainPhotos,
        patience: const Duration(seconds: 4));
    addTearDown(session.dispose);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.all.first, brightness: brightness),
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: still),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child:
                BikeIntakeCard(session: session, form: const {}, onPick: () {}),
          ),
        ),
      ),
    ));
    return (server, session);
  }

  Future<void> begin(BikeIntakeSession session) =>
      session.begin(BikeCapture.single(fixture('mtb-oxford')),
          bikeId: 'bici', form: () => {}, fill: (_) => true);

  testWidgets('la imagen se anuncia cuando ya se leyó todo, y al llegar queda',
      (tester) async {
    final (server, session) = await show(tester);
    server.set = {'portraitStatus': 'making'};
    await begin(session);
    await tester.pump();
    await tester.runAsync(() => precacheImage(
        MemoryImage(session.photo!), tester.element(find.byType(Scaffold))));
    await tester.pump();
    expect(find.text('Oxford Merak'), findsOneWidget);
    expect(find.text('Creando imagen'), findsOneWidget);
    expect(find.bySemanticsLabel('Imagen de la bici'), findsNothing);
    await captureFrame('ingreso-creando-imagen');

    server.set = {'portraitStatus': 'done', 'portraitPath': 'x.jpg'};
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(session.portrait, isNotNull);
    await tester.runAsync(() => precacheImage(
        session.portrait!, tester.element(find.byType(Scaffold))));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await captureFrame('ingreso-imagen-a-mitad');
    expect(find.text('Creando imagen'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Imagen de la bici'), findsOneWidget);
    await captureFrame('ingreso-imagen-lista');
  });

  testWidgets('sin animaciones aparece de una vez, y una que no carga no tapa',
      (tester) async {
    final (server, session) = await show(tester,
        size: const Size(1200, 700), brightness: Brightness.dark, still: true);
    server.set = {'portraitStatus': 'done', 'portraitPath': 'x.jpg'};
    server.portraitBytes = Uint8List.fromList([1, 2, 3]);
    await begin(session);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Foto de la bici'), findsOneWidget);
    expect(find.bySemanticsLabel('Imagen de la bici'), findsNothing);

    server.portraitBytes = fixture('ruta');
    await begin(session);
    await tester.pump();
    await tester.runAsync(() => precacheImage(
        session.portrait!, tester.element(find.byType(Scaffold))));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Imagen de la bici'), findsOneWidget);
    await captureFrame('ingreso-imagen-lista-escritorio-oscuro');
  });

  testWidgets('sin saldo no dice nada: queda la foto y los datos',
      (tester) async {
    final (server, session) = await show(tester);
    server.set = {'portraitStatus': 'waiting_credit'};
    await begin(session);
    await tester.pumpAndSettle();
    expect(find.text('Creando imagen'), findsNothing);
    expect(find.text('Oxford Merak'), findsOneWidget);
    expect(find.bySemanticsLabel('Foto de la bici'), findsOneWidget);
  });

  for (final (name, size, brightness) in [
    ('telefono', const Size(400, 1120), Brightness.light),
    ('escritorio-oscuro', const Size(1200, 620), Brightness.dark),
  ]) {
    testWidgets(
        'lo dudoso se confirma de un toque y una pieza se corrige: $name',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = BikeIntakeSession(
          gateway: FakeBikeIntake()
            ..answer = (_) => FakeBikeIntake.facts({
                  'brand': 'Trek',
                  'model': 'Marlin 5',
                  'color': 'Rojo y negro',
                  'wheel': '29',
                  'tires': 'Maxxis Ardent 29x2.25',
                }, low: {
                  'type': BikeType.mountainHardtail.dbValue,
                  'brakes': 'hydraulic_disc',
                  'speeds': '2x8',
                  'rear_derailleur': 'Shimano Altus M310',
                  'years': '2026',
                  'fork': 'SR Suntour XCT 30',
                  'fork_travel_mm': '100',
                  'crankset': 'Prowheel',
                  'chainrings': '46/30',
                  'cassette': 'Shimano HG200 12-32',
                }),
          prepare: plainPhotos);
      addTearDown(session.dispose);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: brightness),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ListenableBuilder(
              listenable: session,
              builder: (context, _) => BikeIntakeCard(
                session: session,
                form: {...session.observations},
                onPick: () {},
                onConfirm: (field) =>
                    session.say(field, session.facts[field]!.value),
                onWrite: session.say,
              ),
            ),
          ),
        ),
      ));
      await begin(session);
      await tester.pump();
      await tester.runAsync(() => precacheImage(
          MemoryImage(session.photo!), tester.element(find.byType(Scaffold))));
      await tester.pumpAndSettle();
      await captureFrame('ingreso-por-confirmar-$name');
      final buttons = find.text('Confirmar');
      expect(buttons, findsNWidgets(7),
          reason: 'lo que la foto vio claro no se pregunta');
      expect({
        for (final button in find.byType(OutlinedButton).evaluate())
          button.size!.width
      }, hasLength(1), reason: 'una sola columna de botones iguales');
      // Lo seguro, junto bajo el nombre; una pieza segura, después de las dudas.
      double at(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(find.text('Aro 29'), findsOneWidget);
      expect(at('Aro 29'), lessThan(at('Shimano HG200 12-32')));
      expect(at('Rojo y negro'), closeTo(at('Aro 29'), 30));
      expect(at('Maxxis Ardent 29x2.25'),
          greaterThanOrEqualTo(at('Prowheel · 46/30')));
      // Las líneas, de arriba abajo y de izquierda a derecha.
      List<String> order() {
        final rows = find.byType(BikeFactRow).evaluate().toList();
        Offset spot(Element row) =>
            (row.renderObject! as RenderBox).localToGlobal(Offset.zero);
        rows.sort((a, b) => spot(a).dx == spot(b).dx
            ? spot(a).dy.compareTo(spot(b).dy)
            : spot(a).dx.compareTo(spot(b).dx));
        return [for (final row in rows) (row.widget as BikeFactRow).label];
      }

      final before = order();

      await tester.tap(find.bySemanticsLabel('Confirmar Horquilla'));
      await tester.pumpAndSettle();
      expect(session.confirmed, {PhotoField.fork, PhotoField.forkTravel},
          reason: 'la línea entera');
      expect(buttons, findsNWidgets(6));

      await tester.tap(find.text('Shimano HG200 12-32'));
      await tester.pumpAndSettle();
      await captureFrame('ingreso-corregir-$name');
      await tester.enterText(
          find.byKey(const ValueKey('bike-part-cassette')), 'SunRace CSM55');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('SunRace CSM55'), findsOneWidget);
      expect(order(), before, reason: 'resuelta, sigue en su lugar');
      expect(find.bySemanticsLabel('Confirmar Piñón'), findsNothing);
      expect(session.observations['cassette'], 'SunRace CSM55');

      // Con caja propia en el formulario: se confirma aquí y se corrige allá.
      await tester.tap(find.text('Disco hidráulico'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bike-part-save')), findsNothing);
      await captureFrame('ingreso-confirmado-$name');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('con las cajas al lado, sólo lo que falta confirmar',
      (tester) async {
    final session = BikeIntakeSession(
        gateway: FakeBikeIntake()
          ..answer = (_) => FakeBikeIntake.facts({
                'brand': 'Trek',
                'model': 'Marlin 5',
                'wheel': '29',
                'type': BikeType.mountainHardtail.dbValue,
              }, low: {
                'years': '2026',
                'tires': 'Bontrager XR2 29x2.20',
              }),
        prepare: plainPhotos);
    addTearDown(session.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: session,
            builder: (context, _) => BikeIntakeCard(
              session: session,
              facts: IntakeFacts.parts,
              form: {...session.observations},
              onPick: () {},
              onConfirm: (field) =>
                  session.say(field, session.facts[field]!.value),
              onWrite: session.say,
            ),
          ),
        ),
      ),
    ));
    await begin(session);
    await tester.pumpAndSettle();
    expect(find.text('Trek Marlin 5'), findsNothing);
    expect(find.text('Aro 29'), findsNothing);
    expect(find.text('2026'), findsOneWidget);
    expect(find.text('Bontrager XR2 29x2.20'), findsOneWidget);
    expect(find.text('Confirmar'), findsNWidgets(2));
  });
}
