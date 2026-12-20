import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/widgets/expandable_menu_item.dart';

void main() {
  const items = [
    MenuSubItem(
        icon: Icons.fact_check_outlined,
        title: 'Lo que no puede faltar',
        route: '/purchases/needs',
        opens: ['/purchases/cart']),
    MenuSubItem(
        icon: Icons.receipt_outlined,
        title: 'Facturas de compra',
        route: '/purchases'),
    MenuSubItem(
        icon: Icons.payments_outlined,
        title: 'Pagos',
        route: '/purchases/payments'),
  ];

  Future<String?> marked(WidgetTester tester, String location) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ExpandableMenuItem(
          icon: Icons.shopping_cart_outlined,
          activeIcon: Icons.shopping_cart,
          title: 'Compras',
          subItems: items,
          currentLocation: location,
          isExpanded: true,
          onNavigate: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final selected = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.selected == true)
        .map((s) => s.properties.label)
        .whereType<String>()
        .toList();
    return selected.length == 1 ? selected.single : null;
  }

  testWidgets('el carro marca la pantalla desde la que se abre',
      (tester) async {
    expect(
        await marked(tester, '/purchases/cart/uno'), 'Lo que no puede faltar');
  });

  testWidgets('lo que no tiene dueño sigue en la entrada más cercana',
      (tester) async {
    expect(await marked(tester, '/purchases/42'), 'Facturas de compra');
    expect(await marked(tester, '/purchases/payments/7'), 'Pagos');
    expect(await marked(tester, '/purchases/needs'), 'Lo que no puede faltar');
  });
}
