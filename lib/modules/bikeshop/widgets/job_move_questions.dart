import 'dart:async';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_anchored_popover.dart';
import 'package:flutter/material.dart';

import '../models/job_move.dart';
import '../models/job_next_step.dart';
import '../models/job_stage.dart';

typedef JobMoveContent = Widget Function(ValueChanged<JobMoveAnswers?> finish);

/// En el menú se intercambia el contenido de la superficie que ya está
/// abierta. Si se cierra por fuera también se descartan todas las respuestas.
class JobMovePresenter extends ChangeNotifier {
  JobMovePresenter(this._dismiss);
  final VoidCallback _dismiss;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _dismiss();
  }

  Widget? panel;
  Completer<JobMoveAnswers?>? _pending;
  Future<JobMoveAnswers?> call(JobMoveContent builder) {
    if (_closed || _pending != null) return Future.value();
    final pending = Completer<JobMoveAnswers?>();
    _pending = pending;
    panel = KeyedSubtree(
        key: UniqueKey(),
        child: builder((value) {
          if (pending.isCompleted) return;
          pending.complete(value);
          _pending = null;
          panel = null;
          notifyListeners();
        }));
    notifyListeners();
    return pending.future;
  }

  @override
  void dispose() {
    _closed = true;
    _pending?.complete(null);
    super.dispose();
  }
}

Future<JobMoveAnswers?> presentJobMove(
    BuildContext context, JobMoveContent builder,
    {BuildContext? anchorContext, JobMovePresenter? presenter}) {
  if (presenter != null) return presenter(builder);
  Widget panel(BuildContext host) =>
      builder((value) => Navigator.pop(host, value));
  if (anchorContext != null &&
      anchorContext.mounted &&
      !ResponsiveViewport.usesCompactShell(context)) {
    return showVbAnchoredPopover<JobMoveAnswers>(
      anchorContext: anchorContext,
      builder: (host) => VbPopoverSurface(width: 332, child: panel(host)),
    );
  }
  return showModalBottomSheet<JobMoveAnswers>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (host) => SafeArea(
        child: Padding(
            padding:
                EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(host).bottom),
            child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(host).height * .8),
                child: panel(host)))),
  );
}

typedef _Choice = ({String label, String key, Object value});

/// Las decisiones parciales no salen del diálogo. No hay escrituras en
/// botones, ni siquiera al volver a una pregunta anterior.
class JobMoveQuestions extends StatefulWidget {
  const JobMoveQuestions({
    super.key,
    required this.plan,
    required this.onDone,
    required this.targetCode,
    required this.targetName,
    this.initial = const JobMoveAnswers(),
    this.action,
  });

  final JobNextPlan plan;
  final ValueChanged<JobMoveAnswers?> onDone;
  final String targetCode;
  final String targetName;
  final JobMoveAnswers initial;
  final JobStepCode? action;

  @override
  State<JobMoveQuestions> createState() => _JobMoveQuestionsState();
}

class _JobMoveQuestionsState extends State<JobMoveQuestions> {
  final _history = <JobMoveAnswers>[];
  late JobMoveAnswers _answers = widget.initial;
  JobNextPlan get plan => widget.plan;
  JobMove get move =>
      planJobMove(plan, targetCode: widget.targetCode, answers: _answers);
  List<JobMissing> get _parts => plan.missing
      .where((m) =>
          m.code == 'part' && !_answers.parts.any((p) => p['id'] == m.id))
      .toList();
  String get _total => jobStepMoney(plan.total);
  bool get _change =>
      widget.action == JobStepCode.askChange ||
      widget.action == JobStepCode.notifyChange;
  bool get _send =>
      widget.action == JobStepCode.sendQuote ||
      widget.action == JobStepCode.resendQuote;

  List<JobMoveAsk> get _remaining =>
      jobMoveQuestions(plan, widget.targetCode, widget.action, _answers);
  final _warrantyReason = TextEditingController();

  @override
  void dispose() {
    _warrantyReason.dispose();
    super.dispose();
  }

  void _submitWarrantyReason() {
    final reason = _warrantyReason.text.trim();
    if (reason.isEmpty) return;
    _select((label: 'Motivo', key: 'warranty_reason', value: reason));
  }

  bool _channel = false;
  String _title(JobMoveAsk ask) => switch (ask) {
        JobMoveAsk.reason => widget.targetName,
        JobMoveAsk.pickup => 'Retiro',
        JobMoveAsk.quote => _change
            ? 'Cambio · ${jobDeltaLabel(plan.changeDelta)}'
            : 'Presupuesto · $_total',
        JobMoveAsk.withdrawApproval => 'Aprobado · $_total',
        JobMoveAsk.warranty => 'Garantía',
        JobMoveAsk.warrantyReason => 'Motivo',
        JobMoveAsk.amount => 'Monto',
        JobMoveAsk.approval => plan.lacks('change')
            ? 'Aprobación · ${jobDeltaLabel(plan.changeDelta)}'
            : 'Aprobación · $_total',
        JobMoveAsk.part => _parts.first.name ?? 'Repuesto',
        JobMoveAsk.payment => 'Cobro · ${jobStepMoney(plan.balance)}',
      };

  List<_Choice> _choices(JobMoveAsk ask) {
    _Choice choice(String label, String key, Object value) =>
        (label: label, key: key, value: value);
    return switch (ask) {
      JobMoveAsk.reason => [
          for (final reason in JobStageMoveReasonCode.forKind(
              move.kind == JobMoveKind.cancel
                  ? JobStageMoveKind.cancellation
                  : JobStageMoveKind.back))
            choice(reason.label, 'reason', reason.code),
        ],
      JobMoveAsk.pickup => [
          choice('Ya se la llevó', 'pickup', 'taken'),
          choice('Queda para retirar', 'pickup', 'stays'),
        ],
      JobMoveAsk.quote => [
          if (_change) ...[
            if (plan.canMessage) choice('Pedir por WhatsApp', 'change', 'ask'),
            if (plan.canMessage) choice('Sólo avisar', 'change', 'notify'),
          ] else ...[
            if (plan.canMessage) choice('Enviar por WhatsApp', 'quote', 'send'),
            choice('Ya lo sabe', 'quote', 'known'),
          ],
          if (_change || _send) choice('Ya aprobó', 'channel', true),
          if (_change) choice('Seguir sin aprobar', 'change', 'skip'),
        ],
      JobMoveAsk.withdrawApproval => [
          choice('Quitar aprobación', 'withdraw_approval', true),
          choice('Cancelar', 'cancel', true),
        ],
      JobMoveAsk.warranty => [
          choice('Cubierta', 'warranty', 'covered'),
          choice('No cubierta', 'warranty', 'not_covered'),
          if (widget.action != JobStepCode.evaluate)
            choice('Después', 'warranty', 'later'),
        ],
      JobMoveAsk.warrantyReason => const [],
      JobMoveAsk.amount => [
          choice('Cargar líneas', 'amount', 'lines'),
          choice('Sin cargo', 'amount', 'no_charge'),
        ],
      JobMoveAsk.approval => [
          choice('En persona', 'approval', 'in_person'),
          choice('Por teléfono', 'approval', 'phone'),
          choice('Por WhatsApp', 'approval', 'whatsapp_text'),
          choice('Autoriza el taller', 'approval', 'workshop'),
          if (widget.action == JobStepCode.approve && !_channel)
            choice('No aceptó', 'approval', 'rejected')
          else if (!_channel && widget.action != JobStepCode.approveChange)
            choice('Sin aprobación', 'approval', 'none'),
        ],
      JobMoveAsk.part => [
          choice('Ya está puesto', 'parts', 'installed'),
          choice('Sacarlo', 'parts', 'removed'),
          choice('Dejarlo pendiente', 'parts', 'open'),
        ],
      JobMoveAsk.payment when widget.action == JobStepCode.collect => [
          choice('Cobrar', 'payment', 'collect'),
          choice('Cancelar', 'cancel', true),
        ],
      JobMoveAsk.payment => [
          choice('Cobrar y entregar', 'payment', 'collect'),
          choice('Entregar sin cobrar', 'payment', 'later'),
          choice('Sólo cobrar', 'payment', 'only'),
        ],
    };
  }

  void _select(_Choice item) {
    if (item.key == 'cancel') {
      widget.onDone(null);
      return;
    }
    if (item.key == 'channel') {
      setState(() => _channel = true);
      return;
    }
    if (item.key == 'warranty') _warrantyReason.clear();
    _history.add(_answers);
    _answers = _answers.answer(
        item.key,
        item.key == 'parts'
            ? [
                ..._answers.parts,
                {'id': _parts.first.id, 'decision': item.value}
              ]
            : item.value);
    if (_answers.amount == 'lines' || _remaining.isEmpty) {
      widget.onDone(_answers);
      return;
    }
    setState(() => _channel = false);
  }

  @override
  Widget build(BuildContext context) {
    final asks = _remaining;
    if (asks.isEmpty) return const SizedBox.shrink();
    final ask = _channel ? JobMoveAsk.approval : asks.first;
    final index = _history.length + 1;
    final count = _history.length +
        asks.length +
        (asks.contains(JobMoveAsk.part) ? _parts.length - 1 : 0);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final touch = ResponsiveViewport.usesCompactShell(context);
    final height = touch ? 48.0 : 38.0;
    // Al decidir la cobertura puede aparecer el motivo en el mismo lugar.
    final rows = widget.action == JobStepCode.evaluate
        ? 2
        : count > 1 || ask == JobMoveAsk.warranty
            ? 5
            : 0;
    return SingleChildScrollView(
      key: const ValueKey('job-move-questions'),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            minHeight: rows > 0 ? (touch ? 72 : 56) + rows * height : 0),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            if (_history.isNotEmpty || _channel)
              IconButton(
                  tooltip: 'Volver',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => setState(() {
                        if (_channel) {
                          _channel = false;
                        } else {
                          _answers = _history.removeLast();
                        }
                      }))
            else
              const SizedBox(width: 16),
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_title(ask),
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600)))),
            if (count > 1)
              Text('$index de $count',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: colors.onSurfaceVariant)),
            IconButton(
                tooltip: 'Cerrar',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => widget.onDone(null)),
          ]),
          if (ask == JobMoveAsk.warrantyReason)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Semantics(
                label: _title(ask),
                child: TextField(
                  controller: _warrantyReason,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submitWarrantyReason(),
                  decoration: InputDecoration(
                    suffixIcon: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _warrantyReason,
                      builder: (_, value, __) => IconButton(
                        icon: const Icon(Icons.arrow_forward_rounded),
                        tooltip: 'Continuar',
                        onPressed: value.text.trim().isEmpty
                            ? null
                            : _submitWarrantyReason,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          for (final item in _choices(ask)) ...[
            InkWell(
                key: ValueKey('job-move-${item.key}-${item.value}'),
                onTap: () => _select(item),
                child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: height),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        child: Row(children: [
                          Expanded(
                              child: Text(item.label,
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w500))),
                          if (item.key == 'channel' ||
                              count > index &&
                                  item.value != 'lines' &&
                                  item.value != 'none')
                            Icon(Icons.chevron_right_rounded,
                                size: 18, color: colors.onSurfaceVariant),
                        ])))),
          ],
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}
