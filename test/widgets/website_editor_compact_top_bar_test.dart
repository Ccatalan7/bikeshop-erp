import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/website/models/website_editor_capability.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_chrome_geometry.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_command_scope.dart';
import 'package:vinabike_erp/public_store/providers/cart_provider.dart';
import 'package:vinabike_erp/public_store/providers/public_store_tenant_provider.dart';
import 'package:vinabike_erp/public_store/services/customer_account_service.dart';
import 'package:vinabike_erp/public_store/services/public_inventory_service.dart';
import 'package:vinabike_erp/public_store/services/public_store_scroll_state.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_erp/public_store/widgets/public_store_layout.dart';
import 'package:vinabike_erp/shared/services/tenant_detection_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/window_chrome_layout_region_scope.dart';
import 'package:vinabike_erp/shared/widgets/workspace_shell_scope.dart';

/// The editor command bar, in both compositions: three zones over the three
/// columns of a window (where one is, the device, what is done with the
/// page), and a short row on a phone or a tablet, whose «⋯» opens a sheet
/// with the rest.
class _GrantingWebsiteService extends WebsiteService {
  static const _lease = WebsiteEditorCapabilitySnapshot(
    identity: 'test-user',
    activeTenantId: 'test-tenant',
    storefrontTenantId: 'test-tenant',
    hasAuthority: true,
  );

  /// Every tenant-explicit settings statement this service received, in order.
  /// The publication regression reads it to prove there is exactly ONE guarded
  /// statement owned by the layout.
  final List<({String tenantId, Map<String, String> settings})>
      settingStatements = <({String tenantId, Map<String, String> settings})>[];

  @override
  WebsiteEditorCapabilitySnapshot? editorCapabilitySync(
    String? storefrontTenantId,
  ) =>
      _lease;

  @override
  Future<WebsiteEditorCapabilitySnapshot> resolveEditorCapability(
    String? storefrontTenantId,
  ) async =>
      _lease;

  @override
  Future<void> saveSettingsForTenant(
    String tenantId,
    Map<String, String> settings, {
    WebsiteEditorWriteGuard? writeGuard,
  }) async {
    writeGuard?.call();
    settingStatements.add((
      tenantId: tenantId,
      settings: Map<String, String>.unmodifiable(settings),
    ));
    writeGuard?.call();
  }
}

/// Registers the typefaces the editor's bars actually render with: the
/// desktop one wears the ERP's visual language (Manrope), the compact one
/// the storefront theme it is built inside (Barlow). Without them the
/// harness measures the test placeholder font, whose glyphs are far wider,
/// so a bar that fits in the product overflows here and a width assertion
/// becomes meaningless in both directions.
///
/// `FontLoader` is not weight-aware, so each family is registered from the
/// weights the bars use; the measured advance widths are the family's.
Future<void> _loadEditorBarFonts() async {
  for (final (family, weights) in const <(String, List<String>)>[
    ('Barlow', ['Regular', 'Medium', 'SemiBold']),
    ('Manrope', ['Regular', 'Medium', 'SemiBold', 'Bold']),
  ]) {
    final loader = FontLoader(family);
    for (final weight in weights) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadEditorBarFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
    );
  });

  late int saveCalls;
  late int discardCalls;

  /// The service the mounted layout uses, so a test can inspect the persisted
  /// writes it actually received.
  late _GrantingWebsiteService website;

  setUp(() {
    saveCalls = 0;
    discardCalls = 0;
  });

  Future<WebsiteEditModeProvider> pumpEditor(
    WidgetTester tester, {
    required double width,
    double height = 844,
    bool isSaving = false,
    bool dirty = true,
    Brightness brightness = Brightness.light,
    double topInset = 0,
    double leftInset = 0,
    double rightInset = 0,
    EdgeInsets adaptedMargins = EdgeInsets.zero,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, height);
    tester.view.viewPadding = FakeViewPadding(
      top: topInset,
      left: leftInset,
      right: rightInset,
    );
    tester.view.padding = FakeViewPadding(
      top: topInset,
      left: leftInset,
      right: rightInset,
    );
    addTearDown(tester.view.reset);

    PublicStoreRuntimeConfig.isErpMounted = true;
    addTearDown(() => PublicStoreRuntimeConfig.isErpMounted = false);

    final editMode = WebsiteEditModeProvider()
      ..enterEditMode(
        const [
          {
            'id': 'block-1',
            'block_type': 'hero',
            'block_data': <String, dynamic>{'title': 'Portada'},
            'is_visible': true,
            'sort_order': 0,
          },
        ],
        const <String, dynamic>{},
      );
    if (dirty) {
      editMode.updateBlockData('block-1', 'title', 'Portada editada');
    }

    website = _GrantingWebsiteService();
    final tenant = PublicStoreTenantProvider(TenantDetectionService());
    final cart = CartProvider();
    final inventory = PublicInventoryService();
    final scrollState = PublicStoreScrollState();
    final account = CustomerAccountService();

    final router = GoRouter(
      initialLocation: '/tienda',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) {
            return MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: editMode),
                ChangeNotifierProvider<WebsiteService>.value(value: website),
                ChangeNotifierProvider.value(value: tenant),
                ChangeNotifierProvider.value(value: cart),
                ChangeNotifierProvider.value(value: inventory),
                Provider.value(value: scrollState),
                ChangeNotifierProvider.value(value: account),
              ],
              // The two scopes the shell publishes in production, supplied
              // directly: this test is about the bar's composition and its
              // single save owner, not about the shell's tenant plumbing.
              child: WindowChromeLayoutRegionScope(
                margins: adaptedMargins,
                child: WebsiteEditorCommandScope(
                  isSaving: isSaving,
                  onSave: () async => saveCalls++,
                  onDiscard: () => discardCalls++,
                  onRestoreComplete: () async {},
                  child: WebsiteEditorChromeScope(
                    editorWidth: width,
                    canvasWidth:
                        WebsiteEditorChromeGeometry.canvasWidthFor(width),
                    topBandHeight:
                        WebsiteEditorChromeGeometry.topBandHeightFor(topInset),
                    child: PublicStoreLayout(child: navigationShell),
                  ),
                ),
              ),
            );
          },
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/tienda',
                  builder: (context, state) => const SizedBox.shrink(),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        // The REAL ERP theme, not a bare `ThemeData`. The bar's shared
        // segmented controls mount only when the host publishes
        // `VinabikeThemeRoles`; with a plain theme they resolved to
        // `SizedBox.shrink()`, so the dense-bar canary was measuring a bar
        // that had neither the viewport nor the write-scope control in it.
        theme: AppTheme.resolve(
          preset: AppearancePresets.pacific,
          brightness: brightness,
        ),
      ),
    );
    await tester.pump();
    // The layout kicks off a deferred ERP library load; drain that timer so
    // teardown does not fail on a timer the test never asked for. Bounded
    // pumps, not `pumpAndSettle`: the saving state renders a progress
    // indicator that never settles by design.
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(milliseconds: 50));
    return editMode;
  }

  group('390 · la barra compacta no comprime la densa', () {
    testWidgets(
        'mantiene cerrar, identidad, viewport, deshacer, Guardar y '
        'un desborde', (tester) async {
      await pumpEditor(tester, width: 390);

      expect(
          find.byKey(const ValueKey('editor-compact-close')), findsOneWidget);
      expect(find.byKey(const ValueKey('editor-compact-undo')), findsOneWidget);
      expect(find.byKey(const ValueKey('editor-compact-save')), findsOneWidget);
      expect(find.byKey(const ValueKey('editor-compact-more')), findsOneWidget);
      // Identidad visible, UNA línea. t10 10e y t11 11a ponen una sola
      // etiqueta ahí; la segunda línea acento que había antes agregaba un
      // tercer peso compitiendo justo donde menos ancho hay, y a 390 se comía
      // el espacio de la identidad real.
      final identity = find.descendant(
        of: find.byKey(const ValueKey('editor-compact-bar-identity')),
        matching: find.byType(Text),
      );
      expect(identity, findsOneWidget);
      expect(tester.widget<Text>(identity).maxLines, 1);
      expect(find.textContaining('· 390'), findsNothing);

      // Pero el viewport NO se pierde: sigue anunciado por el owner real de
      // la identidad, que es lo que lee un lector de pantalla.
      final semantics = tester.getSemantics(
        find.byKey(const ValueKey('editor-compact-bar-identity')),
      );
      expect(semantics.label, contains('escritorio'));
      expect(semantics.label, contains('Editando'));
      // Y la barra densa NO está comprimida dentro.
      expect(find.text('Catálogo'), findsNothing);
      expect(find.text('Publicado'), findsNothing);
      expect(find.text('Ajustes del sitio'), findsNothing);
    });

    testWidgets('sin desbordes de Row a 390 en claro y en oscuro',
        (tester) async {
      for (final brightness in Brightness.values) {
        await pumpEditor(tester, width: 390, brightness: brightness);
        expect(
          tester.takeException(),
          isNull,
          reason: 'la barra desborda en $brightness',
        );
      }
    });

    testWidgets('los controles de la barra cumplen 48', (tester) async {
      await pumpEditor(tester, width: 390);

      for (final key in const <ValueKey<String>>[
        ValueKey('editor-compact-close'),
        ValueKey('editor-compact-undo'),
        ValueKey('editor-compact-more'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48), reason: '$key');
        expect(size.height, greaterThanOrEqualTo(48), reason: '$key');
      }

      // `Guardar` se pinta a 36 dentro de la barra de 48 (t10 10e) y expande
      // su área de toque a 48 con `padded` — el patrón `A-02`.
      final save = tester.widget<FilledButton>(
        find.byKey(const ValueKey('editor-compact-save')),
      );
      expect(
        save.style?.tapTargetSize,
        MaterialTapTargetSize.padded,
      );
    });

    testWidgets('la barra mide exactamente la altura publicada',
        (tester) async {
      await pumpEditor(tester, width: 390);
      final systemCanvas = find.ancestor(
        of: find.byKey(const ValueKey('editor-compact-close')),
        matching: find.byType(WorkspaceSystemUiCanvas),
      );

      expect(systemCanvas, findsOneWidget);
      final bar = tester.getSize(systemCanvas);
      expect(bar.height, WebsiteEditorChromeGeometry.topBarHeight);

      // The painted status-bar surface and its icon brightness are one owner.
      // A feature-local Container could keep the height green while silently
      // inheriting stale system icons, which is the physical iPad regression
      // this contract protects.
      expect(
        find.descendant(
          of: systemCanvas,
          matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        ),
        findsOneWidget,
      );
    });

    testWidgets('el inset físico ocupa una banda propia exactamente una vez',
        (tester) async {
      const inset = WebsiteEditorChromeGeometry.publishedPhoneSafeAreaTop;
      final totalBand = WebsiteEditorChromeGeometry.topBandHeightFor(inset);
      await pumpEditor(tester, width: 390, topInset: inset);

      final systemCanvas = find.ancestor(
        of: find.byKey(const ValueKey('editor-compact-close')),
        matching: find.byType(WorkspaceSystemUiCanvas),
      );
      expect(tester.getRect(systemCanvas), Rect.fromLTWH(0, 0, 390, totalBand));
      expect(
        tester.getRect(find.byKey(const ValueKey('editor-compact-close'))).top,
        inset,
      );
      expect(
        tester
            .getRect(
              find.byKey(const ValueKey('storefront_content_viewport')),
            )
            .top,
        totalBand,
      );
    });

    testWidgets('la fila evita los insets laterales sin estrechar el canvas',
        (tester) async {
      const leftInset = 80.0;
      const rightInset = 24.0;
      await pumpEditor(
        tester,
        width: 390,
        leftInset: leftInset,
        rightInset: rightInset,
      );

      expect(
        tester.getRect(find.byKey(const ValueKey('editor-compact-close'))).left,
        greaterThanOrEqualTo(leftInset),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('editor-compact-more'))).right,
        lessThanOrEqualTo(390 - rightInset),
      );
      expect(
        tester.getRect(
          find.byKey(const ValueKey('storefront_content_viewport')),
        ),
        const Rect.fromLTWH(
          0,
          WebsiteEditorChromeGeometry.topBarHeight,
          390,
          844 - WebsiteEditorChromeGeometry.topBarHeight,
        ),
      );
    });

    testWidgets(
        'la fila consume la región adaptativa aunque SafeArea diga cero',
        (tester) async {
      const adapted = EdgeInsets.only(left: 80, right: 24);
      await pumpEditor(
        tester,
        width: 390,
        adaptedMargins: adapted,
      );

      expect(
        tester.getRect(find.byKey(const ValueKey('editor-compact-close'))).left,
        greaterThanOrEqualTo(adapted.left),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('editor-compact-more'))).right,
        lessThanOrEqualTo(390 - adapted.right),
      );
      expect(
        tester
            .getRect(find.byKey(const ValueKey('storefront_content_viewport'))),
        const Rect.fromLTWH(
          0,
          WebsiteEditorChromeGeometry.topBarHeight,
          390,
          844 - WebsiteEditorChromeGeometry.topBarHeight,
        ),
      );
    });
  });

  group('Guardar tiene un solo owner', () {
    testWidgets('llama al comando del scope, nunca a un coordinador propio',
        (tester) async {
      await pumpEditor(tester, width: 390);

      await tester.tap(find.byKey(const ValueKey('editor-compact-save')));
      await tester.pump();

      expect(saveCalls, 1);
    });

    testWidgets('sin cambios queda inerte', (tester) async {
      await pumpEditor(tester, width: 390, dirty: false);

      final save = tester.widget<FilledButton>(
        find.byKey(const ValueKey('editor-compact-save')),
      );
      expect(save.onPressed, isNull);
    });

    testWidgets('mientras guarda no admite un segundo envío y lo muestra',
        (tester) async {
      await pumpEditor(tester, width: 390, isSaving: true);

      final save = tester.widget<FilledButton>(
        find.byKey(const ValueKey('editor-compact-save')),
      );
      expect(save.onPressed, isNull);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('editor-compact-save')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(saveCalls, 0);
    });
  });

  group('el desborde conserva TODAS las capacidades', () {
    testWidgets(
        'la hoja de acciones agrupa navegación, página, tienda y '
        'descartar', (tester) async {
      await pumpEditor(tester, width: 390);

      await tester.tap(find.byKey(const ValueKey('editor-compact-more')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('editor-compact-actions-sheet')),
        findsOneWidget,
      );
      for (final label in const [
        'Escritorio',
        'Tablet',
        'Móvil',
        'Cambiar de página',
        'Nueva página',
        'Capturar página',
        'Páginas',
        'Catálogo',
        'Marca, tema y contacto',
        'Menús',
        'Destinos y enlaces',
        'Lista de páginas',
        'SEO',
        'Integraciones',
        'Dominio y URL',
        'Métodos de pago',
        'Pedidos online',
        'Analytics',
        'Centro del Sitio Web',
        'Abrir tienda pública',
        'Copiar URL',
        'Publicado',
        'Descartar cambios',
      ]) {
        expect(
          find.text(label),
          findsWidgets,
          reason: 'la capacidad "$label" desapareció al compactar la barra',
        );
      }
    });

    testWidgets('cambiar el viewport desde la hoja no escribe datos',
        (tester) async {
      final provider = await pumpEditor(tester, width: 390);
      final blocksBefore = provider.blocks;
      final canUndoBefore = provider.canUndo;

      await tester.tap(find.byKey(const ValueKey('editor-compact-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tablet'));
      await tester.pumpAndSettle();

      expect(provider.devicePreviewMode, DevicePreviewMode.tablet);
      expect(provider.blocks, blocksBefore);
      expect(provider.canUndo, canUndoBefore);
    });

    testWidgets('Descartar usa el comando del scope', (tester) async {
      await pumpEditor(tester, width: 390);

      await tester.tap(find.byKey(const ValueKey('editor-compact-more')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Descartar cambios'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar cambios'));
      await tester.pumpAndSettle();

      expect(discardCalls, 1);
    });

    Future<void> tapPublishSwitch(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('editor-compact-more')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('editor-compact-publish-switch')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('editor-compact-publish-switch')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
        'cerrar la tienda pregunta primero y delega UNA vez en el owner del '
        'layout', (tester) async {
      await pumpEditor(tester, width: 390);
      expect(website.settingStatements, isEmpty);

      await tapPublishSwitch(tester);
      // Les quita la tienda a todos los clientes: un toque no basta.
      expect(find.text('¿Cerrar la tienda?'), findsOneWidget);
      expect(website.settingStatements, isEmpty);

      await tester.tap(
        find.byKey(const ValueKey('editor-close-store-confirm')),
      );
      await tester.pumpAndSettle();

      // Un solo write, con la clave y el valor que decide el owner. Si la fila
      // compacta volviera a persistir por su cuenta, aquí habría dos.
      expect(website.settingStatements, hasLength(1));
      expect(website.settingStatements.single.tenantId, 'test-tenant');
      expect(
        website.settingStatements.single.settings,
        const <String, String>{'site_published': 'false'},
      );
      expect(find.text('Sitio despublicado'), findsOneWidget);
    });

    testWidgets('cancelar deja la tienda abierta', (tester) async {
      await pumpEditor(tester, width: 390);
      await tapPublishSwitch(tester);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(website.settingStatements, isEmpty);
      expect(find.text('¿Cerrar la tienda?'), findsNothing);
    });

    testWidgets('la fila compacta de publicación no conoce el servicio',
        (tester) async {
      // El estado y el callback entran; la persistencia no vive aquí. Es lo
      // que impide que vuelva a existir un segundo writer de `site_published`.
      await pumpEditor(tester, width: 390);
      await tester.tap(find.byKey(const ValueKey('editor-compact-more')));
      await tester.pumpAndSettle();

      final switchWidget = tester.widget<Switch>(
        find.byKey(const ValueKey('editor-compact-publish-switch')),
      );
      expect(switchWidget.value, isTrue);
      expect(switchWidget.onChanged, isNotNull);
    });

    testWidgets('en Escritorio el alcance queda inerte y dice por qué',
        (tester) async {
      await pumpEditor(tester, width: 390);

      await tester.tap(find.byKey(const ValueKey('editor-compact-more')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Escritorio es la base'),
        findsWidgets,
      );
    });
  });

  group('escritorio · tres zonas sobre las tres columnas', () {
    Rect rectOf(WidgetTester tester, String key) =>
        tester.getRect(find.byKey(ValueKey(key)));

    testWidgets('consume la región de la ventana sin mover el lienzo',
        (tester) async {
      const adapted = EdgeInsets.only(left: 80, right: 40);
      await pumpEditor(
        tester,
        width: 1440,
        height: 900,
        adaptedMargins: adapted,
      );

      expect(
        rectOf(tester, 'editor-dense-close').left,
        greaterThanOrEqualTo(adapted.left),
      );
      expect(
        rectOf(tester, 'editor-dense-more').right,
        lessThanOrEqualTo(1440 - adapted.right),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('editor-dense-bar'))).width,
        1440,
      );
    });

    testWidgets('el aparato va sobre el medio de la página, y nada se separa '
        'de su borde', (tester) async {
      await pumpEditor(tester, width: 1440, height: 900);

      final device = rectOf(tester, 'editor-viewport-selector');
      final page = WebsiteEditorChromeGeometry.canvasWidthFor(1440);
      expect(device.center.dx, closeTo(page / 2, 1));
      // Dueño, 2026-12-10: «está centrada en un lugar súper random».
      expect(rectOf(tester, 'editor-dense-close').left, lessThan(24));
      expect(
        rectOf(tester, 'editor-dense-more').right,
        greaterThan(1440 - 24),
      );
    });

    for (final width in const <double>[1050, 1240, 1375, 1440, 1920]) {
      for (final brightness in Brightness.values) {
        testWidgets(
          'a ${width.toStringAsFixed(0)} en ${brightness.name} cabe, en los '
          'tres aparatos',
          (tester) async {
            final errors = <String>[];
            final previous = FlutterError.onError;
            FlutterError.onError =
                (details) => errors.add(details.exceptionAsString());
            addTearDown(() => FlutterError.onError = previous);
            final provider = await pumpEditor(
              tester,
              width: width,
              height: 900,
              brightness: brightness,
            );
            // Lo de la izquierda, el aparato y lo de la derecha no se pisan.
            final between = <(Rect, Rect, Rect)>[];
            for (final device in DevicePreviewMode.values) {
              provider.setDevicePreviewMode(device);
              await tester.pumpAndSettle();
              between.add((
                rectOf(tester, 'editor-dense-page-picker'),
                rectOf(tester, 'editor-viewport-selector'),
                rectOf(tester, 'editor-dense-undo'),
              ));
            }
            // Antes de cualquier expectativa: una que falle con el manejador
            // de la prueba cambiado la deja colgada.
            FlutterError.onError = previous;

            expect(errors, isEmpty, reason: errors.join(' · '));
            for (final (place, device, undo) in between) {
              expect(place.right, lessThanOrEqualTo(device.left));
              expect(device.right, lessThanOrEqualTo(undo.left));
            }
            expect(tester.takeException(), isNull);
            expect(
              tester.getSize(find.byKey(const ValueKey('editor-dense-bar'))),
              Size(width, WebsiteEditorChromeGeometry.topBarHeight),
              reason: 'la barra conserva su altura publicada',
            );
            for (final key in const <String>[
              'editor-dense-close',
              'editor-dense-nav-menu',
              'editor-dense-page-picker',
              'editor-dense-undo',
              'editor-dense-redo',
              'editor-dense-preview',
              'editor-dense-save',
              'editor-dense-more',
            ]) {
              expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
            }
            // Con palabras donde caben; donde no, el ojo.
            expect(
              find.text('Ver como cliente'),
              width >= WebsiteEditorChromeGeometry.denseBarWordsMinWidth
                  ? findsOneWidget
                  : findsNothing,
            );
          },
        );
      }
    }

    testWidgets('«Sitio web» lleva a los tres lugares del editor',
        (tester) async {
      final provider = await pumpEditor(tester, width: 1440, height: 900);

      await tester.tap(find.byKey(const ValueKey('editor-dense-nav-menu')));
      await tester.pumpAndSettle();
      for (final place in const ['Páginas', 'Catálogo', 'Ajustes del sitio']) {
        expect(find.text(place), findsOneWidget);
      }
      await tester.tapAt(const Offset(700, 400));
      await tester.pumpAndSettle();

      // En otro lugar el aparato y la historia no se ofrecen; lo empezado
      // en una página sigue guardándose desde ahí.
      provider.openWorkspace(WebsiteWorkspaceMode.catalog);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('editor-dense-bar')),
          matching: find.text('Catálogo'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('editor-viewport-selector')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('editor-dense-undo')), findsNothing);
      expect(find.byKey(const ValueKey('editor-dense-save')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('«⋯» es un menú con lo que la barra no muestra',
        (tester) async {
      await pumpEditor(tester, width: 1440, height: 900);
      // Guardar no es un clic que se escape al buscar otra cosa.
      await tester.tap(find.byKey(const ValueKey('editor-dense-more')));
      await tester.pumpAndSettle();

      for (final item in const [
        'Versiones guardadas',
        'Descartar cambios',
        'Ver la tienda publicada',
        'Copiar la dirección',
        'Foto de la página',
        'Vista HTML',
        'Cerrar la tienda',
      ]) {
        expect(find.text(item), findsOneWidget, reason: item);
      }
      expect(
        find.byKey(const ValueKey('editor-compact-actions-sheet')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('editor-more-discard')));
      await tester.pumpAndSettle();
      expect(discardCalls, 1);
      expect(saveCalls, 0);
    });

    testWidgets('sin cambios no hay nada que descartar ni guardar',
        (tester) async {
      await pumpEditor(tester, width: 1440, height: 900, dirty: false);

      expect(find.text('Guardado'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('editor-dense-save')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('editor-dense-more')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MenuItemButton>(
              find.byKey(const ValueKey('editor-more-discard')),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('cerrar la tienda desde «⋯» también pregunta', (tester) async {
      await pumpEditor(tester, width: 1440, height: 900);
      await tester.tap(find.byKey(const ValueKey('editor-dense-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor-more-published')));
      await tester.pumpAndSettle();

      expect(find.text('¿Cerrar la tienda?'), findsOneWidget);
      expect(website.settingStatements, isEmpty);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(website.settingStatements, isEmpty);
    });

    testWidgets('«Guardar» es el estado: guarda una vez y lo dice',
        (tester) async {
      await pumpEditor(tester, width: 1440, height: 900);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('editor-dense-save')),
          matching: find.text('Guardar'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('editor-dense-save')));
      await tester.pump();
      expect(saveCalls, 1);
    });

    testWidgets('«Ver como cliente» deja sólo la vuelta, el aparato y el '
        'navegador', (tester) async {
      final provider = await pumpEditor(tester, width: 1440, height: 900);
      provider.setMode(WebsiteEditorMode.preview);
      await tester.pumpAndSettle();

      expect(find.text('Volver a editar'), findsOneWidget);
      expect(find.byKey(const ValueKey('editor-dense-browser')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('editor-viewport-selector')),
        findsOneWidget,
      );
      for (final key in const <String>[
        'editor-dense-save',
        'editor-dense-undo',
        'editor-dense-more',
        'editor-dense-page-picker',
      ]) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }
    });

    testWidgets('a quién llega el cambio se elige en Tablet y en Móvil, '
        'no en Escritorio', (tester) async {
      final provider = await pumpEditor(tester, width: 1375, height: 900);
      final selector = find.byKey(
        const ValueKey('editor-write-scope-selector'),
      );
      // La base es de todos: no hay nada que elegir.
      expect(selector, findsNothing);

      for (final (mode, only) in const [
        (DevicePreviewMode.tablet, 'Sólo tablet'),
        (DevicePreviewMode.mobile, 'Sólo móvil'),
      ]) {
        provider.setDevicePreviewMode(mode);
        await tester.pumpAndSettle();

        expect(selector, findsOneWidget);
        await tester.tap(find.text(only));
        await tester.pumpAndSettle();
        expect(provider.writeScope, WebsiteWriteScope.viewport);
        await tester.tap(find.text('Todos los tamaños'));
        await tester.pumpAndSettle();
        expect(provider.writeScope, WebsiteWriteScope.shared);
        await tester.tap(find.text(only));
        await tester.pumpAndSettle();
      }

      // Y volver a Escritorio devuelve el alcance a Común, sin dejar un
      // override activo que nadie podría cambiar desde ahí.
      provider.setDevicePreviewMode(DevicePreviewMode.desktop);
      await tester.pumpAndSettle();
      expect(provider.writeScope, WebsiteWriteScope.shared);
      expect(selector, findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('834 · tablet usa la composición contextual', () {
    testWidgets('bajo 1050 la barra es la compacta, no un panel comprimido',
        (tester) async {
      await pumpEditor(tester, width: 834, height: 640);

      expect(find.byKey(const ValueKey('editor-compact-more')), findsOneWidget);
      expect(find.text('Catálogo'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
