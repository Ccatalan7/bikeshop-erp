import 'bikeshop_models.dart';
import 'job_stage.dart';

/// Los estados de una etapa, en el orden en que los dejaron los coworkers.
class JobStatusStageGroup {
  const JobStatusStageGroup(this.stage, this.statuses);

  /// Nula: los estados que no tienen etapa («Sin etapa»), al final.
  final JobStage? stage;
  final List<JobStatusCustom> statuses;

  String get label => stage?.label ?? 'Sin etapa';
}

/// El orden del trabajo dentro de cada etapa, como en el lienzo «Ciclo del
/// trabajo» (tablero «Tus estados, por etapas»). El orden manual de los
/// estados venía de cuando se agrupaban por fase y quedó mezclado entre
/// etapas (REPUESTOS antes que COMENZAR): manda sólo para los estados que el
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
  'CANCELADO',
];

/// El menú de estado agrupado por las cinco etapas (B4.2 del plan del ciclo
/// del trabajo). Dentro de cada etapa, primero los estados conocidos en el
/// orden del trabajo y después los propios del taller en su orden manual.
/// Los estados inactivos no salen, salvo el actual. Desglosar queda oculto
/// (ningún trabajo lo usa desde agosto), salvo que sea el actual: no se
/// borra.
List<JobStatusStageGroup> groupJobStatusesByStage(
  Iterable<JobStatusCustom> statuses, {
  String? currentStatusId,
}) {
  bool shown(JobStatusCustom status) {
    final isCurrent = currentStatusId != null && status.id == currentStatusId;
    if (isCurrent) return true;
    if (!status.isActive) return false;
    return status.code.trim().toUpperCase() != 'DESGLOSAR';
  }

  int flowIndex(JobStatusCustom status) {
    final index = _flowOrder.indexOf(status.code.trim().toUpperCase());
    return index < 0 ? _flowOrder.length : index;
  }

  int byFlowThenManualOrder(JobStatusCustom a, JobStatusCustom b) {
    final flow = flowIndex(a).compareTo(flowIndex(b));
    if (flow != 0) return flow;
    final phase = a.phase.index.compareTo(b.phase.index);
    if (phase != 0) return phase;
    return a.sortOrder.compareTo(b.sortOrder);
  }

  final visible = statuses.where(shown).toList();
  final groups = <JobStatusStageGroup>[];
  for (final stage in [...JobStage.values, null]) {
    final inStage = visible.where((status) => status.stage == stage).toList()
      ..sort(byFlowThenManualOrder);
    if (inStage.isNotEmpty) groups.add(JobStatusStageGroup(stage, inStage));
  }
  return groups;
}
