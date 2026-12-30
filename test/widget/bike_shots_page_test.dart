import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_shots_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Desde el navegador de un teléfono también se piden las tres fotos (dueño,
/// 2026-12-29: «¿cómo se ha llenado la ficha técnica entonces?»).
void main() {
  late Uint8List bike, gear, lever;
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    Uint8List read(String name) =>
        File('test/fixtures/bike_camera/$name').readAsBytesSync();
    bike = read('mtb-oxford.jpg');
    gear = read('meson.jpg');
    lever = read('meson.jpg');
  });

  late List<Uint8List?> shots;
  BikeCapture? taken;
  var closed = false;
  setUp(() {
    shots = [bike, gear, lever];
    taken = null;
    closed = false;
    BikeIntakeSession.debugPick = () async => shots.removeAt(0);
  });
  tearDown(() => BikeIntakeSession.debugPick = null);

  Future<void> open(WidgetTester tester,
      {Size size = const Size(390, 844), double scale = 1}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: Brightness.light),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale, maxScaleFactor: scale, child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              taken = await BikeShotsPage.open(context);
              closed = true;
            },
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Finder at(String key) => find.byKey(ValueKey('bike-shots-$key'));
  Future<void> settle(WidgetTester tester) async {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
  }

  testWidgets('pide la completa, el cambio y el mando, y entrega las tres',
      (tester) async {
    await open(tester);
    expect(find.text('1 de 3 fotos'), findsOneWidget);
    expect(find.text('Foto del cambio trasero'), findsOneWidget);
    await settle(tester);
    await captureFrame('tres-fotos-una');
    await tester.tap(at('next'));
    await tester.pumpAndSettle();
    expect(find.text('Foto del mando derecho'), findsOneWidget);
    await tester.tap(at('next'));
    await tester.pumpAndSettle();
    expect(find.text('3 de 3 fotos'), findsOneWidget);
    await settle(tester);
    await captureFrame('tres-fotos-listas');
    await tester.tap(at('next'));
    await tester.pumpAndSettle();
    expect(taken!.photos.keys, BikeShot.values);
    expect(taken!.photos[BikeShot.drivetrain], gear);
  });

  testWidgets('con una sola también se puede seguir', (tester) async {
    await open(tester);
    await tester.tap(at('done'));
    await tester.pumpAndSettle();
    expect(taken!.photos.keys, [BikeShot.full]);
  });

  testWidgets('cancelar la cámara deja lo que había', (tester) async {
    shots = [bike, null, gear];
    await open(tester);
    await tester.tap(at('next'));
    await tester.pumpAndSettle();
    expect(find.text('1 de 3 fotos'), findsOneWidget);
    await tester.tap(at('cockpit'));
    await tester.pumpAndSettle();
    expect(find.text('2 de 3 fotos'), findsOneWidget);
    expect(find.text('Foto del cambio trasero'), findsOneWidget);
  });

  testWidgets('sin la primera no se abre nada; cancelar bota las fotos',
      (tester) async {
    shots = [null];
    await open(tester);
    expect(find.byType(BikeShotsPage), findsNothing);
    expect(closed, isTrue);
    expect(taken, isNull);
    shots = [bike];
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(at('close'));
    await tester.pumpAndSettle();
    expect(taken, isNull);
  });

  testWidgets('cabe en un teléfono chico con letra grande', (tester) async {
    await open(tester, size: const Size(340, 620), scale: 1.3);
    expect(tester.takeException(), isNull);
  });
}
