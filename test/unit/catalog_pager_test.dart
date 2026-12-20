import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/catalog_page.dart';
import 'package:vinabike_erp/modules/inventory/services/catalog_pager.dart';

CatalogPage _page(int page) =>
    CatalogPage(page: page, total: 5000, rows: const []);

void main() {
  const query = CatalogQuery();
  late CatalogPager pager;
  late List<int> arrivals;
  late List<Object> failures;
  late List<(int, Completer<CatalogPage>)> calls;

  setUp(() async {
    calls = [];
    arrivals = [];
    failures = [];
    pager = CatalogPager(
      fetch: (_, page) {
        if (page == 1 && arrivals.isEmpty) return Future.value(_page(1));
        final response = Completer<CatalogPage>();
        calls.add((page, response));
        return response.future;
      },
      changed: () => arrivals.add(pager.current!.page),
      failed: failures.add,
    );
    await pager.request(query, 1);
  });
  tearDown(() => pager.dispose());

  test('saltar muchas páginas pide sólo el destino y su límite visible',
      () async {
    for (var index = 90; index < 4980; index++) {
      pager.visit(index);
    }
    await pumpEventQueue();
    expect(calls.map((e) => e.$1), [49, 50]);
    calls.last.$2.complete(_page(50));
    await pumpEventQueue();
    pager.visit(2);
    await pumpEventQueue();
    calls.first.$2.complete(_page(49));
    await pumpEventQueue();
    expect(arrivals, [1, 50]);
    expect(pager.target, 1);
    expect(calls.last.$1, 1, reason: 'se vuelve a pedir la página descartada');
  });

  test(
      'una página fallida no entra en un ciclo al reconstruir y el aviso permite reintentar',
      () async {
    pager.visit(105);
    await pumpEventQueue();
    calls.single.$2.completeError(StateError('sin respuesta'));
    await pumpEventQueue();
    pager.visit(105);
    await pumpEventQueue();
    expect(calls, hasLength(1));
    expect(failures, hasLength(1));
    final retry = pager.request(query, 2);
    calls.last.$2.complete(_page(2));
    await retry;
    expect(arrivals, [1, 2]);
  });

  test(
      'escribir invalida la petición anterior antes de consultar y salir descarta la pendiente',
      () async {
    final old = pager.request(query, 2);
    await pager.request(const CatalogQuery(search: 'otra'), 1,
        delay: const Duration(seconds: 1));
    calls.single.$2.complete(_page(2));
    await old;
    expect(arrivals, [1]);
    final next = pager.request(query, 3);
    pager.dispose();
    calls.last.$2.completeError(StateError('tarde'));
    await next;
    expect(failures, isEmpty);
    expect(arrivals, [1]);
  });
}
