/// Las cinco etapas del ciclo del trabajo (B0.1, `job_statuses.stage`). Los
/// estados son de los coworkers y se quedan; la etapa sólo los agrupa.
enum JobStage {
  reception('recepcion', 'Recepción'),
  withCustomer('con_cliente', 'Con el cliente'),
  workshop('taller', 'En el taller'),
  readyForPickup('para_retirar', 'Para retirar'),
  closed('cerrado', 'Cerrado');

  const JobStage(this.code, this.label);

  /// El código de la base (`job_statuses.stage`).
  final String code;
  final String label;

  /// Una etapa que la app no conoce queda nula: nunca se inventa.
  static JobStage? fromCode(Object? code) {
    final value = code?.toString().trim();
    for (final stage in values) {
      if (stage.code == value) return stage;
    }
    return null;
  }
}

/// Cómo se mueve un trabajo entre etapas, igual que `job_stage_move_kind`
/// de la base (B0.1) y la fila que congela el registro (B4.1).
enum JobStageMoveKind {
  /// Dentro de la misma etapa: libre.
  free('libre'),
  forward('adelante'),
  back('atras'),
  cancellation('cancelacion'),

  /// Salir de Cerrado.
  reopening('reapertura'),

  /// Un lado sin etapa: nunca se frena ni se pregunta.
  noStage('sin_etapa');

  const JobStageMoveKind(this.code);

  final String code;

  /// La regla de las etapas pide un motivo: volver atrás entre etapas,
  /// cancelar o reabrir algo cerrado.
  bool get needsReason =>
      this == JobStageMoveKind.back ||
      this == JobStageMoveKind.cancellation ||
      this == JobStageMoveKind.reopening;

  static JobStageMoveKind of({
    required JobStage? from,
    required JobStage? to,
    required String? toCode,
  }) {
    if ((toCode ?? '').trim().toUpperCase() == 'CANCELADO') {
      return JobStageMoveKind.cancellation;
    }
    if (from == null || to == null) return JobStageMoveKind.noStage;
    if (from == JobStage.closed && to != JobStage.closed) {
      return JobStageMoveKind.reopening;
    }
    if (from == to) return JobStageMoveKind.free;
    return to.index > from.index
        ? JobStageMoveKind.forward
        : JobStageMoveKind.back;
  }
}

/// El interruptor de la regla de las etapas (B4.1,
/// `company_settings.job_stage_rules_mode`, leído con
/// `job_stage_rules_mode_v1`): apagada, en sombra (el registro anota lo que
/// habría pedido) o encendida (el menú pide el motivo). Sin fila es sombra.
enum JobStageRulesMode {
  off('off'),
  shadow('shadow'),
  on('on');

  const JobStageRulesMode(this.code);

  final String code;

  static JobStageRulesMode fromCode(Object? code) {
    final value = code?.toString().trim().toLowerCase();
    for (final mode in values) {
      if (mode.code == value) return mode;
    }
    return JobStageRulesMode.shadow;
  }
}

/// Por qué un trabajo vuelve atrás entre etapas, se cancela o se reabre
/// (B4.2, como en el lienzo). Los códigos son los que acepta
/// `transition_mechanic_job_status_v2`.
enum JobStageMoveReasonCode {
  pendingWork('trabajo_pendiente', 'Trabajo pendiente'),
  // «Volver al taller» desde terminado (flujo del trabajo, bloque 1).
  failedTest('fallo_prueba', 'Falló en la prueba'),
  customerRequest('pedido_cliente', 'Pedido del cliente'),
  complaint('reclamo', 'Reclamo'),
  notApproved('no_aprobo', 'No aprobó'),
  duplicate('duplicado', 'Duplicado'),
  mistake('error', 'Marcado por error'),
  other('otro', 'Otro');

  const JobStageMoveReasonCode(this.code, this.label);

  final String code;
  final String label;

  /// Los motivos que se ofrecen para cada clase de cambio: cancelar tiene
  /// los suyos; volver atrás y reabrir comparten los del lienzo.
  static List<JobStageMoveReasonCode> forKind(JobStageMoveKind kind) =>
      kind == JobStageMoveKind.cancellation
          ? const [notApproved, duplicate, mistake, other]
          : const [pendingWork, customerRequest, complaint, mistake, other];
}

/// El motivo elegido, con su nota opcional (hasta 500 caracteres en la base).
class JobStageMoveReason {
  const JobStageMoveReason(this.code, {String? note}) : _note = note;

  final JobStageMoveReasonCode code;
  final String? _note;

  String? get note {
    final value = _note?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}

/// La clase de un cambio de estado cuando la regla de las etapas está
/// encendida y pide motivo (volver atrás entre etapas, cancelar o reabrir);
/// nula si no pregunta: regla en sombra o apagada, sin estado de origen, el
/// mismo estado, o un cambio libre o hacia adelante (B4.2).
JobStageMoveKind? jobStageMoveNeedingReason({
  required JobStageRulesMode mode,
  required String? fromStatusId,
  required JobStage? fromStage,
  required String? toStatusId,
  required JobStage? toStage,
  required String? toCode,
}) {
  if (mode != JobStageRulesMode.on) return null;
  if (fromStatusId == null || fromStatusId == toStatusId) return null;
  final kind =
      JobStageMoveKind.of(from: fromStage, to: toStage, toCode: toCode);
  return kind.needsReason ? kind : null;
}
