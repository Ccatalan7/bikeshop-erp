import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_move.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/services/mechanic_job_status_transition_coordinator.dart';

void main() {
  JobNextPlan plan(
          {String code = 'PENDIENTE',
          bool warranty = false,
          String? eligibility = 'within_window',
          bool approved = false}) =>
      JobNextPlan.fromMap({
        'job_id': 'a',
        'status_code': code,
        'total': 13000,
        'balance': 13000,
        'can_message': true,
        'notices': true,
        if (warranty) 'warranty_eligibility': eligibility,
        'missing': [
          if (warranty)
            {'code': 'warranty'}
          else if (!approved)
            {'code': 'approval'}
        ],
        'facts': {
          'intake_kind': 'bike',
          'workflow_kind': warranty ? 'warranty' : 'quotation',
          if (approved) 'approval': {'id': 'ok', 'channel': 'in_person'}
        },
      })!;
  test(
      'Dos bicis en el mismo tramo se ordenan por vínculo aunque cambie el mapa',
      () {
    final p = JobNextPlan.fromMap({
      'job_id': 'a',
      'status_code': 'EN_CURSO',
      'bike_statuses': {'b': 'ENTREGADO', 'a': 'EN_CURSO'},
      'facts': {'intake_kind': 'bike', 'workflow_kind': 'service'}
    })!;
    expect(jobMoveTarget(p, 'CANCELADO', 'a'), 'CANCELADO');
  });

  test('Entregar directo consulta aprobación y pago, nunca presupone hechos',
      () {
    final p = plan();
    JobMove jump([JobMoveAnswers a = const JobMoveAnswers()]) =>
        planJobMove(p, targetCode: 'ENTREGADO', answers: a);
    expect(jump().kind, JobMoveKind.skip);
    expect(jump().asks, [JobMoveAsk.approval, JobMoveAsk.payment]);
    expect(jump().effects, contains(JobMoveEffect.withoutInvoice));
    expect(
        jump().skipped,
        containsAll(
            [JobStepCode.start, JobStepCode.diagnose, JobStepCode.finish]));
    const answer = JobMoveAnswers(approval: 'phone');
    expect(jump(answer).asks, [JobMoveAsk.payment]);
    expect(jump(answer).effects, contains(JobMoveEffect.invoice));
    expect(jump(answer.answer('payment', 'later')).effects,
        isNot(contains(JobMoveEffect.collects)));
    expect(jump(const JobMoveAnswers(approval: 'none')).asks, isEmpty);
    expect(jump(const JobMoveAnswers(approval: 'none')).skipped,
        contains(JobStepCode.approve));
  });
  test('Garantía y retiro cambian las preguntas dentro del mismo plan', () {
    final p = plan(warranty: true);
    JobMove finish(String? w) => planJobMove(p,
        targetCode: 'FINALIZADO', answers: JobMoveAnswers(warranty: w));
    expect(finish(null).asks, [JobMoveAsk.warranty]);
    expect(finish('covered').asks, isEmpty);
    expect(finish('covered').effects, isNot(contains(JobMoveEffect.invoice)));
    expect(finish('not_covered').asks,
        [JobMoveAsk.warrantyReason, JobMoveAsk.approval]);
    expect(finish('later').asks, isEmpty);
    expect(planJobMove(p, targetCode: 'CANCELADO').asks,
        [JobMoveAsk.reason, JobMoveAsk.pickup]);
  });
  test('Evaluar y saltar usan la vigencia del reclamo y su propio motivo', () {
    for (final eligibility in [
      'within_window',
      'outside_window',
      'unknown',
      null
    ]) {
      final p = plan(warranty: true, eligibility: eligibility);
      expect(p.warrantyEligibility, eligibility);
      for (final outcome in ['covered', 'not_covered']) {
        final needsReason =
            outcome == 'not_covered' || eligibility != 'within_window';
        final answer = JobMoveAnswers(
            reason: 'error', warranty: outcome, warrantyReason: '  ');
        expect(jobMoveQuestions(p, 'GARANTA', JobStepCode.evaluate, answer),
            [if (needsReason) JobMoveAsk.warrantyReason]);
        expect(jobMoveQuestions(p, 'COMENZAR', null, answer), [
          if (needsReason) JobMoveAsk.warrantyReason,
          if (outcome == 'not_covered') JobMoveAsk.approval
        ]);
        final complete = answer.answer('warranty_reason', 'Daño por golpe');
        expect(complete.toJson(), {
          'reason': 'error',
          'warranty': outcome,
          'warranty_reason': 'Daño por golpe'
        });
        expect(jobMoveQuestions(p, 'GARANTA', JobStepCode.evaluate, complete),
            isEmpty);
      }
    }
  });
  test('El sí no interrumpe la ejecución y volver a esperar lo retira', () {
    expect(planJobMove(plan(code: 'COMENZAR'), targetCode: 'EN_CURSO').asks,
        isEmpty);
    final p = plan(approved: true);
    expect(planJobMove(p, targetCode: 'ESPERANDO_APROBACION').asks,
        [JobMoveAsk.withdrawApproval]);
    expect(
        planJobMove(p,
                targetCode: 'ESPERANDO_APROBACION',
                answers: const JobMoveAnswers(withdrawApproval: true))
            .asks,
        [JobMoveAsk.quote]);
  });
  test('En v3 el destino real puede cambiar pero no las respuestas del recibo',
      () {
    final request = MechanicJobStatusTransitionRequest(
        jobId: 'j',
        statusId: 'final',
        operationKey: 'k',
        answers: {'payment': 'only'},
        seenStatusId: 'a',
        seenTotal: 13000);
    final payload = {
      'job_id': 'j',
      'status_id': 'final',
      'answers': {'payment': 'only'},
      'seen_status_id': 'a',
      'seen_total': 13000
    };
    final receipt = {
      'id': '1',
      'job_id': 'j',
      'operation_key': 'k',
      'to_status_id': 'ready',
      'request_snapshot': payload,
      'response_snapshot': {
        'job_id': 'j',
        'status_id': 'ready',
        'changed': true,
        'transition_id': 'undo',
        'next_steps': {'mode': 'on'},
        'status': 'FINALIZADO',
        'job': {'id': 'j', 'status_id': 'ready', 'status': 'FINALIZADO'}
      }
    };
    expect(request.matchesReceipt(receipt), isTrue);
    final recovered = MechanicJobStatusTransitionResult(
        request: request,
        receipt: receipt,
        confirmation:
            MechanicJobStatusTransitionConfirmation.reconciledFromReadback,
        replayAttempted: false);
    expect(recovered.transitionId, 'undo');
    expect(recovered.nextSteps, {'mode': 'on'});
    expect(
        request.matchesReceipt({...receipt, 'to_status_id': 'other'}), isFalse);
    expect(
        request.matchesReceipt({
          ...receipt,
          'request_snapshot': {
            ...payload,
            'answers': {'payment': 'collect'}
          }
        }),
        isFalse);
  });
}
