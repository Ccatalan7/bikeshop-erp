import 'package:flutter/material.dart';

import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/operational_status_badge.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/models/bikeshop_models.dart' show jobStatusColorFromHex;
import '../../bikeshop/models/job_quote_version.dart';
import '../services/conversation_jobs_service.dart';

/// La franja del trabajo, arriba del chat (B2.2, R-27): el número y la bici,
/// el estado con el mismo menú de la tabla, lo aprobado y el saldo, y las
/// fases del trabajo con lo que se puede hacer. Con más de un trabajo, el
/// número abre la lista para elegir de cuál se habla.
class ConversationJobStrip extends StatelessWidget {
  const ConversationJobStrip({
    super.key,
    required this.job,
    required this.jobs,
    this.compact = false,
    this.canSendQuote = true,
    this.statusBusy = false,
    this.actionBusy = false,
    this.onPickJob,
    this.onOpenJob,
    this.onStatusTap,
    this.onAction,
    this.onAdjustQuote,
    this.phases,
    this.quote,
  });

  /// El trabajo que se muestra.
  final ConversationJob job;

  /// Todos los trabajos del chat, para elegir otro.
  final List<ConversationJob> jobs;
  final bool compact;

  /// Fuera de WhatsApp no se ofrece «Enviar presupuesto».
  final bool canSendQuote;
  final bool statusBusy;
  final bool actionBusy;
  final ValueChanged<ConversationJob>? onPickJob;
  final VoidCallback? onOpenJob;

  /// Recibe el contexto del estado, para anclar el menú a él.
  final void Function(BuildContext anchorContext)? onStatusTap;

  /// La acción de la franja según la etapa. Nula con las fases leídas de la
  /// base: ahí está todo lo que se puede hacer.
  final ValueChanged<ConversationJobAction>? onAction;

  /// «Ajustar», al lado de lo que se le envió: cuando el cliente encuentra
  /// caro el presupuesto, lo dice por aquí.
  final VoidCallback? onAdjustQuote;

  /// Las fases del trabajo, las mismas de la tabla.
  final Widget? phases;

  /// Las versiones del presupuesto del trabajo (flujo del trabajo, bloque 2).
  final JobQuoteHistory? quote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final approvalLine = conversationJobApprovalLine(job, quote: quote);
    final balanceLine = conversationJobBalanceLine(job);
    final action = conversationJobAction(job, canSendQuote: canSendQuote);
    final money = [
      if (approvalLine != null) approvalLine,
      if (balanceLine != null) balanceLine,
    ].join(' · ');

    final identity = _JobIdentity(
      job: job,
      jobs: jobs,
      compact: compact,
      onPickJob: onPickJob,
      onOpenJob: onOpenJob,
    );
    final status = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // El estado lo puso Claude, o se movió solo.
        AloneMark(
          recordId: job.jobId,
          slot: 'status',
          padding: const EdgeInsets.only(right: 6),
        ),
        _JobStatus(
          job: job,
          compact: compact,
          busy: statusBusy,
          onTap: onStatusTap,
        ),
      ],
    );
    final moneyText = money.isEmpty ? null : _MoneyLine(text: money);
    final actionButton = action == null || onAction == null
        ? null
        : VbButton(
            key: ValueKey('conversation-job-action-${action.name}'),
            label: action.label,
            busy: actionBusy,
            density: compact ? VbDensity.touch : VbDensity.comfortable,
            onPressed: () => onAction!(action),
          );
    final adjustButton = onAdjustQuote == null ||
            !conversationJobQuoteCanBeAdjusted(job, quote: quote)
        ? null
        : _AdjustQuoteButton(onPressed: onAdjustQuote!);

    Widget twoRows() => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: identity),
                const SizedBox(width: 8),
                status,
              ],
            ),
            if (moneyText != null ||
                adjustButton != null ||
                actionButton != null)
              Padding(
                padding: EdgeInsets.only(top: compact ? 0 : 4),
                child: Row(
                  children: [
                    Expanded(child: moneyText ?? const SizedBox.shrink()),
                    if (adjustButton != null) ...[
                      const SizedBox(width: 8),
                      adjustButton,
                    ],
                    if (actionButton != null) ...[
                      const SizedBox(width: 8),
                      actionButton,
                    ],
                  ],
                ),
              ),
            if (phases != null)
              Align(alignment: Alignment.centerLeft, child: phases),
          ],
        );

    Widget oneRow() => Row(
          children: [
            Flexible(child: identity),
            const SizedBox(width: 14),
            status,
            if (moneyText != null) ...[
              const SizedBox(width: 14),
              Flexible(child: moneyText),
            ],
            if (adjustButton != null) ...[
              const SizedBox(width: 10),
              adjustButton,
            ],
            const Spacer(),
            if (phases != null) ...[const SizedBox(width: 12), phases!],
            if (actionButton != null) ...[
              const SizedBox(width: 12),
              actionButton,
            ],
          ],
        );

    return Semantics(
      container: true,
      label: 'Trabajo del chat',
      child: Container(
        key: const ValueKey('conversation-job-strip'),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 18,
          vertical: compact ? 2 : 8,
        ),
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        // En una franja angosta (el chat al lado de la lista, el teléfono)
        // el monto y las fases bajan a su fila: nada se corta.
        child: LayoutBuilder(
          builder: (context, constraints) =>
              compact || constraints.maxWidth < (phases == null ? 760 : 1040)
                  ? twoRows()
                  : oneRow(),
        ),
      ),
    );
  }
}

/// «Ajustar», chico al lado del monto. En el teléfono el toque alcanza 48 de
/// alto, no sólo el botón.
class _AdjustQuoteButton extends StatelessWidget {
  const _AdjustQuoteButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = VbButton(
      key: const ValueKey('conversation-job-adjust-quote'),
      label: 'Ajustar',
      semanticLabel: 'Ajustar presupuesto',
      variant: VbButtonVariant.secondary,
      density: VbDensity.compact,
      onPressed: onPressed,
    );
    if (!ResponsiveViewport.usesCompactShell(context)) return button;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: button,
      ),
    );
  }
}

/// `PG-00743 · Scott Aspect 960`. Con un solo trabajo abre el trabajo; con
/// varios, la lista para elegir.
class _JobIdentity extends StatelessWidget {
  const _JobIdentity({
    required this.job,
    required this.jobs,
    required this.compact,
    this.onPickJob,
    this.onOpenJob,
  });

  final ConversationJob job;
  final List<ConversationJob> jobs;
  final bool compact;
  final ValueChanged<ConversationJob>? onPickJob;
  final VoidCallback? onOpenJob;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bike = job.bikeTitle;
    final openCount = jobs.where((candidate) => candidate.isOpen).length;
    final canPick = jobs.length > 1 && onPickJob != null;

    final label = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: job.numberLabel,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
          if (bike != null)
            TextSpan(
              text: ' · $bike',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
    );

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: label),
        if (canPick) ...[
          const SizedBox(width: 6),
          _CountBadge(count: openCount > 1 ? openCount : jobs.length),
          Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ],
    );

    final minHeight = compact ? 48.0 : 36.0;
    if (canPick) {
      return MenuAnchor(
        menuChildren: [
          for (final candidate in jobs)
            MenuItemButton(
              key: ValueKey('conversation-job-pick-${candidate.jobId}'),
              leadingIcon: Icon(
                candidate.jobId == job.jobId
                    ? Icons.check_rounded
                    : Icons.circle_outlined,
                size: 18,
                color: candidate.jobId == job.jobId
                    ? scheme.primary
                    : jobStatusColorFromHex(candidate.statusColor),
              ),
              onPressed: () => onPickJob!(candidate),
              child: _JobMenuLabel(job: candidate),
            ),
        ],
        builder: (context, controller, _) => Semantics(
          button: true,
          label: 'Elegir trabajo del chat',
          child: InkWell(
            key: const ValueKey('conversation-job-picker'),
            borderRadius: BorderRadius.circular(8),
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: Align(alignment: Alignment.centerLeft, child: row),
            ),
          ),
        ),
      );
    }
    return Semantics(
      button: onOpenJob != null,
      label: onOpenJob == null ? null : 'Ver trabajo ${job.numberLabel}',
      child: InkWell(
        key: const ValueKey('conversation-job-open'),
        borderRadius: BorderRadius.circular(8),
        onTap: onOpenJob,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Align(alignment: Alignment.centerLeft, child: row),
        ),
      ),
    );
  }
}

class _JobMenuLabel extends StatelessWidget {
  const _JobMenuLabel({required this.job});

  final ConversationJob job;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final detail = [
      if (job.bikeTitle != null) job.bikeTitle!,
      if (job.statusName != null) job.statusName!,
    ].join(' · ');
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: job.numberLabel,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (detail.isNotEmpty)
              TextSpan(
                text: '  $detail',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        semanticsLabel: '$count trabajos',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: scheme.onSecondaryContainer,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// El estado, en el chip de la tabla.
class _JobStatus extends StatelessWidget {
  const _JobStatus({
    required this.job,
    required this.compact,
    required this.busy,
    this.onTap,
  });

  final ConversationJob job;
  final bool compact;
  final bool busy;
  final void Function(BuildContext anchorContext)? onTap;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (anchorContext) {
        final tap = onTap == null || busy ? null : () => onTap!(anchorContext);
        final badge = OperationalStatusBadge(
          key: const ValueKey('conversation-job-status'),
          label: job.statusName ?? job.statusCode ?? 'Sin estado',
          accentColor: jobStatusColorFromHex(job.statusColor),
          maxWidth: compact ? 168 : 200,
          compact: compact,
          hug: true,
          tooltip: tap == null ? null : 'Cambiar estado',
          onTap: tap,
        );
        final content = busy
            ? Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(opacity: 0.55, child: badge),
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              )
            : badge;
        if (!compact) return content;
        // En el teléfono el toque alcanza 48 de alto, no sólo el chip.
        return Semantics(
          button: tap != null,
          label: tap == null ? null : 'Cambiar estado',
          child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(widthFactor: 1, child: content),
            ),
          ),
        );
      },
    );
  }
}

/// `Aprobado $43.000 · Saldo $43.000`, con las cifras marcadas.
class _MoneyLine extends StatelessWidget {
  const _MoneyLine({required this.text});

  final String text;

  static final _figure = RegExp(r'[+-]?\$[0-9.]+');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in _figure.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(
      TextSpan(children: spans),
      key: const ValueKey('conversation-job-money'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13.5,
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
