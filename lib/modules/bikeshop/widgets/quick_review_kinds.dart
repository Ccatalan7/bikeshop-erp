import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_money_text.dart';
import '../services/quick_review_service.dart';

/// Desde qué presupuesto van las líneas que siguen.
class ReviewGroupTitle extends StatelessWidget {
  const ReviewGroupTitle({super.key, required this.group, required this.waits});

  final String group;

  /// El presupuesto elegido no las lleva.
  final bool waits;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 4),
        child: Row(children: [
          Text(
            switch (group) {
              'essential' => 'Esencial',
              'recommended' => 'Recomendado',
              _ => 'Puede esperar',
            },
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: waits ? scheme.onSurfaceVariant : scheme.primary),
          ),
          const SizedBox(width: 10),
          Expanded(child: Divider(height: 1, color: scheme.outlineVariant)),
        ]),
      ),
    );
  }
}

/// Más o menos trabajo en la misma pieza: tocar la línea abre las alternativas.
class ReviewWorkMenu extends StatelessWidget {
  const ReviewWorkMenu({
    super.key,
    required this.item,
    required this.onSelected,
    required this.child,
  });

  final ReviewProposalItem item;
  final ValueChanged<String> onSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: ValueKey('quick-work-${item.slot}'),
      tooltip: 'Cambiar el trabajo · ${item.name}',
      position: PopupMenuPosition.under,
      initialValue: item.workId,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final work in item.works)
          PopupMenuItem(
            value: work.id,
            child: Row(children: [
              Expanded(
                child: Text(work.name,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: work.id == item.workId
                            ? FontWeight.w800
                            : FontWeight.w600)),
              ),
              const SizedBox(width: 20),
              Text(VbMoneyText.formatClp(work.price),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
            ]),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            heightFactor: 1,
            child: child,
          ),
        ),
      ),
    );
  }
}
