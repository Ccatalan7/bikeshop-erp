import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/modules/website/models/website_block_definition.dart';
import 'package:vinabike_erp/modules/website/models/website_block_surface_style.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/widgets/responsive_field_shell.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_edit_section.dart';
import 'package:vinabike_erp/modules/website/widgets/website_color_panel.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_chrome_geometry.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_host_theme.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_panel.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  const blockId = 'surface-block';

  WebsiteEditModeProvider providerFor(
    Map<String, dynamic> data, {
    DevicePreviewMode preview = DevicePreviewMode.mobile,
  }) {
    final provider = WebsiteEditModeProvider()
      ..enterEditMode(
        <Map<String, dynamic>>[
          <String, dynamic>{
            'id': blockId,
            'block_type': 'hero',
            'block_data': data,
            'is_visible': true,
            'sort_order': 0,
          },
        ],
        const <String, dynamic>{},
        pageId: 'page-style',
        pageSlug: '/style',
      )
      ..selectBlock(blockId)
      ..setDevicePreviewMode(preview);
    final viewport = switch (preview) {
      DevicePreviewMode.desktop => WebsiteViewport.desktop,
      DevicePreviewMode.tablet => WebsiteViewport.tablet,
      DevicePreviewMode.mobile => WebsiteViewport.mobile,
    };
    provider.reportRenderedBlockViewport(blockId, viewport);
    addTearDown(provider.dispose);
    return provider;
  }

  Map<String, dynamic> dataOf(WebsiteEditModeProvider provider) =>
      Map<String, dynamic>.from(provider.blocks.single['block_data'] as Map);

  Widget host(
    WebsiteEditModeProvider provider, {
    required double width,
    Brightness brightness = Brightness.light,
  }) {
    final viewport = width < 600
        ? WebsiteViewport.mobile
        : width < 900
            ? WebsiteViewport.tablet
            : WebsiteViewport.desktop;
    return MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: brightness,
      ),
      home: Builder(
        builder: (hostContext) => ChangeNotifierProvider.value(
          value: provider,
          child: WebsiteEditorChromeScope(
            editorWidth: width,
            canvasWidth: width,
            child: WebsiteEditorAuthoringViewportScope(
              requestedViewport: viewport,
              effectiveViewport: viewport,
              child: Theme(
                data: WebsiteEditorInspectorTheme.resolveFrom(hostContext),
                child: Consumer<WebsiteEditModeProvider>(
                  builder: (context, live, _) => Scaffold(
                    body: WebsiteBlockEditSurface(
                      editProvider: live,
                      section: WebsiteBlockEditSection.style,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> pumpStyle(
    WidgetTester tester,
    WebsiteEditModeProvider provider, {
    required double width,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, 2600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(provider, width: width));
    await tester.pumpAndSettle();
  }

  Finder side(WebsiteBlockFieldSchema field) =>
      find.byKey(ValueKey<String>('surface-padding-${field.key}'));

  /// Drags the slider in [field] through each of [values] and lets it go.
  Future<void> drag(
    WidgetTester tester,
    Finder field,
    List<double> values,
  ) async {
    Slider live() => tester.widget<Slider>(
          find.descendant(of: field, matching: find.byType(Slider)),
        );
    live().onChangeStart!(live().value);
    for (final value in values) {
      live().onChanged!(value);
      await tester.pump();
    }
    live().onChangeEnd!(values.last);
    await tester.pumpAndSettle();
  }

  /// Types [number] over the figure of the slider in [field].
  Future<void> type(WidgetTester tester, Finder field, String number) async {
    await tester.tap(
      find.descendant(of: field, matching: find.textContaining('px')).last,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: field, matching: find.byType(TextField)),
      number,
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('390 and 834 wear the editor\'s dark look, 48pt targets',
      (tester) async {
    for (final (width, preview) in <(double, DevicePreviewMode)>[
      (390, DevicePreviewMode.mobile),
      (834, DevicePreviewMode.tablet),
    ]) {
      final provider = providerFor(
        <String, dynamic>{
          'title': 'Superficie',
          'style': <String, dynamic>{
            'backgroundType': 'gradient',
            'borderWidth': 1,
            'borderStyle': 'solid',
            'shadowEnabled': true,
            'shadowOffsetX': 0,
            'shadowOffsetY': 1,
            'shadowBlur': 2,
            'shadowSpread': 0,
            'shadowColor': 'rgba(12,37,55,0.06)',
          },
        },
        preview: preview,
      );
      await pumpStyle(tester, provider, width: width);

      for (final target in <Finder>[
        find.byKey(const ValueKey<String>('surface-background-type')),
        find.byKey(const ValueKey<String>('surface-shadow-preset')),
        find.byKey(const ValueKey<String>('surface-gradient-to-top')),
        for (final key in <String>[
          'surface-padding-surfacePaddingTop',
          'surface-padding-surfacePaddingBottom',
          'surface-padding-surfacePaddingLeft',
          'surface-padding-surfacePaddingRight',
          'surface-border-width',
          'surface-border-radius',
        ])
          find.descendant(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.byType(Slider),
          ),
        find.descendant(
          of: side(WebsiteBlockSurfaceFields.paddingTop),
          matching: find.byKey(ResponsiveFieldShell.customizeActionKey),
        ),
      ]) {
        expect(target, findsOneWidget, reason: '$width $target');
        expect(
          tester.getSize(target).height,
          greaterThanOrEqualTo(48),
          reason: '$width $target has room for a finger',
        );
      }

      final element =
          tester.element(side(WebsiteBlockSurfaceFields.paddingTop));
      expect(Theme.of(element).brightness, Brightness.dark);
      expect(
        Theme.of(element).scaffoldBackgroundColor,
        WebsiteEditorInspectorTheme.canvas,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a margin takes any number, in exactly one undo', (tester) async {
    final provider = providerFor(<String, dynamic>{
      'title': 'Superficie',
      'style': <String, dynamic>{
        'paddingTop': 55,
        'paddingBottom': 23,
        'futureStyleOwner': 'preserved',
      },
    });
    await pumpStyle(tester, provider, width: 390);
    final before = dataOf(provider);
    final top = side(WebsiteBlockSurfaceFields.paddingTop);
    // Opening the panel writes nothing, and it says what the block holds.
    expect(provider.hasUnsavedChanges, isFalse);
    expect(provider.canUndo, isFalse);
    expect(
      find.descendant(of: top, matching: find.text('55 px')),
      findsOneWidget,
    );

    await drag(tester, top, [60, 80, 120]);
    var style = dataOf(provider)['style'] as Map;
    expect(style['paddingTop'], 120);
    expect(style['paddingBottom'], 23, reason: 'each side is its own');
    expect(style['futureStyleOwner'], 'preserved');

    provider.undo();
    await tester.pumpAndSettle();
    expect(dataOf(provider), before);
    expect(provider.canUndo, isFalse, reason: 'one drag is one step');

    await type(tester, top, '37');
    style = dataOf(provider)['style'] as Map;
    expect(style['paddingTop'], 37);
    provider.undo();
    await tester.pumpAndSettle();
    expect(dataOf(provider), before);
  });

  testWidgets('a number past the range stops at it', (tester) async {
    final provider = providerFor(<String, dynamic>{'title': 'Superficie'});
    await pumpStyle(tester, provider, width: 390);

    await type(tester, side(WebsiteBlockSurfaceFields.paddingLeft), '900');
    expect(
      WebsiteBlockSurfaceFields.baseMap(dataOf(provider))['paddingLeft'],
      240,
    );
  });

  testWidgets('the phone\'s margin is its own, and goes back', (tester) async {
    final provider = providerFor(<String, dynamic>{
      'title': 'Superficie',
      'style': <String, dynamic>{'paddingTop': 32, 'paddingBottom': 32},
    });
    await pumpStyle(tester, provider, width: 390);
    final top = side(WebsiteBlockSurfaceFields.paddingTop);

    await tester.tap(
      find.descendant(
        of: top,
        matching: find.byKey(ResponsiveFieldShell.customizeActionKey),
      ),
    );
    await tester.pumpAndSettle();
    await drag(tester, top, [64]);

    Map? phone() => (dataOf(provider)['responsive'] as Map?)?['mobile'] as Map?;
    expect(phone()?['surfacePaddingTop'], 64);
    expect((dataOf(provider)['style'] as Map)['paddingTop'], 32);

    await tester.tap(
      find.descendant(
        of: top,
        matching: find.byKey(ResponsiveFieldShell.resetActionKey),
      ),
    );
    await tester.pumpAndSettle();
    expect(phone()?.containsKey('surfacePaddingTop') ?? false, isFalse);

    provider.undo();
    await tester.pumpAndSettle();
    expect(phone()?['surfacePaddingTop'], 64);
  });

  testWidgets('a margin of its own goes back to the design', (tester) async {
    final provider = providerFor(
      <String, dynamic>{
        'title': 'Superficie',
        'style': <String, dynamic>{'paddingTop': 12},
      },
      preview: DevicePreviewMode.desktop,
    );
    await pumpStyle(tester, provider, width: 1200);

    await tester.tap(
      find.byKey(
        const ValueKey<String>('surface-padding-surfacePaddingTop-reset'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      (dataOf(provider)['style'] as Map?)?.containsKey('paddingTop') ?? false,
      isFalse,
    );
    expect(
      find.byKey(
        const ValueKey<String>('surface-padding-surfacePaddingTop-reset'),
      ),
      findsNothing,
    );
  });

  testWidgets('the border and the corners take any number', (tester) async {
    final provider = providerFor(<String, dynamic>{'title': 'Superficie'});
    await pumpStyle(tester, provider, width: 390);
    final width = find.byKey(const ValueKey<String>('surface-border-width'));
    final radius = find.byKey(const ValueKey<String>('surface-border-radius'));
    expect(
      find.descendant(of: width, matching: find.text('Sin borde')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: radius, matching: find.text('Rectas')),
      findsOneWidget,
    );

    await drag(tester, width, [3]);
    await drag(tester, radius, [22]);
    var style = WebsiteBlockSurfaceFields.baseMap(dataOf(provider));
    expect(style['borderWidth'], 3);
    expect(style['borderStyle'], 'solid');
    expect(style['borderRadius'], 22);

    await drag(tester, width, [0]);
    style = WebsiteBlockSurfaceFields.baseMap(dataOf(provider));
    expect(style['borderStyle'], 'none');
  });

  Finder colorPart(String key) => find.descendant(
        of: find.byType(WebsiteColorPanel),
        matching: find.byKey(ValueKey<String>(key)),
      );

  testWidgets('a color is seen as it is chosen, and it is one step',
      (tester) async {
    final provider = providerFor(
      <String, dynamic>{
        'title': 'Superficie',
        'style': <String, dynamic>{'backgroundColor': '#FF112233'},
      },
      preview: DevicePreviewMode.desktop,
    );
    await pumpStyle(tester, provider, width: 1200);
    final before = dataOf(provider);
    String shown() =>
        (dataOf(provider)['style'] as Map)['backgroundColor'] as String;

    expect(
      find.byKey(const ValueKey<String>('website_color_opacity_Color')),
      findsNothing,
      reason: 'how opaque it is, is in its panel',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('website_color_picker_Color')),
    );
    await tester.pumpAndSettle();
    expect(dataOf(provider), before, reason: 'opening it writes nothing');

    final opacity = tester.getRect(colorPart('website_color_opacity'));
    final finger = await tester.startGesture(
      opacity.centerRight - const Offset(120, 0),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final first = shown();
    expect(first, matches(RegExp(r'^#[0-9A-E][0-9A-F]112233$')),
        reason: 'the block has it while the finger is down');
    await finger.moveTo(opacity.centerLeft + const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown(), isNot(first));
    await finger.up();

    await tester.tapAt(const Offset(1190, 2590));
    await tester.pumpAndSettle();
    expect(find.byType(WebsiteColorPanel), findsNothing);
    expect(shown(), isNot('#FF112233'));

    provider.undo();
    await tester.pumpAndSettle();
    expect(dataOf(provider), before);
    expect(provider.canUndo, isFalse, reason: 'one step');
  });

  testWidgets('a slider is seen as it is dragged, and it is one step',
      (tester) async {
    final provider = providerFor(<String, dynamic>{'title': 'Superficie'});
    await pumpStyle(tester, provider, width: 390);
    final before = dataOf(provider);
    final field = find.byKey(const ValueKey<String>('surface-border-radius'));
    Slider live() => tester.widget<Slider>(
          find.descendant(of: field, matching: find.byType(Slider)),
        );
    Object? shown() =>
        WebsiteBlockSurfaceFields.baseMap(dataOf(provider))['borderRadius'];

    live().onChangeStart!(0);
    live().onChanged!(10);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown(), 10, reason: 'the block has it before it is let go');
    live().onChanged!(24);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown(), 24);
    live().onChangeEnd!(24);
    await tester.pumpAndSettle();
    expect(shown(), 24);
    provider.undo();
    expect(dataOf(provider), before);
    expect(provider.canUndo, isFalse, reason: 'one step');
  });

  testWidgets('a color in hand does not write over another page',
      (tester) async {
    final provider = providerFor(
      <String, dynamic>{
        'title': 'Documento A',
        'style': <String, dynamic>{'backgroundColor': '#FF112233'},
      },
      preview: DevicePreviewMode.desktop,
    );
    await pumpStyle(tester, provider, width: 1200);

    await tester.tap(
      find.byKey(const ValueKey<String>('website_color_picker_Color')),
    );
    await tester.pumpAndSettle();
    final opacity = tester.getRect(colorPart('website_color_opacity'));
    await tester.tapAt(opacity.center);
    await tester.pump(const Duration(milliseconds: 100));

    const documentB = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': blockId,
        'block_type': 'hero',
        'block_data': <String, dynamic>{
          'title': 'Documento B',
          'style': <String, dynamic>{'backgroundColor': '#FFABCDEF'},
        },
        'is_visible': true,
        'sort_order': 0,
      },
    ];
    provider
      ..enterEditMode(
        documentB,
        const <String, dynamic>{},
        pageId: 'page-style-b',
        pageSlug: '/style-b',
      )
      ..selectBlock(blockId)
      ..reportRenderedBlockViewport(blockId, WebsiteViewport.desktop);
    await tester.pump();

    await tester.tapAt(opacity.centerLeft + const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(dataOf(provider)['title'], 'Documento B');
    expect(
      (dataOf(provider)['style'] as Map)['backgroundColor'],
      '#FFABCDEF',
    );
    expect(provider.hasUnsavedChanges, isFalse);
    expect(provider.canUndo, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('Style chrome has no local palette or unsupported border choices', () {
    final source = File(
      'lib/modules/website/widgets/editor_panel/style_controls.dart',
    ).readAsStringSync();

    expect(source, isNot(contains('const Color(')));
    expect(source, isNot(contains('Colors.white')));
    expect(source, isNot(contains('0xFF00A09D')));
    expect(source, isNot(contains('GestureDetector')));
    expect(source, isNot(contains("'dashed'")));
    expect(source, isNot(contains("'dotted'")));
    expect(source, isNot(contains('updateBlockData(')));
    expect(source, isNot(contains('_SurfaceSlider')));
    expect(source, isNot(contains('_PaddingLinkControl')));
    expect(source, contains('VbSegmented'));
    // Every size is free: none is a closed list (owner, 2026-12-10).
    expect(source, isNot(contains('PaddingChoices')));
    expect(source, isNot(contains('borderWidthChoices')));
  });
}
