import '../models/job_quote_version.dart';
import 'chat_review_service.dart' show chatReviewMoney;

/// Los textos de las versiones del presupuesto (flujo del trabajo, bloque 2),
/// iguales en el bloque de la aprobación, la tabla y la franja del chat.

/// `+$6.000`, `−$8.000`.
String jobQuoteSignedMoney(int amount) =>
    amount > 0 ? '+${chatReviewMoney(amount)}' : chatReviewMoney(amount);

/// `09/12`.
String jobQuoteShortDate(DateTime at) =>
    '${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}';

/// Lo que cambió, una línea por cambio: `+ Puños 10TEN · $6.000`,
/// `− Cable · −$5.000`, `Cadena 1 → 2 · +$15.000`, y el descuento.
List<String> jobQuoteChangeLines(JobQuoteChanges changes) {
  final lines = <String>[
    for (final line in changes.lines)
      switch (line.kind) {
        JobQuoteLineChangeKind.added =>
          '+ ${line.name} · ${chatReviewMoney(line.amount)}',
        JobQuoteLineChangeKind.removed =>
          '− ${line.name} · ${jobQuoteSignedMoney(line.amount)}',
        JobQuoteLineChangeKind.changed =>
          '${line.name}${_quantities(line)} · ${jobQuoteSignedMoney(line.amount)}',
      },
    if (changes.discount != 0)
      'Descuento · ${jobQuoteSignedMoney(-changes.discount)}',
  ];
  if (lines.isEmpty && changes.amount != 0) {
    lines.add('Total · ${jobQuoteSignedMoney(changes.amount)}');
  }
  return lines;
}

String _quantities(JobQuoteLineChange line) {
  final before = line.beforeQuantity;
  final after = line.afterQuantity;
  if (before == null || after == null || before == after) return '';
  return ' ${_quantity(before)} → ${_quantity(after)}';
}

String _quantity(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1).replaceAll('.', ',');

/// La segunda línea del estado en la tabla, para un presupuesto que salió y
/// todavía no tiene el sí: `Enviado v1 · 09/12` o `Enviado v1 · cambió
/// +$6.000`.
String? jobQuoteStatusLine(JobQuoteHistory? history) {
  final latest = history?.latest;
  if (latest == null) return null;
  final pending = history!.pending;
  if (pending != null && pending.changes.amount != 0) {
    return 'Enviado v${latest.version} · cambió '
        '${jobQuoteSignedMoney(pending.changes.amount)}';
  }
  if (pending != null) return 'Enviado v${latest.version} · cambió';
  return 'Enviado v${latest.version} · ${jobQuoteShortDate(latest.lastSentAt)}';
}

/// La línea de la franja del chat: `Enviado v1 $67.000 · Cambió +$6.000`.
String? jobQuoteMoneyLine(JobQuoteHistory? history) {
  final latest = history?.latest;
  if (latest == null) return null;
  final sent = 'Enviado v${latest.version} ${chatReviewMoney(latest.total)}';
  final pending = history!.pending;
  if (pending == null) return sent;
  if (pending.changes.amount == 0) return '$sent · Cambió';
  return '$sent · Cambió ${jobQuoteSignedMoney(pending.changes.amount)}';
}

/// El presupuesto cambió después de enviarlo.
bool jobQuoteChangedSinceSent(JobQuoteHistory? history) =>
    history?.latest != null && history!.pending != null;
