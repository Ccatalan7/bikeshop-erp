import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../services/chat_review_service.dart' show chatReviewMoney;
import '../services/job_line_approvals.dart';
import 'job_approval_block.dart' show showJobReasonDialog;

/// Lo que el cliente no aceptó (B3.1): salió del trabajo, no se cobra y
/// queda como recomendado. Va bajo las líneas, con «Deshacer» para lo que se
/// marcó por error.
class JobDeclinedLines extends StatelessWidget {
  const JobDeclinedLines({
    super.key,
    required this.lines,
    this.onRestore,
    this.busyId,
  });

  final List<JobLineApproval> lines;
  final ValueChanged<JobLineApproval>? onRestore;

  /// La que se está devolviendo.
  final String? busyId;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final tone = roles.neutral;
    final total = lines.fold<double>(
      0,
      (sum, line) => sum + (line.totalPrice ?? 0),
    );
    return Container(
      key: const ValueKey('job-declined-lines'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tone.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Row(
              children: [
                Icon(Icons.block_outlined, size: 16, color: tone.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'No aceptó · ${lines.length}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: tone.onContainer,
                    ),
                  ),
                ),
                Text(
                  chatReviewMoney(total),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: tone.onContainer,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          for (final line in lines)
            _DeclinedLine(
              key: ValueKey('job-declined-line-${line.declinedId}'),
              line: line,
              busy: busyId != null && busyId == line.declinedId,
              onRestore: onRestore == null || busyId != null
                  ? null
                  : () => onRestore!(line),
            ),
        ],
      ),
    );
  }
}

class _DeclinedLine extends StatelessWidget {
  const _DeclinedLine({
    super.key,
    required this.line,
    required this.busy,
    this.onRestore,
  });

  final JobLineApproval line;
  final bool busy;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final detail = jobDeclinedLineDetail(line);
    final name = line.productName.trim().isEmpty
        ? 'Línea sin nombre'
        : line.productName.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              label: [
                'No aceptó',
                name,
                if (detail.isNotEmpty) detail,
                if (line.note != null) line.note!,
              ].join(' · '),
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  if (line.note != null)
                    Text(
                      line.note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          VbButton(
            key: ValueKey('job-declined-restore-${line.declinedId}'),
            label: 'Deshacer',
            variant: VbButtonVariant.text,
            busy: busy,
            semanticLabel: 'Deshacer No aceptó: $name',
            onPressed: onRestore,
          ),
        ],
      ),
    );
  }
}

/// «No aceptó» de una línea: el motivo es opcional. Devuelve nulo si se
/// canceló y el texto (quizás vacío) si se confirmó.
Future<String?> showJobLineDeclineDialog(
  BuildContext context, {
  required String lineName,
  required double quantity,
  required double unitPrice,
}) {
  final quantityText = quantity == quantity.roundToDouble()
      ? quantity.toInt().toString()
      : quantity.toString().replaceAll('.', ',');
  return showJobReasonDialog(
    context,
    title: 'No aceptó · $lineName',
    detail: '$quantityText × ${chatReviewMoney(unitPrice)} · '
        '${chatReviewMoney(quantity * unitPrice)}',
    confirmLabel: 'No aceptó',
    fieldKey: const ValueKey('job-line-decline-note'),
    confirmKey: const ValueKey('job-line-decline-confirm'),
  );
}
