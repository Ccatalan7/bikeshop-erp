import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/workspace_chrome_theme.dart';
import 'package:vinabike_erp/shared/widgets/main_layout.dart';

import '../support/real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'a page action in the compact header reads on the chrome in $brightness',
        (tester) async {
      final navigation = NavigationService();
      final workspaces = WorkspaceManager(
        sessionIdentity: 'main-layout-compact-actions-$brightness',
      );
      final appearance = AppearanceService();
      final chat = ChatProvider();
      addTearDown(navigation.dispose);
      addTearDown(workspaces.dispose);
      addTearDown(appearance.dispose);
      addTearDown(chat.dispose);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<NavigationService>.value(value: navigation),
            ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
            ChangeNotifierProvider<AppearanceService>.value(value: appearance),
            ChangeNotifierProvider<ChatProvider>.value(value: chat),
          ],
          child: MaterialApp(
            theme: AppTheme.resolve(
              preset: AppearancePresets.all.first,
              brightness: brightness,
            ),
            home: MainLayout(
              title: 'Trek Marlin 7',
              onBackPressed: () {},
              compactHeader: MainLayoutCompactHeader(
                title: 'Trek Marlin 7',
                actions: [
                  IconButton(
                    tooltip: 'Editar bicicleta',
                    onPressed: () {},
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ],
              ),
              body: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final context = tester.element(find.byIcon(Icons.edit_outlined));
      final chrome = WorkspaceChromeTheme.resolve(
        palette: appearance.sidebarPalette,
        brightness: brightness,
      );
      final iconColor = tester
          .widget<RichText>(
            find.descendant(
              of: find.byIcon(Icons.edit_outlined),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style
          ?.color;
      expect(context.mounted, isTrue);
      expect(iconColor, chrome.foreground);
      expect(tester.takeException(), isNull);
    });
  }

  // Los cinco accesos fijos y lo de la página no caben en la misma línea de un
  // teléfono: «Nuevo» se dibujaba encima del menú y el buscador quedaba en 68 px.
  // Con letra de verdad, que es la que decide si el título cabe.
  for (final width in const [360.0, 384.0, 412.0]) {
    for (final scale in const [1.0, 1.3]) {
      testWidgets('nada se pisa en ${width.toInt()} px con letra $scale',
          (tester) async {
        await _pump(
          tester,
          width: width,
          scale: scale,
          header: MainLayoutCompactHeader(
            title: 'Trabajos',
            contextLine: 'Activos · 42 · 3 vencidos',
            actions: [
              TextButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Nuevo'),
              ),
              IconButton(
                onPressed: () {},
                icon: const Icon(Icons.manage_search_rounded),
              ),
              IconButton(
                onPressed: () {},
                icon: const Icon(Icons.more_vert),
              ),
            ],
          ),
        );

        final title = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text('Trabajos'),
            matching: find.byType(RichText),
          ),
        );
        expect(title.didExceedMaxLines, isFalse);
        expect(title.size.width, greaterThan(40));

        final pieces = {
          'menú': find.byKey(const ValueKey('main-layout-mobile-menu')),
          'título': find.text('Trabajos'),
          'buscar': find.byKey(const ValueKey('main-layout-mobile-search')),
          'avisos':
              find.byKey(const ValueKey('main-layout-mobile-notifications')),
          'mensajes': find.byKey(const ValueKey('main-layout-mobile-messages')),
          'tareas': find.byKey(const ValueKey('main-layout-mobile-workspaces')),
          'contexto': _contextLine('Activos · 42 · 3 vencidos'),
          'nuevo': find.ancestor(
            of: find.text('Nuevo'),
            matching: find.byWidgetPredicate((w) => w is TextButton),
          ),
          'más': find.widgetWithIcon(IconButton, Icons.more_vert),
        }.map((name, finder) => MapEntry(name, tester.getRect(finder)));
        final screen = Offset.zero & Size(width, 900);
        for (final a in pieces.entries) {
          expect(screen.contains(a.value.topLeft), isTrue, reason: a.key);
          expect(a.value.right, lessThanOrEqualTo(width), reason: a.key);
          for (final b in pieces.entries) {
            if (a.key == b.key) continue;
            expect(a.value.deflate(.5).overlaps(b.value), isFalse,
                reason: '${a.key} encima de ${b.key}');
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  // Se leía «S51 · 3 por resolv…»: el dato que no cabe se suelta entero.
  testWidgets('la línea bajo el título no corta un dato por la mitad',
      (tester) async {
    const parts = ['S51', '3 por resolver', r'$100.000'];
    final line = parts.join(' · ');
    for (final width in const [360.0, 384.0, 412.0, 700.0]) {
      await _pump(
        tester,
        width: width,
        header: MainLayoutCompactHeader(title: 'Nóminas', contextLine: line),
      );
      final text = _contextLine(line);
      final shown = tester.widget<Text>(text).data!.split(' · ');
      expect(shown, parts.take(shown.length), reason: '$width');
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$width');
    }
    // La última es ancha: están todos.
    expect(find.text(line), findsOneWidget);
  });

  testWidgets('en un teléfono el buscador toma el ancho de la pantalla',
      (tester) async {
    final controller = TextEditingController(text: 'horquilla');
    addTearDown(controller.dispose);
    await _pump(
      tester,
      width: 412,
      header: MainLayoutCompactHeader(
        title: 'Clientes',
        contextLine: '1.204',
        search: MainLayoutCompactSearch(
          controller: controller,
          onChanged: (_) {},
          onClear: () {},
        ),
        actions: [
          IconButton(onPressed: () {}, icon: const Icon(Icons.close_rounded)),
        ],
      ),
    );

    expect(tester.getSize(find.byType(TextField)).width, greaterThan(320));
    expect(find.text('Clientes'), findsOneWidget);
    expect(find.text('1.204'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desde la tableta lo de la página sigue en la barra',
      (tester) async {
    await _pump(
      tester,
      width: 720,
      header: MainLayoutCompactHeader(
        title: 'Marcas',
        actions: [
          IconButton(onPressed: () {}, icon: const Icon(Icons.close_rounded)),
        ],
      ),
    );

    expect(find.byKey(const ValueKey('main-layout-compact-page-row')),
        findsNothing);
    expect(
      tester.getCenter(find.byIcon(Icons.close_rounded)).dy,
      tester.getCenter(find.byIcon(Icons.menu)).dy,
    );
  });

  testWidgets('sin nada propio, el teléfono no gasta otra línea',
      (tester) async {
    await _pump(
      tester,
      width: 412,
      header: const MainLayoutCompactHeader(title: 'Caja', contextLine: 'Hoy'),
    );

    expect(find.byKey(const ValueKey('main-layout-compact-page-row')),
        findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
  });

  testWidgets('un título largo baja entero en vez de cortarse', (tester) async {
    await _pump(
      tester,
      width: 412,
      header: const MainLayoutCompactHeader(title: 'Conciliación bancaria'),
    );

    expect(find.byKey(const ValueKey('main-layout-compact-page-row')),
        findsOneWidget);
    final title = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Conciliación bancaria'),
        matching: find.byType(RichText),
      ),
    );
    expect(title.didExceedMaxLines, isFalse);
  });

  // Eran cincuenta páginas con «Viñabike ERP» en una línea propia.
  testWidgets('la página que trae su título en el cuerpo no gasta otra línea',
      (tester) async {
    await _pump(tester, width: 384);
    expect(find.text('Viñabike ERP'), findsNothing);
    expect(find.byKey(const ValueKey('main-layout-compact-page-row')),
        findsNothing);
    expect(
        find.byKey(const ValueKey('main-layout-mobile-menu')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('una palabra larga se achica antes que partirse', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    for (final width in const [360.0, 384.0]) {
      await _pump(
        tester,
        width: width,
        header: MainLayoutCompactHeader(
          title: 'Cotizaciones',
          contextLine: '12',
          search: MainLayoutCompactSearch(
              controller: controller, onChanged: (_) {}),
        ),
      );
      final title = tester.renderObject<RenderParagraph>(find.descendant(
          of: find.textContaining('Cotizaciones'),
          matching: find.byType(RichText)));
      // En el más angosto no entra ni así: se corta, pero no baja de línea.
      expect(title.didExceedMaxLines, width < 384, reason: '$width');
      expect(title.size.height, lessThan(22), reason: '$width');
      expect(find.text('12'), findsOneWidget, reason: '$width');
    }
  });

  testWidgets('un título que casi cabe se achica y no pierde su dato',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await _pump(
      tester,
      width: 384,
      header: MainLayoutCompactHeader(
        title: 'Productos',
        contextLine: '1.734 · \$4.577.154 en bodega',
        search:
            MainLayoutCompactSearch(controller: controller, onChanged: (_) {}),
      ),
    );
    expect(find.text('Productos'), findsOneWidget);
    expect(find.text('1.734'), findsOneWidget);
    // El buscador se toca entero, y no pisa el título.
    final field = tester.getRect(find.byType(TextField));
    expect(field.height, 48);
    expect(field.top, greaterThan(tester.getRect(find.text('1.734')).bottom));
  });

  testWidgets('con buscador, un título largo usa dos líneas', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    Future<RenderParagraph> titled(String title, String context,
        {double width = 412}) async {
      await _pump(
        tester,
        width: width,
        header: MainLayoutCompactHeader(
          title: title,
          contextLine: context,
          search: MainLayoutCompactSearch(
            controller: controller,
            onChanged: (_) {},
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.textContaining(title),
          matching: find.byType(RichText),
        ),
      );
    }

    // El nombre de la pantalla va entero, y su dato al final si queda lugar.
    final both = await titled('Lo que no puede faltar', '168 cosas');
    expect(both.didExceedMaxLines, isFalse);
    expect(both.text.toPlainText(), 'Lo que no puede faltar · 168 cosas');

    // Sin lugar, cede el dato.
    final alone = await titled('Lo que no puede faltar',
        '168 cosas del taller, 12 agotadas y 4 pedidas');
    expect(alone.didExceedMaxLines, isFalse);
    expect(alone.text.toPlainText(), 'Lo que no puede faltar');

    // En un teléfono más angosto se achica: decía «Lo que no puede fal…».
    final narrow =
        await titled('Lo que no puede faltar', '168 cosas', width: 384);
    expect(narrow.didExceedMaxLines, isFalse);
    expect(narrow.text.toPlainText(), startsWith('Lo que no puede faltar'));
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  MainLayoutCompactHeader? header,
  double scale = 1,
}) async {
  final navigation = NavigationService();
  final workspaces = WorkspaceManager(sessionIdentity: 'compact-$width-$scale');
  final appearance = AppearanceService();
  final chat = ChatProvider();
  addTearDown(navigation.dispose);
  addTearDown(workspaces.dispose);
  addTearDown(appearance.dispose);
  addTearDown(chat.dispose);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<NavigationService>.value(value: navigation),
        ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
        ChangeNotifierProvider<AppearanceService>.value(value: appearance),
        ChangeNotifierProvider<ChatProvider>.value(value: chat),
      ],
      child: MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: Brightness.light,
        ),
        home: MainLayout(
          title: header?.title,
          compactHeader: header,
          body: const SizedBox.expand(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Se busca por lo que se lee en voz alta: lo dibujado puede ser menos.
Finder _contextLine(String line) =>
    find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == line);
