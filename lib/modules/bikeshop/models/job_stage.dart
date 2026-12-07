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
