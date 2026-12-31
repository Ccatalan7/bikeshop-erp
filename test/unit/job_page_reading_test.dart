import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_page_reading.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/models/workshop_operation_metrics.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_stock.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';

import '../support/job_page_samples.dart';

void main() {
  JobPageReading read(
    Map<String, Object?> plan, {
    Map<String, Object?>? job,
    List<Object?> approvals = const [],
    Map<String, JobLineStock> stock = const {},
    Map<String, Object?>? parts,
    List<QuickReviewTask> reviews = const [],
  }) =>
      JobPageReading(
        glance: JobGlance.fromMap(job ?? jobPageRow())!,
        now: jobPageNow,
        plan: JobNextPlan.fromMap(plan),
        approvals: JobLineApprovals.fromRows(approvals),
        stock: stock,
        parts: JobParts.fromMap(parts),
        reviews: reviews,
      );

  Map<String, JobLineStock> none(String line) => {
        line: JobLineStock.fromMap(
            {'item_id': line, 'quantity': 1, 'on_hand': 0, 'available': 0})!,
      };

  group('Cuánto', () {
    test('un presupuesto sin aprobar se llama presupuesto', () {
      final sum = read(jobPagePlan(
        stage: 'con_cliente',
        facts: {'workflow_kind': 'quotation'},
      )).sum!;
      expect((sum.label, sum.amount), ('Presupuesto', 51000));
      expect(sum.before, isEmpty);
    });

    test('en el taller manda el total, y lo que se debe va en la cuenta', () {
      final job = read(jobPagePlan(paid: 20000));
      expect((job.sum!.label, job.sum!.amount), ('Total', 51000));
      expect(job.sum!.before, isEmpty);
      expect(job.account!.value, r'Debe $31.000');
      expect(job.account!.warns, isFalse);
      expect(job.account!.facts.map((fact) => fact.value),
          [r'$51.000', r'$20.000', r'$31.000']);
    });

    test('terminada, lo que falta por pagar, con lo que ya pagó', () {
      final job = read(jobPagePlan(stage: 'para_retirar', paid: 20000));
      expect((job.sum!.label, job.sum!.amount), ('Por pagar', 31000));
      expect(job.sum!.before, [
        (label: 'Total', amount: r'$51.000'),
        (label: 'Pagó', amount: r'−$20.000'),
      ]);
      expect(job.account!.warns, isTrue);
    });

    test('pagada lo dice una vez y no pide nada', () {
      final job = read(jobPagePlan(stage: 'para_retirar', paid: 51000));
      expect((job.sum!.label, job.sum!.amount), ('Pagado', 51000));
      expect(job.account!.value, 'Pagada');
      expect(job.account!.warns, isFalse);
    });

    test('las líneas y el total siempre cuadran a la vista', () {
      expect(read(jobPagePlan(total: 46000)).sum!.before,
          [(label: 'Descuento', amount: r'−$5.000')]);
      expect(read(jobPagePlan(total: 53000)).sum!.before,
          [(label: 'Ajuste', amount: r'$2.000')]);
    });

    test('una garantía no cobra', () {
      final sum = read(jobPagePlan(facts: {'covered_warranty': true})).sum!;
      expect((sum.label, sum.amount), ('Garantía', 0));
    });

    test('sin líneas ni monto no hay total', () {
      expect(read(jobPagePlan(total: 0), job: jobPageRow(lines: const [])).sum,
          isNull);
    });
  });

  group('Cada línea dice lo que la espera', () {
    String? detail(JobPageReading job, String id) => job.groups
        .expand((group) => group.lines)
        .singleWhere((line) => line.line.id == id)
        .detail;
    List<JobPageMark> marks(JobPageReading job, String id) => job.groups
        .expand((group) => group.lines)
        .singleWhere((line) => line.line.id == id)
        .marks;

    test('el lado, lo que se contestó y a cuánto cada uno', () {
      final job = read(jobPagePlan());
      expect(detail(job, 'l-rueda'), 'Atrás · 29" · Retiro de óxido');
      expect(detail(job, 'l-pastillas'), r'$8.000 c/u');
    });

    test('su repuesto, desde que falta hasta que llega', () {
      JobPageMark mark(Map<String, Object?> part) =>
          marks(read(jobPagePlan(), parts: jobPageParts(part)), 'l-pastillas')
              .single;
      expect(mark({'step': 'missing'}), (text: 'Por pedir', warns: true));
      expect(
          mark({
            'step': 'ordered',
            'order': {'asked_at': '2026-12-28T15:00:00Z', 'on': '2027-01-02'},
          }),
          (text: 'Pedido · llega el sáb 2', warns: false));
      expect(
          mark({
            'step': 'coming',
            'order': {
              'asked_at': '2026-12-20T15:00:00Z',
              'on': '2026-12-28',
              'late_days': 2,
            },
          }),
          (text: 'En camino · atrasado 2 días', warns: true));
      expect(
          mark({
            'step': 'arrived',
            'order': {'asked_at': '2026-12-20T15:00:00Z'},
          }),
          (text: 'Llegó la caja', warns: false));
    });

    test('sin stock avisa sólo mientras le falta ponerlo', () {
      final stock = none('l-pastillas');
      expect(marks(read(jobPagePlan(), stock: stock), 'l-pastillas'),
          [(text: 'Sin stock', warns: true)]);
      // Con la factura puesta o el trabajo terminado, lo suyo ya salió.
      expect(marks(read(jobPagePlan(paid: 51000), stock: stock), 'l-pastillas'),
          isEmpty);
      expect(
          marks(read(jobPagePlan(stage: 'para_retirar'), stock: stock),
              'l-pastillas'),
          isEmpty);
    });

    test('por aprobar, mientras el cambio siga pendiente', () {
      const pending = [
        {'item_id': 'l-pastillas', 'state': 'pending', 'product_name': 'x'},
      ];
      expect(
          marks(
              read(
                jobPagePlan(missing: const [
                  {'code': 'change', 'amount': 16000},
                ]),
                approvals: pending,
              ),
              'l-pastillas'),
          [(text: 'Por aprobar', warns: true)]);
      // La pagó: ya no hay un sí que esperar.
      expect(
          marks(read(jobPagePlan(paid: 51000), approvals: pending),
              'l-pastillas'),
          isEmpty);
    });
  });

  test('lo que falta no repite lo que dice el botón', () {
    List<String> missing(String step, String stage) => read(jobPagePlan(
          stage: stage,
          steps: [step],
          missing: const [
            {'code': 'approval', 'amount': 51000},
            {'code': 'balance', 'amount': 31000},
          ],
        )).missing;
    expect(missing('approve', 'con_cliente'), isEmpty);
    expect(missing('collect', 'para_retirar'), ['Falta aprobación']);
    // Lo que se debe de una que sigue en el taller está en la cuenta.
    expect(missing('finish', 'taller'), ['Falta aprobación']);
    expect(missing('back_to_workshop', 'para_retirar'),
        ['Falta aprobación', r'$31.000 por cobrar']);
  });

  test('lo que aceptó por el chat se cuenta, no se repite', () {
    final extra = read(jobPagePlan(accepted: {
      'id': 'a-1',
      'names': ['NEUMATICO 29X2.25 C/U', 'NEUMATICO 29X2.25 C/U'],
      'amount': 24000,
    })).accepted!;
    expect(extra.title, endsWith('×2'));
    expect(extra.detail, r'Aceptó por el chat · +$24.000');
  });

  test('el diagnóstico dice cuánto falta mirar', () {
    QuickReviewTask task(int missing) => QuickReviewTask(
          jobId: 'j-1',
          jobBikeId: 'b-1',
          bikeName: 'Oxford Orion',
          missing: missing,
          total: 8,
          arrivedAt: jobPageNow,
        );
    expect(read(jobPagePlan(), reviews: [task(8)]).diagnosis!.value,
        'Sin revisar');
    expect(read(jobPagePlan(), reviews: [task(3)]).diagnosis!.value,
        'Faltan 3 de 8');
    expect(
        read(jobPagePlan(), job: jobPageRow(reviewedAt: '2026-12-29T18:00:00Z'))
            .diagnosis!
            .value,
        'Revisada el mar 29');
    expect(read(jobPagePlan(), job: jobPageRow(bike: null)).diagnosis, isNull);
  });

  test('de varias bicis, cada grupo dice cuál es', () {
    final job = read(jobPagePlan(), job: jobPageRow(second: true));
    expect(job.groups.map((group) => group.title),
        ['Oxford Orion', 'Trek Marlin 5']);
    expect(read(jobPagePlan()).groups.single.title, isNull);
  });

  test('la historia, lo último primero y sin lo deducido', () {
    JobStageEvent event(String kind, String at,
            {String source = 'medido', String? channel}) =>
        JobStageEvent.fromJson(
            {'kind': kind, 'at': at, 'source': source, 'channel': channel});
    expect(
        jobPageHistory([
          event('recibida', '2026-12-28T15:42:00Z'),
          event('aprobado', '2026-12-28T21:03:00Z', channel: 'whatsapp_button'),
          event('inicio', '2026-12-29T13:30:00Z', source: 'inferido'),
          event('lista', '2026-12-30T20:16:00Z'),
        ], now: jobPageNow),
        [
          (label: 'Terminado', value: 'ayer, 17:16'),
          (label: 'Aprobado por WhatsApp', value: 'el lun 28, 18:03'),
          (label: 'Recibida', value: 'el lun 28, 12:42'),
        ]);
  });

  test('desde cuándo está en el taller', () {
    expect(read(jobPagePlan()).age, 'hace 8 días');
    expect(
        read(jobPagePlan(), job: jobPageRow(arrived: '2026-12-31T14:00:00Z'))
            .age,
        'llegó hoy');
  });
}
