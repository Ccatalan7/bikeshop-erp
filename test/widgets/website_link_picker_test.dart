import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/widgets/website_link_picker.dart';
import 'package:vinabike_erp/modules/website/widgets/website_link_value_editor.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

const _categories = [
  WebsiteLinkCategoryOptionData(
    id: 'cat-1',
    name: 'Neumáticos',
    fullPath: 'Ruedas / Neumáticos',
    showOnWebsite: true,
    markedWebProductCount: 3,
    subtreeMarkedWebProductCount: 45,
    publicSlug: 'neumaticos',
  ),
  WebsiteLinkCategoryOptionData(
    id: 'cat-2',
    name: 'Adaptadores',
    fullPath: 'Accesorios / Adaptadores',
    showOnWebsite: false,
    markedWebProductCount: 0,
    subtreeMarkedWebProductCount: 0,
  ),
  WebsiteLinkCategoryOptionData(
    id: 'cat-3',
    name: 'Bombines',
    fullPath: 'Accesorios / Bombines',
    showOnWebsite: true,
    markedWebProductCount: 1,
    subtreeMarkedWebProductCount: 1,
  ),
];

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
    );
  });

  String? chosen;

  Future<void> open(
    WidgetTester tester, {
    String value = '',
    List<WebsiteLinkKind> kinds = WebsiteLinkKind.values,
    List<WebsiteLinkSection> sections = const [],
    bool removable = false,
    Size size = const Size(1200, 800),
  }) async {
    chosen = null;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.language,
          brightness: Brightness.dark,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final choice = await showDialog<WebsiteLinkChoice>(
                  context: context,
                  builder: (_) => WebsiteLinkPickerDialog(
                    value: value,
                    kinds: kinds,
                    sections: sections,
                    removable: removable,
                    categoryLoader: () async => _categories,
                  ),
                );
                chosen = choice?.href;
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> kind(WidgetTester tester, WebsiteLinkKind kind) async {
    await tester.tap(
      find.byKey(ValueKey<String>('website-link-kind-${kind.name}')),
    );
    await tester.pumpAndSettle();
  }

  const scope = ValueKey<String>('website-catalog-category-scope');

  testWidgets('a page is one touch away', (tester) async {
    await open(tester, value: '/');
    await tester.enterText(
      find.byKey(const ValueKey('website-editor-list-search')),
      'devoluci',
    );
    await tester.pump();
    expect(find.text('Contacto'), findsNothing);
    await tester.tap(find.text('Devoluciones'));
    await tester.pumpAndSettle();
    expect(chosen, '/devoluciones');
  });

  testWidgets('a category opens at itself, with what it shows', (tester) async {
    await open(
      tester,
      value: '/productos?category=cat-1&category_scope=direct',
    );
    // First in its list, with what its link shows: its own products only.
    expect(find.text('3 productos · Ruedas'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Neumáticos')).dy,
      lessThan(tester.getTopLeft(find.text('Bombines')).dy),
    );

    await tester.tap(find.byKey(scope));
    await tester.pumpAndSettle();
    await tester.tap(find.text('45 productos · Ruedas'));
    await tester.pumpAndSettle();
    expect(chosen, '/productos/categoria/neumaticos');
  });

  testWidgets('what a customer cannot see is said, and linked all the same',
      (tester) async {
    await open(tester, value: '/productos/categoria/neumaticos');
    await tester.tap(find.text('Adaptadores'));
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    expect(
        find.text('Oculta · Adaptadores', findRichText: true), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('website-link-unseen-apply')),
    );
    await tester.pumpAndSettle();
    expect(chosen, '/productos?category=cat-2');
  });

  testWidgets('a search keeps its words, its category and what it shows',
      (tester) async {
    await open(
      tester,
      value: '/productos?category=cat-3&search=maxxis&category_scope=direct',
    );
    expect(find.text('maxxis'), findsOneWidget);
    expect(find.text('Accesorios / Bombines'), findsOneWidget);
    expect(find.byKey(scope), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Aplicar'));
    await tester.pumpAndSettle();
    expect(
      chosen,
      '/productos?category=cat-3&q=maxxis&category_scope=direct',
    );
  });

  testWidgets('a section of the page', (tester) async {
    await open(
      tester,
      value: '#s-1',
      sections: const [
        WebsiteLinkSection(href: '#s-1', name: 'Carrusel'),
        WebsiteLinkSection(
          href: '#s-2',
          name: 'Galería',
          words: 'Desde el taller',
        ),
      ],
    );
    await tester.tap(find.text('Desde el taller'));
    await tester.pumpAndSettle();
    expect(chosen, '#s-2');
  });

  testWidgets('an address is written, and what is none is not linked',
      (tester) async {
    await open(tester, value: 'https://instagram.com/vina.bike');
    final field = find.byKey(const ValueKey('website-link-external-url'));
    expect(
      tester.widget<TextField>(field).controller!.text,
      'https://instagram.com/vina.bike',
    );
    await tester.enterText(field, 'no es');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Aplicar'));
    await tester.pumpAndSettle();
    expect(find.text('No es una dirección'), findsOneWidget);

    await tester.enterText(field, '+56 9 1234 5678');
    await tester.pump();
    expect(find.text('Teléfono'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Aplicar'));
    await tester.pumpAndSettle();
    expect(chosen, 'tel:+56912345678');
  });

  testWidgets('it can be taken out, where it can', (tester) async {
    await open(tester, value: '/contacto');
    expect(find.text('Sin enlace'), findsNothing);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(chosen, isNull);

    await open(tester, value: '/contacto', removable: true);
    await tester.tap(find.text('Sin enlace'));
    await tester.pumpAndSettle();
    expect(chosen, '');
  });

  testWidgets('on a phone its kinds go over the list', (tester) async {
    await open(tester, size: const Size(390, 780));
    await kind(tester, WebsiteLinkKind.category);
    expect(find.text('Bombines'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a link is what it leads to', () {
    expect(WebsiteLinkKind.of(''), WebsiteLinkKind.page);
    expect(WebsiteLinkKind.of('/contacto'), WebsiteLinkKind.page);
    expect(WebsiteLinkKind.of('/guias/cadena'), WebsiteLinkKind.page);
    expect(
      WebsiteLinkKind.of('/productos/categoria/ruedas'),
      WebsiteLinkKind.category,
    );
    expect(
      WebsiteLinkKind.of('/productos/categoria/ruedas?category_scope=direct'),
      WebsiteLinkKind.category,
    );
    expect(WebsiteLinkKind.of('/productos?q=xt'), WebsiteLinkKind.search);
    expect(
      WebsiteLinkKind.of('/productos/camara/AE0037'),
      WebsiteLinkKind.product,
    );
    expect(WebsiteLinkKind.of('#s-1'), WebsiteLinkKind.section);
    expect(WebsiteLinkKind.of('/#s-1'), WebsiteLinkKind.section);
    expect(WebsiteLinkKind.of('https://wa.me/1'), WebsiteLinkKind.address);
    expect(WebsiteLinkKind.of('tel:+56912345678'), WebsiteLinkKind.address);
    expect(WebsiteLinkKind.of('/otra-ruta'), WebsiteLinkKind.address);
  });

  test('a link says where it leads in a few words', () {
    String said(String href) => WebsiteLinkValueEditor.summarize(href);
    expect(said(''), 'Sin enlace');
    expect(said('/'), 'Inicio');
    expect(said('/guias'), 'Guías');
    expect(said('/guias/frenos-de-bicicleta'), 'Guía: Frenos de bicicleta');
    expect(said('/pagina/packs-lo-vasquez'), 'Página: Packs lo vasquez');
    expect(said('/productos/categoria/mazas-traseras'),
        'Categoría: Mazas traseras');
    expect(
      said('/productos/categoria/cadenas?category_scope=direct'),
      'Categoría: Cadenas · sin subcategorías',
    );
    expect(
      said('/productos?category=11111111-1111-4111-8111-111111111111'),
      'Categoría',
    );
    expect(said('/productos?q=shimano'), 'Catálogo · «shimano»');
    expect(
      said('/productos/categoria/cadenas?q=kmc&type=product'),
      'Productos · Cadenas · «kmc»',
    );
    expect(said('/productos/camara-aro-26/AE0037'), 'Producto: Camara aro 26');
    expect(said('https://www.instagram.com/vina.bike/'),
        'instagram.com/vina.bike');
    expect(said('tel:+56912345678'), '+56912345678');
    expect(said('#top'), 'Inicio de la página');
    expect(said('#s-1'), 'Una sección de la página');
    expect(said('/#s-1'), 'Una sección de Inicio');
  });

  test('an address is read as it is written', () {
    expect(websiteLinkAddress('vinabike.cl'), 'https://vinabike.cl');
    expect(websiteLinkAddress(' https://wa.me/569 '), 'https://wa.me/569');
    expect(websiteLinkAddress('a@b.cl'), 'mailto:a@b.cl');
    expect(websiteLinkAddress('32 212 3456 7'), 'tel:3221234567');
    expect(websiteLinkAddress('/contacto'), '/contacto');
    expect(websiteLinkAddress('#s-1'), '#s-1');
    for (final none in ['', 'hola', 'hola que tal', '#', 'tel:']) {
      expect(websiteLinkAddress(none), isNull, reason: none);
    }
  });
}
