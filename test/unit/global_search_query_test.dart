import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_entry.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_query.dart';

/// La consulta se lee igual en la app y en el servidor
/// (`global_search_parse_v1`): los mismos casos que
/// `supabase/tests/the_search_asks_the_server.sql`.
void main() {
  test('una clase y un mes con otra palabra filtran', () {
    final query = GlobalSearchQuery.parse('gastos arrendadora diciembre');
    expect(query.terms.map((t) => t.text), ['gastos', 'arrendadora', 'diciembre']);
    expect(query.terms[0].kinds, {GlobalSearchKind.expense});
    expect(query.terms[1].isFree, isTrue);
    expect(query.terms[2].month, 12);
    expect(query.freeWords, ['arrendadora']);
  });

  test('una sola palabra de clase es texto', () {
    final query = GlobalSearchQuery.parse('gastos');
    expect(query.terms.single.isFree, isTrue);
    expect(query.onlyNamesKinds, isFalse);
  });

  test('sólo clases: la contesta su pantalla', () {
    expect(GlobalSearchQuery.parse('facturas de compra').onlyNamesKinds, isTrue);
  });

  test('un monto', () {
    final query = GlobalSearchQuery.parse(r'$123.450');
    expect(query.amount, 123450);
    expect(query.terms.single.amount, 123450);
    expect(GlobalSearchQuery.parse('123450').terms.single.amount, 123450);
  });

  test('los estados', () {
    final debt = GlobalSearchQuery.parse('lo que debo');
    expect(debt.terms, isEmpty);
    expect(debt.payable, isTrue);
    expect(debt.receivable, isFalse);

    final owed = GlobalSearchQuery.parse('facturas por cobrar');
    expect(owed.receivable, isTrue);
    expect(owed.terms.single.kinds,
        {GlobalSearchKind.salesInvoice, GlobalSearchKind.purchase});

    final stock = GlobalSearchQuery.parse('cadena sin stock');
    expect(stock.stock, 'out');
    expect(stock.freeWords, ['cadena']);
  });

  test('pliega como el servidor', () {
    expect(GlobalSearchQuery.parse('Árbol  ÑANDÚ').normalized, 'arbol nandu');
    expect(globalSearchPhraseOf('Manual del taller'), 'manual taller');
  });

  test('las palabras vacías son las mismas que descarta el servidor', () {
    final migration = File(
      'supabase/migrations/20261218130000_the_search_asks_the_server.sql',
    ).readAsStringSync();
    final block = RegExp(r"v_stop constant text\[\] := array\[(.*?)\];",
            dotAll: true)
        .firstMatch(migration)!
        .group(1)!;
    final server = RegExp(r"'([a-z]+)'")
        .allMatches(block)
        .map((m) => m.group(1)!)
        .toSet();
    expect(server, kGlobalSearchStopWords);
  });
}
