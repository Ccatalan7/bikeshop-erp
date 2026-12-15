import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_next_step_runner.dart';

import '../support/job_phase_fixtures.dart';

// 2026-12-15: deshecha una aprobación desde las fases, «Total» seguía
// diciendo «Aprobado». La carga de la tabla partía de su copia guardada y
// pisaba la fila recién leída: la fila se relee antes de esa carga.

class _Bikeshop extends ChangeNotifier implements BikeshopService {
  _Bikeshop(this.log);

  final List<String> log;

  @override
  Future<MechanicJob?> rereadJobAfterApproval(String jobId) async {
    log.add('lee');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return MechanicJob(
      id: jobId,
      tenantId: 't',
      customerId: 'c',
      arrivalDate: DateTime.utc(2026, 12, 9),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('la fila se relee antes de recargar la pantalla', (tester) async {
    final log = <String>[];
    late BuildContext host;
    await tester.pumpWidget(
      ChangeNotifierProvider<BikeshopService>.value(
        value: _Bikeshop(log),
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
}
