import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import '../../../shared/utils/readable_image_bytes.dart';

typedef StudioPhoto = ({Uint8List jpeg, bool removed});

/// Bake EXIF once and create a fresh raster. No file name, location, other
/// frames or metadata travel to the analysis server or to Storage.
Uint8List prepareBikePhoto(Uint8List bytes) {
  final raw = img.decodeImage(bytes);
  if (raw == null ||
      raw.numFrames != 1 ||
      math.min(raw.width, raw.height) < 80) {
    throw const FormatException();
  }
  final upright = img.bakeOrientation(raw);
  final fitted = math.max(upright.width, upright.height) <= 1280
      ? upright
      : img.copyResize(upright,
          width: upright.width >= upright.height ? 1280 : null,
          height: upright.height > upright.width ? 1280 : null,
          interpolation: img.Interpolation.average);
  final clean = img.Image(width: fitted.width, height: fitted.height);
  img.fill(clean, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(clean, fitted);
  return img.encodeJpg(clean, quality: 92);
}

Future<Uint8List> prepareForReading(Uint8List bytes) async {
  if (bytes.length > 32 * 1024 * 1024) throw const FormatException();
  // iPhone photos picked from Files may be HEIC. Let the device decode
  // that container when supported, then re-encode just like a camera JPEG.
  if (bytes.length > 12 && String.fromCharCodes(bytes, 4, 8) == 'ftyp') {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      if (codec.frameCount != 1) throw const FormatException();
      final image = (await codec.getNextFrame()).image;
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw const FormatException();
        bytes = Uint8List.sublistView(png);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
  return compute(prepareBikePhoto, await readableImageBytes(bytes));
}

Future<StudioPhoto> frameOriginal(Uint8List source) async {
  if (!kIsWeb &&
      [TargetPlatform.macOS, TargetPlatform.iOS]
          .contains(defaultTargetPlatform)) {
    try {
      final png = await const MethodChannel('com.vinabike.erp/bike_foreground')
          .invokeMethod<Uint8List>('mask', source);
      if (png != null) return await compute(studioFrame, png);
    } on Exception {
      // Older desktop builds and systems have no Vision mask.
    }
  }
  return compute(studioFrame, source);
}

/// Local matte for a plain wall. Estimate the backdrop from the perimeter.
/// Only remove large, connected patches of that colour, including the gaps
/// between frame tubes. Never reconstruct a missing part with generated pixels.
StudioPhoto studioFrame(Uint8List bytes) {
  final source = img.decodeImage(bytes);
  if (source == null) throw const FormatException();
  final w = source.width, h = source.height;
  final edge = <List<int>>[[], [], []];
  final bright = <int>[];
  bool alpha = false;
  for (final p in source) {
    if (p.a < 128) {
      alpha = true;
      continue;
    }
    if (p.x == 0 || p.y == 0 || p.x == w - 1 || p.y == h - 1) {
      edge[0].add(p.r.toInt());
      edge[1].add(p.g.toInt());
      edge[2].add(p.b.toInt());
    }
    if (p.x % 6 == 0 && p.y % 6 == 0) bright.add(p.luminance.toInt());
  }
  if (bright.isEmpty) throw const FormatException();
  final bg = edge.map((list) {
    list.sort();
    return list.isEmpty ? 255 : list[list.length ~/ 2];
  }).toList();
  int distance(img.Pixel p) => math.max((p.r.toInt() - bg[0]).abs(),
      math.max((p.g.toInt() - bg[1]).abs(), (p.b.toInt() - bg[2]).abs()));
  var matched = 0;
  final mask = Uint8List(w * h);
  if (!alpha) {
    for (final p in source) {
      if (distance(p) > 33) continue;
      mask[p.y * w + p.x] = 1;
      if (p.x == 0 || p.y == 0 || p.x == w - 1 || p.y == h - 1) matched++;
    }
  }
  var remove = alpha || matched >= .72 * (2 * w + 2 * h - 4);
  if (remove && !alpha) {
    final queue = Int32List(w * h);
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] != 1) continue;
      var end = 1;
      queue[0] = i;
      mask[i] = 2;
      for (var start = 0; start < end; start++) {
        final k = queue[start];
        void add(int pos) {
          if (mask[pos] == 1) {
            mask[pos] = 2;
            queue[end++] = pos;
          }
        }

        if (k >= w) add(k - w);
        if (k < w * (h - 1)) add(k + w);
        if (k % w != 0) add(k - 1);
        if (k % w < w - 1) add(k + 1);
      }
      if (end < math.max(24, w * h ~/ 2500)) {
        for (var j = 0; j < end; j++) {
          mask[queue[j]] = 0;
        }
      }
    }
  }
  var x0 = w, y0 = h, x1 = -1, y1 = -1, ink = 0;
  for (final p in source) {
    if (p.a < 128 || mask[p.y * w + p.x] != 0) continue;
    x0 = math.min(x0, p.x);
    y0 = math.min(y0, p.y);
    x1 = math.max(x1, p.x);
    y1 = math.max(y1, p.y);
    ink++;
  }
  if (!alpha &&
      (ink < w * h * .025 ||
          ink > w * h * .68 ||
          x1 - x0 < w * .32 ||
          y1 - y0 < h * .2)) {
    remove = false;
  }
  if (!remove) {
    x0 = 0;
    y0 = 0;
    x1 = w - 1;
    y1 = h - 1;
  }
  if (x1 <= x0 || y1 <= y0) throw const FormatException();
  bright.sort();
  final gain = (239 / math.max(1, bright[(bright.length * .98).floor()]))
      .clamp(.97, 1.09);
  final avg = (bg[0] + bg[1] + bg[2]) / 3;
  final balance = bg
      .map((c) =>
          remove && !alpha && avg > 115 && bg.every((v) => (avg - v).abs() < 22)
              ? (avg / c).clamp(.96, 1.04)
              : 1.0)
      .toList();
  int tone(num c, int channel) =>
      ((c * gain * balance[channel] - 128) * 1.025 + 128).round().clamp(0, 255);
  final canvas = img.Image(width: x1 - x0 + 1, height: y1 - y0 + 1);
  img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
  for (final p in canvas) {
    final q = source.getPixel(x0 + p.x, y0 + p.y);
    if (remove && mask[q.y * w + q.x] != 0) continue;
    final a = q.a / 255;
    int composite(num c, int j) => (tone(c, j) * a + 255 * (1 - a)).round();
    p
      ..r = composite(q.r, 0)
      ..g = composite(q.g, 1)
      ..b = composite(q.b, 2);
  }
  final scale = math.min(1130 / canvas.width, 735 / canvas.height);
  final result = img.Image(width: 1200, height: 800);
  img.fill(result, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(
      result,
      img.copyResize(canvas,
          width: (canvas.width * scale).round(),
          height: (canvas.height * scale).round(),
          interpolation: img.Interpolation.linear),
      center: true);
  return (jpeg: img.encodeJpg(result, quality: 90), removed: remove);
}
