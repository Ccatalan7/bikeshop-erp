import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart'
    show MediaSettings;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'bike_close_up.dart';
import 'bike_wheels.dart';

/// De dónde salen los cuadros y la foto. La pantalla no sabe si es la cámara del
/// teléfono o una foto que se mueve, que es como se prueba en el computador.
abstract class BikeCamera extends ChangeNotifier {
  /// Ya hay imagen en pantalla.
  bool get ready;

  /// Por qué no hay cámara, para mostrarlo; nulo si todo va bien.
  String? get problem => null;

  /// Alto dividido por ancho de lo que se ve, con el teléfono como está.
  double get tall;

  bool get hasTorch => false;
  bool get torch => false;
  Future<void> setTorch(bool on) async {}

  /// Cada cuadro, en grises, derecho y chico.
  void Function(LumaFrame frame, Duration at)? onFrame;

  /// Lo que se ve ahora, con más detalle, para que lo mire el servidor. Nulo si
  /// todavía no hay cuadro.
  Future<Uint8List?> glimpse();

  Widget preview();
  Future<void> open();
  Future<Uint8List> shoot();
  Future<void> close();
}

/// La foto sale en la mejor calidad del teléfono y el video que se analiza va en
/// 640 x 480: sin un tamaño pedido, CameraX elige lo que conviene a cada uso. Con
/// cualquiera de los tamaños del complemento, los dos salían iguales: o la foto
/// quedaba chica y no se leían las letras, o se copiaban 12 MB por cuadro.
class _OwnSizes extends CameraController {
  _OwnSizes(CameraDescription description)
      : super(description, ResolutionPreset.veryHigh,
            enableAudio: false, imageFormatGroup: ImageFormatGroup.yuv420);

  @override
  MediaSettings get mediaSettings =>
      defaultTargetPlatform == TargetPlatform.android
          ? const MediaSettings()
          : super.mediaSettings;
}

class DeviceBikeCamera extends BikeCamera with WidgetsBindingObserver {
  static bool get supported =>
      !kIsWeb &&
      const [TargetPlatform.android, TargetPlatform.iOS]
          .contains(defaultTargetPlatform);

  CameraController? _controller;
  String? _problem;
  bool _torch = false, _closed = false, _opening = false;
  final _clock = Stopwatch()..start();
  _SensorFrame? _seen;

  /// Unos diez cuadros por segundo: más no guía mejor y calienta el teléfono.
  static const _pace = Duration(milliseconds: 95);
  Duration _lastFrame = Duration.zero;

  @override
  bool get ready => _controller?.value.isInitialized ?? false;
  @override
  String? get problem => _problem;
  @override
  bool get hasTorch => ready;
  @override
  bool get torch => _torch;

  bool get _sideways => const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight
      ].contains(_controller?.value.deviceOrientation);

  @override
  double get tall {
    final ratio = _controller?.value.aspectRatio ?? 4 / 3;
    return _sideways ? 1 / ratio : ratio;
  }

  @override
  Widget preview() => CameraPreview(_controller!);

  @override
  Future<void> open() async {
    if (_controller != null || _opening || _closed) return;
    _opening = true;
    WidgetsBinding.instance
      ..removeObserver(this)
      ..addObserver(this);
    try {
      final cameras = await availableCameras();
      final back = cameras
          .where((c) => c.lensDirection == CameraLensDirection.back)
          .toList();
      if (back.isEmpty) {
        _problem = 'Este equipo no tiene cámara trasera';
        return;
      }
      final controller = _OwnSizes(back.first);
      await controller.initialize();
      if (_closed) return await controller.dispose();
      _controller = controller;
      _problem = null;
      controller.addListener(notifyListeners);
      await controller.startImageStream(_frame);
      try {
        await controller.setFlashMode(FlashMode.off);
      } on CameraException {
        // Sin linterna se fotografía igual.
      }
    } on CameraException catch (error) {
      _problem = switch (error.code) {
        'CameraAccessDenied' ||
        'CameraAccessDeniedWithoutPrompt' ||
        'CameraAccessRestricted' =>
          'Falta el permiso de la cámara',
        _ => 'No se pudo abrir la cámara',
      };
    } finally {
      _opening = false;
      if (!_closed) notifyListeners();
    }
  }

  void _frame(CameraImage image) {
    final listener = onFrame;
    final at = _clock.elapsed;
    if (listener == null || at - _lastFrame < _pace) return;
    _lastFrame = at;
    final controller = _controller;
    if (controller == null) return;
    final plane = image.planes.first;
    final seen = _seen = (
      plane.bytes,
      image.width,
      image.height,
      plane.bytesPerRow,
      _turns(controller)
    );
    listener(uprightLuma(seen.$1, seen.$2, seen.$3, seen.$4, seen.$5), at);
  }

  @override
  Future<Uint8List?> glimpse() async {
    final seen = _seen;
    return seen == null ? null : compute(_glimpseOf, seen);
  }

  /// Cuartos de vuelta a la derecha que hay que darle al sensor para que la
  /// imagen quede como la ve la persona.
  int _turns(CameraController controller) {
    final device = switch (controller.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    if (defaultTargetPlatform == TargetPlatform.iOS) return 0;
    return ((controller.description.sensorOrientation - device + 360) % 360) ~/
        90;
  }

  @override
  Future<void> setTorch(bool on) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.setFlashMode(on ? FlashMode.torch : FlashMode.off);
      _torch = on;
      notifyListeners();
    } on CameraException {
      _torch = false;
    }
  }

  @override
  Future<Uint8List> shoot() async {
    final controller = _controller;
    if (controller == null) throw StateError('Sin cámara');
    final file = await controller.takePicture();
    return file.readAsBytes();
  }

  /// Al contestar una llamada o cambiar de app, Android le quita la cámara a la
  /// pantalla: se suelta y se vuelve a abrir al regresar.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_release());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(open());
    }
  }

  Future<void> _release() async {
    final controller = _controller;
    _controller = null;
    _torch = false;
    if (controller == null) return;
    controller.removeListener(notifyListeners);
    if (!_closed) notifyListeners();
    await controller.dispose();
  }

  @override
  Future<void> close() async {
    _closed = true;
    onFrame = null;
    WidgetsBinding.instance.removeObserver(this);
    await _release();
  }
}

/// El plano de grises tal como lo entrega el sensor: bytes, ancho, alto, largo de
/// cada línea y cuartos de vuelta.
typedef _SensorFrame = (Uint8List, int, int, int, int);

Uint8List _glimpseOf(_SensorFrame seen) => glimpseJpeg(
    uprightLuma(seen.$1, seen.$2, seen.$3, seen.$4, seen.$5, short: 480));

/// El plano de grises del sensor, girado y achicado a [short] por el lado corto.
/// Cada pixel es el promedio de cuatro muestras: el grano no parece un borde.
LumaFrame uprightLuma(
    Uint8List plane, int width, int height, int stride, int turns,
    {int short = 200}) {
  final sideways = turns.isOdd;
  final w = sideways ? height : width, h = sideways ? width : height;
  final step = math.max(1.0, math.min(w, h) / short);
  final outW = (w / step).floor(), outH = (h / step).floor();
  final out = Uint8List(outW * outH);
  final near = step / 4, far = step * 3 / 4;
  int at(double x, double y) {
    final ux = x.toInt(), uy = y.toInt();
    final (sx, sy) = switch (turns % 4) {
      0 => (ux, uy),
      1 => (uy, height - 1 - ux),
      2 => (width - 1 - ux, height - 1 - uy),
      _ => (width - 1 - uy, ux),
    };
    return plane[sy.clamp(0, height - 1) * stride + sx.clamp(0, width - 1)];
  }

  for (var y = 0; y < outH; y++) {
    for (var x = 0; x < outW; x++) {
      final fx = x * step, fy = y * step;
      out[y * outW + x] = (at(fx + near, fy + near) +
              at(fx + far, fy + near) +
              at(fx + near, fy + far) +
              at(fx + far, fy + far)) ~/
          4;
    }
  }
  return LumaFrame(outW, outH, out);
}
