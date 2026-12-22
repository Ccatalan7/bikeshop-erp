import '../models/bike_memory.dart';
import '../models/bikeshop_models.dart';
import 'bike_photo_analysis.dart';
import 'job_line_systems.dart';

/// Las piezas que tiene esta bici, no las que trae su modelo: lo que se vio en la
/// foto, lo que dice la ficha de fábrica y lo que confirmó una persona, con lo que el
/// taller le puso después en su lugar.
///
/// Lo que nadie ha mirado dice de dónde salió: «Foto» o «De fábrica».
List<({String label, String value})> bikePartsToday(
    BikeProfile? profile, BikeMemory memory) {
  final sheet = sheetObservations(profile);
  final confirmed = confirmedObservations(profile);
  final at = observedAt(profile);
  return [
    for (final MapEntry(key: code, :value)
        in photoObservations(profile).entries)
      if (PhotoField.byCode(code) case final field?) ...[
        if (!_replaced(field, memory, at[code]))
          (
            label: field.label +
                (confirmed.contains(code)
                    ? ''
                    : sheet.contains(code)
                        ? ' · De fábrica'
                        : ' · Foto'),
            value: photoValueLabel(field, value),
          ),
        for (final part in _fitted(field, memory, at[code]))
          (
            label: switch (part.system) {
              JobLineSystem.frontWheel => 'Neumático delantero',
              JobLineSystem.rearWheel => 'Neumático trasero',
              _ => field.label,
            },
            value: part.label,
          ),
      ]
  ];
}

/// Lo que el taller puso de esa pieza, si es lo que manda: nadie la había visto, o la
/// puso después. [seen] es si se sabía algo de ella y [at], desde cuándo.
String? partFromTheShop(PhotoField field, BikeMemory memory,
    {required bool seen, DateTime? at}) {
  final parts = _fitted(field, memory, at);
  if (parts.isEmpty || seen && !_replaced(field, memory, at)) return null;
  return [
    for (final part in parts)
      switch (part.system) {
        JobLineSystem.frontWheel => '${part.label} (delantero)',
        JobLineSystem.rearWheel => '${part.label} (trasero)',
        _ => part.label,
      }
  ].join(' · ');
}

List<BikeMemoryPart> _fitted(
        PhotoField field, BikeMemory memory, DateTime? at) =>
    _later(_slots[field]?.$1, memory, at);

/// De un par, una sola unidad cambia un lado: el otro sigue como estaba.
bool _replaced(PhotoField field, BikeMemory memory, DateTime? at) {
  if (_later(_slots[field]?.$2, memory, at).isNotEmpty) return true;
  final units = _fitted(field, memory, at)
      .fold<num>(0, (sum, part) => sum + part.quantity);
  return units >= (_pairs.contains(field) ? 2 : 1);
}

List<BikeMemoryPart> _later(
        Set<String>? slots, BikeMemory memory, DateTime? at) =>
    [
      for (final part in memory.parts)
        if ((slots?.contains(part.slot) ?? false) &&
            (at == null || part.since.isAfter(at)))
          part
    ];

/// Qué repuestos del taller son esa pieza (`bike_part_of_family_internal`) y cuáles, sin
/// serlo, la dejan atrás: una horquilla nueva trae otro recorrido.
const _slots = <PhotoField, (Set<String>, Set<String>)>{
  PhotoField.tires: ({'tire'}, {}),
  PhotoField.fork: ({'fork'}, {}),
  PhotoField.forkTravel: ({}, {'fork'}),
  PhotoField.rearDerailleur: ({'rear_derailleur'}, {}),
  PhotoField.shifters: ({'shifter', 'brake_shift_control'}, {}),
  PhotoField.crankset: ({'crankset'}, {}),
  PhotoField.chainrings: ({'chainring'}, {'crankset'}),
  PhotoField.cassette: ({'cassette'}, {}),
  PhotoField.bottomBracket: ({'bottom_bracket'}, {}),
  PhotoField.brakeLevers: ({'brake_lever'}, {'complete_brake'}),
  PhotoField.seatpost: ({'seatpost'}, {}),
};

const _pairs = {
  PhotoField.tires,
  PhotoField.shifters,
  PhotoField.chainrings,
  PhotoField.brakeLevers,
};
