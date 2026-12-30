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
  if (value is bool) return value ? '$name: sí' : null;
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
    return answers.isEmpty ? null : '$name: ${_joined(answers)}';
  }
  return isServiceAnswerEmpty(value) ? null : '$name: ${said(value)}';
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
