import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_needs_page.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/part_grade_view.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_stock_needs_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

Map<String, Object?> _tube(
  String id,
  String name,
  String brand,
  double grade,
  double cost, {
  int sold = 5,
  int stock = 0,
  String supplier = 'norte',
  String on = '2026-10-27',
  String? reason,
}) =>
    {
      'id': id,
      'name': name,
      'stock': stock,
      'sold': sold,
      'cost': cost,
      'bought_on': on,
      'supplier_id': supplier,
      'supplier':
          supplier == 'norte' ? 'Distribuidora Norte' : 'Tienda de afuera',
      'brand': brand,
      'brand_id': 'marca-${brand.toLowerCase()}',
      'grade': {'value': grade, 'proposed': grade, 'reason': reason},
    };

/// La nota de calidad al lado del costo, en Lo que no puede faltar.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  late FakeStockNeedsService service;
  late StockNeedsController controller;

  Map<String, Object?> tubes() {
    final need = FakeStockNeedsService.need(
      'camara:29:auto',
      'Cámara 29, válvula auto',
      state: 'low',
      perMonth: 5.7,
      have: 1,
      coming: 8,
      suggest: 7,
      cost: 2770,
    );
    need['products'] = [
      _tube('p-camara:29:auto', 'Cámara Alfa 29 × 1.75/2.40', 'Alfa', 4.5, 2770,
          sold: 29, reason: 'Marca de referencia.'),
      _tube('beta', 'Cámara Beta 29 × 1.75/2.35', 'Beta', 3, 2990,
          sold: 16, stock: 1, reason: 'Cumple.'),
      _tube('gama', 'Cámara Gama 29 × 1.96/2.50', 'Gama', 4.5, 2223,
          sold: 6, supplier: 'afuera'),
      _tube('delta', 'Cámara Delta 29 × 1.50/2.20', 'Delta', 3, 2290, sold: 3),
      // Más barata y tan buena, pero ese costo es de hace dos años.
      _tube('vieja', 'Cámara Épsilon 29', 'Épsilon', 5, 1500,
          sold: 1, on: '2024-10-01'),
      {'id': 'sola', 'name': 'Cámara sin marca 29', 'stock': 0, 'sold': 1},
    ];
    return need;
  }

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 1000),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = FakeStockNeedsService(needs: [
      tubes(),
      FakeStockNeedsService.need('camara:26:auto', 'Cámara 26, válvula auto',
          perMonth: 6, have: 18),
    ]);
    controller = StockNeedsController(service: service);
    final chats = ChatProvider();
    final toolbar = RightToolbarService();
    addTearDown(controller.dispose);
    addTearDown(chats.dispose);
    addTearDown(toolbar.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ChatProvider>.value(value: chats),
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: StockNeedsPage(
              controller: controller,
              includeWorkspaceShell: false,
              clock: () => DateTime.utc(2026, 12, 16, 13, 32),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder product(String id) => find.byKey(ValueKey('stock-product-$id'));
  Finder inProduct(String id, String text) =>
      find.descendant(of: product(id), matching: find.text(text));

  Future<void> open(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('stock-need-camara:29:auto'));
    await tester.tapAt(tester.getTopLeft(row) + const Offset(30, 20));
    await tester.pumpAndSettle();
  }

  Future<void> openGrade(WidgetTester tester, String id) async {
    await tester.ensureVisible(product(id));
    await tester.tap(
        find.descendant(of: product(id), matching: find.byType(PartGradeMark)));
    await tester.pumpAndSettle();
  }

  testWidgets('la fila cerrada dice cuál es igual o mejor por menos',
      (tester) async {
    await pump(tester);
    expect(
      find.textContaining('4,5 · Tienda de afuera · −\$547',
          findRichText: true),
      findsOneWidget,
    );
    await captureFrame('nota-lista');
    // Al elegirla, no queda otra mejor.
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Pedir Cámara Gama 29 × 1.96/2.50'));
    await tester.pumpAndSettle();
    expect(find.textContaining('−\$', findRichText: true), findsNothing);
  });

  testWidgets('por poca plata no se propone cambiar, salvo que sea mejor',
      (tester) async {
    await pump(tester);
    final products = service.needs.first['products']! as List;
    final gama = products[2] as Map<String, Object?>;
    // Noventa pesos por siete no alcanzan a notarse.
    gama['cost'] = 2680;
    await controller.load();
    await tester.pumpAndSettle();
    final marked =
        find.textContaining('Tienda de afuera · −\$90', findRichText: true);
    expect(marked, findsNothing);
    gama['grade'] = {'value': 5, 'proposed': 5};
    await controller.load();
    await tester.pumpAndSettle();
    expect(marked, findsOneWidget);
  });

  testWidgets('de una misma marca se compara sólo si cada una tiene su nota',
      (tester) async {
    await pump(tester);
    final products = service.needs.first['products']! as List;
    final gama = products[2] as Map<String, Object?>;
    // La línea simple de la misma marca, con la nota de toda la marca.
    gama
      ..['brand'] = 'Alfa'
      ..['brand_id'] = 'marca-alfa';
    await controller.load();
    await tester.pumpAndSettle();
    final marked =
        find.textContaining('Tienda de afuera · −\$547', findRichText: true);
    expect(marked, findsNothing);
    for (final product in [products.first, gama]) {
      (product as Map<String, Object?>)['grade'] = {'value': 4, 'own': true};
    }
    await controller.load();
    await tester.pumpAndSettle();
    expect(marked, findsOneWidget);
  });

  testWidgets('la calidad y el costo van en su columna', (tester) async {
    await pump(tester, size: const Size(1500, 1000));
    await open(tester);
    expect(find.text('Calidad'), findsOneWidget);
    expect(find.text('Costo neto'), findsOneWidget);
    expect(inProduct('beta', '3'), findsOneWidget);
    expect(inProduct('beta', '\$2.990'), findsOneWidget);
    expect(inProduct('gama', '−\$547'), findsOneWidget);
    // Una peor no se marca aunque cueste menos, ni la de un precio viejo.
    expect(inProduct('delta', '−\$480'), findsNothing);
    expect(inProduct('vieja', '−\$1.270'), findsNothing);
    expect(tester.takeException(), isNull);
    await captureFrame('nota-tabla');
  });

  testWidgets('la nota se corrige ahí mismo y vale para toda la marca',
      (tester) async {
    await pump(tester, size: const Size(1500, 1000));
    await open(tester);
    await openGrade(tester, 'beta');
    expect(find.text('Beta en cámaras'), findsOneWidget);
    expect(find.text('Propuesta de Claude'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Cumple.'), findsOneWidget);
    await captureFrame('nota-corregir');

    await tester.tap(find.bySemanticsLabel('Más: Calidad de Beta'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.bySemanticsLabel('Más: Calidad de Beta'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(service.commands, isEmpty, reason: 'espera a que se quede quieta');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(service.commands, ['grade camara marca-beta 4.0']);
    expect(inProduct('beta', '4'), findsOneWidget);
    // El motivo de Claude no queda firmado como del equipo.
    expect(find.widgetWithText(TextField, 'Cumple.'), findsNothing);
    expect(find.text('Del equipo · 16 dic'), findsOneWidget);

    await tester.enterText(
        find.descendant(
            of: find.byType(PartGradeEditor), matching: find.byType(TextField)),
        'Aguantan bien');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
        service.commands.last, 'grade camara marca-beta 4.0 «Aguantan bien»');

    await tester.tap(find.text('Volver a 3'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'grade camara marca-beta null');
    expect(inProduct('beta', '3'), findsOneWidget);
  });

  testWidgets('una ficha sola puede tener la suya', (tester) async {
    await pump(tester, size: const Size(1500, 1000));
    await open(tester);
    await openGrade(tester, 'delta');
    await tester.tap(find.text('Sólo éste'));
    await tester.pumpAndSettle();
    await tester.tap(
        find.bySemanticsLabel('Menos: Calidad de Cámara Delta 29 × 1.50/2.20'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(service.commands, ['grade camara delta 2.5']);

    // Sin marca no hay a qué más valga.
    await openGrade(tester, 'sola');
    expect(find.text('Sólo éste'), findsNothing);
    await tester
        .tap(find.bySemanticsLabel('Más: Calidad de Cámara sin marca 29'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'grade camara sola 3.5');
  });

  testWidgets('dice cómo le ha ido en el taller, a la marca o a esa ficha',
      (tester) async {
    await pump(tester, size: const Size(1500, 1000));
    service.records = const {'marca-beta': (41, 1), 'beta': (12, 0)};
    await open(tester);
    await openGrade(tester, 'beta');
    expect(find.text('41 puestas aquí · 1 vuelta a cambiar antes de 4 meses'),
        findsOneWidget);
    await captureFrame('nota-historia');
    await tester.tap(find.text('Sólo éste'));
    await tester.pumpAndSettle();
    expect(
        find.text(
            '12 puestas aquí · ninguna vuelta a cambiar antes de 4 meses'),
        findsOneWidget);
    expect(service.recordsRead, ['camara marca-beta', 'camara beta']);
    // De una que nunca se puso no se dice nada.
    await openGrade(tester, 'delta');
    expect(find.textContaining('aquí'), findsNothing);
  });

  testWidgets('lo elegido mientras guarda también se guarda', (tester) async {
    await pump(tester, size: const Size(1500, 1000));
    await open(tester);
    await openGrade(tester, 'beta');
    final wait = Completer<void>();
    service.gradeWait = wait.future;
    await tester.tap(find.bySemanticsLabel('Más: Calidad de Beta'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.bySemanticsLabel('Más: Calidad de Beta'));
    await tester.pump(const Duration(milliseconds: 700));
    service.gradeWait = null;
    wait.complete();
    await tester.pumpAndSettle();
    expect(service.commands,
        ['grade camara marca-beta 3.5', 'grade camara marca-beta 4.0']);
    expect(inProduct('beta', '4'), findsOneWidget);
  });

  testWidgets('si no se guarda, vuelve a la que estaba', (tester) async {
    await pump(tester, size: const Size(1500, 1000));
    await open(tester);
    await openGrade(tester, 'beta');
    service.writeError = StateError('sin red');
    await tester.tap(find.bySemanticsLabel('Más: Calidad de Beta'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(PartGradeEditor), matching: find.text('3')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 6));
  });

  for (final (name, size, brightness, scale) in [
    ('escritorio-oscuro', const Size(1500, 1000), Brightness.dark, 1.0),
    ('escritorio-angosto', const Size(960, 900), Brightness.light, 1.0),
    ('tableta', const Size(800, 1100), Brightness.dark, 1.0),
    ('telefono', const Size(390, 844), Brightness.dark, 1.0),
    ('telefono-claro', const Size(390, 844), Brightness.light, 1.0),
    ('telefono-letra-grande', const Size(390, 844), Brightness.light, 1.5),
  ]) {
    testWidgets('en $name cabe entero', (tester) async {
      await pump(tester, size: size, brightness: brightness, textScale: scale);
      await captureFrame('nota-$name-lista');
      await open(tester);
      expect(tester.takeException(), isNull);
      await captureFrame('nota-$name');
      await openGrade(tester, 'beta');
      expect(tester.takeException(), isNull);
      await captureFrame('nota-$name-corregir');
    });
  }
}
