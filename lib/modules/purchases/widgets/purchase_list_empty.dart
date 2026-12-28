import 'package:flutter/material.dart';

import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';

/// Por qué la lista de compras no muestra ninguna. Una lectura que va o que falló
/// no dice que no haya compras.
class PurchaseListEmpty extends StatelessWidget {
  const PurchaseListEmpty({
    super.key,
    required this.loaded,
    required this.failed,
    required this.filtered,
    required this.onRetry,
  });

  /// La lista llegó: si está vacía, es cierto.
  final bool loaded;
  final bool failed;

  /// Hay una búsqueda o un filtro puesto.
  final bool filtered;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (!loaded && !failed) {
      return const Center(child: BrandedLoading(size: 96));
    }
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            loaded ? Icons.receipt_long_outlined : Icons.cloud_off_outlined,
            size: 48,
            color: theme.hintColor,
          ),
          const SizedBox(height: 14),
          Text(
            !loaded
                ? 'No cargó'
                : filtered
                    ? 'No se encontraron documentos'
                    : 'No hay facturas de compra',
            style:
                theme.textTheme.titleMedium?.copyWith(color: theme.hintColor),
          ),
          if (!loaded) ...[
            const SizedBox(height: 14),
            VbButton(
              label: 'Reintentar',
              variant: VbButtonVariant.secondary,
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}
