import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../inventory/widgets/stock_count_parts.dart' show StockCountPhoto;
import '../../purchases/models/stock_need_copy.dart';
import '../../purchases/widgets/stock_controls.dart'
    show StockQuietButton, stockUrgentInk;
import '../models/job_next_step.dart' show jobStepMoney;
import '../models/job_parts.dart';
import '../models/job_parts_copy.dart';
import '../services/chat_review_service.dart' show ChatReviewCommand;
import '../services/job_parts_service.dart';
import 'job_parts_actions.dart';
import 'job_parts_forms.dart';
import 'job_parts_trail.dart';

/// Los repuestos de [jobId] desde otra pantalla: junto al botón en el
/// escritorio, la pantalla entera en el teléfono.
Future<void> showJobParts(
  BuildContext context, {
  required String jobId,
  required VoidCallback onOpenJob,
  BuildContext? anchorContext,
}) {
  final compact = ResponsiveViewport.usesCompactShell(context);
  Widget panel(BuildContext host) {
    void close() => Navigator.pop(host);
    return JobPartsPanel(
      jobId: jobId,
      touch: compact,
      onClose: close,
      changeLabel: 'Abrir el trabajo',
      onChangeStatus: () {
        close();
        onOpenJob();
      },
    );
  }

  final anchor = anchorContext ?? context;
  if (!compact && anchor.mounted) {
    return showVbAnchoredPopover<void>(
      anchorContext: anchor,
      builder: (host) => VbPopoverSurface(width: 396, child: panel(host)),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (host) => Dialog.fullscreen(child: SafeArea(child: panel(host))),
  );
}

/// Los repuestos de un trabajo: cuál falta, en qué pedido viene, cuándo llega y
/// qué se le dijo al cliente. El mismo en el popover de la tabla y en la pantalla
/// entera del teléfono; lo hospeda el menú de estado.
class JobPartsPanel extends StatefulWidget {
  const JobPartsPanel({
    super.key,
    required this.jobId,
    required this.touch,
    required this.onClose,
    required this.onChangeStatus,
    this.changeLabel = 'Cambiar estado',
    this.jobBikeId,
    this.settling = false,
    this.service,
    this.forms = const JobPartsForms(),
    this.clock = DateTime.now,
  });

  final String jobId;

  /// La bicicleta desde la que se abrió, en un trabajo de varias.
  final String? jobBikeId;
  final bool touch;
  final VoidCallback onClose;

  /// A la lista de estados o, donde no la hay, al trabajo.
  final VoidCallback onChangeStatus;
  final String changeLabel;

  /// El trabajo acaba de pasar a REPUESTOS: lo que espera se está leyendo.
  final bool settling;

  /// Costuras de prueba.
  final JobPartsService? service;
  final JobPartsForms forms;
  final DateTime Function() clock;

  @override
  State<JobPartsPanel> createState() => _JobPartsPanelState();
}

enum _View { parts, order, elsewhere, note }

class _JobPartsPanelState extends State<JobPartsPanel> {
  JobPartsService get _service => widget.service ?? JobPartsService.shared;

  _View _view = _View.parts;

  /// Los que se están pidiendo, y a quién.
  List<JobPart> _asking = const [];
  bool _busy = false;
  bool _failed = false;
  bool _reading = false;

  /// Lo último que se decidió aquí, y cómo se deshace.
  ({String label, Future<void> Function() undo})? _last;

  @override
  void initState() {
    super.initState();
    _service.addListener(_changed);
    _reading = widget.settling || _service.forJob(widget.jobId) == null;
    unawaited(_read());
  }

  @override
  void dispose() {
    _service.removeListener(_changed);
    super.dispose();
  }

  Future<void> _read() async {
    await _service.loadJob(widget.jobId);
    if (mounted) setState(() => _reading = false);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  DateTime get _now => widget.clock().toUtc();

  /// Guarda algo, y deja a mano cómo deshacerlo.
  Future<void> _save(
    Future<void> Function() action, {
    ({String label, Future<void> Function() undo})? last,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await action();
      _last = last;
      _view = _View.parts;
    } catch (error) {
      debugPrint('[JobParts] save: $error');
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _decide(
    List<JobPart> parts,
    JobPartDecision decision, {
    String? said,
    String? supplierId,
    DateTime? expectedOn,
  }) =>
      _save(
        () async {
          for (final part in parts) {
            await _service.decide(
              widget.jobId,
              part,
              decision,
              supplierId: supplierId,
              expectedOn: expectedOn,
            );
          }
        },
        last: said == null || parts.length > 1
            ? null
            : (
                label: '${parts.single.label}: $said',
                undo: () => _service.decide(
                    widget.jobId, parts.single, JobPartDecision.back),
              ),
      );

  /// Lo que el taller dijo por chat, confirmado o no. Son todos los que nombra
  /// ese mensaje.
  Future<void> _answer(List<JobPart> parts, ChatReviewCommand answer) {
    final heard = parts.first.heard!;
    final said =
        answer == ChatReviewCommand.apply ? 'ya se pidió' : 'todavía no';
    return _save(
      () => _service.answerHeard(widget.jobId, heard, answer),
      last: (
        label: parts.length > 1
            ? '${parts.length} repuestos: $said'
            : '${parts.single.label}: $said',
        undo: () =>
            _service.answerHeard(widget.jobId, heard, ChatReviewCommand.undo),
      ),
    );
  }

  void _show(_View view, [List<JobPart> asking = const []]) => setState(() {
        _view = view;
        _asking = asking;
        _failed = false;
      });

  /// Lo que se abre cierra el panel: en el escritorio taparía el chat.
  void _leave(Future<void> Function(JobPartsActions actions) action) {
    final actions = JobPartsActions(context, parts: _service);
    widget.onClose();
    unawaited(action(actions));
  }

  @override
  Widget build(BuildContext context) {
    final job = _service.forJob(widget.jobId);
    final supplier = _asking.isEmpty ? null : _asking.first.buy;
    final asksWhich = _view == _View.parts && _asksWhich(job);
    return Column(
      mainAxisSize: widget.touch ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        JobPartsHeader(
          title: switch (_view) {
            _View.parts when asksWhich => 'Qué repuesto falta',
            _View.parts =>
              job?.who == null ? 'Repuestos' : 'Repuestos de ${job!.who}',
            _View.order => 'Pedido a ${supplier?.supplier ?? 'un proveedor'}',
            _View.elsewhere => 'Ya se pidió',
            _View.note => 'Qué repuesto falta',
          },
          number: _view == _View.parts ? job?.number : null,
          touch: widget.touch,
          onBack: switch (_view) {
            _View.parts => widget.touch ? widget.onClose : null,
            _ => () => _show(_View.parts),
          },
        ),
        if (widget.touch)
          Expanded(child: _buildView(context, job))
        else
          Flexible(child: _buildView(context, job)),
      ],
    );
  }

  Widget _buildView(BuildContext context, JobParts? job) {
    switch (_view) {
      case _View.order:
        return widget.forms.order(
          supplierId: _asking.first.buy!.supplierId,
          touch: widget.touch,
          onDone: widget.onClose,
        );
      case _View.elsewhere:
        return widget.forms.elsewhere(
          parts: _asking,
          touch: widget.touch,
          busy: _busy,
          failed: _failed,
          onSave: (supplier, on) => unawaited(_decide(
            _asking,
            JobPartDecision.ordered,
            said: 'ya se pidió',
            supplierId: supplier,
            expectedOn: on,
          )),
        );
      case _View.note:
        return _note(job);
      case _View.parts:
        if (_waits(job)) {
          return const SizedBox(
            height: 132,
            child: Center(
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
            ),
          );
        }
        return _asksWhich(job) ? _note(job) : _parts(context, job);
    }
  }

  /// Todavía no se sabe qué espera.
  bool _waits(JobParts? job) => _reading && (job == null || widget.settling);

  /// En REPUESTOS sin decir cuál: lo primero es decirlo.
  bool _asksWhich(JobParts? job) =>
      !_waits(job) && (job == null ? widget.settling : job.unknown);

  Widget _note(JobParts? job) => widget.forms.note(
        jobId: widget.jobId,
        jobBikeId: widget.jobBikeId,
        job: job,
        touch: widget.touch,
        changeLabel: widget.changeLabel,
        onChangeStatus: _view == _View.note ? null : widget.onChangeStatus,
        onNoted: () async {
          await _service.loadJob(widget.jobId);
          if (mounted) _show(_View.parts);
        },
      );

  Widget _parts(BuildContext context, JobParts? job) {
    final groups = job == null ? const <List<JobPart>>[] : _groups(job);
    final several = groups.length > 1;
    final side = widget.touch ? 20.0 : 18.0;
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final body = <Widget>[
      if (groups.isEmpty)
        Padding(
          padding: EdgeInsets.fromLTRB(side, 10, side, 20),
          child: Text(
            'Nada pendiente',
            style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
          ),
        ),
      for (final (index, parts) in groups.indexed) ...[
        if (index > 0) Divider(height: 1, color: roles.hairline),
        _Group(
          key: ValueKey('job-parts-${parts.first.id}'),
          job: job!,
          parts: parts,
          titled: several,
          touch: widget.touch,
          busy: _busy,
          now: _now,
          side: side,
          onHere: () => unawaited(_decide(
            parts,
            JobPartDecision.here,
            said: 'ya está aquí',
          )),
          onAsk: () => _show(_View.order, parts),
          onAnswer: (answer) => unawaited(_answer(parts, answer)),
          onOpenChat: (chatId) =>
              _leave((actions) async => actions.openChat(chatId)),
          onElsewhere: () => _show(_View.elsewhere, parts),
          onSearch: () => _leave((actions) async => actions.open(Uri(
                path: '/purchases/assistant',
                queryParameters: {'need': parts.first.id, 'job': job.jobId},
              ).toString())),
          onOpenOrder: () =>
              _leave((actions) async => actions.openOrder(parts.first.order!)),
          onAskSupplier: () => _leave(
              (actions) => actions.askSupplier(parts.first.order!, parts)),
          onMore: (part, decision) => unawaited(_decide(
            [part],
            decision,
            said: switch (decision) {
              JobPartDecision.here => 'ya está aquí',
              JobPartDecision.notThere => 'no viene en ese pedido',
              JobPartDecision.drop => 'ya no hace falta',
              _ => null,
            },
          )),
        ),
      ],
      if (job != null && job.customerId != null)
        if (jobPartsCustomerMessage(job, now: _now) case final message?)
          _Customer(
            job: job,
            promised: message.on,
            now: _now,
            side: side,
            touch: widget.touch,
            onTell: () => _leave((actions) => actions.tellCustomer(job)),
          ),
      if (_failed)
        Padding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              'No se guardó',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: roles.danger.accent,
              ),
            ),
          ),
        ),
      if (_last case final last?)
        _Undo(
          label: last.label,
          side: side,
          busy: _busy,
          onUndo: () => unawaited(_save(last.undo)),
        ),
    ];
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy)
          const LinearProgressIndicator(minHeight: 1)
        else
          Container(height: 1, color: roles.hairline),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side - 12, vertical: 4),
          // Con letra grande no caben en una línea.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              VbButton(
                key: const ValueKey('job-parts-note'),
                label: 'Anotar otro',
                icon: Icons.add,
                variant: VbButtonVariant.text,
                onPressed: _busy ? null : () => _show(_View.note),
              ),
              VbButton(
                key: const ValueKey('job-parts-change-status'),
                label: widget.changeLabel,
                trailingIcon: Icons.chevron_right,
                variant: VbButtonVariant.text,
                onPressed: _busy ? null : widget.onChangeStatus,
              ),
            ],
          ),
        ),
      ],
    );
    if (widget.touch) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: body),
          ),
          SafeArea(top: false, child: footer),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: body,
            ),
          ),
        ),
        footer,
      ],
    );
  }

  /// Los que vienen juntos, se le piden al mismo o se nombraron en el mismo
  /// mensaje van juntos.
  static List<List<JobPart>> _groups(JobParts job) {
    final groups = <String, List<JobPart>>{};
    for (final part in job.parts) {
      final order = part.order;
      final key = switch (part.step) {
        JobPartStep.missing => switch (part.heard) {
            final heard? => 'heard:${heard.id}',
            _ => 'missing:${part.buy?.supplierId ?? part.id}',
          },
        JobPartStep.here => 'here:${order?.id ?? part.id}',
        _ => 'order:${order?.id ?? '${order?.supplierId}:${order?.askedAt}'}',
      };
      groups.putIfAbsent(key, () => []).add(part);
    }
    return groups.values.toList();
  }
}

/// El título, con su número o con el paso atrás.
class JobPartsHeader extends StatelessWidget {
  const JobPartsHeader({
    super.key,
    required this.title,
    required this.touch,
    this.number,
    this.onBack,
  });

  final String title;
  final String? number;
  final bool touch;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = touch ? 20.0 : 18.0;
    return Container(
      decoration: touch
          ? BoxDecoration(
              border: Border(
                bottom:
                    BorderSide(color: VinabikeThemeRoles.of(context).hairline),
              ),
            )
          : null,
      padding: EdgeInsets.fromLTRB(
        onBack == null ? side : 6,
        touch ? 8 : 12,
        side,
        touch ? 8 : 8,
      ),
      child: Row(
        children: [
          if (onBack != null)
            SizedBox.square(
              dimension: touch ? 48 : 36,
              child: IconButton(
                key: const ValueKey('job-parts-back'),
                tooltip: 'Volver',
                padding: EdgeInsets.zero,
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back, size: 20),
              ),
            ),
          if (onBack != null) const SizedBox(width: 2),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: touch ? 17.5 : 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          if (number case final number?)
            Text(
              number,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

/// Uno o varios que van juntos: qué son, en qué van y qué se puede hacer.
class _Group extends StatelessWidget {
  const _Group({
    super.key,
    required this.job,
    required this.parts,
    required this.titled,
    required this.touch,
    required this.busy,
    required this.now,
    required this.side,
    required this.onHere,
    required this.onAsk,
    required this.onAnswer,
    required this.onOpenChat,
    required this.onElsewhere,
    required this.onSearch,
    required this.onOpenOrder,
    required this.onAskSupplier,
    required this.onMore,
  });

  final JobParts job;
  final List<JobPart> parts;

  /// Hay otros grupos: éste dice de quién viene.
  final bool titled;
  final bool touch;
  final bool busy;
  final DateTime now;
  final double side;
  final VoidCallback onHere;
  final VoidCallback onAsk;
  final ValueChanged<ChatReviewCommand> onAnswer;
  final ValueChanged<String> onOpenChat;
  final VoidCallback onElsewhere;
  final VoidCallback onSearch;
  final VoidCallback onOpenOrder;
  final VoidCallback onAskSupplier;
  final void Function(JobPart part, JobPartDecision decision) onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = parts.first;
    final order = first.order;
    final many = parts.length > 1;
    final missing = first.step == JobPartStep.missing;
    final heard = missing ? first.heard : null;
    final buy = first.buy;
    return Padding(
      padding: EdgeInsets.fromLTRB(side, titled ? 14 : 4, side, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titled)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                switch (first.step) {
                  JobPartStep.missing when heard != null => 'Por confirmar',
                  JobPartStep.missing => 'Por pedir',
                  JobPartStep.here => 'En el taller',
                  _ => order?.supplier == null
                      ? 'Pedido'
                      : many
                          ? 'Vienen juntos, de ${order!.supplier}'
                          : 'Viene de ${order!.supplier}',
                },
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          for (final part in parts)
            _PartRow(
              part: part,
              now: now,
              titled: titled,
              options: _optionsOf(part, alone: !many),
              onMore: busy ? null : (decision) => onMore(part, decision),
            ),
          if (heard != null)
            _Heard(heard: heard, now: now, onOpenChat: onOpenChat)
          else if (missing) ...[
            if (buy != null)
              _Seller(
                name: buy.supplier,
                detail: jobPartBuyDays(buy),
                cost: parts.fold(0.0,
                    (sum, part) => sum + (part.buy?.cost ?? 0) * part.quantity),
              )
            else if (first.left case final left?)
              _Seller(
                name: left.supplier,
                detail: stockGone(left.brand, starts: true),
                urgent: true,
              ),
          ] else ...[
            const SizedBox(height: 10),
            JobPartsTrail(
              moments: jobPartMoments(first, who: job.who),
              now: now,
            ),
          ],
          if (first.step != JobPartStep.here) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: heard != null
                      ? StockQuietButton(
                          key: ValueKey('job-part-not-yet-${first.id}'),
                          label: 'Todavía no',
                          semanticLabel: 'Todavía no se pide',
                          touch: touch,
                          onPressed: busy
                              ? null
                              : () => onAnswer(ChatReviewCommand.dismiss),
                        )
                      : StockQuietButton(
                          key: ValueKey('job-part-here-${first.id}'),
                          label: many ? 'Ya están aquí' : 'Ya está aquí',
                          touch: touch,
                          onPressed: busy ? null : onHere,
                        ),
                ),
                if (_next(order) case final next?) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: next.quiet
                        ? StockQuietButton(
                            key: ValueKey('job-part-next-${first.id}'),
                            label: next.label,
                            semanticLabel: next.semantics,
                            touch: touch,
                            onPressed: busy ? null : next.run,
                          )
                        : VbButton(
                            key: ValueKey('job-part-next-${first.id}'),
                            label: next.label,
                            expand: true,
                            density:
                                touch ? VbDensity.touch : VbDensity.comfortable,
                            semanticLabel: next.semantics,
                            onPressed: busy ? null : next.run,
                          ),
                  ),
                ],
              ],
            ),
          ],
          if (missing)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: heard != null || buy != null
                    ? _Link(
                        key: ValueKey('job-part-elsewhere-${first.id}'),
                        label: heard == null
                            ? 'Ya se pidió en otra parte'
                            : heard.on == null
                                ? 'Ponerle fecha'
                                : 'Cambiar la fecha',
                        touch: touch,
                        onPressed: busy ? null : onElsewhere,
                      )
                    : _Link(
                        key: ValueKey('job-part-search-${first.id}'),
                        label: 'Buscar quién lo tiene',
                        touch: touch,
                        onPressed: busy ? null : onSearch,
                      ),
              ),
            ),
        ],
      ),
    );
  }

  /// El paso que sigue, según en qué va.
  ({String label, String? semantics, bool quiet, VoidCallback run})? _next(
      JobPartOrder? order) {
    if (parts.first.step == JobPartStep.missing) {
      if (parts.first.heard != null) {
        return (
          label: 'Ya se pidió',
          semantics: null,
          quiet: false,
          run: () => onAnswer(ChatReviewCommand.apply)
        );
      }
      final buy = parts.first.buy;
      return buy == null
          ? (
              label: 'Ya se pidió',
              semantics: null,
              quiet: false,
              run: onElsewhere
            )
          : (
              label: parts.length > 1 ? 'Pedirlos' : 'Pedirlo',
              semantics: 'Pedir a ${buy.supplier}',
              quiet: false,
              run: onAsk
            );
    }
    if (order == null) return null;
    final opens = order.id != null || order.purchaseId != null;
    if (parts.first.step == JobPartStep.arrived && opens) {
      return (
        label: order.purchaseId == null ? 'Ingresar la caja' : 'Ver la compra',
        semantics: null,
        quiet: false,
        run: onOpenOrder
      );
    }
    if (order.supplierId != null && (order.lateDays > 0 || !opens)) {
      return (
        label: 'Preguntar',
        semantics: 'Preguntarle a ${order.supplier ?? 'el proveedor'}',
        quiet: order.lateDays == 0,
        run: onAskSupplier
      );
    }
    if (!opens) return null;
    return (
      label: 'Ver el pedido',
      semantics: null,
      quiet: true,
      run: onOpenOrder
    );
  }

  static List<(JobPartDecision, String)> _optionsOf(
    JobPart part, {
    required bool alone,
  }) {
    final order = part.order;
    if (part.step == JobPartStep.here) {
      return [
        if (part.said) (JobPartDecision.back, 'Todavía no está aquí'),
      ];
    }
    return [
      // Por confirmar, los botones son para decir si se pidió.
      if (part.heard != null)
        (JobPartDecision.here, 'Ya está aquí')
      else if (!alone)
        (JobPartDecision.here, 'Éste ya está aquí'),
      if (order != null && order.byPerson)
        (JobPartDecision.back, 'Todavía no se pide')
      else if (order != null)
        (JobPartDecision.notThere, 'No viene en ese pedido'),
      (JobPartDecision.drop, 'Ya no hace falta'),
    ];
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.part,
    required this.now,
    required this.titled,
    required this.options,
    required this.onMore,
  });

  final JobPart part;
  final DateTime now;

  /// Su grupo ya dice en qué va.
  final bool titled;
  final List<(JobPartDecision, String)> options;
  final ValueChanged<JobPartDecision>? onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final days = jobPartDays(part.since, now: now);
    final units = part.quantity == 1
        ? '1 unidad'
        : '${stockNumber(part.quantity)} unidades';
    final name = stockProductName(part.name);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          ExcludeSemantics(child: StockCountPhoto(url: part.imageUrl)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: units),
                    if (part.step == JobPartStep.missing &&
                        !(titled && part.heard != null))
                      TextSpan(
                        text: ' · ${switch (days) {
                          _ when part.heard != null => 'por confirmar',
                          <= 0 => 'por pedir',
                          1 => '1 día sin pedir',
                          _ => '$days días sin pedir',
                        }}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: stockUrgentInk(context),
                        ),
                      ),
                    if (part.instead case final other?)
                      TextSpan(text: ' · viene ${stockProductName(other)}'),
                  ]),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (options.isNotEmpty)
            PopupMenuButton<JobPartDecision>(
              key: ValueKey('job-part-more-${part.id}'),
              tooltip: 'Más de $name',
              enabled: onMore != null,
              icon: Icon(
                Icons.more_horiz,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              onSelected: onMore,
              itemBuilder: (_) => [
                for (final (decision, label) in options)
                  PopupMenuItem(value: decision, child: Text(label)),
              ],
            ),
        ],
      ),
    );
  }
}

/// A quién se compró la última vez, cuánto demora y a cuánto; o que ya no la
/// trae.
class _Seller extends StatelessWidget {
  const _Seller({
    required this.name,
    this.detail,
    this.urgent = false,
    this.cost = 0,
  });

  final String name;
  final String? detail;
  final bool urgent;
  final double cost;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: VinabikeThemeRoles.of(context).hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                if (detail case final detail?)
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 12.8,
                      height: 1.35,
                      fontWeight: urgent ? FontWeight.w600 : null,
                      color: urgent
                          ? stockUrgentInk(context)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (cost > 0) ...[
            const SizedBox(width: 10),
            Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: jobStepMoney(cost),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                TextSpan(
                  text: ' + IVA',
                  style: TextStyle(
                    fontSize: 12.2,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo que el taller le escribió al cliente: para cuándo, de quién y con qué
/// palabras. Tocarlo abre su chat.
class _Heard extends StatelessWidget {
  const _Heard({
    required this.heard,
    required this.now,
    required this.onOpenChat,
  });

  final JobPartHeard heard;
  final DateTime now;
  final ValueChanged<String> onOpenChat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chatId = heard.conversationId;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        button: chatId != null,
        hint: chatId == null ? null : 'Abre el chat',
        child: Material(
          color: scheme.surfaceContainerLow,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('job-part-heard-${heard.id}'),
            onTap: chatId == null ? null : () => onOpenChat(chatId),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (jobPartHeardTitle(heard, now: now) case final title?)
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  Text(
                    '«${heard.text}»',
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.4,
                      height: 1.4,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          jobPartHeardMoment(heard, now: now),
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.35,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (chatId != null)
                        Icon(
                          Icons.chat_outlined,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Qué sabe el cliente de lo suyo.
class _Customer extends StatelessWidget {
  const _Customer({
    required this.job,
    required this.promised,
    required this.now,
    required this.side,
    required this.touch,
    required this.onTell,
  });

  final JobParts job;
  final DateTime promised;
  final DateTime now;
  final double side;
  final bool touch;
  final VoidCallback onTell;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final told = job.told;
    final knows = told != null && !promised.isAfter(told.on);
    final who = job.who ?? 'El cliente';
    return Container(
      margin: EdgeInsets.fromLTRB(side, 0, side, 12),
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: roles.hairline)),
      ),
      child: Row(
        children: [
          Icon(
            knows ? Icons.mark_chat_read_outlined : Icons.chat_outlined,
            size: 18,
            color: knows ? roles.success.accent : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  told == null ? '$who no sabe para cuándo' : '$who lo sabe',
                  style: TextStyle(
                    fontSize: 13.8,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if (told != null)
                  Text(
                    'Se le dijo el ${jobPartShortDay(told.at, now: now)}: '
                    'a más tardar ${jobPartDay(told.on, now: now)}',
                    style: TextStyle(
                      fontSize: 12.8,
                      height: 1.35,
                      fontWeight: knows ? null : FontWeight.w700,
                      color: knows
                          ? scheme.onSurfaceVariant
                          : stockUrgentInk(context),
                    ),
                  ),
              ],
            ),
          ),
          if (!knows) ...[
            const SizedBox(width: 10),
            StockQuietButton(
              key: const ValueKey('job-parts-tell'),
              label: 'Avisarle',
              semanticLabel: 'Avisarle a $who',
              touch: touch,
              onPressed: onTell,
            ),
          ],
        ],
      ),
    );
  }
}

/// Un paso menos frecuente, alineado con el texto.
class _Link extends StatelessWidget {
  const _Link({
    super.key,
    required this.label,
    required this.touch,
    required this.onPressed,
  });

  final String label;
  final bool touch;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: Size(0, touch ? 48 : 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 12.8,
                fontWeight: FontWeight.w600,
              ),
        ),
        child: Text(label),
      );
}

class _Undo extends StatelessWidget {
  const _Undo({
    required this.label,
    required this.side,
    required this.busy,
    required this.onUndo,
  });

  final String label;
  final double side;
  final bool busy;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Container(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        padding: EdgeInsets.fromLTRB(side, 2, side - 12, 2),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ),
            VbButton(
              key: const ValueKey('job-parts-undo'),
              label: 'Deshacer',
              variant: VbButtonVariant.text,
              onPressed: busy ? null : onUndo,
            ),
          ],
        ),
      );
}
