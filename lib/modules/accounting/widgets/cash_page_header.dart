import 'package:flutter/material.dart';

/// El título de las páginas de la caja en el escritorio.
class CashPageHeader extends StatelessWidget {
  const CashPageHeader({
    super.key,
    required this.title,
    this.detail,
    this.onBack,
    this.trailing,
  });

  final String title;
  final String? detail;

  /// Nulo si nadie abrió la página: no hay adónde volver.
  final VoidCallback? onBack;

  /// A la derecha: la guía de lo que se hace aquí.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          if (onBack != null) ...[
            Transform.translate(
              // La flecha queda en la línea de lo de abajo.
              offset: const Offset(-10, 0),
              child: SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  tooltip: 'Volver',
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back, size: 20),
                ),
              ),
            ),
          ],
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: title,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: scheme.onSurface,
                  ),
                ),
                if (detail case final detail?)
                  TextSpan(
                    text: '   $detail',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (trailing case final trailing?) trailing,
        ],
      ),
    );
  }
}
