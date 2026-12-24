import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:vinabike_public_core/public_store/documents/job_quote_pdf.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/utils/store_document_logo.dart';
import '../models/job_next_step.dart';
import '../models/job_phase.dart';
import '../pages/job_reception_page.dart' show jobReceptionRoute;
import '../services/bikeshop_service.dart';
import '../services/job_approval_service.dart' show JobApprovalChannel;
import 'delivery_document_dialog.dart';
import 'job_status_step_cell.dart' show JobTableNext;

/// Lo que se eligió en el panel: el paso y, si registra una aprobación, cómo
/// aprobó el cliente.
typedef JobPhaseActionTap = void Function(
  JobPhaseAction action,
  JobApprovalChannel? channel,
);

/// Lo que se abre desde la línea de las fases (lienzo «Fases del trabajo»,
/// «Etapa, al pasar el mouse»): las tres fases arriba y los tres pasos de la
/// elegida, cada uno con lo que se puede hacer. Cobrar y entregar son dos
/// pasos, en el orden que sea.
///
/// [touch] es el teléfono: filas y botones de 48.
class JobPhasePanel extends StatefulWidget {
  const JobPhasePanel({
    super.key,
    required this.board,
    required this.onAction,
    this.touch = false,
    this.autofocus = false,
  });

  final JobPhaseBoard board;
  final JobPhaseActionTap onAction;
  final bool touch;

  /// Abierto con el teclado: el foco parte en la fase elegida.
  final bool autofocus;

  static const double width = 345;

  @override
  State<JobPhasePanel> createState() => _JobPhasePanelState();
}

class _JobPhasePanelState extends State<JobPhasePanel> {
  late JobPhase _open = widget.board.opensAt;

  @override
  void didUpdateWidget(covariant JobPhasePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // El trabajo cambió de fase con el panel abierto: se sigue.
    if (oldWidget.board.phase != widget.board.phase) {
      _open = widget.board.opensAt;
    }
  }

  /// El botón lleno: el paso que propone la base o, si no está en esta fase,
  /// el del paso que sigue en la del trabajo. Uno por fase abierta.
  JobStepCode? _filledStep(JobPhaseView view) {
    final proposed = widget.board.primaryStep;
    for (final step in view.steps) {
      if (step.action?.step == proposed && proposed != null) return proposed;
    }
    for (final step in view.steps) {
      if (step.approval != null) return null;
    }
    if (view.phase != widget.board.phase) return null;
    for (final step in view.steps) {
      if (step.action != null &&
          (step.state == JobPhaseStepState.next ||
              step.state == JobPhaseStepState.waiting)) {
        return step.action!.step;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final view = widget.board.view(_open);
    final filled = _filledStep(view);
    final touch = widget.touch;
    final plan = widget.board.plan;
    final next = JobTableNext.fromPlan(plan);
    final primary = plan?.primary;
    final showNext = _open == widget.board.opensAt &&
        primary != null &&
        next != null &&
        !view.steps.any((s) => s.action?.step == primary.step);
    final extras = view.extras
        .where((extra) => !showNext || extra.step != primary.step)
        .toList();
    // Un presupuesto puede tener muchas versiones, y un pago varios abonos.
    return SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PhaseTabs(
              board: widget.board,
              open: _open,
              touch: touch,
              autofocus: widget.autofocus,
              onChanged: (phase) => setState(() => _open = phase),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(touch ? 18 : 16, 9, 14, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showNext)
                    Align(
                        alignment: Alignment.centerRight,
                        child: _StepButton(
                          action: JobPhaseAction(primary, label: next.label),
                          filled: true,
                          touch: touch,
                          onPressed: () =>
                              widget.onAction(JobPhaseAction(primary), null),
                        )),
                  for (var i = 0; i < view.steps.length; i++) ...[
                    _StepRow(
                      key: ValueKey('job-phase-step-${view.phase.name}-$i'),
                      step: view.steps[i],
                      primaryLabel: primary?.step == view.steps[i].action?.step
                          ? next?.label
                          : null,
                      last: i == view.steps.length - 1,
                      touch: touch,
                      filled: !showNext &&
                          view.steps[i].action != null &&
                          view.steps[i].action!.step == filled,
                      onAction: (action) => widget.onAction(action, null),
                    ),
                    if (view.steps[i].documents.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 31),
                        child: Wrap(spacing: 8, children: [
                          for (final doc in view.steps[i].documents)
                            TextButton.icon(
                              key: ValueKey(
                                  'job-doc-${doc.kind.name}-${doc.id ?? plan?.jobId}'),
                              style: TextButton.styleFrom(
                                foregroundColor: doc.pending
                                    ? roles.warning.onContainer
                                    : null,
                                minimumSize: Size(0, touch ? 48 : 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                textStyle: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: touch ? 14 : 12.5),
                              ),
                              icon: Icon(
                                  doc.pending
                                      ? Icons.error_outline_rounded
                                      : doc.kind == JobPhaseDocument.storage
                                          ? Icons.add_rounded
                                          : Icons.description_outlined,
                                  size: 15),
                              label: Text(doc.label),
                              onPressed: () => widget.onAction(
                                  JobPhaseAction(doc, label: doc.label), null),
                            ),
                        ]),
                      ),
                    if (view.steps[i].approval
                        case final JobPhaseAction approval)
                      _ApprovalWays(
                        touch: touch,
                        onChosen: (channel) =>
                            widget.onAction(approval, channel),
                      ),
                  ],
                ],
              ),
            ),
            if (extras.isNotEmpty)
              Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: roles.hairline)),
                ),
                padding: EdgeInsets.fromLTRB(touch ? 8 : 7, 5, 7, 6),
                child: Wrap(
                  spacing: 2,
                  children: [
                    for (final extra in extras)
                      _ExtraButton(
                        action: extra,
                        touch: touch,
                        onPressed: () => widget.onAction(extra, null),
                      ),
                  ],
                ),
              ),
          ],
        ));
  }
}

class _PhaseTabs extends StatelessWidget {
  const _PhaseTabs({
    required this.board,
    required this.open,
    required this.touch,
    required this.autofocus,
    required this.onChanged,
  });

  final JobPhaseBoard board;
  final JobPhase open;
  final bool touch;
  final bool autofocus;
  final ValueChanged<JobPhase> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return Row(
      children: [
        for (final phase in board.plan?.offerOnly == true
            ? const [JobPhase.reception]
            : JobPhase.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: phase == open,
              label: [
                phase.label,
                if (phase == board.phase) 'fase del trabajo',
                if (board.folds[phase]?.alert == true) 'algo pendiente',
              ].join(', '),
              excludeSemantics: true,
              onTap: () => onChanged(phase),
              child: InkWell(
                key: ValueKey('job-phase-tab-${phase.name}'),
                autofocus: autofocus && phase == open,
                onTap: () => onChanged(phase),
                focusColor: roles.focusRing.withValues(alpha: 0.18),
                child: Container(
                  height: touch ? 50 : 44,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: phase == open ? scheme.primary : roles.hairline,
                        width: phase == open ? 2.5 : 1,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          phase.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: touch ? 14.5 : 13.5,
                            fontWeight: phase == open
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: phase == open
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (board.folds[phase]?.alert == true) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: roles.danger.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    super.key,
    required this.step,
    required this.primaryLabel,
    required this.last,
    required this.touch,
    required this.filled,
    required this.onAction,
  });

  final JobPhaseStep step;
  final String? primaryLabel;

  /// Sin línea hacia abajo.
  final bool last;
  final bool touch;
  final bool filled;
  final ValueChanged<JobPhaseAction> onAction;

  static const double _mark = 19;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final rowHeight = touch ? 54.0 : 39.0;
    final action = primaryLabel == null || step.action == null
        ? step.action
        : JobPhaseAction(step.action!.option, label: primaryLabel);
    final note = step.note;
    final missing = step.state == JobPhaseStepState.missing;
    return SizedBox(
      height: rowHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (!last)
            Positioned(
              left: (_mark - 2) / 2,
              top: rowHeight / 2 + _mark / 2,
              height: rowHeight - _mark,
              child: Container(
                width: 2,
                color: step.isDone ? scheme.primary : scheme.outlineVariant,
              ),
            ),
          Positioned.fill(
            child: Row(
              children: [
                _StepMark(state: step.state, size: _mark),
                const SizedBox(width: 12),
                // El nombre y lo que pasó comparten lo que deje el botón: con
                // letra grande se corta la nota, nunca el paso.
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: step.label,
                          style: TextStyle(
                            fontSize: touch ? 15 : 14,
                            fontWeight: FontWeight.w600,
                            color: (step.state == JobPhaseStepState.pending ||
                                    step.state == JobPhaseStepState.skipped)
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                          ),
                        ),
                        if (note != null)
                          TextSpan(
                            text: '   $note',
                            style: TextStyle(
                              fontSize: touch ? 13.5 : 12.5,
                              fontWeight:
                                  missing ? FontWeight.w600 : FontWeight.w500,
                              color: missing
                                  ? roles.danger.accent
                                  : scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 190),
                    child: _StepButton(
                      action: action,
                      filled: filled,
                      touch: touch,
                      onPressed: () => onAction(action),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La marca de un paso: hecho (visto), el que sigue (anillo grueso), en
/// espera (reloj), pendiente de arreglo (signo), saltado (guion) o por venir (anillo). Cada una con su
/// forma, no sólo con su color.
class _StepMark extends StatelessWidget {
  const _StepMark({required this.state, required this.size});

  final JobPhaseStepState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    Widget ring(Color color, double width, {Widget? child}) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: width),
          ),
          child: child,
        );
    return Semantics(
      label: switch (state) {
        JobPhaseStepState.done => 'hecho',
        JobPhaseStepState.next => 'sigue',
        JobPhaseStepState.waiting => 'en espera',
        JobPhaseStepState.missing => 'falta',
        JobPhaseStepState.skipped => 'saltado',
        JobPhaseStepState.pending => 'por venir',
      },
      child: switch (state) {
        JobPhaseStepState.done => Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.check_rounded,
                size: size - 6, color: scheme.onPrimary),
          ),
        JobPhaseStepState.next => ring(scheme.primary, 5),
        JobPhaseStepState.waiting => Icon(
            Icons.schedule_rounded,
            size: size + 1,
            color: scheme.onSurfaceVariant,
          ),
        JobPhaseStepState.missing => ring(
            roles.danger.accent,
            2,
            child: Icon(Icons.priority_high_rounded,
                size: size - 8, color: roles.danger.accent),
          ),
        JobPhaseStepState.skipped => ring(scheme.outlineVariant, 1.5,
            child: Icon(Icons.remove_rounded,
                size: size - 5, color: scheme.onSurfaceVariant)),
        JobPhaseStepState.pending => ring(scheme.outlineVariant, 2),
      },
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.action,
    required this.filled,
    required this.touch,
    required this.onPressed,
  });

  final JobPhaseAction action;
  final bool filled;
  final bool touch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _PanelButton(
      key: ValueKey('job-phase-action-${action.step.code}'),
      label: action.label,
      semanticLabel: _semanticsOf(action),
      icon: action.step.messagesCustomer ? Icons.send_rounded : null,
      height: touch ? 48 : 31,
      horizontal: touch ? 18 : 15,
      fill: filled ? scheme.primary : scheme.surfaceContainerHighest,
      ink: filled ? scheme.onPrimary : scheme.onSurface,
      onPressed: onPressed,
    );
  }
}

String _semanticsOf(JobPhaseAction action) {
  final target = action.option.targetName;
  return [
    action.label,
    if (action.step.messagesCustomer) 'por WhatsApp',
    if (target != null && action.step.effect != JobStepEffect.messages)
      'queda en $target',
  ].join(', ');
}

/// Cómo aprobó: un toque lo registra.
class _ApprovalWays extends StatelessWidget {
  const _ApprovalWays({required this.touch, required this.onChosen});

  final bool touch;
  final ValueChanged<JobApprovalChannel> onChosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const gap = 8.0;
    Widget way(int index) => Expanded(
          child: _PanelButton(
            key: ValueKey(
                'job-phase-approve-${jobPhaseApprovalChannels[index].channel.code}'),
            label: jobPhaseApprovalChannels[index].label,
            semanticLabel: 'Registrar aprobación, '
                '${jobPhaseApprovalChannels[index].label.toLowerCase()}',
            height: touch ? 48 : 34,
            horizontal: 8,
            fill: scheme.surfaceContainerHighest,
            ink: scheme.onSurface,
            onPressed: () => onChosen(jobPhaseApprovalChannels[index].channel),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(31, 4, 0, 4),
      child: Column(
        children: [
          Row(children: [way(0), const SizedBox(width: gap), way(1)]),
          const SizedBox(height: gap),
          Row(children: [way(2), const SizedBox(width: gap), way(3)]),
        ],
      ),
    );
  }
}

class _ExtraButton extends StatelessWidget {
  const _ExtraButton({
    required this.action,
    required this.touch,
    required this.onPressed,
  });

  final JobPhaseAction action;
  final bool touch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _PanelButton(
      key: ValueKey('job-phase-action-${action.step.code}'),
      label: action.label,
      semanticLabel: _semanticsOf(action),
      icon: action.step.messagesCustomer ? Icons.send_rounded : null,
      height: touch ? 48 : 33,
      horizontal: 10,
      fill: Colors.transparent,
      ink: scheme.onSurfaceVariant,
      onPressed: onPressed,
    );
  }
}

/// Los botones del panel: una sola forma, llena, suave o sólo tinta.
class _PanelButton extends StatelessWidget {
  const _PanelButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.height,
    required this.horizontal,
    required this.fill,
    required this.ink,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final String semanticLabel;
  final double height;
  final double horizontal;
  final Color fill;
  final Color ink;
  final IconData? icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: 0.10)),
          focusColor: roles.focusRing.withValues(alpha: 0.24),
          child: SizedBox(
            height: height,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontal),
              child: Center(
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 14, color: ink),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: height >= 44 ? 14 : 13,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                          color: ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Se abre después de cerrar el menú. La ruta pertenece a la ventana que lo
/// llamó (la tabla, la ficha o el espacio de trabajo del chat).
Future<void> showJobPhaseDocument(
  BuildContext context,
  JobDocumentOption document,
  Future<Object?> Function(String) navigate,
) async {
  final plan = document.plan;
  final id = document.id;
  final jobId = plan.jobId;
  final number = plan.documents['job_number']?.toString() ?? '';
  String time(DateTime date) =>
      DateFormat('dd-MM-yyyy · HH:mm').format(shopTime(date));
  Future<void> details(String title, List<String> fields) => showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text('$title · $number'),
          content: SelectableText(fields.join('\n')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cerrar'))
          ],
        ),
      );

  try {
    switch (document.kind) {
      case JobPhaseDocument.reception:
        await navigate(jobReceptionRoute(jobId));
      case JobPhaseDocument.storage:
        await navigate('/sales/invoices/${Uri.encodeComponent(id!)}/edit'
            '?referrer=job&jobId=${Uri.encodeComponent(jobId)}');
      case JobPhaseDocument.invoice:
        await navigate('/sales/invoices/${Uri.encodeComponent(id!)}');
      case JobPhaseDocument.payment:
        await navigate('/sales/payments/${Uri.encodeComponent(id!)}');
      case JobPhaseDocument.original:
        await navigate('/taller/pegas/${Uri.encodeComponent(id!)}');
      case JobPhaseDocument.delivery:
        await showDeliveryDocumentDialog(context, jobId: jobId, customerId: id);
      case JobPhaseDocument.intake:
        final service = context.read<BikeshopService>();
        final job = await service.getJobById(jobId,
            includeOperationalProjections: false);
        if (job == null) throw StateError('job_missing');
        final bikes =
            job.isBikeIntake ? await service.getJobBikes(jobId) : null;
        if (!context.mounted) return;
        await details('Orden de ingreso', [
          time(job.arrivalDate),
          if (bikes != null)
            for (final link in bikes)
              if (link.bike case final bike?) bike.displayName,
          if (job.subjectDisplayName case final subject?) subject,
          if (job.clientRequest case final request?) request,
        ]);
      case JobPhaseDocument.approval:
        final approval = plan.facts.approval!;
        await details('Autorización', [
          switch (approval.channel) {
            'workshop' => 'Autorizó el taller',
            'payment' => 'Al pagar',
            _ => JobApprovalChannel.fromCode(approval.channel)?.label ??
                approval.channel,
          },
          if (approval.at case final date?) time(date),
          if (plan.approvedTotal case final total?) jobStepMoney(total),
        ]);
      case JobPhaseDocument.quote:
        final tenantId = await context.read<TenantService>().getTenantId();
        if (tenantId == null) throw StateError('quote_missing');
        // Sólo lo presentado en aquella versión, nunca las líneas actuales.
        final row = await Supabase.instance.client
            .from('mechanic_job_quote_versions')
            .select('document')
            .eq('tenant_id', tenantId)
            .eq('job_id', jobId)
            .eq('id', id!)
            .single();
        final input = JobQuotePdfInput.fromProjection(row['document']);
        if (input == null) throw StateError('quote_missing');
        final pdf = await buildJobQuotePdf(
          input,
          fonts: await loadWorkshopPaperFonts(),
          logo: await loadStoreDocumentLogo(
              identityLogoUrl: input.logoUrl, tenantId: tenantId),
          bike: await loadBikeImageForPaper(input.bikeImageUrl),
        );
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialog) => Dialog(
            insetPadding: const EdgeInsets.all(14),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(children: [
                ListTile(
                  title: Text('Presupuesto · $number · v${document.version}'),
                  trailing: const CloseButton(),
                ),
                Expanded(
                  child: PdfPreview(
                    build: (_) async => pdf,
                    pdfFileName: input.fileName,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    canDebug: false,
                  ),
                ),
              ]),
            ),
          ),
        );
    }
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('No se pudo abrir el documento')),
    );
  }
}
