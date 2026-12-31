import '../services/database_service.dart';

/// Lo que el Inicio pone arriba, leído de `home_queues_v1` con una sola regla
/// (20261218073000): por retirar, detenidos, por aprobar, esperando repuesto y
/// lo que está en el taller por antigüedad.
class HomeQueues {
  const HomeQueues({
    required this.today,
    required this.pickup,
    required this.toCollect,
    required this.stalled,
    required this.stalledAfterDays,
    required this.approval,
    required this.approvalAmount,
    required this.parts,
    required this.inShopCount,
    required this.inShopAges,
  });

  /// El día del taller en que se leyó.
  final DateTime? today;
  final List<HomeQueueJob> pickup;

  /// Lo que falta cobrar de lo terminado.
  final double toCollect;
  final List<HomeQueueJob> stalled;

  /// Desde cuántos días en la misma etapa un trabajo está detenido.
  final int stalledAfterDays;
  final List<HomeQueueJob> approval;
  final double approvalAmount;
  final List<HomeQueueJob> parts;
  final int inShopCount;
  final List<HomeAgeBucket> inShopAges;

  factory HomeQueues.fromJson(Map<String, dynamic> json) {
    final pickup = _map(json['pickup']);
    final stalled = _map(json['stalled']);
    final approval = _map(json['approval']);
    final parts = _map(json['parts']);
    final inShop = _map(json['in_shop']);
    List<HomeQueueJob> jobs(Map<String, dynamic> queue) => [
          for (final row in _list(queue['jobs']))
            HomeQueueJob.fromJson(_map(row)),
        ];
    return HomeQueues(
      today: _date(json['today']),
      pickup: jobs(pickup),
      toCollect: _number(pickup['to_collect']),
      stalled: jobs(stalled),
      stalledAfterDays: _integer(stalled['after_days'], fallback: 7),
      approval: jobs(approval),
      approvalAmount: _number(approval['amount']),
      parts: jobs(parts),
      inShopCount: _integer(inShop['count']),
      inShopAges: [
        for (final row in _list(inShop['ages']))
          HomeAgeBucket.fromJson(_map(row)),
      ],
    );
  }
}

/// Un trabajo de una de las filas de la franja.
class HomeQueueJob {
  const HomeQueueJob({
    required this.jobId,
    required this.number,
    required this.bike,
    required this.since,
    required this.days,
    this.amount,
    this.stage,
    this.validUntil,
    this.parts = const [],
  });

  final String jobId;
  final String number;
  final String? bike;

  /// Desde cuándo está en esa fila: terminado, en la etapa, esperando el sí o
  /// necesitando la pieza.
  final DateTime? since;
  final int days;

  /// Lo que falta cobrar (por retirar) o el presupuesto (por aprobar).
  final double? amount;

  /// La etapa en que se detuvo.
  final String? stage;
  final DateTime? validUntil;
  final List<HomeWaitingPart> parts;

  factory HomeQueueJob.fromJson(Map<String, dynamic> json) {
    final amount = json['to_collect'] ?? json['amount'];
    return HomeQueueJob(
      jobId: json['job_id']?.toString() ?? '',
      number: json['number']?.toString() ?? '',
      bike: _text(json['bike']),
      since: _date(json['since']),
      days: _integer(json['days']),
      amount: amount == null ? null : _number(amount),
      stage: _text(json['stage']),
      validUntil: _date(json['valid_until']),
      parts: [
        for (final row in _list(json['parts']))
          HomeWaitingPart.fromJson(_map(row)),
      ],
    );
  }
}

/// En qué va un repuesto que espera un trabajo (`job-parts-contract.md`).
enum HomePartStep { missing, ordered, coming, arrived }

class HomeWaitingPart {
  const HomeWaitingPart({
    required this.name,
    required this.short,
    required this.step,
    this.supplier,
    this.askedAt,
    this.on,
    this.latest,
    this.lateDays,
    this.heard = false,
  });

  final String name;
  final String? short;
  final HomePartStep step;

  /// Sin pedir, pero el taller le dijo al cliente que ya lo pidió: falta
  /// confirmarlo (20261231710000).
  final bool heard;
  final String? supplier;
  final DateTime? askedAt;

  /// El día en que debiera llegar.
  final DateTime? on;

  /// Lo más que ha demorado: la fecha que se le promete a un cliente.
  final DateTime? latest;
  final int? lateDays;

  factory HomeWaitingPart.fromJson(Map<String, dynamic> json) {
    return HomeWaitingPart(
      name: _text(json['name']) ?? 'Repuesto',
      short: _text(json['short']),
      step: switch (json['step']?.toString()) {
        'ordered' => HomePartStep.ordered,
        'coming' => HomePartStep.coming,
        'arrived' => HomePartStep.arrived,
        _ => HomePartStep.missing,
      },
      supplier: _text(json['supplier']),
      askedAt: _instant(json['asked_at']),
      on: _date(json['on']),
      latest: _date(json['latest']),
      lateDays: json['late_days'] == null ? null : _integer(json['late_days']),
      heard: json['heard'] == true,
    );
  }
}

class HomeAgeBucket {
  const HomeAgeBucket({required this.label, required this.count});

  final String label;
  final int count;

  factory HomeAgeBucket.fromJson(Map<String, dynamic> json) {
    return HomeAgeBucket(
      label: json['label']?.toString() ?? '',
      count: _integer(json['count']),
    );
  }
}

class HomeQueuesService {
  const HomeQueuesService(this._database);

  final DatabaseService _database;

  Future<HomeQueues> load() async {
    final result = await _database.rpc('home_queues_v1');
    if (result is! Map) {
      throw const FormatException('home_queues_v1 no devolvió un objeto.');
    }
    return HomeQueues.fromJson(_map(result));
  }
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const <String, dynamic>{};
}

List<dynamic> _list(Object? value) => value is List ? value : const [];

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

double _number(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

int _integer(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

/// Una fecha del taller («2026-12-14»), sin hora ni zona.
DateTime? _date(Object? value) {
  final text = value?.toString();
  if (text == null || text.length < 10) return null;
  final parsed = DateTime.tryParse(text.substring(0, 10));
  return parsed == null
      ? null
      : DateTime(parsed.year, parsed.month, parsed.day);
}

DateTime? _instant(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toUtc();
