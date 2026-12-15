import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/mechanic_job_status_transition_coordinator.dart';

// B4.2, segunda parte: el motivo de volver atrás, cancelar o reabrir sólo se
// pide con la regla encendida, viaja con el comando y el registro lo guarda;
// «Deshacer» vuelve al estado de antes con la fila del registro.
void main() {
  group('el interruptor', () {
    test('lee los tres modos; sin fila o raro es sombra', () {
      expect(JobStageRulesMode.fromCode('on'), JobStageRulesMode.on);
      expect(JobStageRulesMode.fromCode('OFF'), JobStageRulesMode.off);
      expect(JobStageRulesMode.fromCode('shadow'), JobStageRulesMode.shadow);
      expect(JobStageRulesMode.fromCode(null), JobStageRulesMode.shadow);
      expect(JobStageRulesMode.fromCode('x'), JobStageRulesMode.shadow);
    });
  });

  group('cuándo se pide el motivo', () {
    JobStageMoveKind? ask({
      JobStageRulesMode mode = JobStageRulesMode.on,
      String? fromId = 'from',
      JobStage? from,
      String? toId = 'to',
      JobStage? to,
      String? toCode,
    }) =>
        jobStageMoveNeedingReason(
          mode: mode,
          fromStatusId: fromId,
          fromStage: from,
          toStatusId: toId,
          toStage: to,
          toCode: toCode,
        );

    test('volver atrás entre etapas, cancelar y reabrir piden motivo', () {
      expect(
        ask(from: JobStage.readyForPickup, to: JobStage.workshop),
        JobStageMoveKind.back,
      );
      expect(
        ask(
          from: JobStage.workshop,
          to: JobStage.closed,
          toCode: 'CANCELADO',
        ),
        JobStageMoveKind.cancellation,
      );
      expect(
        ask(from: JobStage.closed, to: JobStage.workshop),
        JobStageMoveKind.reopening,
      );
    });

    test('adelante, dentro de la etapa o sin etapa no preguntan', () {
      expect(ask(from: JobStage.workshop, to: JobStage.readyForPickup), null);
      expect(ask(from: JobStage.workshop, to: JobStage.workshop), null);
      expect(ask(from: JobStage.workshop, to: null), null);
    });

    test('en sombra o apagada nunca pregunta', () {
      for (final mode in [JobStageRulesMode.shadow, JobStageRulesMode.off]) {
        expect(
          ask(
            mode: mode,
            from: JobStage.readyForPickup,
            to: JobStage.workshop,
          ),
          null,
        );
      }
    });

    test('el mismo estado o un trabajo sin estado no preguntan', () {
      expect(
        ask(
          fromId: 'same',
          toId: 'same',
          from: JobStage.readyForPickup,
          to: JobStage.workshop,
        ),
        null,
      );
      expect(
        ask(fromId: null, from: null, to: JobStage.workshop),
        null,
      );
    });
  });

  group('los motivos', () {
    test('cancelar tiene los suyos; volver atrás y reabrir, los del lienzo',
        () {
      List<String> codes(JobStageMoveKind kind) =>
          JobStageMoveReasonCode.forKind(kind).map((c) => c.code).toList();
      expect(
        codes(JobStageMoveKind.cancellation),
        ['no_aprobo', 'duplicado', 'error', 'otro'],
      );
      expect(
        codes(JobStageMoveKind.back),
        ['trabajo_pendiente', 'pedido_cliente', 'reclamo', 'error', 'otro'],
      );
      expect(codes(JobStageMoveKind.reopening), codes(JobStageMoveKind.back));
      expect(
        JobStageMoveReasonCode.forKind(JobStageMoveKind.back)
            .map((c) => c.label),
        [
          'Trabajo pendiente',
          'Pedido del cliente',
          'Reclamo',
          'Marcado por error',
          'Otro',
        ],
      );
    });

    test('cada código es uno de los que acepta la base', () {
      // La última versión del comando (20261215003000, el siguiente paso)
      // agregó «Falló en la prueba».
      final migration = File(
        'supabase/migrations/20261215003000_job_next_step.sql',
      ).readAsStringSync();
      final command = migration.substring(migration
          .indexOf('create function public.transition_mechanic_job_status_v2'));
      final list = RegExp(r"not in \(([^)]*)\)").firstMatch(command)!;
      final accepted = RegExp(r"'([a-z_]+)'")
          .allMatches(list.group(1)!)
          .map((m) => m.group(1))
          .toSet();
      expect(
        JobStageMoveReasonCode.values.map((c) => c.code).toSet(),
        accepted,
      );
    });

    test('la nota vacía no viaja', () {
      expect(
        const JobStageMoveReason(JobStageMoveReasonCode.other, note: '  ').note,
        isNull,
      );
      expect(
        const JobStageMoveReason(
          JobStageMoveReasonCode.complaint,
          note: ' Pedal izquierdo ',
        ).note,
        'Pedal izquierdo',
      );
    });
  });

  group('el comando', () {
    test('sin motivo es igual al de antes de B4.2', () {
      final request = MechanicJobStatusTransitionRequest(
        jobId: 'job-1',
        statusId: 'status-2',
        operationKey: 'op-1',
        reasonNote: '  ',
      );
      expect(request.toRpcParams(), {
        'p_job_id': 'job-1',
        'p_status_id': 'status-2',
        'p_operation_key': 'op-1',
      });
    });

    test('con motivo, nota y deshacer los lleva', () {
      final request = MechanicJobStatusTransitionRequest(
        jobId: 'job-1',
        statusId: 'status-2',
        operationKey: 'op-1',
        reasonCode: 'reclamo',
        reasonNote: 'Pedal izquierdo cambiado',
        undoesTransitionId: 'transition-9',
      );
      expect(request.toRpcParams(), {
        'p_job_id': 'job-1',
        'p_status_id': 'status-2',
        'p_operation_key': 'op-1',
        'p_reason_code': 'reclamo',
        'p_reason_note': 'Pedal izquierdo cambiado',
        'p_undoes_transition_id': 'transition-9',
      });
    });

    test('el botón del siguiente paso lleva el paso, el sí y lo que se veía',
        () {
      final request = MechanicJobStatusTransitionRequest(
        jobId: 'job-1',
        statusId: 'status-2',
        operationKey: 'op-1',
        step: 'start',
        approvalChannel: 'in_person',
        seenStatusId: 'status-1',
      );
      expect(request.toRpcParams(), {
        'p_job_id': 'job-1',
        'p_status_id': 'status-2',
        'p_operation_key': 'op-1',
        'p_step': 'start',
        'p_approval_channel': 'in_person',
        'p_seen_status_id': 'status-1',
      });
    });

    test('la bandeja llama a la segunda versión, que sigue siendo durable', () {
      final outbox = File(
        'lib/modules/bikeshop/services/workshop_command_outbox.dart',
      ).readAsStringSync();
      expect(
        outbox,
        contains("WorkshopCommandKind.jobStatusTransition:\n"
            "        'transition_mechanic_job_status_v2',"),
      );
      final safety = File(
        'lib/shared/services/network/request_safety.dart',
      ).readAsStringSync();
      expect(safety, contains("'transition_mechanic_job_status_v2',"));
    });
  });

  group('deshacer', () {
    MechanicJobStatusTransitionResult result(Map<String, dynamic> receipt) =>
        MechanicJobStatusTransitionResult(
          request: MechanicJobStatusTransitionRequest(
            jobId: 'job-1',
            statusId: 'status-2',
            operationKey: 'op-1',
          ),
          receipt: receipt,
          confirmation: MechanicJobStatusTransitionConfirmation.acknowledged,
          replayAttempted: false,
        );

    test('el comprobante trae la fila del registro y el estado de antes', () {
      final read = result({
        'transition_id': 'transition-9',
        'from_status_id': 'status-1',
      });
      expect(read.transitionId, 'transition-9');
      expect(read.fromStatusId, 'status-1');
      final reread = result({'transition_id': ' ', 'from_status_id': null});
      expect(reread.transitionId, isNull);
      expect(reread.fromStatusId, isNull);
    });

    test('se ofrece sólo con cambio, fila y un estado de antes distinto', () {
      final job = MechanicJob(
        id: 'job-1',
        tenantId: 'tenant-1',
        customerId: 'customer-1',
        statusId: 'status-2',
        status: JobStatus.enCurso,
      );
      JobStatusChange change({
        bool changed = true,
        String? transitionId = 'transition-9',
        String? fromStatusId = 'status-1',
      }) =>
          JobStatusChange(
            job: job,
            changed: changed,
            transitionId: transitionId,
            fromStatusId: fromStatusId,
          );

      expect(change().canUndo, isTrue);
      expect(change(changed: false).canUndo, isFalse);
      expect(change(transitionId: null).canUndo, isFalse);
      expect(change(fromStatusId: null).canUndo, isFalse);
      expect(change(fromStatusId: 'status-2').canUndo, isFalse);
    });
  });
}
