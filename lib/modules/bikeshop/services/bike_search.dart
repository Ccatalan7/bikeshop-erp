import '../../../shared/utils/bike_finder_search.dart';
import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../../crm/models/crm_models.dart';
import '../config/brake_canonical_data.dart';
import '../models/bikeshop_models.dart';
import 'bike_type_review.dart';

/// Lo que se escribió en un buscador de bicis, entendido como se habla en el
/// taller: «aro 20», «hardtail negra 29», «plegable de Manuel», «disco
/// hidráulico», «21 velocidades», «PG-752».
///
/// Todo lo escrito tiene que calzar. Las medidas y el tipo se comparan con su
/// dato, no con un texto: «aro 20» no es el año 2020, ni el modelo 820, ni un
/// teléfono. Lo demás son palabras sueltas entre la bici, su dueño, su ficha y
/// sus trabajos.
///
/// Se lee una vez por búsqueda y se prueba en cada fila. Un error de tipeo se
/// tolera sólo si nada calza tal como se escribió: ver [among].
class BikeSearch {
  factory BikeSearch(String input) {
    var text = _joinBrakes(foldSearchText(input).replaceAll(_quotes, '"'));
    final wheels = <String>[];
    final speeds = <String>[];
    final frames = <String>[];
    final brakes = <String>[];
    text = text.replaceAllMapped(_wheelPhrase, (m) {
      final size = m[1] ?? m[2] ?? (m[3] != null ? '700' : '27.5');
      wheels.add(bikeWheelSize(size));
      return ' ';
    });
    text = text.replaceAllMapped(_speedPhrase, (m) {
      speeds.add(m[1]!);
      return ' ';
    });
    text = text.replaceAllMapped(_oneSpeed, (m) {
      speeds.add('1');
      return ' ';
    });
    text = text.replaceAllMapped(_framePhrase, (m) {
      frames.add(m[1]!);
      return ' ';
    });
    for (final phrase in _phrases.entries) {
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
      } else if (bikeTypeWords[word] case final found?) {
        types.add((word: word, types: found));
      } else if (_wheelWords.contains(word)) {
        // «aro», antes de escribir el número: las que tienen el aro anotado.
        hasWheel = true;
      } else if (word == 'vbrake' || word == 'ubrake') {
        brakes.add(word);
      } else if (_filler.contains(word)) {
        skipped.add(word);
      } else {
        words.add(_stem(word));
      }
    }
    final understood = wheels.isNotEmpty ||
        speeds.isNotEmpty ||
        frames.isNotEmpty ||
        types.isNotEmpty ||
        sizes.isNotEmpty ||
        words.isNotEmpty ||
        brakes.isNotEmpty ||
        hasWheel;
    return BikeSearch._(
      wheels: wheels,
      speeds: speeds,
      frames: frames,
      types: types,
      sizes: sizes,
      hasWheel: hasWheel,
      words: (understood ? words : skipped).join(' '),
      brakes: brakes,
      typos: true,
    );
  }

  /// La búsqueda para estas filas: exacta si algo calza tal como se escribió,
  /// y con tolerancia sólo si no. «ruta» no trae a la clienta Rita, y «dhaon»
  /// igual encuentra la Dahon.
  BikeSearch among(Iterable<BikeSearchRow> rows) {
    if (!_typos || _words.isEmpty) return this;
    final exact = BikeSearch._(
      wheels: _wheels,
      speeds: _speeds,
      frames: _frames,
      types: _types,
      sizes: _sizes,
      hasWheel: _hasWheel,
      words: _words,
      brakes: _brakes,
      typos: false,
    );
    return rows.any((row) => exact.match(row) != null) ? exact : this;
  }

  const BikeSearch._({
    required List<String> wheels,
    required List<String> speeds,
    required List<String> frames,
    required List<({String word, Set<BikeType> types})> types,
    required List<String> sizes,
    required bool hasWheel,
    required String words,
    required List<String> brakes,
    required bool typos,
  })  : _wheels = wheels,
        _speeds = speeds,
        _frames = frames,
        _types = types,
        _sizes = sizes,
        _hasWheel = hasWheel,
        _words = words,
        _brakes = brakes,
        _typos = typos;

  final List<String> _wheels;
  final List<String> _speeds;
  final List<String> _frames;
  final List<({String word, Set<BikeType> types})> _types;

  /// Un número suelto que es una medida de aro: «trek 29». Vale el aro, o la
  /// marca y el modelo si lo dicen («Stone Mountain 29sx»).
  final List<String> _sizes;
  final bool _hasWheel;
  final String _words;

  /// «vbrake» y «ubrake» se escriben casi igual y son otro freno: aquí un
  /// error de tipeo no se perdona.
  final List<String> _brakes;
  final bool _typos;

  bool get isEmpty =>
      _wheels.isEmpty &&
      _speeds.isEmpty &&
      _frames.isEmpty &&
      _types.isEmpty &&
      _sizes.isEmpty &&
      !_hasWheel &&
      _brakes.isEmpty &&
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
      if (wheelFits(bikeWheelSize(size))) {
        score += 100;
        wheelMatched = true;
      } else if (row._nameSays(size)) {
        score += 100;
      } else {
        return null;
      }
    }
    for (final term in _types) {
      if (term.types.contains(row.bike.bikeType)) {
        score += 100;
        typeMatched = true;
      } else if (row._said.match(term.word, typos: false) case final said?) {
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
      } else if (row._saying(RegExp('(?<![\\d.])$count\\s*'
              r'(?:v|vel|velocidad(?:es)?|speeds?)\b'))
          case final field?) {
        score += 40;
        if (field.evidence case final text?) evidence.add(text);
      } else if (row._cogsOf(count) case final part?) {
        score += 30;
        evidence.add(part);
      } else {
        return null;
      }
    }
    for (final frame in _frames) {
      if (!row._frames.contains(frame)) return null;
      score += 90;
      evidence.add('Talla ${row.bike.frameSize!.trim()}');
    }
    for (final brake in _brakes) {
      final said = row._text.match(brake, typos: false) ??
          row._worked.match(brake, typos: false);
      if (said == null) return null;
      score += said.score;
      evidence.addAll(said.evidence);
    }
    if (_words.isNotEmpty) {
      // Un error de tipeo se perdona en la bici o el dueño, no en el nombre de
      // un repuesto.
      final said = row._text.match(_words, typos: _typos) ??
          row._worked.match(_words, typos: false);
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
  static final _oneSpeed =
      RegExp(r'\b(?:una\s+velocidad|single\s*speed|monomarcha)\b');
  static final _framePhrase =
      RegExp(r'\btalla\s+([a-z]{1,3}|\d{2}(?:[.,]\d)?)(?!\w)');
  static final _wrapping =
      RegExp(r'^[^\p{L}\p{N}+]+|[^\p{L}\p{N}]+$', unicode: true);

  static const _wheelWords = {'aro', 'aros', 'rodado', 'rodados'};
  static const _looseSizes = {
    '12', '14', '16', '18', '20', '24', '26', '27.5', '27,5', '28', '29', //
    '700',
  };

  static final _phrases = {
    RegExp(r'\b(?:doble|full)\s+susp(?:ension)?\b'): 'doblesuspension',
    RegExp(r'\bpinon\s+fijo\b'): 'fixie',
    RegExp(r'\bmountain\s*bikes?\b'): 'mtb',
    RegExp(r'\be-bikes?\b'): 'ebike',
    RegExp(r'\bsin\s+marca\b'): 'generica',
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

/// Lo que se sabe de una bici además de su fila, sólo para encontrarla: su
/// ficha técnica y lo que el taller le puso en cada trabajo, por su id.
class BikeSearchFacts {
  const BikeSearchFacts({this.sheet = const {}, this.parts = const {}});

  static const none = BikeSearchFacts();

  final Map<String, dynamic> sheet;
  final Map<String, List<String>> parts;
}

/// Une las fichas con `bike_job_parts_v1`: {bici: {trabajo: [nombres]}}.
Map<String, BikeSearchFacts> joinBikeSearchFacts(
    Map<String, Map<String, dynamic>> sheets, Object? jobParts) {
  final parts = <String, Map<String, List<String>>>{
    if (jobParts is Map)
      for (final bike in jobParts.entries)
        if (bike.value case final Map jobs)
          '${bike.key}': {
            for (final job in jobs.entries)
              if (job.value case final List names)
                '${job.key}': [for (final name in names) '$name'],
          },
  };
  return {
    for (final id in {...sheets.keys, ...parts.keys})
      id: BikeSearchFacts(
          sheet: sheets[id] ?? const {}, parts: parts[id] ?? const {}),
  };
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
    this.parts = const {},
  });

  final Bike bike;
  final Customer? owner;

  /// Del más nuevo al más viejo. El primero es el que muestra la fila.
  final List<MechanicJob> jobs;

  /// `technical_profile.values` de su ficha, con lo que se vio en su foto.
  final Map<String, dynamic> facts;

  /// Los repuestos y servicios de cada trabajo, por su id.
  final Map<String, List<String>> parts;

  /// El aro anotado o, si falta, el que dice el nombre: «Honor 29».
  late final Set<String> wheels = () {
    final noted = bikeWheelSizes(bike.wheelSize);
    if (noted.isNotEmpty) return noted;
    return {
      for (final size in const [
        '12',
        '14',
        '16',
        '20',
        '24',
        '26',
        '27.5',
        '29'
      ])
        if (_nameSays(size)) size,
    };
  }();

  late final String _foldedName =
      foldSearchText('${bike.brand ?? ''} ${bike.model ?? ''}')
          .replaceAll(',', '.');

  /// «Stone Mountain 29sx» dice 29; «Trek 3700» no dice 700.
  bool _nameSays(String size) =>
      RegExp('(?<![\\w.])${RegExp.escape(size)}(?![\\d.])')
          .hasMatch(_foldedName);

  late final Set<String> _frames = foldSearchText(bike.frameSize)
      .split(RegExp(r'[^a-z0-9.,]+'))
      .where((part) => part.isNotEmpty)
      .toSet();

  late final Set<String> _colorWords = _colorStem(foldSearchText(bike.color))
      .split(RegExp(r'[^a-z]+'))
      .where((word) => word.length > 2)
      .toSet();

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

  /// Lo que se escribió de ella, sin su ficha técnica: un «caliper de ruta» no
  /// la hace de ruta.
  late final List<BikeFinderSearchField> _written = _writtenFields().toList();
  late final BikeFinderDocument _said = BikeFinderDocument(_written);
  late final BikeFinderDocument _text =
      BikeFinderDocument([..._written, ..._factFields()]);

  /// Con lo que el taller ya le puso. Sólo se mira cuando lo demás no calza:
  /// un «Asiento Paseo» o un «Pedal Negro» no describen la bici.
  late final BikeFinderDocument _worked =
      BikeFinderDocument.extend(_text, _partFields());

  late final List<({String text, String evidence})> _installed = [
    for (final job in jobs)
      if (job.status != JobStatus.cancelado &&
          job.customStatus?.code.trim().toUpperCase() != 'CANCELADO')
        for (final part in parts[job.id] ?? const <String>[])
          (
            text: _joinBrakes(foldSearchText(part)),
            evidence: [job.jobNumber?.trim(), part]
                .where((text) => text != null && text.isNotEmpty)
                .join(' · ')
          ),
  ];

  Iterable<BikeFinderSearchField> _partFields() sync* {
    for (final part in _installed) {
      yield BikeFinderSearchField(part.text.replaceAll(_partLooks, ' '),
          weight: 24, wordsOnly: true, evidence: part.evidence);
    }
  }

  /// «PIÑON FW-71 FOR 7 SPEED» dice las velocidades de la bici; una cadena de
  /// 6 a 8, no.
  String? _cogsOf(String count) {
    final said = RegExp('(?<![\\d.])$count[\\s-]*'
        r'(?:v|vel|veloc|velocidad(?:es)?|speeds?|s)\b');
    for (final part in _installed) {
      if (_cogs.hasMatch(part.text) && said.hasMatch(part.text)) {
        return part.evidence;
      }
    }
    return null;
  }

  static final _cogs = RegExp(r'\b(?:pinon|cassette|rueda libre)\b');

  /// Lo que en un repuesto habla del repuesto: su color y su material.
  static final _partLooks = RegExp(
      r'\b(?:negr|blanc|roj|amarill|morad|dorad|platead|rosad|celest|gris|'
      r'azul|verd|naranj|plom|black|white|red|blue|silver|grey|gray|green|'
      r'alumini|acero|carbon|titani|alloy|steel)[a-z]*\b');

  BikeFinderSearchField? _saying(RegExp phrase) {
    for (final field in _written) {
      if (phrase.hasMatch(foldSearchText(field.value))) return field;
    }
    return null;
  }

  Iterable<BikeFinderSearchField> _factFields() sync* {
    for (final fact in _factLabels()) {
      yield BikeFinderSearchField(_joinBrakes(foldSearchText(fact)),
          weight: 74, evidence: fact);
    }
  }

  Iterable<BikeFinderSearchField> _writtenFields() sync* {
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
    if (bike.notes?.trim() case final notes? when notes.isNotEmpty) {
      yield BikeFinderSearchField(_joinBrakes(foldSearchText(notes)),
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
      yield BikeFinderSearchField(_joinBrakes(foldSearchText(request)),
          weight: 50 - (index > 0 ? 12 : 0),
          wordsOnly: true,
          evidence: index == 0
              ? null
              : [if (number.isNotEmpty) number, request].join(' · '));
      yield BikeFinderSearchField(
          _joinBrakes(foldSearchText([
            job.diagnosis,
            job.workPerformed,
            job.notes
          ].whereType<String>().join(' '))),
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

/// «V-Brake», «v brake» y «vbrake» son lo mismo, y no son un U-Brake.
String _joinBrakes(String folded) => folded.replaceAllMapped(
    RegExp(r'\b([uv])[\s-]*brakes?\b'), (m) => '${m[1]}brake');

/// «frenos» busca «freno», y «negras» busca «negro».
String _stem(String word) {
  final color = _colorStem(word);
  if (color != word || word.length < 5) return color;
  return word.endsWith('s') && !word.endsWith('ss')
      ? word.substring(0, word.length - 1)
      : word;
}

/// «negra», «negras» y «negros» son «negro».
String _colorStem(String text) => text.replaceAllMapped(
      RegExp(r'\b(negr|blanc|roj|amarill|morad|dorad|platead|rosad|celest)'
          r'(?:as?|os?|es?)\b'),
      (m) => m[1] == 'celest' ? 'celeste' : '${m[1]}o',
    );
