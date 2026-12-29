import 'package:flutter/foundation.dart';

/// Qué tan buena es una marca en un tipo de pieza, o una ficha sola
/// (`part_grades`, 20261230010000): 5 la mejor de su tipo, 3 cumple, 1 no
/// conviene. La misma marca puede ser muy buena en cadenas y justa en pedales.
@immutable
class PartGrade {
  const PartGrade({
    required this.value,
    this.reason,
    this.own = false,
    this.team = false,
    this.decidedAt,
    this.proposed,
  });

  static const double lowest = 1;
  static const double highest = 5;

  final double value;
  final String? reason;

  /// De esta ficha y no de toda su marca.
  final bool own;

  /// La puso alguien del equipo. Si no, la propuso Claude.
  final bool team;
  final DateTime? decidedAt;

  /// La que propuso Claude, para volver a ella.
  final double? proposed;

  static PartGrade? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final value = _number(raw['value']);
    if (value == null) return null;
    final reason = raw['reason']?.toString().trim();
    return PartGrade(
      value: value,
      reason: reason == null || reason.isEmpty ? null : reason,
      own: raw['own'] == true,
      team: raw['team'] == true,
      decidedAt: DateTime.tryParse(raw['at']?.toString() ?? ''),
      proposed: _number(raw['proposed']),
    );
  }

  static double? _number(Object? raw) => switch (raw) {
        num() => raw.toDouble(),
        String() => double.tryParse(raw),
        _ => null,
      };
}

/// Cómo le ha ido en el taller: en cuántos trabajos entregados se puso y en
/// cuántos hubo que poner otra del mismo tipo antes de cuatro meses
/// (20261230011000). Es una cuenta: con pocos casos no prueba nada.
@immutable
class PartGradeRecord {
  const PartGradeRecord({required this.put, required this.again});

  final int put;
  final int again;

  static PartGradeRecord? fromMap(Object? raw) {
    if (raw is! Map || raw['put'] is! num || raw['again'] is! num) return null;
    return PartGradeRecord(
      put: (raw['put'] as num).toInt(),
      again: (raw['again'] as num).toInt(),
    );
  }

  /// `41 puestas aquí · 1 vuelta a cambiar antes de 4 meses`. Sin ninguna
  /// puesta no hay qué contar.
  String? get text => put == 0
      ? null
      : '$put ${put == 1 ? 'puesta' : 'puestas'} aquí · '
          '${switch (again) {
          0 => 'ninguna vuelta',
          1 => '1 vuelta',
          _ => '$again vueltas',
        }} a cambiar antes de 4 meses';
}

/// `4,5`, `3`.
String partGradeText(double value) => value == value.roundToDouble()
    ? '${value.round()}'
    : value.toStringAsFixed(1).replaceAll('.', ',');

/// Qué quiere decir la cifra, para quien no conoce la escala.
String partGradeWord(double value) => switch (value) {
      >= 5 => 'La mejor',
      >= 4 => 'Buena',
      >= 3 => 'Cumple',
      >= 2 => 'Justa',
      _ => 'No conviene',
    };

/// El tipo de pieza al que vale la nota, como se dice: «En cámaras».
String partKindLabel(String kind, {required String family}) =>
    _kinds[kind] ?? family.toLowerCase();

const _kinds = {
  'bombin': 'bombines',
  'caliper': 'calipers',
  'camara': 'cámaras',
  'cambio': 'cambios',
  'cambio-delantero': 'cambios delanteros',
  'cadena': 'cadenas',
  'candado': 'candados',
  'cassette': 'cassettes',
  'collerin': 'collerines',
  'direccion': 'direcciones',
  'disco': 'discos',
  'eje': 'ejes',
  'freno-hidraulico': 'frenos hidráulicos',
  'funda': 'fundas',
  'herraduras': 'herraduras',
  'liquido': 'líquidos de freno',
  'lubricante': 'lubricantes',
  'luz': 'luces',
  'manilla-cambio': 'manillas de cambio',
  'manillas-freno': 'manillas de freno',
  'maza': 'mazas',
  'missinglink': 'missinglinks',
  'motor': 'motores',
  'neumatico': 'neumáticos',
  'parche': 'parches',
  'pastillas': 'pastillas',
  'patines': 'patines',
  'pedales': 'pedales',
  'pinon': 'piñones',
  'piola': 'piolas',
  'punos': 'puños',
  'sillin': 'asientos',
  'volante': 'volantes',
};
