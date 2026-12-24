import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../modules/website/models/website_seo_settings_aliases.dart';
import 'store_document_style.dart';

/// What the three workshop papers share —reception, quote and delivery—: the
/// sheet, the letters, the cut line under the letterhead and how a name or a
/// phone reads. Each one keeps its own personality (owner, 2026-12-23;
/// `docs/architecture/documentos-para-el-cliente.md`).
const workshopSheet = PdfPageFormat(420, 595);
const workshopMargin = 34.0;
const workshopInner = 352.0;

const paperNavy = PdfColor.fromInt(0xFF0B3558);
const paperInk = PdfColor.fromInt(0xFF15232E);
const paperMuted = PdfColor.fromInt(0xFF5E6D78);
const paperGreen = PdfColor.fromInt(0xFF1F7A54);
const paperAmber = PdfColor.fromInt(0xFFD98A1F);
const paperAmberText = PdfColor.fromInt(0xFFA35408);
const paperRed = PdfColor.fromInt(0xFFB3261E);
const paperLine = PdfColor.fromInt(0xFFDDE4E9);
const paperOnNavy = PdfColor.fromInt(0xFFCFDCE6);
const paperGreenText = PdfColor.fromInt(0xFF14603F);
const paperGreenSurface = PdfColor.fromInt(0xFFEAF4EF);

/// The store a projection names (`storefront_identity_internal`): what goes in
/// the letterhead and where its pages are.
class WorkshopPaperStore {
  const WorkshopPaperStore({required this.name, this.logoUrl, this.origin});

  factory WorkshopPaperStore.read(Object? storefront) {
    String? said(String key) {
      if (storefront is! Map || storefront['schemaVersion'] != 1) return null;
      return paperText(storefront[key]);
    }

    final origin = WebsiteSeoSettingsAliases.normalizeHttpsOrigin(
      said('storeUrl') ?? '',
    );
    return WorkshopPaperStore(
      name: said('displayName') ?? 'Tienda',
      logoUrl: said('logoUrl'),
      origin: origin.isEmpty ? null : origin,
    );
  }

  final String name;
  final String? logoUrl;

  /// `https://vinabike.cl`; null when the site has no address.
  final String? origin;
}

String? paperText(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? paperDate(Object? raw) =>
    raw == null ? null : DateTime.tryParse('$raw');

/// The Barlow faces the papers are written with (TrueType). The app reads them
/// from its bundle and the HTML store from Hosting: the same files.
class WorkshopPaperFonts {
  const WorkshopPaperFonts({
    required this.regular,
    required this.medium,
    required this.semiBold,
    required this.bold,
    required this.extraBold,
  });

  /// [face] reads one by its file name: `Barlow-SemiBold`.
  static Future<WorkshopPaperFonts> load(
    Future<ByteData> Function(String face) face,
  ) async {
    // Flutter answers a font it already read with a `SynchronousFuture`, which
    // `Future.wait` does not count: each read is awaited in its own.
    Future<ByteData> read(String weight) async => await face('Barlow-$weight');
    final faces = await Future.wait([
      read('Regular'),
      read('Medium'),
      read('SemiBold'),
      read('Bold'),
      read('ExtraBold'),
    ]);
    return WorkshopPaperFonts(
      regular: faces[0],
      medium: faces[1],
      semiBold: faces[2],
      bold: faces[3],
      extraBold: faces[4],
    );
  }

  final ByteData regular;
  final ByteData medium;
  final ByteData semiBold;
  final ByteData bold;
  final ByteData extraBold;
}

/// A paper being drawn: its letters, its logo and how tall each piece is, which
/// is what decides where a long list goes on to another sheet.
class WorkshopPaper {
  WorkshopPaper({
    required WorkshopPaperFonts fonts,
    required this.storeName,
    required String title,
    required String subject,
    Uint8List? logo,
  }) : regular = pw.Font.ttf(fonts.regular),
       medium = pw.Font.ttf(fonts.medium),
       semiBold = pw.Font.ttf(fonts.semiBold),
       bold = pw.Font.ttf(fonts.bold),
       extraBold = pw.Font.ttf(fonts.extraBold),
       _logo = logo,
       pdf = pw.Document(title: title, author: storeName, subject: subject);

  final String storeName;
  final pw.Document pdf;
  final pw.Font regular;
  final pw.Font medium;
  final pw.Font semiBold;
  final pw.Font bold;
  final pw.Font extraBold;
  final Uint8List? _logo;

  late final _theme = pw.ThemeData.withFont(base: regular, bold: bold);
  late final _measuring = pw.Context(
    document: pdf.document,
  ).inheritFrom(_theme);

  late final _onWhite = storeDocumentLogoImage(_logo);
  late final _onNavy = storeDocumentLogoOnDark(_logo);

  /// Barlow's own line: 1,2 times its size.
  static const _naturalLine = 1.2;

  pw.TextStyle style(
    double size, {
    pw.Font? font,
    PdfColor color = paperInk,
    double spacing = 0,
    double? line,
  }) => pw.TextStyle(
    font: font ?? regular,
    fontSize: size,
    color: color,
    letterSpacing: spacing,
    lineSpacing: line == null ? 0 : line - size * _naturalLine,
  );

  pw.Widget text(
    String value,
    double size, {
    pw.Font? font,
    PdfColor color = paperInk,
    double spacing = 0,
    double? line,
    pw.TextAlign? align,
    int? maxLines,
  }) => pw.Text(
    value,
    textAlign: align,
    maxLines: maxLines,
    overflow: maxLines == null ? null : pw.TextOverflow.clip,
    style: style(size, font: font, color: color, spacing: spacing, line: line),
  );

  pw.TextSpan span(
    String value,
    double size, {
    pw.Font? font,
    PdfColor color = paperInk,
  }) => pw.TextSpan(
    text: value,
    style: style(size, font: font, color: color),
  );

  double heightOf(pw.Widget widget, {double width = workshopInner}) =>
      pw.Widget.measure(
        widget,
        context: _measuring,
        constraints: pw.BoxConstraints(maxWidth: width),
      ).y;

  double widthOf(pw.Widget widget) => pw.Widget.measure(
    widget,
    context: _measuring,
    constraints: const pw.BoxConstraints(),
  ).x;

  /// One sheet, edge to edge: each piece says where it goes.
  void sheet(List<pw.Widget> children) => pdf.addPage(
    pw.Page(
      pageFormat: workshopSheet,
      margin: pw.EdgeInsets.zero,
      theme: _theme,
      build: (_) => pw.Stack(fit: pw.StackFit.expand, children: children),
    ),
  );

  /// The store's logo [height] tall, or its name when it has none.
  pw.Widget logo({double height = 16.5, bool onNavy = false}) {
    final image = onNavy ? _onNavy : _onWhite;
    if (image == null) {
      return text(
        storeName.toUpperCase(),
        height * .9,
        font: extraBold,
        color: onNavy ? PdfColors.white : paperNavy,
        spacing: .4,
      );
    }
    final aspect = (image.width ?? 4) / (image.height ?? 1);
    return pw.SizedBox(
      height: height,
      width: math.min(height * aspect, 170),
      child: pw.Image(
        image,
        fit: pw.BoxFit.contain,
        alignment: pw.Alignment.centerLeft,
      ),
    );
  }

  /// The letterhead of a white sheet: the logo, which paper of which job it is
  /// and the line cut by the two bars of the logo.
  pw.Widget letterhead({
    required String label,
    required String number,
    required PdfColor accent,
  }) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Padding(padding: const pw.EdgeInsets.only(top: 2), child: logo()),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              text(label, 9, color: paperMuted),
              text(number, 12.5, font: bold),
            ],
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      cutLine(accent),
    ],
  );

  static pw.Widget cutLine(PdfColor accent) => pw.CustomPaint(
    size: const PdfPoint(workshopInner, 12),
    painter: (canvas, size) {
      canvas
        ..setStrokeColor(paperNavy)
        ..setLineWidth(1.1)
        ..drawLine(0, 6, 268, 6)
        ..drawLine(286, 6, size.x, 6)
        ..strokePath()
        ..setStrokeColor(accent)
        ..setLineWidth(2.3)
        ..drawLine(272.2, 1.4, 275.4, 10.6)
        ..drawLine(278.2, 1.4, 281.4, 10.6)
        ..strokePath();
    },
  );

  /// The closing line of a sheet: what goes on each side, in small.
  pw.Widget foot(String left, String right) => pw.Positioned(
    left: workshopMargin,
    right: workshopMargin,
    bottom: 15,
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        text(left, 8.5, color: paperMuted),
        text(right, 8.5, color: paperMuted),
      ],
    ),
  );
}

/// The logo for a dark band: its coloured ink turns pale blue and the rest
/// white, as the ERP's own dark logo. Null when it is not a cut-out image, and
/// then the name is written.
pw.ImageProvider? storeDocumentLogoOnDark(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return null;
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null || !decoded.hasAlpha) return null;
    final light = img
        .trim(decoded, mode: img.TrimMode.transparent)
        .convert(format: img.Format.uint8, numChannels: 4);
    if (light.width < 2 || light.height < 2) return null;
    for (final pixel in light) {
      final high = math.max(pixel.r, math.max(pixel.g, pixel.b));
      final low = math.min(pixel.r, math.min(pixel.g, pixel.b));
      final coloured = high > 0 && (high - low) / high > .3;
      pixel
        ..r = coloured ? 0xC9 : 0xFF
        ..g = coloured ? 0xE0 : 0xFF
        ..b = coloured ? 0xEE : 0xFF;
    }
    return pw.MemoryImage(img.encodePng(light));
  } catch (_) {
    return null;
  }
}

/// The bike's own image, ready for a paper: without the white it carries around
/// it and no heavier than what a sheet can show.
class WorkshopBikeImage {
  const WorkshopBikeImage._(this.image, this.aspect, this.cutOut);

  final pw.ImageProvider image;

  /// Wide over tall.
  final double aspect;

  /// A bike on white, which is how the shop makes them; a plain photo has its
  /// own background and goes inside rounded corners.
  final bool cutOut;

  /// Null when [bytes] are not an image the papers can draw.
  static WorkshopBikeImage? read(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null || decoded.width < 8 || decoded.height < 8) {
        return null;
      }
      var photo = img.bakeOrientation(decoded);
      if (photo.width > _drawn) photo = img.copyResize(photo, width: _drawn);
      if (photo.hasAlpha) {
        final white = img.Image(width: photo.width, height: photo.height)
          ..clear(img.ColorRgb8(255, 255, 255));
        photo = img.compositeImage(white, photo);
      }
      final (:left, :top, :right, :bottom) = _inked(photo);
      final cutOut = _whiteEdge(photo) && right > left && bottom > top;
      if (cutOut) {
        photo = img.copyCrop(
          photo,
          x: left,
          y: top,
          width: right - left + 1,
          height: bottom - top + 1,
        );
      }
      return WorkshopBikeImage._(
        pw.MemoryImage(img.encodeJpg(photo, quality: 88)),
        photo.width / photo.height,
        cutOut,
      );
    } catch (_) {
      return null;
    }
  }

  static const _drawn = 900;

  static bool _white(img.Pixel pixel) =>
      pixel.r > 238 && pixel.g > 238 && pixel.b > 238;

  /// Almost all of its edge is white.
  static bool _whiteEdge(img.Image photo) {
    var white = 0, seen = 0;
    void look(int x, int y) {
      seen++;
      if (_white(photo.getPixel(x, y))) white++;
    }

    for (var x = 0; x < photo.width; x += 4) {
      look(x, 0);
      look(x, photo.height - 1);
    }
    for (var y = 0; y < photo.height; y += 4) {
      look(0, y);
      look(photo.width - 1, y);
    }
    return white >= seen * .92;
  }

  static ({int left, int top, int right, int bottom}) _inked(img.Image photo) {
    var left = photo.width, top = photo.height, right = -1, bottom = -1;
    for (final pixel in photo) {
      if (_white(pixel)) continue;
      if (pixel.x < left) left = pixel.x;
      if (pixel.x > right) right = pixel.x;
      if (pixel.y < top) top = pixel.y;
      if (pixel.y > bottom) bottom = pixel.y;
    }
    return (left: left, top: top, right: right, bottom: bottom);
  }

  /// As large as it fits in [width] by [height].
  pw.Widget draw({required double width, required double height}) {
    final wide = math.min(width, height * aspect);
    final drawn = pw.Image(
      image,
      width: wide,
      height: wide / aspect,
      fit: pw.BoxFit.cover,
    );
    return cutOut
        ? drawn
        : pw.ClipRRect(horizontalRadius: 5, verticalRadius: 5, child: drawn);
  }
}

/// What the paper is about, as the customer calls it: «Trek 3700», «rueda
/// trasera», «bicicleta».
class WorkshopSubject {
  const WorkshopSubject._(
    this.name, {
    this.feminine = true,
    this.named = true,
    this.plural = false,
  });

  /// Several bikes in one job.
  static const bikes = WorkshopSubject._(
    'bicicletas',
    named: false,
    plural: true,
  );

  /// [item] is what the database calls it (`workshop_notice_item_internal`).
  factory WorkshopSubject.of(String? item) {
    final text = item?.trim() ?? '';
    final plain = _fold(text);
    if (text.isEmpty || plain == 'bicicleta') {
      return const WorkshopSubject._('bicicleta', named: false);
    }
    if (plain.startsWith('componente')) {
      return const WorkshopSubject._(
        'componente',
        feminine: false,
        named: false,
      );
    }
    final first = plain.split(RegExp(r'[^a-z]+')).first;
    final part =
        _parts[first] ??
        _parts[first.replaceFirst(RegExp(r's$'), '')] ??
        _parts[first.replaceFirst(RegExp(r'es$'), '')];
    if (part == null) return WorkshopSubject._(text);
    // Un componente se nombra como en la conversación: «tu rueda trasera».
    final said = text.split(' / ').first;
    return WorkshopSubject._(
      said == said.toUpperCase()
          ? said.toLowerCase()
          : said[0].toLowerCase() + said.substring(1),
      feminine: part,
      plural: first.endsWith('s') && !_parts.containsKey(first),
    );
  }

  final String name;
  final bool feminine;
  final bool plural;

  /// It has a name of its own, not just «bicicleta».
  final bool named;

  /// «Trek 3700», «Rueda trasera».
  String get title => name[0].toUpperCase() + name.substring(1);

  /// «Tu Trek 3700», «Tus pastillas de freno».
  String get yours => '${plural ? 'Tus' : 'Tu'} $name';

  /// «está», «están».
  String get stands => plural ? 'están' : 'está';

  /// «está lista», «están listos».
  String get ready => '$stands list${feminine ? 'a' : 'o'}${plural ? 's' : ''}';

  /// What a component's name starts with, and whether it is feminine.
  static const _parts = {
    'bici': true,
    'bicicleta': true,
    'rueda': true,
    'silla': true,
    'camara': true,
    'horquilla': true,
    'cadena': true,
    'biela': true,
    'maza': true,
    'pastilla': true,
    'tija': true,
    'postiza': true,
    'maneta': true,
    'manilla': true,
    'llanta': true,
    'suspension': true,
    'bateria': true,
    'cubierta': true,
    'direccion': true,
    'cambio': false,
    'freno': false,
    'cuadro': false,
    'marco': false,
    'pedal': false,
    'motor': false,
    'pinon': false,
    'cassette': false,
    'disco': false,
    'neumatico': false,
    'amortiguador': false,
    'aro': false,
    'andador': false,
    'carro': false,
    'manubrio': false,
    'manillar': false,
    'asiento': false,
    'sillin': false,
    'desviador': false,
    'plato': false,
    'volante': false,
    'tee': false,
    'eje': false,
    'scooter': false,
    'monopatin': false,
  };
}

/// Whether a line someone typed by hand is work or a part: the papers list them
/// apart and the catalogue does not know it. Measured on the 37 typed in eight
/// months (2026-12-23): work starts by naming what is done.
bool workshopLineIsWork(String kind, String name) => switch (kind) {
  'service' => true,
  'part' => false,
  _ => _work.hasMatch(_fold(name)),
};

final _work = RegExp(
  '^(ajust|alinea|arma|bodegaje|centra|cambio de |cambiar|colocacion|cort|'
  'desarm|desmont|despacho|diagnostic|enderez|engras|enray|extra|instala|'
  'lava|limpi|lubricacion|mano de obra|mantencion|mecanica|monta|parchad|'
  'parchar|pintad|pintar|pintura|propina|purg|rectific|regula|remocion|'
  'repara|retir|revis|sacar|servicio|solda|traslado)',
);

String _fold(String text) {
  const from = 'áéíóúüñ', to = 'aeiouun';
  final plain = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final letter = String.fromCharCode(rune);
    final at = from.indexOf(letter);
    plain.write(at < 0 ? letter : to[at]);
  }
  return plain.toString();
}

/// `$12.000`, as the message the paper travels with writes it
/// (`workshop_notice_money_internal`).
String workshopMoney(num amount) {
  final digits = amount.round().abs().toString();
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write('.');
    grouped.write(digits[i]);
  }
  return '${amount < 0 ? '−' : ''}\$$grouped';
}

/// `+56 9 5555 0101` from however it was written; anything that is not a
/// Chilean mobile stays as it came.
String workshopPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  final mobile = digits.length == 11 && digits.startsWith('569')
      ? digits.substring(2)
      : digits.length == 9 && digits.startsWith('9')
      ? digits
      : null;
  if (mobile == null) return raw.trim();
  return '+56 9 ${mobile.substring(1, 5)} ${mobile.substring(5)}';
}

/// A piece of a list that never breaks between two sheets.
class WorkshopPiece {
  const WorkshopPiece(
    this.widget,
    this.height, {
    this.opens = false,
    this.again,
    this.againHeight = 0,
  });

  final pw.Widget widget;
  final double height;

  /// The title of a group: never the last thing on a sheet.
  final bool opens;

  /// What a sheet that begins with this piece says first: its group's title.
  final pw.Widget? again;
  final double againHeight;
}

/// The list in as few sheets as it takes. [first] and [next] are the room under
/// the heading of the first sheet and of the others, [foot] what the small
/// closing line of a sheet takes and [closing] what goes at the end of the last
/// one, which carries it with some of the list.
List<List<WorkshopPiece>> workshopSheets(
  List<WorkshopPiece> pieces, {
  required double first,
  required double next,
  required double foot,
  required double closing,
}) {
  final sheets = <List<WorkshopPiece>>[];
  var rest = pieces;
  while (true) {
    final sheet = [
      if (sheets.isNotEmpty && rest.isNotEmpty)
        if (rest.first.again case final title?)
          WorkshopPiece(title, rest.first.againHeight, opens: true),
      ...rest,
    ];
    final room = sheets.isEmpty ? first : next;
    final tall = sheet.fold<double>(0, (sum, piece) => sum + piece.height);
    if (tall + closing <= room || sheet.length < 3) {
      return sheets..add(sheet);
    }
    var take = 0, used = 0.0;
    while (take < sheet.length && used + sheet[take].height <= room - foot) {
      used += sheet[take++].height;
    }
    // El total no queda solo: baja con al menos dos líneas.
    take = math.min(take, sheet.length - (sheet.length > 4 ? 2 : 1));
    while (take > 2 && sheet[take - 1].opens) {
      take--;
    }
    take = math.max(take, sheet.first.opens ? 2 : 1);
    sheets.add(sheet.sublist(0, take));
    rest = sheet.sublist(take);
  }
}

/// Under the name of a line: how many, whose and where it goes, and why it is
/// there. «Urgente» only when riding without it is dangerous. Null when there is
/// nothing to say.
List<pw.TextSpan>? workshopSecondLine(
  WorkshopPaper paper,
  double size, {
  String? second,
  String? reason,
  bool safety = false,
}) {
  if (second == null && reason == null && !safety) return null;
  final says = reason?.toLowerCase().contains('urgente') ?? false;
  return [
    if (second != null)
      paper.span(
        reason == null && !safety ? second : '$second · ',
        size,
        color: paperMuted,
      ),
    if (safety && !says)
      paper.span(
        reason == null ? 'Urgente' : 'Urgente. ',
        size,
        font: paper.bold,
        color: paperRed,
      ),
    if (reason != null)
      paper.span(
        reason,
        size,
        font: says ? paper.bold : null,
        color: says ? paperRed : paperMuted,
      ),
  ];
}
