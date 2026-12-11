import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/modules/website/models/website_canvas_responsive_document.dart';
import 'package:vinabike_erp/modules/website/models/website_canvas_manipulation.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/widgets/responsive_field_shell.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_edit_section.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_chrome_geometry.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_panel.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// «Precio del catálogo» in the panel of a text or a button layer: the
/// control an operator uses so a slide's price follows the catalog
/// (`WebsiteCatalogPrice`). It goes through `WebsiteBlockEditSurface`, the
/// surface the product mounts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic> canvasBlock({
    String words = 'Desde {precio}.',
    List<String> priceProductIds = const [],
  }) =>
      <String, dynamic>{
        'id': 'canvas-block',
        'block_type': 'canvas',
        'order_index': 0,
        'is_visible': true,
        'block_data': <String, dynamic>{
          'canvasResponsiveVersion': 2,
          'blockHeight': 480.0,
          'designWidth': 1200.0,
          'heightMode': 'fixed',
          'elements': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'price',
              'type': 'text',
              'x': 100.0,
              'y': 40.0,
              'w': 240.0,
              'h': 72.0,
              'text': words,
              if (priceProductIds.isNotEmpty)
                'priceProductIds': priceProductIds,
            },
            <String, dynamic>{
              'id': 'buy',
              'type': 'button',
              'x': 100.0,
              'y': 140.0,
              'w': 240.0,
              'h': 48.0,
              'label': 'Ver packs',
              'link': '/servicios',
            },
            <String, dynamic>{
              'id': 'rule',
              'type': 'shape',
              'x': 100.0,
              'y': 220.0,
              'w': 120.0,
              'h': 4.0,
            },
          ],
        },
      };

  WebsiteEditModeProvider providerFor(
    Map<String, dynamic> block, {
    DevicePreviewMode viewport = DevicePreviewMode.desktop,
  }) {
    final provider = WebsiteEditModeProvider()
      ..enterEditMode(
        <Map<String, dynamic>>[block],
        const <String, dynamic>{},
        pageId: 'canvas-page',
        pageSlug: 'canvas-page',
      )
      ..selectBlock('canvas-block')
      ..setDevicePreviewMode(viewport);
    final (rendered, width) = switch (viewport) {
      DevicePreviewMode.mobile => (WebsiteViewport.mobile, 390.0),
      DevicePreviewMode.tablet => (WebsiteViewport.tablet, 834.0),
      DevicePreviewMode.desktop => (WebsiteViewport.desktop, 1440.0),
    };
    provider
      ..reportRenderedBlockViewport('canvas-block', rendered)
      ..reportRenderedCanvasSize(
        const WebsiteCanvasDocumentTarget(blockId: 'canvas-block'),
        Size(width, 480),
        expectedMeasurementGeneration:
            provider.renderedCanvasMeasurementGeneration,
      );
    return provider;
  }

  Map<String, dynamic> layerOf(WebsiteEditModeProvider provider, String id) {
    final elements =
        provider.canvasDocument('canvas-block')!['elements'] as List;
    return Map<String, dynamic>.from(
      elements.firstWhere((layer) => (layer as Map)['id'] == id) as Map,
    );
  }

  Widget host(
    WebsiteEditModeProvider provider,
    WebsiteBlockEditSection section,
  ) {
    return MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: ChangeNotifierProvider<WebsiteEditModeProvider>.value(
        value: provider,
        child: WebsiteEditorChromeScope(
          editorWidth: 380,
          canvasWidth: WebsiteEditorChromeGeometry.canvasWidthFor(380),
          child: Consumer<WebsiteEditModeProvider>(
            builder: (context, watched, _) => Scaffold(
              body: WebsiteBlockEditSurface(
                editProvider: watched,
                section: section,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder shellFor(String key) => find.byWidgetPredicate(
        (widget) =>
            widget is ResponsiveFieldShell && widget.state.schema.key == key,
      );

  Future<void> settle(WidgetTester tester) async {
    for (var attempt = 0; attempt < 6; attempt++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  void useViewport(WidgetTester tester, double width) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.reset);
  }

  testWidgets(
      'a text and a button offer «Precio del catálogo» with their content; '
      'a shape does not', (tester) async {
    useViewport(tester, 1440);
    final provider = providerFor(canvasBlock());
    addTearDown(provider.dispose);

    for (final (layer, offered) in const [
      ('price', true),
      ('buy', true),
      ('rule', false),
    ]) {
      provider.selectCanvasElement('canvas-block', layer);
      await tester.pumpWidget(host(provider, WebsiteBlockEditSection.content));
      await settle(tester);
      final section = find.text('Precio del catálogo');
      expect(
        section,
        offered ? findsOneWidget : findsNothing,
        reason: layer,
      );
      if (!offered) continue;
      // Folded while nothing asks for a price: «buy» says none.
      if (shellFor('priceProductIds').evaluate().isEmpty) {
        await tester.ensureVisible(section);
        await tester.tap(section);
        await settle(tester);
      }
      expect(shellFor('priceProductIds'), findsOneWidget, reason: layer);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              (widget.message ?? '').contains('donde el texto dice {precio}'),
        ),
        findsOneWidget,
        reason: layer,
      );
    }

    // It is content, not appearance: the style tab does not repeat it.
    provider.selectCanvasElement('canvas-block', 'price');
    await tester.pumpWidget(host(provider, WebsiteBlockEditSection.style));
    await settle(tester);
    expect(shellFor('priceProductIds'), findsNothing);
  });

  testWidgets(
      'words that ask for a price with no product chosen say the site does '
      'not show them', (tester) async {
    useViewport(tester, 1440);
    final provider = providerFor(canvasBlock());
    addTearDown(provider.dispose);
    provider.selectCanvasElement('canvas-block', 'price');
    await tester.pumpWidget(host(provider, WebsiteBlockEditSection.content));
    await settle(tester);

    expect(
      find.text(
        'El texto lleva {precio} y no hay producto elegido: el sitio no lo '
        'muestra.',
      ),
      findsOneWidget,
    );
    // One product needs no rule for several.
    expect(shellFor('priceMode'), findsNothing);
  });

  testWidgets(
      'a product chosen for words without {precio} says what is missing',
      (tester) async {
    useViewport(tester, 1440);
    final provider = providerFor(
      canvasBlock(words: 'Frenos al día', priceProductIds: const ['p1']),
    );
    addTearDown(provider.dispose);
    provider.selectCanvasElement('canvas-block', 'price');
    await tester.pumpWidget(host(provider, WebsiteBlockEditSection.content));
    await settle(tester);

    expect(
      find.text('Falta escribir {precio} en el texto: ahí va el precio.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'with several products the operator says whether they add up or the '
      'cheapest counts, and on a phone that is still the layer\'s own',
      (tester) async {
    useViewport(tester, 390);
    final provider = providerFor(
      canvasBlock(priceProductIds: const ['p1', 'p2']),
      viewport: DevicePreviewMode.mobile,
    );
    addTearDown(provider.dispose);
    provider.selectCanvasElement('canvas-block', 'price');
    await tester.pumpWidget(host(provider, WebsiteBlockEditSection.content));
    await settle(tester);

    expect(shellFor('priceMode'), findsOneWidget);
    expect(find.text('La suma de todos (un pack)'), findsOneWidget);

    // The panel's select is a menu anchored to its field.
    final select = find.descendant(
      of: shellFor('priceMode'),
      matching: find.text('La suma de todos (un pack)'),
    );
    await tester.ensureVisible(select);
    await tester.tap(select, warnIfMissed: false);
    await settle(tester);
    await tester.tap(find.widgetWithText(
      MenuItemButton,
      'El más barato (un «desde»)',
    ));
    await settle(tester);

    final layer = layerOf(provider, 'price');
    expect(layer['priceMode'], 'lowest');
    expect(layer['priceProductIds'], ['p1', 'p2']);
    // What the words say is one thing on every screen: no phone override.
    final phone = (layer['responsive'] as Map?)?['mobile'] as Map?;
    expect(phone?.containsKey('priceMode') ?? false, isFalse);
    expect(phone?.containsKey('priceProductIds') ?? false, isFalse);
  });

  testWidgets('the products are written to the layer, shared by every screen',
      (tester) async {
    useViewport(tester, 390);
    final provider = providerFor(
      canvasBlock(),
      viewport: DevicePreviewMode.mobile,
    );
    addTearDown(provider.dispose);
    provider.selectCanvasElement('canvas-block', 'price');
    await tester.pumpWidget(host(provider, WebsiteBlockEditSection.content));
    await settle(tester);

    // What the selector writes when the operator confirms its picks.
    final written = provider.setCanvasLayerProperties(
      'canvas-block',
      'price',
      const <String, Object?>{
        'priceProductIds': <String>['p1'],
      },
      scope: WebsiteWriteScope.viewport,
      viewport: WebsiteViewport.mobile,
    );
    expect(written, isTrue);
    await settle(tester);

    final layer = layerOf(provider, 'price');
    expect(
      WebsiteCanvasResponsivePolicy.layerPolicyFor(
        WebsiteCanvasLayerKind.text,
        'priceProductIds',
      ),
      WebsiteResponsivePropertyPolicy.sharedOnly,
    );
    expect(layer['priceProductIds'], ['p1']);
    final phone = (layer['responsive'] as Map?)?['mobile'] as Map?;
    expect(phone?.containsKey('priceProductIds') ?? false, isFalse);
  });
}
