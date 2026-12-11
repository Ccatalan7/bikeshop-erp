import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/modules/website/models/website_drawn_letters.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/widgets/text_formatting_toolbar.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_edit_section.dart';
import 'package:vinabike_erp/modules/website/widgets/website_color_picker.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_chrome_geometry.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_panel.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  testWidgets(
      'toolbar keeps font-size ticks local, cancels A on B, and commits B once',
      (tester) async {
    var owner = 'A';
    var formatting = const TextFormatting(fontSize: 16);
    final writesA = <TextFormatting>[];
    final writesB = <TextFormatting>[];
    late StateSetter rebuild;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final renderedOwner = owner;
              return TextFormattingToolbar(
                key: const ValueKey<String>('formatting-toolbar'),
                currentFormatting: formatting,
                preset: TextToolbarPreset.basic,
                showAdvancedOptions: false,
                transactionIdentity: renderedOwner,
                onFormattingChanged: (value) {
                  (renderedOwner == 'A' ? writesA : writesB).add(value);
                  setState(() => formatting = value);
                },
              );
            },
          ),
        ),
      ),
    );

    await tester.ensureVisible(find.byTooltip('Tamaño de fuente'));
    await tester.pump();
    await tester.tap(find.byTooltip('Tamaño de fuente'));
    await tester.pump();
    var slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(16);
    slider.onChanged!(24);
    slider.onChanged!(32);
    slider.onChanged!(40);
    expect(writesA, isEmpty);
    expect(writesB, isEmpty);

    rebuild(() => owner = 'B');
    await tester.pump();
    expect(writesA, isEmpty);
    expect(writesB, isEmpty);

    slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(16);
    slider.onChanged!(28);
    slider.onChanged!(36);
    slider.onChanged!(48);
    expect(writesB, isEmpty);
    slider.onChangeEnd!(48);
    await tester.pump();

    expect(writesA, isEmpty);
    expect(writesB, hasLength(1));
    expect(writesB.single.fontSize, 48);

    slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(48);
    slider.onChanged!(64);
    final listener = tester.widget<Listener>(
      find.descendant(
        of: find.byType(WebsiteTransactionalSlider),
        matching: find.byWidgetPredicate(
          (widget) => widget is Listener && widget.onPointerCancel != null,
        ),
      ),
    );
    listener.onPointerCancel!(const PointerCancelEvent());
    expect(writesB, hasLength(1));
  });

  Future<WebsiteEditModeProvider> open(
    WidgetTester tester,
    Map<String, dynamic> block, {
    WebsiteDrawnLetters? drawn,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1200);
    addTearDown(tester.view.reset);
    final id = block['id'] as String;
    final provider = WebsiteEditModeProvider()
      ..enterEditMode(
        <Map<String, dynamic>>[Map<String, dynamic>.from(block)],
        const <String, dynamic>{},
        pageId: 'page-1',
        pageSlug: 'inicio',
      )
      ..selectBlock(id)
      ..reportRenderedBlockViewport(id, WebsiteViewport.desktop);
    if (drawn != null) provider.drawnLetters = (_, __, ___) async => drawn;
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.pacific,
          brightness: Brightness.dark,
        ),
        home: ChangeNotifierProvider<WebsiteEditModeProvider>.value(
          value: provider,
          child: WebsiteEditorChromeScope(
            editorWidth: 1440,
            canvasWidth: WebsiteEditorChromeGeometry.canvasWidthFor(1440),
            child: WebsiteEditorAuthoringViewportScope(
              requestedViewport: provider.previewViewport,
              effectiveViewport: WebsiteViewport.desktop,
              child: Scaffold(
                body: SizedBox(
                  width: 420,
                  child: Consumer<WebsiteEditModeProvider>(
                    builder: (context, live, _) => WebsiteBlockEditSurface(
                      editProvider: live,
                      section: WebsiteBlockEditSection.content,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // The letters of a text open from the «Aa» of its field (2026-12-10).
    final letters = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> &&
          (key.value == 'website-letters-title' ||
              key.value == 'website-letters-slide-title');
    });
    await tester.ensureVisible(letters);
    await tester.tap(letters);
    await tester.pumpAndSettle();
    return provider;
  }

  Finder sliderOf(String key) => find.descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.byType(Slider),
      );

  Map<String, dynamic> heroWith([Map<String, dynamic>? letters]) =>
      <String, dynamic>{
        'id': 'hero-1',
        'block_type': 'hero',
        'block_data': <String, dynamic>{
          'title': 'Portada',
          if (letters != null) 'titleFormatting': letters,
        },
        'is_visible': true,
        'sort_order': 0,
      };

  Map<String, dynamic> lettersOf(WebsiteEditModeProvider provider) {
    final data = provider.blocks.single['block_data'] as Map;
    final letters = data['titleFormatting'];
    return letters is Map ? Map<String, dynamic>.from(letters) : {};
  }

  for (final fixture in <({
    String label,
    Map<String, dynamic> block,
    double Function(Map<String, dynamic>) fontSize,
  })>[
    (
      label: 'schema root',
      block: heroWith(<String, dynamic>{'fontSize': 16.0}),
      fontSize: (data) =>
          ((data['titleFormatting'] as Map)['fontSize'] as num).toDouble(),
    ),
    (
      label: 'carousel item',
      block: <String, dynamic>{
        'id': 'carousel-1',
        'block_type': 'carousel',
        'block_data': <String, dynamic>{
          'slides': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'slide-1',
              'title': 'Primero',
              'subtitle': 'Texto',
              'titleFormatting': <String, dynamic>{'fontSize': 16.0},
            },
          ],
        },
        'is_visible': true,
        'sort_order': 0,
      },
      fontSize: (data) => ((((data['slides'] as List).first
              as Map)['titleFormatting'] as Map)['fontSize'] as num)
          .toDouble(),
    ),
  ]) {
    testWidgets(
        '${fixture.label}: the size is written as it is dragged, all of it '
        'one step of the history', (tester) async {
      final provider = await open(tester, fixture.block);
      final original = provider.blocks;
      double size() => fixture.fontSize(
            Map<String, dynamic>.from(
              provider.blocks.single['block_data'] as Map,
            ),
          );

      final find = sliderOf('website-letters-size');
      Slider slider() => tester.widget<Slider>(find);
      slider().onChangeStart!(16);
      for (final at in <double>[24, 36, 48]) {
        slider().onChanged!(at);
        await tester.pump(const Duration(milliseconds: 80));
        expect(size(), at, reason: 'the page follows the thumb');
      }
      slider().onChangeEnd!(48);
      await tester.pump();

      expect(size(), 48);
      expect(provider.canUndo, isTrue);
      provider.undo();
      expect(provider.blocks, original);
      expect(provider.canUndo, isFalse, reason: 'a drag is one step');
    });
  }

  testWidgets(
      'a text without letters of its own says the ones the page draws, and '
      'only what moves something is offered', (tester) async {
    final provider = await open(
      tester,
      heroWith(),
      drawn: const WebsiteDrawnLetters(
        size: 41.6,
        line: 1.02,
        spacing: .2,
        weight: 700,
        scale: .65,
        color: '#FFFFFF',
        aligns: false,
        slants: false,
      ),
    );
    expect(find.text('42 px'), findsOneWidget);
    expect(find.text('1,02'), findsOneWidget);
    expect(find.bySemanticsLabel('Al centro'), findsNothing);
    expect(find.bySemanticsLabel('Cursiva'), findsNothing);

    // It is drawn bold by the design: the same key lets go of it, and back.
    await tester.tap(find.byTooltip('Negrita'));
    await tester.pump();
    expect(lettersOf(provider), <String, dynamic>{'fontWeight': 3});
    await tester.tap(find.byTooltip('Negrita'));
    await tester.pump();
    expect(lettersOf(provider), isEmpty);

    // The size said is the one seen; what is kept, the block's before it
    // enlarges it.
    final slider = tester.widget<Slider>(sliderOf('website-letters-size'));
    slider.onChangeStart!(41.6);
    slider.onChanged!(52);
    slider.onChangeEnd!(52);
    await tester.pump();
    expect(lettersOf(provider), <String, dynamic>{'fontSize': 80.0});
    expect(find.text('52 px'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('website-letters-size-reset')),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(lettersOf(provider), isEmpty);
    expect(find.text('42 px'), findsOneWidget);
  });

  testWidgets('the side of a text is one key, and the same key lets it go',
      (tester) async {
    final provider = await open(tester, heroWith());
    for (final (name, side) in const [
      ('A la izquierda', 'left'),
      ('Al centro', 'center'),
      ('A la derecha', 'right'),
      ('Justificado', 'justify'),
    ]) {
      await tester.tap(find.byTooltip(name));
      await tester.pump();
      expect(lettersOf(provider), <String, dynamic>{'textAlign': side});
    }
    await tester.tap(find.byTooltip('Justificado'));
    await tester.pump();
    expect(lettersOf(provider), isEmpty);
  });

  testWidgets(
      'one of the site\'s colors goes with the site; any other is its own; '
      'and the design\'s again', (tester) async {
    final provider = await open(tester, heroWith());
    // (The hero's button has one of its own.)
    final field = find.descendant(
      of: find.byKey(const ValueKey<String>('website-letters-of-title')),
      matching: find.byKey(
        const ValueKey<String>('website_color_picker_Color de la letra'),
      ),
    );
    expect(find.text('Del diseño'), findsWidgets);

    Future<void> write(String code) async {
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('website_color_code')),
        code,
      );
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(1200, 900));
      await tester.pumpAndSettle();
    }

    await write('#12AB34');
    expect(lettersOf(provider), <String, dynamic>{'textColor': 0xFF12AB34});

    await write('#FFFFFF');
    expect(lettersOf(provider), <String, dynamic>{'colorRole': 'white'});
    expect(find.text('Blanco'), findsOneWidget);

    await tester.tap(field);
    await tester.pumpAndSettle();
    final none = find.byKey(const ValueKey<String>('website_color_none'));
    await tester.ensureVisible(none);
    await tester.tap(none);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(1200, 900));
    await tester.pumpAndSettle();
    expect(lettersOf(provider), isEmpty);
  });

  testWidgets('a style of the site takes the place of the letters of its own',
      (tester) async {
    final provider = await open(
      tester,
      heroWith(<String, dynamic>{'fontSize': 30.0, 'italic': true}),
    );
    await tester.tap(find.byKey(const ValueKey('website-letters-style')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Título 2').last);
    await tester.pumpAndSettle();
    expect(lettersOf(provider), <String, dynamic>{
      'italic': true,
      'textStyle': 'title2',
    });
    provider.undo();
    expect(lettersOf(provider), <String, dynamic>{
      'fontSize': 30.0,
      'italic': true,
    });
  });
}
