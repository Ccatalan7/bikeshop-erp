// La mitad de las bicis entraba en $0 con su precio a la vista un poco más
// arriba: «Recibir» no lo decía (R-250, 2026-12-29). Ahora lo dice, y lo agrega
// en el mismo toque. Todo inventado.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/intake_screen.dart';

const _receive = ValueKey('job-intake-submit');
const _priced = ValueKey('job-intake-submit-asked');

Product _product(String id, String name, double price,
        {bool service = false}) =>
    Product(
      id: id,
      name: name,
      sku: id.toUpperCase(),
      price: price,
      cost: 0,
      stockQuantity: 8,
      category: ProductCategory.other,
      productType: service ? ProductType.service : ProductType.product,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  /// Lo que la base contesta a «Cambio de cámara trasera + regulación de
  /// cambios». Una vez que hay una línea, eso ya no falta.
  var offers = true;
  var options = true;

  Object? answer(String rpc, Map<String, dynamic> args) {
    final lines = (args['p_lines'] as List?) ?? const [];
    bool has(String name) =>
        lines.any((line) => (line as Map)['name'].toString().contains(name));
    return switch (rpc) {
      'job_diagnosis_gaps_v1' when args['p_request'] != null && offers => [
          if (!has('CAMARA'))
            {
              'key': 'tube:tubes',
              'name': 'Cámara',
              'detail': 'Atrás',
              'reason': 'Cambio pedido',
              'asked': 'change',
              'side': 'rear',
              'quantity': 1,
              'service': false,
              'search': 'camara',
              'install': 2000,
              'about': 6000,
              'best': null,
            },
          if (!has('Regulación'))
            {
              'key': 'cables:shifting',
              'name': 'Cambios',
              'reason': 'Servicio pedido',
              'asked': 'service',
              'side': 'none',
              'quantity': 1,
              'service': true,
              'best': {
                'product_id': 'regular',
                'name': 'Regulación de cambios',
                'price': 4000,
                'service': true,
              },
            },
        ],
      'job_diagnosis_gap_options_v1' when options => [
          {
            'product_id': 'camara',
            'name': 'CAMARA 29 X 1.75/2.35',
            'price': 6000,
            'stock': 8,
          },
        ],
      _ => null,
    };
  }

  setUpAll(prepareFrameCapture);
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    SharedPreferences.setMockInitialValues({});
    await signInToShop(answer: answer, settings: const ['intake_asked_price']);
  });
  setUp(() => offers = true);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  Future<void> settle(WidgetTester tester, [int turns = 24]) async {
    for (var i = 0; i < turns; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<IntakeShop> receive(WidgetTester tester,
      {String request = 'Cambio de cámara trasera + regulación de cambios',
      Size size = const Size(1440, 1000),
      Brightness brightness = Brightness.light}) async {
    debugDefaultTargetPlatformOverride =
        size.width < 700 ? TargetPlatform.android : TargetPlatform.macOS;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shop = IntakeShop([camilasBike()]);
    await tester.pumpWidget(intakeScreen(shop,
        stock: [
          _product('camara', 'CAMARA 29 X 1.75/2.35', 6000),
          _product('regular', 'Regulación de cambios', 4000, service: true),
        ],
        app: (home) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.resolve(
                preset: AppearancePresets.all.first, brightness: brightness),
            home: home)));
    await settle(tester);
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('job-intake-request')),
            matching: find.byType(EditableText)),
        request);
    await settle(tester);
    return shop;
  }

  Future<void> press(WidgetTester tester, Key button) async {
    await tester.ensureVisible(find.byKey(button));
    await settle(tester, 4);
    await tester.tap(find.byKey(button));
    await settle(tester);
  }

  /// Llegó a guardar: aquí no hay con qué, y se ve qué se le pidió al taller.
  bool saved(IntakeShop shop) => shop.asked.isNotEmpty;

  for (final (name, size, brightness) in [
    ('computador', const Size(1440, 1000), Brightness.light),
    ('computador-oscuro', const Size(1440, 1000), Brightness.dark),
    ('telefono', const Size(384, 820), Brightness.light),
    ('telefono-oscuro', const Size(384, 820), Brightness.dark),
  ]) {
    testWidgets(
        'dice que entra sin precio y ofrece recibirla con el suyo · $name',
        (tester) async {
      await receive(tester, size: size, brightness: brightness);
      expect(find.text('Recibir sin precio'), findsOneWidget);
      expect(find.text(r'Recibir · ≈ $12.000'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(
          find.byKey(const ValueKey('job-intake-approval-atCounter')));
      await settle(tester, 4);
      await captureFrame('recibir-con-precio-$name');
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('un toque agrega lo que pidió, con su instalación, y recibe',
      (tester) async {
    final shop = await receive(tester);
    shop.asked.clear();
    await press(tester, _priced);
    expect(find.text('CAMARA 29 X 1.75/2.35'), findsWidgets);
    expect(find.text('Regulación de cambios'), findsWidgets);
    expect(find.byKey(const ValueKey('job-intake-total')), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('job-intake-total')))
            .data,
        r'$12.000',
        reason: 'la cámara lleva los \$2.000 de ponerla');
    expect(saved(shop), isTrue, reason: 'y sigue a guardar');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('sin precio, recibe como siempre', (tester) async {
    final shop = await receive(tester);
    shop.asked.clear();
    await press(tester, _receive);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('job-intake-total')))
            .data,
        r'$0');
    expect(saved(shop), isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('si aprobó en el mesón, no se recibe sin precio', (tester) async {
    await receive(tester);
    await press(tester, const ValueKey('job-intake-approval-atCounter'));
    expect(find.byKey(_receive), findsNothing);
    expect(find.byKey(_priced), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('sin nada que ponerle precio, el botón de siempre',
      (tester) async {
    offers = false;
    await receive(tester, request: 'Diagnóstico completo');
    expect(find.byKey(_priced), findsNothing);
    expect(find.text('Recibir sin precio'), findsNothing);
    expect(find.byKey(_receive), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('si el repuesto no se puede agregar, lo dice y no recibe',
      (tester) async {
    options = false;
    addTearDown(() => options = true);
    final shop = await receive(tester);
    shop.asked.clear();
    await press(tester, _priced);
    expect(find.text('No se pudo agregar · Cámara'), findsOneWidget);
    expect(saved(shop), isFalse, reason: 'entraría sin precio igual');
    expect(find.byKey(_receive), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
