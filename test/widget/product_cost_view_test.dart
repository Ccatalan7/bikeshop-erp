import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/inventory/models/product_cost_card.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_cost_tab.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/real_fonts.dart';

/// La pestaña «Costo» de la ficha: costo promedio ponderado con su tarjeta de
/// existencias (lienzo aprobado 2026-12-11).
ProductCostCard _card({bool tracked = true, int rows = 3}) {
  final items = <Map<String, dynamic>>[
    for (var i = 0; i < rows; i++)
      {
        'movement_id': 'm$i',
        'seq': i + 1,
        'occurred_at': DateTime.utc(2026, 9 + (i % 3), 3 + i).toIso8601String(),
        'movement_type': i.isEven ? 'purchase_invoice' : 'sale',
        'direction': i.isEven ? 'in' : 'out',
        'quantity': i.isEven ? 3 : 1,
        'unit_cost': 9000 + i * 500,
        'cost_source': i.isEven ? 'purchase' : 'average',
        'average_cost_after': 9000 + i * 250,
        'stock_after': 3 + i,
        'value_after': (3 + i) * (9000 + i * 250),
        'document_number': i.isEven ? 'FC-${100 + i}' : 'V-${200 + i}',
      },
  ];
  return ProductCostCard.fromJson({
    'product_id': 'p',
    'requested_product_id': 'p',
    'sku': '4524667393948',
    'name': 'Piñón Shimano CS-HG200 8V (12-32)',
    'brand': 'Shimano',
    'tracked': tracked,
    'average_cost': rows == 0 ? null : 9500,
    'ledger_stock': rows == 0 ? null : 5,
    'stock': 5,
    'value': 47500,
    'price': 28000,
    'tax_rate': 19,
    'alternate_codes': ['23310', 'AE0114'],
    'rows': items,
  });
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    await loadRealFonts();
  });

  Future<void> show(WidgetTester tester, ProductCostCard card, double width,
      {Brightness brightness = Brightness.light}) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: brightness,
      ),
      home: Scaffold(body: ProductCostView(card: card)),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('ancho: gráfico y tarjeta de existencias completa',
      (tester) async {
    await show(tester, _card(), 900);
    expect(find.byKey(ProductCostView.chartKey), findsOneWidget);
    expect(find.text('TARJETA DE EXISTENCIAS'), findsOneWidget);
    expect(find.text('Compra FC-100'), findsOneWidget);
    expect(find.text('Venta V-201'), findsOneWidget);
    expect(find.byKey(ProductCostView.fullCardKey), findsNothing);
  });

  testWidgets('angosto: los últimos movimientos y la tarjeta a un toque',
      (tester) async {
    await show(tester, _card(rows: 9), 400, brightness: Brightness.dark);
    expect(find.text('ÚLTIMOS MOVIMIENTOS'), findsOneWidget);
    expect(find.text('TARJETA DE EXISTENCIAS'), findsNothing);
    final full = find.byKey(ProductCostView.fullCardKey);
    await tester.ensureVisible(full);
    await tester.tap(full);
    await tester.pumpAndSettle();
    expect(find.text('TARJETA DE EXISTENCIAS'), findsOneWidget);
  });

  testWidgets('sin movimientos y sin stock propio lo dicen corto',
      (tester) async {
    await show(tester, _card(rows: 0), 900);
    expect(find.textContaining('Sin movimientos todavía'), findsOneWidget);
    await show(tester, _card(tracked: false, rows: 0), 900);
    expect(find.text('Sin tarjeta: no lleva stock propio.'), findsOneWidget);
  });
}
