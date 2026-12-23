import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../../shared/widgets/vb_status_badge.dart';
import '../../../shared/widgets/vb_surface_icon_button.dart';
import '../services/quick_review_service.dart';
import 'quick_review_kinds.dart';
import 'quick_review_part_choice.dart';
import 'quote_kind_bar.dart';

/// La propuesta sigue a la hoja. En un borrador vinculado sólo se manejan
/// las líneas de la revisión, nunca un servicio agregado por el mesón.
class QuickReviewProposal extends StatelessWidget {
  const QuickReviewProposal({
    super.key,
    required this.data,
    required this.pending,
    required this.desktop,
    required this.busy,
    required this.onPass,
    required this.onRemove,
    required this.onRestore,
    required this.onOpenJob,
    required this.loadParts,
    required this.onChoose,
    required this.onDrivetrain,
    this.partsRevision = 0,
    this.kind,
    this.onKind,
  });

  final QuickReviewData data;

  /// Cuál de los presupuestos se ve, y elegir otro.
  final String? kind;
  final ValueChanged<String>? onKind;

  /// Todavía quedan partes por revisar.
  final bool pending;
  final bool desktop;
  final bool busy;
  final VoidCallback onPass;
  final ValueChanged<String> onRemove;
  final ValueChanged<String> onRestore;
  final VoidCallback onOpenJob;
  final Future<ReviewParts> Function(ReviewProposalItem item) loadParts;

  /// Con nulo, suelta el repuesto elegido.
  final void Function(String slot, String? productId) onChoose;
  final Future<void> Function(String config) onDrivetrain;

  /// Con otra, las opciones se vuelven a leer.
  final int partsRevision;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final draft = data.linked && data.writable;
    final several = data.kinds.length > 1;
    final items = data.itemsFor(kind);
    final kept = items.where((item) =>
        !item.outside && !data.removed(item.slot) && !data.covered(item.slot));
    final open = kept.where((item) => item.price == null).length;
    final subtotal = kept.fold<num>(0, (sum, item) => sum + (item.price ?? 0));
    final openStyle = TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant);
    final status = switch (data.status) {
      'sent' => 'Enviado',
      'approved' || 'quote_approved' => 'Aprobado',
      'invoiced' => 'Facturado',
      'quote_expired' => 'Vencido',
      'quote_rejected' => 'Rechazado',
      _ => draft ? 'Por enviar' : null,
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(
          desktop ? 18 : 16, desktop ? 14 : 12, desktop ? 18 : 16, 14),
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
                label: draft ? 'Presupuesto' : 'Propuesta del ERP',
                excludeSemantics: true,
                child: draft
                    ? Text('Presupuesto',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.receipt_long_outlined,
                              size: 17, color: scheme.primary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'PROPUESTA DEL ERP',
                              style: TextStyle(
                                fontSize: 11.5,
                                letterSpacing: 1.3,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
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
          SizedBox(height: desktop ? 6 : 4),
          if (several)
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: QuoteKindBar(
                  kinds: data.kinds,
                  selected: kind,
                  onSelected: busy || !data.writable ? null : onKind),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Text(
                  pending ? 'Sin propuestas por ahora' : 'Sin propuestas',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant)),
            ),
          for (final (index, item) in items.indexed) ...[
            if (several && (index == 0 || items[index - 1].group != item.group))
              ReviewGroupTitle(group: item.group!, waits: item.outside)
            else if ((desktop || draft) && index > 0)
              Divider(height: 1, color: roles.hairline),
            _ProposalLine(
              item: item,
              desktop: desktop,
              covered: data.covered(item.slot),
              removed:
                  draft && data.removed(item.slot) && !data.covered(item.slot),
              draft: draft,
              onWork: busy || !draft ? null : (id) => onChoose(item.slot, id),
              onToggle: busy
                  ? null
                  : () => item.outside || data.removed(item.slot)
                      ? onRestore(item.slot)
                      : item.productId != null
                          ? onChoose(item.slot, null)
                          : onRemove(item.slot),
            ),
            if (data.chooses &&
                item.part &&
                item.productId == null &&
                !item.outside &&
                !data.covered(item.slot) &&
                !data.removed(item.slot))
              QuickReviewPartChoice(
                key: ValueKey('quick-parts-${item.slot}-$partsRevision'),
                item: item,
                desktop: desktop,
                busy: busy,
                load: () => loadParts(item),
                onChoose: (id) => onChoose(item.slot, id),
                onDrivetrain: onDrivetrain,
              ),
          ],
          if (draft && kept.isNotEmpty) ...[
            Divider(height: 1, color: roles.hairline),
            Padding(
              // Los 48 del botón de cada fila: el total cae en su columna.
              padding: const EdgeInsets.fromLTRB(0, 10, 48, 10),
              child: ReviewAmountRow(
                label: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Total de la revisión',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w800)),
                    if (open > 0 && subtotal > 0) ...[
                      const SizedBox(height: 2),
                      Text('+ $open por cotizar', style: openStyle),
                    ],
                  ],
                ),
                value: subtotal > 0
                    ? Text(VbMoneyText.formatClp(subtotal),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800))
                    : Text('$open por cotizar', style: openStyle),
              ),
            ),
          ],
          if (data.passes) ...[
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
          ] else if (draft || items.isNotEmpty) ...[
            const SizedBox(height: 8),
            VbButton(
              key: const ValueKey('quick-open-job'),
              label: 'Abrir trabajo',
              density: VbDensity.touch,
              variant: VbButtonVariant.secondary,
              expand: true,
              onPressed: onOpenJob,
            ),
          ],
        ],
      ),
    );
  }
}

class _ProposalLine extends StatelessWidget {
  const _ProposalLine({
    required this.item,
    required this.desktop,
    required this.covered,
    required this.removed,
    required this.draft,
    required this.onToggle,
    this.onWork,
  });

  final ValueChanged<String>? onWork;
  final ReviewProposalItem item;
  final bool desktop;
  final bool covered;
  final bool removed;
  final bool draft;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final muted = TextStyle(
        fontSize: 13,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant);
    final waits = item.outside && !covered;
    final strong = TextStyle(
        fontSize: 15,
        height: 1.25,
        fontWeight: removed || waits ? FontWeight.w600 : FontWeight.w700,
        decoration: removed ? TextDecoration.lineThrough : null,
        color: removed || waits ? scheme.onSurfaceVariant : scheme.onSurface);
    // En el teléfono lo visto ya está en la lista de partes, a un dedo. Que el
    // precio lleva la instalación no está en ninguna otra parte.
    final detail = removed
        ? 'Quitado'
        : desktop || draft
            ? item.detail
            : item.installed > 0
                ? ReviewProposalItem.fitted
                : '';
    final risky = item.safety && (removed || waits);
    final works =
        onWork != null && item.works.length > 1 && !covered && !removed;
    Widget label = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: Text(item.name,
                  textWidthBasis: TextWidthBasis.longestLine, style: strong)),
          // Al lado del nombre, también cuando ocupa dos renglones.
          if (works)
            Icon(Icons.expand_more_rounded, size: 20, color: scheme.primary),
        ]),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 2),
          if (risky)
            Row(children: [
              Icon(Icons.warning_amber_rounded,
                  size: 16, color: roles.warning.accent),
              const SizedBox(width: 5),
              Expanded(
                  child: Text(detail,
                      style: muted.copyWith(color: roles.warning.accent))),
            ])
          else
            Text(detail, style: muted),
        ],
      ],
    );
    if (works) {
      label = ReviewWorkMenu(item: item, onSelected: onWork!, child: label);
    }
    final amount = item.price != null
        ? VbMoneyText.formatClp(item.price!)
        : item.estimate != null
            ? '≈ ${VbMoneyText.formatClp(item.estimate!)}'
            : 'Por cotizar';
    final value = covered
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.check, size: 15, color: roles.success.accent),
            const SizedBox(width: 4),
            Flexible(
                child: Text('En el presupuesto',
                    textAlign: TextAlign.end, style: muted)),
          ])
        : Text(amount,
            textAlign: TextAlign.end,
            style: item.price == null
                ? muted.copyWith(
                    decoration: removed ? TextDecoration.lineThrough : null)
                : strong);

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: desktop || draft ? 52 : 38),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              // La línea que se toca trae su propio margen.
              padding: EdgeInsets.symmetric(
                  vertical: works
                      ? 0
                      : desktop || draft
                          ? 8
                          : 4),
              child: ReviewAmountRow(
                  label: label, value: value, besideFrom: covered ? 21 : 15),
            ),
          ),
          // El mismo ancho en todas las filas: los montos quedan en columna.
          if (draft)
            SizedBox.square(
              dimension: 48,
              child: covered
                  ? null
                  : VbSurfaceIconButton(
                      key: ValueKey(removed || waits
                          ? 'quick-restore-${item.slot}'
                          : 'quick-remove-${item.slot}'),
                      icon: removed || waits ? Icons.add : Icons.close,
                      tooltip:
                          '${waits ? 'Agregar' : removed ? 'Volver a poner' : 'Quitar'} · ${item.name}',
                      onPressed: onToggle,
                    ),
            ),
        ],
      ),
    );
  }
}
