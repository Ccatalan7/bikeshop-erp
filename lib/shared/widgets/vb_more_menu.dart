import 'package:flutter/material.dart';

import '../services/screen_opens.dart';

/// Una cosa de «⋯».
@immutable
class VbMoreAction {
  const VbMoreAction(
    this.label,
    this.onTap, {
    this.icon,
    this.isOn,
    this.startsGroup = false,
    this.isDestructive = false,
    this.counts,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  /// `null`: hace algo. Con valor, está encendida o apagada y lo dice.
  final bool? isOn;
  final bool startsGroup;

  /// Va al final y separada.
  final bool isDestructive;

  /// Con qué nombre se cuenta cada uso («gastos:reembolso»), para saber después
  /// qué merece estar a la vista y qué se borra ([ScreenOpens]).
  final String? counts;
}

/// «⋯»: lo que se usa a veces, siempre a la vista y al lado de lo suyo (dueño,
/// 2026-12-29). Desde tres cosas; con una o dos, van escritas.
class VbMoreMenu extends StatelessWidget {
  const VbMoreMenu({
    super.key,
    required this.actions,
    this.tooltip = 'Más opciones',
    this.enabled = true,
  });

  final List<VbMoreAction> actions;
  final String tooltip;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopupMenuButton<VbMoreAction>(
      tooltip: tooltip,
      enabled: enabled,
      icon: const Icon(Icons.more_horiz),
      position: PopupMenuPosition.under,
      onSelected: (action) {
        if (action.counts case final name?) ScreenOpens.shared.panel(name);
        action.onTap();
      },
      itemBuilder: (context) => [
        for (final action in actions) ...[
          if (action.startsGroup) const PopupMenuDivider(height: 9),
          PopupMenuItem(
            value: action,
            child: Row(children: [
              SizedBox(
                width: 30,
                child: switch (action.isOn) {
                  true => Icon(Icons.check, size: 20, color: scheme.primary),
                  false => null,
                  null => Icon(action.icon,
                      size: 20,
                      color: action.isDestructive
                          ? scheme.error
                          : scheme.onSurfaceVariant),
                },
              ),
              Expanded(
                child: Text(action.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: action.isDestructive ? scheme.error : null)),
              ),
            ]),
          ),
        ],
      ],
    );
  }
}
