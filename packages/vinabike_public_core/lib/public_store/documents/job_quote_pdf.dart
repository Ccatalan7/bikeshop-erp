import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'job_reception_pdf.dart';
import 'store_document_style.dart';
import 'workshop_later.dart';
import 'workshop_paper.dart';

/// One line of the workshop quote: a service, a part or another charge, with
/// what the customer pays for it. Never its internal note nor its cost.
class JobQuotePdfLine {
  const JobQuotePdfLine({
    required this.kind,
    required this.name,
    this.detail,
    this.eachOne,
    this.reason,
    this.safety = false,
    required this.total,
  });

  /// `service`, `part` or `other`.
  final String kind;

  /// What it is, never the text of the box: «Cámara 29, válvula auto».
  final String name;

  /// The brand, and which wheel or side the line is for: «Maxxis · rueda
  /// trasera». Two wheel builds on one quote are two lines with the same name
  /// and price; without this the customer reads one charged twice
  /// (2026-12-03). Null when the line says nothing.
  final String? detail;

  /// `5 × $500`, only when they are several of the same: the two brakes are
  /// one in front and one behind, not «× 2».
  final String? eachOne;

  /// How the diagnosis found it: «Frena poco».
  final String? reason;

  /// Riding without it is dangerous.
  final bool safety;
  final double total;

  /// «5 × $500 · Maxxis · rueda trasera».
  String? get secondLine {
    final parts = [?eachOne, ?detail];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Under «Servicios» or under «Repuestos».
  bool get isWork => workshopLineIsWork(kind, name);

  String get totalLabel => total > 0 ? workshopMoney(total) : 'Sin costo';
}

/// The workshop quote as the customer gets it with the WhatsApp notice
/// «Presupuesto listo» (20261107130000): the projection
/// `job_quote_document_projection_internal`, which the HTML store reads with
/// the notice's one-time code (`workshop_notice_document_v1`). It is a quote:
/// it never claims to be a receipt or a tax document.
///
/// It says how the diagnosis found each thing and nothing the workshop wrote
/// for itself: until 2026-12-17 it printed the request and the diagnosis as
/// typed, which sometimes are a note one mechanic leaves for another.
class JobQuotePdfInput {
  const JobQuotePdfInput({
    required this.storeName,
    this.logoUrl,
    this.storeOrigin,
    required this.jobNumber,
    required this.customerName,
    required this.item,
    this.bikeImageUrl,
    this.city,
    required this.issuedAt,
    required this.validUntil,
    required this.lines,
    this.later = const [],
    required this.subtotal,
    required this.discount,
    required this.total,
    this.approveButton,
    this.steps = const [],
    this.conditions = const [],
  });

  /// Null when [value] is not a quote to draw (no number or no lines).
  static JobQuotePdfInput? fromProjection(Object? value) {
    if (value is! Map) return null;
    final number = paperText(value['job_number']);
    final rawLines = value['lines'];
    if (number == null || rawLines is! List || rawLines.isEmpty) return null;
    final store = WorkshopPaperStore.read(value['storefront']);
    final customer = value['customer'];
    final lines = [
      for (final line in rawLines.whereType<Map>())
        if (paperText(line['name']) case final name?)
          JobQuotePdfLine(
            kind: paperText(line['kind']) ?? 'other',
            name: name,
            detail: paperText(line['detail']),
            eachOne: paperText(line['each_one']),
            reason: paperText(line['reason']),
            safety: line['safety'] == true,
            total: _amount(line['total']),
          ),
    ];
    if (lines.isEmpty) return null;
    final reception = value['reception'];
    List<Object?> said(String key) =>
        reception is Map ? reception[key] as List? ?? const [] : const [];
    return JobQuotePdfInput(
      storeName: store.name,
      logoUrl: store.logoUrl,
      storeOrigin: store.origin,
      jobNumber: number,
      customerName: customer is Map ? paperText(customer['name']) : null,
      item: paperText(value['item']),
      bikeImageUrl: paperText(value['bike_image_url']),
      city: paperText(value['city']),
      issuedAt: paperDate(value['issued_at']),
      validUntil: paperDate(value['valid_until']),
      lines: lines,
      later: WorkshopLaterLine.listFrom(value['later']),
      subtotal: _amount(value['subtotal']),
      discount: _amount(value['discount']),
      total: _amount(value['total']),
      approveButton: paperText(value['approve_button']),
      steps: [for (final step in said('steps')) ?ReceptionStep.read(step)],
      conditions: [
        for (final one in said('conditions')) ?ReceptionCondition.read(one),
      ],
    );
  }

  final String storeName;

  /// The site's logo (`logoUrl` of the storefront identity), when it has
  /// one: [storeDocumentLogoSource] falls back to the bundled one.
  final String? logoUrl;

  /// `https://vinabike.cl`, from the site's `store_url`; null when unset.
  final String? storeOrigin;
  final String jobNumber;
  final String? customerName;

  /// What was left: «Trek Marlin 7», «bicicleta» or the component.
  final String? item;

  /// The bike's own image, when the shop made one.
  final String? bikeImageUrl;

  /// «Viña del Mar», beside the store's name.
  final String? city;
  final DateTime? issuedAt;
  final DateTime? validUntil;
  final List<JobQuotePdfLine> lines;

  /// What the customer left for later on this job.
  final List<WorkshopLaterLine> later;
  final double subtotal;
  final double discount;
  final double total;

  /// The button of the WhatsApp message this PDF travels with («Revisar y
  /// aprobar», «Aprobar presupuesto»): the database knows which template it
  /// sent (`workshop_notice_document_v1`). Null when it does not say.
  final String? approveButton;

  /// The terms of the reception, for a customer who has not accepted them yet:
  /// approving the quote accepts them too. Empty for everyone else.
  final List<ReceptionStep> steps;
  final List<ReceptionCondition> conditions;

  /// What the customer sees in the chat: «Presupuesto PG-00671.pdf».
  String get fileName =>
      'Presupuesto ${jobNumber.replaceAll(RegExp(r'[^0-9A-Za-z-]'), '_')}.pdf';

  /// «Trek Marlin 7»; without a name, nothing (the job number says enough).
  String? get itemLabel {
    final subject = WorkshopSubject.of(item);
    return subject.named ? subject.title : null;
  }

  static const approveTitle = 'Se aprueba por WhatsApp';

  /// How to approve it, naming the button of the message it travels with.
  /// A PDF that said «Aprobar presupuesto» under a message whose button says
  /// «Revisar y aprobar» sent the customer looking for a button that is not
  /// there.
  String get howToApprove {
    final button = approveButton;
    final how = button == null
        ? 'Desde el mensaje con que llegó.'
        : 'Con el botón «$button».';
    if (steps.isNotEmpty) {
      return '$how Al aprobar aceptas también las condiciones de arriba. No es '
          'boleta ni factura.';
    }
    return '$how Si algo cambia al trabajar, te consultamos antes. No es '
        'boleta ni factura.';
  }

  /// «Trek Marlin 7 · Camila Torres».
  String? get forWhom {
    final parts = [?itemLabel, ?customerName];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// «7 de noviembre de 2026 · Válido hasta el 21 de noviembre».
  String? get dates {
    final issued = issuedAt, valid = validUntil;
    final parts = [
      if (issued != null) storeDocumentLongDate(issued),
      if (valid != null) 'Válido hasta el ${storeDocumentDay(valid)}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

double _amount(Object? raw) =>
    raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '') ?? 0;

/// Draws the workshop quote the customer gets by WhatsApp: the list rules it
/// (owner, 2026-12-23: «lo protagonista debe ser la lista de servicio y
/// productos, a veces las listas son largas»). A long list goes on to another
/// sheet with a short heading, and the total is only on the last one.
///
/// [bike] is the bike's own image ([JobQuotePdfInput.bikeImageUrl]); without it
/// the heading takes the whole width. [logo] is the store's logo
/// ([storeDocumentLogoSource]); without it the letterhead writes the name.
Future<Uint8List> buildJobQuotePdf(
  JobQuotePdfInput quote, {
  required WorkshopPaperFonts fonts,
  Uint8List? logo,
  Uint8List? bike,
}) async {
  final paper = WorkshopPaper(
    fonts: fonts,
    storeName: quote.storeName,
    title: 'Presupuesto ${quote.jobNumber}',
    subject: 'Presupuesto del taller',
    logo: logo,
  );
  final heading = _heading(paper, quote, WorkshopBikeImage.read(bike));
  final band = _band(paper, quote);
  final bandHeight = paper.heightOf(band, width: workshopSheet.width);
  final short = paper.heightOf(
    paper.letterhead(label: ' ', number: ' ', accent: paperRed),
  );

  const top = 24.0, air = 12.0, foot = 30.0;
  final whole = workshopSheet.height - top - air;
  final first = whole - paper.heightOf(heading);
  List<List<WorkshopPiece>> laid(_Fit fit) => workshopSheets(
    _pieces(paper, quote, fit),
    first: first,
    next: whole - short,
    foot: foot,
    closing: bandHeight,
  );
  // Con dos o tres líneas las letras crecen; una lista que apenas se pasa se
  // aprieta un poco antes de abrir otra hoja.
  var sheets = laid(
    quote.lines.length + quote.later.length <= 4 ? _Fit.roomy : _Fit.usual,
  );
  for (final fit in [_Fit.close, _Fit.tight]) {
    if (sheets.length == 1) break;
    final other = laid(fit);
    if (other.length < sheets.length) sheets = other;
  }

  for (final (index, pieces) in sheets.indexed) {
    final last = index == sheets.length - 1;
    final of = '${index + 1} de ${sheets.length}';
    paper.sheet([
      pw.Positioned(
        left: workshopMargin,
        right: workshopMargin,
        top: top,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (index == 0)
              heading
            else
              paper.letterhead(
                label: ['Presupuesto', ?quote.itemLabel, '· $of'].join(' '),
                number: quote.jobNumber,
                accent: paperRed,
              ),
            for (final piece in pieces) piece.widget,
          ],
        ),
      ),
      if (last)
        pw.Positioned(left: 0, right: 0, bottom: 0, child: band)
      else
        paper.foot([quote.storeName, ?quote.city].join(' · '), of),
    ]);
  }
  return paper.pdf.save();
}

pw.Widget _heading(
  WorkshopPaper paper,
  JobQuotePdfInput quote,
  WorkshopBikeImage? bike,
) => pw.Column(
  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
  children: [
    paper.letterhead(
      label: 'Trabajo',
      number: quote.jobNumber,
      accent: paperRed,
    ),
    pw.SizedBox(height: 7),
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              paper.text(
                'Presupuesto',
                24,
                font: paper.extraBold,
                color: paperNavy,
                spacing: -.4,
              ),
              if (quote.forWhom case final whom?) ...[
                pw.SizedBox(height: 1),
                paper.text(whom, 11.5, font: paper.semiBold, line: 15),
              ],
              if (quote.dates case final dates?) ...[
                pw.SizedBox(height: 2),
                paper.text(dates, 9.6, color: paperMuted, line: 13),
              ],
            ],
          ),
        ),
        if (bike != null) ...[
          pw.SizedBox(width: 12),
          bike.draw(width: 86, height: 56),
        ],
      ],
    ),
    pw.SizedBox(height: 4),
  ],
);

/// How big the list is written. The design is [usual]; the others make a short
/// quote fill its sheet and save a sheet to one that just goes over.
enum _Fit {
  roomy(name: 13.4, second: 10.8, pad: 8.5, title: 13.2),
  usual(name: 11.4, second: 9.6, pad: 5, title: 12),
  close(name: 11.4, second: 9.6, pad: 4, title: 12, waitsInOneLine: true),
  tight(name: 11, second: 9.3, pad: 3.1, title: 11.6, waitsInOneLine: true);

  const _Fit({
    required this.name,
    required this.second,
    required this.pad,
    required this.title,
    this.waitsInOneLine = false,
  });

  final double name;
  final double second;
  final double pad;
  final double title;

  /// What can wait says its brand and its reason beside the name.
  final bool waitsInOneLine;
}

/// The list as pieces that never break: each group's title, its rows and, at
/// the end, what can wait.
List<WorkshopPiece> _pieces(
  WorkshopPaper paper,
  JobQuotePdfInput quote,
  _Fit fit,
) {
  final pieces = <WorkshopPiece>[];
  void add(pw.Widget widget, {pw.Widget? opens, pw.Widget? again}) =>
      pieces.add(
        WorkshopPiece(
          widget,
          paper.heightOf(widget),
          opens: opens != null,
          again: again,
          againHeight: again == null ? 0 : paper.heightOf(again),
        ),
      );
  void group(
    String title,
    String side,
    List<pw.Widget> rows, {
    bool waits = false,
  }) {
    if (rows.isEmpty) return;
    pw.Widget heading(String side) =>
        _groupTitle(paper, fit, title, side, waits: waits);
    final opening = heading(side);
    add(opening, opens: opening);
    for (final row in rows) {
      // Lo que no suma lo dice también en la hoja siguiente.
      add(row, again: heading(waits ? side : ''));
    }
  }

  for (final (title, work) in [('Servicios', true), ('Repuestos', false)]) {
    final lines = [
      for (final line in quote.lines)
        if (line.isWork == work) line,
    ];
    group(
      title,
      workshopMoney(lines.fold<double>(0, (sum, line) => sum + line.total)),
      [
        for (final line in lines)
          _row(
            paper,
            fit,
            name: line.name,
            second: line.secondLine,
            reason: line.reason,
            safety: line.safety,
            amount: line.totalLabel,
          ),
      ],
    );
  }
  if (quote.discount > 0) {
    add(
      _groupTitle(paper, fit, 'Descuento', '−${workshopMoney(quote.discount)}'),
    );
  }
  group('Puede esperar', 'No está en el total', [
    for (final line in quote.later)
      _row(
        paper,
        fit,
        name: line.name,
        second: line.detail,
        reason: line.reason,
        safety: line.safety,
        amount: line.amount > 0 ? '+ ${workshopMoney(line.amount)}' : '',
        waits: true,
      ),
  ], waits: true);
  if (quote.steps.isNotEmpty) {
    add(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _groupTitle(paper, fit, 'Condiciones del servicio', ''),
          pw.SizedBox(height: 9),
          receptionSteps(paper, quote.steps),
          if (quote.conditions.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            receptionConditions(paper, quote.conditions),
          ],
        ],
      ),
    );
  }
  return pieces;
}

pw.Widget _groupTitle(
  WorkshopPaper paper,
  _Fit fit,
  String title,
  String side, {
  bool waits = false,
}) {
  final ink = waits ? paperAmberText : paperNavy;
  return pw.Container(
    margin: pw.EdgeInsets.only(top: fit.pad + 4),
    padding: const pw.EdgeInsets.only(bottom: 3.5),
    decoration: pw.BoxDecoration(
      border: pw.Border(
        bottom: pw.BorderSide(
          color: waits ? paperAmber : paperNavy,
          width: waits ? 1 : 1.5,
        ),
      ),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        paper.text(title, fit.title, font: paper.bold, color: ink),
        // Las dos letras se apoyan en la misma línea.
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: .3),
          child: paper.text(
            side,
            fit.title - 1.5,
            font: waits ? paper.medium : paper.semiBold,
            color: ink,
          ),
        ),
      ],
    ),
  );
}

pw.Widget _row(
  WorkshopPaper paper,
  _Fit fit, {
  required String name,
  required String? second,
  required String? reason,
  required bool safety,
  required String amount,
  bool waits = false,
}) {
  final font = waits ? paper.medium : paper.semiBold;
  final ink = waits ? _waitingInk : paperInk;
  final beside = waits && fit.waitsInOneLine;
  final said = workshopSecondLine(
    paper,
    fit.second,
    second: second,
    reason: reason,
    safety: safety,
  );
  return pw.Container(
    padding: pw.EdgeInsets.symmetric(vertical: fit.pad),
    decoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: paperLine, width: .7)),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: beside && said != null
              ? pw.RichText(
                  text: pw.TextSpan(
                    children: [
                      paper.span('$name  ', fit.name, font: font, color: ink),
                      ...said,
                    ],
                  ),
                )
              : pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    paper.text(name, fit.name, font: font, color: ink),
                    if (said != null)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: .5),
                        child: pw.RichText(text: pw.TextSpan(children: said)),
                      ),
                  ],
                ),
        ),
        pw.SizedBox(width: 16),
        paper.text(amount, fit.name, font: font, color: ink),
      ],
    ),
  );
}

const _waitingInk = PdfColor.fromInt(0xFF3E4F5B);

/// How it is approved and how much it comes to, across the bottom.
pw.Widget _band(WorkshopPaper paper, JobQuotePdfInput quote) {
  final total = paper.text(
    workshopMoney(math.max(quote.total, 0)),
    27,
    font: paper.extraBold,
    color: PdfColors.white,
    spacing: -.5,
  );
  pw.Widget how(double size) =>
      paper.text(quote.howToApprove, size, color: paperOnNavy, line: 12.5);
  // Un total largo deja menos lugar: la letra cede antes que otra línea.
  final room = workshopInner - 18 - paper.widthOf(total);
  final fits = paper.heightOf(how(9.6), width: room) < 26;
  return pw.Container(
    color: paperNavy,
    padding: const pw.EdgeInsets.fromLTRB(
      workshopMargin,
      12,
      workshopMargin,
      13,
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              paper.text(
                JobQuotePdfInput.approveTitle,
                11.5,
                font: paper.bold,
                color: PdfColors.white,
              ),
              pw.SizedBox(height: 2),
              how(fits ? 9.6 : 9),
            ],
          ),
        ),
        pw.SizedBox(width: 18),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            paper.text('Total', 9.6, color: paperOnNavy),
            total,
          ],
        ),
      ],
    ),
  );
}
