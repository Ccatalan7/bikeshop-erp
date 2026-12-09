import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_stage_indicator.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

// B4.2: la columna «Etapa» de la tabla, en vez de «Flujo».

Future<void> _pump(
  WidgetTester tester,
  JobStage? stage, {
  Brightness brightness = Brightness.light,
}) =>
    tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      home: Scaffold(
        body: Center(
          // El ancho de la columna menos su relleno.
          child: SizedBox(width: 116, child: JobStageIndicator(stage: stage)),
        ),
      ),
    ));

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('cada etapa cabe en la columna, ${brightness.name}',
        (tester) async {
      for (final stage in JobStage.values) {
        await _pump(tester, stage, brightness: brightness);
        expect(tester.takeException(), isNull, reason: stage.label);
        expect(find.text(stage.label), findsOneWidget);
      }
    });
  }

  testWidgets('los tramos se llenan hasta la etapa actual', (tester) async {
    await _pump(tester, JobStage.workshop);
    for (var i = 0; i < JobStage.values.length; i++) {
      expect(
        find.byKey(ValueKey('job-stage-step-$i-${i <= 2}')),
        findsOneWidget,
        reason: 'tramo $i',
      );
    }
    expect(
      find.bySemanticsLabel('Etapa En el taller, 3 de 5'),
      findsOneWidget,
    );
  });

  testWidgets('un estado sin etapa lo dice, sin tramos llenos',
      (tester) async {
    await _pump(tester, null);
    expect(find.text('Sin etapa'), findsOneWidget);
    for (var i = 0; i < JobStage.values.length; i++) {
      expect(find.byKey(ValueKey('job-stage-step-$i-false')), findsOneWidget);
    }
  });
}
