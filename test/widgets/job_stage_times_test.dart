import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/bikeshop/models/workshop_operation_metrics.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_stage_times.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/workshop_operation_metrics_fixtures.dart';

/// «Tiempos del trabajo»: cada hito con su hora y su fuente, y de quién
/// fueron las horas.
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
}
