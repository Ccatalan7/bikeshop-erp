import 'bikeshop_models.dart';
import 'job_phase.dart';

/// Los estados de una fase, en el orden del trabajo.
class JobStatusPhaseGroup {
  const JobStatusPhaseGroup(this.phase, this.statuses);

  final JobPhase phase;
  final List<JobStatusCustom> statuses;
}

/// Los estados del taller repartidos en las tres fases (lienzo «Fases del
/// trabajo», «Estado, al apretarlo»).
class JobStatusPhaseMenu {
  const JobStatusPhaseMenu({
    required this.phases,
    this.loose = const [],
    this.cancelled = const [],
  });

  final List<JobStatusPhaseGroup> phases;

  /// Los propios del taller que no tienen etapa.
  final List<JobStatusCustom> loose;

  /// Cancelado: se llega desde cualquier fase.
  final List<JobStatusCustom> cancelled;

  /// La fase que muestra el estado. Nula en un cancelado o uno sin etapa.
  JobPhase? phaseOfStatus(String? statusId) {
    if (statusId == null) return null;
    for (final group in phases) {
      if (group.statuses.any((status) => status.id == statusId)) {
        return group.phase;
      }
    }
    return null;
  }
}

/// El orden del trabajo dentro de cada fase. El orden manual de los estados
/// venía mezclado (REPUESTOS antes que COMENZAR): manda sólo para los que el
/// taller creó con otro código.
const List<String> _flowOrder = [
  'PENDIENTE',
  'DIAGNOSTICO',
  'GARANTA',
  'DESGLOSAR',
  'PRESUPUESTO',
  'CONTACTAR',
  'ESPERANDO_APROBACION',
  'COMENZAR',
  'EN_CURSO',
  'EN_PAUSA',
  'ESPERANDO_REPUESTOS',
  'PROBADO',
  'FINALIZADO',
  'RETIRO_SIN_SERVICIO',
  'ENTREGADO',
];

/// Reparte los estados en sus fases: primero los conocidos en el orden del
/// trabajo y después los propios del taller en su orden manual.
///
/// No salen los inactivos, «Desglosar» (ningún trabajo lo usa desde agosto)
/// ni «Garantía» fuera de un reclamo, salvo que sea el estado actual.
JobStatusPhaseMenu jobStatusesByPhase(
  Iterable<JobStatusCustom> statuses, {
  String? currentStatusId,
  bool isWarranty = false,
}) {
  String codeOf(JobStatusCustom status) => status.code.trim().toUpperCase();

  bool shown(JobStatusCustom status) {
    if (currentStatusId != null && status.id == currentStatusId) return true;
    if (!status.isActive) return false;
    return switch (codeOf(status)) {
      'DESGLOSAR' => false,
      'GARANTA' => isWarranty,
      _ => true,
    };
  }

  int flowIndex(JobStatusCustom status) {
    final index = _flowOrder.indexOf(codeOf(status));
    return index < 0 ? _flowOrder.length : index;
  }

  int byFlowThenManualOrder(JobStatusCustom a, JobStatusCustom b) {
    final flow = flowIndex(a).compareTo(flowIndex(b));
    if (flow != 0) return flow;
    final phase = a.phase.index.compareTo(b.phase.index);
    if (phase != 0) return phase;
    return a.sortOrder.compareTo(b.sortOrder);
  }

  final visible = statuses.where(shown).toList()..sort(byFlowThenManualOrder);
  final cancelled = <JobStatusCustom>[];
  final loose = <JobStatusCustom>[];
  final byPhase = <JobPhase, List<JobStatusCustom>>{};
  for (final status in visible) {
    if (codeOf(status) == 'CANCELADO') {
      cancelled.add(status);
      continue;
    }
    final phase = JobPhase.of(status.stage, statusCode: status.code);
    (phase == null ? loose : byPhase.putIfAbsent(phase, () => [])).add(status);
  }
  return JobStatusPhaseMenu(
    phases: [
      for (final phase in JobPhase.values)
        if (byPhase[phase] case final List<JobStatusCustom> inPhase)
          JobStatusPhaseGroup(phase, inPhase),
    ],
    loose: loose,
    cancelled: cancelled,
  );
}
