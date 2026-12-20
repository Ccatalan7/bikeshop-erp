import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/accounting/services/cash_count_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_forecast_view.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_needs_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_cash_ahead_service.dart';
import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeStockNeedsService service;
  late FakeCashAheadService cash;
  late StockNeedsController controller;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 1050),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool enabled = true,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final search = TextEditingController();
    addTearDown(search.dispose);
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    service = FakeStockNeedsService()
      ..forecastEnabled = enabled
      ..calendar = const {
        'events': [
          {
            'id': 'e1',
            'name': 'Vuelta al lago',
            'day': '2027-02-02',
            'starts_on': '2027-01-29',
            'ends_on': '2027-02-02',
            'original_day': '2026-02-02',
            'original_starts_on': '2026-01-29',
            'original_ends_on': '2026-02-02',
            'annual': true,
            'source': 'Calendario',
          }
        ],
        'candidates': [
          {
            'key': 'p1',
            'label': 'Timbres',
            'from': '2026-09-05',
            'units': 7,
            'receipts': 5
          }
        ],
      }
      ..forecast = {
        'supplier_id': 'norte',
        'every_days': 14,
        'lead_days': 4,
        'per_month': 3.7,
        'raw_per_month': 5.1,
        'weeks': [
          for (int i = 0; i < 56; i++)
            {
              'from': DateTime(2025, 11, 20 + 7 * i)
                  .toIso8601String()
                  .substring(0, 10),
              'units': i == 10
                  ? 6
                  : i == 11
                      ? 12
                      : i % 11 == 0
                          ? 3
                          : i % 3 == 0
                              ? 1
                              : 0,
              if (i == 10 || i == 11) 'event': 'Vuelta al lago',
              if (i == 17) 'stockout': true,
            },
        ],
        'fit': {
          'products': 3,
          'facts': [
            {
              'key': 'rim',
              'label': 'Aro',
              'value': '27,5',
              'matches': 3,
              'written': 3,
              'decisive': true
            },
            {
              'key': 'valve',
              'label': 'Válvula',
              'value': 'Auto',
              'matches': 2,
              'written': 2,
              'decisive': true
            },
            {
              'key': 'material',
              'label': 'Material',
              'value': 'Butilo',
              'matches': 2,
              'written': 2,
              'decisive': false
            },
          ],
          'differs': [
            {
              'key': 'valve_length_mm',
              'label': 'Largo de la válvula',
              'unit': 'mm',
              'readings': [
                {'value': '60', 'matches': 2},
                {'value': '48', 'matches': 1}
              ]
            }
          ],
          'missing': [],
        },
        'events': [
          {
            'name': 'Vuelta al lago',
            'day': '2027-02-02',
            'order_by': '2027-01-18',
            'units': 9
          }
        ],
      };
    if (enabled) {
      service.needs[0]['worth'] = 1.2;
      service.needs[1]['worth'] = 0.75;
      service.needs[2]['worth'] = 0.14;
    }
    cash = FakeCashAheadService()
      ..raw['budget'] = 6000
      ..raw['cushion'] = 2000;
    ((cash.raw['weeks'] as List).last as Map)['balance'] = 24000;
    controller = StockNeedsController(service: service, parts: parts);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: Scaffold(
          body: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: StockNeedsView(
          controller: controller,
          search: search,
          showsTitle: size.width >= 700,
          cashService: cash,
          clock: () => DateTime.utc(2026, 12, 16, 16),
        ),
      )),
    ));
    await tester.pumpAndSettle();
  }

  Finder row(String key) => find.byKey(ValueKey('stock-need-$key'));
  Future<void> open(WidgetTester tester) async {
    await tester.tapAt(
        tester.getTopLeft(row('camara:27.5:auto')) + const Offset(30, 20));
    await tester.pumpAndSettle();
  }

  for (final (layout, size, scale) in [
    ('escritorio', const Size(1440, 1050), 1.0),
    ('telefono', const Size(412, 915), 1.0),
    ('panel', const Size(374, 846), 1.4),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          '$layout ${brightness.name} · pronóstico, evento y calce al abrir',
          (tester) async {
        await pump(tester,
            size: size, brightness: brightness, textScale: scale);
        expect(service.detailLoads, 0);
        expect(cash.reads, 1);
        final cut =
            tester.getTopLeft(find.textContaining('Hasta aquí alcanza')).dy;
        expect(cut, greaterThan(tester.getTopLeft(row('camara:27.5:auto')).dy));
        expect(cut, lessThan(tester.getTopLeft(row('camara:29:francesa')).dy));
        await open(tester);
        expect(service.detailLoads, 1);
        expect(find.text('Ritmo normal'), findsOneWidget);
        expect(find.text('Con eventos'), findsOneWidget);
        expect(find.text('Llevar'), findsOneWidget);
        expect(find.text('Pedir 9 · hasta 18 ene 2027'), findsOneWidget);
        expect(find.text('Tiene que calzar'), findsOneWidget);
        expect(find.text('Largo de la válvula: 60 mm (2), 48 mm (1)'),
            findsOneWidget);
        expect(find.textContaining('sin dato 1', findRichText: true),
            findsNWidgets(2));
        expect(find.text('Sirven para lo mismo'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('$layout-${brightness.name}');
        controller.setQuantity(controller.needs!.first, 3);
        await tester.pumpAndSettle();
        expect(service.detailLoads, 1);
        expect(cash.reads, 1);
        expect(find.textContaining('Hasta aquí alcanza'), findsNothing);
      });
    }
  }

  testWidgets(
      'el corte y el panel dan la misma respuesta, aunque el presupuesto semanal sea otro',
      (tester) async {
    await pump(tester);
    for (final (balance, state, cut) in [
      (247000, 'Alcanza', false),
      (34510, 'Justo', false),
      (34509, 'No alcanza', true),
    ]) {
      ((cash.raw['weeks'] as List).last as Map)['balance'] = balance;
      CashCountService.changes.value++;
      await tester.pumpAndSettle();
      expect(
          find.textContaining('$state · ', findRichText: true), findsOneWidget);
      final line = find.text('Hasta aquí alcanza');
      expect(line, cut ? findsOneWidget : findsNothing);
      if (cut) {
        expect(tester.getTopLeft(line).dy,
            greaterThan(tester.getTopLeft(row('camara:29:francesa')).dy));
        expect(tester.getTopLeft(line).dy,
            lessThan(tester.getTopLeft(row('adaptador-valvula')).dy));
      }
    }
  });

  testWidgets(
      'un solo corte por valor entre ritmos, incluso al filtrar la lista',
      (tester) async {
    await pump(tester);
    // La primera fila cabe. La siguiente, que agota la caja, está en otra pestaña.
    service.needs[1]['rhythm'] = 'sometimes';
    await controller.load();
    await tester.pumpAndSettle();
    final line = find.text('Hasta aquí alcanza');
    expect(line, findsNothing);
    await tester.tap(find.text('A veces'));
    await tester.pumpAndSettle();
    expect(line, findsOneWidget);
    expect(tester.getTopLeft(line).dy,
        lessThan(tester.getTopLeft(row('camara:29:francesa')).dy));
    final search = find.byKey(const ValueKey('stock-needs-search'));
    await tester.enterText(search, 'adaptador');
    await tester.pumpAndSettle();
    expect(line, findsNothing);
    await tester.enterText(search, 'francesa');
    await tester.pumpAndSettle();
    expect(line, findsOneWidget);
  });

  testWidgets('en Justo la reposición oportunista dice De paso, excepto a ojo',
      (tester) async {
    await pump(tester);
    service.needs.first
      ..['suggest'] = 0
      ..['topup'] = 9;
    await controller.load();
    await tester.pumpAndSettle();
    await open(tester);
    Finder metric(String text) => find.descendant(
        of: find.byType(StockForecastView), matching: find.text(text));
    expect(metric('De paso'), findsOneWidget);
    expect(metric('9'), findsOneWidget);
    expect(metric('Llevar'), findsNothing);
    service.needs.first['by_eye'] = true;
    await controller.load();
    await tester.pumpAndSettle();
    expect(metric('Llevar'), findsOneWidget);
    expect(metric('De paso'), findsNothing);
  });

  testWidgets('sin acceso a caja desaparecen tanto el saldo como la línea',
      (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('purchase-budget')), findsOneWidget);
    cash.loadFailure =
        const PostgrestException(message: 'cash_ahead_forbidden');
    CashCountService.changes.value++;
    await tester.pumpAndSettle();
    expect(find.textContaining('Hasta aquí alcanza'), findsNothing);
    expect(find.byKey(const ValueKey('purchase-budget')), findsNothing);
    expect(find.textContaining(r'$6.000'), findsNothing);
  });

  testWidgets(
      'sin costo no hay corte y sin ficha no se inventa incompatibilidad',
      (tester) async {
    await pump(tester);
    (service.needs[1]['buy'] as Map).remove('cost');
    service.forecast['fit'] = {
      'products': 1,
      'facts': [],
      'missing': [
        {'product_id': 'p', 'name': 'Producto de prueba'}
      ]
    };
    await controller.load();
    await tester.pumpAndSettle();
    expect(find.textContaining('Hasta aquí alcanza'), findsNothing);
    await open(tester);
    expect(find.text('Sin ficha técnica · Producto de prueba'), findsOneWidget);
    expect(find.textContaining('No calza'), findsNothing);
  });

  testWidgets('interruptor apagado conserva el detalle anterior sin RPC nueva',
      (tester) async {
    await pump(tester, enabled: false);
    expect(find.text('Eventos'), findsNothing);
    expect(find.textContaining('Hasta aquí alcanza'), findsNothing);
    await open(tester);
    expect(service.detailLoads, 0);
    expect(find.text('Sirven para lo mismo'), findsOneWidget);
  });

  testWidgets('si falla la lectura se mantienen los productos y se reintenta',
      (tester) async {
    await pump(tester);
    service.loadError = StateError('sin red');
    await open(tester);
    expect(find.text('Sirven para lo mismo'), findsOneWidget);
    service.loadError = null;
    await tester.tap(find.text('Reintentar pronóstico'));
    await tester.pumpAndSettle();
    expect(find.text('Ritmo normal'), findsOneWidget);
  });

  testWidgets('plazos del proveedor con límites y recálculo', (tester) async {
    await pump(tester);
    await open(tester);
    await tester.tap(find.byTooltip('Plazos del proveedor'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '0');
    await tester.pumpAndSettle();
    expect(find.text('Cada 1–365 · demora 0–365'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '20');
    await tester.enterText(find.byType(TextFormField).last, '0');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(service.commands.single, 'cycle norte 20 0');
    expect(service.detailLoads, 2);
  });

  testWidgets(
      'evento anual: se muestra la próxima fecha y se corrige la original',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Eventos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 feb 2027'), findsOneWidget);
    expect(find.text('Semanas sin explicar'), findsOneWidget);
    await captureFrame('eventos');
    await tester.tap(find.text('Vuelta al lago'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(service.commands.single, contains('p_id: e1'));
    expect(service.commands.single, contains('p_day: 2026-02-02'));
    expect(service.loads, 2);
  });

  testWidgets('descartar exige una confirmación antes de escribir',
      (tester) async {
    await pump(tester);
    for (final text in ['Eventos', 'Vuelta al lago', 'Descartar']) {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    expect(service.commands, isEmpty);
    await tester.tap(find.text('Sí, descartar'));
    await tester.pumpAndSettle();
    expect(service.commands.single, 'dismiss e1');
  });

  testWidgets('teléfono: anotar una semana por explicar sin mover el día civil',
      (tester) async {
    await pump(tester, size: const Size(412, 915), brightness: Brightness.dark);
    await tester.tap(find.text('Eventos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timbres'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Cicletada');
    await tester.tap(find.text('Cada año'));
    await tester.pumpAndSettle();
    await captureFrame('anotar');
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(service.commands.single, contains('p_name: Cicletada'));
    expect(service.commands.single, contains('p_annual: true'));
    expect(service.commands.single, contains('p_starts_on: 2026-09-05'));
    expect(service.commands.single, contains('p_ends_on: 2026-09-11'));
    expect(service.commands.single, contains('p_source: Equipo'));
  });
}
