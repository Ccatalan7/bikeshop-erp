import 'website_block_definition.dart';

/// How a number of a block's design reaches the page and is dragged on it.
///
/// Owner, 2026-12-10: «¿es el recuadro azul siquiera ajustable manualmente
/// su ancho?… todo lo que cree un agente tiene que ser creado como si fuera
/// creado desde el editor y debe ser modificable en el editor». A size an
/// agent writes into a block's stylesheet is one nobody can change: so every
/// size a block shows is a field of the block ([WebsiteBlockFieldSchema
/// .measure]) whose design value is its default. The panel shows it as any
/// number, for every device; the server draws it ([websiteBlockMeasureVars])
/// and the editor's page gives it a handle (`data-vb-measure`).
class WebsiteBlockMeasure {
  const WebsiteBlockMeasure(this.variable, {this.unit = 'px'});

  /// The property of the block's style that carries the number, when the
  /// block has one of its own; the block's stylesheet reads it with the
  /// design's value after it: `var(--m-text,340px)`.
  final String variable;

  /// What follows the number there: `px`, `%`, `s`, or nothing (a
  /// hundredth the stylesheet multiplies by).
  final String unit;

  /// What follows the number where a person reads it.
  String get shownUnit => unit.isEmpty ? '%' : unit;
}

/// The value a block's [data] holds for the measure [field], inside its
/// range; `null` when it has none (the design's) or the field is not one of
/// the block as it is drawn now ([WebsiteBlockFieldSchema.appliesTo]).
double? websiteBlockMeasureValue(
  WebsiteBlockFieldSchema field,
  Map<String, dynamic> data,
) {
  if (field.measure == null || !field.appliesTo(data)) return null;
  final raw = data[field.key];
  final value = switch (raw) {
    final num number => number.toDouble(),
    final String text => double.tryParse(text.trim()),
    _ => null,
  };
  if (value == null || !value.isFinite) return null;
  final low = field.min?.toDouble() ?? value;
  final high = field.max?.toDouble() ?? value;
  return value.clamp(low, high).toDouble();
}

/// The style a block with [fields] and [data] carries for its measures:
/// one `variable:value` for each the operator changed.
List<String> websiteBlockMeasureVars(
  List<WebsiteBlockFieldSchema> fields,
  Map<String, dynamic> data,
) {
  String number(double v) => v == v.roundToDouble()
      ? v.round().toString()
      : double.parse(v.toStringAsFixed(3)).toString();
  return [
    for (final field in fields)
      if (field.measure case final measure?)
        if (websiteBlockMeasureValue(field, data) case final value?)
          '${measure.variable}:${number(value)}${measure.unit}',
  ];
}
