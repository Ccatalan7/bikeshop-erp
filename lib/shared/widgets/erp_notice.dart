import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Una dirección que no abre una pantalla: no se tiene ese permiso, o no
/// existe. Va dentro del armazón del ERP, con el menú a la vista.
class ErpNotice extends StatelessWidget {
  const ErpNotice({
    super.key,
    required this.icon,
    required this.headline,
    required this.detail,
  });

  /// Escrita a mano en la página web, o de un enlace antiguo. go_router
  /// mostraba su propio error, en inglés y sin el menú (2026-12-28).
  ErpNotice.missing(Uri address, {super.key})
      : icon = Icons.link_off_rounded,
        headline = 'Página no encontrada',
        detail = address.path;

  final IconData icon;
  final String headline;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 20),
            Text(
              headline,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              detail,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              // return-contract: explicit-destination
              onPressed: () => context.go('/dashboard'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.home_outlined),
              label: const Text('Inicio'),
            ),
          ],
        ),
      ),
    );
  }
}
