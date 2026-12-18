import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_controller.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_engine.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_entry.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_index.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_interpretation.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_query.dart';
import 'package:vinabike_erp/shared/utils/bike_finder_search.dart';

/// Lo que Claude lee cuando el buscador no entendió: cuándo se le pregunta,
/// qué se muestra y qué nunca se muestra.
void main() {
  final months = GlobalSearchEntry(
    kind: GlobalSearchKind.menu,
    id: 'menu:/accounting/months',
    title: 'Resultado del mes',
    subtitle: 'Contabilidad',
    route: '/accounting/months',
    alsoNamed: const {'Cuánto quedó'},
  );
  final expenses = GlobalSearchEntry(
    kind: GlobalSearchKind.menu,
    id: 'menu:/accounting/expenses',
    title: 'Gastos',
    subtitle: 'Contabilidad',
    route: '/accounting/expenses',
  );

  GlobalSearchServerAnswer answer(String text,
          [List<GlobalSearchEntry> entries = const []]) =>
      GlobalSearchServerAnswer(
        text: text,
        entries: entries,
        totals: const {},
        finance: true,
      );

  const phrase = 'lo que le pago a la duena del local';

  GlobalSearchController answered([String text = phrase]) {
    final controller = GlobalSearchController(entries: [months, expenses]);
    controller.updateText(text);
    controller.applyAnswer(answer(text));
    return controller;
  }

  group('cuándo se le pregunta', () {
    test('una frase sin nada que calce', () {
      expect(answered().wantsInterpretation, isTrue);
    });

    test('nunca mientras llega la respuesta del servidor', () {
      final controller = GlobalSearchController(entries: [months]);
      controller.updateText(phrase);
      expect(controller.isWaiting, isTrue);
      expect(controller.wantsInterpretation, isFalse);
    });

    test('una sola palabra la resuelve la tolerancia del motor', () {
      expect(answered('ciclxe').wantsInterpretation, isFalse);
    });

    test('lo que tiene forma de dato no sale hacia Claude', () {
      for (final text in [
        '11.111.111-1 juan',
        r'$123.450 arriendo',
        '+56 9 8765 4321',
        'correo ana@ejemplo.cl',
      ]) {
        expect(answered(text).wantsInterpretation, isFalse, reason: text);
      }
    });

    test('con un destino que calza no hace falta', () {
      final controller = GlobalSearchController(entries: [months, expenses]);
      controller.updateText('resultado del mes');
      controller.applyAnswer(answer('resultado del mes'));
      expect(controller.outcome.flattened.first.entry.id, months.id);
      expect(controller.wantsInterpretation, isFalse);
    });

    test('se pregunta una vez por texto', () {
      final controller = answered();
      controller.markInterpreting(phrase);
      expect(controller.isInterpreting, isTrue);
      expect(controller.wantsInterpretation, isFalse);
      controller.applyInterpretation(phrase, null);
      expect(controller.isInterpreting, isFalse);
      expect(controller.wantsInterpretation, isFalse);
    });
  });

  group('lo que se muestra', () {
    test('la lectura va arriba y la primera queda marcada', () {
      final controller = answered();
      controller.applyInterpretation(
        phrase,
        const GlobalSearchInterpretation(
          text: phrase,
          searchText: 'gastos arriendo',
          searchConfident: true,
        ),
      );
      final rows = controller.visibleRows;
      expect(rows.single.isSuggestion, isTrue);
      expect(rows.single.suggestion!.searchText, 'gastos arriendo');
      expect(controller.highlight, 0);
      expect(controller.highlightedRow!.isSuggestion, isTrue);
      // No es un resultado: lo aplica el panel.
      expect(controller.primaryTarget, isNull);
      final display = rows.single.suggestion!.display;
      expect(display.title, 'gastos arriendo');
      expect(display.subtitle, kGlobalSearchInterpretedLabel);
    });

    test('una pantalla es el destino real de esta persona', () {
      final controller = answered();
      controller.applyInterpretation(
        phrase,
        const GlobalSearchInterpretation(
          text: phrase,
          destinationKey: 'menu:/accounting/months',
          destinationConfident: false,
          searchText: 'gastos diciembre',
          searchConfident: true,
        ),
      );
      final suggestions = controller.interpretedSuggestions;
      // La lectura segura primero.
      expect(suggestions.first.searchText, 'gastos diciembre');
      expect(suggestions.last.destination, same(months));
      expect(
        suggestions.last.display.subtitle,
        'Contabilidad · $kGlobalSearchInterpretedLabel',
      );
    });

    test('una pantalla que ya no está en su catálogo no se ofrece', () {
      final controller = answered();
      controller.applyInterpretation(
        phrase,
        const GlobalSearchInterpretation(
          text: phrase,
          destinationKey: 'menu:/hr/payroll',
          destinationConfident: true,
        ),
      );
      expect(controller.interpretedSuggestions, isEmpty);
    });

    test('la lectura de otro texto nunca se muestra', () {
      final controller = answered();
      controller.markInterpreting(phrase);
      controller.updateText('$phrase hoy');
      controller.applyInterpretation(
        phrase,
        const GlobalSearchInterpretation(text: phrase, searchText: 'gastos'),
      );
      expect(controller.interpretedSuggestions, isEmpty);
      expect(controller.isInterpreting, isFalse);
    });

    test('al seguir escribiendo, la lectura anterior desaparece', () {
      final controller = answered();
      controller.applyInterpretation(
        phrase,
        const GlobalSearchInterpretation(text: phrase, searchText: 'gastos'),
      );
      expect(controller.interpretedSuggestions, isNotEmpty);
      controller.updateText('gastos');
      expect(controller.interpretedSuggestions, isEmpty);
    });
  });

  group('lo que va y vuelve del servidor', () {
    test('la respuesta se lee con su confianza', () {
      final interpretation = parseGlobalSearchInterpretation(phrase, {
        'ok': true,
        'interpretation': {
          'destination': {'key': 'menu:/accounting/months', 'confidence': 'alta'},
          'search': {'text': 'gastos arriendo', 'confidence': 'media'},
        },
      });
      expect(interpretation!.destinationKey, 'menu:/accounting/months');
      expect(interpretation.destinationConfident, isTrue);
      expect(interpretation.searchText, 'gastos arriendo');
      expect(interpretation.searchConfident, isFalse);
    });

    test('sin forma o sin lectura no hay nada que ofrecer', () {
      expect(parseGlobalSearchInterpretation(phrase, null), isNull);
      expect(parseGlobalSearchInterpretation(phrase, {'ok': false}), isNull);
      expect(
        parseGlobalSearchInterpretation(
            phrase, {'ok': true, 'interpretation': null}),
        isNull,
      );
      expect(
        parseGlobalSearchInterpretation(phrase, {
          'ok': true,
          'interpretation': {
            'destination': null,
            'search': {'text': '   ', 'confidence': 'alta'},
          },
        }),
        isNull,
      );
    });

    test('el catálogo lleva los destinos de esta persona, no registros', () {
      final customer = GlobalSearchEntry(
        kind: GlobalSearchKind.customer,
        id: 'customer:1',
        title: 'Ana Ejemplo',
        route: '/clientes/1',
        fromServer: true,
      );
      final odd = GlobalSearchEntry(
        kind: GlobalSearchKind.menu,
        id: 'menu:javascript alert',
        title: 'Rara',
        route: '/rara',
      );
      final catalog = globalSearchInterpretCatalog([months, customer, odd]);
      expect(catalog, hasLength(1));
      expect(catalog.single['key'], 'menu:/accounting/months');
      expect(catalog.single['module'], 'Contabilidad');
      expect(catalog.single['names'], ['cuanto quedo']);
    });
  });

  test('un parecido no basta para dejar de preguntar', () {
    final tolerant = GlobalSearchResult(
      entry: GlobalSearchEntry(
        kind: GlobalSearchKind.product,
        id: 'product:1',
        title: 'Cámara 29',
        route: '/p/1',
        fromServer: true,
        fields: const [BikeFinderSearchField('Cámara 29')],
      ),
      tier: GlobalSearchTier.tolerant,
      subtier: 0,
      score: 10,
    );
    final outcome = GlobalSearchOutcome(
      query: GlobalSearchQuery.parse(phrase),
      groups: const [],
      flattened: [tolerant],
      usedFuzzyPass: true,
    );
    expect(
      globalSearchDeservesInterpretation(GlobalSearchQuery.parse(phrase), outcome),
      isTrue,
    );
  });
}
