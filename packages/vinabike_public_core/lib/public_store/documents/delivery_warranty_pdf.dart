import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../modules/website/models/website_seo_settings_aliases.dart';
import 'store_document_style.dart';
import 'workshop_later.dart';
import 'workshop_paper.dart';

/// Where the QR of a reception or a delivery takes the customer: the store's
/// page that links a new or existing account to the shop's customer record
/// (`claim_customer_portal_code_v1`, 20261104200000).
///
/// The code travels in the fragment, never in the path or the query: a
/// fragment is not sent to the server, so it stays out of request logs and
/// out of the page address Analytics records.
const customerPortalClaimPath = '/cuenta/vincular';

String customerPortalClaimUrl(String storeOrigin, String code) {
  final origin = WebsiteSeoSettingsAliases.normalizeHttpsOrigin(storeOrigin);
  return '$origin$customerPortalClaimPath#c=${Uri.encodeComponent(code)}';
}

/// One line of the job as the document lists it: what was done (a service or
/// another charge) or a part that was installed. Never a price: the price is
/// on the invoice.
class DeliveryWarrantyPdfLine {
  const DeliveryWarrantyPdfLine({
    required this.kind,
    required this.name,
    this.detail,
    required this.quantity,
    this.jobBikeId,
  });

  /// `service`, `part` or `other`.
  final String kind;

  /// What it is, never the text of the box: «Cámara 29, válvula auto».
  final String name;

  /// The brand, and which wheel or side, as on the quote: «Maxxis · rueda
  /// trasera». Null on a line that says nothing.
  final String? detail;

  /// «Enrayado + centrado · Rueda trasera · 26" · 32H».
  String get label => detail == null ? name : '$name · $detail';
  final double quantity;
  final String? jobBikeId;

  bool get isPart => !workshopLineIsWork(kind, name);

  /// `× 2` for more than one; nothing for one.
  String? get quantityLabel {
    if (quantity <= 1) return null;
    final whole = quantity == quantity.roundToDouble();
    return '× ${whole ? quantity.toInt() : quantity.toStringAsFixed(1)}';
  }
}

/// A bike of the job, as it left the shop.
class DeliveryWarrantyPdfBike {
  const DeliveryWarrantyPdfBike({
    required this.jobBikeId,
    required this.brand,
    required this.model,
    required this.year,
    required this.color,
    this.size,
    required this.serialNumber,
  });

  final String? jobBikeId;
  final String? brand;
  final String? model;
  final int? year;
  final String? color;
  final String? size;
  final String? serialNumber;

  /// «Trek Marlin 7 2022».
  String get title {
    final parts = [?brand, ?model, if (year != null) '$year'];
    return parts.isEmpty ? 'Bicicleta' : parts.join(' ');
  }

  /// «Trek Marlin 7 2022 negra», «Talla M», «Serie WTU123».
  List<String> get facts => [
    [title, ?color?.toLowerCase()].join(' '),
    if (size != null) 'Talla $size',
    if (serialNumber != null) 'Serie $serialNumber',
  ];
}

/// The delivery and warranty document, as the customer keeps it: the
/// projection of `mechanic_job_delivery_documents`
/// (`job_delivery_document_projection_internal`), which the ERP reads with
/// `ensure_job_delivery_document_v1` and the customer's account with
/// `list_my_job_delivery_documents_v1`. Both draw this same document.
///
/// It says what was done, what was installed and what was left for later, and
/// nothing the workshop wrote for itself: until 2026-12-17 it printed the
/// request, the diagnosis and the work as typed, and a customer could read as
/// the work done a note one mechanic left for another.
class DeliveryWarrantyPdfInput {
  const DeliveryWarrantyPdfInput({
    required this.storeName,
    this.logoUrl,
    required this.storeOrigin,
    this.bikeImageUrl,
    required this.jobNumber,
    required this.customerName,
    required this.deliveredAt,
    required this.serviceWarrantyDays,
    required this.serviceWarrantyExpiresAt,
    required this.partsWarrantyMonths,
    required this.partsWarrantyExpiresAt,
    required this.subjectNotes,
    required this.bikes,
    required this.lines,
    this.later = const [],
    required this.claimUrl,
  });

  /// Null when [value] is not a document (no number, no delivery date, no
  /// warranty).
  ///
  /// [claimUrl] is what its QR opens for a customer without an account: the
  /// page that makes theirs. Without it, the QR opens the account.
  static DeliveryWarrantyPdfInput? fromProjection(
    Object? value, {
    String? claimUrl,
  }) {
    if (value is! Map) return null;
    final snapshot = value['snapshot'] is Map
        ? value['snapshot'] as Map
        : const <String, Object?>{};
    final number =
        paperText(value['job_number']) ?? paperText(snapshot['job_number']);
    final deliveredAt = paperDate(value['delivered_at']);
    final serviceExpires = paperDate(value['service_warranty_expires_at']);
    final partsExpires = paperDate(value['parts_warranty_expires_at']);
    if (number == null ||
        deliveredAt == null ||
        serviceExpires == null ||
        partsExpires == null) {
      return null;
    }
    final store = WorkshopPaperStore.read(value['storefront']);
    final customer = snapshot['customer'];
    return DeliveryWarrantyPdfInput(
      storeName: store.name,
      logoUrl: store.logoUrl,
      storeOrigin: store.origin,
      bikeImageUrl: paperText(value['bike_image_url']),
      jobNumber: number,
      customerName: customer is Map ? paperText(customer['name']) : null,
      deliveredAt: deliveredAt,
      serviceWarrantyDays:
          (value['service_warranty_days'] as num?)?.toInt() ?? 0,
      serviceWarrantyExpiresAt: serviceExpires,
      partsWarrantyMonths:
          (value['parts_warranty_months'] as num?)?.toInt() ?? 0,
      partsWarrantyExpiresAt: partsExpires,
      subjectNotes: paperText(snapshot['subject_notes']),
      bikes: [
        for (final bike
            in (snapshot['bikes'] as List? ?? const []).whereType<Map>())
          DeliveryWarrantyPdfBike(
            jobBikeId: paperText(bike['job_bike_id']),
            brand: paperText(bike['brand']),
            model: paperText(bike['model']),
            year: (bike['year'] as num?)?.toInt(),
            color: paperText(bike['color']),
            size: paperText(bike['frame_size']),
            serialNumber: paperText(bike['serial_number']),
          ),
      ],
      lines: [
        for (final line
            in (snapshot['lines'] as List? ?? const []).whereType<Map>())
          if (paperText(line['name']) case final name?)
            DeliveryWarrantyPdfLine(
              kind: paperText(line['kind']) ?? 'other',
              name: name,
              detail: paperText(line['detail']),
              quantity: (line['quantity'] as num?)?.toDouble() ?? 1,
              jobBikeId: paperText(line['job_bike_id']),
            ),
      ],
      later: WorkshopLaterLine.listFrom(snapshot['later']),
      claimUrl: paperText(claimUrl),
    );
  }

  final String storeName;

  /// The site's logo (`logoUrl` of the storefront identity), when it has
  /// one: [storeDocumentLogoSource] falls back to the bundled one.
  final String? logoUrl;

  /// `https://vinabike.cl`, from the site's `store_url`; null when unset.
  final String? storeOrigin;

  /// The bike's own image, when the shop made one.
  final String? bikeImageUrl;
  final String jobNumber;
  final String? customerName;
  final DateTime deliveredAt;
  final int serviceWarrantyDays;

  /// The current end of the service warranty: an extension moves it.
  final DateTime serviceWarrantyExpiresAt;
  final int partsWarrantyMonths;
  final DateTime partsWarrantyExpiresAt;

  /// What was serviced when it is a part, not a bike («Rueda trasera 26»).
  final String? subjectNotes;
  final List<DeliveryWarrantyPdfBike> bikes;
  final List<DeliveryWarrantyPdfLine> lines;

  /// What the customer left for later, knowing it.
  final List<WorkshopLaterLine> later;
  final String? claimUrl;

  /// The file name both sides offer.
  String get fileName =>
      'comprobante_entrega_${jobNumber.replaceAll(RegExp(r'[^0-9A-Za-z-]'), '_')}.pdf';

  /// What the customer left, for the title: «Tu Trek 3700 está lista».
  WorkshopSubject get subject => bikes.length > 1
      ? WorkshopSubject.bikes
      : WorkshopSubject.of(
          subjectNotes ?? (bikes.isEmpty ? null : bikes.first.title),
        );

  String get title => '${subject.yours} ${subject.ready}';

  /// Where its QR goes: to make the account, or to the account.
  String? get accountUrl =>
      claimUrl ?? (storeOrigin == null ? null : '$storeOrigin/cuenta');

  /// «45 días», «1 día».
  String get serviceWarrantyLabel =>
      serviceWarrantyDays == 1 ? '1 día' : '$serviceWarrantyDays días';

  String get partsWarrantyLabel =>
      partsWarrantyMonths == 1 ? '1 mes' : '$partsWarrantyMonths meses';

  bool get hasParts => lines.any((line) => line.isPart);

  /// A job that installed no parts gives no parts warranty: the document, the
  /// ERP and the portal leave it out instead of promising one for nothing.
  bool get showsPartsWarranty => hasParts && partsWarrantyMonths > 0;

  bool get showsServiceWarranty => serviceWarrantyDays > 0;

  static const notCovered = 'No cubre golpes, mal uso ni desgaste normal.';
  static const legalLine = 'Sin perjuicio de la garantía legal (Ley 19.496).';
  static const accountBody =
      'Servicios, garantías y facturas en un solo lugar.';

  /// The closing line, with the store's name.
  String get thanksLine => 'Gracias por confiar en $storeName.';

  /// The lines grouped by bike when the job has more than one; one group
  /// otherwise. A line without a bike goes to the last group, untitled.
  List<({DeliveryWarrantyPdfBike? bike, List<DeliveryWarrantyPdfLine> lines})>
  get groups {
    if (bikes.length <= 1) {
      return [(bike: bikes.isEmpty ? null : bikes.first, lines: lines)];
    }
    final grouped = [
      for (final bike in bikes)
        (
          bike: bike,
          lines: [
            for (final line in lines)
              if (line.jobBikeId != null && line.jobBikeId == bike.jobBikeId)
                line,
          ],
        ),
    ];
    final known = {for (final bike in bikes) bike.jobBikeId};
    final loose = [
      for (final line in lines)
        if (line.jobBikeId == null || !known.contains(line.jobBikeId)) line,
    ];
    return [...grouped, if (loose.isNotEmpty) (bike: null, lines: loose)];
  }
}

/// Draws the delivery and warranty document the customer keeps: whose bike it
/// is, what was done to it and until when it is covered. It is not a receipt or
/// a tax document: the invoice is.
///
/// [bike] is the bike's own image ([DeliveryWarrantyPdfInput.bikeImageUrl]);
/// [logo], the store's ([storeDocumentLogoSource]), and without it the band
/// writes the name.
Future<Uint8List> buildDeliveryWarrantyPdf(
  DeliveryWarrantyPdfInput document, {
  required WorkshopPaperFonts fonts,
  Uint8List? logo,
  Uint8List? bike,
}) async {
  final paper = WorkshopPaper(
    fonts: fonts,
    storeName: document.storeName,
    title: 'Comprobante de entrega ${document.jobNumber}',
    subject: 'Entrega y garantía',
    logo: logo,
  );
  final image = WorkshopBikeImage.read(bike);
  final (:band, :height) = _band(paper, document);
  final closing = _closing(paper, document);
  final closingHeight = paper.heightOf(closing, width: workshopSheet.width);
  final letterhead = paper.letterhead(
    label: ' ',
    number: ' ',
    accent: paperGreen,
  );

  const next = 24.0, foot = 30.0, air = 8.0;
  final room = workshopSheet.height - height - closingHeight - air;

  // Un trabajo corriente cabe en una hoja: primero como está dibujado y, si se
  // pasa por poco, más junto. Sólo uno largo abre otra.
  List<List<WorkshopPiece>>? sheets;
  for (final fit in _Fit.values) {
    final pieces = [
      _party(paper, document, image, fit),
      ..._workAtOnce(paper, document, fit),
      ?_recommended(paper, document, fit),
    ];
    final tall = pieces.fold<double>(
      0,
      (sum, piece) => sum + paper.heightOf(piece),
    );
    if (tall > room) continue;
    sheets = [
      [for (final piece in pieces) WorkshopPiece(piece, 0)],
    ];
    break;
  }
  if (sheets == null) {
    final party = _party(paper, document, image, _Fit.usual);
    final rows = _workByRows(paper, document);
    final later = _recommended(paper, document, _Fit.usual);
    sheets = workshopSheets(
      [
        WorkshopPiece(party, paper.heightOf(party)),
        ...rows,
        if (later != null) WorkshopPiece(later, paper.heightOf(later)),
      ],
      first: workshopSheet.height - height,
      next: workshopSheet.height - next - paper.heightOf(letterhead),
      foot: foot,
      closing: closingHeight + air,
    );
  }

  for (final (index, pieces) in sheets.indexed) {
    final last = index == sheets.length - 1;
    final of = '${index + 1} de ${sheets.length}';
    paper.sheet([
      if (index == 0) band,
      pw.Positioned(
        left: workshopMargin,
        right: workshopMargin,
        top: index == 0 ? height : next,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (index > 0)
              paper.letterhead(
                label: 'Entrega y garantía · $of',
                number: document.jobNumber,
                accent: paperGreen,
              ),
            for (final piece in pieces) piece.widget,
          ],
        ),
      ),
      if (index == 0)
        pw.Positioned(
          right: 29,
          top: height - 32,
          child: _seal(paper, document),
        ),
      if (last)
        pw.Positioned(left: 0, right: 0, bottom: 0, child: closing)
      else
        paper.foot(document.storeName, of),
    ]);
  }
  return paper.pdf.save();
}

/// The band across the top. The title goes in one line while it leaves room for
/// the seal; a long name takes a line of its own, above it.
({pw.Widget band, double height}) _band(
  WorkshopPaper paper,
  DeliveryWarrantyPdfInput document,
) {
  pw.Widget written(String text, double size) => paper.text(
    text,
    size,
    font: paper.extraBold,
    color: PdfColors.white,
    spacing: -.35,
  );
  double? size(String text, double room, List<double> sizes) => [
    ...sizes.where((size) => paper.widthOf(written(text, size)) <= room),
    null,
  ].first;

  final subject = document.subject;
  final one = size(document.title, 241, const [25, 23.5, 22, 20.5]);
  final two = size(subject.yours, workshopInner, const [24, 21, 18]) ?? 16;
  final title = one != null
      ? written(document.title, one)
      : pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [written(subject.yours, two), written(subject.ready, two)],
        );
  final height = 72 + paper.heightOf(title);
  return (
    height: height,
    band: pw.Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: pw.Container(
        height: height,
        color: paperNavy,
        child: pw.Stack(
          children: [
            pw.Positioned(
              left: workshopMargin,
              top: 27,
              child: paper.logo(onNavy: true),
            ),
            pw.Positioned(
              right: workshopMargin,
              top: 26,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  paper.text(
                    'Entrega y garantía',
                    9,
                    color: const PdfColor.fromInt(0xFFBFD0DD),
                  ),
                  paper.text(
                    document.jobNumber,
                    12.5,
                    font: paper.bold,
                    color: PdfColors.white,
                  ),
                ],
              ),
            ),
            pw.Positioned(left: workshopMargin, top: 60, child: title),
          ],
        ),
      ),
    ),
  );
}

/// How close together the sheet is written.
enum _Fit {
  usual(name: 10.5, detail: 8.8, pad: 4, party: 94, title: 11),
  close(name: 10.3, detail: 8.6, pad: 2.6, party: 88, title: 7),
  tight(name: 9.8, detail: 8.4, pad: 1.7, party: 86, title: 5);

  const _Fit({
    required this.name,
    required this.detail,
    required this.pad,
    required this.party,
    required this.title,
  });

  final double name;
  final double detail;
  final double pad;
  final double party;

  /// The air above a group's title.
  final double title;
}

/// Whose bike it is, beside the seal.
pw.Widget _party(
  WorkshopPaper paper,
  DeliveryWarrantyPdfInput document,
  WorkshopBikeImage? image,
  _Fit fit,
) {
  final facts = document.bikes.length > 1
      ? [for (final bike in document.bikes) bike.facts.first]
      : document.bikes.length == 1
      ? document.bikes.first.facts
      : [document.subject.title];
  return pw.Container(
    height: math.max(fit.party, 34 + 13.5 * facts.length),
    // El sello baja hasta aquí: el texto termina antes.
    padding: const pw.EdgeInsets.only(top: 6, right: 121),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        if (image != null) ...[
          image.draw(width: 114, height: fit.party - 18),
          pw.SizedBox(width: 13),
        ],
        pw.Expanded(
          child: pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              paper.text(
                document.customerName ?? 'Cliente',
                13.5,
                font: paper.bold,
                line: 16.5,
              ),
              pw.SizedBox(height: 1.5),
              for (final fact in facts)
                paper.text(fact, 10, color: paperMuted, line: 13.5),
            ],
          ),
        ),
      ],
    ),
  );
}

/// What was done and what was installed, per bike when there are several. A
/// job with only one of the two takes the whole width.
List<({String? bike, List<(String, List<DeliveryWarrantyPdfLine>)> columns})>
_groups(DeliveryWarrantyPdfInput document) => [
  for (final group in document.groups)
    if (group.lines.isNotEmpty)
      (
        bike: document.groups.length > 1 ? group.bike?.title ?? 'Otros' : null,
        columns: [
          for (final (title, parts) in [
            ('Trabajo realizado', false),
            ('Repuestos instalados', true),
          ])
            if (group.lines.where((line) => line.isPart == parts).toList()
                case final lines when lines.isNotEmpty)
              (title, lines),
        ],
      ),
];

pw.Widget _beside(List<pw.Widget> cells) => pw.Row(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    for (final (index, cell) in cells.indexed) ...[
      if (index > 0) pw.SizedBox(width: 24),
      pw.Expanded(child: cell),
    ],
  ],
);

pw.Widget _groupHeading(
  WorkshopPaper paper,
  _Fit fit,
  String? bike,
  Iterable<String> titles,
) => pw.Padding(
  padding: pw.EdgeInsets.only(top: fit.title, bottom: 5),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      if (bike != null) ...[
        paper.text(bike, 10.5, font: paper.bold, color: paperNavy),
        pw.SizedBox(height: 3),
      ],
      _beside([
        for (final title in titles) paper.text(title, 12.5, font: paper.bold),
      ]),
    ],
  ),
);

/// The two lists side by side, each one with its own rhythm: a sheet that holds
/// the whole job.
List<pw.Widget> _workAtOnce(
  WorkshopPaper paper,
  DeliveryWarrantyPdfInput document,
  _Fit fit,
) => [
  for (final (:bike, :columns) in _groups(document)) ...[
    _groupHeading(paper, fit, bike, [for (final (title, _) in columns) title]),
    _beside([
      for (final (_, lines) in columns)
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [for (final line in lines) _line(paper, line, fit)],
        ),
    ]),
  ],
];

/// The same, a row at a time, so a long job goes on to another sheet.
List<WorkshopPiece> _workByRows(
  WorkshopPaper paper,
  DeliveryWarrantyPdfInput document,
) {
  const fit = _Fit.usual;
  final pieces = <WorkshopPiece>[];
  for (final (:bike, :columns) in _groups(document)) {
    final heading = _groupHeading(paper, fit, bike, [
      for (final (title, _) in columns) title,
    ]);
    final headingHeight = paper.heightOf(heading);
    pieces.add(WorkshopPiece(heading, headingHeight, opens: true));
    final rows = columns.map((column) => column.$2.length).reduce(math.max);
    for (var index = 0; index < rows; index++) {
      final row = _beside([
        for (final (_, lines) in columns)
          index < lines.length
              ? _line(paper, lines[index], fit)
              : pw.SizedBox(),
      ]);
      // En la hoja siguiente se titula sólo lo que sigue.
      final again = _groupHeading(paper, fit, bike, [
        for (final (title, lines) in columns) index < lines.length ? title : '',
      ]);
      pieces.add(
        WorkshopPiece(
          row,
          paper.heightOf(row),
          again: again,
          againHeight: headingHeight,
        ),
      );
    }
  }
  return pieces;
}

pw.Widget _line(WorkshopPaper paper, DeliveryWarrantyPdfLine line, _Fit fit) =>
    pw.Container(
      padding: pw.EdgeInsets.symmetric(vertical: fit.pad),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: paperLine, width: .7)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.RichText(
              text: pw.TextSpan(
                children: [
                  paper.span(line.name, fit.name),
                  if (line.detail case final detail?)
                    paper.span('  $detail', fit.detail, color: paperMuted),
                ],
              ),
            ),
          ),
          if (line.quantityLabel case final quantity?) ...[
            pw.SizedBox(width: 8),
            paper.text(quantity, fit.name, color: paperMuted),
          ],
        ],
      ),
    );

/// What the customer left for later, knowing it: one after the other, as a
/// person would say it. Null when there is nothing.
pw.Widget? _recommended(
  WorkshopPaper paper,
  DeliveryWarrantyPdfInput document,
  _Fit fit,
) {
  final later = document.later;
  if (later.isEmpty) return null;
  final spans = <pw.TextSpan>[];
  for (final (index, line) in later.indexed) {
    final said = workshopSecondLine(
      paper,
      fit.detail,
      second: line.detail,
      reason: line.reason,
      safety: line.safety,
    );
    spans
      ..add(paper.span(line.name, fit.name))
      ..addAll([
        if (said != null) ...[paper.span('  ', fit.detail), ...said],
        if (index < later.length - 1)
          paper.span('  /  ', fit.name, color: paperAmber),
      ]);
  }
  return pw.Container(
    margin: pw.EdgeInsets.only(top: fit.title - 1),
    padding: const pw.EdgeInsets.only(left: 10),
    decoration: const pw.BoxDecoration(
      border: pw.Border(left: pw.BorderSide(color: paperAmber, width: 2.5)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        paper.text(
          later.length == 1 ? 'Recomendación' : 'Recomendaciones',
          8.8,
          font: paper.semiBold,
          color: paperAmberText,
          line: 12,
        ),
        pw.RichText(text: pw.TextSpan(children: spans)),
      ],
    ),
  );
}

/// The warranty over the calendar and, below, the customer's account.
pw.Widget _closing(WorkshopPaper paper, DeliveryWarrantyPdfInput document) =>
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Container(
          color: _coverSurface,
          padding: const pw.EdgeInsets.fromLTRB(
            workshopMargin,
            10,
            workshopMargin,
            10,
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              paper.text('Garantía', 12.5, font: paper.bold),
              ..._calendar(paper, document),
              pw.SizedBox(height: 6),
              for (final line in [
                DeliveryWarrantyPdfInput.notCovered,
                DeliveryWarrantyPdfInput.legalLine,
              ])
                paper.text(line, 10.5, line: 13.2),
            ],
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(
            workshopMargin,
            12,
            workshopMargin,
            14,
          ),
          child: _account(paper, document),
        ),
      ],
    );

const _coverSurface = PdfColor.fromInt(0xFFEDF4F0);

/// A bar per warranty, from the day it was delivered to the day it ends.
List<pw.Widget> _calendar(
  WorkshopPaper paper,
  DeliveryWarrantyPdfInput document,
) {
  final start = storeDocumentShopDay(document.deliveredAt);
  final bars = [
    if (document.showsServiceWarranty)
      (
        label: 'Trabajo',
        until: document.serviceWarrantyExpiresAt,
        lasts: document.serviceWarrantyLabel,
        color: paperGreen,
      ),
    if (document.showsPartsWarranty)
      (
        label: 'Repuestos nuevos',
        until: document.partsWarrantyExpiresAt,
        lasts: document.partsWarrantyLabel,
        color: paperNavy,
      ),
  ];
  if (bars.isEmpty) return const [];
  double days(DateTime until) => math.max(
    1,
    storeDocumentShopDay(until).difference(start).inDays.toDouble(),
  );
  final whole = bars.map((bar) => days(bar.until)).reduce(math.max);
  double at(double day) => day / whole * workshopInner;

  // El primero de cada mes, tan seguido como quepa su nombre.
  final months = <(double, String)>[];
  for (
    var month = DateTime.utc(start.year, start.month + 1);
    month.difference(start).inDays < whole;
    month = DateTime.utc(month.year, month.month + 1)
  ) {
    months.add((
      at(month.difference(start).inDays.toDouble()),
      storeDocumentMonth(month.month),
    ));
  }
  final step = months.length < 2
      ? 1
      : (27 / (months[1].$1 - months[0].$1)).ceil();

  const rowHeight = 36.0;
  final height = rowHeight * bars.length + 16;
  return [
    pw.SizedBox(height: 5),
    pw.SizedBox(
      height: height,
      child: pw.Stack(
        children: [
          for (final (index, (left, name)) in months.indexed)
            if (index % step == 0) ...[
              pw.Positioned(
                left: left,
                top: 2,
                bottom: 14,
                child: pw.Container(
                  width: .7,
                  color: const PdfColor.fromInt(0xFFCFDCD5),
                ),
              ),
              if (left + 18 < workshopInner)
                pw.Positioned(
                  left: left + 3,
                  bottom: 1,
                  child: paper.text(name, 8.5, color: paperMuted),
                ),
            ],
          for (final (index, bar) in bars.indexed) ...[
            pw.Positioned(
              left: 0,
              top: index * rowHeight + 2,
              child: pw.Container(
                color: _coverSurface,
                padding: const pw.EdgeInsets.only(right: 5),
                child: paper.text(bar.label, 11.5, font: paper.bold),
              ),
            ),
            pw.Positioned(
              left: 0,
              right: 0,
              top: index * rowHeight + 18,
              child: _bar(
                paper,
                width: at(days(bar.until)),
                until: 'Hasta el ${storeDocumentDay(bar.until)}',
                lasts: bar.lasts,
                color: bar.color,
              ),
            ),
          ],
        ],
      ),
    ),
  ];
}

pw.Widget _bar(
  WorkshopPaper paper, {
  required double width,
  required String until,
  required String lasts,
  required PdfColor color,
}) {
  pw.Widget says(PdfColor ink) => pw.Row(
    mainAxisSize: pw.MainAxisSize.min,
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
      paper.text(until, 11.5, font: paper.bold, color: ink),
      paper.text(' · $lasts', 10, color: ink),
    ],
  );
  final label = paper.widthOf(says(paperInk));
  final beside = width + 7 + label <= workshopInner;
  final drawn = pw.Container(
    width: math.max(width, beside ? 6 : label + 18),
    height: 15,
    alignment: pw.Alignment.centerRight,
    padding: const pw.EdgeInsets.only(right: 9),
    decoration: pw.BoxDecoration(
      color: color,
      borderRadius: const pw.BorderRadius.only(
        topRight: pw.Radius.circular(7.5),
        bottomRight: pw.Radius.circular(7.5),
      ),
    ),
    child: beside ? null : says(PdfColors.white),
  );
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      drawn,
      if (beside)
        pw.Container(
          color: _coverSurface,
          margin: const pw.EdgeInsets.only(left: 4),
          padding: const pw.EdgeInsets.symmetric(horizontal: 3),
          child: says(paperInk),
        ),
    ],
  );
}

/// Where the customer finds it again. The code can also be tapped.
pw.Widget _account(WorkshopPaper paper, DeliveryWarrantyPdfInput document) {
  final url = document.accountUrl;
  final thanks = paper.text(
    '${document.thanksLine} No es boleta ni factura.',
    9.5,
    color: paperMuted,
    line: 12.5,
  );
  if (url == null) return thanks;
  return pw.UrlLink(
    destination: url,
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(
            errorCorrectLevel: pw.BarcodeQRCorrectionLevel.low,
          ),
          data: url,
          drawText: false,
          width: 50,
          height: 50,
          color: paperInk,
        ),
        pw.SizedBox(width: 13),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              paper.text(
                'Tu cuenta ${document.storeName}',
                11.5,
                font: paper.bold,
                line: 15,
              ),
              paper.text(DeliveryWarrantyPdfInput.accountBody, 9.5, line: 12.5),
              thanks,
            ],
          ),
        ),
      ],
    ),
  );
}

/// The day it was delivered, on a chainring.
pw.Widget _seal(WorkshopPaper paper, DeliveryWarrantyPdfInput document) {
  const side = 118.0, middle = side / 2;
  final day = storeDocumentShortDate(document.deliveredAt).split(' ');
  final subject = document.subject;
  final covered = document.showsServiceWarranty || document.showsPartsWarranty;
  final above =
      'ENTREGAD${subject.feminine ? 'A' : 'O'}${subject.plural ? 'S' : ''}';
  final below = covered ? 'CON GARANTÍA' : document.storeName.toUpperCase();

  // Cada letra va arriba (o abajo) de un cuadro que gira sobre su centro.
  Iterable<pw.Widget> around(String text, double top, double step) =>
      text.split('').indexed.map((letter) {
        final angle = (letter.$1 - (text.length - 1) / 2) * step;
        return pw.Transform.rotate(
          angle: top < middle ? -angle : angle,
          child: pw.SizedBox(
            width: side,
            height: side,
            child: pw.Stack(
              children: [
                pw.Positioned(
                  left: 0,
                  right: 0,
                  top: top,
                  child: pw.Center(
                    child: paper.text(
                      letter.$2,
                      9.3,
                      font: paper.bold,
                      color: PdfColors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      });
  pw.Widget centred(double top, pw.Widget child) => pw.Positioned(
    left: 0,
    right: 0,
    top: top,
    child: pw.Center(child: child),
  );

  return pw.SizedBox(
    width: side,
    height: side,
    child: pw.Stack(
      children: [
        pw.CustomPaint(
          size: const PdfPoint(side, side),
          painter: (canvas, size) => _chainring(canvas, middle),
        ),
        ...around(above, 10.8, .195),
        ...around(below, 95.4, .152),
        pw.Positioned(
          left: middle,
          top: 36.9,
          child: pw.CustomPaint(
            painter: (canvas, size) => canvas
              ..setFillColor(paperGreen)
              ..drawShape(_wrench)
              ..fillPath(evenOdd: true),
          ),
        ),
        centred(
          36.4,
          paper.text(
            day[0],
            26.5,
            font: paper.extraBold,
            color: paperGreen,
            spacing: -.6,
          ),
        ),
        centred(
          65.2,
          paper.text(
            '${day[1].toUpperCase()} ${day[2]}',
            9.4,
            font: paper.bold,
            color: paperGreen,
          ),
        ),
      ],
    ),
  );
}

/// A 34-tooth ring with a white edge, so it reads over the band and over the
/// sheet, and the white plate where the date goes.
void _chainring(PdfGraphics canvas, double middle) {
  const teeth = 34, step = 2 * math.pi / teeth;
  for (final (outer, inner, color) in [
    (58.4, 53.7, PdfColors.white),
    (56.2, 51.7, paperGreen),
  ]) {
    for (var tooth = 0; tooth < teeth; tooth++) {
      for (final (index, (turn, radius)) in [
        (-.30, inner),
        (-.13, outer),
        (.13, outer),
        (.30, inner),
      ].indexed) {
        final angle = (tooth + turn) * step;
        final x = middle + radius * math.cos(angle);
        final y = middle + radius * math.sin(angle);
        tooth == 0 && index == 0 ? canvas.moveTo(x, y) : canvas.lineTo(x, y);
      }
    }
    canvas
      ..closePath()
      ..setFillColor(color)
      ..fillPath();
  }
  canvas
    ..setFillColor(PdfColors.white)
    ..drawEllipse(middle, middle, 33.4, 33.4)
    ..fillPath()
    ..drawEllipse(middle - 41.7, middle, 1.7, 1.7)
    ..drawEllipse(middle + 41.7, middle, 1.7, 1.7)
    ..fillPath()
    ..setStrokeColor(paperGreen)
    ..setLineWidth(.9)
    ..drawEllipse(middle, middle, 30.7, 30.7)
    ..strokePath();
}

/// The logo's wrench, lying down around its own centre.
const _wrench =
    'M-6.3 -.96 H2.76 A2.58 2.58 0 0 1 6.48 -2.28 L4.56 -.87 V.87 '
    'L6.48 2.28 A2.58 2.58 0 0 1 2.76 .96 H-4.02 '
    'A2.22 2.22 0 1 1 -4.02 -.96 Z '
    'M-5.88 -.93 L-5.07 0 L-5.88 .93 L-6.9 .48 V-.48 Z';
