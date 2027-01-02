/// Qué repuestos le sirven a una bici, como lo contesta `bike_fit_board_v1`:
/// por pieza, lo que lleva, cuántos coinciden, cuántos hay y qué falta medir.
class BikeFitBoard {
  const BikeFitBoard(this.parts);

  factory BikeFitBoard.fromJson(Map<String, dynamic> json) =>
      BikeFitBoard(_list(json['parts'], BikeFitPart.fromJson));

  final List<BikeFitPart> parts;

  List<BikeFitPart> get answered =>
      parts.where((part) => part.matches > 0).toList();

  /// Lo que todavía no se puede contestar: falta medir algo o no vendemos uno
  /// que coincida.
  List<BikeFitPart> get unanswered =>
      parts.where((part) => part.matches == 0).toList();
}

/// Cómo se lee el calce de un producto. Lo que no va no se ofrece.
enum BikeFitVerdict {
  fits,
  conditional,
  matches,
  unknown;

  bool get agrees => this != unknown;

  static BikeFitVerdict of(Object? value) => switch (value) {
        'fits' => fits,
        'conditional' => conditional,
        'matches' => matches,
        _ => unknown,
      };
}

class BikeFitPart {
  const BikeFitPart({
    required this.family,
    required this.name,
    required this.system,
    this.side,
    this.takes,
    this.matches = 0,
    this.inStock = 0,
    this.missing = const [],
    this.missingFacts = const [],
    this.knows = const [],
    this.products = const [],
  });

  factory BikeFitPart.fromJson(Map<String, dynamic> json) => BikeFitPart(
        family: json['family'] as String,
        name: json['name'] as String,
        system: json['system'] as String,
        side: json['side'] as String?,
        takes: json['takes'] as String?,
        matches: (json['matches'] as num?)?.toInt() ?? 0,
        inStock: (json['in_stock'] as num?)?.toInt() ?? 0,
        missing: [...?(json['missing'] as List?)?.cast<String>()],
        missingFacts: _list(json['missing_facts'], BikeFitMissing.fromJson),
        knows: _list(json['knows'], BikeFitKnown.fromJson),
        products: _list(json['products'], BikeFitProduct.fromJson),
      );

  final String family;
  final String name;

  /// La parte de la bici: ruedas, transmisión, motor, frenos o dirección.
  final String system;

  /// `front` o `rear` cuando adelante y atrás piden cosas distintas.
  final String? side;

  /// Lo que lleva esta bici: «73 mm · Cuadrado JIS».
  final String? takes;
  final int matches;
  final int inStock;
  final List<String> missing;

  /// Lo mismo, con el nombre de cada dato en la ficha de la bici.
  final List<BikeFitMissing> missingFacts;
  final List<BikeFitKnown> knows;
  final List<BikeFitProduct> products;

  String get key => '$family/${side ?? ''}';

  /// «Maza trasera», «Disco de freno delantero».
  String get label {
    if (side == null) return name;
    final ending = _masculine.contains(family) ? 'o' : 'a';
    return '$name ${side == 'rear' ? 'traser' : 'delanter'}$ending';
  }

  static const _masculine = {
    'tire',
    'spoke',
    'rotor',
    'brake_caliper',
    'brake_mount_adapter',
    'rim_brake',
  };

  static const systems = {
    'wheels': 'Ruedas',
    'drivetrain': 'Transmisión',
    'bottom_bracket': 'Motor y pedales',
    'brakes': 'Frenos',
    'cockpit': 'Dirección y asiento',
  };
}

/// Un dato que falta medir. Son dos claves cuando adelante y atrás van juntos.
class BikeFitMissing {
  const BikeFitMissing({required this.label, required this.keys});

  factory BikeFitMissing.fromJson(Map<String, dynamic> json) => BikeFitMissing(
        label: json['label'] as String? ?? '',
        keys: [...?(json['keys'] as List?)?.cast<String>()],
      );

  final String label;
  final List<String> keys;
}

/// Un dato de la bici y de dónde salió.
class BikeFitKnown {
  const BikeFitKnown({
    required this.label,
    required this.says,
    required this.from,
    this.job,
  });

  factory BikeFitKnown.fromJson(Map<String, dynamic> json) => BikeFitKnown(
        label: json['label'] as String? ?? '',
        says: json['says'] as String? ?? '',
        from: json['from'] as String? ?? '',
        job: json['job'] as String?,
      );

  final String label;
  final String says;
  final String from;
  final String? job;

  String get origin => job == null ? from : '$from · $job';
}

class BikeFitProduct {
  const BikeFitProduct({
    required this.id,
    required this.name,
    required this.verdict,
    this.price,
    this.stock = 0,
    this.used = 0,
    this.imageUrl,
    this.marks = const [],
  });

  factory BikeFitProduct.fromJson(Map<String, dynamic> json) => BikeFitProduct(
        id: json['product_id'] as String,
        name: json['name'] as String? ?? '',
        verdict: BikeFitVerdict.of(json['verdict']),
        price: (json['price'] as num?)?.toDouble(),
        stock: (json['stock'] as num?)?.toInt() ?? 0,
        used: (json['used'] as num?)?.toInt() ?? 0,
        imageUrl: json['image_url'] as String?,
        marks: _list(json['marks'], BikeFitMark.fromJson),
      );

  final String id;
  final String name;
  final BikeFitVerdict verdict;
  final double? price;
  final int stock;

  /// En cuántos trabajos del último año se puso.
  final int used;
  final String? imageUrl;
  final List<BikeFitMark> marks;

  /// Lo que distingue a este producto de los que se muestran con él. Lo que
  /// dicen todos no ayuda a elegir.
  List<BikeFitMark> apart(Iterable<BikeFitProduct> shown) => [
        for (final mark in marks)
          if (mark.says != 'yes' &&
              (shown.length < 2 ||
                  !shown.every((other) => other.marks.any((m) =>
                      m.label == mark.label &&
                      m.says == mark.says &&
                      m.has == mark.has))))
            mark,
      ];
}

/// Un dato comparado. [has] es la medida del repuesto cuando a la bici le
/// falta la suya o no es la misma.
class BikeFitMark {
  const BikeFitMark({
    required this.label,
    required this.says,
    this.who,
    this.has,
  });

  factory BikeFitMark.fromJson(Map<String, dynamic> json) => BikeFitMark(
        label: json['label'] as String? ?? '',
        says: json['says'] as String? ?? '',
        who: json['who'] as String?,
        has: json['has'] as String?,
      );

  final String label;
  final String says;
  final String? who;
  final String? has;
}

List<T> _list<T>(Object? value, T Function(Map<String, dynamic>) read) => [
      for (final item in value is List ? value : const [])
        if (item is Map) read(Map<String, dynamic>.from(item)),
    ];
