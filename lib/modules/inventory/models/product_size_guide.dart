/// La guía de tallas de un modelo en el ERP (20261215201743): para quién es
/// cada talla, como el equipo la lee y la escribe en «Modelo y variantes».
///
/// Los datos son de cada variante y viven en su ficha; aquí se escriben una
/// vez por talla y quedan en todos sus colores
/// (`product_model_size_guide_save_v1`). La tienda arma la guía con ellos
/// (`PublicSizeGuide`); sin estatura no hay guía.
library;

import 'package:vinabike_public_core/public_store/models/public_size_guide.dart';

import 'product_model_draft.dart';

/// Lo que se escribe de cada talla, con el nombre que le da la base.
enum ProductSizeGuideField {
  heightMin('height_min_cm', 'cm'),
  heightMax('height_max_cm', 'cm'),
  reach('reach_mm', 'mm');

  const ProductSizeGuideField(this.key, this.unit);

  final String key;
  final String unit;

  /// Lo que la base acepta: estaturas de una persona, reach de un cuadro.
  (double, double) get range =>
      this == ProductSizeGuideField.reach ? (100, 1000) : (50, 250);

  double? of(PublicSizeFit? fit) => switch (this) {
        ProductSizeGuideField.heightMin => fit?.heightMinCm,
        ProductSizeGuideField.heightMax => fit?.heightMaxCm,
        ProductSizeGuideField.reach => fit?.reachMm,
      };
}

/// Una talla del modelo y lo que dicen las fichas de sus variantes.
class ProductSizeGuideRow {
  const ProductSizeGuideRow({
    required this.size,
    required this.fit,
    this.mixed = const {},
  });

  final String size;

  /// Lo que todas sus variantes dicen.
  final PublicSizeFit fit;

  /// Lo que sus variantes (los colores de la talla) no dicen igual.
  final Set<ProductSizeGuideField> mixed;

  bool get hasHeight =>
      fit.hasHeight ||
      mixed.contains(ProductSizeGuideField.heightMin) ||
      mixed.contains(ProductSizeGuideField.heightMax);
}

/// La guía de un modelo como está guardada, con todas sus tallas, también
/// las que todavía no dicen nada.
class ProductSizeGuide {
  const ProductSizeGuide({
    required this.axis,
    required this.rows,
    this.reachApplies = false,
  });

  /// La guía de [model], o null si ninguno de sus ejes es la talla.
  static ProductSizeGuide? of(ProductModel model) {
    for (final axis in model.axes) {
      if (!isPublicSizeAxis(axis.name)) continue;
      final rows = <ProductSizeGuideRow>[];
      for (final size in axis.values) {
        final fits = [
          for (final member in model.members)
            if (member.options[axis.name] == size) member.fit,
        ];
        if (fits.isEmpty) continue;
        double? shared(ProductSizeGuideField field) =>
            fits.every((fit) => field.of(fit) == field.of(fits.first))
                ? field.of(fits.first)
                : null;
        rows.add(
          ProductSizeGuideRow(
            size: size,
            fit: PublicSizeFit(
              heightMinCm: shared(ProductSizeGuideField.heightMin),
              heightMaxCm: shared(ProductSizeGuideField.heightMax),
              reachMm: shared(ProductSizeGuideField.reach),
            ),
            mixed: {
              for (final field in ProductSizeGuideField.values)
                if (fits.any((fit) => field.of(fit) != field.of(fits.first)))
                  field,
            },
          ),
        );
      }
      return rows.isEmpty
          ? null
          : ProductSizeGuide(
              axis: axis.name,
              rows: rows,
              reachApplies: model.reachApplies,
            );
    }
    return null;
  }

  final String axis;
  final List<ProductSizeGuideRow> rows;

  /// La ficha técnica de estos productos lleva geometría: el reach es suyo.
  final bool reachApplies;

  bool get hasReach => rows.any(
        (row) =>
            row.fit.reachMm != null ||
            row.mixed.contains(ProductSizeGuideField.reach),
      );

  bool get isEmpty => !hasReach && rows.every((row) => !row.hasHeight);

  /// Las tallas que todavía no dicen para qué estatura son.
  List<String> get withoutHeight => [
        for (final row in rows)
          if (!row.hasHeight) row.size,
      ];

  ProductSizeGuideRow? rowOf(String size) {
    for (final row in rows) {
      if (row.size == size) return row;
    }
    return null;
  }
}

/// Un dato escrito: su número, vacío, o por qué no se entiende.
typedef ProductSizeGuideEntry = ({double? value, String? problem});

/// Lo que una persona está escribiendo sobre la guía guardada: inmutable,
/// cada cambio devuelve otro. Sólo guarda lo que escribió, así que se puede
/// poner encima de una guía más nueva sin perderlo ([over]).
class ProductSizeGuideDraft {
  const ProductSizeGuideDraft(this.guide, {this.written = const {}});

  final ProductSizeGuide guide;
  final Map<(String, ProductSizeGuideField), String> written;

  ProductSizeGuideDraft withText(
    String size,
    ProductSizeGuideField field,
    String text,
  ) =>
      ProductSizeGuideDraft(
        guide,
        written: {...written, (size, field): text},
      );

  /// Lo mismo escrito, sobre la guía que hay ahora.
  ProductSizeGuideDraft over(ProductSizeGuide now) =>
      ProductSizeGuideDraft(now, written: written);

  /// El texto del campo: lo escrito, o lo guardado.
  String textOf(String size, ProductSizeGuideField field) =>
      written[(size, field)] ?? textOfValue(field.of(guide.rowOf(size)?.fit));

  static String textOfValue(double? value) => value == null
      ? ''
      : (value == value.roundToDouble()
              ? value.toStringAsFixed(0)
              : value.toString())
          .replaceAll('.', ',');

  /// Una estatura se dice en metros y un reach a veces en centímetros:
  /// «1,65» son 165 cm y «47», 470 mm. Vacío es un dato que se quita.
  static ProductSizeGuideEntry read(ProductSizeGuideField field, String text) {
    final clean = text.trim().toLowerCase().replaceAll(
          RegExp(r'\s|mm|cm|m'),
          '',
        );
    if (clean.isEmpty) return (value: null, problem: null);
    final number = double.tryParse(clean.replaceAll(',', '.'));
    if (number == null) return (value: null, problem: 'Sólo números');
    final reach = field == ProductSizeGuideField.reach;
    final value = reach
        ? (number < 100 ? number * 10 : number)
        : (number < 3 ? number * 100 : number);
    final (least, most) = field.range;
    if (value < least || value > most) {
      return (
        value: null,
        problem: '${least.round()} a ${most.round()} ${field.unit}',
      );
    }
    return (value: (value * 10).roundToDouble() / 10, problem: null);
  }

  /// Lo que no se puede guardar así, por campo.
  Map<(String, ProductSizeGuideField), String> get problems {
    final found = <(String, ProductSizeGuideField), String>{};
    for (final row in guide.rows) {
      final entries = {
        for (final field in ProductSizeGuideField.values)
          field: read(field, textOf(row.size, field)),
      };
      for (final MapEntry(key: field, value: entry) in entries.entries) {
        if (entry.problem case final problem?) {
          found[(row.size, field)] = problem;
        }
      }
      final min = entries[ProductSizeGuideField.heightMin]!.value;
      final max = entries[ProductSizeGuideField.heightMax]!.value;
      if (min != null && max != null && min > max) {
        found[(row.size, ProductSizeGuideField.heightMax)] = 'Menor que desde';
      }
    }
    return found;
  }

  /// Lo que recibe `product_model_size_guide_save_v1`: de cada talla, sólo
  /// los datos que cambiaron. Lo que no se tocó no viaja, y sus variantes
  /// siguen diciendo lo suyo.
  List<Map<String, Object?>> get changes => [
        for (final row in guide.rows)
          if (_changesOf(row) case final changed when changed.isNotEmpty)
            {'value': row.size, ...changed},
      ];

  Map<String, Object?> _changesOf(ProductSizeGuideRow row) => {
        for (final field in ProductSizeGuideField.values)
          if (written[(row.size, field)] case final text?)
            if (read(field, text) case (:final value, problem: null)
                when value == null
                    ? field.of(row.fit) != null
                    : row.mixed.contains(field) || value != field.of(row.fit))
              field.key:
                  value == value?.roundToDouble() ? value?.toInt() : value,
      };

  bool get hasChanges => changes.isNotEmpty;

  bool get canSave => hasChanges && problems.isEmpty;
}

/// Lo que guardar la guía dejó en la ficha de una variante: su versión antes
/// y después, para que un formulario abierto de esa ficha siga su edición, y
/// la geometría que quedó.
class ProductSheetChange {
  const ProductSheetChange({
    required this.productId,
    required this.revisionBefore,
    required this.revisionAfter,
    this.fit,
    this.geometry,
  });

  /// `sheet_changes` de la respuesta, con lo que cada variante dice ahora
  /// ([model]).
  static List<ProductSheetChange> listOf(Object? json, ProductModel? model) => [
        if (json is List)
          for (final change in json)
            if (change is Map)
              ProductSheetChange(
                productId: '${change['product_id'] ?? ''}',
                revisionBefore: _int(change['revision_before']),
                revisionAfter: _int(change['revision_after']),
                fit: [
                  for (final member in model?.members ?? const [])
                    if (member.productId == '${change['product_id']}')
                      member.fit,
                ].firstOrNull,
                geometry: change['geometry'] is Map
                    ? Map<String, dynamic>.from(change['geometry'] as Map)
                    : null,
              ),
      ];

  final String productId;
  final int revisionBefore;
  final int revisionAfter;

  /// Para quién es ahora, como lo dice su ficha.
  final PublicSizeFit? fit;

  /// `frame_geometry_measurements` de su ficha; null si no declara ninguna.
  final Map<String, dynamic>? geometry;

  /// La medida de la geometría que la guía escribe.
  static const reachMeasure = 'Alcance (reach)';

  /// [editing], la geometría que alguien tiene a medio escribir en esa
  /// ficha, con el reach que quedó guardado: las demás medidas siguen como
  /// las está dejando. Null si no queda ninguna.
  Map<String, dynamic>? geometryOver(Object? editing) {
    List<Map<String, dynamic>> rowsOf(Object? geometry) => [
          if (geometry is Map && geometry['rows'] is List)
            for (final row in geometry['rows'] as List)
              if (row is Map) Map<String, dynamic>.from(row),
        ];
    bool isReach(Map<String, dynamic> row) =>
        row['values'] is Map &&
        (row['values'] as Map)['measure'] == reachMeasure;
    final rows = [
      for (final row in rowsOf(editing))
        if (!isReach(row)) row,
    ];
    final ids = {for (final row in rows) '${row['id']}'};
    for (final row in rowsOf(geometry).where(isReach)) {
      var id = '${row['id']}';
      for (var n = 2; !ids.add(id); n++) {
        id = 'reach_$n';
      }
      rows.add({...row, 'id': id});
    }
    if (rows.isEmpty) return null;
    return {
      'schema_version': geometry?['schema_version'] ??
          (editing is Map ? editing['schema_version'] : null) ??
          1,
      'rows': rows,
    };
  }

  static int _int(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;
}
