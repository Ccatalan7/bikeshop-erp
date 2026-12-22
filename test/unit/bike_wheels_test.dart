import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_wheels.dart';

/// Diez fotos de taller inventadas por GPT, sin personas ni datos, y el cuarto
/// del Android simulado, donde la cámara creyó ver una bici (2026-12-21).
img.Image scene(String name) => img
    .decodeJpg(File('test/fixtures/bike_camera/$name.jpg').readAsBytesSync())!;

LumaFrame luma(img.Image photo, {int short = 200}) {
  final k = short / math.min(photo.width, photo.height);
  final s = img.copyResize(photo,
      width: (photo.width * k).round(),
      height: (photo.height * k).round(),
      interpolation: img.Interpolation.average);
  final out = Uint8List(s.width * s.height);
  for (final p in s) {
    out[p.y * s.width + p.x] = p.r.toInt();
  }
  return LumaFrame(s.width, s.height, out);
}

WheelPair? look(LumaFrame f) => WheelFinder(f.width, f.height).find(f);

/// Lo que ve el teléfono: un pedazo de la foto con otro tamaño y otra luz.
img.Image view(img.Image photo, double x, double y, double width, double tall,
    {double light = 1}) {
  final w = (photo.width * width).round(), h = (w * tall).round();
  final out = img.Image(width: w, height: h);
  img.fill(out, color: img.ColorRgb8(120, 120, 120));
  img.compositeImage(out, photo,
      dstX: (w / 2 - photo.width * x).round(),
      dstY: (h / 2 - photo.height * y).round());
  if (light != 1) {
    for (final p in out) {
      final v = (p.r * light).clamp(0, 255).round();
      p
        ..r = v
        ..g = v
        ..b = v;
    }
  }
  return out;
}

void main() {
  /// Dónde van las ruedas, medido a mano sobre cada foto, en fracciones del ancho.
  const wheels = {
    'mtb-oxford': (.207, .46, .81, .46),
    'nino': (.224, .457, .777, .47),
    'ruta': (.217, .443, .792, .47),
    'paseo': (.216, .465, .802, .48),
    'negra': (.226, .445, .792, .457),
    'vertical': (.213, .967, .807, .967),
  };

  for (final MapEntry(key: name, value: at) in wheels.entries) {
    test('encuentra las dos ruedas de «$name»', () {
      final pair = look(luma(scene(name)))!;
      expect(pair.sure, isTrue);
      expect(pair.left.x, closeTo(at.$1, .025));
      expect(pair.left.y, closeTo(at.$2, .025));
      expect(pair.right.x, closeTo(at.$3, .025));
      expect(pair.right.y, closeTo(at.$4, .025));
      // Entre centros, una bici mide de 2,6 a 4 radios.
      expect(pair.span / pair.radius, inInclusiveRange(2.6, 4.1));
    });
  }

  for (final name in const ['cortada', 'de-frente', 'meson', 'cuarto']) {
    test('«$name» no es una bici de lado', () {
      expect(look(luma(scene(name)))?.sure ?? false, isFalse);
    });
  }

  test('dos ruedas sueltas en el muro no alcanzan para una foto', () {
    final photo = luma(scene('muro'));
    final pair = look(photo);
    if (pair == null || !pair.sure) return;
    expect(BikeFramer.fit(pair, photo.height / photo.width), isNotNull);
  });

  test('con menos luz y de otro tamaño sigue siendo la misma bici', () {
    for (final name in const ['mtb-oxford', 'nino', 'paseo', 'vertical']) {
      final photo = scene(name);
      final tall = photo.height / photo.width;
      for (final (size, light) in const [(1.0, .55), (1.25, 1.0), (1.5, .8)]) {
        final pair = look(luma(view(photo, .5, .5, size, tall, light: light)));
        expect(pair, isNotNull, reason: '$name a $size con luz $light');
        expect(pair!.sure, isTrue, reason: '$name a $size con luz $light');
        expect(pair.left.x, closeTo(.5 + (wheels[name]!.$1 - .5) / size, .04),
            reason: '$name a $size con luz $light');
      }
    }
  });

  group('la cámara', () {
    FramingState run(BikeFramer framer, img.Image photo, int frames,
        {int from = 0}) {
      final frame = luma(photo);
      late FramingState state;
      for (var i = 0; i < frames; i++) {
        state = framer.look(frame, Duration(milliseconds: (from + i) * 100));
      }
      return state;
    }

    test('dispara sola con la bici entera y quieta, y no antes', () {
      final framer = BikeFramer(BikeShot.full);
      final photo = view(scene('mtb-oxford'), .505, .55, 1.06, 4 / 3);
      final early = run(framer, photo, 4);
      expect(early.fits, isTrue);
      expect(early.shoot, isFalse);
      final late = run(framer, photo, 10, from: 4);
      expect(late.shoot, isTrue);
    });

    test('dice hacia dónde moverse, una cosa a la vez', () {
      final photo = scene('mtb-oxford');
      FramingHint hint(double x, double y, double size) =>
          run(BikeFramer(BikeShot.full), view(photo, x, y, size, 4 / 3), 8)
              .hint;
      expect(hint(.505, .55, 1.6), FramingHint.closer);
      expect(hint(.44, .55, 1.0), FramingHint.right);
      expect(hint(.58, .55, 1.0), FramingHint.left);
      for (final name in const ['de-frente', 'cuarto', 'meson']) {
        expect(run(BikeFramer(BikeShot.full), scene(name), 8).hint,
            FramingHint.aim,
            reason: name);
      }
    });

    test('sin una bici de lado no dispara nunca', () {
      for (final name in const [
        'cortada',
        'de-frente',
        'meson',
        'muro',
        'cuarto'
      ]) {
        final state = run(BikeFramer(BikeShot.full), scene(name), 40);
        expect(state.shoot, isFalse, reason: name);
      }
    });

    test('un acercamiento espera a que la persona se acerque', () {
      final photo = scene('mtb-oxford');
      final before = view(photo, .505, .55, 1.06, 4 / 3);
      final framer = BikeFramer(BikeShot.drivetrain, previous: luma(before));
      final same = run(framer, before, 30);
      expect(same.hint, FramingHint.closer);
      expect(same.shoot, isFalse);
      final near = run(framer, view(photo, .21, .72, .3, 4 / 3), 25, from: 30);
      expect(near.shoot, isTrue);
    });

    test('a oscuras pide luz en vez de sacar una foto negra', () {
      final dark = view(scene('mtb-oxford'), .505, .55, 1.06, 4 / 3, light: .1);
      expect(run(BikeFramer(BikeShot.full), dark, 20).shoot, isFalse);
      expect(run(BikeFramer(BikeShot.full), dark, 20).hint, FramingHint.light);
    });
  });
}
