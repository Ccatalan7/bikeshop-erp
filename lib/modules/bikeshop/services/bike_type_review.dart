import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../models/bikeshop_models.dart';

/// Lo que la propia ficha dice del tipo: su nombre y su aro.
///
/// **Causa (dueño, 2026-12-21):** el tipo venía puesto en «MTB hardtail» y casi
/// nadie lo cambiaba. Lo tenían 528 de 590: ruteras, fixies, bicis de niño aro
/// 20, ruedas sueltas y sillas de ruedas, todas con silueta de MTB grande. Se
/// corrigieron 71 leyendo cada ficha y sus trabajos, y desde entonces una ficha
/// que se contradice se detecta sola, también la que se ingresa mañana.
class BikeTypeHint {
  const BikeTypeHint(this.type, this.reason);

  final BikeType type;
  final String reason;
}

/// Lo que no es una bici pero se recibe como una: una rueda para enrayar.
enum BikeObject {
  wheel('Rueda'),
  wheelchair('Silla de ruedas'),
  scooter('Scooter');

  const BikeObject(this.label);

  final String label;
}

BikeObject? bikeObjectOf(Bike bike) => _objectIn(_nameOf(bike));

/// Cómo se lee el tipo: «Rueda», no «Otra», cuando el nombre lo dice.
String? bikeTypeLabel(Bike bike) => bike.bikeType == BikeType.other
    ? bikeObjectOf(bike)?.label ?? BikeType.other.displayName
    : bike.bikeType?.displayName;

/// El tipo que se deduce de lo escrito, o nulo si no lo dice. Un aro 26 o 29
/// no distingue una MTB de una de paseo: ahí elige la persona.
BikeTypeHint? bikeTypeHint({String? brand, String? model, String? wheelSize}) {
  final name = '${brand ?? ''} ${model ?? ''}';
  if (_objectIn(name) != null) {
    return const BikeTypeHint(BikeType.other, 'No es una bicicleta');
  }
  final said = _saidBy(name);
  if (said.isNotEmpty) {
    final type =
        said.containsKey(BikeType.child) ? BikeType.child : said.keys.first;
    return BikeTypeHint(type, 'Dice «${said[type]}»');
  }
  if (_smallWheel(wheelSize) case final wheel?) {
    return BikeTypeHint(BikeType.child, 'Aro $wheel');
  }
  return null;
}

/// Una ficha cuyo tipo no calza con lo que ella misma dice.
class BikeTypeDoubt {
  const BikeTypeDoubt(this.reason, {this.suggested});

  final String reason;

  /// El tipo que propone lo escrito. Nulo si no alcanza para proponer uno.
  final BikeType? suggested;
}

/// Nulo si el tipo calza. Lo que una persona confirmó se descarta aparte, con
/// el perfil técnico: aquí sólo se compara la ficha consigo misma.
BikeTypeDoubt? bikeTypeDoubt(Bike bike) {
  if (!bike.isActive || bike.id == null) return null;
  final hint = bikeTypeHint(
      brand: bike.brand, model: bike.model, wheelSize: bike.wheelSize);
  final type = bike.bikeType;
  if (type == null) {
    return BikeTypeDoubt(hint?.reason ?? 'Sin tipo', suggested: hint?.type);
  }
  if (_objectIn(_nameOf(bike)) != null) {
    return type == BikeType.other
        ? null
        : BikeTypeDoubt(hint!.reason, suggested: BikeType.other);
  }
  final said = _saidBy(_nameOf(bike));
  if (said.isNotEmpty) {
    return said.containsKey(type)
        ? null
        : BikeTypeDoubt(hint!.reason, suggested: hint.type);
  }
  // Una BMX, una plegable o una eléctrica también llevan aro 20.
  if (_adultGeared.contains(type) || type == BikeType.other) {
    if (_smallWheel(bike.wheelSize) case final wheel?) {
      return BikeTypeDoubt('Aro $wheel', suggested: BikeType.child);
    }
  }
  if (_mountain.contains(type) &&
      bikeWheelSizes(bike.wheelSize).every((size) => size == '700') &&
      bikeWheelSizes(bike.wheelSize).isNotEmpty) {
    return const BikeTypeDoubt('Aro 700', suggested: BikeType.hybrid);
  }
  return null;
}

/// El tipo vive en bikes. La ficha técnica sólo registra su procedencia.
/// Mantener también perfiles antiguos, que guardaban valores sin envolver.
///
/// Con otro tipo se va lo que la ficha había supuesto desde el anterior.
BikeProfile confirmTypeProfile(Bike bike, BikeProfile? profile,
    {BikeType? chosen}) {
  final kept =
      profile ?? BikeProfile(tenantId: bike.tenantId, bikeId: bike.id!);
  final base = chosen == null || chosen == bike.bikeType
      ? kept
      : forgetTypeGuesses(kept);
  return base.copyWith(technicalProfile: {
    ...base.technicalProfile,
    'values': base.technicalValues,
    'sources': {...base.technicalSources, 'bikeType': 'mechanic'},
    'confirmed': {...base.technicalConfirmed, 'bikeType': true},
  });
}

/// Lo que la ficha copió del tipo («hardtail», entonces «suspensión
/// delantera») y nadie confirmó. Al corregir el tipo deja de ser cierto: el
/// 2026-12-21 había 62 fichas de ruta, paseo o BMX con la suspensión de una
/// hardtail.
BikeProfile forgetTypeGuesses(BikeProfile profile) {
  final sources = profile.technicalSources;
  final confirmed = profile.technicalConfirmed;
  final guessed = {
    for (final key in sources.keys)
      if (sources[key] == 'bike_type' && confirmed[key] != true) key,
  };
  if (guessed.isEmpty) return profile;
  Map<String, dynamic> without(Map<String, dynamic> from) =>
      {...from}..removeWhere((key, _) => guessed.contains(key));
  return profile.copyWith(technicalProfile: {
    ...profile.technicalProfile,
    'values': without(profile.technicalValues),
    'sources': without(sources),
    'confirmed': without(confirmed),
  });
}

/// Los aros de una bici desde lo que se escribió: `27.5" - 26"` son dos. En el
/// taller 28 y 700 son el mismo aro, y 650b es 27.5.
Set<String> bikeWheelSizes(String? raw) => {
      for (final m in RegExp(r'\d+(?:\.\d+)?')
          .allMatches(foldSearchText(raw).replaceAll(',', '.')))
        bikeWheelSize(m[0]!),
    };

String bikeWheelSize(String size) => switch (size.replaceAll(',', '.')) {
      '28' => '700',
      '650' => '27.5',
      final other => other,
    };

/// Las palabras con que el taller nombra cada tipo. Las usa el buscador y, las
/// que no se confunden con un nombre propio, la revisión del tipo.
const bikeTypeWords = <String, Set<BikeType>>{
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

const _mountain = {BikeType.mountain, BikeType.mountainHardtail};
const _adultGeared = {
  ..._mountain, BikeType.road, BikeType.gravel, //
  BikeType.hybrid
};

/// «Mountain Gear» es una marca de eléctricas y «Doble Parrilla» una
/// parrilla: en un nombre, esas palabras no dicen el tipo.
const _notInNames = {'mountain', 'montana', 'mtb', 'rigida', 'doble', 'full'};

String _nameOf(Bike bike) => '${bike.brand ?? ''} ${bike.model ?? ''}';

List<String> _wordsOf(String text) => [
      for (final m in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text))
        m[0]!,
    ];

/// Cada tipo que el nombre dice, con la palabra como se escribió.
Map<BikeType, String> _saidBy(String name) => {
      for (final word in _wordsOf(name))
        if (!_notInNames.contains(foldSearchText(word)))
          for (final type
              in bikeTypeWords[foldSearchText(word)] ?? const <BikeType>{})
            type: word,
    };

BikeObject? _objectIn(String name) {
  final words = {for (final word in _wordsOf(name)) foldSearchText(word)};
  if (words.contains('scooter') || words.contains('monopatin')) {
    return BikeObject.scooter;
  }
  if (!words.contains('rueda') && !words.contains('ruedas')) return null;
  return words.contains('silla') ? BikeObject.wheelchair : BikeObject.wheel;
}

/// El aro, si es de los que llevan las bicis de niño: del 12 al 24.
double? smallBikeWheel(String? raw) {
  final sizes = bikeWheelSizes(raw).map(double.parse).toList();
  if (sizes.isEmpty || sizes.any((size) => size > 24 || size < 10)) return null;
  return sizes.reduce((a, b) => a > b ? a : b);
}

String? _smallWheel(String? raw) {
  final largest = smallBikeWheel(raw);
  if (largest == null) return null;
  return largest == largest.roundToDouble() ? '${largest.round()}' : '$largest';
}
