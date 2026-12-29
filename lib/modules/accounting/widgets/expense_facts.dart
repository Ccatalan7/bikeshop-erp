import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';

/// Un dato de un gasto: su nombre y lo que dice.
@immutable
class ExpenseFact {
  const ExpenseFact(this.label, this.values, {this.onTap});

  final String label;

  /// Uno por línea: un gasto pagado de dos maneras trae dos.
  final List<String> values;

  /// Lleva a lo que nombra: la compra, el proveedor, el archivo.
  final VoidCallback? onTap;
}

/// Los datos en columnas, según el ancho que haya: el nombre a la izquierda y lo
/// que dice a la derecha, como en la forma de anotar.
class ExpenseFacts extends StatelessWidget {
  const ExpenseFacts({super.key, required this.facts, required this.columns});

  final List<ExpenseFact> facts;
  final int columns;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var first = 0; first < facts.length; first += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = first; i < first + columns; i++) ...[
                    if (i > first) const SizedBox(width: 40),
                    Expanded(
                      child: i < facts.length
                          ? _Fact(facts[i])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
}

class _Fact extends StatelessWidget {
  const _Fact(this.fact);

  final ExpenseFact fact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final opens = fact.onTap != null;
    return MergeSemantics(
      child: Semantics(
        button: opens,
        child: InkWell(
          key: ValueKey('expense-fact-${fact.label}'),
          onTap: fact.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(
                      color: VinabikeThemeRoles.of(context).hairline)),
            ),
            child: Row(children: [
              Text(fact.label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final value in fact.values)
                      Text(
                        value,
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: opens ? scheme.primary : null,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              if (opens) ...[
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 20, color: scheme.primary),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// El encabezado de una página de Gastos en el computador. En el teléfono el
/// título va en la cabecera de la app.
class ExpensePageTitle extends StatelessWidget {
  const ExpensePageTitle({
    super.key,
    required this.title,
    required this.number,
    required this.onBack,
    this.actions = const [],
  });

  final String title;

  /// El folio, para nombrarlo sin confundirse.
  final String number;
  final VoidCallback onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(children: [
        IconButton(
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver',
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title,
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
              ),
              Text(number,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
        for (final action in actions) ...[const SizedBox(width: 12), action],
      ]),
    );
  }
}

/// El gasto no se pudo leer, o ya no está.
class ExpenseUnread extends StatelessWidget {
  const ExpenseUnread({super.key, required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          VbButton(label: 'Reintentar', onPressed: onRetry),
        ]),
      );
}
