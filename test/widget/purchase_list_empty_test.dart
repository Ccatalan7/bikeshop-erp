import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/widgets/purchase_list_empty.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/branded_loading.dart';

/// «No hay facturas de compra» se dice sólo cuando la lista llegó vacía.
void main() {
  var retries = 0;
  setUp(() => retries = 0);

  Future<void> pump(
    WidgetTester tester, {
    bool loaded = false,
    bool failed = false,
    bool filtered = false,
  }) =>
      tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: Brightness.light),
        home: Scaffold(
          body: PurchaseListEmpty(
            loaded: loaded,
            failed: failed,
            filtered: filtered,
            onRetry: () => retries++,
          ),
        ),
      ));

  testWidgets('mientras se lee, se espera', (tester) async {
    await pump(tester);
    expect(find.byType(BrandedLoading), findsOneWidget);
    expect(find.text('No hay facturas de compra'), findsNothing);
  });

  testWidgets('si no cargó lo dice y se reintenta', (tester) async {
    await pump(tester, failed: true);
    expect(find.text('No hay facturas de compra'), findsNothing);
    expect(find.text('No cargó'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    expect(retries, 1);
  });

  testWidgets('llegó vacía, o la búsqueda no encontró', (tester) async {
    await pump(tester, loaded: true);
    expect(find.text('No hay facturas de compra'), findsOneWidget);
    await pump(tester, loaded: true, filtered: true);
    expect(find.text('No se encontraron documentos'), findsOneWidget);
    expect(find.text('Reintentar'), findsNothing);
  });
}
