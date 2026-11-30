import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/public_store/widgets/catalog_price_list_view.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_price_list.dart';

void main() {
  const plans = 'plans';
  const order = {plans: 1, 'frenos': 2, 'ruedas': 3};
  const names = {plans: 'Mantenciones', 'frenos': 'Frenos', 'ruedas': 'Ruedas'};

  final presentation = WebsiteCatalogPresentation.catalogRoot(
    WebsiteCatalogRoot.services,
  ).copyWith(
    layout: WebsiteCatalogLayout.priceList,
    heroTitle: 'Servicios del taller',
    heroAction: const WebsiteActionValue(
      label: 'Agendar por WhatsApp',
      href: 'https://wa.me/56998357797',
    ),
    heroShowRating: true,
    plansCategoryId: plans,
    closingTitle: '¿No ves lo que necesitas?',
  );

  CatalogPriceList list() => CatalogPriceList.build(
        items: const [
          CatalogPriceItem(
            id: 'basica',
            name: 'Mantención Básica',
            price: 24990,
            categoryId: plans,
            description: '1) Cambio de piolas\n2) Ajuste de cambios',
          ),
          CatalogPriceItem(
            id: 'full',
            name: 'Mantención Full',
            price: 70000,
            categoryId: plans,
            description: '1) Desarme\n2) Transmisión\n- Cadena\n3) Centrado',
          ),
          CatalogPriceItem(
            id: 'purgado',
            name: 'Purgado de frenos',
            price: 18000,
            categoryId: 'frenos',
          ),
          CatalogPriceItem(
            id: 'regulacion',
            name: 'Regulación de frenos',
            price: 4000,
            categoryId: 'frenos',
          ),
          CatalogPriceItem(
            id: 'centrado',
            name: 'Centrado de rueda',
            price: 10000,
            categoryId: 'ruedas',
          ),
        ],
        compareCategories: (a, b) => order[a]!.compareTo(order[b]!),
        categoryLabel: (id) => names[id] ?? '',
        plansCategoryId: plans,
      );

  /// The plans' tabs as the pages give them: the plan category's name and
  /// description.
  List<CatalogPlanTabView> tabsOf(
    WebsiteCatalogPresentation shown,
    CatalogPriceList built, {
    Map<String, String> intros = const {
      plans: 'Para dejar la bici al día de una vez.',
    },
  }) =>
      shown.planTabViews(
        built,
        categoryName: (id) => names[id] ?? '',
        categoryIntro: (id) => intros[id] ?? '',
      );

  Widget view({
    String initialQuery = '',
    bool Function(String href)? isActionShown,
    List<String>? opened,
  }) {
    final built = list();
    return CatalogPriceListView(
      presentation: presentation,
      list: built,
      title: presentation.heroTitle,
      intro: 'Con su precio, IVA incluido.',
      heroImageUrl: '',
      rootLabel: 'Servicios',
      planTabs: tabsOf(presentation, built),
      rating: const CatalogPriceListRating(4.4, 36),
      initialQuery: initialQuery,
      isActionShown: isActionShown,
      onOpenItem: opened?.add,
      onAction: opened == null ? null : (action) => opened.add(action.href),
    );
  }

  Future<List<String>> pump(
    WidgetTester tester, {
    required Size size,
  }) async {
    final opened = <String>[];
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: view(opened: opened)),
        ),
      ),
    );
    return opened;
  }

  testWidgets(
    'the plans side by side (2026-11-18): the buttons and each row on one '
    'line, a plan without a row says so, and a phone shows only what each '
    'plan includes',
    (tester) async {
      final compared = presentation.copyWith(
        planRows: [
          CatalogPlanRow(
            label: 'Cambios',
            picks: {
              'basica': ['Ajuste de cambios'],
            },
          ),
          CatalogPlanRow(
            label: 'Transmisión',
            picks: {
              'full': ['Transmisión'],
            },
          ),
        ],
      );
      Future<void> show(Size size) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: CatalogPriceListView(
                  presentation: compared,
                  list: list(),
                  title: compared.heroTitle,
                  intro: '',
                  heroImageUrl: '',
                  rootLabel: 'Servicios',
                  planTabs: tabsOf(compared, list(), intros: const {}),
                ),
              ),
            ),
          ),
        );
      }

      addTearDown(tester.view.reset);
      await show(const Size(1280, 3200));
      // The word both names start with goes above; the rest is the name.
      expect(find.text('MANTENCIÓN'), findsNWidgets(2));
      expect(find.text('BÁSICA'), findsOneWidget);
      expect(find.text('FULL'), findsOneWidget);
      // The hero's button, then one per plan, the plans' on one line.
      final buttons = find.text('AGENDAR POR WHATSAPP');
      expect(buttons, findsNWidgets(3));
      expect(
        tester.getTopLeft(buttons.at(1)).dy,
        tester.getTopLeft(buttons.at(2)).dy,
      );
      // A row is one line: what the Básica includes beside the Full's cross.
      expect(find.text('Cambios'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Ajuste de cambios')).dy,
        tester.getTopLeft(find.text('Cambios')).dy,
      );
      expect(find.text('Transmisión'), findsNWidgets(2));
      expect(find.byIcon(Icons.close_rounded), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await show(const Size(390, 5000));
      expect(find.text('Cambios'), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(find.text('Transmisión'), findsOneWidget);
      expect(find.text('LA MÁS COMPLETA'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'draws the hero, the plans with the fullest marked, every group and '
    'the closing band',
    (tester) async {
      final opened = await pump(tester, size: const Size(1280, 3200));
      expect(find.text('SERVICIOS DEL TALLER'), findsOneWidget);
      expect(find.text('4,4'), findsOneWidget);
      expect(find.text('36 reseñas en Google'), findsOneWidget);
      expect(find.text('MANTENCIONES'), findsOneWidget);
      expect(
          find.text('Para dejar la bici al día de una vez.'), findsOneWidget);
      // Only the plan that includes the most is marked.
      expect(find.text('LA MÁS COMPLETA'), findsOneWidget);
      expect(find.text('\$ 24.990'), findsOneWidget);
      expect(find.text('Cadena'), findsOneWidget);
      expect(find.text('TODOS LOS SERVICIOS'), findsOneWidget);
      expect(find.text('FRENOS'), findsOneWidget);
      expect(find.text('2 servicios'), findsOneWidget);
      expect(find.text('1 servicio'), findsOneWidget);
      // Cheapest first inside a group, in reading order (two columns).
      final cheaper = tester.getTopLeft(find.text('Regulación de frenos'));
      final dearer = tester.getTopLeft(find.text('Purgado de frenos'));
      expect(
        cheaper.dy < dearer.dy ||
            (cheaper.dy == dearer.dy && cheaper.dx < dearer.dx),
        isTrue,
      );
      expect(find.text('¿NO VES LO QUE NECESITAS?'), findsOneWidget);

      await tester.tap(find.text('Purgado de frenos'));
      await tester.tap(find.text('AGENDAR POR WHATSAPP').first);
      expect(opened, ['purgado', 'https://wa.me/56998357797']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the search keeps the groups that match, accents aside', (
    tester,
  ) async {
    await pump(tester, size: const Size(1280, 3200));
    await tester.enterText(find.byType(TextField), 'regulacion');
    await tester.pump();
    expect(find.text('Regulación de frenos'), findsOneWidget);
    expect(find.text('Purgado de frenos'), findsNothing);
    expect(find.text('RUEDAS'), findsNothing);

    await tester.enterText(find.byType(TextField), 'cadena');
    await tester.pump();
    expect(find.text('No hay servicios con ese nombre.'), findsOneWidget);
  });

  testWidgets('on a phone every group but the first folds until opened', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 4200));
    expect(find.text('Regulación de frenos'), findsOneWidget);
    expect(find.text('Centrado de rueda'), findsNothing);
    await tester.tap(find.text('RUEDAS'));
    await tester.pump();
    expect(find.text('Centrado de rueda'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an action a visitor may not follow is not drawn', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 3200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: view(isActionShown: (href) => !href.contains('wa.me')),
          ),
        ),
      ),
    );
    expect(find.text('AGENDAR POR WHATSAPP'), findsNothing);
    expect(find.text('MANTENCIONES'), findsOneWidget);
  });

  testWidgets('a new ?q= replaces the search', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 3200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget app(String query) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: view(initialQuery: query)),
          ),
        );
    await tester.pumpWidget(app('purgado'));
    expect(find.text('Purgado de frenos'), findsOneWidget);
    expect(find.text('Centrado de rueda'), findsNothing);
    await tester.pumpWidget(app('centrado'));
    await tester.pump();
    expect(find.text('Centrado de rueda'), findsOneWidget);
    expect(find.text('Purgado de frenos'), findsNothing);
  });

  testWidgets(
    'a second tab of plans (2026-11-30): the campaign\'s packs apart from '
    'the shop\'s plans, out of the list, one tab open at a time',
    (tester) async {
      // The owner: «pon los de lo vasquez en un segundo tab».
      const packs = 'packs';
      final tabbed = presentation.copyWith(
        planTabs: [CatalogPlanTab(categoryId: packs)],
      );
      final built = CatalogPriceList.build(
        items: [
          ...list().plans.map((plan) => plan.item),
          for (final group in list().groups) ...group.items,
          const CatalogPriceItem(
            id: 'puesta',
            name: 'Pack Lo Vásquez: Puesta a punto',
            price: 14990,
            categoryId: packs,
            description: 'Frenos, cambios y aprietes.',
          ),
          const CatalogPriceItem(
            id: 'completo',
            name: 'Pack Lo Vásquez: Completo',
            price: 37990,
            priceMode: 'from',
            categoryId: packs,
            description: 'Lo del pack más luces, cámara y bombín.',
          ),
        ],
        compareCategories: (a, b) => (order[a] ?? 0).compareTo(order[b] ?? 0),
        categoryLabel: (id) =>
            id == packs ? 'Packs Lo Vásquez' : names[id] ?? '',
        plansCategoryId: plans,
        tabCategoryIds: const [packs],
      );
      Future<void> show(Size size) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: CatalogPriceListView(
                  presentation: tabbed,
                  list: built,
                  title: tabbed.heroTitle,
                  intro: '',
                  heroImageUrl: '',
                  rootLabel: 'Servicios',
                  planTabs: tabbed.planTabViews(
                    built,
                    categoryName: (id) =>
                        id == packs ? 'Packs Lo Vásquez' : names[id] ?? '',
                    categoryIntro: (id) => id == packs
                        ? 'Tu bici lista para la noche del 7 al 8.'
                        : 'Para dejar la bici al día de una vez.',
                  ),
                ),
              ),
            ),
          ),
        );
      }

      addTearDown(tester.view.reset);
      await show(const Size(1280, 3200));
      final first = find.byKey(const ValueKey<String>('catalog-plan-tab-0'));
      final second = find.byKey(const ValueKey<String>('catalog-plan-tab-1'));
      expect(
        find.descendant(of: first, matching: find.text('MANTENCIONES')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('PACKS LO VÁSQUEZ')),
        findsOneWidget,
      );
      // The packs are no group of the list: their name is only the tab's.
      expect(find.text('PACKS LO VÁSQUEZ'), findsOneWidget);
      expect(find.text('BÁSICA'), findsOneWidget);
      expect(find.text('PUESTA A PUNTO'), findsNothing);
      expect(
        find.text('Para dejar la bici al día de una vez.'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(first),
        matchesSemantics(
          isButton: true,
          hasSelectedState: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
          isFocusable: true,
          hasFocusAction: true,
          hasTapAction: true,
          label: 'MANTENCIONES',
        ),
      );

      await tester.tap(second);
      await tester.pump();
      expect(find.text('BÁSICA'), findsNothing);
      // The words the packs' names share go above; the rest is the name.
      expect(find.text('PACK LO VÁSQUEZ'), findsNWidgets(2));
      expect(find.text('PUESTA A PUNTO'), findsOneWidget);
      expect(find.text('COMPLETO'), findsOneWidget);
      expect(
          find.text('Tu bici lista para la noche del 7 al 8.'), findsOneWidget);
      expect(find.text('Para dejar la bici al día de una vez.'), findsNothing);
      // Completo has the other inside: one line each, the dearest marked.
      expect(find.text('LA MÁS COMPLETA'), findsOneWidget);
      expect(find.textContaining('Desde'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // On a phone the tabs stay and the open one keeps its plans.
      await show(const Size(390, 5000));
      expect(find.text('PUESTA A PUNTO'), findsOneWidget);
      expect(tester.getSize(second).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );
}
