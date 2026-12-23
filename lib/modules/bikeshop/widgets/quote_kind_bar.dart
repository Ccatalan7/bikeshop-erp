import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_money_text.dart';
import '../models/quote_kind.dart';

/// Esencial, Recomendado y Completo, con lo que suma cada uno: lo que cambia es
/// cuánto se hace ahora. En el Diagnóstico rápido y en «Ajustar presupuesto».
class QuoteKindBar extends StatelessWidget {
  const QuoteKindBar({
    super.key,
    required this.kinds,
    required this.selected,
    required this.onSelected,
  });

  final List<QuoteKindTotal> kinds;
  final String? selected;
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, kind) in kinds.indexed) ...[
              if (index > 0)
                VerticalDivider(width: 1, color: scheme.outlineVariant),
              Expanded(child: _cell(scheme, kind, kind.key == selected)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cell(ColorScheme scheme, QuoteKindTotal kind, bool chosen) {
    final color = chosen ? scheme.surface : scheme.onSurface;
    final amount =
        '${kind.about ? '≈ ' : ''}${VbMoneyText.formatClp(kind.total)}';
    final tap = onSelected == null ? null : () => onSelected!(kind.key);
    return Semantics(
      key: ValueKey('quote-kind-${kind.key}'),
      label: '${kind.label} · $amount',
      inMutuallyExclusiveGroup: true,
      selected: chosen,
      button: true,
      excludeSemantics: true,
      onTap: tap,
      child: Ink(
        color: chosen ? scheme.onSurface : null,
        child: InkWell(
          onTap: tap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(kind.label,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: chosen
                                ? scheme.surface
                                : scheme.onSurfaceVariant)),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(amount,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: color)),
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
