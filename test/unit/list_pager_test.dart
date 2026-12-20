import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/list_pager.dart';

class _Page implements ListBlock<int> {
  _Page(this.page);
  @override
  final int page;
  @override
  int get total => 1000;
  @override
  List<int> get rows => [page];
}

void main() {
  testWidgets('oculta no lee, una ráfaga comparte inicio y fin',
      (tester) async {
    final pages = <int>[];
    late final ListRefresh signals;
    final pager = ListPager<String, _Page, int>(
      pageSize: 1,
      fetch: (q, page) async {
        pages.add(page);
        return _Page(page);
      },
      changed: () {},
      failed: (e) => fail('$e'),
      idle: () => signals.idle(),
    );
    signals = ListRefresh(
        pager: pager, refresh: () => pager.request('', pager.target));
    signals.notice();
    signals.local();
    expect(pages, isEmpty);
    signals.setVisible(true);
    await tester.pump();
    expect(pages, [1]);
    await pager.request('', 6);
    for (var i = 0; i < 200; i++) {
      signals.notice();
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(pages, [1, 6, 6]);
    await tester.pump(const Duration(seconds: 2));
    expect(pages, [1, 6, 6, 6]);
    signals.setVisible(false);
    signals.notice();
    signals.notice();
    await tester.pump(const Duration(minutes: 10));
    expect(pages, hasLength(4));
    signals.setVisible(true);
    await tester.pump();
    signals.setVisible(true);
    expect(pages, [1, 6, 6, 6, 6]);
    signals.dispose();
    pager.dispose();
  });

  testWidgets(
      'una lectura lenta termina antes de repetir y una escritura local no espera el aviso',
      (tester) async {
    final reads = <Completer<_Page>>[];
    late final ListRefresh signals;
    final pager = ListPager<String, _Page, int>(
      pageSize: 1,
      fetch: (q, page) {
        reads.add(Completer<_Page>());
        return reads.last.future;
      },
      changed: () {},
      failed: (e) => fail('$e'),
      idle: () => signals.idle(),
    );
    signals = ListRefresh(
        pager: pager, refresh: () => pager.request('', pager.target));
    signals.setVisible(true);
    signals.notice();
    signals.notice();
    await tester.pump(const Duration(seconds: 5));
    expect(reads, hasLength(1));
    reads.first.complete(_Page(1));
    await tester.pump();
    expect(reads, hasLength(2));
    signals.notice();
    signals.local();
    reads.last.complete(_Page(1));
    await tester.pump();
    expect(reads, hasLength(3));
    reads.last.complete(_Page(1));
    await tester.pump();
    signals.notice();
    signals.setVisible(false);
    reads.last.complete(_Page(1));
    await tester.pump();
    expect(reads, hasLength(4));
    signals.dispose();
    pager.dispose();
  });

  testWidgets(
      'al ocultar cancela una búsqueda programada y al volver usa el último texto',
      (tester) async {
    final terms = <String>[];
    late final ListRefresh signals;
    final pager = ListPager<String, _Page, int>(
      pageSize: 1,
      fetch: (q, page) async {
        terms.add(q);
        return _Page(page);
      },
      changed: () {},
      failed: (e) => fail('$e'),
      idle: () => signals.idle(),
    );
    var query = '';
    signals = ListRefresh(pager: pager, refresh: () => pager.request(query, 1));
    signals.setVisible(true);
    await tester.pump();
    await pager.request(query = 'fol', 1,
        delay: const Duration(milliseconds: 180));
    signals.setVisible(false);
    await tester.pump(const Duration(seconds: 5));
    expect(terms, ['']);
    signals.setVisible(true);
    await tester.pump();
    expect(terms, ['', 'fol']);
    signals.dispose();
    pager.dispose();
  });
}
