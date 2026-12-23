/// Uno de los presupuestos que salen de un mismo diagnóstico, y cuánto suma.
class QuoteKindTotal {
  const QuoteKindTotal(this.key, this.total, {this.about = false});

  final String key;
  final num total;

  /// Lleva repuestos sin elegir, con el precio del que se ofrece primero.
  final bool about;

  static const labels = {
    'essential': 'Esencial',
    'recommended': 'Recomendado',
    'complete': 'Completo',
  };
  String get label => labels[key]!;
}
