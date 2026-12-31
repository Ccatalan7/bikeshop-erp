import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'real_fonts.dart';

/// Capturas del frame que dibuja un widget real, con el tema, las letras y
/// los íconos de la app, en el Mac o en la nube (2026-12-12).
/// `scripts/dev/capture_widget.sh` fija esta carpeta y `--update-goldens`.
/// Sin ella la prueba corre igual que siempre: ni letras ni archivos.
/// Así corre en GitHub, con la letra de prueba, que mide cerca del doble: una
/// pantalla se prueba de las dos maneras. El 2026-12-31 siete pruebas pasaban con
/// capturas y fallaban sin ellas, por una fila que no bajaba de renglón.
/// docs/development/AGENT_VISUAL_WORKFLOW.md.
String? get frameCaptureDir {
  final dir = Platform.environment['VINABIKE_CAPTURE_DIR']?.trim();
  return dir == null || dir.isEmpty ? null : dir;
}

/// En un `setUpAll`. Las cifras de `VbMoneyText` usan IBM Plex Mono, que
/// `google_fonts` baja de internet en la app; una prueba no sale a internet
/// y sin letra las cifras se dibujan como barras negras. Se registra en su
/// lugar una mono de la máquina con el nombre de familia que pide
/// `google_fonts` (`IBMPlexMono_<peso>`): SF Mono en el Mac, DejaVu o
/// Liberation Mono en Linux y, si no hay ninguna, Roboto.
Future<void> prepareFrameCapture() async {
  if (frameCaptureDir == null) return;
  GoogleFonts.config.allowRuntimeFetching = false;
  await loadRealFonts();
  final manrope = FontLoader('Manrope');
  for (final weight in const [
    'Regular',
    'Medium',
    'SemiBold',
    'Bold',
    'ExtraBold',
  ]) {
    manrope.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
  }
  await manrope.load();
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk';
  // Con la plataforma del Mac, del iPhone o de Windows, la tipografía de
  // Material pide la letra del sistema por nombre («.AppleSystemUIFont»,
  // «CupertinoSystemText», «Segoe UI»), que en una prueba no existe: una
  // captura cuyo tema se armó con esa plataforma salía con cajas en vez de
  // letras (2026-12-12). Se registra SF en el Mac y, si no está, Roboto.
  final system = <String>[
    '/System/Library/Fonts/SFNS.ttf',
    '$sdk/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
  ].map(File.new).where((file) => file.existsSync()).firstOrNull;
  if (system != null) {
    final systemBytes = system.readAsBytesSync();
    for (final family in const [
      '.AppleSystemUIFont',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
      'Segoe UI',
    ]) {
      await (FontLoader(family)
            ..addFont(Future.value(ByteData.view(systemBytes.buffer))))
          .load();
    }
  }
  final mono = <String>[
    '/System/Library/Fonts/SFNSMono.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
    '/usr/share/fonts/truetype/liberation2/LiberationMono-Regular.ttf',
    '$sdk/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
  ].map(File.new).where((file) => file.existsSync()).firstOrNull;
  if (mono == null) return;
  final bytes = mono.readAsBytesSync();
  // El segundo renglón del encabezado del teléfono la pide por su nombre genérico.
  await (FontLoader('monospace')
        ..addFont(Future.value(ByteData.view(bytes.buffer))))
      .load();
  for (final variant in const [
    'regular',
    '100',
    '200',
    '300',
    '500',
    '600',
    '700',
    '800',
    '900',
  ]) {
    await (FontLoader('IBMPlexMono_$variant')
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
}

/// Guarda el frame en la carpeta pedida como `<name>.png`; sin captura
/// pedida no hace nada. Por defecto toma la app entera.
Future<void> captureFrame(String name, {Finder? of}) async {
  final dir = frameCaptureDir;
  if (dir == null) return;
  await _decodeImages();
  await _withShadows(() => _write(dir, name, of));
}

/// Una prueba dibuja cada sombra como una franja negra (`debugDisableShadows`):
/// en la captura parece un borde grueso que la app no tiene (2026-12-23).
Future<void> _withShadows(Future<void> Function() capture) async {
  if (!debugDisableShadows) return capture();
  final binding = TestWidgetsFlutterBinding.instance;
  Future<void> redraw() {
    binding.renderViews.forEach(_repaint);
    return binding.pump();
  }

  debugDisableShadows = false;
  try {
    await redraw();
    await capture();
  } finally {
    debugDisableShadows = true;
  }
  await redraw();
}

void _repaint(RenderObject object) {
  object.markNeedsPaint();
  object.visitChildren(_repaint);
}

Future<void> _write(String dir, String name, Finder? of) async {
  final target = of ?? find.byType(MaterialApp).first;
  final scale =
      double.tryParse(Platform.environment['VINABIKE_CAPTURE_SCALE'] ?? '') ??
          1;
  if (scale == 1) {
    await expectLater(target, matchesGoldenFile(Uri.file('$dir/$name.png')));
    return;
  }
  // `matchesGoldenFile` siempre dibuja a 1×: agrandada para mostrarla sale borrosa.
  var drawn = target.evaluate().single.renderObject!;
  while (!drawn.isRepaintBoundary) {
    drawn = drawn.parent!;
  }
  final layer = drawn.debugLayer! as OffsetLayer;
  await TestWidgetsFlutterBinding.instance.runAsync(() async {
    final image = await layer.toImage(drawn.paintBounds, pixelRatio: scale);
    final bytes = await image.toByteData(format: ImageByteFormat.png);
    image.dispose();
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Una imagen (`Image.memory`, `Image.file`) se decodifica fuera del reloj
/// falso de la prueba: sin esperarla salía en blanco en la captura, como si
/// estuviera rota (2026-12-12, las miniaturas de los pantallazos del
/// asistente costaron una vuelta de capturas).
Future<void> _decodeImages() async {
  final binding = TestWidgetsFlutterBinding.instance;
  final elements = find.byType(Image).evaluate().toList();
  if (elements.isEmpty) return;
  for (final element in elements) {
    final image = (element.widget as Image).image;
    // Una imagen que no carga (una de red, en una prueba) se dibuja como
    // antes: la captura no falla por ella.
    await binding.runAsync(
      () => precacheImage(image, element, onError: (_, __) {}),
    );
  }
  await binding.pump();
}
