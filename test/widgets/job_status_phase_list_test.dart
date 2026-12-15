import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_status_phases.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_phase_list.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

// «Estado, al apretarlo» (lienzo «Fases del trabajo»): abierta la fase del
// trabajo, las otras en una línea y Cancelado al final.

JobStatusCustom _status(String id, String name, JobStage stage,
        {String? code}) =>
    JobStatusCustom(
      id: id,
      tenantId: 't',
      name: name,
      code: code ?? id.toUpperCase(),
      stage: stage,
    );

final _menu = jobStatusesByPhase([
  _status('diagnostico', 'Diagnóstico', JobStage.reception),
  _status('contactar', 'Contactar', JobStage.withCustomer),
  _status('en_curso', 'En Curso', JobStage.workshop),
  _status('en_pausa', 'En Pausa', JobStage.workshop),
  _status('finalizado', 'Terminado', JobStage.readyForPickup),
  _status('cancelado', 'Cancelado', JobStage.closed),
]);

Future<void> _pump(
  WidgetTester tester, {
  required String current,
  ValueChanged<JobStatusCustom>? onSelected,
  bool touch = false,
}) =>
    tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 268,
            child: JobStatusPhaseList(
              menu: _menu,
              currentStatusId: current,
              onSelected: onSelected,
              touch: touch,
            ),
          ),
        ),
      ),
    ));

void main() {
  testWidgets('muestra los estados de su fase, no todos', (tester) async {
    await _pump(tester, current: 'en_curso', onSelected: (_) {});
    expect(find.text('En Curso'), findsOneWidget);
    expect(find.text('En Pausa'), findsOneWidget);
    expect(find.text('Cancelado'), findsOneWidget);
    expect(find.text('Diagnóstico'), findsNothing);
    expect(find.text('Terminado'), findsNothing);
    expect(find.text('Recepción'), findsOneWidget);
    expect(find.text('Entrega'), findsOneWidget);
    // El actual se distingue también sin color.
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('otra fase se abre de un toque y la anterior se pliega',
      (tester) async {
    final picked = <String?>[];
    await _pump(tester,
        current: 'en_curso', onSelected: (status) => picked.add(status.id));
    await tester
        .tap(find.byKey(const ValueKey('workshop-status-phase-reception')));
    await tester.pumpAndSettle();
    expect(find.text('Diagnóstico'), findsOneWidget);
    expect(find.text('En Curso'), findsNothing);
    await tester
        .tap(find.byKey(const ValueKey('workshop-status-option-contactar')));
    expect(picked, ['contactar']);
  });

  testWidgets('un trabajo cancelado parte con todo plegado', (tester) async {
    await _pump(tester, current: 'cancelado', onSelected: (_) {});
    expect(find.text('En Curso'), findsNothing);
    expect(find.text('Diagnóstico'), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('mientras cambia no acepta otro toque', (tester) async {
    await _pump(tester, current: 'en_curso');
    await tester
        .tap(find.byKey(const ValueKey('workshop-status-option-en_pausa')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('en el teléfono cada fila mide 48 o más', (tester) async {
    await _pump(tester, current: 'en_curso', onSelected: (_) {}, touch: true);
    for (final key in [
      'workshop-status-option-en_pausa',
      'workshop-status-phase-reception',
      'workshop-status-option-cancelado',
    ]) {
      expect(tester.getSize(find.byKey(ValueKey(key))).height,
          greaterThanOrEqualTo(48),
          reason: key);
    }
  });
}
