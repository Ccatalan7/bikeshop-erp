import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_glance.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../bikeshop/pages/quick_review_page.dart' show openQuickReview;
import '../../bikeshop/services/job_glance_service.dart';
import '../../bikeshop/services/job_line_stock.dart';
import '../../bikeshop/widgets/bike_photo_thumbnail.dart';
import '../../bikeshop/widgets/bike_photos_viewer.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../models/agent_today_job_copy.dart';
import '../models/agent_today_sheet_copy.dart';
import '../services/agent_today_controller.dart';
import 'agent_today_card.dart';
import 'agent_today_pending.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_sheet_view.dart';
import 'ai_assistant_surfaces.dart';

/// La ficha de un trabajo: qué bici es, qué hay que hacerle o qué se le hizo, y
/// con qué encargo la dejó su dueño.
///
/// Hasta el 2026-12-29 mostraba el monto en grande y nada más: antes de mandar
/// un presupuesto no se veía qué se mandaba, y quien repara tenía que abrir el
/// trabajo para saber qué le tocaba.
///
/// Lo que la lista ya sabía se ve al tiro; las líneas llegan con
/// [JobGlanceService], las de los demás trabajos del recorrido en la misma
/// consulta.
class AgentTodayJobSheet extends StatefulWidget {
  const AgentTodayJobSheet({
    super.key,
    required this.item,
    required this.view,
    required this.now,
    required this.onRun,
  });

  final AgentTodayItem item;
  final AgentTodayJobView view;
  final DateTime now;
  final void Function(AgentTodayItem, AgentTodayButton, BuildContext) onRun;

  @override
  State<AgentTodayJobSheet> createState() => _AgentTodayJobSheetState();
}

class _AgentTodayJobSheetState extends State<AgentTodayJobSheet> {
  final _glances = JobGlanceService.shared;

  /// Con qué lista se leyó: si llega otra, el trabajo pudo cambiar.
  AgentToday? _readWith;

  /// Los servicios con sus respuestas a la vista.
  final _open = <String>{};

  String get _jobId => widget.item.job!.id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final today = context.watch<AgentTodayController>().today;
    if (_readWith != null && identical(_readWith, today)) return;
    final first = _readWith == null;
    _readWith = today;
    // Avisa al terminar: no puede ser mientras se arma la pantalla.
    scheduleMicrotask(() => _read(today, first: first));
  }

  void _read(AgentToday? today, {required bool first}) {
    if (!mounted) return;
    unawaited(_glances.load(_jobId, also: [
      for (final item in today?.everything ?? const <AgentTodayItem>[])
        if (AgentTodayJobView.of(item) != null) item.job!.id,
    ]));
    if (widget.view != AgentTodayJobView.done) {
      unawaited(_glances.loadStock(_jobId));
    }
    if (!first || widget.view == AgentTodayJobView.work) return;
    if (widget.item.conversationId case final chat?) {
      unawaited(_glances.loadLastWord(chat));
    }
  }

  void _run(AgentTodayAction action, String label, BuildContext anchor) =>
      widget.onRun(widget.item, AgentTodayButton(label, action), anchor);

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final item = widget.item;
    final line = agentTodayShownLine(item, controller.today, now: widget.now);
    final primary = line.primary;
    return ListenableBuilder(
      listenable: _glances,
      builder: (context, _) {
        final children =
            _children(context, line, busy: controller.isBusy(item.key));
        return AgentTodaySheetFrame(
          item: item,
          now: widget.now,
          action: primary == null
              ? null
              : AgentTodaySheetAction(
                  agentTodaySheetActionLabel(item, primary),
                  (anchor) => widget.onRun(item, primary, anchor),
                ),
          // Quien acaba de empezarla necesita leer qué hacer.
          after: children,
          children: children,
        );
      },
    );
  }

  List<Widget> _children(
    BuildContext context,
    AgentTodayLine line, {
    required bool busy,
  }) {
    final item = widget.item;
    final view = widget.view;
    final glance = _glances.of(_jobId);
    final bikes = glance?.bikes ?? const <JobGlanceBike>[];
    final messages = agentTodayMessages(item);
    final lack = agentTodayJobLack(item, glance);
    final isEmpty = glance != null && glance.lines.isEmpty;
    // De varias bicis, cada parte dice de cuál es.
    String title(String text, JobGlanceBike bike) =>
        bikes.length < 2 ? text : '$text · ${bike.name ?? 'Otras cosas'}';
    return [
      _Head(
        item: item,
        line: line,
        now: widget.now,
        bike: bikes.firstOrNull,
      ),
      if (messages.isNotEmpty) _messages(context, messages),
      if (glance == null)
        AgentTodaySheetCard(children: [
          if (_glances.hasFailed(_jobId))
            AgentTodaySheetRow(
              key: const ValueKey('agent-today-job-retry'),
              title: 'No cargó el trabajo',
              detail: 'Reintentar',
              onTap: () => unawaited(_glances.load(_jobId)),
            )
          else
            const AgentTodaySheetLoading(),
          if (lack != null) _lack(context, lack, busy: busy),
        ]),
      for (final bike in bikes) ...[
        // Lo que lleva y lo que le falta son una sola cosa, en una tarjeta.
        _Sections([
          if (view == AgentTodayJobView.work) ...[
            if (bike.services.isNotEmpty)
              (
                title: title(view.linesTitle, bike),
                child: _lines(bike.services, view),
              ),
            if (bike.parts.isNotEmpty)
              (
                title: title('Repuestos', bike),
                child: _lines(bike.parts, view),
              ),
          ] else if (bike.lines.isNotEmpty)
            (
              title: title(view.linesTitle, bike),
              child: _lines(bike.lines, view),
            ),
          if (identical(bike, bikes.last)) ...[
            if (view != AgentTodayJobView.work && !isEmpty)
              (title: null, child: _total(context, glance!)),
            // Lo que quedó sin hacer se cuenta al entregarla; lo que falta en el
            // presupuesto, antes de mandarlo.
            if (lack != null)
              (title: null, child: _lack(context, lack, busy: busy)),
          ],
        ]),
        // Lo que se dijo de ella: su dueño al dejarla y el taller después.
        _Sections([
          if (view != AgentTodayJobView.done && bike.request.isNotEmpty)
            (
              title: title('Pidió', bike),
              // Todavía sin una sola línea, el encargo es el trabajo.
              child: _Paragraph(bike.request, isMain: isEmpty),
            ),
          if (bike.notes.isNotEmpty)
            (
              title: title('Nota del taller', bike),
              child: _Paragraph(bike.notes),
            ),
        ]),
      ],
      _links(context, line, busy: busy),
    ];
  }

  Widget _messages(BuildContext context, List<AgentTodayMessage> messages) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AISurface(
        child: AgentTodayMessages(
          item: widget.item,
          messages: messages,
          now: widget.now,
          padding: const EdgeInsets.fromLTRB(
              AISurface.inset, 13, AISurface.inset, 14),
          background: scheme.surface,
          foreground: scheme.onSurface,
          muted: scheme.onSurfaceVariant,
          rule: VinabikeThemeRoles.of(context).hairline,
        ),
      ),
    );
  }

  Widget _lack(BuildContext context, AgentTodayLack lack,
      {required bool busy}) {
    final scheme = Theme.of(context).colorScheme;
    return AgentTodayPendingBox(
      lack: lack,
      side: AISurface.inset,
      background: scheme.surface,
      foreground: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
      touch: MediaQuery.sizeOf(context).width < 900,
      onAdd:
          busy ? null : (button) => widget.onRun(widget.item, button, context),
    );
  }

  Widget _lines(Iterable<JobGlanceLine> lines, AgentTodayJobView view) {
    final stock = _glances.stockOf(_jobId);
    final works = view == AgentTodayJobView.work;
    // Lo que se contestó al configurar el servicio es para quien repara.
    final marks = works && lines.any((line) => line.answers.isNotEmpty);
    return Padding(
      padding: const EdgeInsets.only(top: 1, bottom: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            _Line(
              key: ValueKey('agent-today-job-line-${line.id}'),
              line: line,
              isMain: works && line.isService,
              price: works ? null : jobStepMoney(line.amount),
              warning: switch (stock[line.id]) {
                final stock? => switch (jobLineStockLabel(stock, held: false)) {
                    (:final label, warning: true) => label,
                    _ => null,
                  },
                null => null,
              },
              hasMarks: marks,
              isOpen: _open.contains(line.id),
              onTap: () => setState(
                  () => _open.remove(line.id) ? null : _open.add(line.id)),
            ),
        ],
      ),
    );
  }

  /// En cuánto queda, con lo que se rebajó y lo que ya pagó.
  Widget _total(BuildContext context, JobGlance glance) {
    final job = widget.item.job!;
    final sum = glance.lines.fold(0.0, (sum, line) => sum + line.amount);
    final total = job.total > 0 ? job.total : sum - glance.discount;
    final paid =
        widget.view == AgentTodayJobView.done ? total - job.balance : 0;
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(AISurface.inset, 11, AISurface.inset, 12),
      child: Column(
        children: [
          if (glance.discount >= 1)
            _Sum('Descuento', '−${jobStepMoney(glance.discount)}'),
          _Sum('Total', jobStepMoney(total), isMain: true),
          if (paid >= 1 && job.balance >= 1) ...[
            _Sum('Pagó', jobStepMoney(paid.toDouble())),
            _Sum('Debe', jobStepMoney(job.balance)),
          ],
        ],
      ),
    );
  }

  /// Lo demás está a un toque: su chat, con lo último que escribió, y el trabajo.
  Widget _links(BuildContext context, AgentTodayLine line,
      {required bool busy}) {
    final item = widget.item;
    final job = item.job!;
    final chat = item.conversationId;
    final word =
        agentTodayJobWord(item, _glances.of(_jobId), _glances.lastWordOf(chat));
    final other = switch (line.secondary) {
      final button? when !button.action.onlyOpens => button,
      _ => null,
    };
    final controller = context.read<AgentTodayController>();
    final reviews = [
      for (final review in controller.reviews)
        if (review.jobId == job.id) review,
    ];
    return AgentTodaySheetCard(
      marks: true,
      children: [
        if (other != null)
          Builder(
            builder: (anchor) => AgentTodaySheetRow(
              key: const ValueKey('agent-today-sheet-other'),
              title: agentTodaySheetActionLabel(item, other),
              trailing: const AgentTodaySheetMark.goes(),
              onTap: busy ? null : () => widget.onRun(item, other, anchor),
            ),
          ),
        for (final review in reviews)
          AgentTodaySheetRow(
            key: ValueKey('agent-today-job-review-${review.jobBikeId}'),
            title: 'Diagnóstico rápido',
            detail: reviews.length > 1 ? review.bikeName : null,
            isDatum: false,
            value: '${review.missing == 1 ? 'falta' : 'faltan'} '
                '${review.missing} de ${review.total}',
            trailing: const AgentTodaySheetMark.goes(),
            onTap: () => unawaited(controller.openReview(review.jobBikeId,
                () => openQuickReview(context, review.jobBikeId))),
          ),
        if (chat != null)
          Builder(
            builder: (anchor) => AgentTodaySheetRow(
              key: const ValueKey('agent-today-job-chat'),
              title: word == null ? 'Su chat' : '«${word.text}»',
              titleLines: 4,
              detail: word == null
                  ? null
                  : agentTodayMessageLabel(
                      AgentTodayMessage(
                          text: word.text, at: word.at, fromCustomer: true),
                      item,
                      now: widget.now,
                    ),
              trailing: const AgentTodaySheetMark.goes(),
              onTap: () => _run(AgentTodayAction.reply, 'Su chat', anchor),
            ),
          ),
        Builder(
          builder: (anchor) => AgentTodaySheetRow(
            key: const ValueKey('agent-today-job-open'),
            title: job.number == null ? 'El trabajo' : 'Trabajo ${job.number}',
            isDatum: false,
            value: widget.view == AgentTodayJobView.work && job.total > 0
                ? jobStepMoney(job.total)
                : null,
            trailing: const AgentTodaySheetMark.goes(),
            onTap: () => _run(AgentTodayAction.openJob, 'Abrir', anchor),
          ),
        ),
      ],
    );
  }
}

/// Qué bici es, cómo reconocerla y qué la apura.
class _Head extends StatelessWidget {
  const _Head({
    required this.item,
    required this.line,
    required this.now,
    required this.bike,
  });

  final AgentTodayItem item;
  final AgentTodayLine line;
  final DateTime now;

  /// Nula mientras no se ha leído.
  final JobGlanceBike? bike;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = bike?.name ?? item.job?.bike;
    final color = bike?.color;
    final facts = agentTodayJobFacts(item, line, now: now);
    final photo = bike?.photo;
    if (name == null && color == null && facts.isEmpty && photo == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AISurface(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 14),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (name != null)
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 19,
                      height: 1.25,
                      letterSpacing: -0.35,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                if (color != null)
                  Text(
                    color,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (facts.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: name == null ? 0 : 3),
                    child: AgentTodayFacts(
                        facts: facts, urgentFirst: true, maxLines: null),
                  ),
              ],
            ),
          ),
          if (photo != null) ...[
            const SizedBox(width: 14),
            _photo(context, photo),
          ],
        ]),
      ),
    );
  }

  Widget _photo(BuildContext context, String url) {
    final picture = BikePhotoThumbnail(url: url, width: 102, height: 68);
    final bike = this.bike?.bike;
    if (bike == null) return picture;
    return Semantics(
      button: true,
      label: 'Ver la foto',
      child: InkWell(
        key: const ValueKey('agent-today-job-photo'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => unawaited(BikePhotosViewer.show(context, bike: bike)),
        child: picture,
      ),
    );
  }
}

/// Una línea del trabajo. Con respuestas guardadas, se abre ahí mismo.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.line,
    required this.isMain,
    required this.price,
    required this.warning,
    required this.hasMarks,
    required this.isOpen,
    required this.onTap,
  });

  final JobGlanceLine line;

  /// Es lo que se viene a leer: va más grande.
  final bool isMain;
  final String? price;

  /// No hay, o no alcanza.
  final String? warning;

  /// Ésta o alguna de las de al lado se abre: las cifras dejan libre esa franja.
  final bool hasMarks;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final opens = hasMarks && line.answers.isNotEmpty;
    const figures = [FontFeature.tabularFigures()];
    final content = Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: AISurface.inset, vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.name,
                style: TextStyle(
                  fontSize: isMain ? 16 : 14.5,
                  height: 1.3,
                  fontWeight: isMain ? FontWeight.w600 : FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
              if (line.detail case final detail?)
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: isMain ? 14 : 13.2,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (opens)
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  alignment: Alignment.topLeft,
                  child: isOpen
                      ? Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final answer in line.answers)
                                Text(
                                  answer,
                                  style: TextStyle(
                                    fontSize: 13.2,
                                    height: 1.5,
                                    color: scheme.onSurface,
                                  ),
                                ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
        if (price != null || warning != null) ...[
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (price case final price?)
                Text(
                  price,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                    fontFeatures: figures,
                  ),
                ),
              if (warning case final warning?)
                Text(
                  warning,
                  style: TextStyle(
                    fontSize: 13.2,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: agentTodayUrgentInk(context),
                    fontFeatures: figures,
                  ),
                ),
            ],
          ),
        ],
        if (hasMarks)
          SizedBox(
            width: AgentTodaySheetMark.width + 4,
            child: opens
                ? Align(
                    alignment: Alignment.centerRight,
                    child: AgentTodaySheetMark.opens(isOpen: isOpen),
                  )
                : null,
          ),
      ]),
    );
    if (!opens) return content;
    return Semantics(
      button: true,
      expanded: isOpen,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: touch ? 48 : 0),
          child: content,
        ),
      ),
    );
  }
}

/// Las partes de una misma tarjeta, cada una con su nombre y una línea entre
/// ellas. Sin partes no hay tarjeta.
class _Sections extends StatelessWidget {
  const _Sections(this.parts);

  final List<({String? title, Widget child})> parts;

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) return const SizedBox.shrink();
    return AgentTodaySheetCard(
      title: parts.first.title,
      children: [
        for (final (index, part) in parts.indexed)
          if (index == 0 || part.title == null)
            part.child
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AISurface.inset, 13, AISurface.inset, 1),
                  child: Semantics(
                    header: true,
                    child: Text(
                      part.title!,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                part.child,
              ],
            ),
      ],
    );
  }
}

/// Lo que alguien escribió, un renglón por cosa.
class _Paragraph extends StatelessWidget {
  const _Paragraph(this.lines, {this.isMain = false});

  final List<String> lines;
  final bool isMain;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 7, AISurface.inset, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, line) in lines.indexed)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 5),
                child: Text(
                  line,
                  style: TextStyle(
                    fontSize: isMain ? 16 : 14.5,
                    height: 1.35,
                    fontWeight: isMain ? FontWeight.w600 : FontWeight.w400,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
          ],
        ),
      );
}

class _Sum extends StatelessWidget {
  const _Sum(this.label, this.amount, {this.isMain = false});

  final String label;
  final String amount;
  final bool isMain;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: isMain ? 18 : 14,
      height: 1.4,
      letterSpacing: isMain ? -0.3 : 0,
      fontWeight: isMain ? FontWeight.w800 : FontWeight.w400,
      color: isMain ? scheme.onSurface : scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            label,
            style: isMain
                ? style.copyWith(
                    fontSize: 14.5,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w600,
                  )
                : style,
          ),
        ),
        Text(amount, style: style),
      ],
    );
  }
}
