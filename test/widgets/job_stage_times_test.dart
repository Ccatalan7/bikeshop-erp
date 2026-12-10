import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/models/workshop_operation_metrics.dart';
import 'package:vinabike_erp/modules/bikeshop/services/workshop_metrics_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_stage_times.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/workshop_operation_metrics_fixtures.dart';

/// «Etapa, al pasar el mouse» y «En el teléfono, el mismo tramo» (lienzo del
/// 2026-12-09): la celda dice el tramo y sus horas; el detalle, cada hito con
/// su hora y su fuente, y de quién fueron las horas.
class _FakeDetailService extends WorkshopMetricsService {
  _FakeDetailService(this.json);

  final Map<String, dynamic> json;
  int calls = 0;

  @override
  Future<JobStageDetail?> loadStageDetail(String jobId) async {
    calls++;
    return JobStageDetail.fromJson(json);
  }
}

Widget _host(Widget child, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.pacific,
      brightness: brightness,
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CL');
  });
  setUp(JobStageDetailReads.clear);

  testWidgets('la celda suma el tramo en curso y sus horas', (tester) async {
    final tramo = JobTramo(
      jobId: 'job-744',
      kind: WorkshopTramoKind.queue,
      owner: WorkshopTimeOwner.workshop,
      since: DateTime.utc(2026, 12, 9, 19, 16),
      openHours: 0.9,
      source: WorkshopTimeSource.measured,
      asOf: DateTime.utc(2026, 12, 9, 20, 10),
    );
    await tester.pumpWidget(_host(Center(
      child: JobStageCell(stage: JobStage.workshop, tramo: tramo),
    )));

    expect(find.text('En el taller'), findsOneWidget);
    expect(find.text('Cola'), findsOneWidget);
    expect(find.text(' · 0,9 h'), findsOneWidget);
    expect(find.bySemanticsLabel('inferido'), findsNothing);
  });

  testWidgets('si la etapa ya lo dice, la celda pone sólo las horas',
      (tester) async {
    final tramo = JobTramo(
      jobId: 'job-745',
      kind: WorkshopTramoKind.withCustomer,
      owner: WorkshopTimeOwner.customer,
      since: DateTime.utc(2026, 12, 9, 13, 30),
      openHours: 1.7,
      source: WorkshopTimeSource.measured,
      asOf: DateTime.utc(2026, 12, 9, 20, 10),
    );
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(Center(
      child: JobStageCell(stage: JobStage.withCustomer, tramo: tramo),
    )));

    expect(find.text('Con el cliente'), findsOneWidget);
    expect(find.text('1,7 h'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Con el cliente, 1,7 h de taller abierto'),
      findsOneWidget,
    );
    handle.dispose();

    expect(
        jobTramoRepeatsStage(
            JobStage.readyForPickup, WorkshopTramoKind.toPickUp),
        isTrue);
    expect(jobTramoRepeatsStage(JobStage.workshop, WorkshopTramoKind.queue),
        isFalse);
  });

  testWidgets('en una columna angosta se corta el nombre, no las horas',
      (tester) async {
    final tramo = JobTramo(
      jobId: 'job-751',
      kind: WorkshopTramoKind.toDiagnose,
      owner: WorkshopTimeOwner.workshop,
      since: DateTime.utc(2026, 12, 9, 13, 30),
      openHours: 11.2,
      source: WorkshopTimeSource.measured,
      asOf: DateTime.utc(2026, 12, 9, 20, 10),
    );
    await tester.pumpWidget(_host(Center(
      // La columna «Etapa» mide unos 150; con la letra de pruebas (cada
      // letra es un cuadrado) « · 11,2 h» ya ocupa 110.
      child: SizedBox(
        width: 140,
        child: JobStageCell(stage: JobStage.reception, tramo: tramo),
      ),
    )));

    expect(tester.takeException(), isNull);
    final cell = tester.getRect(find.byType(JobStageCell));
    final hours = tester.getRect(find.text(' · 11,2 h'));
    expect(hours.right, lessThanOrEqualTo(cell.right + 0.5));
  });

  testWidgets('un tramo inferido lleva su marca', (tester) async {
    final tramo = JobTramo(
      jobId: 'job-718',
      kind: WorkshopTramoKind.inProgress,
      owner: WorkshopTimeOwner.workshop,
      since: DateTime.utc(2026, 12, 9, 13, 30),
      openHours: 6.7,
      source: WorkshopTimeSource.inferred,
      asOf: DateTime.utc(2026, 12, 9, 20, 10),
    );
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(Center(
      child: JobStageCell(stage: JobStage.workshop, tramo: tramo),
    )));

    expect(find.text('En curso'), findsOneWidget);
    expect(find.text(' · 6,7 h'), findsOneWidget);
    expect(
      find.bySemanticsLabel('En curso, 6,7 h de taller abierto, inferido'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('el detalle: cada hito, de quién fue cada hora y el feriado',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(600, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(SingleChildScrollView(
      child: SizedBox(
        width: 430,
        child: JobStageDetailView(
          detail: JobStageDetail.fromJson(stageDetailJson()),
        ),
      ),
    )));

    expect(tester.takeException(), isNull);
    expect(find.text('En el taller · COMENZAR'), findsOneWidget);
    expect(find.text('Cola · 2,7 h'), findsOneWidget);
    expect(find.text('5,6 días desde la recepción'), findsOneWidget);
    expect(find.text('Recibida'), findsOneWidget);
    expect(find.text('«Comenzar»'), findsOneWidget);
    expect(find.text('No es el inicio'), findsOneWidget);
    expect(find.text('vie 4-dic 15:49'), findsOneWidget);
    expect(find.text('mié 9-dic 12:31 · WhatsApp'), findsOneWidget);
    expect(find.text('mié 9-dic 16:16 · botón WhatsApp'), findsOneWidget);
    expect(find.text('20,1 h del taller'), findsOneWidget);
    expect(find.text('3,8 h del cliente'), findsOneWidget);
    expect(find.textContaining('8-dic feriado'), findsOneWidget);
    expect(find.text('ahora'), findsOneWidget);
    expect(find.text('En cola'), findsOneWidget);
    expect(find.text('Horas de taller abierto'), findsOneWidget);
    expect(find.textContaining('Taller '), findsWidgets);
  });

  testWidgets('sin presupuesto enviado, la espera va junta y dice por qué',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(600, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(
      SingleChildScrollView(
        child: SizedBox(
          width: 430,
          child: JobStageDetailView(
            detail: JobStageDetail.fromJson(inferredStageDetailJson()),
          ),
        ),
      ),
      brightness: Brightness.dark,
    ));

    expect(tester.takeException(), isNull);
    expect(find.text('En curso · 8,5 h'), findsOneWidget);
    expect(
      find.text('56,3 h · sin presupuesto enviado: taller y cliente juntos'),
      findsOneWidget,
    );
    expect(find.text('pausa 12,4 h'), findsOneWidget);
    expect(find.text('cola 1,1 h'), findsOneWidget);
    expect(find.text('Inferido'), findsOneWidget);
    expect(find.textContaining('sin «En curso» marcado'), findsOneWidget);
    expect(find.textContaining('después de las 17:00'), findsOneWidget);
    // Sin presupuesto, el pie suma los tramos por su nombre.
    expect(find.textContaining('Pausa '), findsOneWidget);
  });

  testWidgets('al pasar el mouse, la tarjeta pide el detalle una vez',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
    final service = _FakeDetailService(stageDetailJson());
    await tester.pumpWidget(_host(Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: JobStageHoverCard(
          jobId: 'job-744',
          version: 'v1',
          service: service,
          child: const SizedBox(width: 120, height: 48, child: Text('Etapa')),
        ),
      ),
    )));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Etapa')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('Cola · 2,7 h'), findsOneWidget);
    expect(find.text('Presupuesto enviado'), findsOneWidget);

    await mouse.moveTo(const Offset(1300, 800));
    await tester.pumpAndSettle();
    expect(find.text('Presupuesto enviado'), findsNothing);

    // Volver a pasar no lo pide de nuevo.
    await mouse.moveTo(tester.getCenter(find.text('Etapa')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Presupuesto enviado'), findsOneWidget);
    expect(service.calls, 1);

    await mouse.moveTo(const Offset(1300, 800));
    await tester.pumpAndSettle();
  });

  testWidgets('en las filas de abajo, la tarjeta sube y queda entera',
      (tester) async {
    // La ventana de la app con zoom 80 %: 1873 × 1033 lógicos, y la celda de
    // PG-00744 a 581 del borde de arriba. Quedan 452 abajo, más que los 420
    // que suponía la tarjeta y menos de lo que mide.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1873, 1033);
    addTearDown(tester.view.reset);
    final service = _FakeDetailService(stageDetailJson());
    await tester.pumpWidget(_host(Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 581, right: 24),
        child: JobStageHoverCard(
          jobId: 'job-744',
          version: 'v1',
          service: service,
          child: const SizedBox(width: 120, height: 48, child: Text('Etapa')),
        ),
      ),
    )));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Etapa')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final footer = tester.getRect(find.text('Horas de taller abierto'));
    final header = tester.getRect(find.text('Cola · 2,7 h'));
    expect(header.top, greaterThanOrEqualTo(0));
    expect(footer.bottom, lessThanOrEqualTo(1033));
    // A la izquierda de la celda, que está contra el borde derecho.
    expect(header.right, lessThan(tester.getRect(find.text('Etapa')).left));

    await mouse.moveTo(const Offset(10, 10));
    await tester.pumpAndSettle();
  });
}
