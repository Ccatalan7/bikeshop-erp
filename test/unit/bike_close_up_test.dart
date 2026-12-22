import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/bikeshop/services/bike_close_up.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_wheels.dart';

/// Un pedazo de una foto del taller, como cuadro de la cámara.
LumaFrame _scene(String name, {double x = 0, double y = 0, double part = 1}) {
  final photo = img.decodeJpg(
      File('test/fixtures/bike_camera/$name.jpg').readAsBytesSync())!;
  final width = (photo.width * part).round();
  final cut = img.copyResize(
      img.copyCrop(photo,
          x: (photo.width * x).round(),
          y: (photo.height * y).round(),
          width: width,
          height: (width * .7).round()),
      width: 280,
      height: 200);
  return LumaFrame(280, 200,
      Uint8List.fromList([for (final pixel in cut) pixel.luminance.toInt()]));
}

void main() {
  final near = _scene('mtb-oxford', x: .05, y: .3, part: .35);
  final floor = _scene('muro');
  var now = Duration.zero;
  late List<Completer<PartView?>> asked;
  late CloseUpGuide guide;

  setUp(() {
    now = Duration.zero;
    asked = [];
    guide = CloseUpGuide(BikeShot.drivetrain,
        glimpse: () async => Uint8List(1),
        look: (shot, jpeg) {
          expect(shot, BikeShot.drivetrain);
          asked.add(Completer());
          return asked.last.future;
        });
  });

  /// Apunta a [frame] por [tenths] décimas de segundo.
  Future<FramingState> hold(LumaFrame frame, int tenths) async {
    late FramingState state;
    for (var i = 0; i < tenths; i++) {
      now += const Duration(milliseconds: 100);
      state = guide.see(frame, now);
      await pumpEventQueue();
    }
    return state;
  }

  Future<void> answer(PartView? view) async {
    asked.last.complete(view);
    await pumpEventQueue();
  }

  test('con la pieza a la vista dispara, y no antes de saberlo', () async {
    final waiting = await hold(near, 12);
    expect(waiting.hint, FramingHint.still);
    expect(waiting.hold, inInclusiveRange(.3, .85));
    expect(waiting.fits, isFalse, reason: 'todavía no se sabe qué es');
    expect(asked, hasLength(1), reason: 'una pregunta por escena');
    await answer(PartView.part);
    final seen = await hold(near, 1);
    expect(seen.fits, isTrue);
    expect(seen.shoot, isTrue);
  });

  test('quieto frente a otra cosa no dispara nunca', () async {
    var shot = false;
    for (var i = 0; i < 30; i++) {
      for (final look in asked) {
        if (!look.isCompleted) look.complete(PartView.other);
      }
      shot = shot || (await hold(floor, 10)).shoot;
    }
    expect(shot, isFalse);
    expect((await hold(floor, 1)).hint, FramingHint.aim);
    expect(asked.length, lessThan(18),
        reason: 'la misma escena se pregunta de a ratos, no en cada cuadro');
  });

  test('de lejos pide acercarse', () async {
    await hold(near, 2);
    await answer(PartView.far);
    final state = await hold(near, 1);
    expect(state.hint, FramingHint.closer);
    expect(state.shoot, isFalse);
  });

  test('una respuesta sobre lo que ya no se ve no dispara', () async {
    await hold(near, 2);
    await hold(floor, 3);
    asked.first.complete(PartView.part);
    await pumpEventQueue();
    expect((await hold(floor, 1)).shoot, isFalse);
    // Y lo que se vio no vale para lo que se apunta después.
    final other = CloseUpGuide(BikeShot.cockpit,
        glimpse: () async => Uint8List(1),
        look: (_, __) async => PartView.part);
    late FramingState state;
    for (var i = 0; i < 3; i++) {
      now += const Duration(milliseconds: 100);
      state = other.see(near, now);
      await pumpEventQueue();
    }
    expect(state.shoot, isTrue);
    expect(other.see(floor, now).shoot, isFalse);
  });

  test('sin respuesta queda el botón, y se sigue preguntando', () async {
    for (var i = 0; i < 2; i++) {
      await hold(near, 25);
      await answer(null);
    }
    expect((await hold(near, 1)).hint, FramingHint.tap);
    await hold(near, 25);
    await answer(PartView.part);
    expect((await hold(near, 1)).shoot, isTrue, reason: 'volvió internet');
  });

  test('un teléfono olvidado en el mesón deja de preguntar', () async {
    for (var i = 0; i < 200; i++) {
      for (final look in asked) {
        if (!look.isCompleted) look.complete(PartView.other);
      }
      await hold(i.isEven ? near : floor, 10);
    }
    expect(asked, hasLength(60));
    expect((await hold(near, 1)).hint, FramingHint.tap);
  });

  test('a oscuras pide luz y no pregunta', () async {
    final dark =
        LumaFrame(280, 200, Uint8List(280 * 200)..fillRange(0, 900, 60));
    expect((await hold(dark, 5)).hint, FramingHint.light);
    expect(asked, isEmpty);
  });

  test('lo que se manda es un JPEG gris y chico', () {
    final jpeg = glimpseJpeg(near);
    final back = img.decodeJpg(jpeg)!;
    expect((back.width, back.height), (280, 200));
    final pixel = back.getPixel(140, 100);
    expect((pixel.r - pixel.b).abs(), lessThan(6), reason: 'sin color');
    expect(pixel.r, closeTo(near.luma[100 * 280 + 140], 24));
  });
}
