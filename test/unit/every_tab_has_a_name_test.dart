import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';

/// Una página sin nombre propio le ponía a su pestaña el final de su dirección:
/// «By Customer», «Bank Reconciliation», «PEGAS» (2026-12-30).
void main() {
  test('toda página del ERP le pone nombre a su pestaña', () {
    final source = File('lib/shared/routes/app_router.dart').readAsStringSync();
    // La tienda, entrar y lo de quien programa no abren pestañas del ERP.
    const elsewhere = [
      '/app/', '/shop/', '/tienda', '/producto', '/checkout', '/cuenta', //
      '/carrito', '/pago', '/servicios', '/pedido', '/contacto', '/nosotros',
      '/terminos', '/privacidad', '/devoluciones', '/envios', '/pagina',
      '/worker', '/login', '/registro', '/reset-password', '/debug',
      '/accept-invitation', '/workspace-demo', '/label-printer', '/auth',
      '/taller/bike-encyclopedia',
    ];
    // En castellano, o el nombre del programa.
    const same = {
      'Bicicletas', 'Dashboard', 'Notion', 'Analytics', 'Reportes', 'Gastos',
      'Clientes', 'Taller', 'WhatsApp', 'WhatsApp Web', //
    };
    const id = '0b9d6a52-3c1e-4f0a-9f5e-1a2b3c4d5e6f';
    final unnamed = <String>[];
    for (final match in RegExp(r"path: '(/[^']+)'").allMatches(source)) {
      final route = match[1]!;
      if (elsewhere.any(route.startsWith)) continue;
      final path = route.replaceAll(RegExp(r':\w+'), id);
      final segments = path.split('/').where((part) => part.isNotEmpty);
      final fromAddress = [
        segments.last,
        if (segments.length > 1) segments.elementAt(segments.length - 2),
      ].map((part) => part.replaceAll('-', ' ').toLowerCase());
      final title = getRouteTitle(path);
      if (fromAddress.contains(title.toLowerCase()) && !same.contains(title)) {
        unnamed.add('$route «$title»');
      }
    }
    expect(unnamed, isEmpty, reason: unnamed.join('\n'));
  });
}
