import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/bikeshop/models/workshop_operation_metrics.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/workshop_metrics_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/workshop_metrics_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/workshop_operation_metrics_fixtures.dart';

/// La sección «Métricas del taller» (lienzo del 2026-12-09) con lo que da la
/// base: cada cifra con cuántos trabajos, una idea por gráfico, y la ventana
/// que elige la persona.
class _FakeMetricsService extends WorkshopMetricsService {
  _FakeMetricsService({this.failFirst = false});

  final bool failFirst;
  final List<DateTime?> fromRequests = [];
  int calls = 0;

  @override
  Future<WorkshopOperationMetrics> loadMetrics({
    DateTime? from,
    DateTime? to,
  }) async {
    calls++;
    fromRequests.add(from);
    if (failFirst && calls == 1) {
      throw Exception('SocketException: sin red');
    }
    return WorkshopOperationMetrics.fromJson(metricsJson());
  }
}

Future<void> _pump(
  WidgetTester tester,
  WorkshopMetricsService service, {
  required Size size,
  Brightness brightness = Brightness.light,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: brightness,
      ),
      home: Scaffold(
        body: WorkshopMetricsView(
          service: service,
          // Jueves 10 de diciembre de 2026, 04:34 en Chile.
          now: () => DateTime.utc(2026, 12, 10, 7, 34),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CL');
  });

  testWidgets('en el escritorio, la sección como el lienzo', (tester) async {
    final service = _FakeMetricsService();
    await _pump(tester, service, size: const Size(1600, 2600));

    expect(tester.takeException(), isNull);
    expect(find.text('Métricas del taller'), findsOneWidget);
    expect(
      find.text('Horas de taller abierto: lun–vie 10:30–19:00 · sáb '
          '10:30–15:30 · sin feriados'),
      findsOneWidget,
    );
    expect(find.text('Al jue 10-dic, 04:34'), findsOneWidget);

    // El camino de una bici, con cada tramo, su dueño y cuántos trabajos.
    expect(find.text('El camino de una bici'), findsOneWidget);
    expect(find.text('Respuesta del presupuesto'), findsOneWidget);
    expect(find.text('12,7 h'), findsWidgets);
    expect(find.text('6,2 – 21,8 h'), findsOneWidget);
    expect(find.text('20 trabajos · desde el 5-nov'), findsOneWidget);
    expect(find.text('47 de 155 terminados (30 %)'), findsOneWidget);
    expect(find.text('8,5 h · 1 día'), findsOneWidget);

    // Una idea por gráfico.
    expect(find.text('Entregadas por semana'), findsOneWidget);
    expect(find.text('7 dic\nen curso'), findsWidgets);
    // Diecinueve semanas caben con su cifra; se rotula una de cada dos.
    final deliveries =
        find.byKey(const ValueKey('workshop-metrics-deliveries'));
    expect(find.descendant(of: deliveries, matching: find.text('18')),
        findsOneWidget);
    expect(find.descendant(of: deliveries, matching: find.text('17 ago')),
        findsOneWidget);
    expect(find.descendant(of: deliveries, matching: find.text('10 ago')),
        findsNothing);
    expect(find.text('11,8'), findsWidgets);
    expect(find.text('Cuánto se queda una bici'), findsOneWidget);
    expect(find.text('Presupuestos por semana'), findsOneWidget);
    expect(find.text('Enviados · 20'), findsOneWidget);
    expect(find.text('Aprobados · 16'), findsOneWidget);
    expect(find.text('No aprobados · 3 · Esperando · 1'), findsOneWidget);
    expect(find.text('Hasta enviar el presupuesto'), findsOneWidget);
    expect(find.text('De dónde sale cada hito'), findsOneWidget);
    expect(find.text('HITO'), findsOneWidget,
        reason: 'en el escritorio, la cobertura es una tabla');
    expect(find.text('89 de 183 · 13 con su canal'), findsOneWidget);
    expect(find.text('Ningún trabajo'), findsOneWidget);

    // Sin ventana: desde que el taller registra los cambios.
    expect(service.fromRequests.single, isNull);
  });

  testWidgets('en el teléfono, apilada y sin desbordes', (tester) async {
    await _pump(tester, _FakeMetricsService(), size: const Size(390, 5200));

    expect(tester.takeException(), isNull);
    // El nombre va en la barra del teléfono, no en el contenido.
    expect(find.text('Métricas del taller'), findsNothing);
    expect(find.text('El camino de una bici'), findsOneWidget);
    expect(find.text('HITO'), findsNothing,
        reason: 'en el teléfono la cobertura es una lista');
    expect(find.text('Horas de mecánico'), findsOneWidget);

    // Diecinueve semanas en 330 px: sin la cifra de cada barra, que se
    // amontonaría, y una etiqueta de cada tres.
    final deliveries =
        find.byKey(const ValueKey('workshop-metrics-deliveries'));
    expect(find.descendant(of: deliveries, matching: find.text('18')),
        findsNothing);
    expect(find.descendant(of: deliveries, matching: find.text('24 ago')),
        findsOneWidget);
    expect(find.descendant(of: deliveries, matching: find.text('17 ago')),
        findsNothing);
    // Las clases de un histograma se rotulan todas, con su cifra.
    final stay = find.byKey(const ValueKey('workshop-metrics-stay'));
    expect(
        find.descendant(of: stay, matching: find.text('59')), findsOneWidget);
    expect(find.descendant(of: stay, matching: find.text('15 – 30')),
        findsOneWidget);
  });

  testWidgets('en oscuro, sin desbordes', (tester) async {
    await _pump(
      tester,
      _FakeMetricsService(),
      size: const Size(1280, 2800),
      brightness: Brightness.dark,
    );

    expect(tester.takeException(), isNull);
    expect(find.text('El camino de una bici'), findsOneWidget);
  });

  testWidgets('la ventana pide sus fechas a la base', (tester) async {
    final service = _FakeMetricsService();
    await _pump(tester, service, size: const Size(1600, 2600));

    await tester.tap(find.text('8 semanas'));
    await tester.pumpAndSettle();
    // El lunes de hace 8 semanas: 8 completas y la que va.
    expect(service.fromRequests.last, DateTime(2026, 10, 12));

    await tester.tap(find.text('Mes'));
    await tester.pumpAndSettle();
    expect(service.fromRequests.last, DateTime(2026, 11, 11));
    expect(tester.takeException(), isNull);
  });

  testWidgets('si la base no responde, lo dice y deja reintentar',
      (tester) async {
    final service = _FakeMetricsService(failFirst: true);
    await _pump(tester, service, size: const Size(1280, 1800));

    expect(find.text('Las métricas no cargaron'), findsOneWidget);
    expect(find.text('Sin conexión con la base.'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('El camino de una bici'), findsOneWidget);
    expect(service.calls, 2);
  });
}
