import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_guided_camera_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_close_up.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing_eye.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_wheels.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/still_bike_camera.dart';

/// La cámara guiada con una foto que se mueve: lo que se apunta es real, el
/// teléfono no.
class _Bench {
  _Bench(this.tester, this.camera, this.eye);
  final WidgetTester tester;
  final StillBikeCamera camera;
  final InlineFramingEye eye;
  Duration _now = Duration.zero;
  BikeCapture? answer;
  bool closed = false;

  /// Lo que contesta el servidor sobre el cuadro.
  PartView? sees = PartView.other;
  final asked = <BikeShot>[];

  static Future<_Bench> open(
    WidgetTester tester, {
    Size size = const Size(384, 824),
    List<WheelPair?> wheels = const [_bike],
    String? problem,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final bytes =
        File('test/fixtures/bike_camera/vertical.jpg').readAsBytesSync();
    final photo = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    }))!;
    final camera =
        StillBikeCamera(photo, tall: size.height > size.width ? 4 / 3 : 3 / 4)
          ..still = bytes
          ..problem = problem;
    final bench = _Bench(tester, camera, InlineFramingEye());
    var asked = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: Brightness.light),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            bench.answer = await Navigator.of(context).push(
                MaterialPageRoute<BikeCapture>(
                    builder: (_) => BikeGuidedCameraPage(
                        camera: camera,
                        eye: bench.eye,
                        look: (shot, jpeg) async {
                          if (jpeg == null) return null;
                          bench.asked.add(shot);
                          return bench.sees;
                        },
                        wheelsIn: (Uint8List _) async =>
                            wheels[asked++ % wheels.length])));
            bench.closed = true;
          },
          child: const Text('Abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    return bench;
  }

  static const _bike =
      WheelPair((x: .22, y: .8, r: .18), (x: .8, y: .8, r: .18), 4);

  /// Apunta a un pedazo de la foto durante [frames] décimas de segundo.
  Future<void> aim(double x, double y, double width, int frames) async {
    final w = camera.photo.width.toDouble(), h = camera.photo.height.toDouble();
    camera.look(Rect.fromCenter(
        center: Offset(x * w, y * h),
        width: width * w,
        height: width * w * camera.tall));
    final frame = (await tester.runAsync(camera.luma))!;
    for (var i = 0; i < frames; i++) {
      _now += const Duration(milliseconds: 100);
      camera.onFrame?.call(frame, _now);
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> whole(int frames) => aim(.5, .555, 1, frames);
}

void main() {
  setUpAll(prepareFrameCapture);

  testWidgets('apunta, dispara sola y sigue con el cambio; una foto alcanza',
      (tester) async {
    final bench = await _Bench.open(tester);
    await bench.aim(.35, .3, .62, 5);
    expect(find.text('Apunta a la bici'), findsOneWidget);
    expect(find.byKey(const ValueKey('bike-camera-done')), findsNothing);
    expect(bench.camera.shots, 0);
    await captureFrame('camara-busca');

    await bench.whole(4);
    expect(find.text('Quieto'), findsOneWidget);
    await captureFrame('camara-calza');
    await bench.whole(8);
    expect(bench.camera.shots, 1);
    // Pasa al acercamiento: quedarse quieto frente a otra cosa no lo dispara.
    await bench.whole(25);
    expect(bench.camera.shots, 1);
    expect(find.text('Apunta al cambio trasero'), findsOneWidget);
    await captureFrame('camara-sigue');
    bench.sees = PartView.far;
    await bench.whole(25);
    expect(bench.camera.shots, 1);
    expect(find.text('Acércate'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bike-camera-done')));
    await tester.pumpAndSettle();
    expect(bench.answer!.photos.keys, [BikeShot.full]);
    expect(bench.camera.closed, isTrue);
  });

  testWidgets('con las tres fotos termina sola', (tester) async {
    final bench = await _Bench.open(tester);
    await bench.whole(12);
    bench.sees = PartView.part;
    await bench.aim(.22, .66, .32, 6);
    expect(bench.camera.shots, 2);
    expect(find.text('Apunta a la manilla derecha'), findsOneWidget);
    await captureFrame('camara-manilla');
    bench.sees = PartView.other;
    await bench.aim(.22, .66, .32, 30);
    expect(bench.camera.shots, 2, reason: 'sigue apuntando al cambio');
    bench.sees = PartView.part;
    await bench.aim(.8, .52, .3, 6);
    await tester.pumpAndSettle();
    expect(bench.camera.shots, 3);
    expect(bench.asked.first, BikeShot.drivetrain);
    expect(bench.asked.last, BikeShot.cockpit);
    expect(bench.answer!.photos.keys, BikeShot.values);
  });

  testWidgets('sin internet queda el botón, y no dispara sola', (tester) async {
    final bench = await _Bench.open(tester);
    await bench.whole(12);
    bench.sees = null;
    await bench.aim(.22, .66, .32, 30);
    expect(bench.camera.shots, 1);
    expect(find.text('Toca el botón'), findsOneWidget);
    await captureFrame('camara-sin-respuesta');
    await tester.tap(find.byKey(const ValueKey('bike-camera-shutter')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(bench.camera.shots, 2);
    expect(find.text('Apunta a la manilla derecha'), findsOneWidget);
  });

  testWidgets('el botón saca la foto aunque la guía no reconozca nada',
      (tester) async {
    final bench = await _Bench.open(tester);
    await bench.aim(.35, .3, .62, 3);
    await tester.tap(find.byKey(const ValueKey('bike-camera-shutter')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(bench.camera.shots, 1);
    expect(find.byKey(const ValueKey('bike-camera-done')), findsOneWidget);
  });

  testWidgets(
      'una foto sola sin la bici entera se bota una vez, y no para siempre',
      (tester) async {
    final bench = await _Bench.open(tester, wheels: [null]);
    await bench.whole(12);
    expect(bench.camera.shots, 1);
    expect(find.byKey(const ValueKey('bike-camera-done')), findsNothing);
    await bench.whole(12);
    expect(bench.camera.shots, 2);
    expect(find.byKey(const ValueKey('bike-camera-done')), findsOneWidget);
  });

  testWidgets('cerrar no deja fotos y suelta la cámara', (tester) async {
    final bench = await _Bench.open(tester);
    await bench.whole(12);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(bench.closed, isTrue);
    expect(bench.answer, isNull);
    expect(bench.camera.closed, isTrue);
  });

  testWidgets('sin permiso lo dice y lleva a los ajustes', (tester) async {
    await _Bench.open(tester, problem: 'Falta el permiso de la cámara');
    expect(find.text('Falta el permiso de la cámara'), findsOneWidget);
    expect(find.text('Abrir ajustes'), findsOneWidget);
    expect(find.byTooltip('Cerrar'), findsOneWidget);
  });

  for (final size in const [
    Size(824, 384),
    Size(914, 350),
    Size(1180, 820),
    Size(320, 568)
  ]) {
    testWidgets('cabe en ${size.width.round()} x ${size.height.round()}',
        (tester) async {
      final bench = await _Bench.open(tester, size: size);
      await bench.whole(3);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('bike-camera-shutter')).hitTestable(),
          findsOneWidget);
      await captureFrame('camara-${size.width.round()}');
      // Con la primera foto aparece «Listo», entero y en una línea.
      await tester.tap(find.byKey(const ValueKey('bike-camera-shutter')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      final done = find.descendant(
          of: find.byKey(const ValueKey('bike-camera-done')),
          matching: find.text('Listo'));
      expect(tester.getSize(done).height, lessThan(30));
      await captureFrame('camara-listo-${size.width.round()}');
    });
  }
}
