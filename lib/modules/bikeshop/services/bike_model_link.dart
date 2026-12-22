import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../shared/models/bike_catalog_models.dart';
import '../../../shared/services/bike_catalog_service.dart';
import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../models/bikeshop_models.dart' show BikeModel;
import 'bike_intake_photos.dart';
import 'bike_photo_analysis.dart';

/// El nombre de una marca o de un modelo sin lo que cada uno escribe distinto:
/// «S-Works», «s works». La base enlaza con la misma regla
/// (`bike_name_key_internal`).
String bikeNameWords(String? name) =>
    foldSearchText(name).replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

String _key(String? name) => bikeNameWords(name).replaceAll(' ', '');

/// El que se llama [name] en la lista del taller, escrito como sea.
T? bikeNamed<T>(
    Iterable<T> list, String Function(T item) nameOf, String? name) {
  final wanted = _key(name);
  if (wanted.isEmpty) return null;
  final same = list.where((item) => _key(nameOf(item)) == wanted);
  return same.where((item) => nameOf(item) == name).firstOrNull ??
      same.firstOrNull;
}

/// Si [version], del catálogo, es de ese modelo del taller: «Marlin 5 Gen 3» es una
/// «Marlin 5», y una «Marlin 50» no.
bool isVersionOf(BikeCatalogEntry version, String? model) {
  final words = bikeNameWords(model);
  return words.isNotEmpty &&
      '${bikeNameWords(version.modelName)} '.startsWith('$words ');
}

/// Las fichas de una marca, por el modelo del taller al que corresponden (su `id`):
/// «Marlin 5 Gen 3» va con «Marlin 5» aunque también exista «Marlin». Con nulo, las
/// de modelos que el taller no tiene.
Map<String?, List<BikeCatalogEntry>> sheetsByModel(
    Iterable<BikeCatalogEntry> sheets, Iterable<BikeModel> models) {
  final of = <String?, List<BikeCatalogEntry>>{};
  for (final sheet in sheets) {
    if (sheet.fullSpecsJson?['facts'] is! Map) continue;
    BikeModel? model;
    for (final candidate in models) {
      if (isVersionOf(sheet, candidate.name) &&
          bikeNameWords(candidate.name).length >
              bikeNameWords(model?.name).length) {
        model = candidate;
      }
    }
    (of[model?.id] ??= []).add(sheet);
  }
  return of;
}

/// «Gen 3 · 2026»: lo que distingue a [version] de las otras de ese modelo.
String versionLabel(BikeCatalogEntry version, String? model) {
  final words = version.modelName.trim().split(RegExp(r'\s+'));
  var rest = version.modelName.trim();
  for (var i = 1; i <= words.length; i++) {
    if (bikeNameWords(words.take(i).join(' ')) != bikeNameWords(model)) {
      continue;
    }
    rest = words.skip(i).join(' ');
    break;
  }
  return [if (rest.isNotEmpty) rest, '${version.modelYear}'].join(' · ');
}

List<BikePhotoFact> _sheet(BikeCatalogEntry model) {
  final facts = model.fullSpecsJson?['facts'];
  if (facts is! Map) return const [];
  return BikePhotoReading.parse({
    'clear': true,
    'facts': {
      for (final MapEntry(:key, :value) in facts.entries)
        if (value is Map) key: {...value, 'confidence': 'low', 'from': 'ficha'},
    },
  }).values;
}

/// Lo que dos páginas dijeron distinto de un modelo.
Map<PhotoField, List<Object?>> _disputed(BikeCatalogEntry model) {
  final columns = model.fullSpecsJson?['disputed'];
  return {
    if (columns is Map)
      for (final MapEntry(:key, :value) in columns.entries)
        if (_fieldOf[key] case final field? when value is List) field: value
  };
}

/// La ficha de un modelo como datos por confirmar. Sin lo que dos páginas dicen
/// distinto, y sin el nombre ni el color: ésos son de cada bici.
List<BikePhotoFact> modelSheetFacts(BikeCatalogEntry model) {
  final left = {
    PhotoField.brand,
    PhotoField.model,
    PhotoField.color,
    ..._disputed(model).keys,
  };
  return [
    for (final fact in _sheet(model))
      if (!left.contains(fact.field)) fact
  ];
}

/// La ficha de un modelo para leerla: cada dato con su nombre, y los dos valores
/// donde las páginas no coinciden. Su nombre y su año van en el título.
List<({String label, String value})> modelSheetRows(BikeCatalogEntry model) {
  final disputed = _disputed(model);
  bool said(BikePhotoFact fact) => switch (fact.field) {
        PhotoField.brand || PhotoField.model || PhotoField.color => true,
        PhotoField.years => !fact.range,
        _ => false,
      };
  return [
    for (final fact in _sheet(model))
      if (!said(fact))
        (
          label: fact.field.label,
          value: disputed[fact.field]
                  ?.map((value) => photoValueLabel(fact.field, '$value'))
                  .join(' o ') ??
              fact.display
        )
  ];
}

/// Las columnas de `bike_catalog` que se comparan entre dos páginas.
const _fieldOf = {
  'bike_type': PhotoField.type,
  'wheel_size': PhotoField.wheel,
  'drivetrain_speeds': PhotoField.speeds,
  'drivetrain_config': PhotoField.speeds,
  'cassette_max_teeth': PhotoField.cassette,
  'cassette_range': PhotoField.cassette,
  'brake_type': PhotoField.brakes,
  'seatpost_diameter_mm': PhotoField.seatpost,
};

typedef _Name = ({String brand, String model, int? year});

/// A qué modelo del catálogo corresponde una bici: el que prueba su foto o el que
/// eligió una persona. Su ficha llena lo que está vacío y queda por confirmar; si
/// no era ése, se va con ella.
class BikeModelLink extends ChangeNotifier {
  BikeModelLink({
    required this.form,
    required this.fill,
    required this.fromSheet,
    required this.clear,
    BikeCatalogService? catalog,
    this.pause = const Duration(milliseconds: 300),
  }) : _catalog = catalog ?? BikeCatalogService();

  /// Lo escrito en el formulario, por [PhotoField.code].
  final Map<String, String> Function() form;
  final bool Function(BikePhotoFact fact) fill;

  /// Si ese dato lo puso la ficha de un modelo y nadie lo ha confirmado.
  final bool Function(PhotoField field) fromSheet;
  final void Function(PhotoField field) clear;
  final BikeCatalogService _catalog;

  /// Lo que se espera a que alguien termine de escribir.
  final Duration pause;

  BikeCatalogEntry? model;

  /// El enlace guardado, también si su modelo no se pudo leer.
  String? _saved;
  String? get id => model?.id ?? _saved;

  List<BikeCatalogEntry> _versions = const [];

  /// Las versiones conocidas de esta bici, con la enlazada.
  List<BikeCatalogEntry> get versions => [
        if (model case final linked?
            when !_versions.any((version) => version.id == linked.id))
          linked,
        ..._versions,
      ];

  /// Una persona ya dijo cuál es, o que ninguna: la foto no lo cambia.
  bool _decided = false, _closed = false;
  _Name? _asked;
  Timer? _wait;

  /// El modelo con que estaba guardada la bici.
  Future<void> open(String? saved) async {
    model = null;
    _saved = saved;
    _decided = false;
    _asked = null;
    if (saved == null) return;
    final found = await _catalog.getBikeById(saved);
    if (_closed || _saved != saved || found == null) return;
    model = found;
    notifyListeners();
  }

  /// Mira qué bici dice el formulario. Se llama al dibujarlo: lo que cambió se
  /// busca después de un respiro.
  void look() {
    final name = _name();
    if (name == _asked) return;
    final renamed = _asked != null;
    _asked = name;
    _wait?.cancel();
    if (name.brand.isEmpty || name.model.isEmpty) _versions = const [];
    if (_versions.isEmpty && model == null && name.model.isEmpty) return;
    _wait = Timer(pause, () => unawaited(_find(name, renamed)));
  }

  _Name _name() {
    final now = form();
    return (
      brand: _key(now[PhotoField.brand.code]),
      model: bikeNameWords(now[PhotoField.model.code]),
      // El año que puso una ficha no prueba que sea ésa: las otras se siguen
      // ofreciendo.
      year: fromSheet(PhotoField.years)
          ? null
          : int.tryParse(now[PhotoField.years.code]?.trim() ?? ''),
    );
  }

  Future<void> _find(_Name name, bool renamed) async {
    // Otro nombre es otra bici: la ficha de la anterior no le corresponde.
    if (renamed && model != null && !_is(model!, name)) _use(null);
    var found = const <BikeCatalogEntry>[];
    if (name.brand.isNotEmpty && name.model.isNotEmpty) {
      final now = form();
      try {
        found = await _catalog.versionsOf(
            now[PhotoField.brand.code]!, now[PhotoField.model.code]!);
      } on Object catch (error) {
        debugPrint('No se buscaron las versiones de la bici: $error');
        return;
      }
    }
    if (_closed || name != _asked) return;
    _versions = [
      for (final version in found)
        if (version.fullSpecsJson?['facts'] is Map && _is(version, name))
          version
    ];
    notifyListeners();
  }

  /// Si [version] es de ese modelo y de ese año. Una bici de 2019 no es la de la
  /// ficha de 2026, aunque sea la única que se conoce.
  static bool _is(BikeCatalogEntry version, _Name name) {
    if (_key(version.brand) != name.brand ||
        !isVersionOf(version, name.model)) {
      return false;
    }
    final facts = version.fullSpecsJson?['facts'];
    final years = facts is Map ? facts['years'] : null;
    final span = RegExp(r'\d{4}')
        .allMatches(years is Map ? '${years['value']}' : '')
        .map((year) => int.parse(year[0]!));
    final first = span.firstOrNull ?? version.modelYear;
    return name.year == null ||
        name.year! >= first && name.year! <= (span.lastOrNull ?? first);
  }

  String? _heard;

  /// Cuando la lectura de la foto llega hasta la ficha: si prueba la versión, la
  /// bici queda enlazada a ella, y el catálogo pudo aprender una más.
  void hear(BikeIntakeSession intake) {
    if (_closed || intake.step != BikeIntakeStep.done) return;
    final proven = intake.model;
    final first = _heard != intake.setId;
    if (!first && proven == null) return;
    _heard = intake.setId;
    if (proven != null &&
        !_decided &&
        proven.id != id &&
        _is(proven, _name())) {
      model = proven;
    } else if (!first) {
      return;
    }
    if (first) _asked = null;
    notifyListeners();
  }

  /// La versión que eligió una persona; con nulo, ninguna.
  void choose(BikeCatalogEntry? version) {
    _decided = true;
    _use(version);
  }

  void _use(BikeCatalogEntry? version) {
    PhotoField.values.where(fromSheet).toList().forEach(clear);
    _saved = null;
    model = version;
    if (version != null) {
      for (final fact in modelSheetFacts(version)) {
        if ((form()[fact.field.code] ?? '').trim().isEmpty) fill(fact);
      }
    }
    notifyListeners();
  }

  String label(BikeCatalogEntry version) =>
      versionLabel(version, form()[PhotoField.model.code]);

  @override
  void dispose() {
    _closed = true;
    _wait?.cancel();
    super.dispose();
  }
}
