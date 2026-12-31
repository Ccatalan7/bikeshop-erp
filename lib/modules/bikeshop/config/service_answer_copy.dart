/// Cómo se lee en la línea del trabajo lo que se contestó en «Configurar».
///
/// De la línea pasa al presupuesto y a la factura que recibe el cliente: va como
/// un dato («Cambio de funda: sí») y no como la pregunta que leyó el taller
/// («¿Incluye funda de cables?: Sí»). De septiembre a diciembre de 2026, 36 de
/// 409 facturas salieron con la pregunta entera.
library;

/// El dato, por la clave de su pregunta. La misma clave dice lo mismo en
/// cualquier servicio.
const Map<String, String> _names = {
  'which_wheel': 'Rueda',
  'symptom': 'Síntoma',
  'bearing_replacement_needed': 'Cambio de rodamientos',
  // Motor
  'bottom_bracket_family': 'Motor',
  'bb_shell_width_mm': 'Ancho de la caja',
  'bb_shell_diameter_mm': 'Diámetro de la caja',
  'spindle_interface': 'Eje del motor',
  'replace_unit': 'Cambio de motor o rodamientos',
  // Frenos
  'brake_type': 'Freno',
  'brake_type_mech': 'Freno',
  'brake_system': 'Marca del freno',
  'rotor_size': 'Disco',
  'rotor_condition': 'Estado del disco',
  'damage_level': 'Daño del disco',
  'piston_count': 'Pistones',
  'piston_stuck': 'Pistón pegado',
  'seal_leak': 'Pierde líquido',
  'replace_seals': 'Cambio de sellos',
  'contamination_level': 'Suciedad de los pistones',
  'fluid_type': 'Líquido',
  'fluid_check': 'Revisión del líquido',
  'pad_condition': 'Pastillas',
  'pad_contaminated': 'Pastillas contaminadas',
  'include_pads': 'Cambio de pastillas',
  'replace_pads': 'Cambio de pastillas',
  'replace_parts': 'Cambio de piezas',
  // Dirección
  'crown_race_condition': 'Pista de la horquilla',
  // Transmisión
  'front_chainring_count': 'Platos',
  'rear_cog_count': 'Piñones',
  'freehub_type': 'Núcleo',
  'derailleurs': 'Desviadores',
  'derailleur_check': 'Revisión de desviadores',
  'cable_condition': 'Piolas y fundas',
  'include_housing': 'Cambio de funda',
  'chain_wear': 'Cadena',
  'lube_type': 'Lubricante',
  // Ruedas
  'wheel_size': 'Aro',
  'axle_type': 'Eje',
  'bearing_system': 'Rodamientos',
  'freehub_service_needed': 'Revisión del núcleo',
  'hole_count': 'Perforaciones',
  'build_pattern': 'Enrayado',
  'hub_selected': 'Maza',
  'rim_selected': 'Llanta',
  'spoke_model': 'Rayos',
  'rim_damage': 'Daño de la llanta',
  'rim_tape_condition': 'Cubre llanta',
  'rim_tape_width_mm': 'Cinta tubeless',
  'tire_condition': 'Neumático',
  'tire_tubeless_ready': 'Neumático tubeless',
  'sealant_volume_ml': 'Líquido sellante',
  'valve_type': 'Válvula',
  'valve_length_mm': 'Largo de válvula',
  'puncture_cause': 'Causa del pinchazo',
};

/// Lo que se elige en «Configurar» trae la medida o qué hacer («Desgastada
/// (0,5-0,75 %) - reemplazar pronto»); en la línea va sólo cómo está.
const Map<String, Map<String, String>> _values = {
  'brake_type': _brakes,
  'brake_type_mech': _brakes,
  'fluid_type': {
    'aceite_mineral': 'aceite mineral',
    'dot_4': 'DOT 4',
    'dot_5_1': 'DOT 5.1',
  },
  'pad_condition': {
    'ok': 'buen estado',
    'worn': 'gastadas',
    'critical': 'muy gastadas',
  },
  'rotor_condition': {
    'ok': 'buen estado',
    'glazed': 'sucio o cristalizado',
    'warped': 'doblado',
    'replace': 'hay que cambiarlo',
  },
  'damage_level': {'minor': 'leve', 'moderate': 'moderado', 'severe': 'severo'},
  'contamination_level': {
    'none': 'no tienen',
    'light': 'poca',
    'moderate': 'media',
    'severe': 'mucha',
  },
  'chain_wear': {
    'ok': 'buen estado',
    'worn': 'gastada',
    'replace': 'muy gastada',
  },
  'cable_condition': {
    'ok': 'buen estado',
    'high_friction': 'duras',
    'frayed': 'deshilachadas',
    'corroded': 'oxidadas',
    'housing_damaged': 'funda dañada',
    'replace': 'muy dañadas',
  },
  'lube_type': {
    'dry': 'seco',
    'wet': 'húmedo',
    'ceramic': 'cerámico',
    'wax': 'cera',
  },
  'rim_damage': {'none': 'no tiene', 'minor': 'leve', 'major': 'grave'},
  'derailleurs': {'front': 'delantero', 'rear': 'trasero'},
  'freehub_type': {
    'threaded_freewheel': 'piñón a rosca',
    'fixed_threaded': 'rosca fija',
    'coaster_hub': 'contrapedal',
  },
  'valve_type': {
    'presta': 'francesa',
    'schrader': 'auto',
    'other': 'otra',
  },
  'rim_tape_condition': {
    'ok': 'buen estado',
    'worn': 'gastado',
    'missing': 'falta',
  },
  'crown_race_condition': {
    'ok': 'buen estado',
    'worn': 'gastada',
    'replace': 'hay que cambiarla',
  },
};

const Map<String, String> _brakes = {
  'rim': 'de llanta',
  'v_brake': 'V-Brake',
  'cantilever': 'cantilever',
  'road_caliper_short_reach': 'de llanta, de ruta',
  'road_caliper_long_reach': 'de llanta, de ruta',
  'mechanical_disc': 'disco mecánico',
  'hydraulic_disc': 'disco hidráulico',
  'roller_brake': 'roller',
  'drum_brake': 'tambor',
  'coaster_brake': 'contrapedal',
  'band_brake': 'banda',
};

/// El nombre ya dice de qué son: «Platos: 3», no «Platos: 3 platos».
const Set<String> _counts = {
  'front_chainring_count',
  'rear_cog_count',
  'piston_count',
};

/// Un número que llega solo, de la ficha de la bici, dice su medida.
const Map<String, String> _units = {
  'bb_shell_width_mm': 'mm',
  'bb_shell_diameter_mm': 'mm',
  'rotor_size': 'mm',
  'rim_tape_width_mm': 'mm',
  'valve_length_mm': 'mm',
  'sealant_volume_ml': 'ml',
};

/// Lo que se elige o se escribe aquí parte con una marca o un modelo: no se baja
/// a minúscula.
const Set<String> _properNames = {
  'bottom_bracket_family',
  'spindle_interface',
  'brake_system',
  'freehub_type',
  'valve_type',
  'hub_selected',
  'rim_selected',
  'spoke_model',
};

/// `Cambio de funda: sí`, `Platos: 3`, `Desviadores: delantero y trasero`. Nulo
/// si no se contestó, y también con un «no»: en la línea va lo que se hace y lo
/// que se encontró. La respuesta entera queda guardada aparte.
///
/// [question] es el texto de la pregunta, para una que este archivo no conoce, y
/// [labelOf] el nombre de cada opción.
String? serviceAnswerText(
  String key,
  Object? value, {
  required String question,
  required String Function(String raw) labelOf,
}) {
  final name = serviceAnswerName(key, question: question);
  final said = _said(key, value, name: name, labelOf: labelOf);
  return said == null ? null : '$name: $said';
}

/// Lo que va después de los dos puntos.
String? _said(
  String key,
  Object? value, {
  required String name,
  required String Function(String raw) labelOf,
}) {
  if (value is bool) return value ? 'sí' : null;
  String said(Object? raw) {
    final text = '$raw';
    var label = _values[key]?[text] ?? labelOf(text);
    // «Eje: pasante 12 mm», no «Eje: eje pasante 12 mm».
    if (label.toLowerCase().startsWith('${name.toLowerCase()} ')) {
      label = label.substring(name.length + 1);
    }
    if (_counts.contains(key)) {
      return RegExp(r'^\d+').stringMatch(label) ?? label;
    }
    if (_units[key] case final unit?
        when RegExp(r'^\d+(?:[.,]\d+)?$').hasMatch(label)) {
      return '${label.replaceAll('.', ',')} $unit';
    }
    return _properNames.contains(key) ? label : _lowered(label);
  }

  if (value is List) {
    final answers = [
      for (final raw in value)
        if (!isServiceAnswerEmpty(raw)) said(raw),
    ];
    // Delantero antes que trasero, se hayan tocado en el orden que sea.
    if (key == 'derailleurs') answers.sort();
    return answers.isEmpty ? null : _joined(answers);
  }
  return isServiceAnswerEmpty(value) ? null : said(value);
}

/// `Cambio de funda`: cómo se llama lo que se pregunta.
String serviceAnswerName(String key, {required String question}) =>
    _names[key] ?? question.replaceAll(RegExp('[¿?]'), '').trim();

/// Sin nada que escribir. `unknown` llega de la ficha de la bici: nadie lo ha
/// mirado.
bool isServiceAnswerEmpty(Object? value) =>
    value == null || value == 'unknown' || '$value'.trim().isEmpty;

/// `ruido, roce constante y poca potencia`.
String _joined(List<String> parts) => parts.length < 2
    ? parts.first
    : '${parts.take(parts.length - 1).join(', ')} y ${parts.last}';

/// La primera letra en minúscula, salvo en una sigla: «DOT 4», «V-Brake».
String _lowered(String text) =>
    text.length > 1 && text[1] != text[1].toUpperCase()
        ? text[0].toLowerCase() + text.substring(1)
        : text;

// ── En corto, bajo el nombre del servicio ────────────────────────────────────

/// Ahí la respuesta va sin su rótulo: «Shimano HG», «36H» y «juego» se explican
/// solas. Éstas no, y dicen de qué son: «lubricante húmedo», «pastillas
/// gastadas». «…» es la respuesta.
const Map<String, String> _shorts = {
  'bottom_bracket_family': 'motor …',
  'bb_shell_width_mm': 'caja de …',
  'bb_shell_diameter_mm': 'caja de … de diámetro',
  'spindle_interface': 'eje …',
  'brake_system': 'freno …',
  'rotor_size': 'disco de …',
  'rotor_condition': 'disco …',
  'damage_level': 'daño del disco: …',
  'piston_count': '… pistones',
  'contamination_level': 'suciedad …',
  'pad_condition': 'pastillas …',
  'crown_race_condition': 'pista de la horquilla …',
  'front_chainring_count': '… platos',
  'rear_cog_count': '… piñones',
  'cable_condition': 'piolas y fundas …',
  'chain_wear': 'cadena …',
  'lube_type': 'lubricante …',
  'wheel_size': 'aro …',
  'axle_type': 'eje …',
  'hub_selected': 'maza …',
  'rim_selected': 'llanta …',
  'spoke_model': 'rayos …',
  'rim_damage': 'daño de la llanta: …',
  'rim_tape_condition': 'cubre llanta …',
  'rim_tape_width_mm': 'cinta tubeless de …',
  'tire_condition': 'neumático …',
  'sealant_volume_ml': '… de líquido sellante',
  'valve_type': 'válvula …',
  'valve_length_mm': 'válvula de …',
  'puncture_cause': 'causa: …',
};

/// Las opciones que no calzan en esa forma. Una vacía no dice nada sola.
const Map<String, Map<String, String>> _shortValues = {
  'bottom_bracket_family': {
    'americano_one_piece': 'motor americano',
    'cuadrado_cartucho': 'motor cuadrado',
    'other': '',
  },
  'spindle_interface': {
    'square_jis': 'eje cuadrado JIS',
    'square_iso': 'eje cuadrado ISO',
    'square_taper': 'eje cuadrado',
    'cottered': 'eje con chaveta',
    'one_piece': 'eje americano',
  },
  'brake_type': _shortBrakes,
  'brake_type_mech': _shortBrakes,
  'brake_system': {'generico': 'freno genérico'},
  'contamination_level': {
    'none': 'pistones limpios',
    'light': 'poca suciedad',
    'moderate': 'suciedad media',
    'severe': 'mucha suciedad',
  },
  'cable_condition': {'housing_damaged': 'funda dañada'},
  'lube_type': {'wax': 'lubricante de cera'},
  'wheel_size': {'otra': ''},
  'bearing_system': {
    'mixto': 'rodamientos mixtos',
    'rodamientos_sellados': 'rodamientos sellados',
  },
  'build_pattern': {'other': ''},
  'rim_damage': {'none': 'llanta sin daño'},
  'rim_tape_condition': {'missing': 'falta el cubre llanta'},
  'valve_type': {'other': 'otra válvula'},
};

const Map<String, String> _shortBrakes = {
  'rim': 'freno de llanta',
  'road_caliper_short_reach': 'freno de llanta, de ruta',
  'road_caliper_long_reach': 'freno de llanta, de ruta',
  'roller_brake': 'freno roller',
  'drum_brake': 'freno de tambor',
  'band_brake': 'freno de banda',
};

/// Hasta diciembre de 2026 la línea guardaba la pregunta entera.
const Map<String, String> _asked = {
  'Síntoma principal': 'symptom',
  'Síntomas observados': 'symptom',
  'Reemplazar rodamientos': 'bearing_replacement_needed',
  'Familia pedalier / BB': 'bottom_bracket_family',
  'Ancho caja pedalier': 'bb_shell_width_mm',
  'Interfaz del eje': 'spindle_interface',
  'Reemplazar unidad / rodamientos': 'replace_unit',
  'Tipo de freno': 'brake_type',
  'Plataforma de freno': 'brake_type',
  'Estado del disco/rotor': 'rotor_condition',
  'Tipo de fluido': 'fluid_type',
  'Revisar nivel de fluido hidráulico': 'fluid_check',
  'Estado de las pastillas': 'pad_condition',
  'Incluir cambio de pastillas': 'include_pads',
  'Reemplazar pastillas': 'replace_pads',
  'Estado de la pista de corona': 'crown_race_condition',
  'Platos delanteros': 'front_chainring_count',
  'Pinones traseros': 'rear_cog_count',
  'Piñones traseros': 'rear_cog_count',
  'Driver / freehub': 'freehub_type',
  'Que desviadores': 'derailleurs',
  'Qué desviadores': 'derailleurs',
  'Revisar derailleur': 'derailleur_check',
  'Estado cables y fundas': 'cable_condition',
  'Incluye funda de cables': 'include_housing',
  'Desgaste de la cadena': 'chain_wear',
  'Tipo de lubricante': 'lube_type',
  'Tamaño de rueda': 'wheel_size',
  'Tipo de eje': 'axle_type',
  'Sistema de rodamientos': 'bearing_system',
  'Revisar cuerpo de freehub': 'freehub_service_needed',
  'Cantidad de perforaciones': 'hole_count',
  'Tipo de válvula': 'valve_type',
};

/// Lo contestado, bajo el nombre del servicio y sin repetir de qué se habla:
/// `1×9 · desviador trasero · piolas y fundas duras`. Un no, no dice nada.
///
/// [given] viene como se guardó, `Piolas y fundas: duras`, y [options] con lo que
/// se eligió en cada pregunta: con eso una línea de antes, que trae la pregunta y
/// la opción enteras, se lee igual que una de hoy.
List<String> shortServiceAnswers(List<String> given, {Map? options}) {
  final parts = [
    for (final part in given)
      if (_short(part, options) case final one?) one,
  ];
  String? countOf(String key) {
    final part = parts.where((part) => part.key == key).firstOrNull;
    return part == null ? null : RegExp(r'\d+').stringMatch(part.said);
  }

  // Los platos y los piñones se dicen juntos.
  final rings = countOf('front_chainring_count');
  final cogs = countOf('rear_cog_count');
  final gears = rings == null || cogs == null ? null : '$rings×$cogs';
  return [
    for (final (:key, :said) in parts)
      if (gears != null && key == 'front_chainring_count')
        gears
      else if (gears == null || key != 'rear_cog_count')
        said,
  ];
}

({String? key, String said})? _short(String part, Map? options) {
  final at = part.indexOf(': ');
  if (at < 0) return (key: null, said: part);
  final name = part.substring(0, at).replaceAll(RegExp('[¿?]'), '').trim();
  final text = part.substring(at + 2).trim();
  final key = _keyOf(name, options);
  final said = switch (text.toLowerCase()) {
    'no' || 'unknown' || '' => '',
    'sí' || 'si' => _lowered(_names[key] ?? name),
    // Una pregunta que no se conoce se dice entera.
    _ when key == null => '${_lowered(name)}: $text',
    _ => _inWords(key, options?[key], text),
  };
  // «Desconocido / sin confirmar» es no saberlo.
  return said.isEmpty || said.toLowerCase().contains('desconocid')
      ? null
      : (key: key, said: said);
}

/// De qué pregunta es un rótulo. Dos preguntas pueden decirlo igual: es la que
/// se contestó.
String? _keyOf(String name, Map? options) {
  if (_asked[name] case final key?) return key;
  final keys = [
    for (final MapEntry(:key, :value) in _names.entries)
      if (value == name) key,
  ];
  return keys.where((key) => options?[key] != null).firstOrNull ??
      keys.firstOrNull;
}

/// La respuesta con lo que le falta para entenderse sola. [raw] es la opción, si
/// se guardó, y [text] cómo quedó escrita: antes, con todo lo que explicaba la
/// pregunta («Gastada (0,5-0,75 %) - cambiar pronto»).
String _inWords(String key, Object? raw, String text) {
  if (_shortValues[key]?[raw] case final whole?) return whole;
  final chosen = raw is List ? raw : [raw];
  final isNamed = chosen.isNotEmpty &&
      chosen.every((option) => _values[key]?.containsKey(option) ?? false);
  final written = text.split(', ');
  final said = _said(
        key,
        isNamed
            ? raw
            // Varias, una por una: «Ruido, Vibración».
            : raw is List && written.length == raw.length
                ? written
                : text,
        name: _names[key] ?? key,
        labelOf: (label) => label,
      ) ??
      '';
  return switch (key) {
    _ when said.isEmpty => '',
    'front_chainring_count' when said == '1' => '1 plato',
    'rear_cog_count' when said == '1' => '1 piñón',
    'derailleurs' =>
      said.contains(' y ') ? 'los dos desviadores' : 'desviador $said',
    // `36H` ya se entiende.
    'hole_count' when RegExp(r'^\d+$').hasMatch(said) => '$said perforaciones',
    // «Cierre rápido 9 mm (delantero)» ya dice de qué es, y el lado lo dice la
    // línea.
    'axle_type' when said.startsWith('cierre') =>
      said.replaceFirst(RegExp(r' \((?:delantero|trasero)\)$'), ''),
    _ => (_shorts[key] ?? '…').replaceFirst(
        '…',
        switch (said) {
          'buen estado' => 'en buen estado',
          _ when said.startsWith('hay que cambiar') => 'por cambiar',
          _ => said,
        },
      ),
  };
}
