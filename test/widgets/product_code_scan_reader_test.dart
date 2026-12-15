import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/services/product_code_scan_reader.dart';

/// La ficha de producto escucha siempre a la pistola de códigos. Lo que una
/// persona teclea rápido no es un código: en producción quedaron «man»,
/// «REN», «USB» y «ámara» de código de barras (2026-12-15).
void main() {
  late List<String> codes;
  late ProductCodeScanReader reader;

  bool listen(KeyEvent event) {
    reader.handle(event);
    return false;
  }

  setUp(() {
    codes = [];
    reader = ProductCodeScanReader(codes.add);
    HardwareKeyboard.instance.addHandler(listen);
  });

  tearDown(() {
    HardwareKeyboard.instance.removeHandler(listen);
    reader.dispose();
  });

  Future<void> open(WidgetTester tester, {required bool inField}) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: TextField(autofocus: inField))),
    );
    await tester.pump();
  }

  Future<void> type(
    WidgetTester tester,
    String text, {
    Duration between = const Duration(milliseconds: 20),
  }) async {
    for (final character in text.split('')) {
      await tester.sendKeyEvent(
        LogicalKeyboardKey.keyA,
        character: character,
      );
      await tester.pump(between);
    }
  }

  const pause = Duration(milliseconds: 150);

  testWidgets('lo que se escribe rápido en un campo no es un código',
      (tester) async {
    await open(tester, inField: true);
    for (final text in [
      'man',
      'ámara',
      'manillas',
      '165',
      '1,92',
      '249990',
      'Cámara 26 x 1.75-2.35',
    ]) {
      await type(tester, text);
      await tester.pump(pause);
    }
    expect(codes, isEmpty);
  });

  testWidgets('un código de fábrica se lee con el cursor en un campo',
      (tester) async {
    await open(tester, inField: true);
    for (final code in ['4717784027173', '12345670', 'ETB00329200']) {
      await type(tester, code);
      await tester.pump(pause);
    }
    await type(tester, '0689228130173');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(codes, [
      '4717784027173',
      '12345670',
      'ETB00329200',
      '0689228130173',
    ]);
  });

  testWidgets('sin ningún campo abierto, también una etiqueta corta',
      (tester) async {
    await open(tester, inField: false);
    await type(tester, '7634');
    await tester.pump(pause);
    expect(codes, ['7634']);
  });

  testWidgets('borrar o un atajo es de una persona', (tester) async {
    await open(tester, inField: false);
    await type(tester, '1234');
    // El retroceso del Mac trae su propio carácter.
    await tester.sendKeyEvent(
      LogicalKeyboardKey.backspace,
      character: '\x7F',
    );
    await type(tester, 'OT');
    await tester.pump(pause);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await type(tester, 'A1234');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump(pause);
    expect(codes, isEmpty);
  });

  testWidgets('cambiar de campo no convierte lo tecleado en código',
      (tester) async {
    await open(tester, inField: true);
    await type(tester, '165');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(pause);
    expect(codes, isEmpty);
  });

  testWidgets('teclear con pausas nunca es un código', (tester) async {
    await open(tester, inField: true);
    await type(
      tester,
      '4717784027173',
      between: const Duration(milliseconds: 180),
    );
    await tester.pump(pause);
    expect(codes, isEmpty);
  });
}
