import 'package:pdf/widgets.dart' as pw;

import '../../shared/utils/chilean_utils.dart';
import 'store_document_style.dart';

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

/// How the diagnosis found a line, in the column both papers share: what is
/// dangerous to leave stands out by its weight, not only by its colour.
pw.Widget workshopReason(String? reason, {bool safety = false}) => pw.Text(
  reason ?? '',
  style: pw.TextStyle(
    color: safety ? storeDocumentUrgent : storeDocumentInk,
    fontSize: 9.5,
    fontWeight: safety ? pw.FontWeight.bold : pw.FontWeight.normal,
  ),
);

/// «Para más adelante», with what it costs when [amounts] is true.
///
/// The block never breaks between pages, so a long list ends in «y 4 más».
pw.Widget workshopLaterBlock(
  List<WorkshopLaterLine> lines, {
  bool amounts = false,
}) {
  final shown = lines.length > 12 ? lines.sublist(0, 11) : lines;
  final rest = lines.sublist(shown.length);
  final reasons = lines.any((line) => line.reason != null);
  final showsAmounts = amounts && lines.any((line) => line.amount > 0);

  pw.TableRow row({
    required String name,
    String? detail,
    String? reason,
    bool safety = false,
    required double amount,
  }) => pw.TableRow(
    children: [
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              name,
              style: pw.TextStyle(
                color: storeDocumentInk,
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            if (detail != null) ...[
              pw.SizedBox(height: 1.5),
              pw.Text(
                detail,
                style: const pw.TextStyle(
                  color: storeDocumentMuted,
                  fontSize: 8.5,
                ),
              ),
            ],
          ],
        ),
      ),
      if (reasons)
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(10, 6, 0, 6),
          child: workshopReason(reason, safety: safety),
        ),
      if (showsAmounts)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 6),
          child: pw.Text(
            amount > 0 ? ChileanUtils.formatCurrency(amount) : '',
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              color: storeDocumentInk,
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
    ],
  );

  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(14, 12, 14, 7),
    decoration: pw.BoxDecoration(
      color: storeDocumentSoftSurface,
      borderRadius: pw.BorderRadius.circular(4),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'Para más adelante',
          style: pw.TextStyle(
            color: storeDocumentInk,
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 5),
        pw.Table(
          // «Cómo está» cae donde ya hay una columna: la de la tabla del
          // presupuesto, o la de los repuestos en el comprobante.
          columnWidths: {
            0: pw.FlexColumnWidth(showsAmounts ? 4.33 : 3.85),
            if (reasons) 1: pw.FlexColumnWidth(showsAmounts ? 1.87 : 3.75),
            if (showsAmounts) (reasons ? 2 : 1): const pw.FlexColumnWidth(1.4),
          },
          border: const pw.TableBorder(
            top: pw.BorderSide(color: storeDocumentLine),
            horizontalInside: pw.BorderSide(color: storeDocumentLine),
          ),
          children: [
            for (final line in shown)
              row(
                name: line.name,
                detail: line.detail,
                reason: line.reason,
                safety: line.safety,
                amount: line.amount,
              ),
            if (rest.isNotEmpty)
              row(
                name: 'y ${rest.length} más',
                amount: rest.fold(0, (sum, line) => sum + line.amount),
              ),
          ],
        ),
      ],
    ),
  );
}

String? _text(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}
