/// The size guide of a model: who each of its sizes is for (20261215201743,
/// canvas approved by the owner on 2026-12-15). Each variant's sheet says
/// the height it is meant for and, for a frame, its reach; the ERP keeps
/// them in «Modelo y variantes» › «Guía de tallas» and the store builds the
/// guide from them, for any model with sizes. Nothing is inferred: without
/// declared heights there is no guide.
library;

import 'public_product_model.dart';

/// Whether [axis] of a model is the size the buyer wears or rides: the one
/// the guide is about, «Talla» as the ERP names it.
bool isPublicSizeAxis(String axis) => const {
  'talla',
  'tallas',
  'talle',
  'talles',
  'tamaño',
  'tamaños',
  'size',
  'sizes',
}.contains(axis.trim().toLowerCase().split(RegExp(r'\s+')).first);

/// Who one variant is for, as its sheet declares it: a variant's `fit` in
/// `get_public_product_model_v1` and in the ERP's read of the model.
class PublicSizeFit {
  const PublicSizeFit({this.heightMinCm, this.heightMaxCm, this.reachMm});

  /// `{"height_min_cm":165,"height_max_cm":185,"reach_mm":470}`, or null
  /// when it says nothing.
  static PublicSizeFit? fromJson(Object? json) {
    if (json is! Map) return null;
    final fit = PublicSizeFit(
      heightMinCm: _positive(json['height_min_cm']),
      heightMaxCm: _positive(json['height_max_cm']),
      reachMm: _positive(json['reach_mm']),
    );
    return fit.hasHeight || fit.reachMm != null ? fit : null;
  }

  /// The heights it is meant for; either end alone is a valid answer («desde
  /// 1,80 m»).
  final double? heightMinCm;
  final double? heightMaxCm;

  /// From the bottom bracket to the top of the head tube, level.
  final double? reachMm;

  bool get hasHeight => heightMinCm != null || heightMaxCm != null;

  /// «1,65 a 1,85 m», «desde 1,80 m», «hasta 1,60 m»; empty without height.
  String get heightLabel => _height(' a ');

  /// The same where there is little room, under the size of a button:
  /// «1,65–1,85 m».
  String get heightSpan => _height('–');

  /// «470 mm»; empty without it.
  String get reachLabel =>
      reachMm == null ? '' : '${_decimals(reachMm!, least: 0)} mm';

  String _height(String between) => switch ((heightMinCm, heightMaxCm)) {
    (final min?, final max?) when min == max => '${publicHeightMetres(min)} m',
    (final min?, final max?) =>
      '${publicHeightMetres(min)}$between${publicHeightMetres(max)} m',
    (final min?, null) => 'desde ${publicHeightMetres(min)} m',
    (null, final max?) => 'hasta ${publicHeightMetres(max)} m',
    (null, null) => '',
  };

  /// The way it came, a whole number as one.
  Map<String, num> toJson() => {
    'height_min_cm': ?_whole(heightMinCm),
    'height_max_cm': ?_whole(heightMaxCm),
    'reach_mm': ?_whole(reachMm),
  };

  @override
  bool operator ==(Object other) =>
      other is PublicSizeFit &&
      other.heightMinCm == heightMinCm &&
      other.heightMaxCm == heightMaxCm &&
      other.reachMm == reachMm;

  @override
  int get hashCode => Object.hash(heightMinCm, heightMaxCm, reachMm);
}

/// [cm] as a person's height is said: «1,65», «1,675».
String publicHeightMetres(double cm) => _decimals(cm / 100, least: 2);

/// One row of the guide: a size and who it is for.
typedef PublicSizeGuideRow = ({String size, PublicSizeFit fit});

/// The guide a product's page shows: its sizes with their heights (and their
/// reach, when every one has it) and what to know between two of them.
class PublicSizeGuide {
  const PublicSizeGuide({required this.axis, required this.rows});

  /// The guide of [model] as the page of [productId] shows it, or null when
  /// fewer than two of its sizes say a height: a guide compares sizes.
  /// Where the colors of a size say different things, the page's own color
  /// speaks for it.
  static PublicSizeGuide? of(
    PublicProductModel model, {
    required String productId,
  }) {
    for (final axis in model.axes) {
      if (!isPublicSizeAxis(axis.name)) continue;
      final own = model.variantById(productId);
      final current = own == null
          ? const <String, String>{}
          : PublicProductModel.optionsOf(own);
      final rows = <PublicSizeGuideRow>[];
      for (final size in axis.values) {
        PublicSizeFit? best;
        var bestScore = -1;
        for (final variant in model.variants) {
          final options = PublicProductModel.optionsOf(variant);
          if (options[axis.name] != size) continue;
          final fit = PublicSizeFit.fromJson(variant['fit']);
          if (fit == null || !fit.hasHeight) continue;
          final score = [
            for (final other in model.axes)
              if (other.name != axis.name &&
                  options[other.name] == current[other.name])
                other,
          ].length;
          if (score > bestScore) {
            best = fit;
            bestScore = score;
          }
        }
        if (best != null) rows.add((size: size, fit: best));
      }
      return rows.length < 2
          ? null
          : PublicSizeGuide(axis: axis.name, rows: rows);
    }
    return null;
  }

  /// The axis it is about, as the model names it: «Talla».
  final String axis;

  /// Its sizes with a height, in the model's order.
  final List<PublicSizeGuideRow> rows;

  /// Who [size] is for, or null when the guide does not say.
  PublicSizeFit? fitOf(String size) {
    for (final row in rows) {
      if (row.size == size) return row.fit;
    }
    return null;
  }

  /// The reach is a column when every size has it; a hole would read as a
  /// zero.
  bool get showsReach => rows.every((row) => row.fit.reachMm != null);

  /// For who is between two sizes: the heights two of them cover and, when
  /// the reach says so, what changes from one to the other. Null when no
  /// height is in two sizes (one that ends where the next one starts does
  /// not count).
  String? get betweenSizes {
    final shared = <({PublicSizeGuideRow small, PublicSizeGuideRow large})>[];
    for (var i = 0; i < rows.length; i++) {
      for (var j = i + 1; j < rows.length; j++) {
        if (_from(rows[i], rows[j]) < _to(rows[i], rows[j])) {
          shared.add((small: rows[i], large: rows[j]));
        }
      }
    }
    if (shared.isEmpty) return null;
    final reachGrows =
        showsReach &&
        shared.every(
          (pair) => pair.large.fit.reachMm! > pair.small.fit.reachMm!,
        );
    if (shared.length == 1) {
      final (:small, :large) = shared.single;
      final from = _from(small, large);
      final to = _to(small, large);
      if (from.isFinite && to.isFinite) {
        final heights =
            'Entre ${publicHeightMetres(from)} y ${publicHeightMetres(to)} m '
            'calzan dos tallas';
        return reachGrows
            ? '$heights: ${small.size} es más corta y ágil; ${large.size}, '
                  'más larga y estable.'
            : '$heights: ${small.size} y ${large.size}.';
      }
    }
    return reachGrows
        ? 'Cuando una estatura está en dos tallas, calzan las dos: la menor '
              'es más corta y ágil; la mayor, más larga y estable.'
        : 'Cuando una estatura está en dos tallas, calzan las dos.';
  }

  /// What the reach is, under the table that shows it.
  String? get reachNote => showsReach
      ? 'Reach: largo del cuadro desde la caja de motor hasta la dirección.'
      : null;

  /// The line under the table; empty when there is nothing to say.
  String get note => [?betweenSizes, ?reachNote].join(' ');

  static double _from(PublicSizeGuideRow a, PublicSizeGuideRow b) {
    final x = a.fit.heightMinCm ?? double.negativeInfinity;
    final y = b.fit.heightMinCm ?? double.negativeInfinity;
    return x > y ? x : y;
  }

  static double _to(PublicSizeGuideRow a, PublicSizeGuideRow b) {
    final x = a.fit.heightMaxCm ?? double.infinity;
    final y = b.fit.heightMaxCm ?? double.infinity;
    return x < y ? x : y;
  }
}

/// [value] with a decimal comma, at least [least] decimals and at most
/// three: «1,65», «1,675», «472,5».
String _decimals(double value, {required int least}) {
  var text = value.toStringAsFixed(3);
  var decimals = 3;
  while (decimals > least && text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
    decimals--;
  }
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  return text.replaceAll('.', ',');
}

num? _whole(double? value) =>
    value != null && value == value.roundToDouble() ? value.toInt() : value;

double? _positive(Object? value) {
  final number = value is num ? value.toDouble() : double.tryParse('$value');
  return number == null || !number.isFinite || number <= 0 ? null : number;
}
