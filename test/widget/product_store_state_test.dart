import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_store_state.dart';

void main() {
  Future<void> show(
    WidgetTester tester, {
    required String? productId,
    Object? version,
    required ProductStoreBlockReader read,
  }) =>
      tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: ProductStoreStateBuilder(
          productId: productId,
          version: version,
          read: read,
          builder: (_, store) => Text('${store.presence.name} ${store.reason}'),
        ),
      ));

  test('cada motivo, en palabras del taller', () {
    String said(String? block) {
      final store = ProductStoreState.of(block);
      return '${store.presence.name}: ${store.shortReason} / ${store.reason}';
    }

    expect(ProductStoreState.of(null).presence, ProductStorePresence.shown);
    for (final off in ['web_off', 'inactive', 'workshop_consumable']) {
      expect(ProductStoreState.of(off).presence, ProductStorePresence.off);
    }
    expect(said('missing_image'), 'blocked: sin foto / falta foto');
    expect(said('below_cost'), 'blocked: bajo costo / bajo el costo con IVA');
    expect(said('un_motivo_nuevo'),
        'blocked: no sale a la venta / no sale a la venta');
  });

  testWidgets('pregunta de nuevo cuando el producto se guarda', (tester) async {
    var block = 'missing_image';
    Future<String?> read(String id) async => block == '' ? null : block;
    await show(tester, productId: 'p1', version: 1, read: read);
    expect(find.textContaining('loading'), findsOneWidget);
    await tester.pump();
    expect(find.text('blocked falta foto'), findsOneWidget);

    block = '';
    await show(tester, productId: 'p1', version: 1, read: read);
    await tester.pump();
    expect(find.text('blocked falta foto'), findsOneWidget,
        reason: 'sin cambios no se vuelve a preguntar');
    await show(tester, productId: 'p1', version: 2, read: read);
    await tester.pump();
    expect(find.textContaining('shown'), findsOneWidget);
  });

  testWidgets('la respuesta de otro producto no se muestra', (tester) async {
    final slow = Completer<String?>();
    Future<String?> read(String id) =>
        id == 'lento' ? slow.future : Future.value('below_cost');
    await show(tester, productId: 'lento', read: read);
    await show(tester, productId: 'otro', read: read);
    await tester.pump();
    expect(find.text('blocked bajo el costo con IVA'), findsOneWidget);
    slow.complete(null);
    await tester.pump();
    expect(find.text('blocked bajo el costo con IVA'), findsOneWidget);
  });

  testWidgets('sin guardar o sin publicar no pregunta', (tester) async {
    var asked = 0;
    await show(tester, productId: null, read: (_) async {
      asked++;
      return null;
    });
    await tester.pump();
    expect(asked, 0);
    expect(find.textContaining('off'), findsOneWidget);
  });
}
