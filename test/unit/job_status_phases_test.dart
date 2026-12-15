import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_status_phases.dart';

// El menú de estado por fase (lienzo «Fases del trabajo»), y la clase de un
// cambio igual que job_stage_move_kind de la base.

JobStatusCustom _status(
  String id,
  String code,
  JobStage? stage, {
  StatusPhase phase = StatusPhase.inProgress,
  int sortOrder = 0,
  bool isActive = true,
}) =>
    JobStatusCustom(
      id: id,
      tenantId: 't',
      name: code,
      code: code,
      phase: phase,
      sortOrder: sortOrder,
      isActive: isActive,
      stage: stage,
    );

// Los 16 estados del taller con la fase y el orden manual de producción
// (2026-12-07): el orden manual venía mezclado entre etapas.
final _shop = [
  _status('1', 'DIAGNOSTICO', JobStage.reception, sortOrder: 1),
  _status('2', 'GARANTA', JobStage.reception, sortOrder: 6),
  _status('3', 'DESGLOSAR', JobStage.reception, sortOrder: 8),
  _status('4', 'PENDIENTE', JobStage.reception, phase: StatusPhase.todo),
  _status('5', 'ESPERANDO_APROBACION', JobStage.withCustomer),
  _status('6', 'PRESUPUESTO', JobStage.withCustomer, sortOrder: 5),
  _status('7', 'CONTACTAR', JobStage.withCustomer,
      phase: StatusPhase.todo, sortOrder: 1),
  _status('8', 'PROBADO', JobStage.workshop,
      phase: StatusPhase.complete, sortOrder: 2),
  _status('9', 'ESPERANDO_REPUESTOS', JobStage.workshop, sortOrder: 2),
  _status('10', 'EN_CURSO', JobStage.workshop, sortOrder: 3),
  _status('11', 'COMENZAR', JobStage.workshop, sortOrder: 4),
  _status('12', 'EN_PAUSA', JobStage.workshop, sortOrder: 7),
  _status('13', 'RETIRO_SIN_SERVICIO', JobStage.readyForPickup,
      phase: StatusPhase.complete),
  _status('14', 'FINALIZADO', JobStage.readyForPickup,
      phase: StatusPhase.complete, sortOrder: 1),
  _status('15', 'ENTREGADO', JobStage.closed,
      phase: StatusPhase.complete, sortOrder: 3),
  _status('16', 'CANCELADO', JobStage.closed,
      phase: StatusPhase.complete, sortOrder: 4),
];

List<String> _codes(Iterable<JobStatusCustom> statuses) =>
    [for (final status in statuses) status.code];

List<String> _inPhase(JobStatusPhaseMenu menu, JobPhase phase) =>
    _codes(menu.phases.firstWhere((group) => group.phase == phase).statuses);

void main() {
  group('el menú por fases', () {
    test('tres fases, cada una en el orden del trabajo, y Cancelado aparte',
        () {
      final menu = jobStatusesByPhase(_shop);
      expect(menu.phases.map((group) => group.phase.label),
          ['Recepción', 'Taller', 'Entrega']);
      expect(_inPhase(menu, JobPhase.reception), [
        'PENDIENTE',
        'DIAGNOSTICO',
        'PRESUPUESTO',
        'CONTACTAR',
        'ESPERANDO_APROBACION',
      ]);
      expect(_inPhase(menu, JobPhase.workshop), [
        'COMENZAR',
        'EN_CURSO',
        'EN_PAUSA',
        'ESPERANDO_REPUESTOS',
        'PROBADO',
      ]);
      expect(_inPhase(menu, JobPhase.handover),
          ['FINALIZADO', 'RETIRO_SIN_SERVICIO', 'ENTREGADO']);
      expect(_codes(menu.cancelled), ['CANCELADO']);
      expect(menu.loose, isEmpty);
    });

    test('Garantía sale sólo en un reclamo', () {
      expect(_inPhase(jobStatusesByPhase(_shop), JobPhase.reception),
          isNot(contains('GARANTA')));
      expect(
        _inPhase(
            jobStatusesByPhase(_shop, isWarranty: true), JobPhase.reception),
        contains('GARANTA'),
      );
    });

    test('el estado actual sale siempre, aunque esté retirado', () {
      final menu = jobStatusesByPhase(_shop, currentStatusId: '3');
      expect(_inPhase(menu, JobPhase.reception), contains('DESGLOSAR'));
      expect(_inPhase(jobStatusesByPhase(_shop), JobPhase.reception),
          isNot(contains('DESGLOSAR')));

      final inactive = [
        ..._shop,
        _status('17', 'LAVADO', JobStage.workshop, isActive: false),
      ];
      expect(_inPhase(jobStatusesByPhase(inactive), JobPhase.workshop),
          isNot(contains('LAVADO')));
      expect(
        _inPhase(jobStatusesByPhase(inactive, currentStatusId: '17'),
            JobPhase.workshop),
        contains('LAVADO'),
      );
    });

    test('un estado propio del taller va al final de su fase', () {
      final menu = jobStatusesByPhase([
        ..._shop,
        _status('18', 'LAVADO', JobStage.workshop, sortOrder: 0),
      ]);
      expect(_inPhase(menu, JobPhase.workshop).last, 'LAVADO');
    });

    test('un estado sin etapa no se pierde', () {
      final menu = jobStatusesByPhase([..._shop, _status('19', 'OTRO', null)]);
      expect(_codes(menu.loose), ['OTRO']);
    });

    test('se abre la fase del estado actual', () {
      final menu = jobStatusesByPhase(_shop);
      expect(menu.phaseOfStatus('10'), JobPhase.workshop);
      expect(menu.phaseOfStatus('14'), JobPhase.handover);
      expect(menu.phaseOfStatus('16'), isNull);
      expect(menu.phaseOfStatus(null), isNull);
    });
  });

  group('la clase de un cambio', () {
    JobStageMoveKind kind(JobStage? from, JobStage? to, [String? code]) =>
        JobStageMoveKind.of(from: from, to: to, toCode: code);

    test('igual que job_stage_move_kind', () {
      expect(kind(JobStage.workshop, JobStage.workshop), JobStageMoveKind.free);
      expect(kind(JobStage.withCustomer, JobStage.workshop),
          JobStageMoveKind.forward);
      expect(kind(JobStage.readyForPickup, JobStage.workshop),
          JobStageMoveKind.back);
      expect(
          kind(JobStage.closed, JobStage.workshop), JobStageMoveKind.reopening);
      expect(kind(JobStage.workshop, JobStage.closed, 'CANCELADO'),
          JobStageMoveKind.cancellation);
      expect(kind(null, JobStage.workshop), JobStageMoveKind.noStage);
    });

    test('piden motivo volver atrás, cancelar y reabrir', () {
      expect(
        [
          for (final kind in JobStageMoveKind.values)
            if (kind.needsReason) kind.code,
        ],
        ['atras', 'cancelacion', 'reapertura'],
      );
    });
  });
}
