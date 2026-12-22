// La tarjeta de la foto del ingreso: lo que se lee, y la imagen de catálogo que
// llega después y reemplaza a la foto (lámina 2 de GPT, 2026-12-21).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_intake_card.dart';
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
}
