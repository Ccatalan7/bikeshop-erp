import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';

import '../support/job_phase_fixtures.dart';

// Las fases del trabajo (dueño, 2026-12-15): tres fases con tres pasos, y la
// pantalla abre sólo la del trabajo. Aquí, qué está hecho, qué falta y qué se
// ofrece en cada situación del taller.

JobPhaseBoard _board(Map<String, dynamic> json) {
  final read = jobPhaseRead([json]);
  return JobPhaseBoard.fromPlan(read.plans.values.single,
      targets: read.targets);
}

List<JobPhaseStepState> _states(JobPhaseBoard board, JobPhase phase) =>
    [for (final step in board.view(phase).steps) step.state];

List<JobStepCode> _extras(JobPhaseBoard board, JobPhase phase) =>
    [for (final extra in board.view(phase).extras) extra.step];

void main() {
  group('un salto conserva lo que de verdad ocurrió', () {
    test('al entregar sin aprobación ni pago se pueden regularizar ambos', () {
      final board = _board({
        ...jobPhasePlanJson(
          code: 'ENTREGADO',
          stage: 'cerrado',
          total: 23000,
          needsApproval: true,
          steps: ['collect'],
          facts: {'delivered_at': '2026-12-10T11:30:00Z'},
        ),
        'missing': [
          {'code': 'approval'},
          {'code': 'balance', 'amount': 23000}
        ],
        'skipped': [
          'diagnose',
          'send_quote',
          'approve',
          'to_workshop',
          'start',
          'finish',
          'collect'
        ],
        'documents': {'job_number': 'OT-01'},
      });
      expect(board.opensAt, JobPhase.handover);
      expect(board.folds[JobPhase.reception]?.done, 0);
      expect(board.folds[JobPhase.workshop]?.done, 0);
      expect(board.view(JobPhase.workshop).steps.map((s) => s.note),
          everyElement('Saltado'));
      final approval = board.view(JobPhase.reception).steps.last;
      expect(approval.state, JobPhaseStepState.skipped);
      expect(approval.approval?.step, JobStepCode.approve);
      final delivery = board.view(JobPhase.handover).steps;
      expect(delivery.first.documents, isEmpty);
      expect(delivery[1].documents, isEmpty);
      expect(delivery[1].action?.step, JobStepCode.collect);
      expect(delivery[1].state, JobPhaseStepState.skipped);
      expect(delivery.last.documents.single.kind, JobPhaseDocument.delivery);
      expect(delivery.last.isDone, isTrue);
    });

    test('versión, factura y comprobantes abren la identidad de cada uno', () {
      final board = _board({
        ...readyJson(paid: 73000),
        'invoice_id': 'i',
        'approved_total': 73000,
        'missing': [],
        'skipped': ['approve', 'collect'],
        'documents': {
          'quotes': [
            {'id': 'b', 'version': 2, 'total': 73000},
            {'id': 'a', 'version': 1, 'total': 74000},
            {'version': 3},
          ],
          'payments': [
            {'id': 'p1', 'amount': 12000},
            {'id': 'p2', 'amount': 61000}
          ],
        }
      });
      final intake = board.view(JobPhase.reception).steps;
      expect(intake.first.documents.single.kind, JobPhaseDocument.intake);
      expect(intake[1].documents.map((d) => d.id), ['b', 'a']);
      expect(intake.last.documents.single.kind, JobPhaseDocument.approval);
      expect(intake.last.documents.single.label, 'Autorizó el taller');
      expect(intake.last.isDone, isTrue);
      final delivery = board.view(JobPhase.handover).steps;
      expect(delivery.first.documents.single.id, 'i');
      expect(delivery[1].documents.map((d) => d.id), ['p1', 'p2']);
      expect(delivery[1].isDone, isTrue);
      expect(delivery.last.documents, isEmpty);
    });

    // 20261224020000: la recepción reemplaza a la orden de ingreso donde está
    // encendida, y la que falta aceptar se ve marcada.
    test('la recepción dice si el cliente la aceptó', () {
      JobDocumentOption first(Object? reception) => _board({
            ...jobPhasePlanJson(code: 'PENDIENTE', stage: 'recepcion', steps: [
              'diagnose'
            ], facts: {
              'intake_kind': 'bike',
              'received_at': '2026-12-24T14:00:00Z',
              if (reception != null) 'reception': reception,
            }),
            'missing': [],
            'documents': {'job_number': 'PG-1'},
          }).view(JobPhase.reception).steps.first.documents.first;
      expect(first(null).kind, JobPhaseDocument.intake);
      expect(first(null).pending, isFalse);
      final waiting = first({'version': 1});
      expect(waiting.kind, JobPhaseDocument.reception);
      expect(waiting.label, 'Recepción sin aceptar');
      expect(waiting.pending, isTrue);
      expect(first(const {}).pending, isTrue,
          reason: 'sin documento todavía, también falta');
      final accepted = first({
        'version': 2,
        'accepted_at': '2026-12-24T14:05:00Z',
        'method': 'signature'
      });
      expect(accepted.label, 'Recepción aceptada');
      expect(accepted.pending, isFalse);
    });

    test('el bodegaje se ve en la entrega y nadie lo cobra solo', () {
      JobPhaseStep delivery(Map<String, Object?> storage, {String? invoice}) =>
          _board({
            ...readyJson(paid: 0),
            'invoice_id': invoice,
            'missing': [],
            'facts': {
              ...readyJson(paid: 0)['facts'] as Map,
              'storage': storage,
            },
            'documents': {'job_number': 'PG-1'},
          }).view(JobPhase.handover).steps.last;
      const free = {
        'free_until': '2027-01-12',
        'starts_on': '2027-01-13',
        'days': 0,
        'amount': 0
      };
      expect(delivery(free).note, 'Sin costo hasta el 12-01');
      expect(delivery(free, invoice: 'i').documents, isEmpty);
      final charged =
          delivery({...free, 'days': 4, 'amount': 4000}, invoice: 'i');
      expect(charged.note, 'Bodegaje \$4.000 · 4 días');
      expect(charged.documents.single.kind, JobPhaseDocument.storage);
      expect(charged.documents.single.label, 'Agregar a la factura');
      expect(charged.documents.single.id, 'i');
      expect(delivery({...free, 'days': 1, 'amount': 1000}).documents, isEmpty,
          reason: 'sin factura no hay dónde agregarlo');
    });

    test('Una garantía reabierta conserva el comprobante de la primera entrega',
        () {
      final board = _board({
        ...jobPhasePlanJson(
            code: 'EN_CURSO',
            stage: 'taller',
            steps: ['finish'],
            facts: {'workflow_kind': 'warranty', 'covered_warranty': true}),
        'warranty': 'covered',
        'missing': [],
        'documents': {'first_delivered_at': '2026-10-20T18:00:00Z'},
      });
      final step = board.view(JobPhase.handover).steps.last;
      expect(step.documents.single.kind, JobPhaseDocument.delivery);
      expect(step.isDone, isFalse);
    });

    test('sin objeto recibido no ofrece orden de ingreso', () {
      final board = _board({
        ...jobPhasePlanJson(
          code: 'PRESUPUESTO',
          stage: 'con_cliente',
          total: 33000,
          steps: ['receive', 'to_sale'],
          facts: {'intake_kind': 'none', 'quotation_status': 'approved'},
        ),
        'documents': {'job_number': 'OT-01'},
        'missing': [],
      });
      expect(board.primaryStep, JobStepCode.receive);
      expect(board.view(JobPhase.reception).steps.first.documents, isEmpty);
      expect(_extras(board, JobPhase.reception), contains(JobStepCode.toSale));
    });

    test('una garantía tiene dictamen y vínculo al trabajo original', () {
      final board = _board({
        ...jobPhasePlanJson(
          code: 'GARANTA',
          stage: 'recepcion',
          steps: ['to_workshop'],
          facts: {'workflow_kind': 'warranty', 'covered_warranty': true},
        ),
        'warranty': 'covered',
        'documents': {'warranty_source_job_id': 'original'},
        'missing': [],
      });
      final warranty = board.view(JobPhase.reception).steps.first;
      expect(warranty.note, 'Cubierta');
      expect(warranty.documents.last.id, 'original');
      expect(warranty.action, isNull);
    });
  });

  group('la fase de un estado', () {
    test('las cinco etapas de la base caen en tres fases', () {
      expect(JobPhase.of(JobStage.reception), JobPhase.reception);
      expect(JobPhase.of(JobStage.withCustomer), JobPhase.reception);
      expect(JobPhase.of(JobStage.workshop), JobPhase.workshop);
      expect(JobPhase.of(JobStage.readyForPickup), JobPhase.handover);
      expect(JobPhase.of(JobStage.closed), JobPhase.handover);
    });

    test('Cancelado no tiene fase, ni un estado sin etapa', () {
      expect(JobPhase.of(JobStage.closed, statusCode: 'CANCELADO'), isNull);
      expect(JobPhase.of(null), isNull);
    });
  });

  group('recepción', () {
    test('diagnosticada: sigue armar el presupuesto', () {
      final board = _board(diagnosedJson());
      expect(board.phase, JobPhase.reception);
      expect(board.situation, 'Diagnóstico');
      expect(board.doneSteps, [true, false, false]);
      expect(board.knob, JobPhaseKnob.go);
      expect(_states(board, JobPhase.reception), [
        JobPhaseStepState.done,
        JobPhaseStepState.next,
        JobPhaseStepState.pending,
      ]);
      final steps = board.view(JobPhase.reception).steps;
      expect(steps[0].note, '14-12');
      expect(steps[1].action!.step, JobStepCode.prepareQuote);
      expect(steps[2].approval, isNull);
    });

    test('enviado: le toca al cliente, y se ofrece cómo aprobó', () {
      final board = _board(waitingJson());
      expect(board.situation, 'Esperando aprobación');
      expect(board.knob, JobPhaseKnob.customer);
      final steps = board.view(JobPhase.reception).steps;
      expect(steps[1].note, '\$110.000 · v2 · 12-12');
      expect(steps[2].state, JobPhaseStepState.waiting);
      expect(steps[2].approval!.step, JobStepCode.approve);
      expect(_extras(board, JobPhase.reception), [
        JobStepCode.resendQuote,
        JobStepCode.adjustQuote,
        JobStepCode.decline,
      ]);
      expect(board.alert, isFalse);
    });

    test('con monto y sin enviar, el paso es enviarlo', () {
      final board = _board(jobPhasePlanJson(
        code: 'DIAGNOSTICO',
        stage: 'recepcion',
        steps: ['send_quote', 'approve', 'finish'],
        needsApproval: true,
        total: 55000,
      ));
      expect(board.situation, 'Por enviar');
      final quote = board.view(JobPhase.reception).steps[1];
      expect(quote.action!.step, JobStepCode.sendQuote);
      // Con su botón al lado sólo cabe el monto.
      expect(quote.note, '\$55.000');
      // Sin enviar, el presupuesto se cambia en sus líneas.
      expect(_extras(board, JobPhase.reception),
          isNot(contains(JobStepCode.adjustQuote)));
    });

    test('cambió después de enviarlo: se reenvía', () {
      final board = _board(jobPhasePlanJson(
        code: 'ESPERANDO_APROBACION',
        stage: 'con_cliente',
        steps: ['resend_quote', 'approve', 'decline'],
        needsApproval: true,
        total: 60000,
        quoteSentAt: '2026-12-12T18:00:00Z',
        quoteTotal: 55000,
      ));
      expect(board.situation, 'Por enviar');
      expect(board.view(JobPhase.reception).steps[1].action!.step,
          JobStepCode.resendQuote);
      expect(_extras(board, JobPhase.reception),
          [JobStepCode.adjustQuote, JobStepCode.decline]);
    });

    test('sin celular no se ofrece escribirle', () {
      final board = _board(jobPhasePlanJson(
        code: 'DIAGNOSTICO',
        stage: 'recepcion',
        steps: ['approve', 'finish'],
        needsApproval: true,
        total: 55000,
        canMessage: false,
      ));
      expect(board.situation, 'Por aprobar');
      expect(board.view(JobPhase.reception).steps[1].action, isNull);
      // Se lo dijeron en persona: igual puede dejar algo para después.
      expect(_extras(board, JobPhase.reception),
          contains(JobStepCode.adjustQuote));
    });

    test('no aceptó: queda para retirar', () {
      final board = _board(jobPhasePlanJson(
        code: 'ESPERANDO_APROBACION',
        stage: 'con_cliente',
        steps: ['release'],
        total: 55000,
        facts: {'quotation_status': 'rejected'},
      ));
      expect(board.situation, 'No aceptó');
      final approval = board.view(JobPhase.reception).steps[2];
      expect(approval.state, JobPhaseStepState.missing);
      expect(approval.action!.step, JobStepCode.release);
      expect(board.view(JobPhase.handover).steps[1].action, isNull);
    });

    test('una cotización sin bici parte en la solicitud y no llega al taller',
        () {
      final board = _board(jobPhasePlanJson(
        code: 'PENDIENTE',
        stage: 'recepcion',
        steps: ['prepare_quote'],
        facts: {'intake_kind': 'none'},
      ));
      final steps = board.view(JobPhase.reception).steps;
      expect(steps[0].label, 'Solicitud');
      expect(steps[0].state, JobPhaseStepState.done);
      expect(steps[1].action!.step, JobStepCode.prepareQuote);
      for (final step in board.view(JobPhase.workshop).steps) {
        expect(step.action, isNull);
      }
    });
  });

  group('taller', () {
    test('sin la aprobación: se abre en recepción y queda en rojo', () {
      final board = _board(queuedWithoutApprovalJson());
      expect(board.phase, JobPhase.workshop);
      expect(board.opensAt, JobPhase.reception);
      expect(board.alert, isTrue);
      expect(board.folds[JobPhase.reception]!.alert, isTrue);
      final approval = board.view(JobPhase.reception).steps[2];
      expect(approval.state, JobPhaseStepState.missing);
      expect(approval.note, 'Falta registrarla');
      expect(approval.approval, isNotNull);
      // El trabajo no se detiene: empezar y terminar siguen ahí.
      final steps = board.view(JobPhase.workshop).steps;
      expect(steps[1].action!.step, JobStepCode.start);
      expect(steps[2].action!.step, JobStepCode.finish);
    });

    test('en curso: terminar, falta repuesto y pausar', () {
      final board = _board(inProgressJson());
      expect(board.situation, 'En curso');
      expect(board.opensAt, JobPhase.workshop);
      expect(board.doneSteps, [true, true, false]);
      expect(board.alert, isFalse);
      final steps = board.view(JobPhase.workshop).steps;
      expect(steps[0].note, '11-12');
      expect(steps[1].note, '12-12');
      expect(steps[2].action!.step, JobStepCode.finish);
      expect(_extras(board, JobPhase.workshop),
          [JobStepCode.missingPart, JobStepCode.pause]);
      // La factura ya salió: un tercio de la entrega.
      expect(board.folds[JobPhase.handover]!.done, 1);
      expect(_extras(board, JobPhase.reception), [JobStepCode.undoApproval]);
    });

    test('parado por un repuesto, espera en el paso de donde salió', () {
      JobPhaseBoard held(String from) => _board(jobPhasePlanJson(
            code: 'ESPERANDO_REPUESTOS',
            stage: 'taller',
            steps: ['part_arrived', 'continue_without'],
            wait: {
              'since': '2026-12-10T18:00:00Z',
              'from_code': from,
              'from_stage': 'taller',
            },
            facts: {'workflow_kind': 'service', 'quotation_status': null},
          ));
      final running = held('EN_CURSO');
      expect(running.knob, JobPhaseKnob.hold);
      expect(running.situation, 'Falta repuesto');
      expect(running.view(JobPhase.workshop).steps[1].state,
          JobPhaseStepState.waiting);
      expect(running.view(JobPhase.workshop).steps[1].action!.step,
          JobStepCode.partArrived);
      expect(
          _extras(running, JobPhase.workshop), [JobStepCode.continueWithout]);

      final queued = held('COMENZAR');
      expect(queued.view(JobPhase.workshop).steps[0].state,
          JobPhaseStepState.waiting);
      expect(queued.doneSteps, [false, false, false]);
    });

    test('en pausa dice desde cuándo', () {
      final board = _board(jobPhasePlanJson(
        code: 'EN_PAUSA',
        stage: 'taller',
        steps: ['resume', 'finish'],
        wait: {'since': '2026-11-28T18:00:00Z', 'from_code': 'EN_CURSO'},
        facts: {'workflow_kind': 'service', 'quotation_status': null},
      ));
      final step = board.view(JobPhase.workshop).steps[1];
      expect(step.note, 'En pausa · 28-11');
      expect(step.action!.step, JobStepCode.resume);
    });

    test('un cambio después de la aprobación pide la suya', () {
      final board = _board({
        ...inProgressJson(),
        'total': 161000,
        'approved_total': 149000,
        'facts': {
          ...(inProgressJson()['facts'] as Map<String, dynamic>),
          'workflow_kind': 'quotation',
          'quotation_status': 'approved',
        },
      });
      expect(board.alert, isTrue);
      final approval = board.view(JobPhase.reception).steps[2];
      expect(approval.note, '+\$12.000 sin aprobar');
      expect(approval.approval!.step, JobStepCode.approveChange);
      expect(
        _extras(board, JobPhase.reception).take(2),
        [JobStepCode.askChange, JobStepCode.notifyChange],
      );
    });
  });

  group('entrega', () {
    test('cobrar y entregar, cada uno con su botón', () {
      final board = _board(readyJson());
      expect(board.phase, JobPhase.handover);
      expect(board.situation, 'Por cobrar');
      expect(board.doneSteps, [true, false, false]);
      final steps = board.view(JobPhase.handover).steps;
      expect(steps[0].note, 'FV-00002');
      expect(steps[1].action!.step, JobStepCode.collect);
      expect(steps[1].note, '\$73.000');
      expect(steps[2].action!.step, JobStepCode.deliver);
      expect(_extras(board, JobPhase.handover), [JobStepCode.backToWorkshop]);
    });

    test('pagada y sin retirar: sólo falta entregarla', () {
      final board = _board(readyJson(paid: 73000));
      expect(board.situation, 'Por entregar');
      expect(board.doneSteps, [true, true, false]);
      final steps = board.view(JobPhase.handover).steps;
      expect(steps[1].note, '\$73.000 · 13-12');
      expect(steps[1].action, isNull);
      expect(steps[2].state, JobPhaseStepState.next);
    });

    test('con un abono, el pago dice el saldo', () {
      final board = _board(readyJson(paid: 20000));
      expect(board.situation, 'Por cobrar');
      expect(board.view(JobPhase.handover).steps[1].note, 'Saldo \$53.000');
    });

    test('terminada sin la aprobación: la factura espera por ella', () {
      final board = _board(finishedWithoutApprovalJson());
      expect(board.opensAt, JobPhase.reception);
      expect(board.alert, isTrue);
      final steps = board.view(JobPhase.handover).steps;
      expect(steps[0].state, JobPhaseStepState.next);
      expect(steps[0].note, 'Al registrar la aprobación');
      expect(steps[2].action!.step, JobStepCode.deliver);
    });

    test('una garantía cubierta no se cobra', () {
      final board = _board(jobPhasePlanJson(
        code: 'FINALIZADO',
        stage: 'para_retirar',
        steps: ['deliver', 'back_to_workshop'],
        total: 20000,
        balance: 0,
        facts: {
          'workflow_kind': 'warranty',
          'quotation_status': null,
          'covered_warranty': true,
        },
      ));
      final steps = board.view(JobPhase.handover).steps;
      expect(steps[0].note, 'Garantía');
      expect(steps[1].action, isNull);
      expect(steps[1].state, JobPhaseStepState.done);
      expect(board.situation, 'Por entregar');
    });

    test('sin servicio: se la llevan y se cierra', () {
      final board = _board(jobPhasePlanJson(
        code: 'RETIRO_SIN_SERVICIO',
        stage: 'para_retirar',
        steps: ['picked_up', 'back_to_workshop'],
        total: 55000,
        facts: {'quotation_status': 'rejected'},
      ));
      expect(board.situation, 'Sin servicio');
      expect(board.alert, isFalse);
      final steps = board.view(JobPhase.handover).steps;
      expect(steps[1].action, isNull);
      expect(steps[2].action!.step, JobStepCode.pickedUp);
    });

    test('sin servicio: el taller muestra sólo lo que alcanzó a pasar', () {
      JobPhaseBoard released(Map<String, Object?> facts) =>
          _board(jobPhasePlanJson(
            code: 'RETIRO_SIN_SERVICIO',
            stage: 'para_retirar',
            steps: ['picked_up', 'back_to_workshop'],
            facts: facts,
          ));

      // La retiran sin que nadie la haya tocado.
      final untouched = released(const {'quotation_status': 'rejected'});
      expect(
        [
          for (final step in untouched.view(JobPhase.workshop).steps)
            step.isDone,
        ],
        [false, false, false],
      );
      expect(untouched.folds[JobPhase.workshop]!.done, 0);
      expect(untouched.view(JobPhase.reception).steps.first.isDone, isFalse);

      // Se empezó y el cliente desistió: ni así quedó terminada.
      final started = released(const {
        'queued_at': '2026-12-12T15:00:00Z',
        'started_at': '2026-12-13T15:00:00Z',
      });
      expect(
        [for (final step in started.view(JobPhase.workshop).steps) step.isDone],
        [true, true, false],
      );
      expect(started.folds[JobPhase.workshop]!.done, 2);

      final withoutReading = JobPhaseBoard.fromStatus(
        stage: JobStage.readyForPickup,
        statusCode: 'RETIRO_SIN_SERVICIO',
      );
      expect(withoutReading.folds[JobPhase.workshop]!.done, 0);
      expect(withoutReading.folds[JobPhase.reception]!.done, 3);
    });

    test('un llamado por una bici terminada no la devuelve a recepción', () {
      final board = _board({
        ...readyJson(),
        'status_code': 'CONTACTAR',
        'stage': 'con_cliente',
        'steps': [
          {'code': 'contacted', 'target_status_id': 's-ter'},
          {'code': 'collect'},
          {'code': 'deliver', 'target_status_id': 's-ent'},
        ],
        'wait': {
          'since': '2026-12-13T18:00:00Z',
          'from_code': 'FINALIZADO',
          'from_stage': 'para_retirar',
        },
      });
      expect(board.phase, JobPhase.handover);
      expect(board.situation, 'Contactar');
      expect(_extras(board, JobPhase.handover).first, JobStepCode.contacted);
    });

    test('entregada y pagada: la línea completa y sin botón', () {
      final board = _board({
        ...readyJson(paid: 73000),
        'status_code': 'ENTREGADO',
        'stage': 'cerrado',
        'steps': const <Object>[],
      });
      expect(board.situation, 'Entregada');
      expect(board.doneSteps, [true, true, true]);
      expect(board.knob, JobPhaseKnob.none);
    });
  });

  group('cancelado', () {
    test('sin fase, sin avance y sin botón', () {
      final board = _board(jobPhasePlanJson(
        code: 'CANCELADO',
        stage: 'cerrado',
        total: 55000,
      ));
      expect(board.phase, isNull);
      expect(board.situation, 'Cancelado');
      expect(board.knob, JobPhaseKnob.none);
      expect(board.doneSteps, [false, false, false]);
      for (final fold in board.folds.values) {
        expect(fold.done, 0);
      }
    });
  });

  group('sin la lectura de la base', () {
    JobPhaseBoard status(JobStage? stage, String code, [String? name]) =>
        JobPhaseBoard.fromStatus(
            stage: stage, statusCode: code, statusName: name);

    test('la fase y sus pasos salen del estado, sin acciones', () {
      final board = status(JobStage.workshop, 'EN_CURSO');
      expect(board.phase, JobPhase.workshop);
      expect(board.situation, 'En curso');
      expect(board.doneSteps, [true, true, false]);
      expect(board.hasActions, isFalse);
      expect(board.knob, JobPhaseKnob.none);
      expect(board.folds[JobPhase.reception]!.done, 3);
      expect(board.folds[JobPhase.handover]!.done, 0);
    });

    test('un estado propio del taller dice su nombre', () {
      final board = status(JobStage.workshop, 'LAVADO', 'Lavado');
      expect(board.phase, JobPhase.workshop);
      expect(board.situation, 'Lavado');
    });

    test('un estado sin etapa no tiene fase', () {
      final board = status(null, 'OTRO', 'Otro');
      expect(board.phase, isNull);
      expect(board.situation, 'Otro');
    });
  });
}
