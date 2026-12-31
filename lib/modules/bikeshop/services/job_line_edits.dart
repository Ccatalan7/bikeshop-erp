import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../shared/models/product.dart';
import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../models/bikeshop_models.dart';
import '../models/job_glance.dart';
import 'job_form_lines.dart';
import 'part_bike_fact_change.dart';
import 'service_wizard_service.dart' show ServiceWizardProfile;

// Cambiar una línea de un trabajo desde su página (R-375): qué se puede cambiar,
// cómo queda la línea y cómo se junta con lo que otra persona cambió. No lee ni
// guarda nada: eso es de `JobLinesEditor`.

/// De qué lado de la bici va una línea, con las palabras en que ya se lee.
enum JobLineSide {
  front('Adelante', BikeMemoryLocation.front),
  rear('Atrás', BikeMemoryLocation.rear),
  both('Las dos', BikeMemoryLocation.none);

  const JobLineSide(this.label, this.location);

  final String label;
  final BikeMemoryLocation location;
}

/// Lo que dicen de una línea su servicio o la ficha técnica de su repuesto.
@immutable
class JobLineProducts {
  const JobLineProducts({
    this.services = const {},
    this.links = const [],
    this.specs = const {},
  });

  /// El perfil de cada servicio que se leyó; nulo si no tiene.
  final Map<String, ServiceWizardProfile?> services;

  /// Qué dato de la bici cambia cada pieza.
  final List<BikeFactSpecLink> links;

  /// La ficha técnica de cada repuesto que se leyó.
  final Map<String, Map<String, dynamic>> specs;

  JobLineProducts and(JobLineProducts other) => JobLineProducts(
        services: {...services, ...other.services},
        links: other.links.isEmpty ? links : other.links,
        specs: {...specs, ...other.specs},
      );

  bool knows(MechanicJobItem item) => jobLineIsPart(item)
      ? specs.containsKey(item.productId)
      : item.serviceProductId == null ||
          services.containsKey(item.serviceProductId);

  /// El servicio pregunta algo: cuántas perforaciones, qué líquido lleva.
  bool asks(MechanicJobItem item) =>
      services[item.serviceProductId]
          ?.questions
          .any((question) => question.key != 'which_wheel') ??
      false;
}

/// Un repuesto del catálogo: su lado lo dice su ficha técnica.
bool jobLineIsPart(MechanicJobItem item) =>
    item.productId != null && !_isService(item);

bool _isService(MechanicJobItem item) =>
    item.isService || item.serviceProductId != null;

/// Lo que viene de a dos en una bici, dicho en un servicio sin perfil o en algo
/// escrito a mano.
final _comesInTwos = RegExp(
    r'\b(rueda|maza|freno|camara|neumatico|cubierta|piola|funda|disco|rotor|'
    r'llanta|rayo|pastilla|zapata|caliper|enrayado|centrado|bloqueo|eje)');

/// En qué lados puede ir. Vacío si no hay nada que elegir o no se sabe.
List<JobLineSide> jobLineSides(MechanicJobItem item, JobLineProducts known) {
  const other = {
    BikeMemoryLocation.left,
    BikeMemoryLocation.right,
    BikeMemoryLocation.center,
  };
  if (other.contains(item.location)) return const [];
  if (jobLineIsPart(item)) {
    // En una sola rueda no hay lado que elegir, y un repuesto nunca va en las
    // dos: son dos.
    return _wheels(item, known).length < 2
        ? const []
        : const [JobLineSide.front, JobLineSide.rear];
  }
  final profile = known.services[item.serviceProductId];
  if (profile?.targetPositionMode == 'none') return const [];
  if (jobLineNameSaysSide(item.productName)) return const [];
  return profile?.targetPositionMode == 'front_rear' ||
          jobLineSide(item) != null ||
          _comesInTwos.hasMatch(foldSearchText(item.productName))
      ? JobLineSide.values
      : const [];
}

Set<BikeMemoryLocation> _wheels(MechanicJobItem item, JobLineProducts known) =>
    switch (known.specs[item.productId]) {
      final specs? =>
        partWheelPositions(links: known.links, productSpecValues: specs),
      null => const {},
    };

/// El lado que ya dice la línea. Nulo si nadie lo dijo.
JobLineSide? jobLineSide(MechanicJobItem item) => switch (item.location) {
      BikeMemoryLocation.front => JobLineSide.front,
      BikeMemoryLocation.rear => JobLineSide.rear,
      BikeMemoryLocation.none => switch (
            item.serviceConfigurationData?['which_wheel']) {
          'front' => JobLineSide.front,
          'rear' => JobLineSide.rear,
          'both' => JobLineSide.both,
          _ => null,
        },
      _ => null,
    };

/// La línea en ese lado. Un repuesto lleva además lo que esa rueda le cambia a
/// la ficha de la bici, como al elegirla en el formulario.
MechanicJobItem jobLineOnSide(
    MechanicJobItem item, JobLineSide side, JobLineProducts known) {
  final answers = {...?item.serviceConfigurationData};
  if (jobLineIsPart(item)) {
    final specs = known.specs[item.productId];
    return _line(
      item,
      location: side.location,
      configuration: jobLineConfiguration(
        answers: answers,
        partChange: specs == null
            ? null
            : partChangeMarkerJson([
                for (final change in partBikeFactChanges(
                  links: known.links,
                  productSpecValues: specs,
                  location: side.location,
                ))
                  change.marker,
              ]),
      ),
    );
  }
  final asksWheel = known.services[item.serviceProductId]?.questions
          .any((question) => question.key == 'which_wheel') ??
      false;
  // «Las dos» no tiene otra parte donde quedar dicho.
  if (side == JobLineSide.both ||
      asksWheel ||
      answers.containsKey('which_wheel')) {
    answers['which_wheel'] = side.name;
  }
  return _line(
    item,
    location: side.location,
    systemKey: _systemOnSide(item.systemKey, side),
    configuration: answers.isEmpty ? null : answers,
  );
}

/// `front_brake` atrás es `rear_brake`, y en las dos, `brakes`.
String? _systemOnSide(String? system, JobLineSide side) {
  final part =
      RegExp(r'^(?:front_|rear_)?(brake|wheel)s?$').firstMatch(system ?? '');
  if (part == null) return system;
  return side == JobLineSide.both ? '${part[1]}s' : '${side.name}_${part[1]}';
}

/// Una línea recién agregada con lo que su ficha técnica decide sola: la única
/// rueda en que va (un cassette, atrás) y, si es de una bici, lo que le cambia.
MechanicJobItem jobLineSettled(MechanicJobItem item, JobLineProducts known) {
  final specs = known.specs[item.productId];
  if (!jobLineIsPart(item) || specs == null) return item;
  final wheels = _wheels(item, known);
  if (wheels.length == 1) {
    final placed = jobLineOnSide(
        item,
        wheels.single == BikeMemoryLocation.front
            ? JobLineSide.front
            : JobLineSide.rear,
        known);
    return item.jobBikeId != null
        ? placed
        : _line(placed, configuration: item.serviceConfigurationData);
  }
  if (wheels.isNotEmpty || item.jobBikeId == null) return item;
  final marker =
      bikeWidePartMarker(links: known.links, productSpecValues: specs);
  return marker == null
      ? item
      : _line(item,
          configuration: jobLineConfiguration(
            answers: item.serviceConfigurationData,
            partChange: marker,
          ));
}

/// La línea con otra indicación: lo contestado al configurarla no se toca.
MechanicJobItem jobLineWithNote(MechanicJobItem item, String written) {
  final answers = item.serviceConfigurationData;
  final note = written.trim();
  final notes = jobLineNotesWith(note, notes: item.notes, answers: answers);
  if (answers == null || !answers.containsKey('_notes')) {
    return _line(item, notes: notes);
  }
  final configuration = {...answers}..remove('_notes');
  if (note.isNotEmpty) configuration['_notes'] = note;
  return _line(item,
      notes: notes,
      configuration: configuration.isEmpty ? null : configuration);
}

/// Las cosas de una línea que se cambian en la página, cada una por su lado.
enum JobLineFacet { quantity, price, side, note }

bool jobLineSame(JobLineFacet facet, MechanicJobItem a, MechanicJobItem b) {
  Object? kept(MechanicJobItem item, String key) =>
      item.serviceConfigurationData?[key];
  bool same(String key) => jsonEncode(kept(a, key)) == jsonEncode(kept(b, key));
  return switch (facet) {
    JobLineFacet.quantity => a.quantity == b.quantity,
    JobLineFacet.price => a.unitPrice == b.unitPrice,
    JobLineFacet.side => a.location == b.location &&
        same('which_wheel') &&
        same(kPartChangeConfigurationKey),
    JobLineFacet.note => (a.notes ?? '') == (b.notes ?? '') && same('_notes'),
  };
}

/// Lo que cambió entre dos veces la misma línea.
Set<JobLineFacet> jobLineChanges(MechanicJobItem before, MechanicJobItem now) =>
    {
      for (final facet in JobLineFacet.values)
        if (!jobLineSame(facet, before, now)) facet,
    };

/// [line] con esas cosas como están en [from]: así se devuelve un cambio, y así
/// se pone lo mío sobre lo que otra persona dejó.
MechanicJobItem jobLineTaking(
  Set<JobLineFacet> facets, {
  required MechanicJobItem from,
  required MechanicJobItem line,
}) {
  final configuration = {...?line.serviceConfigurationData};
  void take(String key) {
    final value = from.serviceConfigurationData?[key];
    value == null ? configuration.remove(key) : configuration[key] = value;
  }

  final side = facets.contains(JobLineFacet.side);
  final note = facets.contains(JobLineFacet.note);
  if (side) {
    take('which_wheel');
    take(kPartChangeConfigurationKey);
  }
  if (note) take('_notes');
  return _line(
    line,
    quantity: facets.contains(JobLineFacet.quantity) ? from.quantity : null,
    unitPrice: facets.contains(JobLineFacet.price) ? from.unitPrice : null,
    location: side ? from.location : null,
    systemKey: side ? from.systemKey : line.systemKey,
    notes: note ? from.notes : line.notes,
    configuration: configuration.isEmpty ? null : configuration,
  );
}

/// [item] con otra cantidad u otro precio.
MechanicJobItem jobLineWith(MechanicJobItem item,
        {double? quantity, double? unitPrice}) =>
    _line(item, quantity: quantity, unitPrice: unitPrice);

/// [item] como quedó en la base, con el id y la versión de su recibo.
MechanicJobItem jobLineSeen(MechanicJobItem item,
        {required String id, required String version}) =>
    _line(item, id: id, version: version);

/// La línea que se agrega al elegir algo del catálogo, igual que en el
/// formulario; sin [product], lo que se escribió a mano.
MechanicJobItem newJobLine({
  required String id,
  required String jobId,
  required JobPartItem from,
  String? jobBikeId,
}) =>
    jobLineFromPart(from,
            persisted: false, jobId: jobId, jobBikeId: jobBikeId, tenantId: '')
        .copyWith(id: id);

/// Algo que quedó sin hacer en otra visita, puesto en este trabajo: la línea como
/// estaba, sin lo que le cambió entonces a la ficha de la bici. Lo que ya no se
/// vende ([product] nulo) va como texto libre.
MechanicJobItem jobLineAgain(
  MechanicJobItem line, {
  required String id,
  required String jobId,
  required Product? product,
  String? jobBikeId,
}) {
  final configuration = {...?line.serviceConfigurationData}
    ..remove(kPartChangeConfigurationKey);
  return MechanicJobItem(
    id: id,
    tenantId: '',
    jobId: jobId,
    jobBikeId: jobBikeId,
    productId: product?.id,
    serviceProductId: product?.isService == true ? product!.id : null,
    productName: line.productName,
    productSku: product?.sku ?? '',
    quantity: line.quantity,
    unitPrice: line.unitPrice,
    totalPrice: line.quantity * line.unitPrice,
    notes: line.notes,
    serviceConfigurationData:
        product == null || configuration.isEmpty ? null : configuration,
    itemType: product == null
        ? 'adhoc'
        : product.isService
            ? 'service'
            : 'product',
    location: line.location,
  );
}

const _keep = Object();

/// Una línea con otros datos. A diferencia de `copyWith`, aquí un nulo borra.
MechanicJobItem _line(
  MechanicJobItem item, {
  String? id,
  String? version,
  double? quantity,
  double? unitPrice,
  BikeMemoryLocation? location,
  Object? systemKey = _keep,
  Object? notes = _keep,
  Object? configuration = _keep,
}) {
  final count = quantity ?? item.quantity;
  final price = unitPrice ?? item.unitPrice;
  return MechanicJobItem(
    id: id ?? item.id,
    tenantId: item.tenantId,
    jobId: item.jobId,
    jobBikeId: item.jobBikeId,
    productId: item.productId,
    serviceProductId: item.serviceProductId,
    productName: item.productName,
    productSku: item.productSku,
    quantity: count,
    unitPrice: price,
    totalPrice: count * price,
    notes: identical(notes, _keep) ? item.notes : notes as String?,
    serviceConfigurationData: identical(configuration, _keep)
        ? item.serviceConfigurationData
        : configuration as Map<String, dynamic>?,
    itemType: item.itemType,
    systemKey:
        identical(systemKey, _keep) ? item.systemKey : systemKey as String?,
    componentSlotKey: item.componentSlotKey,
    location: location ?? item.location,
    interventionType: item.interventionType,
    createsLifecycle: item.createsLifecycle,
    createdAt: item.createdAt,
    version: version ?? item.version,
  );
}

/// Lo que hay ahora en la base ([theirs]) con lo que se cambió aquí ([mine]),
/// las dos cosas partiendo de lo que se había leído ([base]).
///
/// Cada cosa de una línea se junta por su lado: si aquí cambió el precio y otra
/// persona puso el lado, quedan los dos. Sobre lo mismo manda lo de la otra
/// persona, que ya está guardado, y en [lost] va el nombre de esa línea.
({List<MechanicJobItem> lines, List<String> lost}) mergeJobLines({
  required List<MechanicJobItem> base,
  required List<MechanicJobItem> mine,
  required List<MechanicJobItem> theirs,
}) {
  final before = {for (final line in base) line.id: line};
  final wanted = {for (final line in mine) line.id: line};
  final now = {for (final line in theirs) line.id};
  final lost = <String>[];
  MechanicJobItem? join(MechanicJobItem line) {
    final seen = before[line.id];
    final own = wanted[line.id];
    // La agregó otra persona.
    if (seen == null) return line;
    final changed = jobLineChanges(seen, line);
    if (own == null) {
      // Se quitó aquí, y nadie más la había tocado.
      final isSameThing = line.productId == seen.productId &&
          line.productName == seen.productName &&
          line.jobBikeId == seen.jobBikeId;
      if (changed.isEmpty && isSameThing) return null;
      lost.add(line.productName);
      return line;
    }
    final here = jobLineChanges(seen, own);
    if (here.any((it) => changed.contains(it) && !jobLineSame(it, own, line))) {
      lost.add(line.productName);
    }
    return jobLineTaking(here.difference(changed), from: own, line: line);
  }

  return (
    lines: [
      for (final line in theirs)
        if (join(line) case final joined?) joined,
      for (final line in mine)
        // Las que nacieron aquí. Una que otra persona quitó no vuelve.
        if (!before.containsKey(line.id) && !now.contains(line.id)) line,
    ],
    lost: [
      ...lost,
      for (final line in mine)
        if (before[line.id] case final seen?
            when !now.contains(line.id) &&
                jobLineChanges(seen, line).isNotEmpty)
          line.productName,
    ],
  );
}
