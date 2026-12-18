import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_controller.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_entry.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_index.dart';
import 'package:vinabike_erp/shared/utils/bike_finder_search.dart';

/// Lo que se ve mientras el servidor contesta, y lo que abre Enter.
void main() {
  GlobalSearchEntry customer(String id, String name) => GlobalSearchEntry(
        kind: GlobalSearchKind.customer,
        id: 'customer:$id',
        title: name,
        route: '/clientes/$id',
        fromServer: true,
        fields: <BikeFinderSearchField>[
          BikeFinderSearchField(name, weight: 135),
        ],
      );

  GlobalSearchServerAnswer answer(
    String text,
    List<GlobalSearchEntry> entries, {
    Map<GlobalSearchKind, int> totals = const {},
  }) =>
      GlobalSearchServerAnswer(
        text: text,
        entries: entries,
        totals: totals,
        finance: true,
      );

  final ana = customer('1', 'Ana Ejemplo');
  final anibal = customer('2', 'Aníbal Prueba');
  final clients = GlobalSearchEntry(
    kind: GlobalSearchKind.menu,
    id: 'menu:/clientes',
    title: 'Lista de clientes',
    route: '/clientes',
    moduleWords: const {'clientes'},
    modulePhrase: 'clientes',
    isModuleFrontDoor: true,
  );

  test('una respuesta de otra consulta no se publica', () {
    final controller = GlobalSearchController(entries: [clients]);
    controller.updateText('ana');
    controller.applyAnswer(answer('an', [ana, anibal]));
    expect(controller.isWaiting, isTrue);
    expect(controller.visibleResults, isEmpty);
  });

  test('mientras llega la nueva, de la anterior sólo queda lo que calza', () {
    final controller = GlobalSearchController(entries: [clients]);
    controller.updateText('an');
    controller.applyAnswer(answer('an', [ana, anibal]));
    expect(controller.visibleResults.length, 2);

    controller.updateText('ana');
    expect(controller.isWaiting, isTrue);
    final ids = controller.visibleResults.map((r) => r.entry.id).toList();
    expect(ids, [ana.id]);
  });

  test('Enter espera la respuesta de lo escrito', () {
    final controller = GlobalSearchController(entries: [clients]);
    controller.updateText('an');
    controller.applyAnswer(answer('an', [ana, anibal]));
    controller.updateText('ana');
    expect(controller.canOpenNow, isFalse);

    controller.applyAnswer(answer('ana', [ana]));
    expect(controller.canOpenNow, isTrue);
    expect(controller.primaryTarget?.entry.id, ana.id);
  });

  test('un destino nombrado entero se abre sin esperar', () {
    final controller = GlobalSearchController(entries: [clients]);
    controller.updateText('clientes');
    expect(controller.isWaiting, isTrue);
    expect(controller.primaryTarget?.entry.id, clients.id);
    expect(controller.canOpenNow, isTrue);
  });

  test('«N más» se recorre con el teclado y la primera fila ya está marcada',
      () {
    final controller = GlobalSearchController(entries: [clients]);
    controller.updateText('ejemplo');
    controller.applyAnswer(answer(
      'ejemplo',
      [ana],
      totals: const {GlobalSearchKind.customer: 7},
    ));
    expect(controller.highlight, 0);
    final rows = controller.visibleRows;
    expect(rows.last.isMore, isTrue);
    expect(rows.last.moreCount, 6);

    controller.moveHighlight(1);
    expect(controller.highlightedRow?.isMore, isTrue);
    // Enter sobre «N más» no abre una fila: el panel abre el grupo.
    expect(controller.highlighted, isNull);
  });

  test('al abrir «N más» la marca queda en la primera fila nueva', () {
    final controller = GlobalSearchController(entries: [clients]);
    controller.updateText('ejemplo');
    controller.applyAnswer(answer(
      'ejemplo',
      [ana],
      totals: const {GlobalSearchKind.customer: 2},
    ));
    controller.moveHighlight(1);
    expect(controller.highlightedRow?.isMore, isTrue);

    final otra = customer('3', 'Otra Ejemplo');
    controller.expandGroup(GlobalSearchKind.customer, more: [ana, otra]);
    expect(controller.visibleRows.any((row) => row.isMore), isFalse);
    expect(controller.highlight, 1);
    expect(controller.highlighted?.entry.id, otra.id);
  });

  test('el servidor que no contesta deja de hacer esperar', () {
    final controller = GlobalSearchController(entries: [clients]);
    controller.updateText('ana');
    controller.answerFailed();
    expect(controller.isWaiting, isFalse);
    expect(controller.canOpenNow, isTrue);
  });
}
