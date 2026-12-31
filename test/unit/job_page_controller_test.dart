import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_glance_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_edits.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_lines_editor.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_page_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';

import '../support/fake_job_glance_gateway.dart';
import '../support/fake_job_lines_gateway.dart';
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
    JobGlanceService? read,
    JobLinesEditor? lines,
  }) {
    final page = JobPageController(
      'j-1',
      glances: read ?? JobGlanceService(gateway: glances),
      lines: lines,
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

  // Su botón guarda el lugar sólo mientras la base no contesta (2026-12-31).
  test('lo que sigue viene en camino hasta que la base contesta', () async {
    final page = open();
    final coming = <bool>[];
    page.addListener(() {
      if (page.reading case final job?) coming.add(job.isStepComing);
    });
    await page.load();
    expect(coming.first, isTrue);
    // Contestó que no sigue nada: el lugar se suelta.
    expect(page.reading!.isStepComing, isFalse);
    steps.debugApply(plan(jobPagePlan()));
    expect(page.reading!.isStepComing, isFalse);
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

  group('las líneas se cambian sobre lo leído', () {
    late FakeJobLinesGateway base;

    /// La página y lo que se guarda miran la misma base.
    JobPageController editing({JobGlanceService? read}) {
      base = FakeJobLinesGateway([
        for (final row in jobPageRow()['items'] as List) row
      ].map((row) => jobLine(row['id'] as String,
          name: row['product_name'] as String,
          price: (row['unit_price'] as int).toDouble(),
          quantity: (row['quantity'] as int).toDouble())));
      void sync() => glances.rows = [
            {
              ...jobPageRow(),
              'items': [
                for (final row in base.rows)
                  {...row.toJson(), 'updated_at': row.version},
              ],
            },
          ];
      sync();
      final lines = JobLinesEditor('j-1', base);
      final page = open(lines: lines, read: read);
      final reread = lines.onSaved!;
      lines.onSaved = () {
        sync();
        return reread();
      };
      return page;
    }

    test('la suma cambia al tiro y, guardado, todo se relee una vez', () async {
      final page = editing();
      await page.load();
      steps.debugApply(plan(jobPagePlan()));
      await pumpEventQueue();
      final asked = glances.asked.length;
      page.lines!.edit('l-maza', (line) => jobLineWith(line, unitPrice: 14000));
      expect(page.reading!.sum!.amount, 52000);
      expect(page.reading!.sum!.before, isEmpty);
      page.lines!.commit();
      expect(await page.lines!.settle(), isTrue);
      expect(base.row('l-maza').unitPrice, 14000);
      expect(glances.asked.length, asked + 1);
      expect(page.reading!.isAhead, isFalse);
      expect(
          page.reading!.glance.lines
              .singleWhere((line) => line.id == 'l-maza')
              .amount,
          14000);
    });

    test('con lo que ya leyó la lista se puede tocar antes de releer',
        () async {
      final read = JobGlanceService(gateway: glances);
      editing(read: read);
      await read.load('j-1');
      final page = editing(read: read);
      expect(page.lines!.lineOf('l-maza')!.unitPrice, 13000);
    });

    test('una lectura que venía en camino no devuelve lo viejo', () async {
      final page = editing();
      await page.load();
      final late = glances.hold = Completer<void>();
      final reading = page.load();
      page.lines!
          .change('l-maza', (line) => jobLineWith(line, unitPrice: 14000));
      await pumpEventQueue();
      expect(base.row('l-maza').unitPrice, 14000);
      late.complete();
      glances.hold = null;
      await reading;
      await pumpEventQueue();
      expect(
          page.reading!.glance.lines
              .singleWhere((line) => line.id == 'l-maza')
              .amount,
          14000);
      expect(page.reading!.isAhead, isFalse);
    });

    test('al cerrarla se guarda lo que faltaba y nadie más escucha', () async {
      base = FakeJobLinesGateway([jobLine('a', price: 1000)]);
      glances.rows = [
        {
          ...jobPageRow(),
          'items': [
            for (final row in base.rows)
              {...row.toJson(), 'updated_at': row.version},
          ],
        },
      ];
      final page = JobPageController(
        'j-1',
        glances: JobGlanceService(gateway: glances),
        steps: steps,
        parts: JobPartsService(gateway: const _Parts()),
        approvals: (_) async => JobLineApprovals.empty,
        reviews: () async => const [],
        photos: (_) async => const [],
        lines: JobLinesEditor('j-1', base),
      );
      await page.load();
      page.lines!.edit('a', (line) => jobLineWith(line, unitPrice: 1500));
      page.dispose();
      await pumpEventQueue();
      expect(base.row('a').unitPrice, 1500);
    });
  });
}
