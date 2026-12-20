part of 'ali_listing_advisor.dart';

/// Hay dos comprobaciones distintas. La cita debe pertenecer a la fuente
/// nombrada y el dato debe poder leerse de esa misma cita. Para las fotos
/// se conserva el texto transcrito por el lector. No se certifica el OCR.
Map<String, String> _withPhotos(
    Map<String, String> sources, Map result, int count) {
  final all = Map.of(sources);
  final transcripts = result['photos'];
  if (transcripts is Map) {
    for (var i = 1; i <= count; i++) {
      final id = 'photo:$i';
      final text = transcripts[id];
      if (text is String && text.trim().isNotEmpty) {
        all[id] = _bounded(text, 1200);
      }
    }
  }
  return all;
}

Map<String, dynamic>? _groundedSource(Map claim, Map<String, String> sources) {
  final id = claim['source'];
  final quote = claim['quote'];
  if (id is! String ||
      quote is! String ||
      quote.length > 240 ||
      quote.trim().isEmpty ||
      !(sources[id]?.contains(quote) ?? false)) {
    return null;
  }
  return {'source': id, 'quote': quote};
}

typedef _Observation = ({Object value, String source, String quote});
int _priority(String id) => switch (id) {
      'variant' => 0,
      'title' => 3,
      _ => id.startsWith('photo:') ? 1 : 2,
    };

/// Una variante manda sobre el surtido del título. Dos valores del mismo
/// rango dejan el dato pendiente en lugar de escoger el primero.
_Observation? _best(Iterable<_Observation> readings) {
  final sorted = readings.toList()
    ..sort((a, b) => _priority(a.source).compareTo(_priority(b.source)));
  if (sorted.isEmpty) return null;
  final first = sorted.first;
  return sorted.any((r) =>
          _priority(r.source) == _priority(first.source) &&
          r.value != first.value)
      ? null
      : first;
}

String _fold(String value) => value
    .toLowerCase()
    .replaceAll(',', '.')
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll(RegExp(r'[\s_\-]+'), ' ')
    .trim();

/// Formas confirmadas en docs/wiki/compatibilidad/paginas/frenos-de-disco.md.
/// MS y MJ describen el compuesto. La letra terminal sí cambia la forma.
const _pads = {
  'dust': {
    'DS01S': 'B01S',
    'DS02S': 'A01S',
    'DS03S': 'G03S',
    'DS05S': 'Avid BB7',
    'DS06S': 'SRAM Elixir',
    'DS15S': 'SRAM Guide',
    'DS09S': 'Magura MT2',
    'DS11S': 'Zoom mechanical',
    'DS19S': 'JAK-5',
  },
  'ztto': {
    '01B': 'B01S',
    '01D': 'A01S',
    '01F': 'G03S',
    '01E': 'D01S',
    '02A': 'Avid BB7',
    '02B': 'Avid BB5',
    '02D': 'SRAM Elixir',
    '02F': 'SRAM Guide',
    '03F': 'Magura MT2',
    '11C': 'Zoom mechanical',
  },
};

String? _referenceShape(String raw) {
  final value = _fold(raw.split('(').first);
  if (RegExp(r'\b(b0[135]s?|shimano b)\b').hasMatch(value)) return 'B01S';
  if (RegExp(r'\b(a01s?|shimano a)\b').hasMatch(value)) return 'A01S';
  if (RegExp(r'\b(g0[35]s|j04c|shimano g)\b').hasMatch(value)) return 'G03S';
  if (RegExp(r'\b(d0[13]s|h03c|shimano d)\b').hasMatch(value)) return 'D01S';
  if (RegExp(r'\b(bb7|juicy)\b').hasMatch(value)) return 'Avid BB7';
  if (RegExp(r'\bbb5\b').hasMatch(value)) return 'Avid BB5';
  // Éste es el nombre completo de la forma en la ficha del ERP. «Level»
  // a secas o «DB» a secas no identifican una forma.
  if (value == 'sram level y db' ||
      RegExp(r'\b(elixir|db[135])\b').hasMatch(value)) {
    return 'SRAM Elixir';
  }
  if (RegExp(r'\b(guide|g2)\b(?! re)').hasMatch(value)) return 'SRAM Guide';
  if (RegExp(r'\bmt[2468]\b').hasMatch(value) && value.contains('magura')) {
    return 'Magura MT2';
  }
  if (RegExp(r'\b(jak 5|b777)\b').hasMatch(value)) return 'JAK-5';
  if (value == 'zoom' ||
      RegExp(r'zoom (?:mechanical|de piola)').hasMatch(value)) {
    return 'Zoom mechanical';
  }
  return null;
}

// «Para Shimano» describe el destino de la pastilla, no su fabricante.
String _makerPart(String text) => text
    .split(RegExp(r'\b(?:for|para|compatible|fits)\b', caseSensitive: false))
    .first;

_Observation? _brand(Map<String, String> sources) {
  final readings = <_Observation>[];
  for (final row in sources.entries) {
    final property = row.key.startsWith('property:');
    if (property &&
        !RegExp(r'^(brand(?: name)?|marca)\s*:', caseSensitive: false)
            .hasMatch(row.value)) {
      continue;
    }
    final prefix = _makerPart(row.value);
    final names = RegExp(r'\b(DUST|ZTTO|Shimano)\b', caseSensitive: false)
        .allMatches(prefix);
    if (property && names.isEmpty) return null;
    for (final match in names) {
      readings.add(
          (value: match[0]!.toLowerCase(), source: row.key, quote: match[0]!));
    }
  }
  if (readings.map((r) => r.value).toSet().length > 1) return null;
  return _best(readings);
}

final _padCode = RegExp(
    r'\b(?:DS[\s-]?\d{2}[A-Z]|M[SJ][\s-]?\d{2,3}[A-Z]?|[ABGD]\d{2}S|[JH]\d{2}C)\b',
    caseSensitive: false);

_Observation? _pad(Map<String, String> sources, _Observation? brand) {
  if (brand == null) return null;
  final readings = <_Observation>[];
  for (final row in sources.entries) {
    for (final match in _padCode.allMatches(_makerPart(row.value))) {
      final code = match[0]!.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
      final shape = switch (brand.value) {
        'ztto' when code.startsWith('MS') || code.startsWith('MJ') =>
          _pads['ztto']![code.substring(2)],
        'dust' => _pads['dust']![code],
        'shimano' => _referenceShape(code),
        _ => null,
      };
      readings.add((value: shape ?? '', source: row.key, quote: match[0]!));
    }
  }
  final result = _best(readings);
  return result?.value == '' ? null : result;
}

_Observation? _pack(Map<String, String> sources) {
  final reads = <_Observation>[];
  final pattern = RegExp(
      r'\b(\d{1,4})\s*(?:pcs?|pieces?|piezas?|unidades?|units?|pares|pairs?)\b|\b(?:pack of|paquete de)\s*(\d{1,4})\b',
      caseSensitive: false);
  for (final row in sources.entries) {
    for (final match in pattern.allMatches(row.value)) {
      final size = int.parse(match[1] ?? match[2]!);
      if (size > 0) reads.add((value: size, source: row.key, quote: match[0]!));
    }
  }
  return _best(reads);
}

String? _mount(String raw) {
  final text = _fold(raw);
  final center = RegExp(r'\bcenter ?lock\b').hasMatch(text);
  final six = RegExp(
          r'\b(?:6|six|seis) (?:bolts?|pernos?|tornillos?|holes?|agujeros?)\b')
      .hasMatch(text);
  if (center == six) return null;
  return center ? 'Centerlock' : '6 pernos';
}

String? _brakingSurface(String text) {
  final folded = _fold(text);
  final disc = RegExp(r'\b(?:disco|disc|disk)\b').hasMatch(folded);
  final rim = RegExp(r'\b(?:llanta|rim|v brake)\b').hasMatch(folded);
  if (disc == rim) return null;
  return disc ? 'Disco' : 'Llanta';
}

String? _valve(String text) {
  final folded = _fold(text);
  final readings = <String>{
    if (supplierValveTypeFromText(folded) case final valve?) valve,
    for (final match
        in RegExp(r'\b(presta|schrader|dunlop)\b').allMatches(folded))
      match[0]!,
  };
  return readings.length == 1 ? readings.single : null;
}

num? _number(String s) => num.tryParse(s.trim().replaceAll(',', '.'));

/// El valor de una medida no puede proceder del código del producto,
/// de un precio ni del número de unidades en un paquete.
List<RegExpMatch> _measures(String text, String unit) => RegExp(
      r'(?:^|[^\d.,])(\d+(?:[.,]\d+)?)\s*' +
          RegExp.escape(unit) +
          r'(?![a-zA-Z])',
      caseSensitive: false,
    ).allMatches(text).toList();

bool _alternatives(String text, String unit) {
  if (unit.isEmpty) return false;
  if (_measures(text, unit).map((m) => _number(m[1]!)).toSet().length > 1) {
    return true;
  }
  return RegExp(
          r'\d+(?:[.,]\d+)?(?:\s*[/|;]\s*|,\s+|\s+)(?:\d+(?:[.,]\d+)?\s*)' +
              RegExp.escape(unit) +
              r'\b',
          caseSensitive: false)
      .hasMatch(text);
}

/// También se publican como «160/180/203mm» con una sola unidad al final.
/// La palabra mm de otra medida (p. ej. el espesor) no valida un SKU.
Set<String> _rotorSizes(String raw) => {
      for (final group in RegExp(
              r'\b\d{3}(?:(?:\s*[/|;,]\s*|\s+)\d{3})*\s*mm\b',
              caseSensitive: false)
          .allMatches(raw))
        for (final value in RegExp(r'\d{3}').allMatches(group[0]!)) value[0]!
    };

const _extra = {
  'brand': 'Marca',
  'model_code': 'Código',
  'dimensions': 'Medidas',
  'caliper': 'Cáliper'
};

List<_Observation> _direct(StockFitFact f, Map<String, String> sources) {
  final result = <_Observation>[];
  for (final source in sources.entries) {
    final id = source.key;
    final raw = source.value;
    if (raw.isEmpty) continue;
    Object? value;
    final quote = raw;
    switch (f.key) {
      case 'rotor_mount_type':
        value = _mount(raw);
      case 'braking_surface':
        value = _brakingSurface(raw);
      case 'valve_standard':
      case 'valve_type':
        value = _valve(raw);
      case 'rotor_diameter_mm':
      case 'rotor_diameter_mm_value':
        final sizes = _rotorSizes(raw);
        // La tabla de propiedades describe la publicación entera. Una
        // medida predeterminada ahí no selecciona una variante del surtido.
        final offered = _rotorSizes(sources['title']!);
        if (offered.length > 1 && id.startsWith('property:')) continue;
        if (sizes.length == 1) {
          value = _number(sizes.single);
        } else if (id == 'variant' && sizes.isEmpty) {
          // Las opciones abreviadas suelen omitir la unidad del título.
          final selected = RegExp(r'^(\d{3})(?:\b|-)').firstMatch(raw.trim());
          if (selected != null && offered.contains(selected[1])) {
            value = _number(selected[1]!);
          }
        }
    }
    if (value != null && quote.length <= 240) {
      result.add((source: id, value: value, quote: quote));
    }
  }
  return result;
}

Iterable<_Observation> _claimsFor(
  StockFitFact f,
  Map<String, String> sources,
  List<Map> claims,
) sync* {
  final numeric = _number(f.value) != null;
  final unit = f.unit ?? '';
  final definition = SupplierNeedSearchField(
      key: f.key,
      label: f.label,
      dataType: numeric ? 'number' : 'text',
      unit: unit);
  for (final claim in claims.where((c) => c['key'] == f.key)) {
    if (_groundedSource(claim, sources) == null) continue;
    final id = claim['source'] as String;
    final quote = claim['quote'] as String;
    final source = sources[id]!;
    final raw = claim['value'];
    if (raw is! String && raw is! num) continue;
    if (raw is String && (raw.trim().isEmpty || raw.length > 120)) continue;
    if (numeric) {
      if (id.startsWith('property:') &&
          _alternatives(sources['title']!, unit)) {
        continue;
      }
      final measured = _number(raw.toString());
      if (measured == null ||
          !measured.isFinite ||
          _alternatives(source, unit)) {
        continue;
      }
      if (unit.isNotEmpty &&
          !_measures(quote, unit).any((m) => _number(m[1]!) == measured)) {
        continue;
      }
      if (supplierQuoteEvidence(
              field: definition,
              value: measured,
              quote: quote,
              rowText: source) !=
          SupplierSpecEvidence.stated) {
        continue;
      }
      yield (source: id, quote: quote, value: measured);
    } else if (quote.toLowerCase().contains(raw.toString().toLowerCase())) {
      final concept = canonicalSupplierSpecConcept(_fold(raw.toString()));
      if (concept != null && RegExp(r'\b(?:or|o)\b|/').hasMatch(source)) {
        continue;
      }
      yield (source: id, quote: quote, value: raw.toString());
    }
  }
}

_Observation? _fact(
  StockFitFact f,
  Map<String, String> sources,
  List<Map> claims,
  _Observation? brand,
) {
  if (f.key == 'pad_shape_code') return _pad(sources, brand);
  // Una medida alternativa del título no se vuelve una medida comprobada
  // porque el lector haya citado sólo una parte de la frase.
  if (const {
    'rotor_diameter_mm',
    'rotor_diameter_mm_value',
    'rotor_mount_type',
    'braking_surface',
    'valve_standard',
    'valve_type'
  }.contains(f.key)) {
    return _best(_direct(f, sources));
  }
  return _best(_claimsFor(f, sources, claims));
}

SupplierNeedMatchState _compare(StockFitFact field, _Observation? reading) {
  if (reading == null) return SupplierNeedMatchState.possible;
  Object? wanted = _number(field.value) ?? field.value;
  Object? found = reading.value;
  var exclusive = wanted is num;
  if (field.key == 'pad_shape_code') {
    wanted = _referenceShape(field.value);
    exclusive = true;
  } else if (field.key == 'braking_surface') {
    wanted = _brakingSurface(field.value);
    exclusive = true;
  } else if (field.key == 'rotor_mount_type') {
    wanted = _mount(field.value);
    exclusive = true;
  } else if (field.key == 'valve_standard' || field.key == 'valve_type') {
    exclusive = true;
  } else if (wanted is String) {
    final concept = canonicalSupplierSpecConcept(_fold(wanted));
    if (concept != null) {
      wanted = concept;
      found = canonicalSupplierSpecConcept(_fold(reading.value.toString()));
      exclusive = true;
    }
  }
  if (wanted == null || found == null) return SupplierNeedMatchState.possible;
  final state = compareSupplierFact(
    field: SupplierNeedSearchField(
        key: field.key,
        label: field.label,
        unit: field.unit,
        dataType: wanted is num ? 'number' : 'text'),
    expected: wanted,
    observed: found,
  );
  // Texto libre en dos idiomas puede nombrar lo mismo. Sólo un dato
  // excluyente, tipado y verificable justifica marcar «No calza».
  return !exclusive && state == SupplierNeedMatchState.conflict
      ? SupplierNeedMatchState.possible
      : state;
}

AliListingAdvice _judge({
  required String? needKey,
  required Map<String, dynamic>? needEvidence,
  required List<StockFitFact> fields,
  required Map<String, String> sources,
  required Object? claims,
}) {
  final brand = _brand(sources);
  final pack = _pack(sources);
  final rows = claims is List
      ? claims.whereType<Map>().take(60).toList()
      : const <Map>[];
  final facts = <Map<String, dynamic>>[];
  final conflicts = <String>[];
  final unknown = <String>[];
  final matches = <String>[];
  for (final f in fields) {
    final reading = _fact(f, sources, rows, brand);
    final state = _compare(f, reading);
    final unit = f.unit ?? '';
    final actual = '${reading?.value ?? ''}${unit.isEmpty ? '' : ' $unit'}';
    if (f.decisive) {
      switch (state) {
        case SupplierNeedMatchState.exact:
          matches.add(actual);
        case SupplierNeedMatchState.conflict:
          conflicts.add('${f.label} · $actual');
        case SupplierNeedMatchState.possible:
          final missingBrand = f.key == 'pad_shape_code' &&
              brand == null &&
              sources.values.any(_padCode.hasMatch);
          unknown.add(missingBrand ? 'Marca' : f.label);
      }
    }
    if (reading != null) {
      facts.add({
        'key': f.key,
        'label': f.label,
        'value': reading.value,
        if (unit.isNotEmpty) 'unit': unit,
        'source': reading.source,
        'quote': reading.quote,
        if (f.key == 'pad_shape_code' && brand != null)
          'brand_evidence': {'source': brand.source, 'quote': brand.quote},
        'state': switch (state) {
          SupplierNeedMatchState.exact => 'match',
          SupplierNeedMatchState.possible => 'unknown',
          SupplierNeedMatchState.conflict => 'conflict',
        }
      });
    }
  }
  // Las observaciones libres sirven en la caja incluso para una ficha
  // completamente vacía. Nunca intervienen en la decisión de calce.
  for (final entry in _extra.entries) {
    if (fields.any((f) => f.key == entry.key)) continue;
    final reading = _best([
      for (final c in rows)
        if (c['key'] == entry.key &&
            _groundedSource(c, sources) != null &&
            c['value'] is String &&
            (c['value'] as String).trim().isNotEmpty &&
            (c['quote'] as String).contains(c['value'] as String))
          (
            source: c['source'] as String,
            quote: c['quote'] as String,
            value: c['value'] as String
          ),
    ]);
    if (reading != null) {
      facts.add({
        'key': entry.key,
        'label': entry.value,
        'value': reading.value,
        'source': reading.source,
        'quote': reading.quote,
        'state': 'unknown'
      });
    }
  }

  if (needKey == null) {
    unknown.add('Necesidad');
  } else if (!fields.any((f) => f.decisive)) {
    unknown.add('Sin ficha decisiva');
  }
  final verdict = conflicts.isNotEmpty
      ? 'conflict'
      : unknown.isNotEmpty
          ? 'unknown'
          : 'match';
  final reasons = conflicts.isNotEmpty
      ? conflicts
      : unknown.isNotEmpty
          ? unknown
          : matches;
  return AliListingAdvice(
    needKey: needKey,
    needEvidence: needEvidence,
    verdict: verdict,
    reason: reasons.take(2).join(' · '),
    unitsPerPack: pack?.value as int?,
    packEvidence:
        pack == null ? null : {'source': pack.source, 'quote': pack.quote},
    facts: facts,
  );
}
