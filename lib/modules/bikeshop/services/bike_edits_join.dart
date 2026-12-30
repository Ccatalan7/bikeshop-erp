import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../config/bike_colors.dart';
import '../config/bike_intake_answers.dart';
import '../models/bikeshop_models.dart';
import 'bike_identity_draft.dart' show BikeIdentityDraft;
import 'bike_model_link.dart' show bikeNameWords;
import 'bike_photo_analysis.dart' show PhotoField, photoValueLabel;
import 'bike_spec_draft.dart';
import 'bikeshop_service.dart';
import 'workshop_command_outbox.dart';

/// Un dato que dos personas cambiaron distinto en la misma bici: el que quedó y
/// el que no, como los dice el taller.
class BikeEditClash {
  const BikeEditClash(this.label, {this.kept, this.left});

  final String label;
  final String? kept, left;

  String get text => switch ((kept, left)) {
        (final kept?, final left?) => '$label: $kept, no $left',
        (null, final left?) => '$label: no $left',
        _ => label,
      };
}

/// La bici con lo que hizo cada uno.
class BikeEditsJoin {
  const BikeEditsJoin(
      {required this.bike, required this.profile, required this.clashes});

  final Bike bike;
  final BikeProfile? profile;
  final List<BikeEditClash> clashes;

  String get notice {
    const saved = 'Bici guardada, con el cambio que hizo otra persona';
    if (clashes.isEmpty) return saved;
    final more = clashes.length - 3;
    return '$saved. ${[
      for (final clash in clashes.take(3)) clash.text,
      if (more > 0) '$more más',
    ].join(' · ')}';
  }
}

/// Otra persona guardó la bici mientras ésta estaba abierta ([conflict]): se lee
/// lo suyo, se junta con lo de aquí y se guarda. Si vuelven a guardarla
/// entremedio se junta una vez más. Cuando no se puede, vuelve [conflict]: no se
/// escribió nada y basta guardar de nuevo.
Future<({BikeAggregateSaveResult saved, BikeEditsJoin join})> saveJoinedBike(
  BikeshopService service, {
  required PostgrestException conflict,
  required BikeAggregate seen,
  required BikeAggregate opened,
  required BikeAggregate mine,
}) async {
  for (var last = false;; last = true) {
    final BikeAggregate theirs;
    final BikeEditsJoin join;
    try {
      theirs = await service.getBikeAggregate(mine.bike.id!);
      join =
          joinBikeEdits(seen: seen, opened: opened, mine: mine, theirs: theirs);
    } on Object catch (error) {
      debugPrint('No se juntó lo que guardó la otra persona: $error');
      throw conflict;
    }
    try {
      final saved = await service.saveBikeAggregate(
        bike: join.bike,
        profile: join.profile,
        operationKey: const Uuid().v4(),
        expectedBikeUpdatedAt: theirs.bike.updatedAt,
        expectedProfileUpdatedAt: theirs.profile?.updatedAt,
        clearCatalogLinks: const {'brand_id', 'model_id'},
      );
      return (saved: saved, join: join);
    } on PostgrestException catch (error) {
      if (last ||
          classifyWorkshopCommandError(error) != WorkshopCommandOutcome.stale) {
        rethrow;
      }
    }
  }
}

/// Junta lo que dos personas hicieron en la misma bici. Cada dato queda como lo
/// dejó quien lo cambió; si los dos lo cambiaron distinto, lo que confirmó una
/// persona le gana a lo leído en una foto o supuesto, y entre dos iguales queda
/// lo que se guarda ahora.
///
/// Se comparan dos «antes»: [seen] es la bici como estaba en el servidor y
/// [opened] la misma en el formulario, que al abrirla ya sugiere y ordena. Así
/// lo que el formulario puso solo no cuenta como cambio de nadie.
BikeEditsJoin joinBikeEdits({
  required BikeAggregate seen,
  required BikeAggregate opened,
  required BikeAggregate mine,
  required BikeAggregate theirs,
}) {
  final clashes = <BikeEditClash>[];
  final (rowSeen, rowOpened, rowMine, rowTheirs) =
      (_row(seen.bike), _row(opened.bike), _row(mine.bike), _row(theirs.bike));
  bool sure(BikeAggregate from, String? fact) =>
      fact == null || from.profile?.technicalConfirmed[fact] == true;

  // Quién es la bici: el modelo es de su marca y no se mezcla con otra.
  final row = {...rowTheirs};
  _Whose name(String field) => _whose(
      _named(rowSeen, field),
      _named(rowOpened, field),
      _named(rowMine, field),
      _named(rowTheirs, field),
      same: _sameName);
  bool renamed(Map<String, dynamic> before, Map<String, dynamic> after) =>
      _named(after, 'model') != null &&
      !_sameName(_named(before, 'model'), _named(after, 'model'));
  final brand = name('brand');
  final model = brand.same
      ? name('model')
      : (
          mine: brand.mine,
          clash: !_sameName(
                  _named(rowMine, 'model'), _named(rowTheirs, 'model')) &&
              (brand.mine
                  ? renamed(rowSeen, rowTheirs)
                  : renamed(rowOpened, rowMine)),
          same: false
        );
  // Con el modelo va la marca de quien lo puso: uno puede tenerla enlazada al
  // catálogo y el otro sólo escrita, y un modelo del catálogo exige la suya.
  if (brand.mine || brand.same && model.mine) {
    row['brand'] = rowMine['brand'];
    row['brand_id'] =
        rowMine['brand_id'] ?? (brand.same ? rowTheirs['brand_id'] : null);
  }
  if (model.mine) {
    row['model'] = rowMine['model'];
    row['model_id'] = rowMine['model_id'];
  }
  for (final (of, field, label) in [
    (brand, 'brand', 'Marca'),
    (model, 'model', 'Modelo')
  ]) {
    if (of.clash) {
      clashes.add(_clash(
          label, of.mine, _text(rowMine[field]), _text(rowTheirs[field])));
    }
  }

  final catalog = model.same
      ? _whose(seen.profile?.catalogBikeId, opened.profile?.catalogBikeId,
              mine.profile?.catalogBikeId, theirs.profile?.catalogBikeId)
          .mine
      : model.mine;
  final link = (catalog ? mine : theirs).profile?.catalogBikeId;
  bool gone(BikeAggregate from, String? fact) =>
      fact != null && _fromLeftSheet(from.profile, link, fact);

  final baseFacts = <String, _Whose>{};
  for (final MapEntry(key: column, value: (label, fact)) in _columns.entries) {
    final of = _whose(
        rowSeen[column], rowOpened[column], rowMine[column], rowTheirs[column],
        mineGone: gone(mine, fact),
        theirsGone: gone(theirs, fact),
        mineSure: sure(mine, fact),
        theirsSure: sure(theirs, fact),
        mineSaid: fact != null && sure(mine, fact) && !sure(opened, fact),
        theirsSaid: fact != null && sure(theirs, fact) && !sure(seen, fact));
    if (of.mine) row[column] = rowMine[column];
    if (fact != null) baseFacts[fact] = of;
    if (of.clash && label != null) {
      clashes.add(_clash(label, of.mine, _columnText(column, rowMine[column]),
          _columnText(column, rowTheirs[column])));
    }
  }
  row['notes'] = _notes(rowSeen['notes'], rowOpened['notes'], rowMine['notes'],
      rowTheirs['notes']);

  // Las del servidor: el formulario ya muestra la que subió en un intento que no
  // alcanzó a guardarse.
  final photosBefore = BikeIdentityDraft.photosOf(seen.bike);
  final photosNow = BikeIdentityDraft.photosOf(mine.bike);
  final photos = [
    for (final url in BikeIdentityDraft.photosOf(theirs.bike))
      if (!photosBefore.contains(url) || photosNow.contains(url)) url
  ];
  photos.addAll([
    for (final url in photosNow)
      if (!photosBefore.contains(url) && !photos.contains(url)) url
  ]);
  row['image_urls'] = photos;
  row['image_url'] = photos.firstOrNull;
  final bike = Bike.fromJson(row);

  if (mine.profile == null && theirs.profile == null) {
    return BikeEditsJoin(bike: bike, profile: null, clashes: clashes);
  }
  final technical = _joinSheets(
      seen.profile, opened.profile, mine.profile, theirs.profile,
      link: link, baseFacts: baseFacts, clashes: clashes);
  final (answered, answeredThere) =
      (mine.profile?.intakeProfile, theirs.profile?.intakeProfile);
  final intake = _joinMaps(
      seen.profile?.intakeProfile,
      opened.profile?.intakeProfile,
      answered,
      answeredThere, clashed: (key, kept) {
    if (kBikeIntakeAnswers[key] case final asked?) {
      String say(Object? answer) => asked.options[answer] ?? '$answer';
      clashes.add(_clash(
          asked.label, kept, say(answered?[key]), say(answeredThere?[key])));
    }
  });
  final last = mine.profile?.lastConfirmedAt ?? theirs.profile?.lastConfirmedAt;
  return BikeEditsJoin(
    bike: bike,
    clashes: clashes,
    profile: BikeProfile(
      id: theirs.profile?.id,
      tenantId: bike.tenantId,
      bikeId: bike.id!,
      catalogBikeId: link,
      intakeProfile: intake,
      technicalProfile: technical,
      summarySnapshot: {
        ...?theirs.profile?.summarySnapshot,
        ...BikeProfileSummaryBuilder.buildSummarySnapshot(
            bike: bike,
            intakeProfile: intake,
            technicalValues: _map(technical['values']),
            lastConfirmedAt: last),
      },
      lastConfirmedAt: last,
      createdAt: theirs.profile?.createdAt,
      updatedAt: theirs.profile?.updatedAt,
    ),
  );
}

/// Las columnas de la bici que se juntan una por una: cómo se llaman y con qué
/// clave dice la ficha si alguien las confirmó. Sin nombre, lo que no se escribe
/// a mano.
const _columns = <String, (String?, String?)>{
  'year': ('Año', 'year'),
  'bike_type': ('Tipo', 'bikeType'),
  'color': ('Color', null),
  'wheel_size': ('Aro', 'wheelSize'),
  'frame_size': ('Talla', null),
  'serial_number': ('N° de serie', null),
  'front_hub_spacing_mm': ('Maza delantera', 'frontHubSpacingMm'),
  'rear_hub_spacing_mm': ('Maza trasera', 'rearHubSpacingMm'),
  'purchase_date': ('Fecha de compra', null),
  'purchase_price': ('Precio de compra', null),
  'warranty_until': ('Garantía hasta', null),
  'spoke_count': (null, null),
  'factory_rim_id': (null, null),
  'qr_code': (null, null),
  'is_active': (null, null),
};

/// Lo que depende de otro dato: con frenos, motor o transmisión distintos va lo
/// de quien los puso, para no armar una mezcla que no es de nadie.
const _follows = <String, String>{
  'rimBrakeFamily': 'brakeType',
  'frontRotorSizeMm': 'brakeType',
  'rearRotorSizeMm': 'brakeType',
  'frontBrakeFluidType': 'brakeType',
  'rearBrakeFluidType': 'brakeType',
  'bbShellWidthMm': 'bottomBracketFamily',
  'bbShellDiameterMm': 'bottomBracketFamily',
  'spindleInterface': 'bottomBracketFamily',
  'drivetrainSpeeds': 'drivetrainConfig',
};

/// [same]: los dos dicen lo mismo.
typedef _Whose = ({bool mine, bool clash, bool same});

/// De quién es un dato. [mineSaid] y [theirsSaid]: lo confirmó sin cambiarlo, que
/// también es decirlo. [mineGone] y [theirsGone]: lo puso solo la ficha de un modelo
/// que no quedó ([_fromLeftSheet]).
_Whose _whose(Object? seen, Object? opened, Object? mine, Object? theirs,
    {bool mineSure = true,
    bool theirsSure = true,
    bool mineSaid = false,
    bool theirsSaid = false,
    bool mineGone = false,
    bool theirsGone = false,
    bool Function(Object? a, Object? b) same = _same}) {
  _Whose of(bool mine, {bool clash = false, bool same = false}) =>
      (mine: mine, clash: clash, same: same);
  if (same(mine, theirs)) return of(false, same: true);
  if (mineGone) return of(false);
  if (theirsGone) return of(true);
  if (same(opened, mine) && !mineSaid) return of(false);
  if (same(seen, theirs) && !theirsSaid || _blank(theirs)) return of(true);
  if (_blank(mine)) return of(false);
  return of(mineSure || !theirsSure, clash: true);
}

/// Si a [fact] lo puso la ficha de un modelo del catálogo y no es la que quedó
/// ([link]): sin confirmar, no es un dato de esta bici.
bool _fromLeftSheet(BikeProfile? from, String? link, String fact) =>
    from?.catalogBikeId != null &&
    from!.catalogBikeId != link &&
    from.technicalSources[fact] == 'catalog' &&
    from.technicalConfirmed[fact] != true;

Map<String, dynamic> _joinMaps(
    Map<String, dynamic>? seen,
    Map<String, dynamic>? opened,
    Map<String, dynamic>? mine,
    Map<String, dynamic>? theirs,
    {void Function(String key, bool mine)? clashed}) {
  final joined = {...?theirs};
  for (final key in {...?mine?.keys, ...?opened?.keys}) {
    final of = _whose(seen?[key], opened?[key], mine?[key], theirs?[key]);
    if (of.mine) _put(joined, key, mine?[key]);
    if (of.clash) clashed?.call(key, of.mine);
  }
  return joined;
}

Map<String, dynamic> _joinSheets(BikeProfile? seen, BikeProfile? opened,
    BikeProfile? mine, BikeProfile? theirs,
    {required String? link,
    required Map<String, _Whose> baseFacts,
    required List<BikeEditClash> clashes}) {
  Map<String, dynamic> part(BikeProfile? of, String name) =>
      _map(of?.technicalProfile[name]);
  Map<String, dynamic> facts(BikeProfile? of) =>
      of?.technicalValues ?? const {};

  final (was, before, now, other) =
      (facts(seen), facts(opened), facts(mine), facts(theirs));
  bool moved(Map<String, dynamic> from, Map<String, dynamic> to, String key) =>
      !_blank(to[key]) && !_same(from[key], to[key]);
  bool sure(BikeProfile? of, String key) => of?.technicalConfirmed[key] == true;
  final values = {...other};
  final sides = <String, _Whose>{};
  _Whose side(String key) => sides[key] ??= () {
        if (_follows[key] case final lead?
            when !_blank(now[lead]) &&
                !_blank(other[lead]) &&
                !_same(now[lead], other[lead])) {
          final of = side(lead);
          return (
            mine: of.mine,
            // Lo que cambió el otro se fue con su freno: si nadie dijo ya que el
            // freno no quedó, se dice esto.
            clash: !of.clash &&
                !_same(now[key], other[key]) &&
                (of.mine ? moved(was, other, key) : moved(before, now, key)),
            same: _same(now[key], other[key])
          );
        }
        return _whose(was[key], before[key], now[key], other[key],
            mineGone: _fromLeftSheet(mine, link, key),
            theirsGone: _fromLeftSheet(theirs, link, key),
            mineSure: sure(mine, key),
            theirsSure: sure(theirs, key),
            mineSaid: sure(mine, key) && !sure(opened, key),
            theirsSaid: sure(theirs, key) && !sure(seen, key));
      }();
  for (final key in {...now.keys, ...before.keys, ...other.keys}) {
    final of = side(key);
    if (of.mine) _put(values, key, now[key]);
    if (of.clash) {
      clashes.add(_clash(_factLabel(key), of.mine, _factText(key, now[key]),
          _factText(key, other[key])));
    }
  }
  // Lo que ya no va con el freno o el motor que quedó.
  for (final MapEntry(key: key, value: lead) in _follows.entries) {
    if (values.containsKey(key) &&
        !_same(values[lead], other[lead]) &&
        !_goesWith(key, values)) {
      values.remove(key);
      if (!side(lead).clash && !side(key).clash && moved(was, other, key)) {
        clashes.add(
            _clash(_factLabel(key), true, null, _factText(key, other[key])));
      }
    }
  }

  // De dónde salió cada dato y si está confirmado van con el dato. Si los dos
  // dicen lo mismo, basta que uno lo haya confirmado.
  final sources = {...part(theirs, 'sources')};
  final confirmed = {...part(theirs, 'confirmed')};
  for (final key in {
    ...part(mine, 'sources').keys,
    ...part(mine, 'confirmed').keys,
    ...sources.keys,
    ...confirmed.keys,
  }) {
    final base = baseFacts[key];
    if (base == null && !values.containsKey(key)) {
      sources.remove(key);
      confirmed.remove(key);
      continue;
    }
    final of = base ?? side(key);
    final fromMine = of.mine ||
        of.same &&
            part(mine, 'confirmed')[key] == true &&
            confirmed[key] != true &&
            part(opened, 'confirmed')[key] != true;
    if (!fromMine) continue;
    _put(sources, key, part(mine, 'sources')[key]);
    _put(confirmed, key, part(mine, 'confirmed')[key]);
  }

  final sheet = _joinMaps(seen?.technicalProfile, opened?.technicalProfile,
      mine?.technicalProfile, theirs?.technicalProfile)
    ..['values'] = values
    ..['sources'] = sources
    ..['confirmed'] = confirmed;
  _joinObservations(sheet, seen, opened, mine, theirs, link, clashes);
  return sheet;
}

/// Las piezas que se vieron en las fotos, con quién las confirmó.
void _joinObservations(
    Map<String, dynamic> sheet,
    BikeProfile? seen,
    BikeProfile? opened,
    BikeProfile? mine,
    BikeProfile? theirs,
    String? link,
    List<BikeEditClash> clashes) {
  const name = 'photoObservations', at = 'observedAt';
  const lists = ['sheetObservations', 'confirmedObservations'];
  Map<String, dynamic> part(BikeProfile? of, [String key = name]) =>
      _map(of?.technicalProfile[key]);
  bool listed(BikeProfile? of, String list, String code) =>
      (of?.technicalProfile[list] as List?)?.contains(code) ?? false;
  // Una pieza que puso la ficha de un modelo que no quedó se va con ella.
  bool gone(BikeProfile? of, String code) =>
      of?.catalogBikeId != null &&
      of!.catalogBikeId != link &&
      listed(of, lists.first, code) &&
      !listed(of, lists.last, code);
  if (part(mine).isEmpty && part(theirs).isEmpty) return;

  final values = {...part(theirs)}, times = {...part(theirs, at)};
  final codes = {
    for (final list in lists)
      list: {...?(theirs?.technicalProfile[list] as List?)?.map((e) => '$e')}
  };
  for (final code in {
    ...part(mine).keys,
    ...part(opened).keys,
    ...part(theirs).keys.where((code) => gone(theirs, code)),
  }) {
    final (now, other) = (part(mine)[code], part(theirs)[code]);
    final (mineSure, theirsSure) =
        (listed(mine, lists.last, code), listed(theirs, lists.last, code));
    final of = _whose(part(seen)[code], part(opened)[code], now, other,
        mineGone: gone(mine, code),
        theirsGone: gone(theirs, code),
        mineSure: mineSure,
        theirsSure: theirsSure,
        mineSaid: mineSure && !listed(opened, lists.last, code),
        theirsSaid: theirsSure && !listed(seen, lists.last, code));
    final confirmedHere = of.same && mineSure && !theirsSure;
    if (of.clash) {
      final field = PhotoField.byCode(code);
      String? text(Object? value) =>
          field == null ? null : photoValueLabel(field, '$value');
      clashes
          .add(_clash(field?.label ?? code, of.mine, text(now), text(other)));
    }
    if (!of.mine && !confirmedHere) continue;
    _put(values, code, now);
    _put(times, code, part(mine, at)[code]);
    for (final list in lists) {
      listed(mine, list, code) && !_blank(now)
          ? codes[list]!.add(code)
          : codes[list]!.remove(code);
    }
  }
  sheet[name] = values;
  sheet[at] = times;
  for (final list in lists) {
    sheet[list] = codes[list]!.intersection(values.keys.toSet()).toList()
      ..sort();
  }
}

bool _goesWith(String key, Map<String, dynamic> values) => switch (key) {
      'rimBrakeFamily' => values['brakeType'] == 'rim',
      'frontRotorSizeMm' || 'rearRotorSizeMm' => const {
          'mechanical_disc',
          'hydraulic_disc'
        }.contains(values['brakeType']),
      _ => true,
    };

/// Las dos notas, sin repetir lo que ya estaba.
String? _notes(Object? seen, Object? opened, Object? mine, Object? theirs) {
  final of = _whose(seen, opened, mine, theirs);
  if (!of.clash) return (of.mine ? mine : theirs) as String?;
  final (before, now, other) =
      ('${opened ?? ''}'.trim(), '$mine'.trim(), '$theirs'.trim());
  if (other.contains(now)) return other;
  if (now.contains(other)) return now;
  final added = before.isNotEmpty &&
          now.startsWith(before) &&
          other.contains(before)
      ? now.substring(before.length).replaceFirst(RegExp(r'^[\s.,;:·-]+'), '')
      : now;
  return '$other\n$added';
}

Map<String, dynamic> _row(Bike bike) =>
    {'brand_id': null, 'model_id': null, ...bike.toJson()};

typedef _Named = ({String? id, String name});

/// Una marca o un modelo: su enlace al catálogo y su nombre.
_Named? _named(Map<String, dynamic> row, String field) {
  final id = row['${field}_id'] as String?;
  final name = bikeNameWords(row[field] as String?).replaceAll(' ', '');
  return id == null && name.isEmpty ? null : (id: id, name: name);
}

/// El mismo, aunque uno lo tenga enlazado al catálogo y el otro sólo escrito.
bool _sameName(Object? a, Object? b) => switch ((a, b)) {
      (final _Named a, final _Named b) =>
        a.id != null && a.id == b.id || a.name.isNotEmpty && a.name == b.name,
      _ => a == null && b == null,
    };

String? _text(Object? value) => _blank(value) ? null : '$value';

BikeEditClash _clash(String label, bool mine, String? now, String? other) =>
    BikeEditClash(label, kept: mine ? now : other, left: mine ? other : now);

String? _columnText(String column, Object? value) => switch (column) {
      'bike_type' => BikeType.fromDbValue('$value')?.displayName,
      'color' => bikeColorLabel('$value') ?? '$value',
      'front_hub_spacing_mm' ||
      'rear_hub_spacing_mm' =>
        '${value is num && value == value.roundToDouble() ? value.round() : value} mm',
      _ => '$value',
    };

String _factLabel(String key) => key == 'drivetrainConfig'
    ? 'Transmisión'
    : BikeSpecDraft.sections
            .expand((section) => section.fields)
            .where((field) => field.key == key)
            .firstOrNull
            ?.label ??
        key;

String? _factText(String key, Object? value) => _blank(value)
    ? null
    : key == 'drivetrainConfig'
        ? '$value'
        : _sheet.labelFor(key, '$value');

/// La ficha sin bici: sólo para decir un valor como lo dice el taller.
final _sheet =
    BikeSpecDraft.fromRecord(bike: Bike(tenantId: '', customerId: ''));

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

void _put(Map<String, dynamic> into, String key, Object? value) =>
    value == null ? into.remove(key) : into[key] = value;

bool _blank(Object? value) => switch (value) {
      null => true,
      String() => value.trim().isEmpty,
      Iterable() => value.isEmpty,
      Map() => value.isEmpty,
      _ => false,
    };

bool _same(Object? a, Object? b) => _blank(a) || _blank(b)
    ? _blank(a) && _blank(b)
    : jsonEncode(_plain(a)) == jsonEncode(_plain(b));

Object? _plain(Object? value) => switch (value) {
      num() => value.toDouble(),
      String() => value.trim(),
      List() => [for (final item in value) _plain(item)],
      Map() => {
          for (final key in value.keys.map((key) => '$key').toList()..sort())
            key: _plain(value[key])
        },
      _ => value,
    };
