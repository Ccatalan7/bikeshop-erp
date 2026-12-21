import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../../shared/widgets/vb_status_badge.dart';
import '../../../shared/widgets/vb_surface_icon_button.dart';
import '../services/quick_review_service.dart';

/// La propuesta sigue a la hoja. En un borrador vinculado sólo se manejan
/// las líneas de la revisión, nunca un servicio agregado por el mesón.
class QuickReviewProposal extends StatelessWidget {
  const QuickReviewProposal({
    super.key,
    required this.data,
    required this.busy,
    required this.onPass,
    required this.onRemove,
    required this.onRestore,
  });

  final QuickReviewData data;
  final bool busy;
  final VoidCallback onPass;
  final ValueChanged<String> onRemove;
  final ValueChanged<String> onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final draft = data.linked && data.writable;
    final items = [
      for (final item in data.items)
        if (!draft ||
            item.price == null ||
            data.managed(item.slot) ||
            data.removed(item.slot))
          item,
    ];
    final kept = items.where((item) => !data.removed(item.slot));
    final pending = kept.where((item) => item.price == null).length;
    final subtotal = kept.fold<num>(0, (sum, item) => sum + (item.price ?? 0));
    final status = switch (data.status) {
      'sent' => 'Enviado',
      'approved' || 'quote_approved' => 'Aprobado',
      'invoiced' => 'Facturado',
      'quote_expired' => 'Vencido',
      'quote_rejected' => 'Rechazado',
      _ => draft ? 'Por enviar' : null,
    };

    return Material(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Semantics(
                  header: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.description_outlined,
                          size: 18, color: scheme.primary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          draft ? 'Presupuesto' : 'Propuesta del ERP',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: draft ? scheme.onSurface : scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (status != null)
                  VbStatusBadge(
                      label: status,
                      large: true,
                      tone: draft ? VbStatusTone.info : VbStatusTone.neutral),
              ],
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(draft ? 'Sin líneas' : 'Sin propuestas',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ),
            for (final item in items) ...[
              if (item != items.first || draft)
                Divider(height: 1, color: roles.hairline),
              _ProposalLine(
                item: item,
                removed: draft && data.removed(item.slot),
                editable: draft,
                onToggle: busy
                    ? null
                    : () {
                        if (data.removed(item.slot)) {
                          onRestore(item.slot);
                        } else {
                          onRemove(item.slot);
                        }
                      },
              ),
            ],
            if (draft && kept.isNotEmpty) ...[
              Divider(height: 16, color: roles.hairline),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text('Subtotal de la revisión',
                      style: theme.textTheme.labelLarge),
                  if (subtotal > 0)
                    Text(VbMoneyText.formatClp(subtotal),
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                ],
              ),
              if (pending > 0)
                Text('$pending por cotizar',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
            ],
            if (data.writable && !data.linked && items.isNotEmpty) ...[
              const SizedBox(height: 10),
              VbButton(
                key: const ValueKey('quick-pass'),
                label: 'Pasar al presupuesto',
                density: VbDensity.touch,
                expand: true,
                trailingIcon: Icons.arrow_forward,
                busy: busy,
                onPressed: onPass,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProposalLine extends StatelessWidget {
  const _ProposalLine({
    required this.item,
    required this.removed,
    required this.editable,
    required this.onToggle,
  });

  final ReviewProposalItem item;
  final bool removed;
  final bool editable;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = item.name;
    final amount =
        item.price == null ? 'Por cotizar' : VbMoneyText.formatClp(item.price!);
    final detail = [
      if (removed) 'Quitado',
      if (item.detail.isNotEmpty && item.detail != name) item.detail,
    ].join(' · ');
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final strong = theme.textTheme.bodyMedium?.copyWith(
      color: removed ? scheme.onSurfaceVariant : scheme.onSurface,
      fontWeight: FontWeight.w700,
    );
    final price = Text(amount,
        textAlign: TextAlign.end,
        style: (item.price == null ? muted : strong)?.copyWith(
            decoration: removed ? TextDecoration.lineThrough : null));
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: strong),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(detail, style: muted),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              // En la columna angosta o con texto grande, el monto cabe
              // bajo el detalle sin cortar cifras ni achicar la letra.
              final unit = MediaQuery.textScalerOf(context).scale(14);
              if (box.maxWidth < unit * 15 || amount.length > 10) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [label, const SizedBox(height: 4), price],
                );
              }
              return Row(
                children: [
                  Expanded(child: label),
                  const SizedBox(width: 8),
                  price,
                ],
              );
            }),
          ),
          if (editable)
            SizedBox.square(
              dimension: 48,
              child: VbSurfaceIconButton(
                key: ValueKey(removed
                    ? 'quick-restore-${item.slot}'
                    : 'quick-remove-${item.slot}'),
                icon: removed ? Icons.add : Icons.close,
                tooltip: [
                  removed ? 'Volver a poner' : 'Quitar',
                  name,
                  if (item.detail.isNotEmpty && item.detail != name)
                    item.detail,
                ].join(' · '),
                onPressed: onToggle,
              ),
            ),
        ],
      ),
    );
  }
}
