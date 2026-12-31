import 'dart:async';
import 'dart:math';

import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_edits.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_save.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_lines_editor.dart';
import 'package:vinabike_erp/shared/models/product.dart';

typedef _Sent = ({
  List<MechanicJobItem> seen,
  List<MechanicJobItem> lines,
  Set<String> added
});

/// Las líneas de un trabajo en una base de mentira, con las reglas de
/// `save_mechanic_job_lines_v1`: recibe el trabajo entero, rechaza lo que otra
/// persona cambió y le pone id y versión a cada línea.
class FakeJobLinesGateway extends JobLinesGateway {
  FakeJobLinesGateway([Iterable<MechanicJobItem> lines = const []]) {
    for (final line in lines) {
      rows.add(_stamped(line, line.id!));
    }
  }

  /// Lo que tiene la base.
  final rows = <MechanicJobItem>[];

  /// Lo que se mandó, en orden. Lo rechazado también.
  final saves = <List<MechanicJobItem>>[];
  final searches = <String>[];

  /// Las que salieron y esperan, por la llave con que vuelven: las que no quiso
  /// y las que se dejaron para después.
  final declined = <String, MechanicJobItem>{};

  /// Las que se dejaron juntas, en orden.
  final left = <List<String>>[];

  /// Las que volvieron: para la base son nuevas.
  final returned = <String>[];

  /// Los productos que se leyeron para ponerlos.
  final products = <String>[];
  Completer<void>? holdProduct;

  /// Mientras no se complete, los guardados no contestan.
  Completer<void>? hold;

  /// Lo que contesta cada guardado antes de escribir.
  final errors = <Object>[];

  /// No hay respuesta: queda en la bandeja del equipo.
  bool isOffline = false;
  final _waiting = <String, _Sent>{};

  /// Cuántos comandos llegaron a estar en camino a la vez.
  int mostAtOnce = 0;
  int _onTheWay = 0;

  JobLineProducts known = const JobLineProducts();
  Completer<void>? holdKnown;
  List<Product> catalog = const [];
  bool hasOldPending = false;
  int _count = 0;

  MechanicJobItem row(String id) => rows.singleWhere((row) => row.id == id);

  MechanicJobItem _stamped(MechanicJobItem line, String id) =>
      jobLineSeen(line, id: id, version: 'v${++_count}');

  /// Otra persona cambia una línea en otro equipo.
  void touch(String id, MechanicJobItem Function(MechanicJobItem line) change) {
    final at = rows.indexWhere((row) => row.id == id);
    rows[at] = _stamped(change(rows[at]), id);
  }

  Future<T> _arrives<T>(FutureOr<T> Function() write) async {
    mostAtOnce = max(mostAtOnce, ++_onTheWay);
    try {
      if (hold case final hold?) await hold.future;
      if (errors.isNotEmpty) throw errors.removeAt(0);
      return await write();
    } finally {
      _onTheWay--;
    }
  }

  void insert(MechanicJobItem line) => rows.add(_stamped(line, line.id!));
  void delete(String id) => rows.removeWhere((row) => row.id == id);

  @override
  Future<List<MechanicJobItem>> read(String jobId) async => [...rows];

  @override
  Future<JobLineSaveResult> save({
    required String operationKey,
    required String jobId,
    required List<MechanicJobItem> seen,
    required List<MechanicJobItem> lines,
    required Set<String> added,
  }) {
    saves.add(lines);
    final sent = (seen: seen, lines: lines, added: added);
    return _arrives(() {
      if (isOffline) {
        _waiting[operationKey] = sent;
        throw const JobLineSavePendingException();
      }
      return _write(sent);
    });
  }

  @override
  Future<JobLineSaveResult?> settle(String operationKey,
      {required String jobId}) async {
    if (isOffline) throw const JobLineSavePendingException();
    final sent = _waiting.remove(operationKey);
    return sent == null ? null : _write(sent);
  }

  @override
  Future<bool> resume(String jobId) async => hasOldPending;

  JobLineSaveResult _write(_Sent sent) {
    final seen = {for (final line in sent.seen) line.id: line.version};
    final clashes = [
      for (final row in rows)
        if (!seen.containsKey(row.id))
          (lineId: row.id!, reason: 'added')
        else if (seen[row.id] != row.version)
          (lineId: row.id!, reason: 'changed'),
      for (final id in seen.keys)
        if (!rows.any((row) => row.id == id)) (lineId: id!, reason: 'removed'),
    ];
    if (clashes.isNotEmpty) throw JobLinesChangedException(clashes);
    final written = <MechanicJobItem>[];
    final saved = <SavedJobLine>[];
    for (final line in sent.lines) {
      final before = rows.where((row) => row.id == line.id).firstOrNull;
      final now = sent.added.contains(line.id)
          ? _stamped(line, 'db-${++_count}')
          : before != null && jobLineChanges(before, line).isEmpty
              ? before
              : _stamped(line, line.id!);
      written.add(now);
      saved.add(
          SavedJobLine(id: now.id!, clientKey: line.id, version: now.version!));
    }
    rows
      ..clear()
      ..addAll(written);
    return JobLineSaveResult(
      operationId: 'op-${++_count}',
      replayed: false,
      lines: saved,
      bikeFacts: const {},
    );
  }

  @override
  Future<String?> decline(String lineId, {required String operationKey}) =>
      _arrives(() {
        final id = 'no-${++_count}';
        declined[id] = row(lineId);
        delete(lineId);
        return id;
      });

  @override
  Future<Map<String, String>> leave(String jobId, List<String> lineIds,
          {required String operationKey}) =>
      _arrives(() {
        left.add(lineIds);
        return {
          for (final id in lineIds)
            id: () {
              final gone = 'no-${++_count}';
              declined[gone] = row(id);
              delete(id);
              return gone;
            }(),
        };
      });

  @override
  Future<void> restore(String declinedId, {required String operationKey}) =>
      _arrives(() {
        final line = declined.remove(declinedId)!;
        returned.add(line.id!);
        insert(line);
      });

  @override
  Future<Product?> product(String id) async {
    products.add(id);
    if (holdProduct case final hold?) await hold.future;
    return catalog.where((product) => product.id == id).firstOrNull;
  }

  @override
  Future<JobLineProducts> about(Iterable<MechanicJobItem> lines) async {
    if (holdKnown case final hold?) await hold.future;
    return known;
  }

  @override
  Future<List<Product>> search(String text, {required bool onlyParts}) async {
    searches.add(text);
    if (errors.isNotEmpty) throw errors.removeAt(0);
    return [
      for (final product in catalog)
        if ((product.name.toLowerCase().contains(text.toLowerCase()) ||
                product.matchesCode(text)) &&
            !(onlyParts && product.isService))
          product,
    ];
  }
}

MechanicJobItem jobLine(
  String id, {
  String? name,
  double quantity = 1,
  double price = 1000,
  bool isService = false,
  String? productId,
  String? bikeId = 'b-1',
  BikeMemoryLocation side = BikeMemoryLocation.none,
  String? notes,
  Map<String, dynamic>? answers,
  String? system,
}) =>
    MechanicJobItem(
      id: id,
      tenantId: 't-1',
      jobId: 'j-1',
      jobBikeId: bikeId,
      productId: isService ? null : productId,
      serviceProductId: isService ? productId ?? 's-$id' : null,
      productName: name ?? id,
      quantity: quantity,
      unitPrice: price,
      totalPrice: quantity * price,
      itemType: isService
          ? 'service'
          : productId == null
              ? 'adhoc'
              : 'product',
      location: side,
      notes: notes,
      serviceConfigurationData: answers,
      systemKey: system,
    );
