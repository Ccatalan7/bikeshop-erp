import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/expense_entry_check.dart';

/// «Ya está anotado»: el gasto que se está escribiendo ya existe. Avisa y no
/// detiene: dos compras iguales el mismo día también pasan.
class ExpenseNotedStrip extends StatelessWidget {
  const ExpenseNotedStrip({super.key, required this.noted, this.onOpen});

  final NotedExpense noted;

  /// Sin esto no hay «Ver ›»: en el teléfono, salir del panel borra lo escrito.
  final VoidCallback? onOpen;

  static final _day = DateFormat('d MMM', 'es');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = VinabikeThemeRoles.of(context).warning;
    final small = theme.textTheme.bodySmall?.copyWith(color: tone.onContainer);
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.container,
          border: Border.symmetric(horizontal: BorderSide(color: tone.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 9, 8, 10),
          child: Row(
            children: [
              Icon(Icons.copy_all_rounded, size: 20, color: tone.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Ya está anotado',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: tone.onContainer,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      [
                        noted.number,
                        if (noted.supplier != null) noted.supplier!,
                        jobStepMoney(noted.total.toDouble()),
                        _day.format(noted.day).replaceAll('.', ''),
                      ].join(' · '),
                      style: small?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (noted.text case final text?)
                      Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small,
                      ),
                  ],
                ),
              ),
              if (onOpen != null)
                TextButton(
                  onPressed: onOpen,
                  style: TextButton.styleFrom(
                    foregroundColor: tone.onContainer,
                    minimumSize: const Size(64, 48),
                  ),
                  child: const Text('Ver ›'),
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
