import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_price_list.dart';
import 'package:vinabike_public_core/public_store/models/public_commerce_product_projection.dart';
import 'package:vinabike_public_core/public_store/seo/public_product_structured_data.dart';

void main() {
  group('catalogPlanIncludes', () {
    test('folds the lines under each numbered heading into its detail', () {
      final includes = catalogPlanIncludes(
        '1) Mantención de transmisión\n'
        'Limpieza profunda de:\n'
        '- Cadena\n'
        '- Ambos desviadores (cambios)\n'
        '- Piñón\n'
        '- Incluye lubricación\n'
        '2) Cables y piolas nuevas\n'
        '3) Revisión de los 4 ejes (apertura y re-engrasado):\n'
        '- Maza trasera\n'
        '- Motor (pedalier)\n'
        '4) Limpieza general: marco y ruedas. Se aplica renovador',
      );
      expect(includes.map((include) => include.title), [
        'Mantención de transmisión',
        'Cables y piolas nuevas',
        'Revisión de los 4 ejes (apertura y re-engrasado)',
        'Limpieza general: marco y ruedas. Se aplica renovador',
      ]);
      expect(
        includes[0].detail,
        'Limpieza profunda de: cadena, ambos desviadores (cambios), piñón, '
        'incluye lubricación',
      );
      expect(includes[1].detail, isEmpty);
      expect(includes[2].detail, 'maza trasera, motor (pedalier)');
    });

    test('without numbers each line is one include and acronyms keep case', () {
      expect(
        catalogPlanIncludes('- Ajuste de frenos\n\nRevisión SRAM\n')
            .map((include) => include.title),
        ['Ajuste de frenos', 'Revisión SRAM'],
      );
      expect(catalogPlanIncludes('  \n'), isEmpty);
    });
  });

  group('CatalogPriceList.build', () {
    const order = {'frenos': 2, 'mantenciones': 1, 'ruedas': 5};
    const names = {
      'frenos': 'Frenos',
      'mantenciones': 'Mantenciones',
      'ruedas': 'Ruedas',
    };

    CatalogPriceItem item(String id, num? price, String category) =>
        CatalogPriceItem(
          id: id,
          name: id,
          price: price,
          categoryId: category,
          description: category == 'mantenciones' ? '1) Algo' : '',
        );

    test('groups by category order, cheapest first, plans apart', () {
      final list = CatalogPriceList.build(
        items: [
          item('Centrado', 10000, 'ruedas'),
          item('Inflado', 0, 'ruedas'),
          item('Cámara', 1990, 'ruedas'),
          item('Purgado', 18000, 'frenos'),
          item('Full', 70000, 'mantenciones'),
          item('Básica', 24990, 'mantenciones'),
          item('Suelto', 5000, ''),
        ],
        compareCategories: (a, b) => order[a]!.compareTo(order[b]!),
        categoryLabel: (id) => names[id] ?? '',
        plansCategoryId: 'mantenciones',
      );
      expect(list.plans.map((plan) => plan.item.id), ['Básica', 'Full']);
      expect(list.plans.first.includes.single.title, 'Algo');
      expect(list.groups.map((group) => group.label), [
        'Frenos',
        'Ruedas',
        'Otros',
      ]);
      expect(list.groups[1].items.map((entry) => entry.id), [
        'Cámara',
        'Centrado',
        'Inflado',
      ]);
      expect(list.groups[1].items.last.priceLabel, 'Consultar');
      expect(list.listedCount, 5);
      expect(list.totalCount, 7);
    });
  });

  group('WebsiteCatalogPresentation price list', () {
    test('a price-list root keeps its hero, plans and closing band', () {
      final root = WebsiteCatalogPresentation.catalogRoot(
        WebsiteCatalogRoot.services,
      ).copyWith(
        layout: WebsiteCatalogLayout.priceList,
        heroTitle: 'Servicios del taller',
        heroDescription: 'Con su precio.',
        heroAction: const WebsiteActionValue(
          label: 'Agendar por WhatsApp',
          href: 'https://wa.me/56998357797',
        ),
        heroShowRating: true,
        plansCategoryId: 'plans-1',
        closingTitle: '¿No ves lo que necesitas?',
        closingAction: const WebsiteActionValue(
          label: 'Escribir',
          href: 'https://wa.me/56998357797',
          variant: WebsiteActionVariant.outline,
        ),
      );
      final restored = WebsiteCatalogPresentation.fromJson(root.toJson());
      expect(restored.layout, WebsiteCatalogLayout.priceList);
      expect(restored.heroTitle, 'Servicios del taller');
      expect(restored.heroAction?.label, 'Agendar por WhatsApp');
      expect(restored.heroShowRating, isTrue);
      expect(restored.plansCategoryId, 'plans-1');
      expect(restored.closingTitle, '¿No ves lo que necesitas?');
      expect(restored.closingAction?.variant, WebsiteActionVariant.outline);
      expect(restored.hasSamePersistedValue(root), isTrue);
    });

    test('a grid root keeps none of the price-list values', () {
      final grid = WebsiteCatalogPresentation.fromJson(const {
        'category_id': websiteServicesCatalogPresentationId,
        'layout': 'grid',
        'hero_title': 'Escondido',
        'hero_action': {'label': 'Ir', 'to': '/contacto'},
        'plans_category_id': 'plans-1',
        'closing_title': 'Escondido',
      });
      expect(grid.layout, WebsiteCatalogLayout.grid);
      expect(grid.heroTitle, isEmpty);
      expect(grid.heroAction, isNull);
      expect(grid.plansCategoryId, isEmpty);
      expect(grid.closingTitle, isEmpty);
    });

    test('only the services are a price list', () {
      final products = WebsiteCatalogPresentation.catalogRoot(
        WebsiteCatalogRoot.products,
      )
          .copyWith(
            layout: WebsiteCatalogLayout.priceList,
            heroTitle: 'Escondido',
            closingTitle: 'Escondido',
          )
          .normalizedForOwner();
      expect(products.layout, WebsiteCatalogLayout.grid);
      expect(products.heroTitle, isEmpty);
      expect(products.closingTitle, isEmpty);
    });

    test('a button half written is not saved', () {
      final services = WebsiteCatalogPresentation.catalogRoot(
        WebsiteCatalogRoot.services,
      )
          .copyWith(
            layout: WebsiteCatalogLayout.priceList,
            heroAction: const WebsiteActionValue(label: 'Agendar', href: ''),
            closingAction: const WebsiteActionValue(
              label: ' Escribir ',
              href: ' https://wa.me/56998357797 ',
            ),
          )
          .normalizedForOwner();
      expect(services.heroAction, isNull);
      expect(services.closingAction?.label, 'Escribir');
      expect(services.closingAction?.href, 'https://wa.me/56998357797');
    });

    test('the search folds accents, composed or decomposed, like NFD', () {
      const composed = CatalogPriceItem(
        id: 'a',
        name: 'Regulación de frenos',
        price: 4000,
        categoryId: 'frenos',
      );
      const decomposed = CatalogPriceItem(
        id: 'b',
        name: 'Regulacio\u0301n de frenos',
        price: 4000,
        categoryId: 'frenos',
      );
      for (final item in [composed, decomposed]) {
        expect(item.matches('regulacion'), isTrue, reason: item.id);
        expect(item.matches('REGULACIÓN'), isTrue, reason: item.id);
        expect(item.matches('purgado'), isFalse, reason: item.id);
        expect(item.matches('  '), isTrue, reason: item.id);
      }
    });

    test('the fullest plan is marked, the dearest of a tie, none alone', () {
      CatalogPriceList plans(List<(String, num, String)> rows) =>
          CatalogPriceList.build(
            items: [
              for (final (id, price, description) in rows)
                CatalogPriceItem(
                  id: id,
                  name: id,
                  price: price,
                  categoryId: 'p',
                  description: description,
                ),
            ],
            compareCategories: (a, b) => a.compareTo(b),
            categoryLabel: (_) => '',
            plansCategoryId: 'p',
          );
      expect(
        plans([('a', 1, '1) x\n2) y'), ('b', 2, '1) x')]).fullestPlan?.item.id,
        'a',
      );
      expect(
        plans([('a', 1, '1) x'), ('b', 2, '1) y')]).fullestPlan?.item.id,
        'b',
      );
      expect(plans([('a', 1, '1) x')]).fullestPlan, isNull);
    });

    test('the rating reads the synced setting, nothing without one', () {
      final settings = {
        'google_reviews_rating': '4.4',
        'google_reviews_total': '36',
      };
      final rating = CatalogPriceListRating.read((key) => settings[key] ?? '');
      expect(rating?.label, '4,4');
      expect(rating?.totalLabel, '36 reseñas en Google');
      expect(CatalogPriceListRating.read((_) => ''), isNull);
      expect(
        CatalogPriceListRating.read(
          (key) => key == 'google_reviews_rating' ? '5' : '1',
        )?.totalLabel,
        '1 reseña en Google',
      );
    });

    test('an action without label or destination is no action', () {
      final presentation = WebsiteCatalogPresentation.fromJson(const {
        'category_id': websiteServicesCatalogPresentationId,
        'layout': 'price_list',
        'hero_action': {'label': '', 'to': '/contacto'},
        'closing_action': {'label': 'Ir', 'to': ' '},
      });
      expect(presentation.heroAction, isNull);
      expect(presentation.closingAction, isNull);
    });
  });

  group('plans side by side (2026-11-18)', () {
    CatalogPricePlan plan(String id, String name, String description) =>
        CatalogPricePlan(
          CatalogPriceItem(
            id: id,
            name: name,
            price: 1,
            categoryId: 'p',
            description: description,
          ),
        );

    final basica = plan(
      'b',
      'Mantención Básica',
      '1) Cambio de piolas y fundas\n2) Regulación de frenos y cambios',
    );
    final full = plan(
      'f',
      'Mantención Full (bici rígida, frenos hidráulicos)',
      '1) Desarme completo de la bicicleta\n2) Mantención de transmisión\n'
          'Limpieza profunda de:\n- Cadena\n3) Mantención de cambios\n'
          '4) Purgado de frenos\n5) Cables, piolas y fundas nuevas',
    );

    test(
        'the heads share the word every name starts with, and a closing '
        'parenthesis goes under the name', () {
      final heads = catalogPlanHeads([
        basica.item.name,
        full.item.name,
      ]);
      expect([
        for (final head in heads) head.kicker
      ], [
        'Mantención',
        'Mantención',
      ]);
      expect([for (final head in heads) head.name], ['Básica', 'Full']);
      expect(heads[0].note, isEmpty);
      expect(heads[1].note, 'Bici rígida, frenos hidráulicos');
      // Nothing shared, or one plan alone: the names stay whole.
      expect(
        [
          for (final head in catalogPlanHeads(['Ajuste', 'Mantención Full']))
            (head.kicker, head.name),
        ],
        [('', 'Ajuste'), ('', 'Mantención Full')],
      );
      expect(
          catalogPlanHeads(['Mantención Full']).single.name, 'Mantención Full');
    });

    test(
        'each row puts on one line what each plan includes for it; a plan '
        'without it is an empty cell', () {
      final table = CatalogPlanTable.of(
        [basica, full],
        [
          CatalogPlanRow(
            label: 'Frenos y cambios',
            picks: {
              'b': ['Regulación de frenos y cambios'],
              // Case and accents aside, as the editor ticks them.
              'f': ['mantencion de cambios', 'PURGADO DE FRENOS'],
            },
          ),
          CatalogPlanRow(
            label: 'Mantención de transmisión',
            picks: {
              'f': ['Mantención de transmisión'],
            },
          ),
        ],
      );
      expect([
        for (final row in table.rows) row.label
      ], [
        'Frenos y cambios',
        'Mantención de transmisión',
      ]);
      expect(
        [for (final include in table.rows[0].cells[1]) include.title],
        ['Mantención de cambios', 'Purgado de frenos'],
      );
      expect(table.rows[1].cells[0], isEmpty);
      expect(
        table.rows[1].cells[1].single.detail,
        'Limpieza profunda de: cadena',
      );
      // What no row holds follows the rows in its own column.
      expect(
        [for (final include in table.extras[0]) include.title],
        ['Cambio de piolas y fundas'],
      );
      expect(
        [for (final include in table.extras[1]) include.title],
        ['Desarme completo de la bicicleta', 'Cables, piolas y fundas nuevas'],
      );
      expect(table.extraLines, 2);
      expect(table.cellLines, 4);
    });

    test(
        'without rows each plan lists what it includes; a row no plan '
        'answers is left out', () {
      final bare = CatalogPlanTable.of([basica, full], const []);
      expect(bare.rows, isEmpty);
      expect(bare.extras[1], hasLength(5));
      expect(bare.cellLines, 5);
      final stale = CatalogPlanTable.of([
        basica,
        full
      ], [
        CatalogPlanRow(
          label: 'Ejes',
          picks: {
            'f': ['Revisión de los 4 ejes'],
          },
        ),
      ]);
      expect(stale.rows, isEmpty);
    });

    test(
        'a row ticks and unticks a line, and the presentation keeps its '
        'rows only on a price list with plans', () {
      final row = CatalogPlanRow(label: ' Frenos ')
          .toggled('b', 'Regulación de frenos y cambios')
          .toggled('f', 'Purgado de frenos');
      expect(row.label, 'Frenos');
      expect(row.holds('f', 'purgado de frenos'), isTrue);
      expect(row.toggled('f', 'Purgado de frenos').picksOf('f'), isEmpty);
      final presentation = WebsiteCatalogPresentation.fromJson({
        'category_id': websiteServicesCatalogPresentationId,
        'layout': 'price_list',
        'plans_category_id': 'p',
        'plan_rows': [row.toJson()],
      });
      expect(presentation.planRows.single.picksOf('b'), [
        'Regulación de frenos y cambios',
      ]);
      expect(
        WebsiteCatalogPresentation.fromJson(
          presentation.toJson(),
        ).hasSamePersistedValue(presentation),
        isTrue,
      );
      // Without plans, or saved before the rows, nothing is written.
      final noPlans = WebsiteCatalogPresentation.fromJson({
        ...presentation.toJson(),
        'plans_category_id': '',
      });
      expect(noPlans.planRows, isEmpty);
      expect(noPlans.toJson().containsKey('plan_rows'), isFalse);
    });
  });

  group('price mode (2026-10-10)', () {
    test('a service reads «Desde», «A cotizar» or its exact price', () {
      expect(catalogPriceLabel(1000, mode: 'from'), startsWith('Desde \$'));
      expect(catalogPriceLabel(0, mode: 'quote'), 'A cotizar');
      expect(catalogPriceLabel(90000, mode: 'quote'), 'A cotizar');
      expect(catalogPriceLabel(0), 'Consultar');
      expect(catalogHeroPriceLabel(1990), isNot(contains(r'$ ')));
      expect(
        const CatalogPriceItem(
          id: 's',
          name: 'Instalación de piezas',
          price: 1000,
          categoryId: 'c',
          priceMode: 'from',
        ).priceLabel,
        startsWith('Desde'),
      );
    });

    test('the service page offers the lowest price or none', () {
      Map<String, dynamic> serviceNode(String mode, num price) {
        final data = buildPublicServiceStructuredData(
          commerce: PublicCommerceProductProjection.fromJson({
            'id': 'a1790000-0000-4000-8000-000000000001',
            'name': 'Instalación de piezas',
            'price': price,
            'product_type': 'service',
          }),
          serviceUrl: 'https://vinabike.cl/productos/instalacion',
          storeUrl: 'https://vinabike.cl',
          priceMode: mode,
        );
        return (data['@graph'] as List).first as Map<String, dynamic>;
      }

      expect(serviceNode('exact', 1990)['offers']['@type'], 'Offer');
      expect(serviceNode('from', 1000)['offers']['@type'], 'AggregateOffer');
      expect(serviceNode('from', 1000)['offers']['lowPrice'], isNotNull);
      expect(serviceNode('quote', 0).containsKey('offers'), isFalse);
      expect(serviceNode('quote', 50000).containsKey('offers'), isFalse);
    });
  });

  group('more tabs of plans (2026-11-30)', () {
    // The Lo Vásquez packs sat among the shop's plans; the owner: «pon los
    // de lo vasquez en un segundo tab».
    CatalogPriceItem service(
      String id,
      String name,
      num price,
      String category, [
      String description = '',
    ]) =>
        CatalogPriceItem(
          id: id,
          name: name,
          price: price,
          categoryId: category,
          description: description,
        );

    final items = [
      service('basica', 'Mantención Básica', 24990, 'mant', '1) Frenos'),
      service('full', 'Mantención Full', 70000, 'mant', '1) Todo\n2) Más'),
      service('completo', 'Pack Lo Vásquez: Completo', 37990, 'packs',
          'Lo de los otros dos más una cámara.'),
      service('puesta', 'Pack Lo Vásquez: Puesta a punto', 14990, 'packs',
          'Frenos y cambios.'),
      service('noche', 'Pack Lo Vásquez: Noche segura', 27990, 'packs',
          'La puesta a punto más luces.'),
      service('purgado', 'Purgado', 18000, 'frenos'),
    ];
    const names = {
      'mant': 'Mantenciones',
      'packs': 'Packs Lo Vásquez',
      'frenos': 'Frenos',
    };
    const intros = {'packs': 'Tu bici lista para la noche del 7 al 8.'};
    const order = {'packs': 0, 'mant': 1, 'frenos': 2};

    CatalogPriceList build({List<String> tabs = const ['packs']}) =>
        CatalogPriceList.build(
          items: items,
          compareCategories: (a, b) => order[a]!.compareTo(order[b]!),
          categoryLabel: (id) => names[id] ?? '',
          plansCategoryId: 'mant',
          tabCategoryIds: tabs,
        );

    List<CatalogPlanTabView> views(
      WebsiteCatalogPresentation presentation,
      CatalogPriceList list,
    ) =>
        presentation.planTabViews(
          list,
          categoryName: (id) => names[id] ?? '',
          categoryIntro: (id) => intros[id] ?? '',
        );

    final services = WebsiteCatalogPresentation.catalogRoot(
      WebsiteCatalogRoot.services,
    ).copyWith(
      layout: WebsiteCatalogLayout.priceList,
      plansCategoryId: 'mant',
      planTabs: [CatalogPlanTab(categoryId: 'packs')],
    );

    test(
        "a tab's services leave the list and go side by side, cheapest "
        'first', () {
      final list = build();
      expect(list.plans.map((plan) => plan.item.id), ['basica', 'full']);
      expect(list.tabPlans['packs']?.map((plan) => plan.item.id), [
        'puesta',
        'noche',
        'completo',
      ]);
      expect(list.groups.map((group) => group.label), ['Frenos']);
      expect(list.listedCount, 1);
      expect(list.totalCount, 6);
      // Without the tab, the packs are a group of the list again.
      expect(
        build(tabs: const []).groups.map((group) => group.label),
        ['Packs Lo Vásquez', 'Frenos'],
      );
      // The plans' own category is never a tab.
      expect(build(tabs: const ['mant']).tabPlans, isEmpty);
    });

    test(
        'the tabs are the plans first, then each tab under its category '
        'or its label; one with nothing published is not drawn', () {
      final list = build();
      final tabs = views(services, list);
      expect([
        for (final tab in tabs) tab.label
      ], [
        'Mantenciones',
        'Packs Lo Vásquez',
      ]);
      expect(tabs.first.intro, isEmpty);
      expect(tabs.last.intro, 'Tu bici lista para la noche del 7 al 8.');
      expect(tabs.first.plans.length, 2);
      expect(tabs.last.rows, isEmpty);
      // Each pack says what it includes in one line, so the dearest of the
      // tie is the fullest: Completo has the other two inside.
      expect(tabs.last.fullest?.item.id, 'completo');
      expect(
        views(
          services.copyWith(
            planTabs: [
              CatalogPlanTab(categoryId: 'packs', label: ' Lo Vásquez ')
            ],
          ),
          list,
        ).last.label,
        'Lo Vásquez',
      );
      // The campaign over (its services unpublished), its tab goes.
      final over = CatalogPriceList.build(
        items: [
          for (final item in items)
            if (item.categoryId != 'packs') item,
        ],
        compareCategories: (a, b) => order[a]!.compareTo(order[b]!),
        categoryLabel: (id) => names[id] ?? '',
        plansCategoryId: 'mant',
        tabCategoryIds: const ['packs'],
      );
      expect([
        for (final tab in views(services, over)) tab.label
      ], [
        'Mantenciones',
      ]);
    });

    test(
        'the presentation keeps its tabs, once each and never the plans '
        "own; a grid keeps none", () {
      final restored = WebsiteCatalogPresentation.fromJson(
        services.copyWith(
          planTabs: [CatalogPlanTab(categoryId: 'packs', label: 'Packs')],
        ).toJson(),
      );
      expect(restored.planTabs.single.categoryId, 'packs');
      expect(restored.planTabs.single.label, 'Packs');
      expect(restored.toJson()['plan_tabs'], [
        {'category_id': 'packs', 'label': 'Packs'},
      ]);
      expect(
        services.copyWith(planTabs: const []).toJson().containsKey('plan_tabs'),
        isFalse,
      );
      final dirty = WebsiteCatalogPresentation.fromJson(const {
        'category_id': websiteServicesCatalogPresentationId,
        'layout': 'price_list',
        'plans_category_id': 'mant',
        'plan_tabs': [
          {'category_id': 'packs'},
          {'category_id': ' packs '},
          {'category_id': 'mant'},
          {'category_id': ''},
          'not a tab',
        ],
      }).normalizedForOwner();
      expect([for (final tab in dirty.planTabs) tab.categoryId], ['packs']);
      final grid = WebsiteCatalogPresentation.fromJson(const {
        'category_id': websiteServicesCatalogPresentationId,
        'layout': 'grid',
        'plan_tabs': [
          {'category_id': 'packs'},
        ],
      });
      expect(grid.planTabs, isEmpty);
    });

    test(
        'the heads share every word the names start with, without the '
        'colon that closes them', () {
      final heads = catalogPlanHeads([
        'Pack Lo Vásquez: Puesta a punto',
        'Pack Lo Vásquez: Noche segura',
        'Pack Lo Vásquez: Completo',
      ]);
      expect({for (final head in heads) head.kicker}, {'Pack Lo Vásquez'});
      expect([
        for (final head in heads) head.name
      ], [
        'Puesta a punto',
        'Noche segura',
        'Completo',
      ]);
      // Each name keeps a word of its own, and the shop's plans still share
      // one word only.
      expect(
        [
          for (final head in catalogPlanHeads([
            'Mantención Full',
            'Mantención Full Plus',
          ]))
            (head.kicker, head.name),
        ],
        [('Mantención', 'Full'), ('Mantención', 'Full Plus')],
      );
      expect(
        [
          for (final head in catalogPlanHeads([
            'Mantención Básica',
            'Mantención Semi',
            'Mantención Full (bici rígida, frenos mecánicos)',
          ]))
            (head.kicker, head.name),
        ],
        [
          ('Mantención', 'Básica'),
          ('Mantención', 'Semi'),
          ('Mantención', 'Full'),
        ],
      );
    });
  });
}
