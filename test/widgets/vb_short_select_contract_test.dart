import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_anchored_popover.dart';
import 'package:vinabike_erp/shared/widgets/vb_short_select.dart';

/// Contrato de `VbShortSelect` en lo que no es aspecto: elegir devuelve el
/// valor (también null), Escape cierra sin cambiar, el teclado recorre y salta
/// lo deshabilitado, el objetivo táctil mide 48 o más, el título se anuncia
/// como encabezado y la lista no se estira al ancho de la pantalla. Medidas,
/// bordes, sombras, letra y la forma de mostrar la lista son libres
/// (`CLAUDE.md` «El diseño del ERP: sin reglas de aspecto»).
const List<VbShortSelectOption<String?>> _tres = <VbShortSelectOption<String?>>[
  VbShortSelectOption<String?>(value: null, label: 'Sin especificar'),
  VbShortSelectOption<String?>(value: 'a', label: 'Abierta'),
  VbShortSelectOption<String?>(value: 'b', label: 'En cola'),
  VbShortSelectOption<String?>(value: 'c', label: 'Anulada', enabled: false),
];

Future<List<String?>> _pump(
  WidgetTester tester, {
  String? value = 'a',
  Size size = const Size(1360, 800),
  bool enabled = true,
  String? label,
  String? placeholder,
  List<VbShortSelectOption<String?>> options = _tres,
  Brightness brightness = Brightness.light,
}) async {
  final picked = <String?>[];
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: brightness,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 236,
            child: VbShortSelect<String?>(
              value: value,
              options: options,
              label: label,
              placeholder: placeholder,
              sheetTitle: 'Estado de la semana',
              semanticLabel: 'Estado de la semana',
              onChanged: enabled ? picked.add : null,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return picked;
}

/// La primera caja decorada del campo (bajo el ancho táctil, el objetivo de 48
/// la envuelve y ése no lleva decoración).
BoxDecoration _fieldDecoration(WidgetTester tester) {
  final containers = tester.widgetList<Container>(
    find.descendant(
      of: find.byType(VbShortSelect<String?>),
      matching: find.byType(Container),
    ),
  );
  return containers
      .firstWhere((container) => container.decoration is BoxDecoration)
      .decoration! as BoxDecoration;
}

/// Alto real de la caja que envuelve un texto — la opción o la fila del sheet.
double _boxHeightAround(WidgetTester tester, String text) {
  return tester
      .getSize(
        find
            .ancestor(of: find.text(text), matching: find.byType(Container))
            .first,
      )
      .height;
}

void main() {
  group('el campo cerrado', () {
    testWidgets('un valor fuera de la lista muestra el placeholder',
        (tester) async {
      await _pump(tester, value: 'zzz', placeholder: 'Elegir estado');
      expect(find.text('Elegir estado'), findsOneWidget);
    });

    testWidgets('deshabilitado no abre nada', (tester) async {
      await _pump(tester, enabled: false);
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();
      expect(find.byType(VbPopoverSurface), findsNothing);
      expect(find.text('En cola'), findsNothing);
    });
  });

  group('escritorio', () {
    testWidgets('la lista no se estira al ancho de la pantalla',
        (tester) async {
      await _pump(tester);
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();
      // La app viva lo dibujó a 1.672 px colgando de un campo de 206.
      expect(
        tester.getRect(find.byType(VbPopoverSurface)).width,
        lessThan(1360 / 2),
      );
    });

    testWidgets('elegir devuelve el valor, incluso cuando el valor es null',
        (tester) async {
      final picked = await _pump(tester);
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sin especificar'));
      await tester.pumpAndSettle();

      expect(picked, <String?>[null]);
      expect(
        find.byType(VbPopoverSurface),
        findsNothing,
        reason: 'elegir cierra el popover',
      );
    });

    testWidgets('Escape cierra SIN cambiar el valor', (tester) async {
      final picked = await _pump(tester);
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();
      expect(find.byType(VbPopoverSurface), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byType(VbPopoverSurface), findsNothing);
      expect(
        picked,
        isEmpty,
        reason: '«Escape cierra sin cambiar» — si notificara, deshacer sería '
            'imposible con el teclado',
      );
    });

    testWidgets('↓ recorre y Enter elige, sin tocar el mouse', (tester) async {
      final picked = await _pump(tester);
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();

      // Parte en `Abierta`; una flecha abajo cae en `En cola`.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(picked, <String?>['b']);
    });

    testWidgets('↓ salta la opción deshabilitada en vez de elegirla',
        (tester) async {
      final picked = await _pump(tester, value: 'b');
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();

      // Desde `En cola`, la siguiente dibujada es `Anulada`, deshabilitada:
      // el recorrido tiene que pasarla de largo y volver al principio.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(picked, <String?>[null]);
    });

    testWidgets('una opción deshabilitada tampoco se puede pulsar',
        (tester) async {
      final picked = await _pump(tester);
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anulada'));
      await tester.pumpAndSettle();

      expect(picked, isEmpty);
      expect(find.byType(VbPopoverSurface), findsOneWidget);
    });
  });

  group('táctil', () {
    testWidgets('cada opción tiene un objetivo táctil de 48 o más',
        (tester) async {
      await _pump(tester, size: const Size(430, 900));
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();
      expect(_boxHeightAround(tester, 'En cola'), greaterThanOrEqualTo(48));
    });

    testWidgets('el título encabeza para el lector', (tester) async {
      await _pump(tester, size: const Size(430, 900));
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Estado de la semana')).hasFlag(
              SemanticsFlag.isHeader,
            ),
        isTrue,
      );
    });

    testWidgets('tocar una fila devuelve el valor y cierra', (tester) async {
      final picked = await _pump(tester, size: const Size(430, 900));
      await tester.tap(find.byType(VbShortSelect<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('En cola'));
      await tester.pumpAndSettle();

      expect(picked, <String?>['b']);
      expect(find.text('Anulada'), findsNothing, reason: 'la lista se cerró');
    });
  });

  group('objetivo táctil', () {
    for (final width in <double>[430, 834]) {
      testWidgets('a $width el objetivo mide 48 o más', (tester) async {
        await _pump(tester, size: Size(width, 1000));
        expect(
          tester.getSize(find.byType(InkWell)).height,
          greaterThanOrEqualTo(48),
        );
        // El nodo semántico es el objetivo: el lector de pantalla ve los 48.
        expect(
          tester.getSize(find.byType(VbShortSelect<String?>)).height,
          greaterThanOrEqualTo(48),
        );
      });
    }
  });

  group('claro y oscuro', () {
    testWidgets('en oscuro el campo es oscuro de verdad', (tester) async {
      await _pump(tester, brightness: Brightness.dark);
      expect(
        _fieldDecoration(tester).color!.computeLuminance(),
        lessThan(0.2),
      );
    });
  });
}
