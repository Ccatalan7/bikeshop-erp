import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_photos_viewer.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_bike_intake.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// La imagen de una bici al lado de la foto con que se hizo.
void main() {
  late Uint8List original;
  late Uint8List image;
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    original = File('test/fixtures/bike_camera/meson.jpg').readAsBytesSync();
    image = File('test/fixtures/bike_camera/mtb-oxford.jpg').readAsBytesSync();
  });

  late FakeBikeIntake gateway;
  setUp(() => gateway = FakeBikeIntake()
    ..remotePhoto = original
    ..sets = [
      BikePhotoSet(
          id: 'hoy',
          at: DateTime.utc(2026, 12, 28, 15),
          shots: BikeShot.values),
    ]);

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 820),
    Brightness brightness = Brightness.light,
    bool withImage = true,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      home: Scaffold(
        body: BikePhotosViewer(
          title: 'Oxford Jade',
          image: withImage ? MemoryImage(image) : null,
          bikeId: 'bici',
          gateway: gateway,
          now: DateTime.utc(2026, 12, 29, 15),
        ),
      ),
    ));
    // Las fotos se decodifican de verdad.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
  }

  final label = find.textContaining('Foto original');

  test('las fotos salen de lo que se subió, sin los recortes', () {
    final sets = BikePhotoSet.listFrom([
      {
        'id': 'a',
        'created_at': '2026-12-28T15:48:00Z',
        'files': ['cockpit', 'full', 'zoom-1', 'zoom-5']
      },
      {'id': 'sin-fecha', 'files': <String>[]},
    ]);
    expect(sets.single.id, 'a');
    expect(sets.single.shots, [BikeShot.full, BikeShot.cockpit]);
    expect(BikePhotoSet.listFrom(null), isEmpty);
  });

  testWidgets('en el computador van una al lado de la otra', (tester) async {
    await pump(tester);
    expect(find.text('Imagen'), findsOneWidget);
    expect(find.text('Foto original · lun 28'), findsOneWidget);
    expect(tester.getTopLeft(label).dx,
        greaterThan(tester.getTopLeft(find.text('Imagen')).dx + 600));
    expect(gateway.opened, ['hoy/full']);
    await captureFrame('foto-original-escritorio');
  });

  testWidgets('en el teléfono van una debajo de la otra', (tester) async {
    await pump(tester, size: const Size(384, 800), brightness: Brightness.dark);
    expect(
        tester.getTopLeft(find.text('Imagen')).dx, tester.getTopLeft(label).dx);
    expect(tester.getTopLeft(label).dy,
        greaterThan(tester.getTopLeft(find.text('Imagen')).dy));
    expect(tester.takeException(), isNull);
    await captureFrame('foto-original-telefono-oscuro');
  });

  testWidgets('se elige la del cambio, y volver no la baja de nuevo',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Cambio'));
    await tester.pump();
    await tester.pump();
    expect(gateway.opened, ['hoy/full', 'hoy/drivetrain']);
    await tester.tap(find.text('Completa'));
    await tester.pump();
    await tester.pump();
    expect(gateway.opened, ['hoy/full', 'hoy/drivetrain']);
  });

  testWidgets('si se fotografió dos veces, se elige cuál', (tester) async {
    gateway.sets = [
      ...gateway.sets,
      BikePhotoSet(
          id: 'antes',
          at: DateTime.utc(2026, 9, 14, 15),
          shots: const [BikeShot.full]),
    ];
    await pump(tester);
    await captureFrame('foto-original-dos-veces');
    await tester.tap(find.text('Manilla'));
    await tester.pump();
    await tester.tap(find.text('14 sep'));
    await tester.pump();
    expect(gateway.opened, ['hoy/full', 'hoy/cockpit', 'antes/full']);
    expect(find.text('Manilla'), findsNothing);
  });

  testWidgets('sin internet lo dice, y se reintenta ahí mismo', (tester) async {
    gateway.photoFailure = StateError('sin conexión');
    await pump(tester);
    expect(find.text('No se pudo abrir'), findsOneWidget);
    gateway.photoFailure = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No se pudo abrir'), findsNothing);
    expect(gateway.opened, ['hoy/full', 'hoy/full']);
  });

  testWidgets('sin fotos queda la imagen sola, y sin imagen la foto',
      (tester) async {
    gateway.sets = [];
    await pump(tester);
    expect(find.text('Imagen'), findsOneWidget);
    expect(label, findsNothing);
    gateway.sets = [
      BikePhotoSet(
          id: 'hoy',
          at: DateTime.utc(2026, 12, 28, 15),
          shots: const [BikeShot.full])
    ];
    await tester.pumpWidget(const SizedBox());
    await pump(tester, withImage: false);
    expect(find.text('Imagen'), findsNothing);
    expect(label, findsOneWidget);
    expect(find.text('Completa'), findsNothing);
  });
}
