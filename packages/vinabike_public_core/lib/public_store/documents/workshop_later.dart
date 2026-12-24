/// What a customer left for later on a job, as the two workshop papers say it
/// (`job_paper_later_internal`, 20261217230000): the quote with what it costs,
/// the delivery document without prices. Only what the customer already knew:
/// it was on a quote they got, or they said no to it.
class WorkshopLaterLine {
  const WorkshopLaterLine({
    required this.name,
    this.detail,
    this.reason,
    this.safety = false,
    this.amount = 0,
  });

  final String name;

  /// The brand, the wheel or the side: «Saiguan · adelante y atrás».
  final String? detail;

  /// How the diagnosis found it: «Para cambiar atrás».
  final String? reason;

  /// Riding without it is dangerous.
  final bool safety;
  final double amount;

  static List<WorkshopLaterLine> listFrom(Object? value) => [
    if (value is List)
      for (final line in value.whereType<Map>())
        if (_text(line['name']) case final name?)
          WorkshopLaterLine(
            name: name,
            detail: _text(line['detail']),
            reason: _text(line['reason']),
            safety: line['safety'] == true,
            amount: (line['amount'] as num?)?.toDouble() ?? 0,
          ),
  ];
}

String? _text(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}
