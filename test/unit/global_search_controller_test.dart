import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_controller.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_engine.dart';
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

  // Dueño, 2026-12-18, con un nombre de dos letras al revés: «no puede
  // procesar ni siquiera un miss spelling». El servidor corrige y dice qué
  // buscó; la lista se ordena por eso.
  group('lo que el servidor corrigió', () {
    GlobalSearchServerAnswer corrected(
      String text,
      String searched,
      List<GlobalSearchEntry> entries,
    ) =>
        GlobalSearchServerAnswer(
          text: text,
          entries: entries,
          totals: const {},
          finance: true,
          corrected: searched,
        );

    test('se dice qué se buscó y la lista se ordena por eso', () {
      final controller = GlobalSearchController(entries: [clients]);
      controller.updateText('ejmeplo');
      controller.applyAnswer(corrected('ejmeplo', 'ejemplo', [ana]));
      expect(controller.corrected, 'ejemplo');
      final top = controller.visibleResults.first;
      expect(top.entry.id, ana.id);
      // Ordenada por «ejemplo», la ficha calza por nombre, no por parecido.
      expect(top.tier.index, lessThan(GlobalSearchTier.tolerant.index));
    });

    test('el nombre de una pantalla no se corrige', () {
      final controller = GlobalSearchController(entries: [clients]);
      controller.updateText('clientes');
      controller.applyAnswer(corrected('clientes', 'ejemplo', [ana]));
      expect(controller.corrected, isNull);
      expect(
        controller.visibleResults.map((row) => row.entry.id),
        [clients.id],
        reason: 'ni sus filas, que son de otra palabra',
      );
    });

    test('al escribir otra cosa la corrección deja de valer', () {
      final controller = GlobalSearchController(entries: [clients]);
      controller.updateText('ejmeplo');
      controller.applyAnswer(corrected('ejmeplo', 'ejemplo', [ana]));
      controller.updateText('ejmeplo x');
      expect(controller.corrected, isNull);
    });

    test('la respuesta del servidor trae la corrección', () {
      final answer = parseGlobalSearchAnswer('ejmeplo', {
        'v': 1,
        'finance': true,
        'kinds': <String, dynamic>{},
        'corrected': 'ejemplo',
      });
      expect(answer.corrected, 'ejemplo');
      expect(
        parseGlobalSearchAnswer('ejemplo', {'v': 1, 'kinds': {}}).corrected,
        isNull,
      );
    });
  });

  // Dueño, 2026-12-18: «si escribo una página web, debería reconocerlo y
  // abrir el navegador al presionar enter».
  group('una página web escrita', () {
    test('va arriba de todo y es lo que abre Enter, sin esperar', () {
      final controller = GlobalSearchController(entries: [clients]);
      controller.updateText('ejemplo.cl/catalogo');
      final row = controller.highlightedRow!;
      expect(row.isAddress, isTrue);
      expect(row.address!.browserUrl, 'https://ejemplo.cl/catalogo');
      expect(row.address!.title, 'ejemplo.cl/catalogo');
      expect(row.address!.subtitle, kGlobalSearchAddressLabel);
      // No es un resultado: lo abre el panel, aunque el servidor no conteste.
      expect(controller.isWaiting, isTrue);
      expect(controller.primaryTarget, isNull);
    });

    test('lo que encuentra el ERP con el mismo texto queda debajo', () {
      final pago = GlobalSearchEntry(
        kind: GlobalSearchKind.expense,
        id: 'expense:1',
        title: 'Pago de dominio ejemplo.cl',
        route: '/gastos/1',
        fromServer: true,
        fields: const <BikeFinderSearchField>[
          BikeFinderSearchField('Pago de dominio ejemplo.cl', weight: 120),
        ],
      );
      final controller = GlobalSearchController(entries: [clients]);
      controller.updateText('ejemplo.cl');
      controller.applyAnswer(answer('ejemplo.cl', [pago]));
      final rows = controller.visibleRows;
      expect(rows.first.isAddress, isTrue);
      expect(rows.map((r) => r.result?.entry.id), contains(pago.id));
      expect(controller.highlight, 0);

      controller.moveHighlight(1);
      expect(controller.highlighted?.entry.id, pago.id);
    });

    test('un monto, un archivo o una frase no son páginas', () {
      final controller = GlobalSearchController(entries: [clients]);
      for (final text in ['1.234.567', 'factura.pdf', 'ana', 'ir a x.cl']) {
        controller.updateText(text);
        expect(controller.address, isNull, reason: text);
        expect(controller.visibleRows.any((r) => r.isAddress), isFalse);
      }
      controller.updateText('ejemplo.cl');
      expect(controller.address, isNotNull);
      controller.clear();
      expect(controller.address, isNull);
    });
  });
}
