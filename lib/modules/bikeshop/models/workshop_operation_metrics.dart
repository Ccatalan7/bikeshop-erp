import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../shared/utils/shop_time.dart';

/// Las métricas de operación del taller (20261210081853), tal como las da la
/// base: los tramos de cada trabajo, el detalle de «Etapa» y los agregados de
/// la sección «Métricas del taller». La app no calcula ninguna hora: las
/// horas de taller abierto, los hitos y sus fuentes salen de la base
/// (`docs/architecture/metricas-de-operacion-del-taller.md`, sección 4).

/// De quién es una hora: del taller, del cliente o de los dos (cuando no se
/// sabe cuándo salió el presupuesto o cuándo decidió el cliente).
enum WorkshopTimeOwner {
  workshop('taller'),
  customer('cliente'),
  shared('ambos');

  const WorkshopTimeOwner(this.code);

  final String code;

  static WorkshopTimeOwner fromCode(Object? code) {
    for (final owner in values) {
      if (owner.code == code) return owner;
    }
    return WorkshopTimeOwner.shared;
  }
}

/// Un tramo del camino de una bici (`mechanic_job_tramos_internal_v1`).
enum WorkshopTramoKind {
  quoteResponse('respuesta', 'Respuesta'),
  decision('decision', 'Decisión'),
  withCustomer('con_cliente', 'Con el cliente'),
  unsplit('sin_repartir', 'Sin repartir'),
  toDiagnose('por_diagnosticar', 'Por diagnosticar'),
  quoteToSend('por_enviar', 'Por enviar presupuesto'),
  queue('cola', 'Cola'),
  inProgress('en_curso', 'En curso'),
  inWorkshop('en_taller', 'En el taller'),
  paused('pausa', 'Pausa'),
  toPickUp('por_retirar', 'Por retirar');

  const WorkshopTramoKind(this.code, this.label);

  final String code;
  final String label;

  static WorkshopTramoKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Medido (el botón en el momento) o inferido (una regla, como el «Comenzar»
/// marcado desde las 17:00 que empieza en la apertura siguiente).
enum WorkshopTimeSource {
  measured('medido'),
  inferred('inferido'),
  mark('marca');

  const WorkshopTimeSource(this.code);

  final String code;

  static WorkshopTimeSource fromCode(Object? code) {
    for (final source in values) {
      if (source.code == code) return source;
    }
    return WorkshopTimeSource.measured;
  }
}

/// El tramo en curso de un trabajo abierto (`workshop_job_tramos_v1`): lo que
/// dice la celda «Etapa» y la tarjeta del teléfono.
@immutable
class JobTramo {
  const JobTramo({
    required this.jobId,
    required this.kind,
    required this.owner,
    required this.since,
    required this.openHours,
    required this.source,
    required this.asOf,
    this.openUntil,
  });

  factory JobTramo.fromJson(Map<String, dynamic> json) {
    return JobTramo(
      jobId: json['job_id']?.toString() ?? '',
      kind: WorkshopTramoKind.fromCode(json['kind']) ??
          WorkshopTramoKind.inWorkshop,
      owner: WorkshopTimeOwner.fromCode(json['owner']),
      since: _date(json['since']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      openHours: _double(json['open_hours']) ?? 0,
      source: WorkshopTimeSource.fromCode(json['source']),
      asOf: _date(json['as_of']) ?? DateTime.now().toUtc(),
      openUntil: _date(json['open_until']),
    );
  }

  final String jobId;
  final WorkshopTramoKind kind;
  final WorkshopTimeOwner owner;
  final DateTime since;

  /// Las horas de taller abierto desde [since] hasta [asOf].
  final double openHours;
  final WorkshopTimeSource source;
  final DateTime asOf;

  /// El cierre del turno abierto en que se leyó: hasta esa hora el tramo
  /// suma al ritmo del reloj. Nulo si el taller estaba cerrado.
  final DateTime? openUntil;

  bool get isInferred => source == WorkshopTimeSource.inferred;

  /// Las horas de taller abierto a [now], sin volver a la base: después de
  /// leer, sólo corre lo que queda del turno abierto en curso.
  double hoursAt(DateTime now) {
    final until = openUntil;
    if (until == null || !now.isAfter(asOf)) return openHours;
    final end = now.isBefore(until) ? now : until;
    final extra = end.difference(asOf).inSeconds / 3600.0;
    return openHours + (extra > 0 ? extra : 0);
  }
}

/// Un hito del detalle de «Etapa».
@immutable
class JobStageEvent {
  const JobStageEvent({
    required this.kind,
    required this.at,
    required this.source,
    this.channel,
    this.origin,
    this.late = false,
    this.beforeDecision = false,
    this.inBatch = false,
  });

  factory JobStageEvent.fromJson(Map<String, dynamic> json) {
    return JobStageEvent(
      kind: json['kind']?.toString() ?? '',
      at: _date(json['at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      source: WorkshopTimeSource.fromCode(json['source']),
      channel: json['channel']?.toString(),
      origin: json['origin']?.toString(),
      late: json['late'] == true,
      beforeDecision: json['before_decision'] == true,
      inBatch: json['in_batch'] == true,
    );
  }

  /// recibida, comenzar, presupuesto_enviado, aprobado, pausa, inicio,
  /// lista, reabierta, entregada o cerrada.
  final String kind;
  final DateTime at;
  final WorkshopTimeSource source;
  final String? channel;

  /// De dónde salió el hito cuando hay más de una fuente: la aprobación del
  /// registro (`aprobacion`) o la anotada en el trabajo (`trabajo`); el
  /// inicio medido (`en_curso`) o estimado (`comenzar_tarde`).
  final String? origin;

  /// «Comenzar» marcado desde las 17:00.
  final bool late;

  /// «Comenzar» marcado antes del presupuesto o de la aprobación.
  final bool beforeDecision;

  /// «Lista» marcada en tanda: la misma persona terminó otro trabajo a menos
  /// de tres minutos.
  final bool inBatch;

  bool get isMark => kind == 'comenzar';
}

/// Un día que el taller cerró en medio de un tramo (un feriado).
@immutable
class WorkshopClosedDay {
  const WorkshopClosedDay({required this.day, required this.name});

  final DateTime day;
  final String name;
}

/// Un tramo del detalle de «Etapa», con sus horas de taller abierto.
@immutable
class JobStageSegment {
  const JobStageSegment({
    required this.kind,
    required this.owner,
    required this.startsAt,
    required this.endsAt,
    required this.ongoing,
    required this.source,
    required this.openHours,
    this.closedDays = const [],
  });

  factory JobStageSegment.fromJson(Map<String, dynamic> json) {
    final days = json['closed_days'];
    return JobStageSegment(
      kind: WorkshopTramoKind.fromCode(json['kind']) ??
          WorkshopTramoKind.inWorkshop,
      owner: WorkshopTimeOwner.fromCode(json['owner']),
      startsAt:
          _date(json['starts_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      endsAt: _date(json['ends_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      ongoing: json['ongoing'] == true,
      source: WorkshopTimeSource.fromCode(json['source']),
      openHours: _double(json['open_hours']) ?? 0,
      closedDays: [
        if (days is List)
          for (final raw in days)
            if (raw is Map && _day(raw['day']) != null)
              WorkshopClosedDay(
                day: _day(raw['day'])!,
                name: raw['name']?.toString() ?? '',
              ),
      ],
    );
  }

  final WorkshopTramoKind kind;
  final WorkshopTimeOwner owner;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool ongoing;
  final WorkshopTimeSource source;
  final double openHours;
  final List<WorkshopClosedDay> closedDays;
}

/// El detalle de «Etapa» de un trabajo (`workshop_job_stage_detail_v1`).
@immutable
class JobStageDetail {
  const JobStageDetail({
    required this.jobId,
    required this.jobNumber,
    required this.asOf,
    required this.openUntil,
    required this.statusCode,
    required this.statusName,
    required this.stageCode,
    required this.receivedAt,
    required this.calendarDays,
    required this.current,
    required this.events,
    required this.segments,
    required this.workshopHours,
    required this.customerHours,
    required this.sharedHours,
  });

  factory JobStageDetail.fromJson(Map<String, dynamic> json) {
    final current = json['current'];
    final totals = json['totals'] is Map
        ? Map<String, dynamic>.from(json['totals'] as Map)
        : const <String, dynamic>{};
    return JobStageDetail(
      jobId: json['job_id']?.toString() ?? '',
      jobNumber: json['job_number']?.toString(),
      asOf: _date(json['as_of']) ?? DateTime.now().toUtc(),
      openUntil: _date(json['open_until']),
      statusCode: json['status_code']?.toString(),
      statusName: json['status_name']?.toString(),
      stageCode: json['stage']?.toString(),
      receivedAt: _date(json['received_at']),
      calendarDays: _double(json['calendar_days']),
      current: current is Map
          ? JobStageSegment.fromJson(Map<String, dynamic>.from(current))
          : null,
      events: [
        if (json['events'] is List)
          for (final raw in json['events'] as List)
            if (raw is Map)
              JobStageEvent.fromJson(Map<String, dynamic>.from(raw)),
      ],
      segments: [
        if (json['segments'] is List)
          for (final raw in json['segments'] as List)
            if (raw is Map)
              JobStageSegment.fromJson(Map<String, dynamic>.from(raw)),
      ],
      workshopHours: _double(totals['taller']) ?? 0,
      customerHours: _double(totals['cliente']) ?? 0,
      sharedHours: _double(totals['ambos']) ?? 0,
    );
  }

  final String jobId;
  final String? jobNumber;
  final DateTime asOf;
  final DateTime? openUntil;
  final String? statusCode;
  final String? statusName;
  final String? stageCode;
  final DateTime? receivedAt;
  final double? calendarDays;

  /// El tramo en curso; nulo en un trabajo cerrado.
  final JobStageSegment? current;
  final List<JobStageEvent> events;
  final List<JobStageSegment> segments;
  final double workshopHours;
  final double customerHours;
  final double sharedHours;

  /// Un presupuesto enviado parte la espera entre el taller y el cliente.
  bool get splitsOwners => segments.any(
        (segment) =>
            segment.kind == WorkshopTramoKind.quoteResponse ||
            segment.kind == WorkshopTramoKind.decision ||
            segment.kind == WorkshopTramoKind.withCustomer,
      );
}

/// La mediana y la mitad central de un tramo, en horas de taller abierto.
@immutable
class WorkshopDistribution {
  const WorkshopDistribution({
    required this.n,
    this.median,
    this.p25,
    this.p75,
  });

  factory WorkshopDistribution.fromJson(Object? raw) {
    final json = raw is Map ? raw : const {};
    return WorkshopDistribution(
      n: _int(json['n']) ?? 0,
      median: _double(json['median']),
      p25: _double(json['p25']),
      p75: _double(json['p75']),
    );
  }

  static const empty = WorkshopDistribution(n: 0);

  final int n;
  final double? median;
  final double? p25;
  final double? p75;
}

@immutable
class WorkshopWeekCount {
  const WorkshopWeekCount({
    required this.week,
    required this.count,
    required this.partial,
  });

  final DateTime week;
  final int count;

  /// La semana no entra entera en la ventana: la primera o la que va.
  final bool partial;
}

@immutable
class WorkshopQuoteWeek {
  const WorkshopQuoteWeek({
    required this.week,
    required this.sent,
    required this.approved,
    required this.partial,
  });

  final DateTime week;

  /// Los presupuestos enviados esa semana.
  final int sent;

  /// Cuántos de esos se aprobaron, cuando sea.
  final int approved;
  final bool partial;
}

@immutable
class WorkshopBin {
  const WorkshopBin({required this.key, required this.count});

  final String key;
  final int count;
}

/// Un turno de la semana del taller (`business_hours_json`).
@immutable
class WorkshopWeekHours {
  const WorkshopWeekHours({
    required this.dow,
    required this.opens,
    required this.closes,
  });

  /// 0 es domingo, como en la base.
  final int dow;
  final String opens;
  final String closes;
}

/// Los agregados de la sección «Métricas del taller»
/// (`workshop_operation_metrics_v1`).
@immutable
class WorkshopOperationMetrics {
  const WorkshopOperationMetrics({
    required this.asOf,
    required this.from,
    required this.to,
    required this.registrySince,
    required this.quotesSince,
    required this.dayHours,
    required this.weekHours,
    required this.path,
    required this.leadCount,
    required this.leadMedianOpenHours,
    required this.leadMedianDays,
    required this.deliveryWeeks,
    required this.deliveryAverage,
    required this.completeDeliveryWeeks,
    required this.stayCount,
    required this.stayMedianDays,
    required this.stayP90Days,
    required this.stayBins,
    required this.quotesSent,
    required this.quotesApproved,
    required this.quotesRejected,
    required this.quotesWaiting,
    required this.quoteWeeks,
    required this.quoteResponseCount,
    required this.quoteResponseMedian,
    required this.quotesSameDay,
    required this.quoteResponseBins,
    required this.coverage,
  });

  factory WorkshopOperationMetrics.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> map(Object? raw) =>
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};

    final path = map(json['path']);
    final lead = map(json['lead']);
    final deliveries = map(json['deliveries']);
    final stay = map(json['stay']);
    final quotes = map(json['quotes']);
    final response = map(json['quote_response']);

    List<WorkshopBin> bins(Object? raw) => [
          if (raw is List)
            for (final bin in raw)
              if (bin is Map)
                WorkshopBin(
                  key: bin['key']?.toString() ?? '',
                  count: _int(bin['count']) ?? 0,
                ),
        ];

    return WorkshopOperationMetrics(
      asOf: _date(json['as_of']) ?? DateTime.now().toUtc(),
      from: _day(json['from']),
      to: _day(json['to']),
      registrySince: _day(json['registry_since']),
      quotesSince: _day(json['quotes_since']),
      dayHours: _double(json['day_hours']) ?? 8.5,
      weekHours: [
        if (json['week_hours'] is List)
          for (final raw in json['week_hours'] as List)
            if (raw is Map)
              WorkshopWeekHours(
                dow: _int(raw['dow']) ?? 0,
                opens: raw['opens']?.toString() ?? '',
                closes: raw['closes']?.toString() ?? '',
              ),
      ],
      path: {
        for (final entry in path.entries)
          entry.key: WorkshopDistribution.fromJson(entry.value),
      },
      leadCount: _int(lead['n']) ?? 0,
      leadMedianOpenHours: _double(lead['median_open_hours']),
      leadMedianDays: _double(lead['median_days']),
      deliveryWeeks: [
        if (deliveries['weeks'] is List)
          for (final raw in deliveries['weeks'] as List)
            if (raw is Map && _day(raw['week']) != null)
              WorkshopWeekCount(
                week: _day(raw['week'])!,
                count: _int(raw['count']) ?? 0,
                partial: raw['partial'] == true,
              ),
      ],
      deliveryAverage: _double(deliveries['average']),
      completeDeliveryWeeks: _int(deliveries['complete_weeks']) ?? 0,
      stayCount: _int(stay['n']) ?? 0,
      stayMedianDays: _double(stay['median_days']),
      stayP90Days: _double(stay['p90_days']),
      stayBins: bins(stay['bins']),
      quotesSent: _int(quotes['sent']) ?? 0,
      quotesApproved: _int(quotes['approved']) ?? 0,
      quotesRejected: _int(quotes['rejected']) ?? 0,
      quotesWaiting: _int(quotes['waiting']) ?? 0,
      quoteWeeks: [
        if (quotes['weeks'] is List)
          for (final raw in quotes['weeks'] as List)
            if (raw is Map && _day(raw['week']) != null)
              WorkshopQuoteWeek(
                week: _day(raw['week'])!,
                sent: _int(raw['sent']) ?? 0,
                approved: _int(raw['approved']) ?? 0,
                partial: raw['partial'] == true,
              ),
      ],
      quoteResponseCount: _int(response['n']) ?? 0,
      quoteResponseMedian: _double(response['median']),
      quotesSameDay: _int(response['same_day']) ?? 0,
      quoteResponseBins: bins(response['bins']),
      coverage: WorkshopMilestoneCoverage.fromJson(map(json['coverage'])),
    );
  }

  final DateTime asOf;
  final DateTime? from;
  final DateTime? to;

  /// Desde cuándo el taller registra cada cambio de estado.
  final DateTime? registrySince;

  /// Desde cuándo el aviso del presupuesto guarda su envío.
  final DateTime? quotesSince;

  /// Lo que abre un día de semana: la medida de «un día» de taller.
  final double dayHours;
  final List<WorkshopWeekHours> weekHours;

  /// respuesta, decision, cola, paso, retiro y lista.
  final Map<String, WorkshopDistribution> path;
  final int leadCount;
  final double? leadMedianOpenHours;
  final double? leadMedianDays;
  final List<WorkshopWeekCount> deliveryWeeks;
  final double? deliveryAverage;
  final int completeDeliveryWeeks;
  final int stayCount;
  final double? stayMedianDays;
  final double? stayP90Days;
  final List<WorkshopBin> stayBins;
  final int quotesSent;
  final int quotesApproved;
  final int quotesRejected;
  final int quotesWaiting;
  final List<WorkshopQuoteWeek> quoteWeeks;
  final int quoteResponseCount;
  final double? quoteResponseMedian;
  final int quotesSameDay;
  final List<WorkshopBin> quoteResponseBins;
  final WorkshopMilestoneCoverage coverage;

  WorkshopDistribution segment(String key) =>
      path[key] ?? WorkshopDistribution.empty;

  int get quotesDecided => quotesApproved + quotesRejected;
}

/// De dónde sale cada hito, con cuántos trabajos.
@immutable
class WorkshopMilestoneCoverage {
  const WorkshopMilestoneCoverage({
    required this.received,
    required this.quotesSent,
    required this.approvalsTotal,
    required this.approvalsKnown,
    required this.approvalsWithChannel,
    required this.approvalStamps,
    required this.readyJobs,
    required this.startsMeasured,
    required this.startsEstimated,
    required this.startsInvented,
    required this.delivered,
    required this.deliveredWithReady,
    required this.readyInBatch,
    required this.laborHours,
  });

  factory WorkshopMilestoneCoverage.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> map(Object? raw) =>
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final approvals = map(json['approvals']);
    final start = map(json['start']);
    final ready = map(json['ready']);
    return WorkshopMilestoneCoverage(
      received: _int(json['received']) ?? 0,
      quotesSent: _int(json['quotes_sent']) ?? 0,
      approvalsTotal: _int(approvals['total']) ?? 0,
      approvalsKnown: _int(approvals['known']) ?? 0,
      approvalsWithChannel: _int(approvals['with_channel']) ?? 0,
      approvalStamps: _int(approvals['stamps']) ?? 0,
      readyJobs: _int(start['ready']) ?? 0,
      startsMeasured: _int(start['measured']) ?? 0,
      startsEstimated: _int(start['estimated']) ?? 0,
      startsInvented: _int(start['invented']) ?? 0,
      delivered: _int(ready['delivered']) ?? 0,
      deliveredWithReady: _int(ready['delivered_with_ready']) ?? 0,
      readyInBatch: _int(ready['in_batch']) ?? 0,
      laborHours: _int(json['labor_hours']) ?? 0,
    );
  }

  final int received;
  final int quotesSent;
  final int approvalsTotal;
  final int approvalsKnown;
  final int approvalsWithChannel;
  final int approvalStamps;
  final int readyJobs;
  final int startsMeasured;
  final int startsEstimated;
  final int startsInvented;
  final int delivered;
  final int deliveredWithReady;
  final int readyInBatch;
  final int laborHours;
}

// ---------------------------------------------------------------------------
// Cómo se escriben las cifras: horas de taller, días y fechas del taller.
// ---------------------------------------------------------------------------

final NumberFormat _oneDecimal = NumberFormat('#,##0.0', 'es_CL');
final NumberFormat _whole = NumberFormat('#,##0', 'es_CL');

/// «12,7 h» bajo 100 horas; «207 h» o «1.551 h» desde ahí.
String formatOpenHours(double? hours) {
  if (hours == null) return '—';
  final value = hours < 0 ? 0.0 : hours;
  if (value >= 100) return '${_whole.format(value.round())} h';
  return '${_oneDecimal.format(value)} h';
}

/// «4,0 días»; «1,0 día» en singular.
String formatDays(double? days) {
  if (days == null) return '—';
  final text = _oneDecimal.format(days < 0 ? 0 : days);
  return days >= 0.95 && days < 1.05 ? '$text día' : '$text días';
}

/// Un porcentaje entero: «83 %».
String formatPercent(int part, int whole) {
  if (whole <= 0) return '—';
  return '${(100 * part / whole).round()} %';
}

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];
const _monthNames = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

String _two(int value) => value.toString().padLeft(2, '0');

/// «vie 4-dic 14:27», en la hora del taller.
String formatShopMoment(DateTime value) {
  final local = shopTime(value);
  return '${_weekdays[local.weekday - 1]} ${local.day}-${_months[local.month - 1]} '
      '${_two(local.hour)}:${_two(local.minute)}';
}

/// «jue 10-dic, 03:30», en la hora del taller.
String formatShopAsOf(DateTime value) {
  final local = shopTime(value);
  return '${_weekdays[local.weekday - 1]} ${local.day}-${_months[local.month - 1]}, '
      '${_two(local.hour)}:${_two(local.minute)}';
}

/// «12 oct»: una fecha del taller (sin hora).
String formatShopDay(DateTime day) => '${day.day} ${_months[day.month - 1]}';

/// «5-nov»: una fecha del taller en una frase corta.
String formatShopDayShort(DateTime day) =>
    '${day.day}-${_months[day.month - 1]}';

/// «agosto»: el mes de una fecha.
String formatMonthName(DateTime day) => _monthNames[day.month - 1];

/// «lun–vie 10:30–19:00 · sáb 10:30–15:30»: la semana del taller, juntando
/// los días seguidos con el mismo horario.
String formatWeekHours(List<WorkshopWeekHours> week) {
  if (week.isEmpty) return 'sin horario';
  String hhmm(String value) =>
      value.length >= 5 ? value.substring(0, 5) : value;
  // De lunes (1) a domingo (0).
  final ordered = [...week]..sort((a, b) {
      int key(int dow) => dow == 0 ? 7 : dow;
      final byDay = key(a.dow).compareTo(key(b.dow));
      return byDay != 0 ? byDay : a.opens.compareTo(b.opens);
    });
  final groups = <({int first, int last, String hours})>[];
  for (final shift in ordered) {
    final day = shift.dow == 0 ? 7 : shift.dow;
    final hours = '${hhmm(shift.opens)}–${hhmm(shift.closes)}';
    if (groups.isNotEmpty &&
        groups.last.hours == hours &&
        groups.last.last == day - 1) {
      groups[groups.length - 1] =
          (first: groups.last.first, last: day, hours: hours);
    } else {
      groups.add((first: day, last: day, hours: hours));
    }
  }
  String name(int day) => _weekdays[day - 1];
  return groups
      .map((group) => group.first == group.last
          ? '${name(group.first)} ${group.hours}'
          : '${name(group.first)}–${name(group.last)} ${group.hours}')
      .join(' · ');
}

// ---------------------------------------------------------------------------

DateTime? _date(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toUtc();
  return DateTime.tryParse(raw.toString())?.toUtc();
}

/// Una fecha del taller («2026-12-07»), sin zona.
DateTime? _day(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString();
  if (text.length < 10) return null;
  final parsed = DateTime.tryParse(text.substring(0, 10));
  return parsed == null
      ? null
      : DateTime(parsed.year, parsed.month, parsed.day);
}

double? _double(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  return double.tryParse(raw.toString());
}

int? _int(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  return int.tryParse(raw.toString());
}
