// Lo que se ve dentro de otra página (la factura al lado de su lista, el trabajo
// en el panel de la tabla) cuenta como abierto, aunque la ruta no lo nombre.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/widgets/open_record_scope.dart';

void main() {
  Workspace tab() =>
      Workspace(id: 'w', title: 'Ventas', initialRoute: '/sales/invoices');

  Widget page(Workspace? workspace, ValueNotifier<String?> open) {
    final body = ValueListenableBuilder<String?>(
      valueListenable: open,
      builder: (context, id, _) => id == null
          ? const Text('lista')
          : OpenRecordScope(route: '/sales/invoices/$id', child: Text(id)),
    );
    return MaterialApp(
      home: Scaffold(
        body: workspace == null
            ? body
            : Provider<Workspace>.value(value: workspace, child: body),
      ),
    );
  }

  testWidgets('sigue a la ficha: aparece, cambia y se va', (tester) async {
    final workspace = tab();
    final open = ValueNotifier<String?>(null);
    await tester.pumpWidget(page(workspace, open));
    expect(workspace.shownRoutes, ['/sales/invoices']);

    open.value = 'a';
    await tester.pump();
    expect(workspace.shownRoutes, ['/sales/invoices/a', '/sales/invoices']);
    open.value = 'b';
    await tester.pump();
    expect(workspace.shownRoutes, ['/sales/invoices/b', '/sales/invoices']);
    open.value = null;
    await tester.pump();
    expect(workspace.shownRoutes, ['/sales/invoices']);
  });

  testWidgets('debajo de otra página no se está viendo', (tester) async {
    final workspace = tab();
    final open = ValueNotifier<String?>('a');
    await tester.pumpWidget(page(workspace, open));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('otra')));
    await tester.pumpAndSettle();
    workspace.currentRoute = '/clientes/c';
    expect(workspace.shownRoutes, ['/clientes/c']);
    navigator.pop();
    await tester.pumpAndSettle();
    workspace.currentRoute = '/sales/invoices';
    expect(workspace.shownRoutes.first, '/sales/invoices/a');
  });

  testWidgets('fuera de una pestaña no hace nada', (tester) async {
    await tester.pumpWidget(page(null, ValueNotifier<String?>('a')));
    expect(find.text('a'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('cada pantalla que muestra una ficha adentro dice cuál es', () {
    for (final path in [
      'lib/modules/bikeshop/widgets/pega_detail_view.dart',
      'lib/modules/bikeshop/widgets/pegas_calendar_widget.dart',
      'lib/modules/bikeshop/pages/pegas_table_page.dart',
      'lib/modules/inventory/widgets/product_detail_pane.dart',
      'lib/modules/purchases/pages/purchase_invoice_list_page.dart',
      'lib/modules/sales/pages/invoice_list_page.dart',
      'lib/modules/sales/widgets/customer_quote_detail_view.dart',
    ]) {
      expect(File(path).readAsStringSync(), contains('OpenRecordScope('),
          reason: path);
    }
  });
}
