import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase_facts.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';

import '../support/job_phase_fixtures.dart';

// El siguiente paso de un trabajo (flujo del trabajo, bloque 1, y las fases,
// 20261215100000): la forma en que la app lee el plan de la base. Qué paso
// sigue lo decide la base (`mechanic_job_next_step_codes`, probada en
// supabase/tests/job_next_step.sql); cómo se ve, `job_phase.dart`.

JobNextPlan _plan(Map<String, dynamic> json) => JobNextPlan.fromMap(json)!;

void main() {
  group('el plan de la base', () {
    test('el primero es el que sigue, y cada uno trae su estado', () {
      final plan = _plan(queuedWithoutApprovalJson());
      expect(plan.primary!.step, JobStepCode.approve);
      expect(plan.steps.map((option) => option.step),
          [JobStepCode.approve, JobStepCode.start, JobStepCode.finish]);
      expect(plan.optionFor(JobStepCode.start)!.targetStatusId, 's-cur');
      expect(plan.optionFor(JobStepCode.deliver), isNull);
      expect(plan.statusId, 'status-COMENZAR');
      expect(plan.needsApproval, isTrue);
      expect(plan.canMessage, isTrue);
      expect(plan.total, 47000);
    });

    test('un paso que esta app no conoce no se muestra', () {
      final plan = _plan({
        ...diagnosedJson(),
        'steps': [
          {'code': 'teleport'},
          {'code': 'finish', 'target_status_id': 's-ter'},
        ],
      });
      expect(plan.steps.map((option) => option.step), [JobStepCode.finish]);
    });

    test('el monto llega como número o como texto', () {
      final plan = _plan({
        ...inProgressJson(),
        'total': '161000.00',
        'approved_total': '149000.00',
      });
      expect(plan.total, 161000);
      expect(plan.changeAmount, 12000);
    });

    test('lo que se puede deshacer trae cuánto queda y qué vuelve', () {
      final now = DateTime(2026, 12, 21, 18, 30);
      final undo = JobMoveUndo.fromMap({
        'transition_id': 'fila-9',
        'status_id': 's-cur',
        'expires_in': 540,
        'bikes': {'b1': 's-pen', 'b2': null},
        'returns': ['approval', 'algo_nuevo', 'invoice_draft'],
      }, now: now)!;
      expect(undo.transitionId, 'fila-9');
      expect(undo.statusId, 's-cur');
      expect(undo.until, DateTime(2026, 12, 21, 18, 39));
      expect(undo.bikes, {'b1': 's-pen'});
      // En el orden en que se dicen, y sin lo que esta app no conoce.
      expect(
          undo.returns, [JobUndoReturn.invoiceToDraft, JobUndoReturn.approval]);
    });

    test('sin tiempo, sin llave o sin la lectura no hay qué deshacer', () {
      for (final raw in [
        null,
        'x',
        {'status_id': 's', 'expires_in': 60},
        {'transition_id': 't', 'expires_in': 60},
        {'transition_id': 't', 'status_id': 's'},
        {'transition_id': 't', 'status_id': 's', 'expires_in': 0},
      ]) {
        expect(JobMoveUndo.fromMap(raw), isNull, reason: '$raw');
      }
      final plan = _plan({
        ...inProgressJson(),
        'undo': {'transition_id': 't', 'status_id': 's', 'expires_in': 60},
      });
      final now = DateTime.now();
      expect(plan.undoAt(now), isNotNull);
      expect(plan.undoAt(now.add(const Duration(seconds: 61))), isNull);
      expect(_plan(inProgressJson()).undoAt(now), isNull);
    });

    test('sin trabajos ni modo conocido, queda en sombra', () {
      final read = JobNextStepsRead.fromMap({'mode': 'raro'})!;
      expect(read.mode, JobNextStepMode.shadow);
      expect(read.plans, isEmpty);
      expect(read.targets, isEmpty);
      expect(jobPhaseRead([diagnosedJson()]).plans.keys, ['job-1']);
    });

    test('trae a qué estado lleva cada paso, también los de otra fase', () {
      final targets = jobPhaseRead(const []).targets;
      expect(targets[JobStepCode.deliver]!.code, 'ENTREGADO');
      expect(targets[JobStepCode.toWorkshop]!.statusId, 's-com');
      // Sin estado en el catálogo del taller, no se ofrece.
      expect(
          JobStepTarget.mapFrom({
            'start': {'code': 'EN_CURSO'}
          }),
          isEmpty);
    });

    test('cada código que propone la base tiene su paso en la app', () {
      const codes = [
        'diagnose', 'prepare_quote', 'send_quote', 'resend_quote', //
        'approve', 'decline', 'release', 'picked_up', 'to_workshop',
        'start', 'missing_part', 'pause', 'finish', 'part_arrived',
        'continue_without', 'contacted', 'resume', 'ask_change',
        'notify_change', 'approve_change', 'back_to_workshop', 'deliver',
        'collect', 'receive', 'evaluate', 'to_sale', 'close_quote', 'document',
      ];
      for (final code in codes) {
        expect(JobStepCode.fromCode(code), isNotNull, reason: code);
      }
      // Deshacer la aprobación y ajustar el presupuesto son de la pantalla.
      expect(JobStepCode.values.length, codes.length + 2);
    });

    test('cobrar y entregar son dos pasos', () {
      final plan = _plan(readyJson());
      expect(plan.primary!.step, JobStepCode.collect);
      expect(plan.optionFor(JobStepCode.deliver), isNotNull);
      expect(JobStepCode.fromCode('collect_deliver'), isNull);
    });
  });

  group('los hechos de cada paso', () {
    test('la aprobación, la factura y las fechas', () {
      final facts = _plan(readyJson(paid: 73000)).facts;
      expect(facts.approval!.channel, 'workshop');
      expect(facts.invoice!.number, 'FV-00002');
      expect(facts.invoice!.paid, 73000);
      expect(facts.invoice!.paidAt, DateTime.utc(2026, 12, 13, 18));
      expect(facts.finishedAt, DateTime.utc(2026, 12, 12, 18));
      expect(facts.isQuotation, isFalse);
      expect(facts.isInShop, isTrue);
    });

    test('un borrador se distingue de una factura confirmada', () {
      JobPhaseInvoice invoice(String status) =>
          JobPhaseInvoice.fromMap({'number': 'FV', 'status': status})!;
      expect(invoice('draft').isDraft, isTrue);
      expect(invoice('borrador').isDraft, isTrue);
      expect(invoice('confirmed').isDraft, isFalse);
    });
  });

  group('la lectura compartida', () {
    tearDown(JobNextStepService.shared.clear);

    test('las fases se arman una vez por lectura', () {
      final service = JobNextStepService.shared
        ..debugApply(jobPhaseRead([waitingJson()]));
      final first = service.boardFor('job-1', statusName: 'Diagnóstico');
      expect(first, isNotNull);
      expect(service.boardFor('job-1', statusName: 'Diagnóstico'), same(first));
      service.debugApply(jobPhaseRead([waitingJson()]));
      expect(service.boardFor('job-1', statusName: 'Diagnóstico'),
          isNot(same(first)));
    });

    test('una base sin los hechos de cada paso no ofrece acciones', () {
      final service = JobNextStepService.shared
        ..debugApply(jobPhaseRead([waitingJson()..remove('facts')]));
      expect(service.planFor('job-1'), isNotNull);
      expect(service.boardFor('job-1'), isNull);
    });

    test('un paso de otra fase, para lo que ya dijo el chat', () {
      final service = JobNextStepService.shared;
      addTearDown(service.clear);
      service.debugApply(jobPhaseRead([
        jobPhasePlanJson(
          code: 'PENDIENTE',
          stage: 'recepcion',
          steps: ['diagnose', 'prepare_quote'],
        ),
      ]));
      // La base no lo propone desde «Pendiente», pero el taller tiene adónde.
      expect(service.planFor('job-1')!.optionFor(JobStepCode.finish), isNull);
      expect(service.optionFor('job-1', JobStepCode.finish)!.targetStatusId,
          's-ter');
      // El que propuso la base manda.
      expect(service.optionFor('job-1', JobStepCode.diagnose)!.targetStatusId,
          's-diag');
      // Cobrar sólo abre algo: no necesita un estado.
      expect(service.optionFor('job-1', JobStepCode.collect)!.movesStatus,
          isFalse);
      expect(service.optionFor('job-1', JobStepCode.approve), isNull);
      expect(service.optionFor('otro', JobStepCode.finish), isNull);

      final done = jobPhasePlanJson(code: 'FINALIZADO', stage: 'para_retirar')
        ..['status_id'] = 's-ter';
      service.debugApply(jobPhaseRead([done]));
      expect(service.optionFor('job-1', JobStepCode.finish), isNull,
          reason: 'ya está ahí');
    });

    test('en sombra no hay plan', () {
      final service = JobNextStepService.shared
        ..debugApply(JobNextStepsRead.fromMap({
          'mode': 'shadow',
          'jobs': [waitingJson()],
        })!);
      expect(service.planFor('job-1'), isNull);
      expect(service.boardFor('job-1'), isNull);
    });
  });

  group('lo que dice cada paso', () {
    test('el que le escribe al cliente lo dice con el avión', () {
      expect(JobStepCode.sendQuote.messagesCustomer, isTrue);
      expect(JobStepCode.resendQuote.messagesCustomer, isTrue);
      expect(JobStepCode.askChange.messagesCustomer, isTrue);
      expect(JobStepCode.approve.messagesCustomer, isFalse);
      expect(JobStepCode.finish.messagesCustomer, isFalse);
    });

    test('el monto va con punto de miles y sin decimales', () {
      expect(jobStepMoney(1234567.4), '\$1.234.567');
      expect(jobStepMoney(900), '\$900');
      expect(jobStepMoney(-12000), '-\$12.000');
    });
  });
}
