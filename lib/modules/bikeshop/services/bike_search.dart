import '../../../shared/utils/bike_finder_search.dart';
import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../../crm/models/crm_models.dart';
import '../config/brake_canonical_data.dart';
import '../models/bikeshop_models.dart';

/// Lo que se escribió en un buscador de bicis, entendido como se habla en el
/// taller: «aro 20», «hardtail negra 29», «plegable de Manuel», «disco
/// hidráulico», «21 velocidades», «PG-752».
///
/// Todo lo escrito tiene que calzar. Las medidas y el tipo se comparan con su
/// dato, no con un texto: «aro 20» no es el año 2020, ni el modelo 820, ni un
/// teléfono. Lo demás son palabras sueltas entre la bici, su dueño, su ficha y
/// sus trabajos, con un error de tipeo tolerado.
///
/// Se lee una vez por búsqueda y se prueba en cada fila.
class BikeSearch {
  factory BikeSearch(String input) {
    var text = foldSearchText(input).replaceAll(_quotes, '"').trim();
    final wheels = <String>[];
    final speeds = <String>[];
    text = text.replaceAllMapped(_wheelPhrase, (m) {
      final size = m[1] ?? m[2] ?? (m[3] != null ? '700' : '27.5');
      wheels.add(_wheel(size.replaceAll(',', '.')));
      return ' ';
    });
    text = text.replaceAllMapped(_speedPhrase, (m) {
      speeds.add(m[1]!);
      return ' ';
    });
    for (final phrase in _typePhrases.entries) {
      text = text.replaceAll(phrase.key, ' ${phrase.value} ');
    }

    final types = <({String word, Set<BikeType> types})>[];
    final sizes = <String>[];
    final words = <String>[];
    final skipped = <String>[];
    var hasWheel = false;
    for (final raw in text.split(RegExp(r'\s+'))) {
      final word = raw.replaceAll(_wrapping, '');
      if (word.isEmpty) continue;
      if (_looseSizes.contains(word)) {
        sizes.add(word);
      } else if (_typeWords[word] case final found?) {
        types.add((word: word, types: found));
      } else if (_wheelWords.contains(word)) {
        // «aro», antes de escribir el número: las que tienen el aro anotado.
        hasWheel = true;
      } else if (_filler.contains(word)) {
        skipped.add(word);
      } else {
        words.add(_colorStem(word));
      }
    }
    final understood = wheels.isNotEmpty ||
        speeds.isNotEmpty ||
        types.isNotEmpty ||
        sizes.isNotEmpty ||
        words.isNotEmpty ||
        hasWheel;
    return BikeSearch._(
      wheels: wheels,
      speeds: speeds,
      types: types,
      sizes: sizes,
      hasWheel: hasWheel,
      words: (understood ? words : skipped).join(' '),
    );
  }

  const BikeSearch._({
    required List<String> wheels,
    required List<String> speeds,
    required List<({String word, Set<BikeType> types})> types,
    required List<String> sizes,
    required bool hasWheel,
    required String words,
  })  : _wheels = wheels,
        _speeds = speeds,
        _types = types,
        _sizes = sizes,
        _hasWheel = hasWheel,
        _words = words;

  final List<String> _wheels;
  final List<String> _speeds;
  final List<({String word, Set<BikeType> types})> _types;

  /// Un número suelto que es una medida de aro: «trek 29». Vale el aro, o la
  /// marca y el modelo si lo dicen («Stone Mountain 29sx»).
  final List<String> _sizes;
  final bool _hasWheel;
  final String _words;

  bool get isEmpty =>
      _wheels.isEmpty &&
      _speeds.isEmpty &&
      _types.isEmpty &&
      _sizes.isEmpty &&
      !_hasWheel &&
      _words.isEmpty;

  /// Nulo si algo de lo escrito no calza con esta bici.
  BikeSearchHit? match(BikeSearchRow row) {
    if (isEmpty) return null;
    var score = 0;
    var wheelMatched = _wheels.isNotEmpty || _hasWheel;
    var typeMatched = false;
    final evidence = <String>{};

    bool wheelFits(String size) =>
        row.wheels.any((wheel) => wheel.startsWith(size));

    if (_hasWheel) {
      if (row.wheels.isEmpty) return null;
      score += 10;
    }
    for (final size in _wheels) {
      if (!wheelFits(size)) return null;
      score += 110;
    }
    for (final size in _sizes) {
      if (wheelFits(_wheel(size))) {
        score += 100;
        wheelMatched = true;
      } else if (row._name.match(size, typos: false) case final named?) {
        score += named.score;
      } else {
        return null;
      }
    }
    for (final term in _types) {
      if (term.types.contains(row.bike.bikeType)) {
        score += 100;
        typeMatched = true;
      } else if (row._text.match(term.word, typos: false) case final said?) {
        // La ficha dice otra cosa, pero la bici se llama «Rutera».
        score += said.score ~/ 2;
        evidence.addAll(said.evidence);
      } else {
        return null;
      }
    }
    for (final count in _speeds) {
      if (row._speeds.contains(count)) {
        score += 90;
        evidence.add(row._speedLabel!);
      } else if (row._text.match('$count velocidades', typos: false)
          case final said?) {
        score += said.score ~/ 2;
        evidence.addAll(said.evidence);
      } else {
        return null;
      }
    }
    if (_words.isNotEmpty) {
      final said = row._text.match(_words);
      if (said == null) return null;
      score += said.score;
      evidence.addAll(said.evidence);
    }
    return BikeSearchHit(
      score,
      List.unmodifiable(evidence),
      wheel: wheelMatched,
      type: typeMatched,
      color: _words.split(' ').any(row._colorWords.contains),
    );
  }

  static final _quotes = RegExp("''|[”“″]");

  // «aro 20», «rodado 29», «20"», «20 pulgadas», «29er», «700c», «650b».
  static final _wheelPhrase = RegExp(
    r'(?<![\w-])(?:aros?|rodados?)\s*(\d+(?:[.,]\d+)?)(?:\s*(?:"|pulgadas?\b|pulg\b)|er\b|c\b|(?!\w))'
    r'|(?<![\w-])(\d{2}(?:[.,]\d+)?)(?:\s*(?:"|pulgadas?\b|pulg\b)|er\b)'
    r'|(?<![\w-])(700c)\b'
    r'|(?<![\w-])(650b)\b',
  );
  static final _speedPhrase =
      RegExp(r'(?<![\w-])(\d{1,2})\s*(?:v|vel|velocidad(?:es)?)\b');
  static final _wrapping =
      RegExp(r'^[^\p{L}\p{N}+]+|[^\p{L}\p{N}]+$', unicode: true);

  static const _wheelWords = {'aro', 'aros', 'rodado', 'rodados'};
  static const _looseSizes = {
    '12', '14', '16', '18', '20', '24', '26', '27.5', '27,5', '28', '29', //
    '700',
  };

  static final _typePhrases = {
    RegExp(r'\b(?:doble|full)\s+susp(?:ension)?\b'): 'doblesuspension',
    RegExp(r'\bpinon\s+fijo\b'): 'fixie',
    RegExp(r'\bmountain\s*bikes?\b'): 'mtb',
    RegExp(r'\be-bikes?\b'): 'ebike',
  };

  static const _mountain = {BikeType.mountain, BikeType.mountainHardtail};
  static const _typeWords = <String, Set<BikeType>>{
    'ruta': {BikeType.road},
    'rutera': {BikeType.road},
    'ruteras': {BikeType.road},
    'road': {BikeType.road},
    'mtb': _mountain,
    'montana': _mountain,
    'montanera': _mountain,
    'mountain': _mountain,
    'hardtail': {BikeType.mountainHardtail},
    'rigida': {BikeType.mountainHardtail},
    'doblesuspension': {BikeType.mountain},
    'doble': {BikeType.mountain},
    'full': {BikeType.mountain},
    'plegable': {BikeType.folding},
    'plegables': {BikeType.folding},
    'folding': {BikeType.folding},
    'urbana': {BikeType.paseo},
    'urbanas': {BikeType.paseo},
    'paseo': {BikeType.paseo},
    'cruiser': {BikeType.cruiser},
    'playera': {BikeType.cruiser},
    'electrica': {BikeType.electric},
    'electricas': {BikeType.electric},
    'ebike': {BikeType.electric},
    'infantil': {BikeType.child},
    'nino': {BikeType.child},
    'nina': {BikeType.child},
    'ninos': {BikeType.child},
    'fixie': {BikeType.fixie},
    'fixies': {BikeType.fixie},
    'gravel': {BikeType.gravel},
    'bmx': {BikeType.bmx},
    'hibrida': {BikeType.hybrid},
    'hibridas': {BikeType.hybrid},
  };

  /// «la bici negra de Manuel»: lo que no dice nada de la bici.
  static const _filler = {
    'bici', 'bicis', 'bicicleta', 'bicicletas', 'de', 'del', 'la', 'el', //
    'las', 'los', 'con', 'y', 'en', 'un', 'una', 'color', 'marca', 'modelo',
  };
}

/// Una bici que calzó, y por qué.
class BikeSearchHit {
  const BikeSearchHit(
    this.score,
    this.evidence, {
    this.wheel = false,
    this.type = false,
    this.color = false,
  });

  final int score;

  /// El dato que calzó, cuando no se ve en la fila: «Serie WTU123», «Freno de
  /// disco hidráulico», «PG-00412 · centrado».
  final List<String> evidence;

  /// Lo que calzó y sí se ve, para destacarlo.
  final bool wheel;
  final bool type;
  final bool color;
}

/// Lo que sirve para buscar una bici desde su ficha técnica. Lo que se vio en
/// la foto completa, sin tapar lo que el taller anotó.
Map<String, dynamic> bikeSearchFacts(Object? values, Object? photo) {
  final facts = <String, dynamic>{};
  if (photo is Map) {
    for (final entry in photo.entries) {
      facts[switch ('${entry.key}') { 'brakes' => 'brakeType', final k => k }] =
          entry.value;
    }
  }
  if (values is Map) {
    for (final entry in values.entries) {
      if (entry.value != null && '${entry.value}'.trim().isNotEmpty) {
        facts['${entry.key}'] = entry.value;
      }
    }
  }
  return facts;
}

/// Una bici preparada para buscarla: se arma una vez y sirve para cada tecla.
class BikeSearchRow {
  BikeSearchRow({
    required this.bike,
    this.owner,
    this.jobs = const [],
    this.facts = const {},
  });

  final Bike bike;
  final Customer? owner;

  /// Del más nuevo al más viejo. El primero es el que muestra la fila.
  final List<MechanicJob> jobs;

  /// `technical_profile.values` de su ficha, con lo que se vio en su foto.
  final Map<String, dynamic> facts;

  late final Set<String> wheels = bikeWheelSizes(bike.wheelSize);

  late final Set<String> _colorWords = _colorStem(foldSearchText(bike.color))
      .split(RegExp(r'[^a-z]+'))
      .where((word) => word.length > 2)
      .toSet();

  late final BikeFinderDocument _name = BikeFinderDocument([
    BikeFinderSearchField(bike.brand, weight: 108),
    BikeFinderSearchField(bike.model, weight: 108),
  ]);

  late final Set<String> _speeds = {
    if (_fact('drivetrainSpeeds') case final total?) total,
    if (_fact('drivetrainConfig')?.split('x') case [_, final rear]) rear,
  };

  late final String? _speedLabel = () {
    final total = _fact('drivetrainSpeeds');
    final config = _fact('drivetrainConfig');
    if (total == null && config == null) return null;
    if (total == '1' || config == 'singlespeed') return 'Una velocidad';
    return [
      if (total != null) '$total velocidades',
      if (config != null) config,
    ].join(' · ');
  }();

  String? _fact(String key) {
    final value = facts[key]?.toString().trim() ?? '';
    return value.isEmpty || value == 'unknown' || value == 'other'
        ? null
        : value;
  }

  late final BikeFinderDocument _text = BikeFinderDocument(_fields());

  Iterable<BikeFinderSearchField> _fields() sync* {
    BikeFinderSearchField hidden(String? value, String label, int weight) =>
        BikeFinderSearchField(value,
            weight: weight, evidence: '$label ${value?.trim()}');

    yield hidden(bike.serialNumber, 'Serie', 135);
    yield hidden(bike.qrCode, 'QR', 135);
    yield BikeFinderSearchField(bike.displayName, weight: 125);
    yield BikeFinderSearchField(bike.brand, weight: 108);
    yield BikeFinderSearchField(bike.model, weight: 108);
    yield BikeFinderSearchField(owner?.name, weight: 120);
    yield BikeFinderSearchField(owner?.phone, weight: 128);
    yield hidden(owner?.rut, 'RUT', 128);
    yield hidden(owner?.email, 'Correo', 112);
    yield hidden(bike.year?.toString(), 'Año', 92);
    yield BikeFinderSearchField(_colorStem(foldSearchText(bike.color)),
        weight: 78);
    yield BikeFinderSearchField(bike.bikeType?.displayName, weight: 72);
    if (bike.frameSize?.trim() case final size? when size.isNotEmpty) {
      yield BikeFinderSearchField('Talla $size',
          weight: 70, evidence: 'Talla $size');
    }
    for (final fact in _factLabels()) {
      yield BikeFinderSearchField(fact, weight: 74, evidence: fact);
    }
    if (bike.notes?.trim() case final notes? when notes.isNotEmpty) {
      yield BikeFinderSearchField(notes,
          weight: 55, wordsOnly: true, evidence: 'Nota: $notes');
    }
    for (final (index, job) in jobs.indexed) {
      final number = job.jobNumber?.trim() ?? '';
      final request = job.clientRequest?.trim() ?? '';
      yield BikeFinderSearchField(number,
          weight: 120 - (index > 0 ? 20 : 0),
          evidence: index == 0
              ? null
              : [number, if (request.isNotEmpty) request].join(' · '));
      yield BikeFinderSearchField(request,
          weight: 50 - (index > 0 ? 12 : 0),
          wordsOnly: true,
          evidence: index == 0
              ? null
              : [if (number.isNotEmpty) number, request].join(' · '));
      yield BikeFinderSearchField(
          [job.diagnosis, job.workPerformed, job.notes]
              .whereType<String>()
              .join(' '),
          weight: 34,
          wordsOnly: true,
          evidence: number.isEmpty ? 'En un trabajo' : 'En el $number');
    }
  }

  Iterable<String> _factLabels() sync* {
    final brake = _fact('brakeType');
    final rim = _fact('rimBrakeFamily');
    if (rim != null && kRimBrakeFamilyOptions[rim] != null) {
      yield 'Freno ${kRimBrakeFamilyOptions[rim]} (llanta)';
    } else if (brake != null) {
      yield switch (brake) {
        'hydraulic_disc' => 'Freno de disco hidráulico',
        'mechanical_disc' => 'Freno de disco mecánico',
        'rim' => 'Freno de llanta',
        _ => 'Freno ${kBikeProfileBrakeTypeOptions[brake] ?? brake}',
      };
    }
    if (_speedLabel case final speeds?) yield speeds;
    switch (_fact('suspensionLayout')) {
      case 'front_suspension':
        yield 'Suspensión delantera';
      case 'full_suspension':
        yield 'Doble suspensión';
      case 'rigid':
        yield 'Sin suspensión';
    }
    if (_fact('valveType') case final valve?) {
      yield 'Válvula ${valve[0].toUpperCase()}${valve.substring(1)}';
    }
    switch (_fact('freehubType')) {
      case 'shimano_hg':
        yield 'Núcleo Shimano HG';
      case 'microspline':
        yield 'Núcleo Micro Spline';
      case 'sram_xd':
        yield 'Núcleo SRAM XD';
      case 'threaded_freewheel':
        yield 'Piñón a rosca';
    }
    if (_fact('frameMaterial') ?? _fact('material') case final material?) {
      yield 'Cuadro de ${material.toLowerCase()}';
    }
    if (_fact('groupset') case final groupset?) yield 'Grupo $groupset';
    if (_fact('years') case final years? when bike.year == null) {
      yield 'Año $years, por la foto';
    }
  }
}

/// Los aros de una bici desde lo que se escribió: `27.5" - 26"` son dos. En el
/// taller 28 y 700 son el mismo aro, y 650b es 27.5.
Set<String> bikeWheelSizes(String? raw) => {
      for (final m in RegExp(r'\d+(?:\.\d+)?')
          .allMatches(foldSearchText(raw).replaceAll(',', '.')))
        _wheel(m[0]!),
    };

String _wheel(String size) => switch (size.replaceAll(',', '.')) {
      '28' => '700',
      '650' => '27.5',
      final other => other,
    };

/// «negra», «negras» y «negros» son «negro».
String _colorStem(String text) => text.replaceAllMapped(
      RegExp(r'\b(negr|blanc|roj|amarill|morad|dorad|platead|rosad|celest)'
          r'(?:as?|os?|es?)\b'),
      (m) => m[1] == 'celest' ? 'celeste' : '${m[1]}o',
    );
