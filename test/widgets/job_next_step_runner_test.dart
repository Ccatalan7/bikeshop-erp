import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_next_step_runner.dart';

import '../support/fake_job_moves.dart';
import '../support/job_phase_fixtures.dart';

// 2026-12-15: deshecha una aprobación desde las fases, «Total» seguía
// diciendo «Aprobado». La carga de la tabla partía de su copia guardada y
// pisaba la fila recién leída: la fila se relee antes de esa carga.

void main() {
  testWidgets('la fila se relee antes de recargar la pantalla', (tester) async {
    final log = <String>[];
    late BuildContext host;
    await tester.pumpWidget(
      ChangeNotifierProvider<BikeshopService>.value(
        value: FakeJobMoves(log),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(builder: (context) {
              host = context;
              return const SizedBox.shrink();
            }),
          ),
        ),
      ),
    );

    final plan = JobNextPlan.fromMap(diagnosedJson())!;
    final run = runJobNextStep(
      host,
      jobId: plan.jobId,
      jobNumber: 'PG-00001',
      plan: plan,
      option: plan.primary!,
      navigate: (route) async {
        log.add('abre $route');
        return null;
      },
      onJobUpdated: (job) => log.add('fila ${job.id}'),
      onChanged: () => log.add('recarga'),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await run;

    expect(log, [
      'abre /taller/pegas/job-1?tab=products',
      'lee',
      'fila job-1',
      'recarga',
    ]);
  });

  testWidgets('quien corre el paso puede contar ella misma en qué quedó',
      (tester) async {
    final log = <String>[];
    final bikeshop = FakeJobMoves(log);
    late BuildContext host;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BikeshopService>.value(value: bikeshop),
          ChangeNotifierProvider<JobStatusService>.value(
              value: FakeJobStatuses()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(builder: (context) {
              host = context;
              return const SizedBox.shrink();
            }),
          ),
        ),
      ),
    );
    final plan = JobNextPlan.fromMap(diagnosedJson())!;
    Future<void> Function()? back;
    void tells(JobStepTold how, String text, {Future<void> Function()? undo}) {
      log.add('${how.name}: $text');
      back = undo;
    }

    Future<bool> run({JobStepTell? tell}) => runJobNextStep(
          host,
          jobId: plan.jobId,
          jobNumber: 'PG-00001',
          plan: plan,
          option: const JobStepOption(
            step: JobStepCode.start,
            targetStatusId: 's-curso',
            targetName: 'En curso',
          ),
          approvalChannel: null,
          navigate: (_) async => null,
          tell: tell,
        );

    final told = run(tell: tells);
    await tester.pump(const Duration(milliseconds: 50));
    expect(await told, isTrue);
    // Sin el aviso al pie, que tapaba el botón con que se sigue.
    expect(find.byType(SnackBar), findsNothing);
    expect(log.where((line) => line != 'lee'),
        ['pasa a s-curso', 'done: En curso']);

    final undone = back!();
    await tester.pump(const Duration(milliseconds: 50));
    await undone;
    expect(log.where((line) => line != 'lee').last, 'pasa a s-antes');

    bikeshop.fails = true;
    log.clear();
    final failed = run(tell: tells);
    await tester.pump(const Duration(milliseconds: 50));
    expect(await failed, isFalse);
    expect(log.where((line) => line != 'lee').single, startsWith('problem: '));
    expect(find.byType(SnackBar), findsNothing);

    // Sin nadie que lo cuente, el aviso de siempre.
    bikeshop.fails = false;
    final usual = run();
    await tester.pump(const Duration(milliseconds: 50));
    expect(await usual, isTrue);
    await tester.pump();
    expect(find.textContaining('PG-00001 · En curso'), findsOneWidget);
    expect(find.text('Deshacer'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 11));
  });
}
