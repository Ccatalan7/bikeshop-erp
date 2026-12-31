import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_glance_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_page_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';

import '../support/fake_job_glance_gateway.dart';
import '../support/job_page_samples.dart';

class _Parts extends JobPartsGateway {
  const _Parts();

  @override
  Future<JobPartsRead?> load([List<String>? jobIds]) async =>
      JobPartsRead(jobs: [
        JobParts.fromMap(jobPageParts({'step': 'missing'}))!,
      ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final steps = JobNextStepService.shared;

  JobNextStepsRead plan(Map<String, Object?> job) => JobNextStepsRead.fromMap({
        'mode': 'on',
        'jobs': [job],
      })!;

  late FakeJobGlanceGateway glances;
  setUp(() {
    glances = FakeJobGlanceGateway([jobPageRow()]);
    addTearDown(steps.clear);
  });

  JobPageController open({
    Future<JobLineApprovals> Function(String)? approvals,
    Future<List<BikePhotoSet>> Function(String)? photos,
  }) {
    final page = JobPageController(
      'j-1',
      glances: JobGlanceService(gateway: glances),
      steps: steps,
      parts: JobPartsService(gateway: const _Parts()),
      approvals: approvals ?? (_) async => JobLineApprovals.empty,
      reviews: () async => const [],
      photos: photos ?? (_) async => const [],
      clock: () => jobPageNow,
    );
    addTearDown(page.dispose);
    return page;
  }

  test('junta lo que cada parte lee por su lado', () async {
    final page = open(
      photos: (_) async => [
        BikePhotoSet(id: 's-1', at: jobPageNow, shots: BikeShot.values),
      ],
    );
    expect(page.reading, isNull);
    await page.load();
    steps.debugApply(plan(jobPagePlan(paid: 20000)));
    final job = page.reading!;
    expect(job.glance.customer!.name, 'Camila Prueba');
    expect(job.account!.value, r'Debe $31.000');
    expect(
        job.groups.single.lines
            .singleWhere((line) => line.line.id == 'l-pastillas')
            .marks
            .single
            .text,
        'Por pedir');
    expect(page.photoCounts['bici-1'], BikeShot.values.length);
  });

  test('una parte que falla no esconde las demás', () async {
    final page = open(
      approvals: (_) async => throw StateError('sin red'),
      photos: (_) async => throw StateError('sin red'),
    );
    await page.load();
    expect(page.reading!.groups.single.lines, hasLength(3));
    expect(page.hasFailed, isFalse);
  });

  test('sin el trabajo lo dice, y al reintentar vuelve', () async {
    glances.error = StateError('sin red');
    final page = open();
    await page.load();
    expect((page.reading, page.hasFailed), (null, true));
    glances.error = null;
    await page.load();
    expect((page.reading == null, page.hasFailed), (false, false));
  });

  test('otro equipo lo mueve: las líneas se leen de nuevo', () async {
    final page = open();
    await page.load();
    final before = glances.asked.length;
    glances.rows = [
      jobPageRow(lines: [
        {
          'id': 'l-nueva',
          'item_type': 'service',
          'service_product_id': 's-9',
          'product_name': 'Limpieza de transmisión',
          'quantity': 1,
          'total_price': 5000,
          'created_at': '2026-12-31T14:00:00Z',
        },
      ]),
    ];
    steps.debugApply(plan(jobPagePlan(stage: 'para_retirar')));
    await pumpEventQueue();
    expect(glances.asked.length, before + 1);
    expect(page.reading!.glance.lines.single.id, 'l-nueva');
  });
}
