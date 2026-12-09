import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_undo_snackbar.dart';

// B4.2: «Estado: X · Deshacer» después de cambiar el estado, como en el
// lienzo. Sin la fila del registro queda sólo el estado.
void main() {
  final job = MechanicJob(
    id: 'job-1',
    tenantId: 'tenant-1',
    customerId: 'customer-1',
    statusId: 'status-repuestos',
    status: JobStatus.enCurso,
  );

  Future<void> show(
    WidgetTester tester,
    JobStatusChange change,
    Future<void> Function() onUndo,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showJobStatusChangedSnackBar(
                context,
                change: change,
                statusName: 'REPUESTOS',
                onUndo: onUndo,
              ),
              child: const Text('cambiar'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('cambiar'));
    await tester.pumpAndSettle();
  }

  testWidgets('con la fila del registro ofrece Deshacer', (tester) async {
    var undos = 0;
    await show(
      tester,
      JobStatusChange(
        job: job,
        changed: true,
        transitionId: 'transition-9',
        fromStatusId: 'status-terminado',
      ),
      () async => undos++,
    );

    expect(find.text('Estado: REPUESTOS'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await tester.pump();
    expect(undos, 1);
  });

  testWidgets('sin la fila del registro sólo dice el estado', (tester) async {
    await show(
      tester,
      JobStatusChange(job: job, changed: true, fromStatusId: 'status-x'),
      () async {},
    );

    expect(find.text('Estado: REPUESTOS'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('la franja se va sola', (tester) async {
    await show(
      tester,
      JobStatusChange(
        job: job,
        changed: true,
        transitionId: 'transition-9',
        fromStatusId: 'status-terminado',
      ),
      () async {},
    );

    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('Estado: REPUESTOS'), findsNothing);
  });

  test('el aviso de un deshacer vencido', () {
    expect(
      const JobStatusUndoExpired().toString(),
      'No se deshizo · hubo otro cambio o pasaron 10 min',
    );
  });
}
