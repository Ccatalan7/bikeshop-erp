import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'store_document_style.dart';
import 'workshop_paper.dart';

/// What the customer accepts when a bike is left, in figures: the shop's screens
/// show them. The paper prints the words ([ReceptionStep], [ReceptionCondition])
/// frozen with its version, so what was accepted always reads the same.
class ReceptionTerms {
  const ReceptionTerms({
    required this.freeDays,
    required this.dailyAmount,
    required this.capAmount,
    required this.serviceWarrantyDays,
    required this.partsWarrantyMonths,
  });

  /// Null when [value] does not say them.
  static ReceptionTerms? read(Object? value) {
    if (value is! Map) return null;
    int? whole(String key) => (value[key] as num?)?.toInt();
    final free = whole('free_days');
    if (free == null) return null;
    return ReceptionTerms(
      freeDays: free,
      dailyAmount: whole('daily_amount') ?? 0,
      capAmount: whole('cap_amount') ?? 0,
      serviceWarrantyDays: whole('service_warranty_days') ?? 0,
      partsWarrantyMonths: whole('parts_warranty_months') ?? 0,
    );
  }

  /// From the notice that it is ready.
  final int freeDays;
  final int dailyAmount;
  final int capAmount;
  final int serviceWarrantyDays;
  final int partsWarrantyMonths;

  bool get charges => dailyAmount > 0;

  /// «15 días».
  String get freeLabel => freeDays == 1 ? '1 día' : '$freeDays días';

  /// «$1.000 por día, tope $30.000».
  String get storageLabel => [
    '${workshopMoney(dailyAmount)} por día',
    if (capAmount > 0) 'tope ${workshopMoney(capAmount)}',
  ].join(', ');
}

/// A stretch of the pickup line: free, with a daily charge, abandoned.
class ReceptionStep {
  const ReceptionStep({
    required this.kind,
    required this.title,
    required this.body,
  });

  static ReceptionStep? read(Object? value) {
    if (value is! Map) return null;
    final title = paperText(value['title']), body = paperText(value['body']);
    if (title == null || body == null) return null;
    return ReceptionStep(
      kind: paperText(value['kind']) ?? '',
      title: title,
      body: body,
    );
  }

  /// `free`, `storage` or `unclaimed`.
  final String kind;
  final String title;
  final String body;

  PdfColor get color => switch (kind) {
    'free' => paperGreen,
    'storage' => paperAmber,
    _ => paperInk,
  };
}

/// «Presupuesto previo», «Garantía».
class ReceptionCondition {
  const ReceptionCondition({required this.title, required this.body});

  static ReceptionCondition? read(Object? value) {
    if (value is! Map) return null;
    final title = paperText(value['title']), body = paperText(value['body']);
    if (title == null || body == null) return null;
    return ReceptionCondition(title: title, body: body);
  }

  final String title;
  final String body;
}

/// How the customer said yes.
enum ReceptionAcceptanceWay {
  whatsapp('whatsapp_button', 'Aceptado por WhatsApp'),
  quote('quote_button', 'Aceptado con el presupuesto'),
  signature('signature', 'Firmado en el taller'),

  /// With a finger, on the page its WhatsApp message opens (20261224080000).
  link('signature_link', 'Firmado por WhatsApp');

  const ReceptionAcceptanceWay(this.code, this.title);

  final String code;
  final String title;

  static ReceptionAcceptanceWay? of(Object? code) {
    for (final way in values) {
      if (way.code == code) return way;
    }
    return null;
  }
}

/// A signature as it was drawn on the glass: lines of points, in the measures of
/// the pad. It is drawn again, never stretched.
class HandSignature {
  const HandSignature({
    required this.width,
    required this.height,
    required this.strokes,
  });

  /// `{"width": 330, "height": 200, "strokes": [[x, y, x, y, …], …]}`; null when
  /// there is nothing drawn.
  static HandSignature? read(Object? value) {
    if (value is! Map) return null;
    final width = (value['width'] as num?)?.toDouble() ?? 0;
    final height = (value['height'] as num?)?.toDouble() ?? 0;
    final strokes = [
      for (final stroke in value['strokes'] as List? ?? const [])
        if (stroke is List && stroke.length > 1)
          [
            for (var i = 0; i + 1 < stroke.length; i += 2)
              (
                x: (stroke[i] as num).toDouble(),
                y: (stroke[i + 1] as num).toDouble(),
              ),
          ],
    ];
    if (width <= 0 || height <= 0 || strokes.isEmpty) return null;
    return HandSignature(width: width, height: height, strokes: strokes);
  }

  final double width;
  final double height;
  final List<List<({double x, double y})>> strokes;

  Map<String, Object> toJson() => {
    'width': width.round(),
    'height': height.round(),
    'strokes': [
      for (final stroke in strokes)
        [
          for (final point in stroke) ...[point.x.round(), point.y.round()],
        ],
    ],
  };
}

class ReceptionAcceptance {
  const ReceptionAcceptance({
    required this.way,
    required this.at,
    this.phone,
    this.buttonText,
    this.code,
    this.signature,
  });

  static ReceptionAcceptance? read(Object? value) {
    if (value is! Map) return null;
    final way = ReceptionAcceptanceWay.of(value['method']);
    final at = paperDate(value['accepted_at']);
    if (way == null || at == null) return null;
    return ReceptionAcceptance(
      way: way,
      at: at,
      phone: paperText(value['phone']),
      buttonText: paperText(value['button_text']),
      code: paperText(value['code']),
      signature: HandSignature.read(value['signature']),
    );
  }

  final ReceptionAcceptanceWay way;
  final DateTime at;

  /// The number the button was pressed from.
  final String? phone;

  /// What that button said.
  final String? buttonText;

  /// `7F3A-91C2`: finds this acceptance in the ERP.
  final String? code;
  final HandSignature? signature;

  /// «Aceptado por WhatsApp el 23 dic 2026, 15:44 · Código 1F2A-EFF5»: the one
  /// that came before a signature, below it.
  String get inOneLine => [
    '${way.title} el ${storeDocumentShortDate(at)}, ${storeDocumentHour(at)}',
    if (code != null) 'Código $code',
  ].join(' · ');
}

/// A bike as it came in.
class ReceptionBike {
  const ReceptionBike({
    required this.name,
    this.color,
    this.size,
    this.serialNumber,
    this.state = const [],
    this.stays = const [],
  });

  final String? name;
  final String? color;
  final String? size;
  final String? serialNumber;

  /// How it arrived: «Rayón en el tubo superior».
  final List<String> state;

  /// What stays with it: «Luces», «caramayola».
  final List<String> stays;

  /// «Azul marino · talla M», «Serie WTU221C0412».
  List<String> get facts {
    final look = [?color, if (size != null) 'talla $size'].join(' · ');
    return [
      if (look.isNotEmpty) look[0].toUpperCase() + look.substring(1),
      if (serialNumber != null) 'Serie $serialNumber',
    ];
  }

  String? get stateText => state.isEmpty
      ? null
      : state.map((said) => said.endsWith('.') ? said : '$said.').join('\n');

  String? get staysText {
    if (stays.isEmpty) return null;
    final said = stays.join(', ').toLowerCase();
    return '${said[0].toUpperCase()}${said.substring(1)}.';
  }
}

/// The paper a customer gets when a bike is left, one version of it
/// (`mechanic_job_reception_documents`): what came in, how it came, what was
/// asked for and the terms. It is not a receipt nor a tax document.
class JobReceptionPdfInput {
  const JobReceptionPdfInput({
    this.id,
    required this.storeName,
    this.logoUrl,
    this.storeOrigin,
    this.city,
    required this.jobNumber,
    required this.receivedAt,
    this.customerName,
    this.customerPhone,
    this.item,
    this.bikeImageUrl,
    this.bikes = const [],
    this.asked = const [],
    this.terms,
    required this.steps,
    required this.conditions,
    this.acceptButton,
    this.signButton,
    this.acceptances = const [],
  });

  /// Null when [value] is not a reception to draw.
  static JobReceptionPdfInput? fromProjection(Object? value) {
    if (value is! Map) return null;
    final number = paperText(value['job_number']);
    final received = paperDate(value['received_at']);
    final steps = [
      for (final step in value['steps'] as List? ?? const [])
        ?ReceptionStep.read(step),
    ];
    if (number == null || received == null || steps.isEmpty) return null;
    final store = WorkshopPaperStore.read(value['storefront']);
    final customer = value['customer'];
    List<String> texts(Object? raw) => [
      for (final text in raw as List? ?? const []) ?paperText(text),
    ];
    return JobReceptionPdfInput(
      id: paperText(value['id']),
      storeName: store.name,
      logoUrl: store.logoUrl,
      storeOrigin: store.origin,
      city: paperText(value['city']),
      jobNumber: number,
      receivedAt: received,
      customerName: customer is Map ? paperText(customer['name']) : null,
      customerPhone: customer is Map ? paperText(customer['phone']) : null,
      item: paperText(value['item']),
      bikeImageUrl: paperText(value['bike_image_url']),
      bikes: [
        for (final bike
            in (value['bikes'] as List? ?? const []).whereType<Map>())
          ReceptionBike(
            name: paperText(bike['name']),
            color: paperText(bike['color']),
            size: paperText(bike['frame_size']),
            serialNumber: paperText(bike['serial_number']),
            state: texts(bike['state']),
            stays: texts(bike['stays']),
          ),
      ],
      asked: texts(value['asked']),
      terms: ReceptionTerms.read(value['terms']),
      steps: steps,
      conditions: [
        for (final one in value['conditions'] as List? ?? const [])
          ?ReceptionCondition.read(one),
      ],
      acceptButton: paperText(value['accept_button']),
      signButton: paperText(value['sign_button']),
      acceptances: [
        for (final said in value['acceptances'] as List? ?? const [])
          ?ReceptionAcceptance.read(said),
      ],
    );
  }

  /// Which version of the reception it is (`mechanic_job_reception_documents`).
  final String? id;
  final String storeName;
  final String? logoUrl;
  final String? storeOrigin;

  /// «Viña del Mar», beside the store's name.
  final String? city;
  final String jobNumber;
  final DateTime receivedAt;
  final String? customerName;
  final String? customerPhone;

  /// What was left: «Trek 3700», «bicicleta» or the component.
  final String? item;
  final String? bikeImageUrl;
  final List<ReceptionBike> bikes;

  /// The work the customer asked for, one by one.
  final List<String> asked;
  final ReceptionTerms? terms;
  final List<ReceptionStep> steps;
  final List<ReceptionCondition> conditions;

  /// The buttons of the message it travels with, while it waits for a yes: the
  /// one that accepts and the one that opens the page to sign.
  final String? acceptButton;
  final String? signButton;
  final List<ReceptionAcceptance> acceptances;

  bool get isAccepted => acceptances.isNotEmpty;

  ReceptionAcceptance? get signed => acceptances
      .where((said) => said.signature != null)
      .fold(null, (first, said) => first ?? said);

  /// What the customer sees in the chat: «Recepción PG-00781.pdf», and once
  /// accepted «Recepción PG-00781, aceptada.pdf».
  String get fileName {
    final number = jobNumber.replaceAll(RegExp(r'[^0-9A-Za-z-]'), '_');
    return 'Recepción $number${isAccepted ? ', aceptada' : ''}.pdf';
  }

  WorkshopSubject get subject =>
      bikes.length > 1 ? WorkshopSubject.bikes : WorkshopSubject.of(item);

  String get title => '${subject.yours} ${subject.stands} en el taller';

  /// «23 de diciembre de 2026, 15:40 · Camila Rojas · +56 9 5555 0101».
  String get who => [
    '${storeDocumentLongDate(receivedAt)}, ${storeDocumentHour(receivedAt)}',
    ?customerName,
    if (customerPhone case final phone?) workshopPhone(phone),
  ].join(' · ');

  /// «Cambio de cámara trasera, cambio de cadena y regulación de frenos.».
  String? get askedText {
    if (asked.isEmpty) return null;
    final said = [
      for (final (index, one) in asked.indexed)
        index == 0 ? one : one[0].toLowerCase() + one.substring(1),
    ];
    if (said.length == 1) {
      final only = said.single;
      return RegExp(r'[.!?»]$').hasMatch(only) ? only : '$only.';
    }
    return '${said.sublist(0, said.length - 1).join(', ')} y ${said.last}.';
  }

  /// How to accept it, while it waits: naming the buttons of its message.
  String get howToAccept => switch ((acceptButton, signButton)) {
    (final accept?, final sign?) =>
      'Con los botones «$accept» o «$sign», o en el taller con tu firma.',
    (final accept?, null) =>
      'Con el botón «$accept», o en el taller con tu firma.',
    _ => 'En el taller, con tu firma, o respondiendo el mensaje con que llegó.',
  };
}

/// Draws the reception: the bike and how it came above, and below a line of
/// what happens if nobody comes for it. The terms are never under 10.5 points:
/// smaller letters do not bind (Ley 19.496, art. 17).
///
/// [bike] is the bike's own image ([JobReceptionPdfInput.bikeImageUrl]). Without
/// it what is known of the bike takes the whole width.
Future<Uint8List> buildJobReceptionPdf(
  JobReceptionPdfInput reception, {
  required WorkshopPaperFonts fonts,
  Uint8List? logo,
  Uint8List? bike,
}) async {
  final paper = WorkshopPaper(
    fonts: fonts,
    storeName: reception.storeName,
    title: 'Recepción ${reception.jobNumber}',
    subject: 'Recepción y condiciones del servicio',
    logo: logo,
  );
  final image = reception.bikes.length > 1
      ? null
      : WorkshopBikeImage.read(bike);
  const top = 24.0, foot = 32.0;
  final room = workshopSheet.height - top - foot;

  // La bici es lo que cede cuando se pidió mucho; las condiciones nunca.
  late List<pw.Widget> blocks;
  var used = 0.0;
  for (final fit in _Fit.values) {
    if (fit.photo > 0 && image == null && fit != _Fit.usual) continue;
    blocks = [
      _arrived(paper, reception, image, fit),
      _terms(paper, reception),
      _yes(paper, reception),
    ];
    used = blocks.fold(0, (sum, block) => sum + paper.heightOf(block));
    if (used <= room) break;
  }
  // Lo que sobra se reparte entre los bloques, sin que se separen de más.
  final spare = math.max(room - used, 0.0);
  final air = math.min(spare / 3, image == null ? 40.0 : 22.0);
  paper.sheet([
    pw.Positioned(
      left: workshopMargin,
      right: workshopMargin,
      top: top,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          for (final (index, block) in blocks.indexed) ...[
            if (index > 0) pw.SizedBox(height: air),
            block,
          ],
        ],
      ),
    ),
    paper.foot(
      [
        reception.storeName,
        ?reception.city,
        'No es boleta ni factura',
      ].join(' · '),
      reception.storeOrigin?.replaceFirst(RegExp('^https?://(www\\.)?'), '') ??
          reception.jobNumber,
    ),
  ]);
  return paper.pdf.save();
}

/// How much room the bike takes: as drawn, and less when the request is long.
enum _Fit {
  usual(photo: 132, title: 25, small: 9.5, asked: 11.5),
  close(photo: 96, title: 22, small: 9.5, asked: 11),
  tight(photo: 64, title: 19, small: 9, asked: 10),
  bare(photo: 0, title: 18, small: 9, asked: 9.5);

  const _Fit({
    required this.photo,
    required this.title,
    required this.small,
    required this.asked,
  });

  final double photo;
  final double title;
  final double small;
  final double asked;
}

pw.Widget _arrived(
  WorkshopPaper paper,
  JobReceptionPdfInput reception,
  WorkshopBikeImage? image,
  _Fit fit,
) {
  final asked = reception.askedText;
  final shown = fit.photo > 0 ? image : null;
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      paper.letterhead(
        label: 'Recepción',
        number: reception.jobNumber,
        accent: paperAmber,
      ),
      pw.SizedBox(height: 7),
      _title(paper, reception.title, shown == null ? fit.title + 3 : fit.title),
      pw.SizedBox(height: shown == null ? 5 : 3),
      paper.text(reception.who, 10.5, color: paperMuted, line: 13.5),
      if (shown != null)
        _withPhoto(paper, reception, shown, fit)
      else
        _withoutPhoto(paper, reception, fit),
      if (asked != null) ...[
        pw.SizedBox(height: shown == null ? 14 : 8),
        _asked(paper, asked, shown == null ? fit.asked + 1.5 : fit.asked),
      ],
    ],
  );
}

/// In one line when a little less size is enough for it; a long name takes two.
pw.Widget _title(WorkshopPaper paper, String title, double size) {
  pw.Widget at(double size) => paper.text(
    title,
    size,
    font: paper.extraBold,
    color: paperNavy,
    spacing: -.3,
    line: size * 1.1,
  );
  for (var smaller = size; smaller >= size - 6; smaller--) {
    if (paper.widthOf(at(smaller)) <= workshopInner) return at(smaller);
  }
  return at(size - 3);
}

pw.Widget _withPhoto(
  WorkshopPaper paper,
  JobReceptionPdfInput reception,
  WorkshopBikeImage image,
  _Fit fit,
) {
  final details = _details(
    reception.subject,
    reception.bikes.isEmpty ? null : reception.bikes.first,
  );
  return pw.Padding(
    padding: const pw.EdgeInsets.only(top: 9),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.SizedBox(
          width: details.isEmpty ? workshopInner : 196,
          child: pw.Center(
            child: image.draw(
              width: details.isEmpty ? 230 : 196,
              height: fit.photo,
            ),
          ),
        ),
        if (details.isNotEmpty) ...[
          pw.SizedBox(width: 16),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (final (index, detail) in details.indexed) ...[
                  if (index > 0) pw.SizedBox(height: 7),
                  _detail(paper, detail, fit.small),
                ],
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

/// What is known of each bike, side by side.
pw.Widget _withoutPhoto(
  WorkshopPaper paper,
  JobReceptionPdfInput reception,
  _Fit fit,
) {
  final several = reception.bikes.length > 1;
  final columns = [
    for (final bike in reception.bikes)
      if (several)
        [
          (
            label: WorkshopSubject.of(bike.name).title,
            text: [
              ...bike.facts,
              ?bike.stateText,
              if (bike.stays.isNotEmpty)
                'Queda con ${bike.stays.join(', ').toLowerCase()}.',
            ].join('\n'),
          ),
        ]
      else
        ..._details(reception.subject, bike).map((detail) => [detail]),
  ];
  if (columns.isEmpty) return pw.SizedBox();
  final size = fit.small + (several ? 0 : 1);
  final across = several ? 2 : math.min(columns.length, 3);
  return pw.Column(
    children: [
      for (var from = 0; from < columns.length; from += across)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (var at = from; at < from + across; at++) ...[
                if (at > from) pw.SizedBox(width: 16),
                pw.Expanded(
                  child: at < columns.length
                      ? pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            for (final detail in columns[at])
                              _detail(paper, detail, size),
                          ],
                        )
                      : pw.SizedBox(),
                ),
              ],
            ],
          ),
        ),
    ],
  );
}

typedef _Detail = ({String label, String text});

List<_Detail> _details(WorkshopSubject subject, ReceptionBike? bike) {
  if (bike == null) return const [];
  return [
    if (bike.facts.isNotEmpty)
      (label: 'Bicicleta', text: bike.facts.join('\n')),
    if (bike.stateText case final state?)
      (label: 'Estado al ingresar', text: state),
    if (bike.staysText case final stays?)
      (label: 'Accesorios que quedan', text: stays),
  ];
}

pw.Widget _detail(WorkshopPaper paper, _Detail detail, double size) =>
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        paper.text(
          detail.label,
          math.max(size - 1, 8.5),
          font: paper.semiBold,
          color: paperAmberText,
          line: size + 2.5,
        ),
        if (detail.text.isNotEmpty)
          paper.text(detail.text, size, line: size + 3.5),
      ],
    );

pw.Widget _asked(WorkshopPaper paper, String asked, double size) =>
    pw.Container(
      padding: const pw.EdgeInsets.only(left: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(left: pw.BorderSide(color: paperNavy, width: 2.5)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          paper.text(
            'Servicio solicitado',
            8.5,
            font: paper.semiBold,
            color: paperMuted,
          ),
          pw.SizedBox(height: 1.5),
          paper.text(asked, size, font: paper.medium, line: size * 1.3),
        ],
      ),
    );

pw.Widget _terms(WorkshopPaper paper, JobReceptionPdfInput reception) =>
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.SizedBox(height: 13),
        _tear(),
        pw.SizedBox(height: 12),
        paper.text('Plazos de retiro', 12.5, font: paper.bold, line: 15),
        pw.SizedBox(height: 8),
        receptionSteps(paper, reception.steps),
        if (reception.conditions.isNotEmpty)
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 10),
            padding: const pw.EdgeInsets.only(top: 8),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                top: pw.BorderSide(color: paperLine, width: .8),
              ),
            ),
            child: receptionConditions(paper, reception.conditions),
          ),
      ],
    );

/// The pickup line, from the notice that it is ready on: it is on the reception
/// and on the quote of whoever has not accepted it yet.
pw.Widget receptionSteps(WorkshopPaper paper, List<ReceptionStep> steps) {
  final widths = switch (steps.length) {
    3 => [104.0, 106.0, workshopInner - 210],
    2 => [150.0, workshopInner - 150],
    _ => [for (final _ in steps) workshopInner / steps.length],
  };
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      _line([for (final step in steps) step.color], widths),
      pw.SizedBox(height: 5),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (final (index, step) in steps.indexed)
            pw.SizedBox(
              width: widths[index],
              child: pw.Padding(
                padding: pw.EdgeInsets.only(
                  right: index == steps.length - 1 ? 0 : 10,
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    paper.text(step.title, 12.5, font: paper.bold, line: 15),
                    paper.text(step.body, 10.5, line: 13.2),
                  ],
                ),
              ),
            ),
        ],
      ),
    ],
  );
}

pw.Widget receptionConditions(
  WorkshopPaper paper,
  List<ReceptionCondition> conditions,
) => pw.Row(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    for (final (index, one) in conditions.indexed) ...[
      if (index > 0) pw.SizedBox(width: 16),
      pw.Expanded(child: _term(paper, one.title, one.body)),
    ],
  ],
);

pw.Widget _term(WorkshopPaper paper, String title, String body) => pw.Column(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    paper.text(title, 10.5, font: paper.bold, line: 13.2),
    paper.text(body, 10.5, line: 13.2),
  ],
);

/// The line where a ticket is torn, from edge to edge of the sheet.
pw.Widget _tear() => pw.SizedBox(
  height: 1.4,
  child: pw.CustomPaint(
    size: const PdfPoint(workshopInner, 1.4),
    painter: (canvas, size) {
      const from = -workshopMargin, to = workshopInner + workshopMargin;
      canvas
        ..setStrokeColor(const PdfColor.fromInt(0xFFA9B8C4))
        ..setLineWidth(1.4)
        ..setLineDashPattern([4, 3])
        ..drawLine(from, .7, to, .7)
        ..strokePath()
        ..setLineDashPattern()
        ..setFillColor(const PdfColor.fromInt(0xFFE9EEF2))
        ..drawEllipse(from, .7, 7.5, 7.5)
        ..drawEllipse(to, .7, 7.5, 7.5)
        ..fillPath();
    },
  ),
);

pw.Widget _line(List<PdfColor> colors, List<double> widths) => pw.SizedBox(
  height: 13,
  child: pw.CustomPaint(
    size: const PdfPoint(workshopInner, 13),
    painter: (canvas, size) {
      var x = 0.0;
      for (final (index, color) in colors.indexed) {
        final last = index == colors.length - 1;
        canvas.setFillColor(color);
        if (index == 0 || last) {
          canvas.drawRRect(x, 3, widths[index], 7, 3.5, 3.5);
          canvas.fillPath();
        }
        // Las puntas van redondas; las uniones, rectas.
        final left = index == 0 ? x + 4 : x;
        final right = last ? x + widths[index] - 4 : x + widths[index];
        canvas
          ..drawRect(left, 3, right - left, 7)
          ..fillPath();
        x += widths[index];
      }
      x = 0;
      for (final (index, color) in colors.indexed) {
        canvas
          ..setFillColor(PdfColors.white)
          ..setStrokeColor(color)
          ..setLineWidth(3)
          ..drawEllipse(math.max(x, 5.5), 6.5, 5, 5)
          ..fillAndStrokePath();
        x += widths[index];
      }
    },
  ),
);

/// The yes: the signature and the button, whichever there is; and while there is
/// none, how to give it.
pw.Widget _yes(WorkshopPaper paper, JobReceptionPdfInput reception) {
  final signed = reception.signed;
  final others = [
    for (final said in reception.acceptances)
      if (!identical(said, signed)) said,
  ];
  final pw.Widget body;
  if (!reception.isAccepted) {
    body = _waiting(paper, reception);
  } else if (signed == null) {
    body = _given(paper, others.first, wide: true);
  } else {
    final signature = pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.SizedBox(height: 36, child: _drawn(signed.signature!)),
              pw.Container(
                padding: const pw.EdgeInsets.only(top: 3),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    top: pw.BorderSide(color: paperInk, width: .9),
                  ),
                ),
                child: paper.text(
                  reception.customerName == null
                      ? 'Firma del cliente'
                      : 'Firma de ${reception.customerName}',
                  9,
                  line: 12,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 16),
        pw.Expanded(child: _given(paper, signed)),
      ],
    );
    if (others.isNotEmpty) {
      body = pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          signature,
          for (final said in others)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6),
              child: paper.text(said.inOneLine, 9, color: paperMuted, line: 12),
            ),
        ],
      );
    } else {
      body = signature;
    }
  }
  return pw.Padding(padding: const pw.EdgeInsets.only(top: 11), child: body);
}

pw.Widget _given(
  WorkshopPaper paper,
  ReceptionAcceptance said, {
  bool wide = false,
}) {
  final when =
      '${storeDocumentShortDate(said.at)}, ${storeDocumentHour(said.at)}';
  final first = [
    when,
    if (said.phone case final phone?) workshopPhone(phone),
  ].join(' · ');
  final second = [
    if (said.buttonText case final button?
        when wide || said.way != ReceptionAcceptanceWay.signature)
      if (wide) 'Botón «$button»',
    if (said.code != null) 'Código ${said.code}',
  ].join(' · ');
  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(10, 7, 10, 7),
    decoration: const pw.BoxDecoration(
      color: paperGreenSurface,
      borderRadius: pw.BorderRadius.all(pw.Radius.circular(5)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        paper.text(
          said.way.title,
          10.5,
          font: paper.bold,
          color: paperGreenText,
          line: 14,
        ),
        paper.text(first, 9, line: 12),
        if (second.isNotEmpty) paper.text(second, 9, line: 12),
      ],
    ),
  );
}

pw.Widget _waiting(WorkshopPaper paper, JobReceptionPdfInput reception) =>
    pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(11, 8, 11, 8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: paperNavy, width: 1),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          paper.text(
            'Se acepta por WhatsApp',
            11,
            font: paper.bold,
            color: paperNavy,
            line: 14,
          ),
          paper.text(reception.howToAccept, 10.5, line: 13.2),
        ],
      ),
    );

/// The signature in its own proportions, sitting on the line.
pw.Widget _drawn(HandSignature signature) => pw.CustomPaint(
  size: const PdfPoint(168, 36),
  painter: (canvas, size) {
    var left = double.infinity, top = double.infinity;
    var right = 0.0, bottom = 0.0;
    for (final stroke in signature.strokes) {
      for (final point in stroke) {
        left = math.min(left, point.x);
        right = math.max(right, point.x);
        top = math.min(top, point.y);
        bottom = math.max(bottom, point.y);
      }
    }
    final wide = math.max(right - left, 1), tall = math.max(bottom - top, 1);
    final scale = math.min((size.x - 8) / wide, (size.y - 3) / tall);
    double x(double value) => 4 + (value - left) * scale;
    double y(double value) => size.y - 1.5 - (value - top) * scale;
    canvas
      ..setStrokeColor(paperNavy)
      ..setLineWidth(1.5)
      ..setLineCap(PdfLineCap.round)
      ..setLineJoin(PdfLineJoin.round);
    for (final stroke in signature.strokes) {
      final first = stroke.first;
      canvas.moveTo(x(first.x), y(first.y));
      if (stroke.length == 1) {
        canvas.lineTo(x(first.x) + .1, y(first.y));
      }
      // De medio en medio: la línea pasa suave por lo que dejó el dedo.
      for (var i = 1; i < stroke.length; i++) {
        final from = stroke[i - 1], to = stroke[i];
        final last = i == stroke.length - 1;
        final endX = last ? to.x : (from.x + to.x) / 2;
        final endY = last ? to.y : (from.y + to.y) / 2;
        canvas.curveTo(
          x(from.x),
          y(from.y),
          x(from.x),
          y(from.y),
          x(endX),
          y(endY),
        );
      }
      canvas.strokePath();
    }
  },
);
