import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_camera.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_wheels.dart';

/// Una cámara de mentira: una foto fija y el recorte que «ve» el teléfono. Con
/// [frame] se manda el cuadro de ese recorte, como si la persona se moviera.
class StillBikeCamera extends BikeCamera {
  StillBikeCamera(this.photo, {this.tall = 4 / 3, Rect? view})
      : view = view ?? _widest(photo, tall);

  final ui.Image photo;
  @override
  final double tall;

  /// La parte de la foto que se ve, en pixeles de la foto.
  Rect view;

  @override
  String? problem;
  @override
  bool ready = false;
  @override
  bool hasTorch = true;
  @override
  bool torch = false;
  bool closed = false;
  int shots = 0;

  /// Lo que devuelve el disparo; por omisión, un punto.
  Uint8List still = Uint8List(1);

  static Rect _widest(ui.Image photo, double tall) {
    final width = photo.width.toDouble();
    return Rect.fromCenter(
        center: Offset(width / 2, photo.height / 2),
        width: width,
        height: width * tall);
  }

  @override
  Future<void> open() async {
    if (problem == null) ready = true;
    notifyListeners();
  }

  void lose(String why) {
    ready = false;
    problem = why;
    notifyListeners();
  }

  void look(Rect next) {
    view = next;
    notifyListeners();
  }

  /// El cuadro de lo que se ve ahora. Va dentro de `runAsync`.
  Future<LumaFrame> luma({int short = 200}) async {
    final w = tall >= 1 ? short : (short / tall).round();
    final h = tall >= 1 ? (short * tall).round() : short;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFF8E8E8E), BlendMode.src);
    canvas.drawImageRect(
        photo,
        view,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..filterQuality = FilterQuality.medium);
    final image = await recorder.endRecording().toImage(w, h);
    final data = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    final luma = Uint8List(w * h);
    for (var i = 0, p = 0; i < luma.length; i++, p += 4) {
      luma[i] = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
    }
    return LumaFrame(w, h, luma);
  }

  @override
  Future<Uint8List?> glimpse() async => still;

  @override
  Widget preview() => CustomPaint(painter: _View(photo, view));

  @override
  Future<void> setTorch(bool on) async {
    torch = on;
    notifyListeners();
  }

  @override
  Future<Uint8List> shoot() async {
    shots++;
    return still;
  }

  @override
  Future<void> close() async {
    closed = true;
    onFrame = null;
  }
}

class _View extends CustomPainter {
  const _View(this.photo, this.view);
  final ui.Image photo;
  final Rect view;
  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawColor(const Color(0xFF8E8E8E), BlendMode.src)
      ..drawImageRect(photo, view, Offset.zero & size,
          Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_View old) => old.view != view || old.photo != photo;
}
