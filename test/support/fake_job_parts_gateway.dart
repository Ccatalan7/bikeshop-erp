import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';

/// Responde como `job_parts_v1` y sus comandos (20261218030000) sin una base. Todo
/// nombre, producto, proveedor y cifra es inventado.
class FakeJobPartsGateway implements JobPartsGateway {
  FakeJobPartsGateway([List<Map<String, Object?>>? jobs]) : jobs = jobs ?? [];

  List<Map<String, Object?>> jobs;
  List<String> moved = const [];
  Object? error;
  int loads = 0;

  /// `here volante {…}`, `tell job chat 2026-11-27 viernes 27`.
  final commands = <String>[];

  /// Cómo queda el trabajo después de una decisión.
  List<Map<String, Object?>>? after;

  @override
  Future<JobPartsRead?> load([List<String>? jobIds]) async {
    loads++;
    if (error case final error?) throw error;
    return JobPartsRead.fromMap({
      'mode': 'shadow',
      'moved': moved,
      'jobs': [
        for (final job in jobs)
          if (jobIds == null || jobIds.contains(job['job_id'])) job,
      ],
    });
  }

  @override
  Future<JobPartsRead?> decide(
    String partId,
    JobPartDecision decision,
    Map<String, Object?> details,
  ) async {
    commands.add('${decision.code} $partId $details');
    if (error case final error?) throw error;
    if (after case final after?) jobs = after;
    return load();
  }

  @override
  Future<void> tell(
    String jobId,
    String conversationId,
    String promisedOn,
    String dayText,
  ) async {
    commands.add('tell $jobId $conversationId $promisedOn $dayText');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, Object?> partsJob(
  String id, {
  String who = 'Marina',
  String number = 'PG-00001',
  List<Map<String, Object?>> parts = const [],
  bool unknown = false,
  List<Map<String, Object?>> lines = const [],
  Map<String, Object?>? told,
  bool reach = true,
  String? bike = 'Oxford Capital',
}) =>
    {
      'job_id': id,
      'number': number,
      'who': who,
      'bike': bike,
      if (reach) 'reach': 'cliente-$id',
      if (told != null) 'told': told,
      if (unknown) 'unknown': true,
      if (unknown) 'since': '2026-11-14T15:00:00Z',
      if (lines.isNotEmpty) 'lines': lines,
      'parts': parts,
    };

Map<String, Object?> jobPart(
  String id,
  String name, {
  String step = 'missing',
  String since = '2026-11-14T15:00:00Z',
  num quantity = 1,
  Map<String, Object?>? order,
  Map<String, Object?>? buy,
  Map<String, Object?>? left,
  String? instead,
  String? hereAt,
  bool said = false,
  bool byHand = false,
  bool inCatalog = true,
  String? short,
}) =>
    {
      'id': id,
      'version': 1,
      'name': name,
      ..._called(short ?? name.split(' ').first.toLowerCase()),
      'quantity': quantity,
      'since': since,
      'step': step,
      if (inCatalog) 'product': {'id': 'p-$id', 'sku': 'SKU-$id'},
      if (order != null) 'order': order,
      if (buy != null) 'buy': buy,
      if (left != null) 'left': left,
      if (instead != null) 'instead': instead,
      if (hereAt != null) 'here_at': hereAt,
      if (said) 'said': true,
      if (byHand) 'by_hand': true,
    };

/// Como nombra la base a cada pieza; vacío, si el nombre no dice qué es.
Map<String, Object?> _called(String short) => short.isEmpty
    ? const {}
    : {
        'short': short,
        'spoken':
            '${short.split(' ').first.endsWith('a') ? 'la' : 'el'} $short',
      };

Map<String, Object?> partBuy({
  String supplierId = 'norte',
  String supplier = 'Distribuidora Norte',
  num cost = 12970,
  int? fastest = 1,
  int? slowest = 5,
}) =>
    {
      'supplier_id': supplierId,
      'supplier': supplier,
      'cost': cost,
      'fastest': fastest,
      'slowest': slowest,
    };

Map<String, Object?> partOrder({
  String? id = 'pedido-1',
  String? ref = '4471',
  String supplier = 'Distribuidora Norte',
  String askedAt = '2026-11-25T14:00:00Z',
  String? shippedAt,
  String? arrivedAt,
  String? carrier,
  String? freight,
  String? purchaseId,
  bool byPerson = false,
  String? on,
  String? latest,
  int? lateDays,
  int? units,
  List<String>? others,
}) =>
    {
      'id': id,
      'ref': ref,
      'supplier_id': 'norte',
      'supplier': supplier,
      'asked_at': askedAt,
      'shipped_at': shippedAt,
      'arrived_at': arrivedAt,
      'carrier': carrier,
      'freight': freight,
      'purchase_id': purchaseId,
      if (byPerson) 'by_person': true,
      'on': on,
      'latest': latest ?? on,
      'late_days': lateDays,
      'units': units,
      'for': others,
    };
