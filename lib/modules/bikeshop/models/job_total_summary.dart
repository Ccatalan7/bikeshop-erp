import 'job_next_step.dart' show jobStepMoney;
import 'job_phase.dart';

/// El monto de un trabajo en la tabla y qué es ese monto en la fase en que va
/// (lienzo «Fases del trabajo»): un presupuesto mientras nadie lo aprueba,
/// lo aprobado en el taller y lo que falta cobrar en la entrega.
class JobTotalSummary {
  const JobTotalSummary({
    required this.amount,
    this.caption,
    this.detail,
    this.balance,
  });

  final double amount;

  /// «Presupuesto», «Aprobado», «Por cobrar», «Saldo $12.000», «Pagado».
  final String? caption;

  /// El desglose de un pago parcial, al pasar el mouse.
  final String? detail;

  /// Lo que falta de un trabajo con abono; nulo en los demás.
  final double? balance;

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
      balance: partial ? balance : null,
    );
  }
}

/// Suma la columna Total de los trabajos visibles, sin contar otra vez los
/// subtotales por bicicleta. Lo que tiene abono va junto en «Con abono», con lo
/// que falta: «Saldo $100.000: $210.000» no se entendía (2026-12-29).
class JobListTotals {
  JobListTotals._(this.byCaption, this.balance);

  static const withDeposit = 'Con abono';

  final Map<String, double> byCaption;

  /// Lo que falta de los trabajos con abono.
  final double balance;

  double get total => byCaption.values.fold(0.0, (sum, value) => sum + value);

  factory JobListTotals.fromRows(Iterable<JobTotalSummary?> rows) {
    final amounts = <String, double>{};
    var balance = 0.0;
    for (final row in rows.nonNulls) {
      // En su fila, un cancelado muestra el monto sin etiqueta. Sigue siendo
      // parte del total visible y no es una deuda.
      final label =
          row.balance != null ? withDeposit : row.caption ?? 'Cancelado';
      amounts[label] = (amounts[label] ?? 0) + row.amount.round();
      balance += (row.balance ?? 0).round();
    }
    amounts.removeWhere((_, value) => value <= 0);
    // El orden de cobro no depende del orden de las filas, y cualquier etiqueta
    // nueva también se muestra.
    final labels = amounts.keys.toList()
      ..sort((a, b) {
        final order = _orderOf(a).compareTo(_orderOf(b));
        return order != 0 ? order : a.compareTo(b);
      });
    return JobListTotals._(
        Map.unmodifiable({
          for (final label in labels) label: amounts[label]!,
        }),
        balance);
  }

  static int _orderOf(String label) => switch (label) {
        'Pagado' => 0,
        withDeposit => 1,
        'Por cobrar' => 2,
        'Aprobado' => 3,
        'Presupuesto' => 4,
        'Cotizado' => 5,
        'Sin evaluar' => 6,
        'Garantía' => 7,
        _ => 8,
      };
}
