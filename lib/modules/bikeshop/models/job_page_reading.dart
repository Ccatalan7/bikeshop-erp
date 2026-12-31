import 'package:flutter/foundation.dart';

import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../../../shared/utils/shop_time.dart';
import '../config/service_answer_copy.dart' show shortServiceAnswers;
import '../services/bike_directory_entries.dart' show wheelSizeLabel;
import '../services/bike_pending_work.dart';
import '../services/bike_type_review.dart' show bikeTypeLabel;
import '../services/job_line_approvals.dart';
import '../services/job_line_edits.dart' show JobLineSide;
import '../services/job_line_stock.dart';
import '../services/job_lines_editor.dart' show JobPick, JobWaitingLine;
import '../services/mechanic_job_form_persistence_policy.dart'
    show isPostedSalesInvoiceStatus;
import '../services/quick_review_service.dart' show QuickReviewTask;
import 'job_glance.dart';
import 'job_next_step.dart';
import 'job_parts.dart';
import 'job_parts_copy.dart';
import 'job_quote_works.dart';
import 'job_stage.dart';
import 'workshop_operation_metrics.dart';

// Un trabajo como lo lee su página (R-375). Junta lo que la tabla, «Hoy» y el
// chat ya leen cada uno por su lado y decide qué se dice de cada cosa, una sola
// vez. No lee nada: eso es de `JobPageController`.

/// Lo que se dice al lado de una línea: `Por pedir`, `En camino · llega el vie 2`.
typedef JobPageMark = ({String text, bool warns});

/// Una fila de la lista de trabajo.
sealed class JobPageItem {
  const JobPageItem();
}

/// Una línea del trabajo con lo que la espera.
@immutable
class JobPageLine extends JobPageItem {
  const JobPageLine({
    required this.line,
    this.unit,
    this.why,
    this.marks = const [],
    this.isIn,
    this.waiting,
  });

  final JobGlanceLine line;

  /// `$9.000 c/u`, si son varios.
  final String? unit;

  /// Lo que se vio en el diagnóstico: `Muy gastada`.
  final String? why;
  final List<JobPageMark> marks;

  /// Su casilla en el presupuesto. Nulo si no hay nada que elegir.
  final bool? isIn;

  /// Salió del presupuesto y espera.
  final JobWaitingLine? waiting;

  /// Lo que se vio va después del lado: `Atrás · Frena poco · con piola nueva`.
  String? get detail {
    final answers = shortServiceAnswers(line.answers, options: line.options);
    final isSaid =
        why == null || [line.note, ...answers].nonNulls.any(_saysWhy);
    return _sentence([
      line.side,
      if (!isSaid) why,
      line.note,
      ...answers,
      unit,
    ]);
  }

  /// «Piola dura» ya está en «piolas y fundas duras».
  bool _saysWhy(String text) {
    final words = foldSearchText(text).split(' ');
    return foldSearchText(why!).split(' ').every((word) {
      final root = word.replaceFirst(RegExp(r's$'), '');
      return words.any((one) => one.startsWith(root));
    });
  }
}

/// `Atrás · Frena poco`. Nulo si no hay nada que decir.
String? _sentence(List<String?> parts) {
  final said = parts.nonNulls.where((part) => part.isNotEmpty).join(' · ');
  return said.isEmpty ? null : '${said[0].toUpperCase()}${said.substring(1)}';
}

/// Algo que pidió el cliente o el diagnóstico y nadie agregó.
@immutable
class JobPageFound extends JobPageItem {
  const JobPageFound({
    required this.found,
    required this.item,
    this.jobBikeId,
    this.isPutting = false,
  });

  final JobFoundWork found;

  /// Lo mismo, como lo entienden quienes ya lo ofrecen y lo descartan.
  final BikePendingWork item;
  final String? jobBikeId;

  /// Va en camino a las líneas.
  final bool isPutting;

  String get key => found.key;

  /// Se agrega con un toque. Si no, hay que elegir con qué.
  bool get isSure => found.gap.best != null;

  JobDiagnosisOption? get _part => switch (found.gap.best) {
        final best? when !best.service => best,
        _ => null,
      };

  /// El repuesto que va, si ya se sabe cuál; si no, lo que falta.
  String get name => _part == null ? found.name : jobLineName(_part!.name);

  /// `Muy gastada`. Con el repuesto a la vista: `Adelante · Gastadas · con
  /// instalación`.
  String? get detail {
    final part = _part;
    final asked = found.name.split(',').first;
    // «Pastillas» es la misma palabra que «PASTILLA SHIMANO».
    final word = foldSearchText(asked)
        .split(' ')
        .first
        .replaceFirst(RegExp(r'e?s$'), '');
    return _sentence([
      if (part != null) ...[
        if (!foldSearchText(part.name).contains(word)) asked,
        if (!jobLineNameSaysSide(part.name))
          switch (found.gap.side) {
            'front' => 'adelante',
            'rear' => 'atrás',
            _ => null,
          },
      ],
      found.work.why,
      if (found.quantity != 1 && found.amount != null)
        '${jobStepMoney(found.amount! / found.quantity)} c/u',
      if (found.gap.installed) 'con instalación',
    ]);
  }

  /// `+ $12.000`; `≈ $18.000` si el repuesto está por elegir.
  String get amount => switch (found.amount) {
        null => 'Por cotizar',
        final amount when found.isAbout => '≈ ${jobStepMoney(amount)}',
        final amount => '+ ${jobStepMoney(amount)}',
      };

  /// Con [option], o con lo que ya se sabe que va.
  JobPick pick([JobDiagnosisOption? option]) {
    final gap = found.gap;
    return JobPick(
      from: key,
      productId: (option ?? gap.best!).productId,
      quantity: found.quantity,
      extra: gap.install,
      side: jobPageSide(gap.side),
      jobBikeId: jobBikeId,
    );
  }
}

JobLineSide? jobPageSide(String side) => switch (side) {
      'front' => JobLineSide.front,
      'rear' => JobLineSide.rear,
      _ => null,
    };

/// Lo que va junto en un presupuesto: lo que pidió, lo recomendado, lo que puede
/// esperar.
@immutable
class JobPageSection {
  const JobPageSection({required this.items, this.need});

  /// Nulo si la lista es una sola.
  final JobNeed? need;
  final List<JobPageItem> items;
}

/// Lo de una bici.
@immutable
class JobPageGroup {
  const JobPageGroup({required this.bike, required this.sections, this.title});

  final JobGlanceBike bike;
  final List<JobPageSection> sections;

  /// Sólo si el trabajo lleva más de una.
  final String? title;

  Iterable<JobPageItem> get items =>
      sections.expand((section) => section.items);
  Iterable<JobPageLine> get lines => items.whereType<JobPageLine>();
  Iterable<JobPageFound> get found => items.whereType<JobPageFound>();
}

/// Lo que quedó para después, de este trabajo o de otra visita.
@immutable
class JobPageLater {
  const JobPageLater({
    required this.work,
    required this.detail,
    this.jobBikeId,
    this.found,
    this.isPutting = false,
  });

  final BikePendingWork work;

  /// `$16.000 · Muy gastada · PG-00752 · 18 nov`.
  final String detail;
  final String? jobBikeId;

  /// Lo pidió el diagnóstico de este trabajo y nadie lo ofreció.
  final JobPageFound? found;
  final bool isPutting;

  String get key => found?.key ?? work.key;
  String get name => found?.name ?? work.name;

  /// Hay que elegir con qué se hace.
  bool get isOpen => work.gap != null && work.gap!.best == null;

  /// Lo que pidió un diagnóstico, con [option] o con lo que ya se sabe que va.
  JobPick pick([JobDiagnosisOption? option]) =>
      found?.pick(option) ??
      JobPick(
        from: key,
        productId: (option ?? work.gap!.best!).productId,
        quantity: work.quantity,
        extra: work.gap!.install,
        side: jobPageSide(work.gap!.side),
        jobBikeId: jobBikeId,
      );
}

/// En qué va el diagnóstico de una bici.
@immutable
class JobPageCheck {
  const JobPageCheck({
    this.missing = 0,
    this.total = 0,
    this.hasParts = true,
    this.problem,
  });

  /// Cuánto falta mirar, y de cuánto.
  final int missing;
  final int total;

  /// Se contesta por partes en la página. Falso: sólo tiene la hoja completa.
  final bool hasParts;

  /// Lo contestado no se pudo guardar.
  final String? problem;
}

/// En qué queda la cuenta: lo de antes, chico, y el monto que importa hoy.
@immutable
class JobPageSum {
  const JobPageSum(this.label, this.amount,
      {this.before = const [], this.later = 0});

  final String label;
  final double amount;
  final List<({String label, String amount})> before;

  /// Lo que salió del presupuesto y espera.
  final double later;
}

/// Una fila que se abre: qué es, en qué está y, adentro, el detalle.
typedef JobPageFact = ({String label, String value});

/// Por qué las líneas no se cambian aquí. Con la factura confirmada se corrigen
/// desde ella, que rehace el stock y el asiento.
typedef JobPageLock = ({String text, bool byInvoice});

/// Algo que el cliente aceptó por el chat y todavía no está en las líneas.
typedef JobPageAccepted = ({String id, String title, String detail});

@immutable
class JobPageReading {
  const JobPageReading({
    required this.glance,
    required this.now,
    this.plan,
    this.isStepComing = false,
    this.isSorting = false,
    this.approvals = JobLineApprovals.empty,
    this.stock = const {},
    this.parts,
    this.reviews = const [],
    this.isAhead = false,
    this.works,
    this.places = const {},
    this.waiting = const [],
    this.pending = const [],
    this.checks = const {},
    this.hidden = const {},
    this.isPutting,
    this.hasPut,
    this.cameFrom,
  });

  final JobGlance glance;
  final DateTime now;

  /// Las líneas ya cambiaron en la pantalla y el plan todavía dice lo de antes:
  /// lo que suma se saca de ellas.
  final bool isAhead;

  /// Nulo mientras no llega: lo demás se muestra igual.
  final JobNextPlan? plan;

  /// El plan viene en camino: su botón guarda el lugar.
  final bool isStepComing;

  /// A qué grupo va cada línea viene en camino, por primera vez.
  final bool isSorting;
  final JobLineApprovals approvals;
  final Map<String, JobLineStock> stock;
  final JobParts? parts;

  /// Lo que falta mirar de sus bicis.
  final List<QuickReviewTask> reviews;

  /// A qué grupo va cada línea, y qué le falta. Nulo mientras no llega: la lista
  /// es una sola.
  final JobQuoteWorks? works;

  /// Cómo se vio cada línea al entrar a su grupo. Una que sale y vuelve es nueva
  /// para la base, y aquí no se mueve de su lugar.
  final Map<String, JobQuoteWork> places;

  /// Lo que salió del presupuesto y espera, como se ve ahora.
  final List<JobWaitingLine> waiting;

  /// Lo que les quedó sin hacer a sus bicis, en éste y en otros trabajos.
  final List<BikePendingWork> pending;

  /// En qué va el diagnóstico de cada bici, si ya se leyó.
  final Map<String, JobPageCheck> checks;

  /// Lo que se acaba de descartar.
  final Set<String> hidden;

  /// Lo que se está agregando, lo que ya tiene su línea y de qué salió cada una.
  final bool Function(String key)? isPutting;
  final bool Function(String key)? hasPut;
  final String? Function(String lineId)? cameFrom;

  JobStage? get _stage => JobStage.fromCode(plan?.stage);

  /// Ya está hecha: lo que falta es cobrarla y entregarla.
  bool get isDone =>
      _stage == JobStage.readyForPickup || _stage == JobStage.closed;

  bool get _hasUsedItsParts {
    final invoice = plan?.facts.invoice;
    return isDone || (invoice != null && !invoice.isDraft);
  }

  /// Lo mismo que protege el formulario: lo que ya se facturó y el presupuesto
  /// que el cliente no quiso. Uno aprobado sí se cambia, y lo que entra queda
  /// por aprobar.
  JobPageLock? get lock {
    final plan = this.plan;
    final invoice = plan?.facts.invoice;
    if (plan == null) return null;
    if (invoice != null &&
        (isPostedSalesInvoiceStatus(invoice.status) || invoice.paid >= 1)) {
      final name = ['Factura', invoice.number].nonNulls.join(' ');
      return (
        text: '$name ${invoice.paid >= 1 ? 'con pagos' : 'confirmada'}',
        byInvoice: true,
      );
    }
    if (!plan.facts.isQuotation) return null;
    return switch (plan.facts.quotationStatus) {
      'rejected' => (text: 'Presupuesto rechazado', byInvoice: false),
      'expired' => (text: 'Presupuesto vencido', byInvoice: false),
      _ => null,
    };
  }

  /// Sin el plan no se sabe si están protegidas: todavía no se cambian.
  bool get canEdit => plan != null && lock == null;

  /// «El cliente no quiso» es de un presupuesto, y de algo que no aprobó.
  bool canDecline(String lineId) =>
      canEdit &&
      plan!.facts.isQuotation &&
      switch (approvals.lines[lineId]?.status) {
        null ||
        JobLineApprovalStatus.none ||
        JobLineApprovalStatus.pending =>
          true,
        _ => false,
      };

  /// Una venta lleva sólo productos del catálogo.
  bool get takesOnlyParts => plan?.facts.workflowKind == 'sale';

  /// El cliente todavía no dice que sí: se elige qué va y qué espera.
  bool get isQuoting =>
      canEdit && !isDone && plan!.facts.isQuotation && !plan!.hasApproval;

  /// Las líneas de un presupuesto guardan su lugar y salen ya en sus grupos: si
  /// no, se ordenaban cuando alguien iba a tocar una.
  bool get areLinesComing =>
      isSorting && glance.lines.isNotEmpty && (isStepComing || isQuoting);

  // ── Las líneas ───────────────────────────────────────────────────────────

  List<JobPageGroup> get groups {
    final waiting = _waiting;
    final found = isDone || !canEdit ? const <JobPageFound>[] : _found;
    final needs = {
      if (isQuoting)
        for (final id in [
          for (final line in glance.lines) line.id,
          for (final one in waiting) one.line.id!,
        ])
          if (_workOf(id)?.need case final need?) need,
    };
    // Con una sola, o todas del mismo grupo, no hay qué elegir: lo que falta va
    // al final.
    final splits = glance.lines.length + waiting.length > 1 &&
        (needs.length > 1 || waiting.isNotEmpty);
    final isTitled = splits &&
        {...needs, for (final one in found) one.found.work.need}.length > 1;
    return [
      for (final bike in glance.bikes)
        JobPageGroup(
          bike: bike,
          title: glance.bikes.length < 2 ? null : bike.name ?? 'Otras cosas',
          sections: _sections(
            lines: [
              for (final line in bike.lines)
                _line(line, isIn: splits && line.amount > 0 ? true : null),
              for (final one in waiting)
                if (identical(_bikeOf(one), bike))
                  if (JobGlanceLine.fromItem(one.line) case final line?)
                    _line(line, isIn: false, waiting: one),
            ],
            found: [
              for (final one in found)
                if (one.jobBikeId == bike.id) one,
            ],
            isTitled: isTitled,
            isSorted: splits,
          ),
        ),
    ];
  }

  /// Lo que espera, mientras se arma el presupuesto.
  List<JobWaitingLine> get _waiting => [
        if (isQuoting)
          for (final one in waiting)
            if (!hidden.contains(one.work?.key)) one,
      ];

  List<JobPageSection> _sections({
    required List<JobPageLine> lines,
    required List<JobPageFound> found,
    required bool isTitled,
    required bool isSorted,
  }) {
    // Lo recién agregado va al final hasta que se sabe su lugar.
    int placeOf(JobPageLine line) =>
        (places[line.line.id] ?? _workOf(line.line.id))?.place ?? 1 << 20;
    final sorted = !isSorted
        ? lines
        : [
            for (final (_, line) in lines.indexed.toList()
              ..sort((a, b) {
                final by = placeOf(a.$2).compareTo(placeOf(b.$2));
                return by != 0 ? by : a.$1.compareTo(b.$1);
              }))
              line,
          ];
    if (!isTitled) {
      final items = [...sorted, ...found];
      return [if (items.isNotEmpty) JobPageSection(items: items)];
    }
    return [
      for (final need in JobNeed.values)
        if ([
          for (final line in sorted)
            if (_needOf(line.line.id) == need) line,
          for (final one in found)
            if (one.found.work.need == need) one,
        ]
            case final items when items.isNotEmpty)
          JobPageSection(need: need, items: items),
    ];
  }

  JobQuoteWork? _workOf(String lineId) {
    final works = this.works;
    if (works == null) return null;
    if (works.lines[lineId] case final work?) return work;
    // Salió o volvió recién: la base la conoce por el otro lado.
    for (final (id, declinedId) in [
      for (final one in waiting) (one.line.id, one.declinedId),
      for (final one in pending) (one.itemId, one.declinedId),
    ]) {
      if (id != lineId) continue;
      if (works.waiting[declinedId] case final work?) return work;
    }
    // Se agregó con un toque: es de su grupo.
    final from = cameFrom?.call(lineId);
    return from == null
        ? null
        : works.found.where((one) => one.key == from).firstOrNull?.work;
  }

  JobNeed _needOf(String lineId) => _workOf(lineId)?.need ?? JobNeed.soon;

  JobGlanceBike _bikeOf(JobWaitingLine one) =>
      glance.bikes
          .where((bike) => bike.id != null && bike.id == one.line.jobBikeId)
          .firstOrNull ??
      glance.bikes
          .where((bike) =>
              bike.bike?.id != null && bike.bike!.id == one.work?.bikeId)
          .firstOrNull ??
      glance.bikes.last;

  /// Lo que nadie agregó, sin lo que se acaba de agregar o descartar.
  List<JobPageFound> get _found => [
        for (final found in works?.found ?? const <JobFoundWork>[])
          if (!hidden.contains(found.key) &&
              !(hasPut?.call(found.key) ?? false))
            _foundOne(found),
      ];

  JobPageFound _foundOne(JobFoundWork found) {
    final bike = glance.bikes
            .where((bike) => bike.id == found.gap.jobBikeId)
            .firstOrNull ??
        glance.bikes.first;
    return JobPageFound(
      found: found,
      jobBikeId: bike.id,
      item: found.asPending(jobId: glance.jobId, bikeId: bike.bike?.id),
      isPutting: isPutting?.call(found.key) ?? false,
    );
  }

  // ── Lo que quedó para después ────────────────────────────────────────────

  /// Lo que se le puede ofrecer otra vez. Mientras se arma el presupuesto, lo que
  /// salió de él está en la lista y aquí va sólo lo de otras visitas. Ya hecho el
  /// trabajo, también lo que se vio y nadie ofreció.
  List<JobPageLater> get later => [
        if (!isQuoting)
          for (final work in pending)
            if (work.sameJob &&
                // Volvió recién a las líneas.
                !glance.lines.any((line) => line.id == work.itemId))
              if (_laterOne(work) case final one?) one,
        if (isDone)
          for (final one in _found)
            JobPageLater(
              work: one.item,
              found: one,
              jobBikeId: one.jobBikeId,
              isPutting: one.isPutting,
              detail: _joined([bikePendingCost(one.item), one.detail]),
            ),
        for (final work in pending)
          if (!work.sameJob)
            if (_laterOne(work) case final one?) one,
      ];

  JobPageLater? _laterOne(BikePendingWork work) {
    if (hidden.contains(work.key) || (hasPut?.call(work.key) ?? false)) {
      return null;
    }
    final bike = glance.bikes
        .where((bike) => bike.id != null && bike.bike?.id == work.bikeId)
        .firstOrNull;
    return JobPageLater(
      work: work,
      jobBikeId: (bike ?? glance.bikes.first).id,
      isPutting: isPutting?.call(work.key) ?? false,
      detail: _joined([
        bikePendingCost(work),
        if (work.quantity != 1) bikePendingPrice(work),
        bikePendingFacts(work, untold: true),
        if (bikes.length > 1) bike?.name,
        if (!work.sameJob) ...[
          work.jobNumber,
          if (work.leftAt case final at?) bikePendingDay(at, now: now),
        ],
      ]),
    );
  }

  /// Lo que quedó de otras visitas se dice aparte de lo que se dejó en ésta.
  static String laterName(List<JobPageLater> later) =>
      later.any((one) => one.work.sameJob) ? 'Para después' : 'De antes';

  /// `2 · $19.000`.
  static String laterSum(List<JobPageLater> later) => _joined([
        '${later.length}',
        bikePendingSum([for (final one in later) one.work]),
      ]);

  static String _joined(List<String?> parts) =>
      parts.nonNulls.where((part) => part.isNotEmpty).join(' · ');

  JobPageLine _line(JobGlanceLine line,
          {bool? isIn, JobWaitingLine? waiting}) =>
      JobPageLine(
        line: line,
        isIn: isIn,
        waiting: waiting,
        why: isQuoting ? _workOf(line.id)?.why : null,
        unit: line.quantity == 1 || line.quantity <= 0
            ? null
            : '${jobStepMoney(line.amount / line.quantity)} c/u',
        // Fuera del presupuesto no le falta nada.
        marks: waiting != null ? const [] : _marks(line),
      );

  List<JobPageMark> _marks(JobGlanceLine line) => [
        // Ya pagado, o aceptado por otro lado, no espera un sí.
        if ((plan?.lacks('change') ?? false) &&
            (approvals.lines[line.id]?.status.awaitsApproval ?? false))
          (text: 'Por aprobar', warns: true),
        if (_waits(line) case final mark?) mark,
      ];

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
    final total = !isAhead && plan != null && plan.total >= 1
        ? plan.total
        : added - glance.discount;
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
      return JobPageSum(
        'Presupuesto',
        total,
        before: before,
        later: _waiting.fold(0, (sum, one) => sum + one.line.lineTotal),
      );
    }
    if (!isDone) return JobPageSum('Total', total, before: before);
    final paid = plan.facts.invoice?.paid ?? 0;
    final balance = isAhead ? total - paid : plan.balance;
    if (balance < 1) {
      return JobPageSum(paid >= 1 ? 'Pagado' : 'Total', total, before: before);
    }
    return JobPageSum('Por pagar', balance, before: [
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

  /// En qué va el diagnóstico de una bici: lo que se está contestando aquí o, si
  /// no se ha abierto, lo que dice la lista de las que faltan.
  JobPageCheck checkOf(JobGlanceBike bike) {
    if (checks[bike.id] case final check?) return check;
    final task = reviews.where((task) => task.jobBikeId == bike.id).firstOrNull;
    return JobPageCheck(missing: task?.missing ?? 0, total: task?.total ?? 0);
  }

  /// Llegó y nadie la ha mirado, ni hay nada anotado: lo que toca es mirarla.
  bool startsWithCheck(JobGlanceBike bike) =>
      !isDone &&
      canEdit &&
      bike.lines.isEmpty &&
      checkOf(bike).missing > 0 &&
      checkOf(bike).hasParts;

  /// En cuántas cosas de la bici se vio algo, estén o no en el presupuesto. Nulo
  /// mientras no se sabe.
  int? _seenIn(JobGlanceBike bike) {
    final works = this.works;
    if (works == null) return null;
    bool isSeen(String id) => _workOf(id)?.why != null;
    return bike.lines.where((line) => isSeen(line.id)).length +
        _waiting
            .where((one) => _bikeOf(one).id == bike.id && isSeen(one.line.id!))
            .length +
        _found
            .where((one) =>
                one.jobBikeId == bike.id &&
                one.found.gap.asked == null &&
                one.found.work.why != null)
            .length;
  }

  /// `Faltan 2 de 4`, `3 por atender`, `Revisada ayer`. «Sin hallazgos» sólo si
  /// alguien miró.
  ({String value, bool warns}) diagnosisOf(JobGlanceBike bike) {
    final check = checkOf(bike);
    if (check.problem case final problem?) return (value: problem, warns: true);
    if (check.missing > 0) {
      return (
        value: check.missing == check.total
            ? 'Sin revisar'
            : '${check.missing == 1 ? 'Falta' : 'Faltan'} '
                '${check.missing} de ${check.total}',
        warns: !isDone,
      );
    }
    final at = bike.reviewedAt;
    if (_seenIn(bike) case final seen? when isQuoting) {
      if (seen > 0) return (value: '$seen por atender', warns: true);
      if (check.total > 0 || at != null) {
        return (value: 'Sin hallazgos', warns: false);
      }
    }
    return (
      value: at != null
          ? 'Revisada ${jobPageDay(at, now: now)}'
          // Lo que se vio lo vio alguien, aunque no diga cuándo.
          : (_seenIn(bike) ?? 0) > 0
              ? 'Revisada'
              : 'Sin revisar',
      warns: false,
    );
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
    JobPartStep.missing => (
        text: part.heard == null ? 'Por pedir' : 'Pedido por confirmar',
        warns: true
      ),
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
