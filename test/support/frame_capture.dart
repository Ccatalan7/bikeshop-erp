import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'real_fonts.dart';

/// Capturas del frame que dibuja un widget real, con el tema, las letras y
/// los íconos de la app, en el Mac o en la nube (2026-12-12).
/// `scripts/dev/capture_widget.sh` fija esta carpeta y `--update-goldens`.
/// Sin ella la prueba corre igual que siempre: ni letras ni archivos.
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
  final mono = <String>[
    '/System/Library/Fonts/SFNSMono.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
    '/usr/share/fonts/truetype/liberation2/LiberationMono-Regular.ttf',
    '$sdk/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
  ].map(File.new).where((file) => file.existsSync()).firstOrNull;
  if (mono == null) return;
  final bytes = mono.readAsBytesSync();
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
  await expectLater(
    of ?? find.byType(MaterialApp).first,
    matchesGoldenFile(Uri.file('$dir/$name.png')),
  );
}
