import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_stage_move_reason_panel.dart';

// B4.2: la hoja del motivo, como en el lienzo. Un toque en el motivo, la nota
// si hace falta, y el cambio.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    JobStageMoveKind kind = JobStageMoveKind.back,
    bool busy = false,
    ValueChanged<JobStageMoveReason>? onConfirm,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: JobStageMoveReasonPanel(
              kind: kind,
              statusName: kind == JobStageMoveKind.cancellation
                  ? 'CANCELADO'
                  : 'REPUESTOS',
              fromStage: JobStage.readyForPickup,
              toStage: kind == JobStageMoveKind.cancellation
                  ? JobStage.closed
                  : JobStage.workshop,
              busy: busy,
              onConfirm: onConfirm ?? (_) {},
            ),
          ),
        ),
      ),
    );
  }

  FilledButton confirmButton(WidgetTester tester) =>
      tester.widget<FilledButton>(
        find.byKey(const ValueKey('job-stage-move-reason-confirm')),
      );

  testWidgets('volver atrás: etapas, cinco motivos y el botón espera uno',
      (tester) async {
    JobStageMoveReason? sent;
    await pump(tester, onConfirm: (reason) => sent = reason);

    expect(find.text('Para retirar'), findsOneWidget);
    expect(find.text('En el taller'), findsOneWidget);
    expect(find.text('MOTIVO'), findsOneWidget);
    for (final label in [
      'Trabajo pendiente',
      'Pedido del cliente',
      'Reclamo',
      'Marcado por error',
      'Otro',
    ]) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
    }
    expect(find.text('No aprobó'), findsNothing);
    expect(find.text('Volver a REPUESTOS'), findsOneWidget);
    expect(confirmButton(tester).onPressed, isNull);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Reclamo'));
    await tester.pump();
    expect(confirmButton(tester).onPressed, isNotNull);

    await tester.enterText(
      find.byKey(const ValueKey('job-stage-move-reason-note')),
      ' Pedal izquierdo cambiado ',
    );
    await tester
        .tap(find.byKey(const ValueKey('job-stage-move-reason-confirm')));
    await tester.pump();

    expect(sent?.code, JobStageMoveReasonCode.complaint);
    expect(sent?.note, 'Pedal izquierdo cambiado');
  });

  testWidgets('cancelar: sus cuatro motivos y su título', (tester) async {
    await pump(tester, kind: JobStageMoveKind.cancellation);

    for (final label in [
      'No aprobó',
      'Duplicado',
      'Marcado por error',
      'Otro'
    ]) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
    }
    expect(find.text('Trabajo pendiente'), findsNothing);
    expect(find.text('Pasar a CANCELADO'), findsOneWidget);
  });

  testWidgets('con el cambio en camino no se vuelve a mandar', (tester) async {
    var sends = 0;
    await pump(tester, busy: true, onConfirm: (_) => sends++);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Otro'));
    await tester.pump();
    expect(confirmButton(tester).onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(sends, 0);
  });

  test('los títulos de cada clase de cambio', () {
    expect(
      jobStageMoveTitle(JobStageMoveKind.back, 'REPUESTOS'),
      'Volver a REPUESTOS',
    );
    expect(
      jobStageMoveTitle(JobStageMoveKind.reopening, 'EN CURSO'),
      'Reabrir en EN CURSO',
    );
    expect(
      jobStageMoveTitle(JobStageMoveKind.cancellation, 'CANCELADO'),
      'Pasar a CANCELADO',
    );
  });
}
