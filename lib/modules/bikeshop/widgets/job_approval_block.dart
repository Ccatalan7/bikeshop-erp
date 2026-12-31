import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../models/bikeshop_models.dart';
import '../models/job_quote_version.dart';
import '../services/chat_review_service.dart'
    show chatReviewMoney, chatReviewWhen;
import '../services/job_quote_lines.dart';
import '../services/job_approval_service.dart';

/// La aprobación del trabajo en un bloque (B1.4 del plan del ciclo del
/// trabajo): arriba del menú de estado de la tabla y en el formulario.
///
/// Dice el estado con etiquetas y cifras, no con frases: «Sin aprobación ·
/// Presupuesto $50.000», «Aprobado · WhatsApp · jue 04-12, 12:36 · $43.000».
/// Aprobar no congela nada (B1.3): si el total cambió, la diferencia va a la
/// vista y quien atiende decide.
class JobApprovalBlock extends StatelessWidget {
  const JobApprovalBlock({
    super.key,
    required this.job,
    required this.approval,
    this.onRegister,
    this.onUndo,
    this.onSendQuote,
    this.onAdjust,
    this.onReject,
    this.onReopen,
    this.busy = false,
    this.density,
    this.quoteHistory,
  });

  final MechanicJob job;
  final JobApproval? approval;

  /// Las versiones del presupuesto que le llegaron al cliente (flujo del
  /// trabajo, bloque 2): «Enviado v1» y lo que cambió desde el envío.
  final JobQuoteHistory? quoteHistory;

  /// «Registrar aprobación ▾»: en persona, por teléfono o autorización del
  /// taller.
  final ValueChanged<JobApprovalChannel>? onRegister;
  final ValueChanged<JobApproval>? onUndo;
  final VoidCallback? onSendQuote;

  /// «Ajustar»: lo encontró caro y algo queda para después. Sólo con el
  /// presupuesto enviado y sin respuesta.
  final VoidCallback? onAdjust;

  /// «No aceptó», con su motivo.
  final VoidCallback? onReject;

  /// Un presupuesto rechazado o vencido se reabre con motivo.
  final VoidCallback? onReopen;
  final bool busy;
  final VbDensity? density;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final current = approval;
    final rejected = job.quotationStatus == QuotationStatus.rejected;
    // Vencido también por fecha: la base ya no lo deja enviar, aunque nadie lo
    // haya marcado (`job_quote_state_refusal_internal`). Reabrir es para el que
    // quedó cerrado; el que venció solo se extiende en su fecha.
    final expired = job.effectiveQuotationStatus == QuotationStatus.expired;
    final closedAsExpired = job.quotationStatus == QuotationStatus.expired;
    final legacyApproved =
        current == null && job.quotationStatus == QuotationStatus.approved;

    final VinabikeSemanticTone tone;
    final String headline;
    final String? detail;
    String? note;
    String? pending;
    // Lo de hoy supera lo aprobado: el sí a ese cambio se registra igual que
    // el primero (B3.2); la base lo anota como cambio.
    var increase = false;
    // Lo que cambió desde la última versión que le llegó al cliente.
    var changeLines = const <String>[];
    final sent = quoteHistory?.latest;
    final changedSinceSent = quoteHistory?.pending;
    final versions = quoteHistory?.versions ?? const <JobQuoteVersion>[];
    if (current != null) {
      tone = roles.success;
      headline = current.headline;
      detail = jobApprovalDetail(current);
      note = current.channel == JobApprovalChannel.erp ? null : current.note;
      final difference = current.differenceAgainst(job.totalCost);
      if (difference != null && difference.abs() >= 1) {
        increase = difference > 0;
        pending = difference > 0
            ? '+${chatReviewMoney(difference)} sin aprobar'
            : '${chatReviewMoney(difference)} bajo lo aprobado';
      }
    } else if (rejected) {
      tone = roles.danger;
      headline = 'No aceptó';
      detail = '${job.proposalDocumentLabel} ${chatReviewMoney(job.totalCost)}';
    } else if (expired) {
      tone = roles.neutral;
      headline =
          job.isServiceBudget ? 'Presupuesto vencido' : 'Cotización vencida';
      detail = chatReviewMoney(job.totalCost);
    } else if (legacyApproved) {
      tone = roles.success;
      headline = 'Aprobado';
      detail = chatReviewMoney(job.totalCost);
    } else if (sent != null && changedSinceSent != null) {
      tone = roles.warning;
      headline = 'Enviado v${sent.version} · ${chatReviewMoney(sent.total)}';
      detail = 'Hoy ${chatReviewMoney(changedSinceSent.total)}';
      changeLines = jobQuoteChangeLines(changedSinceSent.changes);
    } else if (sent != null) {
      tone = roles.neutral;
      headline = 'Enviado v${sent.version}';
      detail = [
        chatReviewWhen(sent.lastSentAt),
        chatReviewMoney(sent.total),
        if (sent.sends > 1) '${sent.sends} envíos',
      ].join(' · ');
    } else {
      tone = roles.warning;
      headline = job.totalCost <= 0 ? 'Sin presupuesto' : 'Sin aprobación';
      detail = job.totalCost <= 0
          ? null
          : '${job.proposalDocumentLabel} ${chatReviewMoney(job.totalCost)}';
    }
    // Con más de una versión, cada una con su total.
    final versionTrail = versions.length > 1
        ? [
            for (final version in versions.reversed)
              'v${version.version} ${chatReviewMoney(version.total)}',
          ].join(' · ')
        : null;

    final actions = <Widget>[
      if (current != null && onUndo != null)
        VbButton(
          label: 'Deshacer',
          variant: VbButtonVariant.text,
          density: density,
          busy: busy,
          onPressed: busy ? null : () => onUndo!(current),
        ),
      if ((rejected || closedAsExpired) && onReopen != null)
        VbButton(
          label: 'Reabrir',
          variant: VbButtonVariant.secondary,
          density: density,
          busy: busy,
          onPressed: busy ? null : onReopen,
        ),
      // Enviado y sin cambios no se ofrece otra vez; cambiado, se reenvía.
      if (current == null &&
          !rejected &&
          !expired &&
          !legacyApproved &&
          job.totalCost > 0 &&
          (sent == null || changedSinceSent != null) &&
          onSendQuote != null)
        VbButton(
          label: sent == null ? 'Enviar presupuesto' : 'Reenviar presupuesto',
          icon: Icons.send_outlined,
          variant: sent == null
              ? VbButtonVariant.secondary
              : VbButtonVariant.primary,
          density: density,
          onPressed: busy ? null : onSendQuote,
        ),
      if (current == null &&
          !rejected &&
          !expired &&
          !legacyApproved &&
          sent != null &&
          onAdjust != null)
        VbButton(
          key: const ValueKey('job-approval-adjust'),
          label: 'Ajustar',
          semanticLabel: 'Ajustar presupuesto',
          variant: VbButtonVariant.secondary,
          density: density,
          onPressed: busy ? null : onAdjust,
        ),
      if ((current == null || increase) && !rejected && onRegister != null)
        JobApprovalRegisterMenu(
          density: density,
          busy: busy,
          // Con «Reenviar presupuesto» como principal, el sí va con borde.
          variant: current == null && sent != null && changedSinceSent != null
              ? VbButtonVariant.secondary
              : VbButtonVariant.primary,
          onRegister: onRegister!,
          // «No aceptó…» rechaza el presupuesto entero; lo que no acepta de un
          // cambio se marca en su línea (B3.1).
          onReject: current != null || legacyApproved || closedAsExpired
              ? null
              : onReject,
        ),
    ];

    return Semantics(
      container: true,
      label: [
        headline,
        if (detail != null) detail,
        ...changeLines,
        if (versionTrail != null) versionTrail,
        if (pending != null) pending
      ].join(' · '),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tone.border),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        current != null || legacyApproved
                            ? Icons.verified_outlined
                            : rejected
                                ? Icons.block_outlined
                                : changedSinceSent != null && sent != null
                                    ? Icons.change_circle_outlined
                                    : sent != null
                                        ? Icons.send_outlined
                                        : Icons.pending_actions_outlined,
                        size: 16,
                        color: tone.accent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        headline,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tone.onContainer,
                        ),
                      ),
                    ],
                  ),
                  if (detail != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tone.onContainer,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (note != null) ...[
                    const SizedBox(height: 2),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                  for (final line in changeLines.take(3)) ...[
                    const SizedBox(height: 2),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: tone.onContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                  if (changeLines.length > 3) ...[
                    const SizedBox(height: 2),
                    Text(
                      'y ${changeLines.length - 3} más',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tone.onContainer,
                      ),
                    ),
                  ],
                  if (versionTrail != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      versionTrail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (pending != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      pending,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: roles.warning.onContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (actions.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
          ],
        ),
      ),
    );
  }
}

/// «Registrar aprobación ▾»: en persona, por teléfono, por WhatsApp o
/// autorización del taller, y «No aceptó…» si se pasa [onReject]. Lo usan el bloque de la
/// aprobación y la barra «Aprobado · Actual» del formulario.
class JobApprovalRegisterMenu extends StatelessWidget {
  const JobApprovalRegisterMenu({
    super.key,
    required this.onRegister,
    required this.busy,
    this.onReject,
    this.density,
    this.variant = VbButtonVariant.primary,
  });

  final ValueChanged<JobApprovalChannel> onRegister;
  final VoidCallback? onReject;
  final bool busy;
  final VbDensity? density;

  /// Lleno cuando es el camino que el taller usó la última vez con el
  /// cliente; con borde cuando otro botón de la barra lo es (B3.3).
  final VbButtonVariant variant;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        for (final channel in JobApprovalChannel.registrable)
          MenuItemButton(
            leadingIcon: Icon(switch (channel) {
              JobApprovalChannel.inPerson => Icons.storefront_outlined,
              JobApprovalChannel.phone => Icons.call_outlined,
              JobApprovalChannel.whatsappText => Icons.chat_outlined,
              _ => Icons.handyman_outlined,
            }),
            onPressed: () => onRegister(channel),
            child: Text(channel.label),
          ),
        if (onReject != null) ...[
          const Divider(height: 8),
          MenuItemButton(
            leadingIcon: const Icon(Icons.block_outlined),
            onPressed: onReject,
            child: const Text('No aceptó…'),
          ),
        ],
      ],
      builder: (context, controller, _) => VbButton(
        label: 'Registrar aprobación',
        icon: Icons.expand_more,
        variant: variant,
        density: density,
        busy: busy,
        onPressed: busy
            ? null
            : () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// «Deshacer aprobación»: el motivo es opcional. Devuelve nulo si se canceló.
Future<String?> showJobApprovalUndoDialog(
  BuildContext context, {
  required String jobNumber,
  required JobApproval approval,
}) =>
    showJobReasonDialog(
      context,
      title: 'Deshacer aprobación · $jobNumber',
      detail: '${approval.headline} · ${jobApprovalDetail(approval)}',
      confirmLabel: 'Deshacer',
    );

/// Un diálogo con un motivo opcional: devuelve nulo si se canceló y el texto
/// (quizás vacío) si se confirmó. El campo vive en el diálogo y se suelta
/// cuando el diálogo termina de cerrarse: soltarlo al volver de
/// `showDialog` lo dejaba usado mientras se cerraba (B3.1, 2026-12-07).
Future<String?> showJobReasonDialog(
  BuildContext context, {
  required String title,
  required String detail,
  required String confirmLabel,
  Key? fieldKey,
  Key? confirmKey,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _JobReasonDialog(
        title: title,
        detail: detail,
        confirmLabel: confirmLabel,
        fieldKey: fieldKey,
        confirmKey: confirmKey,
      ),
    );

class _JobReasonDialog extends StatefulWidget {
  const _JobReasonDialog({
    required this.title,
    required this.detail,
    required this.confirmLabel,
    this.fieldKey,
    this.confirmKey,
  });

  final String title;
  final String detail;
  final String confirmLabel;
  final Key? fieldKey;
  final Key? confirmKey;

  @override
  State<_JobReasonDialog> createState() => _JobReasonDialogState();
}

class _JobReasonDialogState extends State<_JobReasonDialog> {
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.detail,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: widget.fieldKey,
              controller: _reason,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Motivo',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: widget.confirmKey,
          onPressed: () => Navigator.pop(context, _reason.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
