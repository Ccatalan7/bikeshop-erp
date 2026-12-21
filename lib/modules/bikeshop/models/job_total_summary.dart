import 'job_next_step.dart' show jobStepMoney;
import 'job_phase.dart';

/// El monto de un trabajo en la tabla y qué es ese monto en la fase en que va
/// (lienzo «Fases del trabajo»): un presupuesto mientras nadie lo aprueba,
/// lo aprobado en el taller y lo que falta cobrar en la entrega.
class JobTotalSummary {
  const JobTotalSummary({required this.amount, this.caption, this.detail});

  final double amount;

  /// «Presupuesto», «Aprobado», «Por cobrar», «Saldo $12.000», «Pagado».
  final String? caption;

  /// El desglose de un pago parcial, al pasar el mouse.
  final String? detail;

  String get amountLabel => jobStepMoney(amount);

  /// Nulo sin monto: la celda queda vacía.
  static JobTotalSummary? of({
    required JobPhase? phase,
    required double amount,
    double? invoiceTotal,
    double invoicePaid = 0,
    bool isQuotation = false,
    bool isStandaloneQuotation = false,
    bool approved = false,
    bool coveredWarranty = false,
    bool pendingWarranty = false,
    bool cancelled = false,
  }) {
    final shown = invoiceTotal ?? amount;
    if (shown < 1) return null;
    final invoiced = invoiceTotal != null;
    final balance = shown - invoicePaid;
    final partial = invoiced && invoicePaid >= 1 && balance >= 1;
    return JobTotalSummary(
      amount: shown,
      caption: coveredWarranty
          ? 'Garantía'
          : invoiced && balance < 1
              ? 'Pagado'
              : partial
                  ? 'Saldo ${jobStepMoney(balance)}'
                  // Sin decidir la garantía no se sabe si se cobra.
                  : pendingWarranty && !cancelled
                      ? 'Sin evaluar'
                      : isQuotation && !approved
                          ? (isStandaloneQuotation ? 'Cotizado' : 'Presupuesto')
                          : cancelled
                              ? null
                              : phase == JobPhase.handover
                                  ? 'Por cobrar'
                                  : approved
                                      ? 'Aprobado'
                                      : 'Por cobrar',
      detail: partial
          ? 'Total ${jobStepMoney(shown)}\n'
              'Pagado ${jobStepMoney(invoicePaid)}\n'
              'Saldo ${jobStepMoney(balance)}'
          : null,
    );
  }
}
