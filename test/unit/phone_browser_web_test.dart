@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/messaging/services/voice_note_player.dart';
import 'package:vinabike_erp/shared/services/program_part.dart';
import 'package:vinabike_erp/shared/utils/file_share.dart';
import 'package:vinabike_erp/shared/utils/jpeg_bytes_web.dart';
import 'package:vinabike_erp/shared/widgets/program_part_view.dart';
import 'package:web/web.dart' as web;

/// Lo que en el navegador de un iPhone sale sólo del toque: sonar y compartir.
/// Chrome no lo exige igual, así que aquí se le pone la regla de Safari.
void main() {
  // Un plazo fijo lo dejaba encima 4 segundos, con la pantalla ya dibujada
  // debajo, cada vez que se abría el ERP (2026-12-30).
  testWidgets('el logo de carga se va cuando hay una pantalla que mostrar',
      (tester) async {
    final splash = web.document.createElement('div') as web.HTMLElement
      ..id = 'app-shell';
    web.document.body!.append(splash);
    addTearDown(() => splash.remove());
    final arrives = Completer<void>();
    final part = ProgramPart('x', () => arrives.future);

    await tester.pumpWidget(
      MaterialApp(
        home: ProgramPartView(part: part, builder: (_) => const Text('hola')),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(splash.classList.contains('hidden'), isFalse);

    arrives.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('hola'), findsOneWidget);
    expect(splash.classList.contains('hidden'), isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    expect(splash.style.display, 'none');
  });

  group('una nota de voz', () {
    late JSFunction original;
    late bool touching;
    final media = (globalContext['HTMLMediaElement'] as JSObject)['prototype']
        as JSObject;

    setUp(() {
      touching = false;
      original = media['play'] as JSFunction;
      // Safari: suena lo que parte en un toque, y desde ahí ese mismo `<audio>`
      // puede seguir solo.
      media['play'] = ((JSObject self) {
        if (touching) self['tocado'] = true.toJS;
        if (self['tocado'] == null) {
          return Future<JSAny?>.error(StateError('NotAllowedError')).toJS;
        }
        return Future<JSAny?>.value().toJS;
      }).toJSCaptureThis;
    });
    tearDown(() => media['play'] = original);

    test('suena aunque bajarla tome más que el toque', () async {
      final player = VoiceNotePlayer();
      addTearDown(player.dispose);
      touching = true;
      player.allow();
      touching = false;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await player.setSource(bytes: _wav(), mimeType: 'audio/wav');
      await player.resume();
    });

    test('sin el toque Safari la rechaza, y el próximo toque parte', () async {
      final player = VoiceNotePlayer();
      addTearDown(player.dispose);
      await player.setSource(bytes: _wav(), mimeType: 'audio/wav');
      await expectLater(player.resume(), throwsA(anything));
      touching = true;
      await player.resume();
    });
  });

  test('una nota dice cuánto dura', () async {
    final player = VoiceNotePlayer();
    addTearDown(player.dispose);
    final length = player.onDuration.first;
    await player.setSource(bytes: _wav(seconds: 2), mimeType: 'audio/wav');
    expect(await length.timeout(const Duration(seconds: 5)),
        const Duration(seconds: 2));
  });

  test('el JPEG de una foto lo hace el navegador, derecho y con sus colores',
      () async {
    const width = 64, height = 48;
    // Roja a la izquierda, azul a la derecha.
    final rgba = Uint8List.fromList([
      for (var i = 0; i < width * height; i++)
        ...i % width < width ~/ 2 ? [255, 0, 0, 255] : [0, 0, 255, 255],
    ]);
    final jpeg = await browserJpeg(rgba, width, height, 88);
    expect(jpeg, isNotNull);
    final photo = img.decodeJpg(jpeg!)!;
    expect((photo.width, photo.height), (width, height));
    final (left, right) = (photo.getPixel(8, 24), photo.getPixel(56, 24));
    expect(left.r, greaterThan(200));
    expect(left.b, lessThan(60));
    expect(right.b, greaterThan(200));
    expect(right.r, lessThan(60));
  });

  group('compartir', () {
    final navigator = web.window.navigator as JSObject;
    final sent = <String>[];
    late String? refuses;

    void put(String name, JSAny? value) =>
        (globalContext['Object'] as JSObject).callMethod(
            'defineProperty'.toJS,
            navigator,
            name.toJS,
            {'value': value, 'configurable': true}.jsify());

    setUp(() {
      sent.clear();
      refuses = null;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      debugCanShareFilesOverride = true;
      put('canShare', ((JSAny? _) => true).toJS);
      put(
          'share',
          ((web.ShareData data) {
            sent.addAll([for (final file in data.files.toDart) file.name]);
            final name = refuses;
            final promise = globalContext['Promise'] as JSObject;
            // Lo rechaza el navegador, con su propio error.
            return name == null
                ? promise.callMethod<JSPromise>('resolve'.toJS)
                : promise.callMethod<JSPromise>(
                    'reject'.toJS, web.DOMException('', name));
          }).toJS);
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      debugCanShareFilesOverride = null;
    });

    Future<FileShareOutcome> share() => shareFiles(files: [
          ShareableFile(
              bytes: Uint8List.fromList([1, 2, 3]), fileName: 'factura.pdf'),
        ]);

    test('abre el menú del teléfono con el archivo', () async {
      expect(await share(), FileShareOutcome.shared);
      expect(sent, ['factura.pdf']);
    });

    test('cerrarlo no es una falla', () async {
      refuses = 'AbortError';
      expect(await share(), FileShareOutcome.dismissed);
    });

    test('si el toque ya no vale, el archivo se descarga', () async {
      refuses = 'NotAllowedError';
      final saved = Completer<String>();
      void look(web.Event event) {
        final target = event.target;
        if (target != null && target.isA<web.HTMLAnchorElement>()) {
          event.preventDefault();
          saved.complete((target as web.HTMLAnchorElement).download);
        }
      }

      final listener = look.toJS;
      web.document.addEventListener('click', listener);
      addTearDown(() => web.document.removeEventListener('click', listener));
      expect(await share(), FileShareOutcome.shared);
      expect(await saved.future, 'factura.pdf');
    });
  });
}

/// Un WAV en silencio.
Uint8List _wav({int seconds = 1}) {
  const rate = 8000;
  final size = rate * seconds * 2;
  final out = ByteData(44 + size);
  void text(int at, String value) {
    for (var i = 0; i < value.length; i++) {
      out.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  out.setUint32(4, 36 + size, Endian.little);
  text(8, 'WAVEfmt ');
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, 1, Endian.little);
  out.setUint32(24, rate, Endian.little);
  out.setUint32(28, rate * 2, Endian.little);
  out.setUint16(32, 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  text(36, 'data');
  out.setUint32(40, size, Endian.little);
  return out.buffer.asUint8List();
}
