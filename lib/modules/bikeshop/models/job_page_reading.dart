import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';
import '../services/bike_directory_entries.dart' show wheelSizeLabel;
import '../services/bike_type_review.dart' show bikeTypeLabel;
import '../services/job_line_approvals.dart';
import '../services/job_line_stock.dart';
import '../services/quick_review_service.dart' show QuickReviewTask;
import 'job_glance.dart';
import 'job_next_step.dart';
import 'job_parts.dart';
import 'job_parts_copy.dart';
import 'job_stage.dart';
import 'workshop_operation_metrics.dart';

// Un trabajo como lo lee su página (R-375). Junta lo que la tabla, «Hoy» y el
// chat ya leen cada uno por su lado y decide qué se dice de cada cosa, una sola
// vez. No lee nada: eso es de `JobPageController`.

/// Lo que se dice al lado de una línea: `Por pedir`, `En camino · llega el vie 2`.
typedef JobPageMark = ({String text, bool warns});

/// Una línea del trabajo con lo que la espera.
@immutable
class JobPageLine {
  const JobPageLine({required this.line, this.unit, this.marks = const []});

  final JobGlanceLine line;

  /// `$9.000 c/u`, si son varios.
  final String? unit;
  final List<JobPageMark> marks;

  String? get detail {
    final parts = [
      line.detail,
      ...line.answers.map(_answer).nonNulls,
      unit,
    ].nonNulls;
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// `Perforaciones: 36H` se lee `36H`: el servicio ya dice de qué se habla. A
  /// una de sí o no le queda la pregunta, y un no, no dice nada.
  static String? _answer(String given) {
    final at = given.indexOf(': ');
    if (at < 0) return given;
    final answer = given.substring(at + 2).trim();
    return switch (answer.toLowerCase()) {
      'sí' || 'si' => given.substring(0, at).replaceAll(RegExp('[¿?]'), ''),
      'no' || '' => null,
      _ => answer,
    };
  }
}

/// Las líneas de una bici.
@immutable
class JobPageGroup {
  const JobPageGroup({required this.bike, required this.lines, this.title});

  final JobGlanceBike bike;
  final List<JobPageLine> lines;

  /// Sólo si el trabajo lleva más de una.
  final String? title;
}

/// En qué queda la cuenta: lo de antes, chico, y el monto que importa hoy.
@immutable
class JobPageSum {
  const JobPageSum(this.label, this.amount, {this.before = const []});

  final String label;
  final double amount;
  final List<({String label, String amount})> before;
}

/// Una fila que se abre: qué es, en qué está y, adentro, el detalle.
typedef JobPageFact = ({String label, String value});

/// Algo que el cliente aceptó por el chat y todavía no está en las líneas.
typedef JobPageAccepted = ({String id, String title, String detail});

@immutable
class JobPageReading {
  const JobPageReading({
    required this.glance,
    required this.now,
    this.plan,
    this.approvals = JobLineApprovals.empty,
    this.stock = const {},
    this.parts,
    this.reviews = const [],
  });

  final JobGlance glance;
  final DateTime now;

  /// Nulo mientras no llega: lo demás se muestra igual.
  final JobNextPlan? plan;
  final JobLineApprovals approvals;
  final Map<String, JobLineStock> stock;
  final JobParts? parts;

  /// Lo que falta mirar de sus bicis.
  final List<QuickReviewTask> reviews;

  JobStage? get _stage => JobStage.fromCode(plan?.stage);

  /// Ya está hecha: lo que falta es cobrarla y entregarla.
  bool get isDone =>
      _stage == JobStage.readyForPickup || _stage == JobStage.closed;

  bool get _hasUsedItsParts {
    final invoice = plan?.facts.invoice;
    return isDone || (invoice != null && !invoice.isDraft);
  }

  // ── Las líneas ───────────────────────────────────────────────────────────

  List<JobPageGroup> get groups => [
        for (final bike in glance.bikes)
          JobPageGroup(
            bike: bike,
            title: glance.bikes.length < 2 ? null : bike.name ?? 'Otras cosas',
            lines: [for (final line in bike.lines) _line(line)],
          ),
      ];

  JobPageLine _line(JobGlanceLine line) => JobPageLine(
        line: line,
        unit: line.quantity == 1 || line.quantity <= 0
            ? null
            : '${jobStepMoney(line.amount / line.quantity)} c/u',
        marks: [
          // Ya pagado, o aceptado por otro lado, no espera un sí.
          if ((plan?.lacks('change') ?? false) &&
              (approvals.lines[line.id]?.status.awaitsApproval ?? false))
            (text: 'Por aprobar', warns: true),
          if (_waits(line) case final mark?) mark,
        ],
      );

  /// En qué va su repuesto o, si nadie lo espera, que no alcanza.
  JobPageMark? _waits(JobGlanceLine line) {
    if (isDone) return null;
    final part = parts?.waiting
        .where((part) => part.productId != null)
        .where((part) => part.productId == line.productId)
        .firstOrNull;
    if (part != null) return jobPagePartMark(part, now: now);
    // Con la factura puesta, lo suyo ya salió del estante.
    if (_hasUsedItsParts) return null;
    return switch (stock[line.id]) {
      final stock? => switch (jobLineStockLabel(stock, held: false)) {
          (:final label, warning: true) => (text: label, warns: true),
          _ => null,
        },
      null => null,
    };
  }

  // ── Cuánto ───────────────────────────────────────────────────────────────

  JobPageSum? get sum {
    final lines = glance.lines.toList();
    final added = lines.fold(0.0, (sum, line) => sum + line.amount);
    final plan = this.plan;
    final total =
        plan != null && plan.total >= 1 ? plan.total : added - glance.discount;
    if (lines.isEmpty && total < 1) return null;
    final off = added - total;
    final before = [
      // Las líneas y el total siempre cuadran a la vista.
      if (off >= 1) (label: 'Descuento', amount: '−${jobStepMoney(off)}'),
      if (off <= -1) (label: 'Ajuste', amount: jobStepMoney(-off)),
    ];
    if (plan == null) return JobPageSum('Total', total, before: before);
    if (plan.facts.coveredWarranty) {
      return JobPageSum('Garantía', 0, before: before);
    }
    if (plan.facts.isQuotation && !plan.hasApproval) {
      return JobPageSum('Presupuesto', total, before: before);
    }
    if (!isDone) return JobPageSum('Total', total, before: before);
    final paid = plan.facts.invoice?.paid ?? 0;
    if (plan.balance < 1) {
      return JobPageSum(paid >= 1 ? 'Pagado' : 'Total', total, before: before);
    }
    return JobPageSum('Por pagar', plan.balance, before: [
      ...before,
      if (paid >= 1) ...[
        (label: 'Total', amount: jobStepMoney(total)),
        (label: 'Pagó', amount: '−${jobStepMoney(paid)}'),
      ],
    ]);
  }

  /// Nulo si todavía no hay una factura que mirar.
  ({String value, bool warns, List<JobPageFact> facts})? get account {
    final plan = this.plan;
    final invoice = plan?.facts.invoice;
    if (plan == null || invoice == null) return null;
    final owes = plan.balance >= 1;
    return (
      value: invoice.isDraft
          ? 'Factura en borrador'
          : owes
              ? 'Debe ${jobStepMoney(plan.balance)}'
              : 'Pagada',
      warns: isDone && (owes || invoice.isDraft),
      facts: [
        (
          label: ['Factura', invoice.number].nonNulls.join(' '),
          value: jobStepMoney(invoice.total)
        ),
        (label: 'Pagado', value: jobStepMoney(invoice.paid)),
        if (owes) (label: 'Debe', value: jobStepMoney(plan.balance)),
        if (plan.facts.storage case final storage? when storage.charges)
          (
            label: 'Bodegaje · ${storage.days} días',
            value: jobStepMoney(storage.amount)
          ),
      ],
    );
  }

  // ── Lo que falta ─────────────────────────────────────────────────────────

  JobPageAccepted? get accepted => switch (plan?.accepted) {
        final extra? => (
            id: extra.id,
            title: _counted(extra.names),
            detail: [
              'Aceptó por el chat',
              if (extra.amount case final amount? when amount >= 1)
                '+${jobStepMoney(amount)}',
            ].join(' · '),
          ),
        null => null,
      };

  /// Dos veces lo mismo se cuenta: `Neumático 29 × 2,25 ×2`.
  static String _counted(List<String> names) {
    final times = <String, int>{};
    for (final name in names) {
      times.update(jobLineName(name), (n) => n + 1, ifAbsent: () => 1);
    }
    return [
      for (final MapEntry(key: name, value: n) in times.entries)
        n == 1 ? name : '$name ×$n',
    ].join(' + ');
  }

  /// Lo que falta para seguir, sin lo que el botón ya dice.
  List<String> get missing {
    final plan = this.plan;
    if (plan == null) return const [];
    final said = switch (plan.primary?.step) {
      JobStepCode.collect || JobStepCode.deliver => 'balance',
      JobStepCode.approve => 'approval',
      JobStepCode.askChange ||
      JobStepCode.notifyChange ||
      JobStepCode.approveChange =>
        'change',
      JobStepCode.evaluate => 'warranty',
      JobStepCode.prepareQuote => 'amount',
      _ => null,
    };
    return [
      for (final lack in plan.missing)
        if (lack.code != said && (isDone || lack.code != 'balance'))
          lack.code == 'part'
              ? [lack.label, _arrival].nonNulls.join(' · ')
              : lack.label,
    ];
  }

  /// `llega el vie 2`: cuándo está lo último que falta.
  String? get _arrival {
    final line = jobPartsLine(parts, now: now);
    return line == null || parts!.waiting.isEmpty ? null : line.state;
  }

  // ── Su diagnóstico, la bici y su historia ────────────────────────────────

  /// Las bicis del trabajo que no son una rueda suelta ni una cotización.
  Iterable<JobGlanceBike> get bikes =>
      glance.bikes.where((bike) => bike.bike != null);

  ({String value, bool warns})? get diagnosis {
    if (bikes.isEmpty) return null;
    final missing = reviews.fold(0, (sum, review) => sum + review.missing);
    if (missing > 0) {
      final total = reviews.fold(0, (sum, review) => sum + review.total);
      return (
        value: missing == total
            ? 'Sin revisar'
            : '${missing == 1 ? 'Falta' : 'Faltan'} $missing de $total',
        warns: !isDone,
      );
    }
    final at = [
      for (final bike in bikes)
        if (bike.reviewedAt case final at?) at,
    ];
    if (at.isEmpty) return (value: 'Sin revisar', warns: false);
    final last = at.reduce((a, b) => a.isAfter(b) ? a : b);
    return (value: 'Revisada ${jobPageDay(last, now: now)}', warns: false);
  }

  /// `MTB hardtail · Negro · Aro 29`, como en Bicicletas.
  static String bikeFacts(JobGlanceBike bike) {
    final known = bike.bike;
    if (known == null) return '';
    return [
      bikeTypeLabel(known),
      bike.color,
      wheelSizeLabel(known.wheelSize),
    ].nonNulls.join(' · ');
  }

  /// `hace 8 días`, desde que llegó.
  String? get age {
    final arrived = glance.arrivedAt;
    if (arrived == null) return null;
    return switch (jobPartDays(arrived, now: now)) {
      <= 0 => 'llegó hoy',
      1 => 'llegó ayer',
      final days => 'hace $days días',
    };
  }
}

/// Lo que pasó con el trabajo y cuándo, lo último primero. Lo que se dedujo no
/// pasó: es de las métricas.
List<JobPageFact> jobPageHistory(
  Iterable<JobStageEvent> events, {
  required DateTime now,
}) =>
    [
      for (final event in events)
        if (event.source != WorkshopTimeSource.inferred)
          if (_eventName(event) case final name?)
            (label: name, value: jobPageMoment(event.at, now: now)),
    ].reversed.toList();

String? _eventName(JobStageEvent event) => switch (event.kind) {
      'recibida' => 'Recibida',
      'comenzar' => 'Por comenzar',
      'presupuesto_enviado' => 'Presupuesto enviado',
      'aprobado' => switch (event.channel) {
          'in_person' => 'Aprobado en persona',
          'phone' => 'Aprobado por teléfono',
          'email' => 'Aprobado por correo',
          'whatsapp' ||
          'whatsapp_button' ||
          'whatsapp_text' =>
            'Aprobado por WhatsApp',
          _ => 'Aprobado',
        },
      'pausa' => 'En pausa',
      'inicio' => 'Empezó',
      'lista' => 'Terminado',
      'reabierta' => 'Volvió al taller',
      'entregada' => 'Entregado',
      'cerrada' => 'Cerrado',
      _ => null,
    };

/// `hoy`, `ayer`, `el vie 27`, `el 27 nov`.
String jobPageDay(DateTime at, {required DateTime now}) =>
    jobPartDays(at, now: now) == 1 ? 'ayer' : jobPartDay(at, now: now);

/// `ayer, 12:17`.
String jobPageMoment(DateTime at, {required DateTime now}) {
  final local = at.isUtc ? shopTime(at) : at;
  String two(int value) => value.toString().padLeft(2, '0');
  return '${jobPageDay(at, now: now)}, ${two(local.hour)}:${two(local.minute)}';
}

/// En qué va un repuesto, en lo que cabe al lado de su línea.
JobPageMark jobPagePartMark(JobPart part, {required DateTime now}) {
  final order = part.order;
  final late = order?.lateDays ?? 0;
  final when = late > 0
      ? 'atrasado $late ${late == 1 ? 'día' : 'días'}'
      : order?.on == null
          ? null
          : 'llega ${jobPartDay(order!.on!, now: now)}';
  return switch (part.step) {
    JobPartStep.missing => (text: 'Por pedir', warns: true),
    JobPartStep.ordered => (
        text: ['Pedido', when].nonNulls.join(' · '),
        warns: late > 0
      ),
    JobPartStep.coming => (
        text: ['En camino', when].nonNulls.join(' · '),
        warns: late > 0
      ),
    JobPartStep.arrived => (text: 'Llegó la caja', warns: false),
    JobPartStep.here => (text: 'Llegó', warns: false),
  };
}
