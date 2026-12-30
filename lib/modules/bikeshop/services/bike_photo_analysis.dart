import '../../../shared/models/bike_catalog_models.dart';
import '../models/bikeshop_models.dart';

/// Lo que se puede leer en las fotos de una bici. [code] es la clave que usan el
/// servidor (`bike_intake_read.ts`) y la ficha (`photoObservations`).
enum PhotoField {
  brand('Marca'),
  model('Modelo'),
  years('Año'),
  type('Tipo'),
  color('Color'),
  wheel('Aro'),
  brakes('Frenos'),
  brakeLevers('Manillas', 'brake_levers'),
  rearDerailleur('Cambio', 'rear_derailleur'),
  shifters('Mandos'),
  speeds('Velocidades'),
  fork('Horquilla'),
  forkTravel('Recorrido', 'fork_travel_mm'),
  groupset('Grupo'),
  crankset('Bielas'),
  chainrings('Platos'),
  cassette('Piñón'),
  tires('Neumáticos'),
  bottomBracket('Motor', 'bottom_bracket'),
  seatpost('Tija', 'seatpost_diameter_mm'),
  material('Cuadro');

  const PhotoField(this.label, [this._code]);
  final String label;
  final String? _code;
  String get code => _code ?? name;

  /// Tiene su caja en el formulario. Las demás son piezas: se confirman y se
  /// corrigen donde se ve lo leído.
  bool get hasBox => const {
        brand,
        model,
        years,
        type,
        color,
        wheel,
        brakes,
        speeds
      }.contains(this);

  bool get inMillimeters => this == forkTravel || this == seatpost;

  static PhotoField? byCode(Object? code) =>
      values.where((field) => field.code == code).firstOrNull;
}

class BikePhotoFact {
  const BikePhotoFact(this.field, this.value, this.high, this.evidence,
      {this.fromSheet = false});
  final PhotoField field;
  final String value;

  /// Se lee o se distingue sin duda. Si no, va «Por confirmar».
  final bool high;
  final String evidence;

  /// Lo dice la ficha del modelo, no la foto: con qué salió de fábrica.
  final bool fromSheet;

  bool get range => field == PhotoField.years && value.contains('-');
  String get display => photoValueLabel(field, value);
}

/// El recorrido de una horquilla, en milímetros. Cero si no lo dice.
double forkTravelOf(String value) =>
    double.tryParse(value.trim().replaceAll(',', '.')) ?? 0;

/// Un valor leído, como lo dice el taller.
String photoValueLabel(PhotoField field, String value) => switch (field) {
      PhotoField.type => BikeType.fromDbValue(value)?.displayName ?? value,
      PhotoField.brakes => switch (value) {
          'hydraulic_disc' => 'Disco hidráulico',
          'mechanical_disc' => 'Disco mecánico',
          'rim' => 'Llanta',
          _ => value
        },
      PhotoField.years => value.replaceAll('-', '–'),
      PhotoField.speeds when !value.contains('x') => '$value velocidades',
      PhotoField.forkTravel ||
      PhotoField.seatpost =>
        '${value.replaceAll('.', ',')}\u00a0mm',
      _ => value
    };

class BikePhotoReading {
  const BikePhotoReading(this.clear, this.values, {this.source, this.model});
  final bool clear;
  final List<BikePhotoFact> values;

  /// La ficha del modelo que se usó, si se encontró una.
  final String? source;

  /// El modelo del catálogo que la foto prueba que es ésta. Si quedó una duda de
  /// la versión o del año, ninguno.
  final BikeCatalogEntry? model;

  factory BikePhotoReading.parse(Map data) {
    if (data['clear'] == false) return const BikePhotoReading(false, []);
    final facts = data['facts'];
    if (data['clear'] != true || facts is! Map) throw const FormatException();
    final values = <BikePhotoFact>[];
    for (final field in PhotoField.values) {
      final fact = facts[field.code];
      if (fact is! Map || !const ['low', 'high'].contains(fact['confidence'])) {
        continue;
      }
      final raw = fact['value'];
      if (raw is! String ||
          raw.trim().isEmpty ||
          raw.length > 100 ||
          raw.contains(RegExp(r'[\x00-\x1F]'))) {
        continue;
      }
      final value = raw.trim();
      if (!_fits(field, value)) continue;
      values.add(BikePhotoFact(field, value, fact['confidence'] == 'high',
          fact['evidence']?.toString().trim() ?? '',
          fromSheet: fact['from'] == 'ficha'));
    }
    return BikePhotoReading(true, values,
        source: data['source'] as String?, model: _model(data['modelSheet']));
  }

  static BikeCatalogEntry? _model(Object? sheet) => switch (sheet) {
        {
          'exact': true,
          'id': final String id,
          'brand': final String brand,
          'name': final String name,
          'year': final int year,
        } =>
          BikeCatalogEntry(
              id: id,
              brand: brand,
              modelName: name,
              modelYear: year,
              dataSource: 'web'),
        _ => null
      };

  static bool _fits(PhotoField field, String value) {
    switch (field) {
      case PhotoField.years:
        if (!RegExp(r'^\d{4}(-\d{4})?$').hasMatch(value)) return false;
        final bounds = value.split('-').map(int.parse);
        return bounds.first >= 1950 &&
            bounds.last <= DateTime.now().year + 1 &&
            bounds.last >= bounds.first;
      case PhotoField.type:
        return BikeType.values.any((type) => type.dbValue == value);
      case PhotoField.speeds:
        return RegExp(r'^([1-4]x)?\d{1,2}$').hasMatch(value);
      default:
        return true;
    }
  }
}

/// Keep photo-only details distinct from workshop-confirmed measurements.
Map<String, String> photoObservations(BikeProfile? profile) {
  final values = profile?.technicalProfile['photoObservations'];
  if (values is! Map) return {};
  return {
    for (final key in PhotoField.values)
      if (values[key.code] is String) key.code: values[key.code] as String
  };
}

/// Los que dice la ficha del modelo y no la foto.
Set<String> sheetObservations(BikeProfile? profile) =>
    _codes(profile, 'sheetObservations');

/// Los que una persona miró y confirmó, o escribió.
Set<String> confirmedObservations(BikeProfile? profile) =>
    _codes(profile, 'confirmedObservations');

Set<String> _codes(BikeProfile? profile, String key) {
  final codes = profile?.technicalProfile[key];
  return {
    if (codes is List)
      for (final code in codes)
        if (code is String) code
  };
}

/// Cuándo se supo cada una: lo que el taller puso después la reemplaza.
Map<String, DateTime> observedAt(BikeProfile? profile) {
  final times = profile?.technicalProfile['observedAt'];
  return {
    if (times is Map)
      for (final MapEntry(key: code, value: at) in times.entries)
        if (DateTime.tryParse('$at') case final at?) '$code': at,
  };
}

/// Lo visto que no tiene campo propio, como se guarda en la ficha: lo de antes
/// con lo de [seen], cuáles salieron de la ficha del modelo y cuáles confirmó una
/// persona.
Map<String, dynamic> storedObservations(BikeProfile? profile,
    {required Map<String, String> seen,
    required Set<String> fromSheet,
    Set<String> confirmed = const {},
    Set<String> without = const {},
    DateTime? now}) {
  final values = {...photoObservations(profile), ...seen}..removeWhere(
      (code, _) => without.contains(code) && !seen.containsKey(code));
  List<String> kept(Set<String> before, Set<String> also) => {
        ...before.difference(seen.keys.toSet()),
        ...also,
      }.intersection(values.keys.toSet()).toList()
        ..sort();
  final at = (now ?? DateTime.now()).toUtc().toIso8601String();
  return {
    'photoObservations': values,
    'sheetObservations':
        kept(sheetObservations(profile), fromSheet.difference(confirmed)),
    'confirmedObservations': kept(confirmedObservations(profile), confirmed),
    'observedAt': {
      for (final MapEntry(key: code, value: before)
          in observedAt(profile).entries)
        if (values.containsKey(code)) code: before.toUtc().toIso8601String(),
      for (final code in seen.keys) code: at,
    },
  };
}

extension PhotoDestination on BikePhotoFact {
  BikeType? get persistableType =>
      BikeType.values.where((t) => t.dbValue == value).firstOrNull;
  bool get canonicalBrake =>
      const {'hydraulic_disc', 'mechanical_disc', 'rim'}.contains(value);
}
