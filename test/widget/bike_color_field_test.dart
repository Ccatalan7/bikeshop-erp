// La paleta con que se elige el color de una bici.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/bike_colors.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_color_field.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';

void main() {
  setUpAll(prepareFrameCapture);

  late List<String?> written;
  Future<void> open(WidgetTester tester,
      {String? value,
      bool phone = false,
      bool dark = false,
      bool tap = true}) async {
    tester.view.physicalSize =
        phone ? const Size(393, 852) : const Size(1180, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    written = [];
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: dark ? Brightness.dark : Brightness.light),
      home: Scaffold(
        body: Padding(
          padding: EdgeInsets.fromLTRB(24, phone ? 60 : 40, 24, 24),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 340,
              child: StatefulBuilder(
                builder: (context, setState) => BikeColorField(
                  value: value,
                  icon: Icons.palette_outlined,
                  decoration: const InputDecoration(
                      labelText: 'Color', border: OutlineInputBorder()),
                  onChanged: (color) {
                    written.add(color);
                    setState(() => value = color);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    if (!tap) return;
    await tester.tap(find.byType(BikeColorField));
    await tester.pumpAndSettle();
  }

  Finder swatch(String name) => find.byKey(ValueKey('bike-color-$name'));
  Future<void> pick(WidgetTester tester, String name) async {
    await tester.ensureVisible(swatch(name));
    await tester.tap(swatch(name));
    await tester.pumpAndSettle();
  }

  for (final phone in [false, true]) {
    final where = phone ? 'teléfono' : 'computador';
    testWidgets('en el $where se eligen varios, el principal primero',
        (tester) async {
      await open(tester, phone: phone);
      expect(find.text('Sin color'), findsOneWidget);
      for (final color in kBikeColors) {
        expect(swatch(color.name), findsOneWidget, reason: color.name);
        final size = tester.getSize(swatch(color.name));
        expect(size.width >= 48 && size.height >= 48, isTrue,
            reason: '${color.name}: $size');
      }
      await pick(tester, 'Rojo');
      await pick(tester, 'Negro');
      expect(written, ['Rojo', 'Rojo y negro']);
      await captureFrame('color-$where-elegidos');
      await tester.tap(find.byKey(const ValueKey('bike-color-order')));
      await tester.pumpAndSettle();
      expect(written.last, 'Negro y rojo');
      await pick(tester, 'Rojo');
      expect(written.last, 'Negro');
      await pick(tester, 'Negro');
      expect(written.last, isNull);
      await tester.tap(find.byKey(const ValueKey('bike-color-done')));
      await tester.pumpAndSettle();
      expect(swatch('Rojo'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('de noche se distinguen el negro y el blanco', (tester) async {
    await open(tester, value: 'Negro y blanco', dark: true);
    await captureFrame('color-computador-oscuro');
    await tester.tap(find.byKey(const ValueKey('bike-color-done')));
    await tester.pumpAndSettle();
    await open(tester, value: 'Negro y blanco', dark: true, phone: true);
    await captureFrame('color-telefono-oscuro');
  });

  testWidgets('lo escrito antes se ve entero hasta que alguien elige otro',
      (tester) async {
    await open(tester, value: 'negro con letras verdes');
    expect(find.text('Negro con letras verdes'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('bike-color-done')));
    await tester.pumpAndSettle();
    expect(written, isEmpty, reason: 'abrir y cerrar no cambia nada');
    await tester.tap(find.byType(BikeColorField));
    await tester.pumpAndSettle();
    await pick(tester, 'Rojo');
    expect(written, ['Negro, verde y rojo']);
  });

  testWidgets('hasta cuatro; con cuatro sólo se puede sacar', (tester) async {
    await open(tester, value: 'Rojo, negro, blanco y gris');
    await tester.tap(swatch('Verde'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(written, isEmpty);
    await pick(tester, 'Gris');
    await pick(tester, 'Verde');
    expect(written.last, 'Rojo, negro, blanco y verde');
  });

  testWidgets('se elige sólo con el teclado', (tester) async {
    await open(tester, tap: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(written, ['Rojo'], reason: 'el de abajo del negro');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(swatch('Rojo'), findsNothing);
  });

  testWidgets('el campo dice sus colores a quien no los ve', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, value: 'Azul/negra', tap: false);
    expect(
        tester.getSemantics(find.byType(BikeColorField)),
        matchesSemantics(
            label: 'Color',
            value: 'Azul y negro',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasExpandedState: true,
            hasTapAction: true));
    await captureFrame('color-campo-cerrado');
    semantics.dispose();
  });
}
