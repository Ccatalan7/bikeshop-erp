import '../config/brake_canonical_data.dart';
import '../config/drivetrain_canonical_data.dart';
import 'bikeshop_models.dart' show normalizeDiagnosisWearPercent;

/// Los códigos cortos son los de la revisión. Sólo se guardan el campo y
/// el valor de la hoja de Diagnóstico por sistema.
class QuickReviewPart {
  const QuickReviewPart(
    this.key,
    this.name,
    this._answers, {
    this.pair,
    this.good,
    this.sides = const [],
    this.along = const {},
  });

  final String key;
  final String name;
  final Map<String, (String, String, Object)> _answers;
  final String? pair;
  final String? good;
  final List<String> sides;

  /// Las fallas que se suman a otra en vez de reemplazarla.
  final Set<String> along;

  bool get paired => pair != null;
  Map<String, String> get options => _answers.map(
        (code, answer) => MapEntry(code, answer.$1),
      );

  String _section(String side) => switch (key) {
        'brake' => '${side}_brake',
        'wheel' || 'tire' || 'hub' => '${side}_wheel',
        _ => 'drivetrain',
      };
}

const quickReviewParts = {
  'drive': QuickReviewPart('drive', 'Transmisión', {
    'ok': ('Limpia y lubricada', 'chain_lubrication_status', 'ok'),
    'dirty': ('Sucia', 'chain_lubrication_status', 'dirty'),
    'dry': ('Seca', 'chain_lubrication_status', 'dry'),
  }),
  'brake': QuickReviewPart(
      'brake',
      'Frenos',
      {
        'clear': ('Sin síntomas', 'symptom_keys', kBrakeNoSymptoms),
        'low_power': ('Frena poco', 'symptom_keys', 'low_power'),
        'rubbing': ('Roza', 'symptom_keys', 'rubbing'),
        'noise': ('Suena', 'symptom_keys', 'noise'),
        // Las pastillas o los patines. «Configurar» también anota 60.
        'worn': ('Gastado', 'pad_wear_percent', kPadsWorn),
      },
      pair: 'Ambos bien',
      good: 'clear',
      sides: ['Delantero', 'Trasero']),
  'wheel': QuickReviewPart(
      'wheel',
      'Ruedas',
      {
        'ok': ('Centrada', 'rim_condition', 'ok'),
        'uneven': ('Descentrada', 'spoke_condition', 'uneven'),
        'loose': ('Rayos sueltos', 'spoke_condition', 'loose'),
        'broken': ('Rayo cortado', 'spoke_condition', 'broken'),
      },
      pair: 'Ambas centradas',
      good: 'ok',
      sides: ['Delantera', 'Trasera']),
  'tire': QuickReviewPart(
      'tire',
      'Neumáticos',
      {
        'ok': ('Bueno', 'tire_condition', 'ok'),
        'worn': ('Gastado', 'tire_condition', 'worn'),
        'damaged': ('Dañado', 'tire_condition', 'damaged'),
        'flat': ('Pinchado', 'tube_condition', 'flat'),
      },
      pair: 'Ambos buenos',
      good: 'ok',
      sides: ['Delantero', 'Trasero'],
      along: {'flat'}),
  'chain': QuickReviewPart('chain', 'Cadena', {
    'below': (kChainWearBelow50Label, 'chain_wear_band', kChainWearBelow50),
    'm50': ('0,50', 'chain_wear_percent', 50),
    'm75': ('0,75', 'chain_wear_percent', 75),
    'm100': ('1,00', 'chain_wear_percent', 100),
  }),
  'gears': QuickReviewPart('gears', 'Piñones', {
    'ok': ('Buen estado', 'cassette_condition', 'ok'),
    'worn': ('Gastados', 'cassette_condition', 'worn'),
  }),
  'shift': QuickReviewPart('shift', 'Cambios', {
    'smooth': (kShiftingOkLabel, 'shifting_condition', kShiftingOk),
    'attention': (
      'Cambio trasero desajustado',
      'rear_derailleur_condition',
      'attention'
    ),
    'high_friction': ('Piola dura', 'cable_condition', 'high_friction'),
    'frayed': ('Piola deshilachada', 'cable_condition', 'frayed'),
  }),
  'hub': QuickReviewPart(
      'hub',
      'Maza',
      {
        'ok': ('Gira suave', 'hub_bearing_condition', 'ok'),
        'play': ('Con juego', 'hub_bearing_condition', 'play'),
        'rough': ('Gira áspera', 'hub_bearing_condition', 'rough'),
      },
      pair: 'Ambas giran suave',
      good: 'ok',
      sides: ['Delantera', 'Trasera']),
};

/// Desde este desgaste la base pide cambiar las pastillas o los patines.
const kPadsWorn = 60;

const _sides = ['front', 'rear'];

/// Cada toque devuelve una hoja nueva para poder deshacerlo junto con sus
/// dos lados. Se conservan campos que la revisión rápida no sabe editar.
class QuickReviewSheet {
  QuickReviewSheet(Map<String, dynamic> json) : json = _freezeMap(json);

  final Map<String, dynamic> json;

  static Map<String, dynamic> _freezeMap(Map source) =>
      Map<String, dynamic>.unmodifiable({
        for (final entry in source.entries)
          entry.key as String: _freeze(entry.value),
      });

  static Object? _freeze(Object? value) => switch (value) {
        Map map => _freezeMap(map),
        List list => List.unmodifiable(list.map(_freeze)),
        _ => value,
      };

  Map<String, dynamic> _read(String key, String side) {
    final data = json[quickReviewParts[key]!._section(side)];
    return data is Map<String, dynamic> ? data : const {};
  }

  List<String> marks(String key, [String side = '']) {
    final data = _read(key, side);
    final selected = <String>[];
    quickReviewParts[key]!._answers.forEach((code, answer) {
      final (_, field, value) = answer;
      final raw = data[field];
      final matches = switch (field) {
        'symptom_keys' => raw is List && raw.contains(value),
        'chain_wear_percent' => normalizeDiagnosisWearPercent(raw) == value,
        'pad_wear_percent' =>
          (normalizeDiagnosisWearPercent(raw) ?? 0) >= kPadsWorn,
        _ => raw == value,
      };
      if (matches) selected.add(code);
    });
    // Una observación más específica en la hoja larga prima sobre el
    // atajo positivo. Por ejemplo, una llanta recta con un rayo cortado.
    final good = switch (key) {
      'shift' => 'smooth',
      'chain' => 'below',
      _ => quickReviewParts[key]!.good,
    };
    if (good != null &&
        selected.contains(good) &&
        (selected.length > 1 || !canToggle(key, good, side))) {
      selected.remove(good);
    }
    return selected;
  }

  // La hoja completa ofrece más estados. Cuentan en la tarea como en
  // quick_review_progress_internal, sin convertirlos en una opción parecida.
  bool _seen(String key, String side) {
    final data = _read(key, side);
    if (key == 'shift') {
      return data['shifting_condition'] == kShiftingOk ||
          const {'attention', 'bent', 'replace'}
              .contains(data['rear_derailleur_condition']) ||
          const {
            'high_friction',
            'frayed',
            'replace',
            'housing_damaged',
            'corroded'
          }.contains(data['cable_condition']);
    }
    if (key == 'brake') {
      final signs = data['symptom_keys'];
      return marks(key, side).contains('worn') ||
          signs is List &&
              (signs.any(kBrakeSymptomLabels.containsKey) ||
                  signs.length == 1 && signs.single == kBrakeNoSymptoms);
    }
    return quickReviewParts[key]!._answers.values.any((answer) {
      final value = data[answer.$2];
      if (answer.$2 == 'chain_wear_band') {
        return kChainWearBands.containsKey(value);
      }
      // Una cámara buena no dice cómo está el neumático.
      if (answer.$2 == 'tube_condition') return value == answer.$3;
      return !const {null, '', 'unknown', '[]'}.contains(value?.toString());
    });
  }

  bool done(String key) => quickReviewParts[key]!.paired
      ? _sides.every((side) => _seen(key, side))
      : _seen(key, '');

  bool bothGood(String key) {
    final good = quickReviewParts[key]!.good;
    return good != null &&
        _sides.every((side) => marks(key, side).contains(good));
  }

  String summary(String key) {
    final part = quickReviewParts[key]!;
    if (!done(key)) {
      if (part.paired) {
        for (final (index, side) in _sides.indexed) {
          if (_seen(key, side)) {
            return 'Falta ${part.sides[1 - index].toLowerCase()}';
          }
        }
      }
      return 'Falta revisar';
    }
    String label(String side) {
      final selected = marks(key, side);
      if (selected.isEmpty) {
        return (key == 'chain'
                ? kChainWearBands[_read(key, side)['chain_wear_band']]
                : null) ??
            'Anotado en Diagnóstico';
      }
      return selected.map((code) => part._answers[code]!.$1).join(', ');
    }

    if (!part.paired) return label('');
    if (bothGood(key)) return part.pair!;
    return [
      for (final side in _sides)
        if (!marks(key, side).contains(part.good))
          '${side == 'front' ? 'Adelante' : 'Atrás'} · ${label(side).toLowerCase()}',
    ].join(' / ');
  }

  /// Un atajo afirmativo no debe tapar, por ejemplo, la llanta trizada
  /// o la manilla esponjosa que sólo se editan en Diagnóstico por sistema.
  bool canToggle(String key, String code, [String side = '']) {
    final part = quickReviewParts[key]!;
    if (!part._answers.containsKey(code)) return false;
    if (side == 'both') {
      return code == part.good && _sides.every((s) => canToggle(key, code, s));
    }
    if (part.paired ? !_sides.contains(side) : side != '') return false;
    final data = _read(key, side);
    if (key == 'brake') {
      final signs = data['symptom_keys'];
      return code != 'clear' ||
          signs is! List ||
          signs.every((sign) =>
              const {kBrakeNoSymptoms, 'unknown', ''}.contains(sign) ||
              part._answers.containsKey(sign));
    }
    final field = part._answers[code]!.$2;
    bool editable(String name) {
      final raw = data[name];
      if (const {null, '', 'unknown', 'ok'}.contains(raw)) return true;
      // Un rango dicho en un servicio cede ante la medición.
      if (name == 'chain_wear_band') return true;
      final value = name == 'chain_wear_percent'
          ? normalizeDiagnosisWearPercent(raw)
          : raw;
      return part._answers.values.any((a) => a.$2 == name && a.$3 == value);
    }

    if (key == 'chain' || code == part.good || code == 'smooth') {
      return part._answers.values.every((a) => editable(a.$2));
    }
    return editable(field);
  }

  // En una hoja que ya guardó el formulario, la cámara queda vacía y no
  // ausente: sin la clave, la base entiende que escribe una app que no la
  // conoce y repone «Pinchado» (20261223180000).
  static void _clear(Map<String, dynamic> data, String field) {
    if (field == 'tube_condition' && data.containsKey('tubeless_status')) {
      data[field] = null;
    } else {
      data.remove(field);
    }
  }

  QuickReviewSheet toggle(String key, String code, [String side = '']) {
    if (!canToggle(key, code, side)) return this;
    final part = quickReviewParts[key]!;
    final (_, field, value) = part._answers[code]!;
    final remove =
        side == 'both' ? bothGood(key) : marks(key, side).contains(code);
    final next = {...json};
    for (final target in side == 'both' ? _sides : [side]) {
      final seat = part._section(target);
      final data = {..._read(key, target)};
      if (code == 'worn' && key == 'brake') {
        remove ? data.remove(field) : data[field] = value;
      } else if (key == 'brake') {
        if (code == 'clear' && marks(key, target).contains('worn')) {
          data.remove('pad_wear_percent');
        }
        final raw = data[field];
        final signs = <Object?>[if (raw is List) ...raw]
          ..removeWhere(const {kBrakeNoSymptoms, 'unknown', ''}.contains);
        if (code == 'clear') signs.clear();
        if (remove) {
          signs.remove(value);
        } else {
          signs.add(value);
        }
        if (signs.isEmpty) {
          data.remove(field);
        } else {
          data[field] = signs;
        }
      } else if (remove) {
        _clear(data, field);
      } else {
        for (final old in marks(key, target)) {
          final both = part.along.contains(code) || part.along.contains(old);
          if (both && code != part.good && old != part.good) continue;
          _clear(data, part._answers[old]!.$2);
        }
        if (key == 'chain') data.remove('chain_wear_band');
        data[field] = value;
      }
      if (data.isEmpty) {
        next.remove(seat);
      } else {
        next[seat] = data;
      }
    }
    return QuickReviewSheet(next);
  }
}
