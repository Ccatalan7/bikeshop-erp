import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_page_reading.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_works.dart';
import 'package:vinabike_erp/modules/bikeshop/models/workshop_operation_metrics.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_stock.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';

import '../support/fake_job_parts_gateway.dart' show partHeard;
import '../support/job_page_samples.dart';

void main() {
  JobPageReading read(
    Map<String, Object?> plan, {
    Map<String, Object?>? job,
    List<Object?> approvals = const [],
    Map<String, JobLineStock> stock = const {},
    Map<String, Object?>? parts,
    List<QuickReviewTask> reviews = const [],
    bool isAhead = false,
  }) =>
      JobPageReading(
        glance: JobGlance.fromMap(job ?? jobPageRow())!,
        now: jobPageNow,
        plan: JobNextPlan.fromMap(plan),
        approvals: JobLineApprovals.fromRows(approvals),
        stock: stock,
        parts: JobParts.fromMap(parts),
        reviews: reviews,
        isAhead: isAhead,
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

    test('mientras se cambian las líneas, suma lo que se ve', () {
      final job = {...jobPageRow(), 'discount_amount': 1000};
      final plan = jobPagePlan(total: 40000);
      final ahead = read(plan, job: job, isAhead: true).sum!;
      expect((ahead.label, ahead.amount), ('Total', 50000));
      expect(ahead.before, [(label: 'Descuento', amount: r'−$1.000')],
          reason: 'no un «Ajuste» con lo que el plan todavía no sabe');
      expect(read(plan, job: job).sum!.amount, 40000);
      final done = jobPagePlan(stage: 'para_retirar', total: 40000);
      final sum = read(done, job: job, isAhead: true).sum!;
      expect((sum.label, sum.amount), ('Por pagar', 50000));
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
      expect(detail(job, 'l-rueda'), 'Atrás · aro 29" · retiro de óxido');
      expect(detail(job, 'l-pastillas'), r'$8.000 c/u');
    });

    test('lo contestado en una línea de antes se lee como en una de hoy', () {
      final line = JobGlanceLine.fromMap(const {
        'id': 'l-1',
        'product_name': 'LIMPIEZA DE CADENA',
        'item_type': 'service',
        'notes': 'Tipo de lubricante: Húmedo (lluvia / barro) · Desgaste de la '
            'cadena: Muy desgastada (> 0.75%) - cambiar ahora',
        'service_configuration_data': {
          'lube_type': 'wet',
          'chain_wear': 'replace',
        },
      })!;
      expect(JobPageLine(line: line, why: 'Muy gastada').detail,
          'Lubricante húmedo · cadena muy gastada');
    });

    test('lo que se vio no se repite si ya está en lo contestado', () {
      String? said(String why, List<String> answers) => JobPageLine(
            line: JobGlanceLine(
              id: 'l',
              name: 'Mantención de cambio',
              quantity: 1,
              amount: 8000,
              isService: true,
              answers: answers,
            ),
            why: why,
          ).detail;
      const stiff = ['Desviadores: trasero', 'Piolas y fundas: duras'];
      expect(said('Piola dura', stiff),
          'Desviador trasero · piolas y fundas duras');
      expect(said('Salta', stiff),
          'Salta · desviador trasero · piolas y fundas duras');
    });

    test('su repuesto, desde que falta hasta que llega', () {
      JobPageMark mark(Map<String, Object?> part) =>
          marks(read(jobPagePlan(), parts: jobPageParts(part)), 'l-pastillas')
              .single;
      expect(mark({'step': 'missing'}), (text: 'Por pedir', warns: true));
      expect(mark({'step': 'missing', 'heard': partHeard()}),
          (text: 'Pedido por confirmar', warns: true));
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

  group('Qué se puede cambiar', () {
    Map<String, Object?> billed(String status, {double paid = 0}) =>
        jobPagePlan(facts: {
          'invoice': {
            'number': 'FV-00001',
            'status': status,
            'total': 51000,
            'paid': paid,
          },
        });
    Map<String, Object?> quoted(String status) => jobPagePlan(facts: {
          'workflow_kind': 'quotation',
          'quotation_status': status,
        });

    test('con la factura en borrador o anulada, todo', () {
      for (final status in ['draft', 'borrador', 'cancelled', 'sent']) {
        expect(read(billed(status)).canEdit, isTrue, reason: status);
      }
    });

    test('confirmada o con pagos, se corrige desde ella', () {
      expect(read(billed('confirmed')).lock,
          (text: 'Factura FV-00001 confirmada', byInvoice: true));
      expect(read(billed('paid', paid: 51000)).lock,
          (text: 'Factura FV-00001 con pagos', byInvoice: true));
      expect(read(billed('draft', paid: 1000)).canEdit, isFalse,
          reason: 'un abono también la protege');
    });

    test('un presupuesto aprobado se cambia; el rechazado y el vencido, no',
        () {
      expect(read(quoted('pending')).canEdit, isTrue);
      expect(read(quoted('approved')).canEdit, isTrue);
      expect(read(quoted('rejected')).lock!.text, 'Presupuesto rechazado');
      expect(read(quoted('expired')).lock!.text, 'Presupuesto vencido');
    });

    test('sin el plan todavía no se sabe', () {
      final job = JobPageReading(
          glance: JobGlance.fromMap(jobPageRow())!, now: jobPageNow);
      expect((job.canEdit, job.lock), (false, null));
    });

    test('«El cliente no quiso», sólo de un presupuesto y sin aprobar', () {
      final rows = [
        for (final (id, state) in const [
          ('l-rueda', 'approved'),
          ('l-pastillas', 'changed'),
          ('l-maza', 'pending'),
        ])
          {'item_id': id, 'state': state, 'product_name': id},
      ];
      final job = read(quoted('approved'), approvals: rows);
      expect(job.canDecline('l-rueda'), isFalse);
      expect(job.canDecline('l-pastillas'), isFalse);
      expect(job.canDecline('l-maza'), isTrue);
      expect(job.canDecline('recién agregada'), isTrue);
      expect(read(jobPagePlan()).canDecline('l-maza'), isFalse);
      expect(read(quoted('rejected')).canDecline('l-maza'), isFalse);
    });

    test('una venta sólo lleva productos', () {
      expect(read(jobPagePlan()).takesOnlyParts, isFalse);
      expect(read(jobPagePlan(facts: {'workflow_kind': 'sale'})).takesOnlyParts,
          isTrue);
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
    String said(JobPageReading job) => job.diagnosisOf(job.bikes.single).value;
    expect(said(read(jobPagePlan(), reviews: [task(8)])), 'Sin revisar');
    expect(said(read(jobPagePlan(), reviews: [task(3)])), 'Faltan 3 de 8');
    expect(said(read(jobPagePlan(), reviews: [task(1)])), 'Falta 1 de 8');
    expect(
        said(read(jobPagePlan(),
            job: jobPageRow(reviewedAt: '2026-12-29T18:00:00Z'))),
        'Revisada el mar 29');
    expect(read(jobPagePlan(), job: jobPageRow(bike: null)).bikes, isEmpty);
  });

  test('de varias bicis, cada grupo dice cuál es', () {
    final job = read(jobPagePlan(), job: jobPageRow(second: true));
    expect(job.groups.map((group) => group.title),
        ['Oxford Orion', 'Trek Marlin 5']);
    expect(read(jobPagePlan()).groups.single.title, isNull);
  });

  group('El presupuesto en grupos', () {
    final quote = jobPagePlan(facts: const {
      'workflow_kind': 'quotation',
      'quotation_status': 'pending',
    });
    JobPageReading grouped(Map<String, String> needs,
            {Map<String, Object?>? plan}) =>
        JobPageReading(
          glance: JobGlance.fromMap(jobPageRow())!,
          now: jobPageNow,
          plan: JobNextPlan.fromMap(plan ?? quote),
          works: JobQuoteWorks.fromMap({
            'works': [
              for (final (index, MapEntry(:key, :value))
                  in needs.entries.indexed)
                {'n': index + 1, 'line_id': key, 'need': value},
            ],
          }),
        );
    List<String> read(JobPageReading job) => [
          for (final section in job.groups.single.sections) ...[
            if (section.need case final need?) need.label,
            for (final line in section.items.whereType<JobPageLine>())
              '${line.line.id} ${line.isIn}',
          ],
        ];

    test('en el orden que dice la base', () {
      expect(
          read(grouped({
            'l-maza': 'vital',
            'l-pastillas': 'later',
            'l-rueda': 'later',
          })),
          [
            'Lo que pidió',
            'l-maza true',
            'Puede esperar',
            'l-pastillas true',
            'l-rueda true',
          ]);
    });

    test('lo que la base todavía no conoce no arma grupos por su cuenta', () {
      expect(read(grouped({'l-maza': 'vital', 'l-rueda': 'vital'})),
          ['l-rueda null', 'l-pastillas null', 'l-maza null']);
      // Y si los hay, va con lo recomendado, al final.
      expect(read(grouped({'l-maza': 'vital', 'l-rueda': 'soon'})), [
        'Lo que pidió',
        'l-maza true',
        'Recomendado',
        'l-rueda true',
        'l-pastillas true',
      ]);
    });

    test('aprobado, o si no es un presupuesto, la lista es una sola', () {
      final needs = {'l-maza': 'vital', 'l-rueda': 'later'};
      for (final facts in [
        {'workflow_kind': 'quotation', 'quotation_status': 'approved'},
        {'workflow_kind': 'service'},
      ]) {
        expect(read(grouped(needs, plan: jobPagePlan(facts: facts))),
            ['l-rueda null', 'l-pastillas null', 'l-maza null']);
      }
    });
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
