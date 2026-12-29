import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;

/// Una franja arriba del chat de un proveedor: qué es, la cifra que importa, lo
/// que se puede hacer y el detalle que se abre ahí mismo. La usan lo que nos
/// debe y lo que cotizó.
class SupplierChatStrip extends StatelessWidget {
  const SupplierChatStrip({
    super.key,
    required this.name,
    required this.label,
    required this.heading,
    required this.line,
    required this.open,
    required this.compact,
    required this.onToggle,
    this.action,
    this.actionName,
    this.onAction,
    this.children = const [],
  });

  /// Con qué nombre se reconocen sus partes.
  final String name;

  /// Lo que dice el lector de pantalla de la franja entera.
  final String label;
  final String heading;
  final InlineSpan line;
  final bool open;
  final bool compact;

  /// Nulo si no hay más que ver.
  final VoidCallback? onToggle;
  final String? action;
  final String? actionName;
  final VoidCallback? onAction;
  final List<Widget> children;

  static VbDensity densityOf({required bool compact}) =>
      compact ? VbDensity.touch : VbDensity.comfortable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final side = compact ? 12.0 : 18.0;
    return Semantics(
      container: true,
      label: label,
      child: Container(
        key: ValueKey('$name-strip'),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        // Con el detalle abierto, los mensajes siguen a la vista.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.5,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding:
                  EdgeInsets.fromLTRB(side, 8, onToggle == null ? side : 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          heading,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          line,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (action case final action? when onAction != null) ...[
                    const SizedBox(width: 10),
                    // Todas del mismo ancho: pueden ir dos franjas seguidas.
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 116),
                      child: IntrinsicWidth(
                        child: VbButton(
                          key: ValueKey('$name-${actionName ?? 'action'}'),
                          label: action,
                          variant: VbButtonVariant.secondary,
                          density: densityOf(compact: compact),
                          expand: true,
                          onPressed: onAction,
                        ),
                      ),
                    ),
                  ],
                  if (onToggle != null)
                    IconButton(
                      key: ValueKey('$name-toggle'),
                      tooltip: open ? 'Cerrar el detalle' : 'Ver el detalle',
                      onPressed: onToggle,
                      icon: Icon(
                        open ? Icons.expand_less : Icons.expand_more,
                        size: 22,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (open && children.isNotEmpty)
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.fromLTRB(side, 0, side, 6),
                  children: children,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
