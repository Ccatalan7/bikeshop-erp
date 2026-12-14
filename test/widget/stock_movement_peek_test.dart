import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/inventory/models/product_cost_card.dart';
import 'package:vinabike_erp/modules/inventory/models/stock_movement_detail.dart';
import 'package:vinabike_erp/modules/inventory/services/stock_movement_detail_service.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_cost_tab.dart';
import 'package:vinabike_erp/modules/inventory/widgets/stock_movement_preview.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';
import 'package:vinabike_erp/shared/widgets/record_peek_beside.dart';
import 'package:vinabike_erp/shared/widgets/workspace_shell_scope.dart';

import '../support/real_fonts.dart';

/// Los movimientos de «Costo» se abren sin salir de la ficha: la compra, la
/// venta o el conteo, en un bloque al lado de la tarjeta (dueño, 2026-12-14).
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    await loadRealFonts();
  });

  final block = find.byKey(RecordPeekBeside.blockKey);

  /// La lista a la izquierda y el panel de la ficha a la derecha, como en
  /// Productos.
  Future<_FakeDetails> show(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    double panel = 520,
    int rows = 4,
    Brightness brightness = Brightness.light,
    VoidCallback? onListTap,
    double tabBar = 0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final details = _FakeDetails();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: brightness,
        ),
        builder: (context, child) => RepaintBoundary(
          key: const Key('pantalla'),
          child: WorkspaceShellScope(topInset: tabBar, child: child!),
        ),
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  key: const Key('lista'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onListTap,
                  child: const SizedBox.expand(),
                ),
              ),
              SizedBox(
                width: panel,
                child: ProductCostView(
                  card: _card(rows),
                  movementService: details,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return details;
  }

  Future<void> tapRow(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('una compra se abre al lado, con la tarjeta entera a la vista',
      (tester) async {
    await show(tester);
    await tapRow(tester, 'Compra 1001');

    expect(block, findsOneWidget);
    final panel = tester.getRect(find.byType(ProductCostView));
    final rect = tester.getRect(block);
    expect(rect.right, lessThan(panel.left), reason: 'no tapa la tarjeta');
    expect(rect.left, greaterThan(0));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(900));

    Finder inBlock(String text) =>
        find.descendant(of: block, matching: find.text(text));
    expect(inBlock('COMPRA'), findsOneWidget);
    expect(inBlock('1001'), findsOneWidget);
    expect(inBlock('Pagada'), findsOneWidget);
    expect(inBlock('Proveedor Uno · 18/11/2026'), findsOneWidget);
    expect(inBlock('Recibida 24/11/2026 15:23 · REC-00021'), findsOneWidget);
    expect(inBlock('+6 un.'), findsOneWidget);
    expect(inBlock('stock 1 → 7'), findsOneWidget);
    expect(inBlock('antes \$8.825'), findsOneWidget);
    expect(inBlock('Piñón de prueba 8V'), findsOneWidget);
    expect(inBlock('6 × \$10.990'), findsOneWidget);
    expect(inBlock('\$270.004'), findsNWidgets(2), reason: 'total y pago');
    // El pago guardó sólo el día, a medianoche UTC: no puede salir el 19.
    expect(inBlock('Transferencia · 20/11/2026'), findsOneWidget);
    expect(find.byKey(StockMovementPreview.openKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('una venta muestra lo cobrado, el costo y el margen por unidad',
      (tester) async {
    await show(tester, brightness: Brightness.dark);
    await tapRow(tester, 'Venta 2001');

    Finder inBlock(String text) =>
        find.descendant(of: block, matching: find.text(text));
    expect(inBlock('VENTA'), findsOneWidget);
    expect(inBlock('Trabajo PG-1 · Trek 3900'), findsOneWidget);
    expect(inBlock('−1 un.'), findsOneWidget);
    expect(inBlock('Vendido'), findsOneWidget);
    expect(inBlock('con IVA'), findsOneWidget);
    expect(inBlock('Margen'), findsOneWidget);
    expect(inBlock('\$9.487'), findsOneWidget);
    expect(inBlock('47 %'), findsOneWidget);
    expect(inBlock('Abrir venta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('una pieza vendida dentro de un juego no inventa su margen',
      (tester) async {
    final details = await show(tester);
    details.soldInSet = true;
    await tapRow(tester, 'Venta 2001');
    Finder inBlock(String text) =>
        find.descendant(of: block, matching: find.text(text));
    expect(inBlock('Costo'), findsOneWidget);
    expect(inBlock('Promedio'), findsOneWidget);
    expect(inBlock('Vendido'), findsNothing);
    expect(inBlock('Margen'), findsNothing);
  });

  testWidgets('un conteo se abre aunque no tenga página propia',
      (tester) async {
    await show(tester);
    await tapRow(tester, 'Conteo AJ-00034');

    Finder inBlock(String text) =>
        find.descendant(of: block, matching: find.text(text));
    expect(inBlock('CONTEO'), findsOneWidget);
    expect(inBlock('AJ-00034'), findsOneWidget);
    expect(inBlock('Diferencia'), findsOneWidget);
    expect(inBlock('−\$9.539'), findsOneWidget);
    expect(find.byKey(StockMovementPreview.openKey), findsNothing);
  });

  testWidgets('tocar otra fila cambia el bloque; la misma fila lo cierra',
      (tester) async {
    final details = await show(tester);
    await tapRow(tester, 'Compra 1001');
    await tapRow(tester, 'Venta 2001');
    expect(block, findsOneWidget);
    expect(
      find.descendant(of: block, matching: find.text('VENTA')),
      findsOneWidget,
    );

    // Volver a una fila ya leída no pregunta de nuevo.
    await tapRow(tester, 'Compra 1001');
    expect(details.asked, unorderedEquals(details.asked.toSet()));
    expect(details.asked, containsAll(['compra', 'venta']));

    await tapRow(tester, 'Compra 1001');
    expect(block, findsNothing);
  });

  testWidgets('la fila abierta con el mouse encima conserva su color',
      (tester) async {
    // 2026-12-14: con `hoverColor` transparente la fila quedaba negra.
    await show(tester, brightness: Brightness.dark);
    final row = find.ancestor(
      of: find.text('Compra 1001'),
      matching: find.byType(InkWell),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(row));
    await tester.pumpAndSettle();
    await tapRow(tester, 'Compra 1001');

    final selection =
        VinabikeThemeRoles.of(tester.element(row)).selectionContainer;
    expect(tester.widget<InkWell>(row).hoverColor, selection);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('pantalla')),
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final pixels = await tester.runAsync(() => image!.toByteData());
    // Un punto de la esquina derecha de la fila, sin texto encima.
    final corner = tester.getRect(row).topRight + const Offset(-4, 4);
    final at = (corner.dy.round() * image!.width + corner.dx.round()) * 4;
    expect(
      [for (var i = 0; i < 3; i++) pixels!.getUint8(at + i)],
      [
        (selection.r * 255).round(),
        (selection.g * 255).round(),
        (selection.b * 255).round(),
      ],
    );
  });

  testWidgets('✕, Esc y un clic fuera lo cierran', (tester) async {
    var listTaps = 0;
    await show(tester, onListTap: () => listTaps++);

    await tapRow(tester, 'Compra 1001');
    await tester.tap(find.byKey(StockMovementPreview.closeKey));
    await tester.pumpAndSettle();
    expect(block, findsNothing);

    await tapRow(tester, 'Compra 1001');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(block, findsNothing);

    await tapRow(tester, 'Compra 1001');
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(block, findsNothing);
    expect(listTaps, 1, reason: 'el clic fuera llega a lo que había debajo');
  });

  testWidgets('↑ y ↓ pasan de una fila a otra, ya leídas', (tester) async {
    final details = await show(tester);
    await tapRow(tester, 'Conteo AJ-00034');
    expect(details.asked, containsAll(['inicial', 'conteo', 'compra']));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: block, matching: find.text('COMPRA')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: block, matching: find.text('CONTEO')),
      findsOneWidget,
    );
  });

  testWidgets('mientras lee ya dice qué es, y un error se reintenta',
      (tester) async {
    final details = await show(tester);
    details.hold = Completer<void>();
    await tester.tap(find.text('Compra 1001'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(StockMovementPreview.skeletonKey), findsOneWidget);
    expect(
      find.descendant(of: block, matching: find.text('1001')),
      findsOneWidget,
    );

    details.fail = true;
    details.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No se pudo leer el movimiento'), findsOneWidget);

    details
      ..fail = false
      ..hold = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: block, matching: find.text('Pagada')),
      findsOneWidget,
    );
  });

  testWidgets('una factura larga se pliega y se abre entera en el bloque',
      (tester) async {
    final details = await show(tester);
    details.extraLines = 12;
    await tapRow(tester, 'Compra 1001');
    final more = find.byKey(StockMovementPreview.moreLinesKey);
    expect(more, findsOneWidget);
    expect(find.text('Repuesto 12'), findsNothing);
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Repuesto 12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('al desplazar la tarjeta el bloque sigue a su fila',
      (tester) async {
    await show(tester, rows: 40, size: const Size(1440, 700));
    await tapRow(tester, 'Compra 1001');
    expect(block, findsOneWidget);
    await tester.drag(
      find.descendant(
        of: find.byType(ProductCostView),
        matching: find.byType(SingleChildScrollView).first,
      ),
      const Offset(0, -1400),
    );
    await tester.pumpAndSettle();
    expect(block, findsOneWidget, reason: 'desplazar la tarjeta no lo cierra');
    expect(tester.takeException(), isNull);
  });

  testWidgets('un bloque alto no queda bajo la barra de pestañas',
      (tester) async {
    // La fila del 2026-12-14: arriba del panel y con una factura de 18 líneas,
    // el encabezado del bloque quedaba tapado.
    final details = await show(
      tester,
      size: const Size(1440, 640),
      tabBar: WorkspaceShellScope.workspaceBarHeight,
    );
    details.extraLines = 12;
    await tapRow(tester, 'Compra 1001');
    final rect = tester.getRect(block);
    expect(rect.top, greaterThan(WorkspaceShellScope.workspaceBarHeight));
    expect(rect.bottom, lessThan(640));
    expect(tester.takeException(), isNull);
  });

  testWidgets('si la ventana se angosta y ya no cabe al lado, se cierra',
      (tester) async {
    await show(tester);
    await tapRow(tester, 'Compra 1001');
    expect(block, findsOneWidget);
    tester.view.physicalSize = const Size(820, 900);
    await tester.pumpAndSettle();
    expect(block, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('otra página encima cierra el bloque', (tester) async {
    await show(tester);
    await tapRow(tester, 'Compra 1001');
    unawaited(
      Navigator.of(tester.element(find.byType(ProductCostView))).push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      ),
    );
    await tester.pumpAndSettle();
    expect(block, findsNothing);
  });

  testWidgets(
      'en la ficha abierta desde una factura, el primer clic fuera cierra '
      'sólo el bloque', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: Brightness.light,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showGeneralDialog<void>(
                context: context,
                barrierDismissible: true,
                barrierLabel: 'Cerrar detalles del producto',
                pageBuilder: (_, __, ___) => Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: 520,
                    child: Material(
                      child: ProductCostView(
                        card: _card(4),
                        movementService: _FakeDetails(),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Ver producto'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ver producto'));
    await tester.pumpAndSettle();
    await tapRow(tester, 'Compra 1001');
    expect(block, findsOneWidget);

    await tester.tapAt(const Offset(60, 860));
    await tester.pumpAndSettle();
    expect(block, findsNothing);
    expect(find.byType(ProductCostView), findsOneWidget);

    await tester.tapAt(const Offset(60, 860));
    await tester.pumpAndSettle();
    expect(find.byType(ProductCostView), findsNothing);
  });

  testWidgets('«Atrás» del sistema cierra el bloque, no la página',
      (tester) async {
    await show(tester);
    await tapRow(tester, 'Compra 1001');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(block, findsNothing);
    expect(find.byType(ProductCostView), findsOneWidget);
  });

  testWidgets('en el teléfono sube como hoja, con lo mismo', (tester) async {
    await show(tester, size: const Size(412, 915), panel: 412, rows: 9);
    await tester.ensureVisible(find.text('Compra 1001 · Proveedor Uno'));
    await tester.tap(find.text('Compra 1001 · Proveedor Uno'));
    await tester.pumpAndSettle();

    expect(block, findsNothing);
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('Abrir compra')),
      findsOneWidget,
    );
    expect(
      tester.getRect(find.byKey(StockMovementPreview.openKey)).bottom,
      lessThanOrEqualTo(915),
    );
    await tester.tap(find.byKey(StockMovementPreview.closeKey));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cada fila se anuncia entera y dice que es un botón',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel(
          'Compra 1001, Proveedor Uno, 24/11/2026, cantidad +6, '
          'costo \$10.990, promedio \$10.681, stock 7',
        ),
      ),
      containsSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('los montos grandes no se cortan en el panel de 520',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 520,
              child: ProductCostView(
                card: _card(2, unitCost: 1249990),
                movementService: _FakeDetails(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('TARJETA DE EXISTENCIAS'), findsOneWidget);
    expect(find.text('\$1.249.990'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

ProductCostCard _card(int rows, {double? unitCost}) {
  Map<String, dynamic> row(
    int seq,
    String id,
    String type,
    String direction,
    num quantity,
    num cost,
    num average,
    num stock, {
    String? number,
    String? reference,
    String? counterparty,
  }) =>
      {
        'movement_id': id,
        'seq': seq,
        'occurred_at': DateTime.utc(2026, 11, 24, 18, 23).toIso8601String(),
        'movement_type': type,
        'direction': direction,
        'quantity': quantity,
        'unit_cost': unitCost ?? cost,
        'cost_source': type.startsWith('purchase') ? 'purchase' : 'average',
        'average_cost_after': unitCost ?? average,
        'stock_after': stock,
        'value_after': stock * average,
        'document_number': number,
        'reference': reference,
        'counterparty': counterparty,
      };
  final items = [
    row(1, 'inicial', 'initial', 'in', 2, 9539, 9539, 2),
    row(2, 'conteo', 'count_loss', 'out', 1, 9539, 9539, 1,
        reference: 'AJ-00034'),
    row(3, 'compra', 'purchase_receipt', 'in', 6, 10990, 10681, 7,
        number: '1001', counterparty: 'Proveedor Uno'),
    row(4, 'venta', 'sale', 'out', 1, 10681, 10681, 6, number: '2001'),
    for (var i = 4; i < rows; i++)
      row(i + 1, 'otra-$i', 'sale', 'out', 1, 10681, 10681, 6,
          number: '${2000 + i}'),
  ];
  // En el teléfono se ven los últimos: la compra va entre ellos.
  if (rows == 9) items.add(items.removeAt(2));
  return ProductCostCard.fromJson({
    'product_id': 'p',
    'requested_product_id': 'p',
    'sku': 'SKU-1',
    'name': 'Piñón de prueba 8V',
    'tracked': true,
    'average_cost': unitCost ?? 10681,
    'ledger_stock': 6,
    'stock': 6,
    'value': 64086,
    'price': 24000,
    'tax_rate': 19,
    'rows': items.take(rows).toList(),
  });
}

class _FakeDetails extends StockMovementDetailService {
  final List<String> asked = [];
  Completer<void>? hold;
  bool fail = false;
  bool soldInSet = false;
  int extraLines = 0;

  @override
  Future<StockMovementDetail> fetch(String movementId) async {
    asked.add(movementId);
    await hold?.future;
    if (fail) throw StateError('sin conexión');
    return StockMovementDetail.fromJson(switch (movementId) {
      'compra' => _purchase(extraLines),
      'conteo' => _count,
      _ => _sale(lineProduct: soldInSet ? 'juego' : 'p'),
    });
  }
}

Map<String, dynamic> _purchase(int extra) => {
      'movement': {
        'id': 'compra',
        'movement_type': 'purchase_receipt',
        'direction': 'in',
        'quantity': 6,
        'occurred_at': '2026-11-24T18:23:00+00:00',
        'product_id': 'p',
      },
      'card': {
        'unit_cost': 10990,
        'cost_source': 'purchase',
        'average_before': 8825,
        'average_after': 10681,
        'stock_before': 1,
        'stock_after': 7,
      },
      'document': {
        'kind': 'purchase',
        'id': 'c-1',
        'number': '1001',
        'date': '2026-11-18T03:00:00+00:00',
        'status': 'paid',
        'counterparty': 'Proveedor Uno',
        'net': 226894,
        'discount': 0,
        'tax': 43110,
        'total': 270004,
        'paid': 270004,
        'balance': 0,
        'receipt': {
          'number': 'REC-00021',
          'received_at': '2026-11-24T18:23:00+00:00',
        },
        'lines': [
          {
            'name': 'Otro piñón 7V',
            'quantity': 6,
            'unit_price': 5024,
            'amount': 30144,
          },
          {
            'name': 'Piñón de prueba 8V',
            'product_id': 'p',
            'quantity': 6,
            'unit_price': 10990,
            'amount': 65940,
            'is_current': true,
          },
          for (var i = 1; i <= extra; i++)
            {
              'name': 'Repuesto $i',
              'quantity': 1,
              'unit_price': 1000,
              'amount': 1000,
            },
        ],
        'payments': [
          {
            'id': 'pago',
            'date': '2026-11-20T00:00:00+00:00',
            'amount': 270004,
            'method': 'Transferencia',
          },
        ],
      },
    };

Map<String, dynamic> _sale({String lineProduct = 'p'}) => {
      'movement': {
        'id': 'venta',
        'movement_type': 'sale',
        'direction': 'out',
        'quantity': 1,
        'occurred_at': '2026-11-30T15:00:00+00:00',
        'product_id': 'p',
      },
      'card': {
        'unit_cost': 10681,
        'cost_source': 'average',
        'average_before': 10681,
        'average_after': 10681,
        'stock_before': 7,
        'stock_after': 6,
      },
      'document': {
        'kind': 'sale',
        'id': 'v-1',
        'number': '2001',
        'date': '2026-11-30T15:00:00+00:00',
        'status': 'paid',
        'source': 'mechanic_job',
        'counterparty': 'Cliente de prueba',
        'net': 87395,
        'discount': 0,
        'tax': 16605,
        'total': 104000,
        'paid': 104000,
        'balance': 0,
        'charged_ratio': 1,
        'net_ratio': 0.840336134453781,
        'job': {'id': 'j', 'number': 'PG-1', 'subject': 'Trek 3900'},
        'lines': [
          {
            'name': 'Piñón de prueba 8V',
            'product_id': lineProduct,
            'quantity': 1,
            'unit_price': 24000,
            'amount': 24000,
            'is_current': true,
          },
          {
            'name': 'Mantención de prueba',
            'quantity': 1,
            'unit_price': 80000,
            'amount': 80000,
            'is_service': true,
          },
        ],
        'payments': [
          {
            'id': 'p',
            'date': '2026-12-05T15:00:00+00:00',
            'amount': 104000,
            'method': 'Tarjeta de crédito',
          },
        ],
      },
    };

const Map<String, dynamic> _count = {
  'movement': {
    'id': 'conteo',
    'movement_type': 'count_loss',
    'direction': 'out',
    'quantity': 1,
    'occurred_at': '2026-04-15T14:04:00+00:00',
    'notes': 'Regularización por conteo',
  },
  'card': {
    'unit_cost': 9539,
    'cost_source': 'average',
    'average_before': 9539,
    'average_after': 9539,
    'stock_before': 1,
    'stock_after': 0,
  },
  'document': {
    'kind': 'count',
    'number': 'AJ-00034',
    'date': '2026-04-15T14:04:00+00:00',
    'notes': 'Regularización por conteo',
  },
};
