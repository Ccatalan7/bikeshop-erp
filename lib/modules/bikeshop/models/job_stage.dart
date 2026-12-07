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
