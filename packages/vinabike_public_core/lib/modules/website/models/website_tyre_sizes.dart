/// The sizes a visitor reads on the side of a tyre, and which products of
/// the shop fit each one (2026-12-31, for the products block's «Elegir por
/// medida»): the tubes whose range holds it, or the tyres of that size.
///
/// A size is what is printed: `29 x 2.25`, `700 x 35C`, `26 x 1 3/8`. Its
/// rim is the bead seat diameter in millimetres, the last number of the
/// other marking (`57-622`), and it decides: two sizes that say 26 can be
/// two rims (559 and 590), and no width makes up for that. Checked against
/// Michelin's conversion table and Sheldon Brown's tyre sizing
/// (`docs/wiki/sitio-web/fuentes/medidas-de-neumaticos.md`).
library;

/// One size as the side of the tyre says it.
class WebsiteTyreSize {
  const WebsiteTyreSize(this.wheel, this.width, this.rim, this.widthMm);

  /// The first number: `29`, `700`.
  final String wheel;

  /// What follows the «x»: `2.25`, `35C`, `1 3/8`.
  final String width;

  /// The bead seat diameter, in millimetres.
  final int rim;

  /// The width a tube's range is compared with, in millimetres: a decimal
  /// width is its inches, as the ranges of the tubes' sheets are; one in
  /// fractions is what the box says (24 x 1 3/8 is 37-540, not 35).
  final double widthMm;

  /// `29 x 2.25`; the smallest wheel is written with its half.
  String get label => wheel == '12' ? '12 1/2 x $width' : '$wheel x $width';

  /// A name for a page's markup: `29x2.25`, `26x1-3/8`.
  String get key => '${wheel}x${width.replaceAll(' ', '-')}';
}

/// What a product's sheet says it fits: a rim and the widths from [minMm]
/// to [maxMm]. A tyre is one width.
class WebsiteSizeFit {
  const WebsiteSizeFit({
    required this.rim,
    required this.minMm,
    required this.maxMm,
  });

  final int rim;
  final double minMm;
  final double maxMm;
}

/// The valve a tube has, as the shop names it.
enum WebsiteValve {
  car('auto', 'De auto'),
  presta('francesa', 'Francesa');

  const WebsiteValve(this.key, this.label);

  final String key;
  final String label;

  /// The valve a sheet's option names («Auto (Schrader / americana)»,
  /// «Francesa (Presta)»); `null` for any other.
  static WebsiteValve? of(String? option) {
    final text = option?.toLowerCase() ?? '';
    if (text.contains('presta') || text.contains('francesa')) return presta;
    if (text.contains('schrader') || text.contains('americana')) return car;
    return null;
  }
}

/// What a product's sheet says of its size
/// (`get_public_product_size_fits_v1`).
class WebsiteProductSizes {
  const WebsiteProductSizes({this.fits = const [], this.valve});

  final List<WebsiteSizeFit> fits;
  final WebsiteValve? valve;

  /// The rows of the public read, by product id. A row that does not name a
  /// rim and its widths is left out.
  static Map<String, WebsiteProductSizes> byProduct(Iterable<Object?> rows) {
    final fits = <String, List<WebsiteSizeFit>>{};
    final valves = <String, WebsiteValve>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final id = row['product_id']?.toString() ?? '';
      final rim = _number(row['rim_mm']);
      final min = _number(row['width_min_mm']);
      final max = _number(row['width_max_mm']);
      if (id.isEmpty || rim == null || min == null || max == null) continue;
      if (rim <= 0 || min <= 0 || max < min) continue;
      (fits[id] ??= []).add(
        WebsiteSizeFit(rim: rim.round(), minMm: min, maxMm: max),
      );
      if (WebsiteValve.of(row['valve']?.toString()) case final valve?) {
        valves[id] = valve;
      }
    }
    return {
      for (final MapEntry(:key, :value) in fits.entries)
        key: WebsiteProductSizes(
          fits: List.unmodifiable(value),
          valve: valves[key],
        ),
    };
  }

  static double? _number(Object? raw) {
    final value = switch (raw) {
      final num number => number.toDouble(),
      final String text => double.tryParse(text.trim()),
      _ => null,
    };
    return value != null && value.isFinite ? value : null;
  }

  /// Whether it fits [size]: its rim, and a width inside its range give or
  /// take [slackMm].
  bool fit(WebsiteTyreSize size) => fits.any(
    (fit) =>
        fit.rim == size.rim &&
        size.widthMm >= fit.minMm - slackMm &&
        size.widthMm <= fit.maxMm + slackMm,
  );

  /// How far a width may be from a tube's range and still be the same size:
  /// what two makers put on the same label differ by that much (a 2.20 and a
  /// 2.25 are both 57 mm on the side of the tyre). Past it the tube is
  /// another one.
  static const double slackMm = 1.5;
}

/// The wheels in the order the finder offers them, each with the sizes
/// printed on its tyres.
abstract final class WebsiteTyreSizes {
  static const Map<String, List<WebsiteTyreSize>> byWheel = {
    '12': [
      WebsiteTyreSize('12', '1.75', 203, 44.5),
      WebsiteTyreSize('12', '2 1/4', 203, 57),
    ],
    '16': [
      WebsiteTyreSize('16', '1.50', 305, 38.1),
      WebsiteTyreSize('16', '1.75', 305, 44.5),
      WebsiteTyreSize('16', '1.95', 305, 49.5),
      WebsiteTyreSize('16', '2.125', 305, 54),
      WebsiteTyreSize('16', '1 3/8', 349, 37),
    ],
    '20': [
      WebsiteTyreSize('20', '1.50', 406, 38.1),
      WebsiteTyreSize('20', '1.75', 406, 44.5),
      WebsiteTyreSize('20', '1.95', 406, 49.5),
      WebsiteTyreSize('20', '2.125', 406, 54),
      WebsiteTyreSize('20', '2.25', 406, 57.2),
      WebsiteTyreSize('20', '2.35', 406, 59.7),
      WebsiteTyreSize('20', '2.40', 406, 61),
      WebsiteTyreSize('20', '1 3/8', 451, 37),
    ],
    '24': [
      WebsiteTyreSize('24', '1.75', 507, 44.5),
      WebsiteTyreSize('24', '1.95', 507, 49.5),
      WebsiteTyreSize('24', '2.10', 507, 53.3),
      WebsiteTyreSize('24', '2.125', 507, 54),
      WebsiteTyreSize('24', '1 3/8', 540, 37),
    ],
    '26': [
      WebsiteTyreSize('26', '1.50', 559, 38.1),
      WebsiteTyreSize('26', '1.75', 559, 44.5),
      WebsiteTyreSize('26', '1.95', 559, 49.5),
      WebsiteTyreSize('26', '2.10', 559, 53.3),
      WebsiteTyreSize('26', '2.125', 559, 54),
      WebsiteTyreSize('26', '2.20', 559, 55.9),
      WebsiteTyreSize('26', '2.25', 559, 57.2),
      WebsiteTyreSize('26', '2.35', 559, 59.7),
      WebsiteTyreSize('26', '2.40', 559, 61),
      WebsiteTyreSize('26', '1 3/8', 590, 37),
    ],
    '27.5': [
      WebsiteTyreSize('27.5', '1.95', 584, 49.5),
      WebsiteTyreSize('27.5', '2.10', 584, 53.3),
      WebsiteTyreSize('27.5', '2.20', 584, 55.9),
      WebsiteTyreSize('27.5', '2.25', 584, 57.2),
      WebsiteTyreSize('27.5', '2.35', 584, 59.7),
      WebsiteTyreSize('27.5', '2.40', 584, 61),
      WebsiteTyreSize('27.5', '2.60', 584, 66),
    ],
    '28': [
      WebsiteTyreSize('28', '1 5/8 x 1 1/4', 622, 32),
      WebsiteTyreSize('28', '1 5/8 x 1 3/8', 622, 37),
      WebsiteTyreSize('28', '1.75', 622, 44.5),
      WebsiteTyreSize('28', '1 1/2', 635, 40),
    ],
    '29': [
      WebsiteTyreSize('29', '1.95', 622, 49.5),
      WebsiteTyreSize('29', '2.10', 622, 53.3),
      WebsiteTyreSize('29', '2.20', 622, 55.9),
      WebsiteTyreSize('29', '2.25', 622, 57.2),
      WebsiteTyreSize('29', '2.35', 622, 59.7),
      WebsiteTyreSize('29', '2.40', 622, 61),
      WebsiteTyreSize('29', '2.60', 622, 66),
    ],
    '700': [
      WebsiteTyreSize('700', '23C', 622, 23),
      WebsiteTyreSize('700', '25C', 622, 25),
      WebsiteTyreSize('700', '28C', 622, 28),
      WebsiteTyreSize('700', '32C', 622, 32),
      WebsiteTyreSize('700', '35C', 622, 35),
      WebsiteTyreSize('700', '38C', 622, 38),
      WebsiteTyreSize('700', '40C', 622, 40),
      WebsiteTyreSize('700', '45C', 622, 45),
    ],
  };

  /// Every size, wheel by wheel.
  static Iterable<WebsiteTyreSize> get all =>
      byWheel.values.expand((sizes) => sizes);

  /// The size [text] writes (`29 x 2.25`, `29x2.25`), or `null`.
  static WebsiteTyreSize? parse(String? text) {
    final wanted = _plain(text ?? '');
    if (wanted.isEmpty) return null;
    for (final size in all) {
      if (_plain(size.label) == wanted) return size;
    }
    return null;
  }

  static String _plain(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'\s+'), '').replaceAll('×', 'x');
}

/// What the finder decides and says, the same in the store and on the
/// editor's canvas.
abstract final class WebsiteSizeFinder {
  /// How many cells a phone puts in a row of [sizes]: two when a width is
  /// written with two fractions, else rows as even as they can be.
  static int phoneCells(List<WebsiteTyreSize> sizes) {
    if (sizes.any((size) => size.width.length > 6)) return 2;
    return switch (sizes.length) {
      <= 4 => sizes.length,
      5 || 9 || 10 => 5,
      _ => 4,
    };
  }

  /// How many cells a phone puts in the row of wheels.
  static const int phoneWheels = 5;

  /// How a wheel's cell reads: the smallest one with its half.
  static String wheelLabel(String wheel) => wheel == '12' ? '12 1/2' : wheel;

  /// The width a wheel opens with: the one more of [products] fit, the
  /// first of equals.
  static WebsiteTyreSize usual(
    List<WebsiteTyreSize> sizes,
    Iterable<WebsiteProductSizes> products,
  ) {
    var best = sizes.first;
    var most = -1;
    for (final size in sizes) {
      final count = products.where((product) => product.fit(size)).length;
      if (count > most) {
        most = count;
        best = size;
      }
    }
    return best;
  }

  /// The valves [products] have, to choose from: none when all have one.
  static List<WebsiteValve> valves(Iterable<WebsiteProductSizes> products) {
    final valves = [
      for (final valve in WebsiteValve.values)
        if (products.any((product) => product.valve == valve)) valve,
    ];
    return valves.length > 1 ? valves : const [];
  }

  /// How the other marking of the tyre ends.
  static String rimNote(int rim) => 'En milímetros termina en $rim';

  /// How many products serve the size. It says of what: «1 en stock» alone
  /// reads as the last unit.
  static String count(int shown) => switch (shown) {
    0 => 'Sin stock',
    1 => '1 producto en stock',
    _ => '$shown productos en stock',
  };

  /// What the visitor asks the shop for when it has nothing in their size:
  /// [what] it is («cámaras»), the size and the valve. The store's page
  /// script writes the same.
  static String question(String what, String size, [WebsiteValve? valve]) =>
      'Hola, busco ${[if (what.isNotEmpty) what, size].join(' ')}'
      '${valve == null ? '' : ', válvula ${valve.label.toLowerCase()}'}.';
}
