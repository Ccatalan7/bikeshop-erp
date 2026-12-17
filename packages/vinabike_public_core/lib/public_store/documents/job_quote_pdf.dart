import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../modules/website/models/website_seo_settings_aliases.dart';
import '../../shared/utils/chilean_utils.dart';
import 'store_document_style.dart';
import 'workshop_later.dart';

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

  /// «Maxxis · rueda trasera · 5 × $500».
  String? get secondLine {
    final parts = [?detail, ?eachOne];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String get totalLabel =>
      total > 0 ? ChileanUtils.formatCurrency(total) : 'Sin costo';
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
    required this.tagline,
    this.logoUrl,
    required this.legalName,
    required this.supportEmail,
    required this.supportPhone,
    required this.storeOrigin,
    required this.jobNumber,
    required this.customerName,
    required this.item,
    required this.issuedAt,
    required this.validUntil,
    required this.lines,
    this.later = const [],
    required this.subtotal,
    required this.discount,
    required this.total,
    this.approveButton,
  });

  /// Null when [value] is not a quote to draw (no number or no lines).
  static JobQuotePdfInput? fromProjection(Object? value) {
    if (value is! Map) return null;
    final number = _text(value['job_number']);
    final rawLines = value['lines'];
    if (number == null || rawLines is! List || rawLines.isEmpty) return null;
    final storefront = value['storefront'];
    String? identity(String key) {
      if (storefront is! Map || storefront['schemaVersion'] != 1) return null;
      return _text(storefront[key]);
    }

    final origin = WebsiteSeoSettingsAliases.normalizeHttpsOrigin(
      identity('storeUrl') ?? '',
    );
    final customer = value['customer'];
    final lines = [
      for (final line in rawLines.whereType<Map>())
        if (_text(line['name']) case final name?)
          JobQuotePdfLine(
            kind: _text(line['kind']) ?? 'other',
            name: name,
            detail: _text(line['detail']),
            eachOne: _text(line['each_one']),
            reason: _text(line['reason']),
            safety: line['safety'] == true,
            total: _amount(line['total']),
          ),
    ];
    if (lines.isEmpty) return null;
    return JobQuotePdfInput(
      storeName: identity('displayName') ?? 'Tienda',
      tagline: identity('tagline'),
      logoUrl: identity('logoUrl'),
      legalName: identity('legalName'),
      supportEmail: identity('supportEmail'),
      supportPhone: identity('supportPhone'),
      storeOrigin: origin.isEmpty ? null : origin,
      jobNumber: number,
      customerName: customer is Map ? _text(customer['name']) : null,
      item: _text(value['item']),
      issuedAt: _date(value['issued_at']),
      validUntil: _date(value['valid_until']),
      lines: lines,
      later: WorkshopLaterLine.listFrom(value['later']),
      subtotal: _amount(value['subtotal']),
      discount: _amount(value['discount']),
      total: _amount(value['total']),
      approveButton: _text(value['approve_button']),
    );
  }

  final String storeName;
  final String? tagline;

  /// The site's logo (`logoUrl` of the storefront identity), when it has
  /// one: [storeDocumentLogoSource] falls back to the bundled one.
  final String? logoUrl;
  final String? legalName;
  final String? supportEmail;
  final String? supportPhone;

  /// `https://vinabike.cl`, from the site's `store_url`; null when unset.
  final String? storeOrigin;
  final String jobNumber;
  final String? customerName;

  /// What was left: «Trek Marlin 7», «bicicleta» or the component.
  final String? item;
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

  /// What the customer sees in the chat: «Presupuesto PG-00671.pdf».
  String get fileName =>
      'Presupuesto ${jobNumber.replaceAll(RegExp(r'[^0-9A-Za-z-]'), '_')}.pdf';

  /// «Trek Marlin 7»; without a name, nothing (the job number says enough).
  String? get itemLabel {
    final value = item;
    if (value == null) return null;
    return value == 'bicicleta' || value == 'componente'
        ? null
        : value[0].toUpperCase() + value.substring(1);
  }

  /// How to approve it, naming the button of the message it travels with.
  /// A PDF that said «Aprobar presupuesto» under a message whose button says
  /// «Revisar y aprobar» sent the customer looking for a button that is not
  /// there.
  String get howToApprove {
    final button = approveButton;
    final how = button == null
        ? 'Apruébalo desde el mensaje de WhatsApp o respóndenos por ahí.'
        : 'Toca «$button» en el mensaje de WhatsApp o respóndenos por ahí.';
    return '$how Empezamos apenas lo apruebes; si algo cambia al trabajar, te '
        'consultamos antes.';
  }

  /// «¿Dudas? Escríbenos a … o al …», with what the store publishes.
  String? get contactLine {
    final email = supportEmail;
    final phone = supportPhone;
    if (email == null && phone == null) return null;
    final ways = [
      if (email != null) 'a $email',
      if (phone != null) 'al $phone',
    ].join(' o ');
    return '¿Dudas? Escríbenos $ways.';
  }
}

String? _text(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? _date(Object? raw) => raw == null ? null : DateTime.tryParse('$raw');

double _amount(Object? raw) =>
    raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '') ?? 0;

/// Draws the workshop quote the customer gets by WhatsApp.
///
/// [regularFont] and [boldFont] are the store's Barlow faces (TrueType): the
/// app reads them from its bundle, the HTML store from Hosting. [logo] is the
/// store's logo ([storeDocumentLogoSource]); without it the letterhead writes
/// the name.
Future<Uint8List> buildJobQuotePdf(
  JobQuotePdfInput quote, {
  required ByteData regularFont,
  required ByteData boldFont,
  Uint8List? logo,
}) async {
  final logoImage = storeDocumentLogoImage(logo);
  final regular = pw.Font.ttf(regularFont);
  final bold = pw.Font.ttf(boldFont);
  final pdf = pw.Document(
    theme: pw.ThemeData.withFont(
      base: regular,
      bold: bold,
      italic: regular,
      boldItalic: bold,
    ),
    title: 'Presupuesto ${quote.jobNumber}',
    author: quote.storeName,
    subject: 'Presupuesto del taller',
  );
  final legal = quote.legalName;
  final footerParty =
      legal != null && legal.toLowerCase() != quote.storeName.toLowerCase()
      ? '${quote.storeName} · $legal · '
      : '${quote.storeName} · ';

  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(42, 38, 42, 34),
      header: (context) => context.pageNumber == 1
          ? pw.SizedBox()
          : pw.Container(
              padding: const pw.EdgeInsets.only(bottom: 10),
              margin: const pw.EdgeInsets.only(bottom: 18),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: storeDocumentLine),
                ),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  storeDocumentWordmark(
                    quote.storeName,
                    null,
                    compact: true,
                    logo: logoImage,
                  ),
                  pw.Text(
                    quote.jobNumber,
                    style: const pw.TextStyle(
                      color: storeDocumentMuted,
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ),
      footer: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 10),
        margin: const pw.EdgeInsets.only(top: 18),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: storeDocumentLine)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Expanded(
              child: pw.Text(
                '${footerParty}Presupuesto: no es boleta ni factura.',
                style: const pw.TextStyle(
                  color: storeDocumentMuted,
                  fontSize: 8,
                ),
              ),
            ),
            pw.SizedBox(width: 16),
            pw.Text(
              'Página ${context.pageNumber} de ${context.pagesCount}',
              style: const pw.TextStyle(color: storeDocumentMuted, fontSize: 8),
            ),
          ],
        ),
      ),
      build: (context) => [
        _documentHeader(quote, logoImage),
        pw.SizedBox(height: 22),
        _infoStrip(quote),
        pw.SizedBox(height: 22),
        _linesTable(quote),
        pw.SizedBox(height: 14),
        _totalBlock(quote),
        if (quote.later.isNotEmpty) ...[
          pw.SizedBox(height: 18),
          workshopLaterBlock(quote.later, amounts: true),
        ],
        pw.SizedBox(height: 20),
        // Entero en una hoja: «¿Dudas?» solo en la segunda no dice nada.
        pw.Inseparable(child: _nextStep(quote)),
      ],
    ),
  );

  return pdf.save();
}

pw.Widget _documentHeader(JobQuotePdfInput quote, pw.ImageProvider? logo) {
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Expanded(
        child: storeDocumentWordmark(
          quote.storeName,
          quote.tagline,
          logo: logo,
        ),
      ),
      pw.SizedBox(width: 24),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: pw.BoxDecoration(
              color: storeDocumentSoftSurface,
              borderRadius: pw.BorderRadius.circular(2),
            ),
            child: pw.Text(
              'PRESUPUESTO DEL TALLER',
              style: pw.TextStyle(
                color: storeDocumentBrand,
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 0.6,
              ),
            ),
          ),
          pw.SizedBox(height: 9),
          pw.Text(
            quote.jobNumber,
            style: pw.TextStyle(
              color: storeDocumentInk,
              fontSize: 18,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (quote.itemLabel != null) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              quote.itemLabel!,
              style: pw.TextStyle(
                color: storeDocumentBrand,
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ],
      ),
    ],
  );
}

/// Who it is for, when it was made and how long it holds.
pw.Widget _infoStrip(JobQuotePdfInput quote) {
  pw.Widget cell(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.fromLTRB(12, 9, 12, 10),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label.toUpperCase(),
          style: const pw.TextStyle(
            color: storeDocumentMuted,
            fontSize: 7.5,
            letterSpacing: 0.5,
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          value,
          style: pw.TextStyle(
            color: storeDocumentInk,
            fontSize: 10.5,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      ],
    ),
  );
  return pw.Table(
    columnWidths: const {
      0: pw.FlexColumnWidth(1.3),
      1: pw.FlexColumnWidth(1),
      2: pw.FlexColumnWidth(1),
    },
    border: pw.TableBorder.all(color: storeDocumentLine),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: storeDocumentSoftSurface),
        children: [
          cell('Para', quote.customerName ?? 'Cliente'),
          cell(
            'Fecha',
            quote.issuedAt == null
                ? '—'
                : storeDocumentLongDate(quote.issuedAt!),
          ),
          cell(
            'Vale hasta',
            quote.validUntil == null
                ? '—'
                : storeDocumentLongDate(quote.validUntil!),
          ),
        ],
      ),
    ],
  );
}

/// What it is and how it was found, safety first, and what each thing costs.
/// The middle column goes away when the diagnosis says nothing.
pw.Widget _linesTable(JobQuotePdfInput quote) {
  final reasons = quote.lines.any((line) => line.reason != null);
  return pw.Table(
    columnWidths: {
      0: const pw.FlexColumnWidth(4.3),
      if (reasons) 1: const pw.FlexColumnWidth(1.9),
      (reasons ? 2 : 1): const pw.FlexColumnWidth(1.4),
    },
    // Cada fila trae su línea de abajo: con la línea de la tabla entera, la de
    // la cabecera se dibujaba dos veces.
    children: [
      // Un presupuesto largo sigue en otra página: la cabecera se repite.
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            bottom: pw.BorderSide(color: storeDocumentBrand, width: 1.2),
          ),
        ),
        children: [
          _tableHeader('Trabajo o repuesto'),
          if (reasons)
            pw.Padding(
              padding: const pw.EdgeInsets.only(left: 10),
              child: _tableHeader('Cómo está'),
            ),
          _tableHeader('Total', alignRight: true),
        ],
      ),
      for (final line in quote.lines)
        pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.top,
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: storeDocumentLine)),
          ),
          children: [
            _lineCell(line),
            if (reasons)
              pw.Padding(
                padding: const pw.EdgeInsets.fromLTRB(10, 8, 0, 8),
                child: workshopReason(line.reason, safety: line.safety),
              ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              child: pw.Text(
                line.totalLabel,
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  color: storeDocumentInk,
                  fontSize: 10.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
    ],
  );
}

pw.Widget _lineCell(JobQuotePdfLine line) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 8),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        line.name,
        style: pw.TextStyle(
          color: storeDocumentInk,
          fontSize: 10.5,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
      if (line.secondLine case final second?) ...[
        pw.SizedBox(height: 2),
        pw.Text(
          second,
          style: const pw.TextStyle(color: storeDocumentMuted, fontSize: 9),
        ),
      ],
    ],
  ),
);

pw.Widget _tableHeader(String text, {bool alignRight = false}) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 6),
  child: pw.Text(
    text,
    textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
    style: const pw.TextStyle(color: storeDocumentMuted, fontSize: 8.5),
  ),
);

pw.Widget _totalBlock(JobQuotePdfInput quote) {
  return pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.end,
    children: [
      // Parte donde parte «Cómo está».
      pw.SizedBox(
        width: 212,
        child: pw.Column(
          children: [
            if (quote.discount > 0) ...[
              _totalRow(
                'Subtotal',
                ChileanUtils.formatCurrency(quote.subtotal),
              ),
              _totalRow(
                'Descuento',
                '-${ChileanUtils.formatCurrency(quote.discount)}',
              ),
            ],
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 3),
                  child: pw.Text(
                    'Total',
                    style: pw.TextStyle(
                      color: storeDocumentInk,
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.Text(
                  ChileanUtils.formatCurrency(quote.total),
                  style: pw.TextStyle(
                    color: storeDocumentBrand,
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

pw.Widget _totalRow(String label, String value) {
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: const pw.TextStyle(color: storeDocumentMuted, fontSize: 9.5),
        ),
        pw.Text(
          value,
          style: const pw.TextStyle(color: storeDocumentInk, fontSize: 9.5),
        ),
      ],
    ),
  );
}

pw.Widget _nextStep(JobQuotePdfInput quote) {
  final contact = quote.contactLine;
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        'Cómo aprobarlo',
        style: pw.TextStyle(
          color: storeDocumentInk,
          fontSize: 12,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
      pw.SizedBox(height: 5),
      pw.Text(
        quote.howToApprove,
        style: const pw.TextStyle(
          color: storeDocumentInk,
          fontSize: 10,
          lineSpacing: 2,
        ),
      ),
      if (contact != null) ...[
        pw.SizedBox(height: 6),
        pw.Text(
          contact,
          style: const pw.TextStyle(
            color: storeDocumentMuted,
            fontSize: 9.5,
            lineSpacing: 2,
          ),
        ),
      ],
    ],
  );
}
