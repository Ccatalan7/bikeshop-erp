import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_status_stage_groups.dart';

// B4.2: el menú de estado agrupado por las cinco etapas, y la clase de un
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

List<String> _codes(JobStatusStageGroup group) =>
    [for (final status in group.statuses) status.code];

void main() {
  group('el menú por etapas', () {
    test('cinco etapas en orden, cada una en el orden del trabajo', () {
      final groups = groupJobStatusesByStage(_shop);
      expect(groups.map((group) => group.label), [
        'Recepción',
        'Con el cliente',
        'En el taller',
        'Para retirar',
        'Cerrado',
      ]);
      expect(_codes(groups[0]), ['PENDIENTE', 'DIAGNOSTICO', 'GARANTA']);
      expect(_codes(groups[1]),
          ['PRESUPUESTO', 'CONTACTAR', 'ESPERANDO_APROBACION']);
      expect(_codes(groups[2]), [
        'COMENZAR',
        'EN_CURSO',
        'EN_PAUSA',
        'ESPERANDO_REPUESTOS',
        'PROBADO',
      ]);
      expect(_codes(groups[3]), ['FINALIZADO', 'RETIRO_SIN_SERVICIO']);
      expect(_codes(groups[4]), ['ENTREGADO', 'CANCELADO']);
    });

    test('Desglosar queda oculto, salvo que sea el estado actual', () {
      final hidden = groupJobStatusesByStage(_shop);
      expect(hidden.first.statuses.map((s) => s.code),
          isNot(contains('DESGLOSAR')));
      final current = groupJobStatusesByStage(_shop, currentStatusId: '3');
      expect(current.first.statuses.map((s) => s.code), contains('DESGLOSAR'));
    });

    test('un estado inactivo no sale, salvo el actual', () {
      final statuses = [
        ..._shop,
        _status('17', 'LAVADO', JobStage.workshop,
            sortOrder: 9, isActive: false),
      ];
      expect(
        groupJobStatusesByStage(statuses)[2].statuses.map((s) => s.code),
        isNot(contains('LAVADO')),
      );
      expect(
        groupJobStatusesByStage(statuses, currentStatusId: '17')[2]
            .statuses
            .last
            .code,
        'LAVADO',
      );
    });

    test('un estado propio del taller va al final de su etapa, por su orden',
        () {
      final statuses = [
        ..._shop,
        _status('18', 'LAVADO', JobStage.workshop, sortOrder: 0),
      ];
      expect(groupJobStatusesByStage(statuses)[2].statuses.last.code, 'LAVADO');
    });

    test('un estado sin etapa va en «Sin etapa», al final', () {
      final statuses = [..._shop, _status('19', 'OTRO', null)];
      final groups = groupJobStatusesByStage(statuses);
      expect(groups.last.label, 'Sin etapa');
      expect(_codes(groups.last), ['OTRO']);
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
