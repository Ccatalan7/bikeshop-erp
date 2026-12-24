import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/pages/product_sheet_doubts_page.dart';
import 'package:vinabike_erp/modules/inventory/services/product_sheet_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  const motor = ProductToLookAt(
      id: 'm',
      name: 'Motor sellado 68 x 118',
      sku: '9938',
      stock: 2,
      place: 'Motor',
      doubts: ['La foto muestra eje de 115 mm; el nombre dice 118 mm.']);
  const plato = ProductToLookAt(
      id: 'p',
      name: 'Corona 36T',
      sku: 'AE1',
      stock: 1,
      place: 'Volantes',
      doubts: ['La corona de la foto dice 32T.', 'El BCD no se lee.']);

  Widget host(Widget child, {double width = 1200}) => MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: Brightness.light),
        home: Scaffold(
          body:
              Center(child: SizedBox(width: width, height: 800, child: child)),
        ),
      );

  for (final width in [1200.0, 390.0]) {
    testWidgets('a $width px: por lugar, con lo que no calza', (tester) async {
      String? opened;
      await tester.pumpWidget(host(
        ProductSheetDoubtsPage(
          includeWorkspaceShell: false,
          read: () async => const [motor, plato],
          mark: (id, {bool seen = true}) async {},
          open: (_, id) => opened = id,
        ),
        width: width,
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Volantes'), findsOneWidget);
      expect(find.text('9938 · 2 en stock'), findsOneWidget);
      expect(find.text('El BCD no se lee.'), findsOneWidget);
      // Todos los botones en la misma línea y del mismo ancho.
      final a = tester.getRect(find.byKey(ProductSheetDoubtsPage.doneKey('m')));
      final b = tester.getRect(find.byKey(ProductSheetDoubtsPage.doneKey('p')));
      expect(a.right, b.right);
      expect(a.width, b.width);
      await tester.tap(find.text('Corona 36T'));
      expect(opened, 'p');
    });
  }

  testWidgets('«Listo» la saca al tiro y se puede deshacer', (tester) async {
    final marked = <String>[];
    var products = const [motor, plato];
    await tester.pumpWidget(host(ProductSheetDoubtsPage(
      includeWorkspaceShell: false,
      read: () async => products,
      mark: (id, {bool seen = true}) async => marked.add('$id $seen'),
    )));
    await tester.pump();
    await tester.tap(find.byKey(ProductSheetDoubtsPage.doneKey('m')));
    await tester.pumpAndSettle();
    expect(marked, ['m true']);
    expect(find.byKey(ProductSheetDoubtsPage.doneKey('m')), findsNothing);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(marked, ['m true', 'm false']);
    expect(find.byKey(ProductSheetDoubtsPage.doneKey('m')), findsOneWidget);
    products = const [];
  });

  testWidgets('si no se guardó, vuelve a su lugar y lo dice', (tester) async {
    await tester.pumpWidget(host(ProductSheetDoubtsPage(
      includeWorkspaceShell: false,
      read: () async => const [motor],
      mark: (id, {bool seen = true}) async => throw Exception('sin red'),
    )));
    await tester.pump();
    await tester.tap(find.byKey(ProductSheetDoubtsPage.doneKey('m')));
    await tester.pumpAndSettle();
    expect(find.byKey(ProductSheetDoubtsPage.doneKey('m')), findsOneWidget);
    expect(find.text('No se guardó. Intenta de nuevo.'), findsOneWidget);
  });

  testWidgets('si «Deshacer» no llega, lo dice', (tester) async {
    await tester.pumpWidget(host(ProductSheetDoubtsPage(
      includeWorkspaceShell: false,
      read: () async => const [motor],
      mark: (id, {bool seen = true}) async {
        if (!seen) throw Exception('sin red');
      },
    )));
    await tester.pump();
    await tester.tap(find.byKey(ProductSheetDoubtsPage.doneKey('m')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó. Intenta de nuevo.'), findsOneWidget);
  });

  testWidgets('la franja no ocupa lugar si no hay nada', (tester) async {
    await tester
        .pumpWidget(host(ProductSheetDoubtsStrip(read: () async => const [])));
    await tester.pump();
    expect(find.text('Mirar en la bodega'), findsNothing);
    await tester.pumpWidget(host(ProductSheetDoubtsStrip(
        key: UniqueKey(), read: () async => const [motor, plato])));
    await tester.pump();
    expect(find.text('2 productos'), findsOneWidget);
  });
}
