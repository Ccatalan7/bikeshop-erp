import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'bike_framing.dart';
import 'bike_wheels.dart';

/// Qué hay en el cuadro: la pieza de cerca, la pieza pero chica, u otra cosa.
enum PartView { part, far, other }

/// Pregunta qué se ve. Sin cuadro sólo avisa que viene. Nulo si no hubo respuesta.
typedef PartLook = Future<PartView?> Function(BikeShot shot, Uint8List? jpeg);

/// Le pregunta a `bike-camera-look`: contesta en cerca de un segundo.
Future<PartView?> askPartLook(BikeShot shot, Uint8List? jpeg) async {
  try {
    final answer = await Supabase.instance.client.functions
        .invoke('bike-camera-look', body: {
      'shot': shot.file,
      if (jpeg != null) 'photo': base64Encode(jpeg),
    }).timeout(const Duration(seconds: 6));
    return PartView.values.asNameMap()[(answer.data as Map)['view']];
  } on Object catch (error) {
    debugPrint('La cámara no supo qué hay en el cuadro: $error');
    return null;
  }
}

/// El cuadro que se manda a mirar: gris y chico, unos 40 KB.
Uint8List glimpseJpeg(LumaFrame frame) {
  final rgb = Uint8List(frame.luma.length * 3);
  for (var i = 0, p = 0; i < frame.luma.length; i++) {
    rgb[p++] = rgb[p++] = rgb[p++] = frame.luma[i];
  }
  return img.encodeJpg(
      img.Image.fromBytes(
          width: frame.width, height: frame.height, bytes: rgb.buffer),
      quality: 60);
}

/// Guía la foto del cambio y la de la manilla. Sale sola únicamente cuando el
/// servidor ve la pieza en el cuadro. Hasta el 2026-12-22 bastaba con quedarse
/// quieto, y salían fotos del piso (el dueño: «uno apunta cualquier cosa y si uno
/// se queda quieto después saca la foto igual»). El botón a mano no depende de esto.
class CloseUpGuide {
  CloseUpGuide(this.shot, {required this.glimpse, required this.look});

  final BikeShot shot;

  /// Lo que ve la cámara en este momento, listo para mandar.
  final Future<Uint8List?> Function() glimpse;
  final PartLook look;

  /// Entre una pregunta y otra, y cuándo repetirla si nada cambió: el teléfono
  /// puede haber enfocado mejor.
  static const _pace = Duration(milliseconds: 450);
  static const _again = Duration(seconds: 2);

  /// Lo que suele demorar una respuesta: hasta ahí avanza el círculo del botón.
  static const _wait = Duration(milliseconds: 1500);

  /// Dos escenas que se parecen más que esto son la misma.
  static const _same = .8;

  /// Un teléfono olvidado en el mesón no pregunta toda la tarde.
  static const _enough = 60;

  LumaFrame? _last, _seenIn;
  LumaFrame? _askedIn;
  PartView? _view;
  Duration _askedAt = Duration.zero;
  Duration? _steadySince;
  int _asked = 0, _flying = 0, _silent = 0;

  FramingState see(LumaFrame frame, Duration at) {
    final moved = _last == null ? 1.0 : BikeFramer.change(_last!, frame);
    _last = frame;
    if (BikeFramer.isDark(frame)) {
      _steadySince = null;
      return const FramingState(FramingHint.light);
    }
    final steady = moved <= .42;
    steady ? _steadySince ??= at : _steadySince = null;
    if (moved <= .8) _maybeAsk(frame, at);
    // Lo que se contestó habla de esta escena, o ya se movió a otra.
    if (_view != null && !_alike(_seenIn, frame)) _view = null;
    switch (_view) {
      case PartView.part:
        return FramingState(FramingHint.still,
            fits: true, hold: steady ? 1 : 0);
      case PartView.far:
        return const FramingState(FramingHint.closer);
      case PartView.other:
        return const FramingState(FramingHint.aim);
      case null:
        break;
    }
    if (_silent > 1 || _asked >= _enough) {
      return const FramingState(FramingHint.tap);
    }
    final since = _steadySince;
    if (since == null || !_alike(_askedIn, frame)) {
      return const FramingState(FramingHint.aim);
    }
    return FramingState(FramingHint.still,
        hold: math.min(
            .85, (at - since).inMicroseconds / _wait.inMicroseconds * .85));
  }

  static bool _alike(LumaFrame? a, LumaFrame b) =>
      a != null &&
      a.width == b.width &&
      a.height == b.height &&
      BikeFramer.alike(a, b) > _same;

  void _maybeAsk(LumaFrame frame, Duration at) {
    if (_asked >= _enough || _flying > 1) return;
    if (_asked > 0) {
      final waited = at - _askedAt;
      final again = _alike(_askedIn, frame);
      if (waited < _pace || (again && (_flying > 0 || waited < _again))) return;
    }
    _asked++;
    _flying++;
    _askedAt = at;
    _askedIn = frame;
    unawaited(_ask(frame));
  }

  Future<void> _ask(LumaFrame frame) async {
    PartView? view;
    try {
      final jpeg = await glimpse();
      if (jpeg != null) view = await look(shot, jpeg);
    } on Object catch (error) {
      debugPrint('No se miró el cuadro: $error');
    } finally {
      _flying--;
    }
    _silent = view == null ? _silent + 1 : 0;
    final now = _last;
    if (view != null && now != null && _alike(frame, now)) {
      _view = view;
      _seenIn = frame;
    }
  }
}
