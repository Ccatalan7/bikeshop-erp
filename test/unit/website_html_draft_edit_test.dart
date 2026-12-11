import 'dart:io';

import 'package:flutter/material.dart' show FontWeight;
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_canvas_manipulation.dart';
import 'package:vinabike_erp/modules/website/models/website_action.dart';
import 'package:vinabike_erp/modules/website/models/website_block_surface_style.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_erp/modules/website/models/website_block_type.dart';
import 'package:vinabike_erp/modules/website/models/website_editor_capability.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_projection.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/services/website_html_draft_picks.dart';
import 'package:vinabike_erp/modules/website/widgets/text_formatting_toolbar.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_content_presenters.dart';
import 'package:vinabike_erp/modules/website/widgets/website_html_draft_view.dart';
import 'package:vinabike_erp/modules/website/widgets/website_inline_field_binding.dart';

WebsiteEditModeProvider _provider(String type, Map<String, dynamic> data) {
  return WebsiteEditModeProvider()
    ..enterEditMode(
      <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'b1',
          'block_type': type,
          'block_data': data,
          'is_visible': true,
          'sort_order': 0,
        },
      ],
      const <String, dynamic>{},
      pageId: 'page-a',
      pageSlug: '/inicio',
    )
    ..selectBlock('b1')
    ..setDevicePreviewMode(DevicePreviewMode.desktop)
    ..reportRenderedBlockViewport('b1', WebsiteViewport.desktop);
}

Map<String, dynamic> _data(WebsiteEditModeProvider provider) =>
    Map<String, dynamic>.from(provider.getBlock('b1')!['block_data'] as Map);

WebsiteInlineFieldBinding _fields(
  WebsiteEditModeProvider provider,
  String type,
) =>
    WebsiteInlineFieldBinding(
      provider: provider,
      blockId: 'b1',
      blockType: type,
    );

final _firstQuestion = WebsiteInlineRepeaterTarget(
  collectionKeys: ['items'],
  itemIndex: 0,
);

void main() {
  group('the field a text of the HTML view names', () {
    test('its keys and, in a list, the list and the item', () {
      final title = WebsiteHtmlDraftTextField.parse('title')!;
      expect(title.keys, ['title']);
      expect(title.collectionKeys, isEmpty);

      final subtitle = WebsiteHtmlDraftTextField.parse('subtitle,description')!;
      expect(subtitle.keys, ['subtitle', 'description']);

      final feature =
          WebsiteHtmlDraftTextField.parse('title@features,items#3')!;
      expect(feature.keys, ['title']);
      expect(feature.collectionKeys, ['features', 'items']);
      expect(feature.index, 3);
      expect(feature.spec, 'title@features,items#3');
    });

    test('of the header and the footer, where it is kept', () {
      for (final (spec, key) in [
        ('footLink@menu#9c3b-4d', 'footLink'),
        ('footAbout@site#store_description', 'footAbout'),
      ]) {
        final field = WebsiteHtmlDraftTextField.parse(spec)!;
        expect(field.keys, [key]);
        expect(field.collectionKeys, isEmpty);
        expect(field.spec, spec);
      }
    });

    test('anything else is no field', () {
      for (final spec in [
        '',
        'footAbout@site#other_setting',
        'foot about@menu#x',
        'a b',
        'title@items',
        'title@items#-1',
        'title@items#x',
        '<script>',
        'title,',
        '__proto__.x',
        'x' * 201,
      ]) {
        expect(WebsiteHtmlDraftTextField.parse(spec), isNull, reason: spec);
      }
    });
  });

  group('what the page tells the editor', () {
    test('through the web view handlers', () {
      expect(
        WebsiteHtmlDraftMessage.fromHandler('vbDraftPick', ['b1']),
        isA<WebsiteHtmlDraftPick>().having((m) => m.id, 'id', 'b1'),
      );
      expect(
        WebsiteHtmlDraftMessage.fromHandler('vbDraftPick', [null]),
        isA<WebsiteHtmlDraftPick>().having((m) => m.id, 'id', isNull),
      );
      expect(
        WebsiteHtmlDraftMessage.fromHandler('vbDraftAction', ['b1', 'up']),
        isA<WebsiteHtmlDraftAction>().having((m) => m.action, 'action', 'up'),
      );
      final commit = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftEdit',
        ['b1', 'question@items#0', 'commit', '¿Arman bicis?', 't.1'],
      )! as WebsiteHtmlDraftEdit;
      expect(commit.step, WebsiteHtmlDraftEditStep.commit);
      expect(commit.field.collectionKeys, ['items']);
      expect(commit.text, '¿Arman bicis?');
      expect(commit.token, 't.1');
      // Each edit carries the page's token; a missing or malformed one is
      // no message (an answer for another edit could not be told apart).
      expect(
        WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftEdit',
          ['b1', 'title', 'begin', null],
        ),
        isNull,
      );
      expect(
        (WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftEdit',
          ['b1', 'title', 'begin', null, 'lq3x.4'],
        )! as WebsiteHtmlDraftEdit)
            .token,
        'lq3x.4',
      );
      expect(
        WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftEdit',
          ['b1', 'title', 'begin', null, '<x>'],
        ),
        isNull,
      );
      // A written text may be empty; a commit without one is no message.
      expect(
        (WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftEdit',
          ['b1', 'title', 'commit', '', 't.2'],
        )! as WebsiteHtmlDraftEdit)
            .text,
        '',
      );
      expect(
        WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftEdit',
          ['b1', 'title', 'commit', null, 't.3'],
        ),
        isNull,
      );
      expect(
        WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftEdit',
          ['b1', 'title', 'erase', null, 't.4'],
        ),
        isNull,
      );
      expect(WebsiteHtmlDraftMessage.fromHandler('other', ['b1']), isNull);
      // The picked block dropped on a seam.
      expect(
        WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftMove',
          ['b1', 'b2', 'before'],
        ),
        isA<WebsiteHtmlDraftMove>()
            .having((m) => m.anchor, 'anchor', 'b2')
            .having((m) => m.side, 'side', WebsiteHtmlDraftSide.before),
      );
      for (final side in ['inside', null]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler(
              'vbDraftMove', ['b1', 'b2', side]),
          isNull,
        );
      }
      // A carousel turned in the page: its slide, a whole number.
      expect(
        WebsiteHtmlDraftMessage.fromHandler('vbDraftSlide', ['b1', 2]),
        isA<WebsiteHtmlDraftSlide>().having((m) => m.index, 'index', 2),
      );
      expect(
        WebsiteHtmlDraftMessage.fromHandler('vbDraftSlide', ['b1', 1.0]),
        isA<WebsiteHtmlDraftSlide>().having((m) => m.index, 'index', 1),
      );
      for (final index in [-1, 1.5, '2', null]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftSlide', ['b1', index]),
          isNull,
          reason: '$index',
        );
      }
    });

    test('as a frame message, the same', () {
      final begin = WebsiteHtmlDraftMessage.fromPost({
        'type': 'vb-draft-edit',
        'id': 'b1',
        'field': 'title',
        'phase': 'begin',
        'token': 'm.1',
      })! as WebsiteHtmlDraftEdit;
      expect(begin.step, WebsiteHtmlDraftEditStep.begin);
      expect(begin.text, isNull);
      expect(
        WebsiteHtmlDraftMessage.fromPost({'type': 'vb-draft-pick', 'id': ''}),
        isA<WebsiteHtmlDraftPick>().having((m) => m.id, 'id', isNull),
      );
      expect(
        WebsiteHtmlDraftMessage.fromPost({'type': 'vb-draft-action'}),
        isNull,
      );
      // On the ERP on the web: the page says it is ready, and what
      // vbDraftPicked found comes back as a message.
      expect(
        WebsiteHtmlDraftMessage.fromPost({'type': 'vb-draft-ready'}),
        isA<WebsiteHtmlDraftReady>(),
      );
      expect(
        WebsiteHtmlDraftMessage.fromPost(
          {'type': 'vb-draft-result', 'call': 'vbDraftPicked', 'result': true},
        ),
        isA<WebsiteHtmlDraftShown>().having((m) => m.found, 'found', true),
      );
      expect(
        WebsiteHtmlDraftMessage.fromPost(
          {'type': 'vb-draft-result', 'call': 'other', 'result': true},
        ),
        isNull,
      );
      expect(
        WebsiteHtmlDraftMessage.fromPost(
          {'type': 'vb-draft-slide', 'id': 'b1', 'index': 0},
        ),
        isA<WebsiteHtmlDraftSlide>().having((m) => m.id, 'id', 'b1'),
      );
    });
  });

  group('writing a text where it is drawn', () {
    test(
        'a question of the list: the text as drawn, then written once, '
        'one step of the history', () {
      final provider = _provider('faq', {
        'title': 'Preguntas',
        'items': [
          {'question': '¿Arman?', 'answer': 'Sí'},
          {'question': '¿Despachan?', 'answer': 'A todo Chile'},
        ],
      });
      addTearDown(provider.dispose);
      final history = provider.canUndo;

      final write =
          _fields(provider, 'faq').beginText(_firstQuestion, ['question'])!;
      expect(write.text, '¿Arman?');
      expect(write.commit('¿Arman bicis nuevas?'), isTrue);

      final items = _data(provider)['items'] as List;
      expect((items[0] as Map)['question'], '¿Arman bicis nuevas?');
      expect((items[0] as Map)['answer'], 'Sí');
      expect((items[1] as Map)['question'], '¿Despachan?');
      expect(provider.canUndo, isTrue);
      expect(history, isFalse);
      provider.undo();
      expect(((_data(provider)['items'] as List)[0] as Map)['question'],
          '¿Arman?');
    });

    test(
        'an item is addressed where it is stored, past an entry that is '
        'not one', () {
      final provider = _provider('faq', {
        'title': 'Preguntas',
        'items': [
          {'question': '¿Arman?', 'answer': 'Sí'},
          'no es una pregunta',
          {'question': '¿Despachan?', 'answer': 'A todo Chile'},
        ],
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'faq').beginText(
        WebsiteInlineRepeaterTarget(collectionKeys: ['items'], itemIndex: 2),
        ['question'],
      )!;
      expect(write.text, '¿Despachan?');
      expect(write.commit('¿Despachan a regiones?'), isTrue);
      final items = _data(provider)['items'] as List;
      expect(items[1], 'no es una pregunta');
      expect((items[2] as Map)['question'], '¿Despachan a regiones?');
      expect(
        _fields(provider, 'faq').beginText(
          WebsiteInlineRepeaterTarget(collectionKeys: ['items'], itemIndex: 1),
          ['question'],
        ),
        isNull,
      );
    });

    test(
        'the toolbar\'s changes travel with the text, in the same step, '
        'over the formatting the text has', () {
      final provider = _provider('faq', {
        'title': 'Preguntas',
        'titleFormatting': {'italic': true, 'textColor': 0xFF112233},
        'items': <Object?>[],
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'faq').beginText(null, ['title'])!;
      expect(write.formattingKey, 'titleFormatting');
      expect(write.formatting, {'italic': true, 'textColor': 0xFF112233});
      expect(write.formattingWith({'italic': true}), isNull);
      final next = write.formattingWith({
        'bold': true,
        'italic': false,
        'fontSize': 32,
      })!;
      expect(next, {'textColor': 0xFF112233, 'bold': true, 'fontSize': 32.0});
      expect(write.commit('Preguntas frecuentes', formatting: next), isTrue);
      final data = _data(provider);
      expect(data['title'], 'Preguntas frecuentes');
      expect(data['titleFormatting'], next);
      provider.undo();
      expect(_data(provider)['titleFormatting'], {
        'italic': true,
        'textColor': 0xFF112233,
      });
    });

    test(
        'a toolbar may change bold, italic, underline, the size, the '
        'theme\'s style and color, a color of its own, the alignment, a link '
        'and the box\'s width; and only clear what a theme style replaces', () {
      for (final changes in <Map<String, Object?>>[
        {'bold': true, 'underline': null, 'fontSize': 18},
        {
          'textStyle': 'title2',
          'fontSize': null,
          'lineHeight': null,
          'letterSpacing': null,
          'fontWeight': null,
          'fontFamily': null,
        },
        {'colorRole': 'brand', 'textColor': null},
        {'colorRole': null, 'textColor': 0xFF1234AB},
        {'boxWidth': 320},
        {'boxWidth': null},
        {'textStyle': null, 'colorRole': null},
        {'textAlign': 'center'},
        {'textAlign': 'left'},
        {'textAlign': null},
        // A title the design draws bold, let go of it.
        {'bold': null, 'fontWeight': 3},
        {'linkUrl': '/productos'},
        {'linkUrl': 'https://vinabike.cl/pagina/frenos'},
        {'linkUrl': null},
      ]) {
        expect(
          WebsiteInlineTextWrite.acceptsFormattingChanges(changes),
          isTrue,
          reason: '$changes',
        );
      }
      for (final changes in <Map<String, Object?>>[
        // A color the paper shows through, or that is not one.
        {'textColor': 0x80000000},
        {'textColor': 0xFF000000 + .5},
        {'textColor': '#ff0000'},
        {'boxWidth': 10},
        {'boxWidth': 9000},
        {'boxWidth': 'wide'},
        {'bold': 'yes'},
        {'fontSize': 2},
        {'fontSize': double.infinity},
        {'linkUrl': 'javascript:alert(1)'},
        {'linkUrl': 'data:text/html,x'},
        {'linkUrl': ''},
        {'textStyle': 'title9'},
        {'colorRole': '#ff0000'},
        {'textAlign': 'up'},
        {'fontWeight': 12},
        {'fontWeight': 3.5},
        {'lineHeight': 1.4},
        {'fontFamily': 'Comic Sans'},
      ]) {
        expect(
          WebsiteInlineTextWrite.acceptsFormattingChanges(changes),
          isFalse,
          reason: '$changes',
        );
      }
    });

    test('a weight is read back as a whole number', () {
      final provider = _provider('faq', {
        'title': 'Preguntas',
        'titleFormatting': {'bold': true},
        'items': <Object?>[],
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'faq').beginText(null, ['title'])!;
      final next = write.formattingWith({'bold': null, 'fontWeight': 3})!;
      expect(next, {'fontWeight': 3});
      expect(next['fontWeight'], isA<int>());
      expect(
        TextFormatting.fromJson(Map<String, dynamic>.from(next)).fontWeight,
        FontWeight.w400,
      );
    });

    test('only a text field the block declares', () {
      final provider = _provider('hero', {
        'title': 'Portada',
        'imageUrl': 'https://example.invalid/a.jpg',
      });
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'hero');
      expect(fields.beginText(null, ['imageUrl']), isNull);
      expect(fields.beginText(null, ['nope']), isNull);
      expect(fields.beginText(_firstQuestion, ['title']), isNull);
      expect(fields.beginText(null, ['title'])?.text, 'Portada');
    });

    test('a block not drawn yet, or not picked, is not written', () {
      final provider = WebsiteEditModeProvider()
        ..enterEditMode(
          <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'b1',
              'block_type': 'hero',
              'block_data': {'title': 'Portada'},
              'is_visible': true,
              'sort_order': 0,
            },
          ],
          const <String, dynamic>{},
          pageId: 'page-a',
          pageSlug: '/inicio',
        )
        ..selectBlock('b1');
      addTearDown(provider.dispose);
      expect(_fields(provider, 'hero').beginText(null, ['title']), isNull);
      provider
        ..reportRenderedBlockViewport('b1', WebsiteViewport.desktop)
        ..selectBlock(null);
      expect(_fields(provider, 'hero').beginText(null, ['title']), isNull);
    });

    test('a draft changed meanwhile is not overwritten', () {
      final provider = _provider('hero', {'title': 'Portada'});
      addTearDown(provider.dispose);
      final write = _fields(provider, 'hero').beginText(null, ['title'])!;
      provider.updateBlockData('b1', 'title', 'Desde el panel');
      expect(write.commit('Desde la página'), isFalse);
      expect(_data(provider)['title'], 'Desde el panel');
    });

    test(
        'a field with an older name: the text it shows, written under the '
        'name the schema keeps', () {
      final provider = _provider('cta', {
        'title': 'Agenda',
        'description': 'Hoy mismo',
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'cta')
          .beginText(null, ['subtitle', 'description'])!;
      expect(write.text, 'Hoy mismo');
      expect(write.commit('Esta semana'), isTrue);
      final data = _data(provider);
      expect(data[write.key], 'Esta semana');
    });
  });

  group('the picked block\'s height, from the HTML view\'s handle', () {
    test(
        'one drag, one step of the history; a reset gives the content its '
        'own height back', () {
      final provider = _provider('hero', {'title': 'Portada'});
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'hero');
      expect(fields.heightRange, (min: 200.0, max: 1600.0));
      // A minimum reaches well past any content: a taller product grid can
      // still be made taller (2026-12-10).
      expect(
        _fields(_provider('products', const {}), 'products').heightRange,
        (min: 250.0, max: 3000.0),
      );

      final lease = fields.beginHeight()!;
      expect(fields.commitHeight(lease, 520), isTrue);
      expect(_data(provider)['blockHeight'], 520);
      expect(provider.canUndo, isTrue);

      expect(fields.commitHeight(fields.beginHeight()!, null), isTrue);
      expect(_data(provider)['blockHeight'], isNull);
      provider.undo();
      expect(_data(provider)['blockHeight'], 520);
    });

    test('the words of a hero and of a video grow with its height, one step',
        () {
      for (final type in ['hero', 'videoBanner']) {
        final provider = _provider(type, {'title': 'Portada'});
        addTearDown(provider.dispose);
        final fields = _fields(provider, type);
        expect(
          fields.commitHeight(fields.beginHeight()!, 520, words: 1.304),
          isTrue,
        );
        expect(_data(provider)['blockHeight'], 520);
        expect(_data(provider)['contentScale'], 1.3);
        provider.undo();
        expect(_data(provider)['blockHeight'], isNull);
        expect(_data(provider)['contentScale'], isNull);
        provider.redo();
        // Its own height back: its words, their size.
        expect(fields.commitHeight(fields.beginHeight()!, null), isTrue);
        expect(_data(provider)['blockHeight'], isNull);
        expect(_data(provider)['contentScale'], isNull);
      }
      // A page drawn before the words grew sends only the height.
      final older = _provider('hero', {'title': 'Portada', 'contentScale': .8});
      addTearDown(older.dispose);
      final fields = _fields(older, 'hero');
      expect(fields.commitHeight(fields.beginHeight()!, 520), isTrue);
      expect(_data(older)['contentScale'], .8);
      // And a slide show is composed at its height: nothing else is written.
      final car = _provider('carousel', {
        'slides': [
          {'title': 'Una'},
        ],
      });
      addTearDown(car.dispose);
      final slides = _fields(car, 'carousel');
      expect(
        slides.commitHeight(slides.beginHeight()!, 520, words: 1.3),
        isTrue,
      );
      expect(_data(car)['contentScale'], isNull);
    });

    test('a block whose content owns its height has no handle', () {
      final provider = _provider('text', {'text': 'Un párrafo'});
      addTearDown(provider.dispose);
      expect(_fields(provider, 'text').beginHeight(), isNull);
    });

    test('a draft changed during the drag is not overwritten', () {
      final provider = _provider('hero', {'title': 'Portada'});
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'hero');
      final lease = fields.beginHeight()!;
      provider.updateBlockData('b1', 'title', 'Desde el panel');
      expect(fields.commitHeight(lease, 520), isFalse);
      expect(_data(provider)['blockHeight'], isNull);
    });

    test('the page\'s messages for it', () {
      final commit = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftHeight',
        ['b1', 'commit', 520],
      )! as WebsiteHtmlDraftHeight;
      expect(commit.step, WebsiteHtmlDraftHeightStep.commit);
      expect(commit.value, 520);
      expect(commit.words, isNull);
      expect(
        (WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftHeight',
          ['b1', 'commit', 520, 1.3],
        )! as WebsiteHtmlDraftHeight)
            .words,
        1.3,
      );
      for (final words in [0, -1, 40, double.nan, '1.3']) {
        expect(
          (WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftHeight',
            ['b1', 'commit', 520, words],
          )! as WebsiteHtmlDraftHeight)
              .words,
          isNull,
        );
      }
      expect(
        (WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftHeight',
          ['b1', 'reset', null],
        )! as WebsiteHtmlDraftHeight)
            .step,
        WebsiteHtmlDraftHeightStep.reset,
      );
      for (final value in [null, -5, double.nan, '520']) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftHeight',
            ['b1', 'commit', value],
          ),
          isNull,
          reason: '$value',
        );
      }
    });
  });

  test('a padding is offered only where it shows', () {
    // Measured 2026-12-10 in the store: a ribbon, a collage and the route
    // drew the same with a padding as without one.
    bool padded(String type, Map<String, dynamic> data) {
      final provider = _provider(type, data);
      addTearDown(provider.dispose);
      return _fields(provider, type).hasPadding;
    }

    expect(padded('gallery', const {}), isTrue);
    expect(padded('gallery', const {'layout': 'ribbon'}), isFalse);
    expect(padded('gallery', const {'layout': 'collage'}), isFalse);
    expect(padded('route', const {}), isFalse);
    expect(padded('canvas', const {}), isFalse);
    expect(padded('faq', const {}), isTrue);
  });

  group('the picked block\'s padding and the space after it, from the page',
      () {
    const top = WebsiteBlockSurfaceFields.paddingTop;
    const bottom = WebsiteBlockSurfaceFields.paddingBottom;
    // The shared sides, where the panel keeps them: `style`, or
    // `surfaceStyle` for a block that has no style map of its own.
    Map<String, dynamic> style(WebsiteEditModeProvider provider) =>
        WebsiteBlockSurfaceFields.baseMap(_data(provider));

    test(
        'a side dragged in the page is the panel\'s field: one step of the '
        'history, and a double click gives the family\'s back', () {
      final provider = _provider('products', {'title': 'Destacados'});
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'products');
      final state = fields.paddingState(top)!;
      expect(state.value, 48);
      expect(state.fallback, 48);
      expect(state.authored, isFalse);
      expect(state.scope, WebsiteWriteScope.shared);

      final lease = fields.beginPadding([top])!;
      expect(fields.commitPadding(lease, {top: 96}), isTrue);
      expect(style(provider)['paddingTop'], 96);
      expect(style(provider).containsKey('paddingBottom'), isFalse);
      expect(fields.paddingState(top)!.value, 96);
      expect(fields.paddingState(top)!.authored, isTrue);
      expect(fields.paddingState(bottom)!.value, 48);

      // ⌥ in the page: both sides at once, one step.
      final both = fields.beginPadding([top, bottom])!;
      expect(fields.commitPadding(both, {top: 24, bottom: 24}), isTrue);
      expect(style(provider)['paddingTop'], 24);
      expect(style(provider)['paddingBottom'], 24);

      expect(fields.resetPadding([top, bottom]), isTrue);
      expect(style(provider).containsKey('paddingTop'), isFalse);
      expect(style(provider).containsKey('paddingBottom'), isFalse);
      expect(fields.paddingState(top)!.value, 48);
      provider.undo();
      expect(style(provider)['paddingTop'], 24);
    });

    test(
        'with «Sólo teléfono» the phone gets its own side, and a double click '
        'gives it what every size has', () {
      final provider = _provider('products', {
        'title': 'Destacados',
        'style': {'paddingTop': 64},
      })
        ..setDevicePreviewMode(DevicePreviewMode.mobile)
        ..reportRenderedBlockViewport('b1', WebsiteViewport.mobile);
      addTearDown(provider.dispose);
      provider.setFieldWriteScope(
        blockId: 'b1',
        propertyKey: top.key,
        policy: top.responsivePolicy,
        scope: WebsiteWriteScope.viewport,
        viewport: WebsiteViewport.mobile,
      );
      final fields = _fields(provider, 'products');
      expect(fields.paddingState(top)!.scope, WebsiteWriteScope.viewport);

      final lease = fields.beginPadding([top])!;
      expect(fields.commitPadding(lease, {top: 16}), isTrue);
      final responsive = _data(provider)['responsive'] as Map;
      expect((responsive['mobile'] as Map)['surfacePaddingTop'], 16);
      expect(style(provider)['paddingTop'], 64);
      expect(fields.paddingState(top)!.value, 16);

      expect(fields.resetPadding([top]), isTrue);
      final after = _data(provider)['responsive'];
      final mobile = after is Map ? after['mobile'] : null;
      expect(
        mobile is Map && mobile.containsKey('surfacePaddingTop'),
        isFalse,
      );
      expect(style(provider)['paddingTop'], 64);
      expect(fields.paddingState(top)!.value, 64);
      expect(fields.paddingState(top)!.scope, WebsiteWriteScope.shared);
    });

    test('a canvas and the footer have no padding to drag', () {
      for (final type in ['canvas', 'footer']) {
        final provider = _provider(type, const <String, dynamic>{});
        addTearDown(provider.dispose);
        final fields = _fields(provider, type);
        expect(fields.hasPadding, isFalse, reason: type);
        expect(fields.paddingState(top), isNull, reason: type);
        expect(fields.beginPadding([top]), isNull, reason: type);
      }
    });

    test('the space after it, as the canvas\'s spacer writes it', () {
      final provider = _provider('products', {'title': 'Destacados'});
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'products');
      final gap = fields.gapState(sectionSpacing: 36)!;
      expect(gap.value, 36);
      expect(gap.fallback, 36);
      expect(gap.authored, isFalse);

      expect(fields.commitGap(fields.beginGap()!, 500), isTrue);
      expect(_data(provider)['spacingAfter'], 200, reason: 'the bounds');
      expect(fields.gapState(sectionSpacing: 36)!.value, 200);
      expect(fields.gapState(sectionSpacing: 36)!.authored, isTrue);

      expect(fields.commitGap(fields.beginGap()!, null), isTrue);
      expect(_data(provider)['spacingAfter'], isNull);
      expect(fields.gapState(sectionSpacing: 36)!.value, 36);
    });

    test('its height there, and where a drag of its edge writes it', () {
      final provider =
          _provider('hero', {'title': 'Portada', 'blockHeight': 520});
      addTearDown(provider.dispose);
      expect(
        _fields(provider, 'hero').heightState,
        (value: 520.0, scope: WebsiteWriteScope.shared),
      );
      final auto = _provider('products', {'title': 'Destacados'});
      addTearDown(auto.dispose);
      expect(_fields(auto, 'products').heightState?.value, isNull);
      final text = _provider('text', {'text': 'Un párrafo'});
      addTearDown(text.dispose);
      expect(_fields(text, 'text').heightState, isNull);
    });

    test('the page\'s messages for them', () {
      final both = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftPadding',
        ['b1', 'commit', 'both', 96],
      )! as WebsiteHtmlDraftPadding;
      expect(both.side, WebsiteHtmlDraftPaddingSide.both);
      expect(both.step, WebsiteHtmlDraftHeightStep.commit);
      expect(both.value, 96);
      expect(
        (WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftPadding',
          ['b1', 'reset', 'top', null],
        )! as WebsiteHtmlDraftPadding)
            .step,
        WebsiteHtmlDraftHeightStep.reset,
      );
      for (final bad in [
        ['b1', 'commit', 'top', -8],
        ['b1', 'commit', 'top', 300],
        ['b1', 'commit', 'top', null],
        ['b1', 'commit', 'left', 8],
        ['b1', 'drag', 'top', 8],
        [null, 'commit', 'top', 8],
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftPadding', bad),
          isNull,
          reason: '$bad',
        );
      }
      final gap = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftGap',
        ['b1', 'commit', 36],
      )! as WebsiteHtmlDraftGap;
      expect(gap.value, 36);
      for (final value in [-4, 201, double.infinity, '36', null]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftGap',
            ['b1', 'commit', value],
          ),
          isNull,
          reason: '$value',
        );
      }
      expect(
        (WebsiteHtmlDraftMessage.fromPost(
          {'type': 'vb-draft-scroll', 'y': 640.4, 'nonce': 'n'},
        )! as WebsiteHtmlDraftScroll)
            .y,
        640,
      );
      for (final y in [-1, double.nan, '640', null]) {
        expect(
          WebsiteHtmlDraftMessage.fromPost({'type': 'vb-draft-scroll', 'y': y}),
          isNull,
          reason: '$y',
        );
      }
    });
  });

  group('the picked Text\'s width, from its sides in the page (stage 5)', () {
    test(
        'its sides are the panel\'s «Ancho máximo»: on its step and inside '
        'its range, one step of the history; a double click gives 800 back',
        () {
      final provider =
          _provider('text', {'text': 'Un párrafo', 'maxWidth': 800});
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'text');
      final state = fields.widthState!;
      expect(state.value, 800);
      expect(state.base, 800);
      expect(state.field.min, 200);
      expect(state.field.max, 1200);
      expect(state.field.step, 10);
      expect(state.field.defaultValue, 800);
      expect(state.scope, WebsiteWriteScope.shared);

      expect(fields.commitWidth(fields.beginWidth()!, 637), isTrue);
      expect(_data(provider)['maxWidth'], 640);
      expect(fields.widthState!.value, 640);
      expect(fields.commitWidth(fields.beginWidth()!, 1500), isTrue);
      expect(_data(provider)['maxWidth'], 1200, reason: 'its range');

      expect(fields.resetWidth(), isTrue);
      expect(_data(provider)['maxWidth'], 800);
      provider.undo();
      expect(_data(provider)['maxWidth'], 1200);
    });

    test('a width stored as text, or none, is the one both renderers draw', () {
      final written =
          _provider('text', {'text': 'Una guía', 'maxWidth': ' 900 '});
      addTearDown(written.dispose);
      expect(_fields(written, 'text').widthState!.value, 900);
      final wide = _provider('text', {'text': 'Una guía', 'maxWidth': 4000});
      addTearDown(wide.dispose);
      expect(_fields(wide, 'text').widthState!.value, 1200);
      // None: the text as wide as its column, not the panel's 800.
      final none = _provider('text', {'text': 'Una guía'});
      addTearDown(none.dispose);
      final state = _fields(none, 'text').widthState!;
      expect(state.value, isNull);
      expect(state.base, isNull);
    });

    test(
        'with «Sólo tablet» the tablet gets its own width, and a double click '
        'gives it what every size has', () {
      final provider = _provider('text', {'text': 'Guía', 'maxWidth': 800})
        ..setDevicePreviewMode(DevicePreviewMode.tablet)
        ..reportRenderedBlockViewport('b1', WebsiteViewport.tablet);
      addTearDown(provider.dispose);
      provider.setFieldWriteScope(
        blockId: 'b1',
        propertyKey: 'maxWidth',
        policy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        scope: WebsiteWriteScope.viewport,
        viewport: WebsiteViewport.tablet,
      );
      final fields = _fields(provider, 'text');
      expect(fields.widthState!.scope, WebsiteWriteScope.viewport);

      expect(fields.commitWidth(fields.beginWidth()!, 600), isTrue);
      expect(_data(provider)['maxWidth'], 800);
      expect(fields.widthState!.value, 600);
      expect(fields.widthState!.base, 800);

      expect(fields.resetWidth(), isTrue);
      expect(_data(provider)['maxWidth'], 800);
      expect(fields.widthState!.value, 800);
      expect(fields.widthState!.scope, WebsiteWriteScope.shared);
    });

    test('a block without one has no sides to drag', () {
      final provider = _provider('hero', {'title': 'Portada'});
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'hero');
      expect(fields.widthState, isNull);
      expect(fields.beginWidth(), isNull);
      expect(fields.resetWidth(), isFalse);
    });

    test('the page\'s messages for it', () {
      expect(websiteHtmlDraftHandlerNames, contains('vbDraftWidth'));
      final commit = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftWidth',
        ['b1', 'commit', 640],
      )! as WebsiteHtmlDraftWidth;
      expect(commit.id, 'b1');
      expect(commit.step, WebsiteHtmlDraftHeightStep.commit);
      expect(commit.value, 640);
      expect(
        (WebsiteHtmlDraftMessage.fromPost(
          {'type': 'vb-draft-width', 'id': 'b1', 'phase': 'reset'},
        )! as WebsiteHtmlDraftWidth)
            .step,
        WebsiteHtmlDraftHeightStep.reset,
      );
      for (final value in [null, 0, -10, 6000, double.nan, '640']) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftWidth',
            ['b1', 'commit', value],
          ),
          isNull,
          reason: '$value',
        );
      }
    });
  });

  group('a button of the HTML view, written as the canvas writes it', () {
    test('the page names it by its fields and says where it is', () {
      final press = WebsiteHtmlDraftMessage.fromHandler('vbDraftButton', [
        'b1',
        'plan#2',
        [0.1, 0.5, 0.2, 0.04],
      ])! as WebsiteHtmlDraftButton;
      expect(press.fields, WebsiteButtonFields.plan);
      expect(press.index, 2);
      expect(press.where?.left, 0.1);
      expect(press.where?.height, 0.04);

      final posted = WebsiteHtmlDraftMessage.fromPost({
        'type': 'vb-draft-button',
        'id': 'b1',
        'button': 'cta',
        'where': ['x', 0, 0, 0],
      })! as WebsiteHtmlDraftButton;
      expect(posted.fields, WebsiteButtonFields.cta);
      expect(posted.where, isNull);

      // A page names a button the editor knows, never a field of its own.
      for (final spec in ['title', 'plan', 'cta#1', 'actions', null]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftButton', ['b1', spec]),
          isNull,
          reason: '$spec',
        );
      }
    });

    test(
        'label, destination and look in one step of the history, the '
        'primary mirrored in actions; an empty destination stays empty', () {
      final provider = _provider('cta', {
        'title': 'Agenda',
        'buttonText': 'Escríbenos',
        'buttonLink': '',
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'cta').beginButton(
        WebsiteButtonFields.cta,
        0,
      )!;
      expect(write.value.label, 'Escríbenos');
      expect(write.value.href, '');
      expect(write.value.variant, WebsiteActionVariant.filled);
      expect(write.destinationHelp, 'Vacío, abre el WhatsApp de la tienda.');

      expect(
        write.commit(
          const WebsiteActionValue(
            label: 'Agendar',
            href: '/contacto',
            variant: WebsiteActionVariant.outline,
          ),
        ),
        isTrue,
      );
      final data = _data(provider);
      expect(data['buttonText'], 'Agendar');
      expect(data['buttonLink'], '/contacto');
      expect(data['actionVariant'], 'outline');
      expect((data['actions'] as List).single, containsPair('to', '/contacto'));
      provider.undo();
      expect(_data(provider)['buttonText'], 'Escríbenos');
    });

    test('the second button never writes over the primary', () {
      final primary = {
        'type': 'navigate',
        'label': 'Escríbenos',
        'to': '/contacto',
        'variant': 'filled',
      };
      final provider = _provider('cta', {
        'title': 'Agenda',
        'buttonText': 'Escríbenos',
        'buttonLink': '/contacto',
        'secondaryText': 'Ver mapa',
        'actions': [primary],
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'cta').beginButton(
        WebsiteButtonFields.ctaSecondary,
        0,
      )!;
      expect(write.value.label, 'Ver mapa');
      expect(write.value.href, '');
      expect(
        write.commit(
            const WebsiteActionValue(label: 'Cómo llegar', href: '/mapa')),
        isTrue,
      );
      final data = _data(provider);
      expect(data['secondaryText'], 'Cómo llegar');
      expect(data['secondaryLink'], '/mapa');
      expect(data['actions'], [primary]);
      expect(data['buttonText'], 'Escríbenos');
    });

    test('a plan\'s button, in the plan stored where the page says', () {
      final provider = _provider('pricing', {
        'title': 'Planes',
        'plans': [
          {'name': 'Básica', 'ctaText': 'Agendar', 'ctaLink': '/a'},
          {'name': 'Full', 'ctaText': 'Agendar full', 'ctaLink': '/b'},
        ],
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'pricing').beginButton(
        WebsiteButtonFields.plan,
        1,
      )!;
      expect(write.value.label, 'Agendar full');
      expect(
        write.commit(const WebsiteActionValue(label: 'Reservar', href: '/b')),
        isTrue,
      );
      final plans = _data(provider)['plans'] as List;
      expect(plans[1], containsPair('ctaText', 'Reservar'));
      expect(plans[0], containsPair('ctaText', 'Agendar'));
    });

    test(
        'nothing changed writes nothing; a draft changed meanwhile is not '
        'overwritten; a block not picked has no button to edit', () {
      final provider = _provider('hero', {
        'title': 'Portada',
        'ctaText': 'Agendar',
        'ctaLink': '/contacto',
      });
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'hero');
      final same = fields.beginButton(WebsiteButtonFields.hero, 0)!;
      // The hero's button is outlined unless the block says otherwise:
      // applying the card untouched does not change its look.
      expect(same.value.variant, WebsiteActionVariant.outline);
      expect(same.commit(same.value), isFalse);
      expect(provider.canUndo, isFalse);

      final stale = fields.beginButton(WebsiteButtonFields.hero, 0)!;
      provider.updateBlockData('b1', 'title', 'Desde el panel');
      expect(
        stale.commit(const WebsiteActionValue(label: 'Ver', href: '/')),
        isFalse,
      );
      expect(_data(provider)['ctaText'], 'Agendar');

      provider.selectBlock(null);
      expect(fields.beginButton(WebsiteButtonFields.hero, 0), isNull);
    });

    test(
        'a button of another block type is refused, even one whose label '
        'shares a key with the block', () {
      // A hero and a call to action both keep `ctaText`, but only the
      // latter mirrors its `actions` and writes `actionVariant`: a page
      // naming the call to action's button on a hero writes nothing.
      final blocks = <String, Map<String, dynamic>>{
        'hero': {'ctaText': 'Agendar', 'ctaLink': '/contacto'},
        'carousel': {
          'slides': [
            {'ctaText': 'Ver', 'ctaLink': '/'},
          ],
        },
        'cta': {'buttonText': 'Escríbenos', 'secondaryText': 'Cómo llegar'},
        'pricing': {
          'plans': [
            {'name': 'Básica', 'ctaText': 'Agendar'},
          ],
        },
        'button': {'label': 'Ver', 'link': '/productos'},
      };
      for (final MapEntry(key: type, value: data) in blocks.entries) {
        final provider = _provider(type, data);
        addTearDown(provider.dispose);
        final fields = _fields(provider, type);
        for (final spec in WebsiteButtonFields.values) {
          final write = fields.beginButton(spec, 0);
          if (spec.block.name == type) {
            expect(write, isNotNull, reason: '$type ${spec.name}');
          } else {
            expect(write, isNull, reason: '$type ${spec.name}');
          }
        }
      }
    });
  });

  group('a canvas layer clicked in the HTML view', () {
    final carousel = <String, dynamic>{
      'id': 'b1',
      'block_type': 'carousel',
      'block_data': {
        'slides': [
          {'title': 'Primera'},
          {
            'title': 'Cámaras',
            'elements': [
              {'id': 'camaras_desk_title', 'type': 'text'},
            ],
          },
        ],
      },
    };

    test('the page names the slide and the layer', () {
      final press = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftLayer',
        ['b1', 1, 'camaras_desk_title'],
      )! as WebsiteHtmlDraftLayer;
      expect(press.slide, 1);
      expect(press.layer, 'camaras_desk_title');
      final own = WebsiteHtmlDraftMessage.fromPost({
        'type': 'vb-draft-layer',
        'id': 'b1',
        'slide': -1,
        'layer': 'l1',
      })! as WebsiteHtmlDraftLayer;
      expect(own.slide, isNull);
      for (final args in [
        ['b1', -2, 'l1'],
        ['b1', 1.5, 'l1'],
        ['b1', 1, ''],
        ['b1', 1, 'a b'],
        ['b1', 1, '<x>'],
        ['b1', 1, 'x' * 121],
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftLayer', args),
          isNull,
          reason: '$args',
        );
      }
    });

    test('only a layer the slide or the canvas holds is picked', () {
      expect(
        websiteHtmlDraftLayerPlace(
          carousel,
          const WebsiteHtmlDraftLayer('b1', 1, 'camaras_desk_title'),
        ),
        (slide: 1, count: 2),
      );
      for (final press in const [
        WebsiteHtmlDraftLayer('b1', 0, 'camaras_desk_title'),
        WebsiteHtmlDraftLayer('b1', 2, 'camaras_desk_title'),
        WebsiteHtmlDraftLayer('b1', null, 'camaras_desk_title'),
        WebsiteHtmlDraftLayer('b1', 1, 'otra'),
      ]) {
        expect(websiteHtmlDraftLayerPlace(carousel, press), isNull);
      }
      final canvas = <String, dynamic>{
        'id': 'c1',
        'block_type': 'canvas',
        'block_data': {
          'elements': [
            {'id': 'l1', 'type': 'shape'},
          ],
        },
      };
      expect(
        websiteHtmlDraftLayerPlace(
          canvas,
          const WebsiteHtmlDraftLayer('c1', null, 'l1'),
        ),
        (slide: null, count: 0),
      );
      expect(
        websiteHtmlDraftLayerPlace(
          canvas,
          const WebsiteHtmlDraftLayer('c1', 0, 'l1'),
        ),
        isNull,
      );
    });

    test(
        'a slide is where the list stores it, as the page and the canvas '
        'address it', () {
      // An entry that is not a slide keeps its place: the page draws the
      // third entry as slide 2, and so does the canvas's command.
      final gapped = <String, dynamic>{
        'id': 'b1',
        'block_type': 'carousel',
        'block_data': {
          'slides': [
            {'title': 'Primera'},
            7,
            {
              'elements': [
                {'id': 'l1', 'type': 'text'},
              ],
            },
          ],
        },
      };
      expect(
        websiteHtmlDraftLayerPlace(
          gapped,
          const WebsiteHtmlDraftLayer('b1', 2, 'l1'),
        ),
        (slide: 2, count: 3),
      );
      for (final slide in [0, 1, 3]) {
        expect(
          websiteHtmlDraftLayerPlace(
            gapped,
            WebsiteHtmlDraftLayer('b1', slide, 'l1'),
          ),
          isNull,
          reason: '$slide',
        );
      }
    });
  });

  group('a photo replaced in the HTML view', () {
    test('the page names it by its fields', () {
      final press = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftImage',
        ['b1', 'gallery#3'],
      )! as WebsiteHtmlDraftImage;
      expect(press.fields, WebsiteImageFields.gallery);
      expect(press.index, 3);
      for (final spec in [
        'portada',
        'imageUrl',
        'gallery',
        'about#1',
        'hero#1',
        null
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftImage', ['b1', spec]),
          isNull,
          reason: '$spec',
        );
      }
    });

    test('one step of the history, in the item stored where the page says', () {
      final provider = _provider('gallery', {
        'title': 'Galería',
        'images': [
          {'imageUrl': 'https://x/a.jpg', 'caption': 'A'},
          {'imageUrl': '', 'caption': 'B'},
        ],
      });
      addTearDown(provider.dispose);
      final write = _fields(provider, 'gallery').beginImage(
        WebsiteImageFields.gallery,
        1,
      )!;
      expect(write.url, '');
      expect(write.commit('https://x/b.jpg'),
          WebsiteInlineMutationResult.committed);
      final images = _data(provider)['images'] as List;
      expect(images[1], containsPair('imageUrl', 'https://x/b.jpg'));
      expect(images[0], containsPair('imageUrl', 'https://x/a.jpg'));
      provider.undo();
      expect(
          (_data(provider)['images'] as List)[1], containsPair('imageUrl', ''));
    });

    test(
        'the same photo writes nothing; a draft changed meanwhile is not '
        'overwritten; a block not picked has no photo to replace', () {
      final provider = _provider('about', {
        'title': 'Nosotros',
        'imageUrl': 'https://x/a.jpg',
      });
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'about');
      final same = fields.beginImage(WebsiteImageFields.about, 0)!;
      expect(same.commit('https://x/a.jpg'),
          WebsiteInlineMutationResult.unchanged);
      expect(provider.canUndo, isFalse);

      final stale = fields.beginImage(WebsiteImageFields.about, 0)!;
      provider.updateBlockData('b1', 'title', 'Desde el panel');
      expect(stale.commit('https://x/b.jpg'),
          WebsiteInlineMutationResult.rejected);
      expect(_data(provider)['imageUrl'], 'https://x/a.jpg');

      provider.selectBlock(null);
      expect(fields.beginImage(WebsiteImageFields.about, 0), isNull);
    });

    test(
        'a photo of another block type is refused, even under a key the '
        'block has', () {
      // About and services both keep `imageUrl`.
      final provider = _provider('services', {
        'title': 'Servicios',
        'imageUrl': 'https://x/a.jpg',
      });
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'services');
      expect(fields.beginImage(WebsiteImageFields.services, 0), isNotNull);
      expect(fields.beginImage(WebsiteImageFields.about, 0), isNull);
      expect(fields.beginImage(WebsiteImageFields.cta, 0), isNull);
    });
  });

  group('a photo worked where the page draws it (2026-12-10)', () {
    test(
        'each step says its token; the framing, the description and the '
        'file are read as the page sends them, nothing else', () {
      WebsiteHtmlDraftImage? read(String phase, Object? value,
              {String token = 'p.1', String spec = 'hero'}) =>
          WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftImage',
            ['b1', spec, phase, token, value],
          ) as WebsiteHtmlDraftImage?;

      final begin = read('begin', null)!;
      expect(begin.step, WebsiteHtmlDraftImageStep.begin);
      expect(begin.token, 'p.1');
      expect(begin.fields, WebsiteImageFields.hero);
      final slide = read('pick', null, spec: 'slide#2')!;
      expect(slide.fields, WebsiteImageFields.slide);
      expect(slide.index, 2);

      final framed = read('focal', {'x': 0.25, 'y': 1.4})!;
      expect(framed.focal?.x, 0.25);
      expect(framed.focal?.y, 1.0);
      for (final bad in [
        null,
        'x',
        {'x': 0.2},
        {'x': 'a', 'y': 0.1}
      ]) {
        expect(read('focal', bad), isNull, reason: '$bad');
      }

      expect(read('alt', 'Rueda trasera')?.alt, 'Rueda trasera');
      expect(read('alt', 12), isNull);
      expect(read('alt', 'x' * 501), isNull);

      final file = read('file', {
        'name': 'maza.png',
        'data': 'data:image/png;base64,iVBORw0KGgo=',
      })!;
      expect(file.file?.name, 'maza.png');
      expect(file.file?.bytes.take(4), [0x89, 0x50, 0x4e, 0x47]);
      for (final bad in [
        {'name': 'x.html', 'data': 'data:text/html;base64,PGI+'},
        {'name': '', 'data': 'data:image/png;base64,iVBORw0KGgo='},
        {'name': 'x.png', 'data': 'data:image/png;base64,***'},
        'data:image/png;base64,iVBORw0KGgo=',
      ]) {
        expect(read('file', bad), isNull, reason: '$bad');
      }

      expect(read('zoom', 2), isNull);
      expect(read('begin', null, token: 'a b'), isNull);
      // A store drawn before the session asks for the picker at once.
      final legacy = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftImage',
        ['b1', 'hero'],
      )! as WebsiteHtmlDraftImage;
      expect(legacy.step, isNull);
    });

    test(
        'the hero\'s background is a photo of its own: what it holds, its '
        'framing and its description, each one step of the history', () {
      final provider = _provider('hero', {
        'title': 'Portada',
        'imageUrl': 'https://x/a.jpg',
        'imageAltText': 'Rueda',
        'focalPointX': 0.5,
        'focalPointY': 0.5,
      });
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'hero');
      final photo = fields.photo(WebsiteImageFields.hero, 0)!;
      expect(photo.url, 'https://x/a.jpg');
      expect(photo.alt, 'Rueda');
      expect(photo.framed, isTrue);
      expect(photo.label, 'Imagen de fondo');

      expect(
        fields.commitImageFocal(WebsiteImageFields.hero, 0, 0.3, 0.712345),
        WebsiteInlineMutationResult.committed,
      );
      final framed = WebsiteResponsiveBlockProjection.project(
        type: WebsiteBlockType.hero,
        data: _data(provider),
        viewport: WebsiteViewport.desktop,
      );
      expect(framed['focalPointX'], 0.3);
      expect(framed['focalPointY'], 0.712);
      expect(_data(provider)['imageUrl'], 'https://x/a.jpg');

      expect(
        fields.commitImageAlt(WebsiteImageFields.hero, 0, '  Rueda trasera '),
        WebsiteInlineMutationResult.committed,
      );
      expect(_data(provider)['imageAltText'], 'Rueda trasera');
      expect(
        fields.commitImageAlt(WebsiteImageFields.hero, 0, 'Rueda trasera'),
        WebsiteInlineMutationResult.unchanged,
      );

      provider.undo();
      expect(_data(provider)['imageAltText'], 'Rueda');
      provider.undo();
      final back = WebsiteResponsiveBlockProjection.project(
        type: WebsiteBlockType.hero,
        data: _data(provider),
        viewport: WebsiteViewport.desktop,
      );
      expect(back['focalPointY'], 0.5);
    });

    test(
        'a slide\'s framing goes to the slide stored where the page says; '
        'a photo with no framing or description of its own refuses them', () {
      final provider = _provider('carousel', {
        'slides': [
          {'title': 'Uno', 'imageUrl': 'https://x/1.jpg'},
          {'title': 'Dos', 'imageUrl': 'https://x/2.jpg'},
        ],
      });
      addTearDown(provider.dispose);
      final fields = _fields(provider, 'carousel');
      expect(
        fields.commitImageFocal(WebsiteImageFields.slide, 1, 0.2, 0.8),
        WebsiteInlineMutationResult.committed,
      );
      final slides = WebsiteResponsiveBlockProjection.project(
        type: WebsiteBlockType.carousel,
        data: _data(provider),
        viewport: WebsiteViewport.desktop,
      )['slides'] as List;
      expect((slides[1] as Map)['focalPointX'], 0.2);
      expect((slides[0] as Map).containsKey('focalPointX'), isFalse);

      final team = _provider('team', {
        'members': [
          {'name': 'Ana', 'avatarUrl': 'https://x/a.jpg'},
        ],
      });
      addTearDown(team.dispose);
      final teamFields = _fields(team, 'team');
      expect(teamFields.photo(WebsiteImageFields.team, 0)?.framed, isFalse);
      expect(
        teamFields.commitImageFocal(WebsiteImageFields.team, 0, 0.2, 0.2),
        WebsiteInlineMutationResult.rejected,
      );
      // Another block type's photo is not this block's.
      expect(fields.photo(WebsiteImageFields.hero, 0), isNull);
      provider.selectBlock(null);
      expect(
        fields.commitImageFocal(WebsiteImageFields.slide, 1, 0.4, 0.4),
        WebsiteInlineMutationResult.rejected,
      );
    });
  });

  group('the picked block by key and by its context menu (2026-12-10)', () {
    WebsiteEditModeProvider three() => WebsiteEditModeProvider()
      ..enterEditMode(
        <Map<String, dynamic>>[
          for (final (index, id) in ['b1', 'b2', 'b3'].indexed)
            <String, dynamic>{
              'id': id,
              'block_type': 'text',
              'block_data': <String, dynamic>{'text': 'Texto $id'},
              'is_visible': true,
              'sort_order': index,
            },
        ],
        const <String, dynamic>{},
        pageId: 'page-a',
        pageSlug: '/inicio',
      )
      ..selectBlock('b2');
    List<String> ids(WebsiteEditModeProvider provider) =>
        [for (final block in provider.blocks) block['id'].toString()];

    test('the arrows pick the one above or below, Esc lets it go', () {
      final provider = three();
      addTearDown(provider.dispose);
      expect(websiteHtmlDraftAct(provider, 'b2', 'previous'), isTrue);
      expect(provider.selectedBlockId, 'b1');
      expect(websiteHtmlDraftAct(provider, 'b1', 'previous'), isTrue);
      expect(provider.selectedBlockId, 'b1');
      websiteHtmlDraftAct(provider, 'b1', 'next');
      websiteHtmlDraftAct(provider, 'b2', 'next');
      expect(provider.selectedBlockId, 'b3');
      expect(websiteHtmlDraftAct(provider, 'b3', 'unpick'), isTrue);
      expect(provider.selectedBlockId, isNull);
    });

    test(
        'moving, duplicating and pasting are steps of the history, undone '
        'and redone by key', () {
      final provider = three();
      addTearDown(provider.dispose);
      websiteHtmlDraftAct(provider, 'b2', 'down');
      expect(ids(provider), ['b1', 'b3', 'b2']);
      websiteHtmlDraftAct(provider, 'b2', 'undo');
      expect(ids(provider), ['b1', 'b2', 'b3']);
      websiteHtmlDraftAct(provider, 'b2', 'redo');
      expect(ids(provider), ['b1', 'b3', 'b2']);
      websiteHtmlDraftAct(provider, 'b2', 'undo');

      websiteHtmlDraftAct(provider, 'b2', 'duplicate');
      expect(provider.blocks.length, 4);
      websiteHtmlDraftAct(provider, 'b2', 'undo');
      expect(provider.blocks.length, 3);

      // Nothing copied: nothing pasted.
      provider.selectBlock('b2');
      websiteHtmlDraftAct(provider, 'b2', 'paste');
      expect(provider.blocks.length, 3);
      // The copy belongs to the editor session of this identity (whose
      // adoption notifies after a frame).
      TestWidgetsFlutterBinding.ensureInitialized();
      provider.adoptEditorEntryLease(
        provider.editorEntryLeaseGeneration,
        const WebsiteEditorCapabilitySnapshot(
          identity: 'owner-a',
          activeTenantId: 'tenant-a',
          storefrontTenantId: 'tenant-a',
          hasAuthority: true,
        ),
      );
      provider.copyBlockToClipboard('b1', label: 'Texto');
      expect(provider.hasSectionClipboard, isTrue);
      websiteHtmlDraftAct(provider, 'b2', 'paste');
      expect(provider.blocks.length, 4);
      expect(provider.blocks[2]['block_data'], {'text': 'Texto b1'});
    });

    test(
        'a block that is not the one picked does nothing; what asks first '
        'is not done here', () {
      final provider = three();
      addTearDown(provider.dispose);
      expect(websiteHtmlDraftAct(provider, 'b3', 'duplicate'), isFalse);
      expect(provider.blocks.length, 3);
      for (final action in ['delete', 'copy', 'insert-after', 'zoom']) {
        expect(websiteHtmlDraftAct(provider, 'b2', action), isFalse);
      }
      expect(provider.blocks.length, 3);
    });
  });

  group('a card of a list worked where the page draws it (2026-12-10)', () {
    WebsiteEditModeProvider faq() => _provider('faq', <String, dynamic>{
          'title': 'Preguntas',
          'items': [
            for (final q in ['A', 'B', 'C'])
              <String, dynamic>{'question': q, 'answer': 'R $q'},
          ],
        });
    List<String> questions(WebsiteEditModeProvider provider) => [
          for (final item in _data(provider)['items'] as List)
            (item as Map)['question'].toString(),
        ];
    WebsiteRepeaterMutationResult act(
      WebsiteEditModeProvider provider,
      String list,
      int index,
      WebsiteHtmlDraftItemAction action, {
      int? to,
      bool? before,
    }) =>
        websiteHtmlDraftItem(
          provider,
          WebsiteHtmlDraftItem('b1', list, index, action, 't.1',
              to: to, before: before),
        );

    test('the page says the list, the card, what is done and where', () {
      final move = WebsiteHtmlDraftMessage.fromHandler('vbDraftItem', [
        'b1',
        'items#0',
        'move',
        'lq.i1',
        {'index': 1, 'side': 'after'},
      ])! as WebsiteHtmlDraftItem;
      expect(move.list, 'items');
      expect(move.index, 0);
      expect(move.action, WebsiteHtmlDraftItemAction.move);
      expect(move.to, 1);
      expect(move.before, isFalse);
      expect(move.token, 'lq.i1');
      final duplicate = WebsiteHtmlDraftMessage.fromPost({
        'type': 'vb-draft-item',
        'id': 'b1',
        'item': 'categories#2',
        'action': 'duplicate',
        'token': 'lq.i2',
        'to': null,
      })! as WebsiteHtmlDraftItem;
      expect(duplicate.list, 'categories');
      expect(duplicate.index, 2);
      expect(duplicate.to, isNull);
      for (final (item, action, token, to)
          in <(String, String, String, Object?)>[
        ('items', 'duplicate', 't.1', null),
        ('#1', 'duplicate', 't.1', null),
        ('items#-1', 'delete', 't.1', null),
        ('items#x', 'delete', 't.1', null),
        ('a b#1', 'delete', 't.1', null),
        ('items.x#1', 'delete', 't.1', null),
        ('items#1', 'erase', 't.1', null),
        ('items#1', 'add', '<x>', null),
        ('items#1', 'move', 't.1', null),
        ('items#1', 'move', 't.1', {'index': 0, 'side': 'inside'}),
        ('items#1', 'move', 't.1', {'index': 0.5, 'side': 'before'}),
        ('items#1', 'move', 't.1', {'index': -1, 'side': 'before'}),
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftItem',
            ['b1', item, action, token, to],
          ),
          isNull,
          reason: '$item $action $token $to',
        );
      }
    });

    test(
        'moved, duplicated, deleted or added after: one step of the history '
        'each, where the page showed it', () {
      final provider = faq();
      addTearDown(provider.dispose);
      // Dragged below the second («A → 2.º»).
      expect(
        act(provider, 'items', 0, WebsiteHtmlDraftItemAction.move,
                to: 1, before: false)
            .changed,
        isTrue,
      );
      expect(questions(provider), ['B', 'A', 'C']);
      provider.undo();
      expect(questions(provider), ['A', 'B', 'C']);
      // Dragged above the first («C → 1.º»).
      act(provider, 'items', 2, WebsiteHtmlDraftItemAction.move,
          to: 0, before: true);
      expect(questions(provider), ['C', 'A', 'B']);
      provider.undo();

      act(provider, 'items', 1, WebsiteHtmlDraftItemAction.duplicate);
      expect(questions(provider), ['A', 'B', 'B', 'C']);
      provider.undo();
      act(provider, 'items', 0, WebsiteHtmlDraftItemAction.delete);
      expect(questions(provider), ['B', 'C']);
      provider.undo();
      // «+» after the first: a new question there, with its defaults.
      act(provider, 'items', 0, WebsiteHtmlDraftItemAction.add);
      expect(questions(provider), ['A', 'Nueva pregunta', 'B', 'C']);
      expect(
        (_data(provider)['items'] as List)[1],
        {'question': 'Nueva pregunta', 'answer': 'Respuesta detallada'},
      );
      provider.undo();
      expect(questions(provider), ['A', 'B', 'C']);
    });

    test(
        'within the list\'s limits; nothing for a block not picked, a list '
        'its schema lacks or a card that is not there', () {
      final provider = faq();
      addTearDown(provider.dispose);
      for (final refused in [
        () => act(provider, 'images', 0, WebsiteHtmlDraftItemAction.delete),
        () => act(provider, 'items', 3, WebsiteHtmlDraftItemAction.delete),
        () => act(provider, 'items', 0, WebsiteHtmlDraftItemAction.move,
            to: 7, before: true),
        () => act(provider, 'items', 0, WebsiteHtmlDraftItemAction.move),
      ]) {
        expect(refused(), WebsiteRepeaterMutationResult.rejected);
      }
      provider.selectBlock(null);
      expect(
        act(provider, 'items', 0, WebsiteHtmlDraftItemAction.delete),
        WebsiteRepeaterMutationResult.rejected,
      );
      expect(questions(provider), ['A', 'B', 'C']);

      // At most four outings and at least one.
      final routes = _provider('route', <String, dynamic>{
        'routes': [
          for (final from in ['Viña', 'Reñaca', 'Quilpué', 'Concón'])
            <String, dynamic>{'label': 'Desde $from'},
        ],
      });
      addTearDown(routes.dispose);
      for (final action in [
        WebsiteHtmlDraftItemAction.duplicate,
        WebsiteHtmlDraftItemAction.add,
      ]) {
        expect(
          act(routes, 'routes', 0, action),
          WebsiteRepeaterMutationResult.rejected,
        );
      }
      final one = _provider('categoryGrid', <String, dynamic>{
        'categories': [
          <String, dynamic>{'title': 'Bicicletas'},
        ],
      });
      addTearDown(one.dispose);
      expect(
        act(one, 'categories', 0, WebsiteHtmlDraftItemAction.delete),
        WebsiteRepeaterMutationResult.rejected,
      );
    });

    test('every list the page marks is a list the editor works', () {
      // `data-edit-item` of the store's drawing (its first collection key),
      // by block type: the store's test checks the page side.
      const marked = {
        WebsiteBlockType.stats: 'metrics',
        WebsiteBlockType.services: 'services',
        WebsiteBlockType.pricing: 'plans',
        WebsiteBlockType.testimonials: 'testimonials',
        WebsiteBlockType.gallery: 'images',
        WebsiteBlockType.team: 'members',
        WebsiteBlockType.faq: 'items',
        WebsiteBlockType.features: 'features',
        WebsiteBlockType.categoryGrid: 'categories',
      };
      for (final MapEntry(key: type, value: list) in marked.entries) {
        final defaults = websiteBaseBlockDefinitions[type]!.defaultData;
        final data = Map<String, dynamic>.from(defaults);
        // Testimonials start empty: one card to work on.
        if (data[list] is! List || (data[list] as List).isEmpty) {
          data[list] = [
            <String, dynamic>{'title': 'Uno'},
          ];
        }
        final provider = _provider(type.name, data);
        addTearDown(provider.dispose);
        final before = (_data(provider)[list] as List).length;
        expect(
          act(provider, list, 0, WebsiteHtmlDraftItemAction.duplicate).changed,
          isTrue,
          reason: type.name,
        );
        expect((_data(provider)[list] as List).length, before + 1,
            reason: type.name);
      }
    });
  });

  group('the picked block\'s «Fondo» and «Posición» on the page (2026-12-10)',
      () {
    WebsiteHtmlDraftValue press(
      WebsiteHtmlDraftValueField field,
      Object value, {
      String? list,
      int? index,
    }) =>
        WebsiteHtmlDraftValue('b1', field, value, 't.1',
            list: list, index: index);

    test('the page says the menu, the value and, for a slide, which', () {
      final veil = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftValue',
        ['b1', 'veil', 0.42, 'lq.v1', 'slides#2'],
      )! as WebsiteHtmlDraftValue;
      expect(veil.field, WebsiteHtmlDraftValueField.veil);
      expect(veil.value, 0.42);
      expect(veil.list, 'slides');
      expect(veil.index, 2);
      final tone = WebsiteHtmlDraftMessage.fromPost({
        'type': 'vb-draft-value',
        'id': 'b1',
        'field': 'tone',
        'value': 'dark',
        'token': 'lq.v2',
        'item': null,
      })! as WebsiteHtmlDraftValue;
      expect(tone.field, WebsiteHtmlDraftValueField.tone);
      expect(tone.value, 'dark');
      expect(tone.list, isNull);
      for (final (field, value, token, item)
          in <(String, Object?, String, String?)>[
        ('color', 'dark', 't.1', null),
        ('veil', 1.5, 't.1', null),
        ('veil', '0.5', 't.1', null),
        ('tone', 'Dark', 't.1', null),
        ('position', 'top_left', 't.1', null),
        ('tone', 'dark', '<x>', null),
        ('veil', 0.5, 't.1', 'slides'),
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftValue',
            ['b1', field, value, token, item],
          ),
          isNull,
          reason: '$field $value $token $item',
        );
      }
    });

    test('a section\'s tone, one step of the history, only one of its own', () {
      final provider = _provider('faq', <String, dynamic>{
        'title': 'Preguntas',
        'tone': 'band',
      });
      addTearDown(provider.dispose);
      expect(
        websiteHtmlDraftValue(
            provider, press(WebsiteHtmlDraftValueField.tone, 'dark')),
        WebsiteInlineMutationResult.committed,
      );
      expect(_data(provider)['tone'], 'dark');
      provider.undo();
      expect(_data(provider)['tone'], 'band');
      expect(
        websiteHtmlDraftValue(
            provider, press(WebsiteHtmlDraftValueField.tone, 'brand')),
        WebsiteInlineMutationResult.rejected,
      );
      // A section has no position to give its words.
      expect(
        websiteHtmlDraftValue(
            provider, press(WebsiteHtmlDraftValueField.position, 'top-left')),
        WebsiteInlineMutationResult.rejected,
      );
      provider.selectBlock(null);
      expect(
        websiteHtmlDraftValue(
            provider, press(WebsiteHtmlDraftValueField.tone, 'dark')),
        WebsiteInlineMutationResult.rejected,
      );
      expect(_data(provider)['tone'], 'band');
    });

    test(
        'a layer turns on and lands on its slider\'s step; a slide\'s is its '
        'own', () {
      final hero = _provider('hero', <String, dynamic>{
        'title': 'Portada',
        'overlayOpacity': 0.5,
        'showOverlay': false,
      });
      addTearDown(hero.dispose);
      expect(
        websiteHtmlDraftValue(
                hero, press(WebsiteHtmlDraftValueField.veil, 0.87))
            .changed,
        isTrue,
      );
      expect(_data(hero)['overlayOpacity'], 0.9);
      expect(_data(hero)['showOverlay'], isTrue);
      // Both in one step.
      hero.undo();
      expect(_data(hero)['overlayOpacity'], 0.5);
      expect(_data(hero)['showOverlay'], isFalse);

      final carousel = _provider('carousel', <String, dynamic>{
        'slides': [
          for (final title in ['Uno', 'Dos'])
            <String, dynamic>{'title': title, 'overlayOpacity': 0.55},
        ],
      });
      addTearDown(carousel.dispose);
      websiteHtmlDraftValue(
        carousel,
        press(WebsiteHtmlDraftValueField.veil, 0.33, list: 'slides', index: 1),
      );
      final slides = _data(carousel)['slides'] as List;
      expect((slides[1] as Map)['overlayOpacity'], 0.35);
      expect((slides[1] as Map)['showOverlay'], isTrue);
      expect((slides[0] as Map)['overlayOpacity'], 0.55);
      expect(
        websiteHtmlDraftValue(
          carousel,
          press(WebsiteHtmlDraftValueField.veil, 0.3, list: 'slides', index: 7),
        ),
        WebsiteInlineMutationResult.rejected,
      );
    });

    test('where a hero\'s words sit: both axes in one step', () {
      final provider = _provider('hero', <String, dynamic>{
        'title': 'Portada',
        'alignment': 'center',
      });
      addTearDown(provider.dispose);
      websiteHtmlDraftValue(
          provider, press(WebsiteHtmlDraftValueField.position, 'top-left'));
      expect(_data(provider)['alignment'], 'left');
      expect(_data(provider)['verticalAlignment'], 'top');
      provider.undo();
      expect(_data(provider)['alignment'], 'center');
      expect(_data(provider).containsKey('verticalAlignment'), isFalse);
      for (final value in ['middle-left', 'top', 'top-left-right']) {
        expect(
          websiteHtmlDraftValue(
              provider, press(WebsiteHtmlDraftValueField.position, value)),
          WebsiteInlineMutationResult.rejected,
          reason: value,
        );
      }
    });

    test('what each menu offers, from the panel\'s own fields', () {
      final faq = _provider('faq', <String, dynamic>{'tone': 'band'});
      addTearDown(faq.dispose);
      final faqMenus = websiteHtmlDraftMenus(faq, _fields(faq, 'faq'));
      final fondo = faqMenus['fondo']! as Map;
      expect(
        [for (final tone in fondo['tones'] as List) (tone as Map)['label']],
        ['Claro', 'Gris', 'Oscuro'],
      );
      expect(
        [for (final tone in fondo['tones'] as List) (tone as Map)['color']],
        everyElement(startsWith('rgb(')),
      );
      expect(fondo['tone'], 'band');
      expect(faqMenus.containsKey('position'), isFalse);

      final hero = _provider('hero', <String, dynamic>{
        'overlayOpacity': 0.5,
        'showOverlay': false,
        'alignment': 'left',
      });
      addTearDown(hero.dispose);
      final heroMenus = websiteHtmlDraftMenus(hero, _fields(hero, 'hero'));
      expect((heroMenus['fondo']! as Map)['photo'], 'hero');
      expect(
        (heroMenus['fondo']! as Map)['veil'],
        {'value': 0.5, 'off': true, 'step': 0.1, 'only': null},
      );
      expect(heroMenus['position'], {'x': 'left', 'y': 'center', 'only': null});

      final text = _provider('text', <String, dynamic>{'text': 'Hola'});
      addTearDown(text.dispose);
      expect(websiteHtmlDraftMenus(text, _fields(text, 'text')), isEmpty);
    });
  });

  group('a canvas layer dragged in the HTML view', () {
    test('the page says the layer, the step and its new place or size', () {
      final move = WebsiteHtmlDraftMessage.fromHandler('vbDraftLayerDrag', [
        'b1',
        2,
        'camaras_desk_title',
        'commit',
        'move',
        {'x': 96, 'y': 128.5},
      ])! as WebsiteHtmlDraftLayerDrag;
      expect(move.slide, 2);
      expect(move.mode, WebsiteHtmlDraftLayerDragMode.move);
      expect(move.step, WebsiteHtmlDraftLayerDragStep.commit);
      expect(move.values, {'x': 96.0, 'y': 128.5});

      final resize = WebsiteHtmlDraftMessage.fromPost({
        'type': 'vb-draft-layer-drag',
        'id': 'c1',
        'slide': -1,
        'layer': 'l1',
        'phase': 'begin',
        'mode': 'resize',
      })! as WebsiteHtmlDraftLayerDrag;
      expect(resize.slide, isNull);
      expect(resize.mode, WebsiteHtmlDraftLayerDragMode.resize);
      expect(resize.values, isNull);
    });

    test('a commit writes only its keys, as finite numbers in range', () {
      for (final values in [
        null,
        {'x': 1},
        {'x': 1, 'y': 2, 'w': 3},
        {'w': 10, 'h': 10},
        {'x': -30000, 'y': 0},
        {'x': double.infinity, 'y': 0},
        {'x': 30000, 'y': 0},
        {'x': '10', 'y': 0},
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftLayerDrag', [
            'b1',
            0,
            'l1',
            'commit',
            'move',
            values,
          ]),
          isNull,
          reason: '$values',
        );
      }
      expect(
        WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftLayerDrag',
          ['b1', 0, 'l1', 'begin', 'crop', null],
        ),
        isNull,
      );
      // A size is never empty; a place may bleed past the left or top edge
      // (the host refuses it where the document keeps layers inside).
      for (final size in [
        {'w': 0, 'h': 40},
        {'w': 120, 'h': -8},
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftLayerDrag', [
            'b1',
            0,
            'l1',
            'commit',
            'resize',
            size,
          ]),
          isNull,
          reason: '$size',
        );
      }
      // A turned layer's size moves its place too; a turn is within ±180°.
      final turnedSize = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftLayerDrag',
        [
          'b1',
          0,
          'l1',
          'commit',
          'resize',
          {'x': 70, 'y': 110, 'w': 640, 'h': 96},
        ],
      )! as WebsiteHtmlDraftLayerDrag;
      expect(turnedSize.values, {'x': 70.0, 'y': 110.0, 'w': 640.0, 'h': 96.0});
      final turn = WebsiteHtmlDraftMessage.fromHandler('vbDraftLayerDrag', [
        'b1',
        0,
        'l1',
        'commit',
        'rotate',
        {'rotation': -45},
      ])! as WebsiteHtmlDraftLayerDrag;
      expect(turn.mode, WebsiteHtmlDraftLayerDragMode.rotate);
      expect(turn.values, {'rotation': -45.0});
      for (final (mode, values) in [
        ('rotate', {'rotation': 200}),
        ('rotate', {'rotation': 10, 'x': 1}),
        ('rotate', {'x': 1, 'y': 1}),
        ('resize', {'x': 1, 'y': 1, 'w': 10}),
        ('resize', {'rotation': 10}),
        ('move', {'rotation': 10}),
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler(
            'vbDraftLayerDrag',
            ['b1', 0, 'l1', 'commit', mode, values],
          ),
          isNull,
          reason: '$mode $values',
        );
      }
      final bleed = WebsiteHtmlDraftMessage.fromHandler('vbDraftLayerDrag', [
        'b1',
        0,
        'l1',
        'commit',
        'move',
        {'x': -24, 'y': 0},
      ])! as WebsiteHtmlDraftLayerDrag;
      expect(bleed.values, {'x': -24.0, 'y': 0.0});
    });
  });

  group('a key on the picked canvas layer of the HTML view', () {
    WebsiteEditModeProvider campaign() {
      final provider = _provider('carousel', {
        'slides': [
          {'title': 'Primera'},
          {
            'title': 'Cámaras',
            'elements': [
              {
                'id': 'l1',
                'type': 'text',
                'text': 'CÁMARAS',
                'x': 80,
                'y': 120
              },
              {'id': 'l2', 'type': 'shape', 'x': 80, 'y': 230},
            ],
          },
        ],
      });
      provider.selectCanvasElement('b1', 'l1', slideIndex: 1, slideCount: 2);
      return provider;
    }

    List<Object?> layers(WebsiteEditModeProvider provider) => [
          for (final layer in ((_data(provider)['slides'] as List)[1]
              as Map)['elements'] as List)
            (layer as Map)['id'],
        ];

    test('the page names the layer and what to do with it', () {
      final remove = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftLayerCommand',
        ['b1', 1, 'l1', 'remove'],
      )! as WebsiteHtmlDraftLayerCommand;
      expect(remove.slide, 1);
      expect(remove.layer, 'l1');
      expect(remove.command, WebsiteHtmlDraftLayerCommandKind.remove);
      final duplicate = WebsiteHtmlDraftMessage.fromPost({
        'type': 'vb-draft-layer-command',
        'id': 'c1',
        'slide': -1,
        'layer': 'l1',
        'command': 'duplicate',
      })! as WebsiteHtmlDraftLayerCommand;
      expect(duplicate.slide, isNull);
      expect(duplicate.command, WebsiteHtmlDraftLayerCommandKind.duplicate);
      // Another photo, which the editor asks for: nothing to write yet.
      final photo = WebsiteHtmlDraftMessage.fromHandler(
        'vbDraftLayerCommand',
        ['b1', 1, 'l1', 'photo'],
      )! as WebsiteHtmlDraftLayerCommand;
      expect(photo.command, WebsiteHtmlDraftLayerCommandKind.photo);
      final provider = campaign();
      addTearDown(provider.dispose);
      expect(websiteHtmlDraftLayerCommand(provider, photo), isFalse);
      expect(provider.canUndo, isFalse);
      for (final args in [
        ['b1', 1, 'l1', 'delete'],
        ['b1', 1, 'l1', null],
        ['b1', 1, 'a b', 'remove'],
        ['b1', -2, 'l1', 'remove'],
      ]) {
        expect(
          WebsiteHtmlDraftMessage.fromHandler('vbDraftLayerCommand', args),
          isNull,
          reason: '$args',
        );
      }
    });

    test('Delete removes the picked layer, one step of the history', () {
      final provider = campaign();
      addTearDown(provider.dispose);
      expect(
        websiteHtmlDraftLayerCommand(
          provider,
          const WebsiteHtmlDraftLayerCommand(
            'b1',
            1,
            'l1',
            WebsiteHtmlDraftLayerCommandKind.remove,
          ),
        ),
        isTrue,
      );
      expect(layers(provider), ['l2']);
      expect(provider.selectedCanvasLayerTarget, isNull);
      provider.undo();
      expect(layers(provider), ['l1', 'l2']);
    });

    test('⌘D duplicates the picked layer and picks the copy', () {
      final provider = campaign();
      addTearDown(provider.dispose);
      expect(
        websiteHtmlDraftLayerCommand(
          provider,
          const WebsiteHtmlDraftLayerCommand(
            'b1',
            1,
            'l1',
            WebsiteHtmlDraftLayerCommandKind.duplicate,
          ),
        ),
        isTrue,
      );
      final ids = layers(provider);
      expect(ids, hasLength(3));
      final copy = provider.selectedCanvasLayerTarget!;
      expect(copy.layerId, isNot('l1'));
      expect(ids, contains(copy.layerId));
      expect(copy.document.slideIndex, 1);
    });

    test('only the layer picked in the panel, of the picked block', () {
      final provider = campaign();
      addTearDown(provider.dispose);
      for (final press in const [
        WebsiteHtmlDraftLayerCommand(
          'b1',
          1,
          'l2',
          WebsiteHtmlDraftLayerCommandKind.remove,
        ),
        WebsiteHtmlDraftLayerCommand(
          'b1',
          0,
          'l1',
          WebsiteHtmlDraftLayerCommandKind.remove,
        ),
        WebsiteHtmlDraftLayerCommand(
          'b2',
          1,
          'l1',
          WebsiteHtmlDraftLayerCommandKind.duplicate,
        ),
      ]) {
        expect(websiteHtmlDraftLayerCommand(provider, press), isFalse);
      }
      provider.selectBlock(null);
      expect(
        websiteHtmlDraftLayerCommand(
          provider,
          const WebsiteHtmlDraftLayerCommand(
            'b1',
            1,
            'l1',
            WebsiteHtmlDraftLayerCommandKind.remove,
          ),
        ),
        isFalse,
      );
      expect(layers(provider), ['l1', 'l2']);
    });
  });

  test('a redraw opens where the operator was, on the slides picked', () {
    const html = '<html><body><main>x</main><script>draft()</script></body>'
        '</html>';
    expect(
      websiteHtmlDraftOpenedAt(html, scrollY: 640, slides: {'b1': 2}),
      '<html><body><main>x</main><script>draft()</script>'
      '<script>window.vbDraftSlides&&vbDraftSlides({"b1":2},true);'
      'scrollTo(0,640);</script></body></html>',
    );
    expect(websiteHtmlDraftOpenedAt(html, scrollY: 0, slides: {}), html);
    expect(
      websiteHtmlDraftOpenedAt('<p>sin cuerpo</p>', scrollY: 9, slides: null),
      '<p>sin cuerpo</p>',
    );
  });

  test('every message the page sends has its handler in the editor', () {
    // The page's script names each message it sends; on the desktop a name
    // the web view does not register is a message the editor never hears
    // (Delete and ⌘D were lost that way, Codex 2026-10-07).
    final script = File(
      'services/storefront_html/lib/src/editor_draft_view.dart',
    ).readAsStringSync();
    final sent = {
      for (final match in RegExp(r"send\('(\w+)'").allMatches(script))
        match.group(1)!,
    };
    expect(sent, isNotEmpty);
    expect(websiteHtmlDraftHandlerNames.toSet(), containsAll(sent));
  });

  test('a commit is of the gesture admitted when the drag began', () {
    WebsiteCanvasManipulationSession session(
      WebsiteCanvasManipulationMode mode,
    ) =>
        WebsiteCanvasManipulationSession(
          target: const WebsiteCanvasLayerTarget(
            document: WebsiteCanvasDocumentTarget(blockId: 'b1', slideIndex: 2),
            layerId: 'l1',
          ),
          mode: mode,
          viewport: WebsiteViewport.desktop,
          generation: 1,
        );
    WebsiteHtmlDraftLayerDrag commit(String mode, Map<String, Object> values,
            {String layer = 'l1'}) =>
        WebsiteHtmlDraftMessage.fromHandler(
          'vbDraftLayerDrag',
          ['b1', 2, layer, 'commit', mode, values],
        )! as WebsiteHtmlDraftLayerDrag;
    final move = session(WebsiteCanvasManipulationMode.move);
    final kept = <String, dynamic>{};
    final bleeds = <String, dynamic>{'constrainElementsToSafeArea': false};
    expect(
      websiteHtmlDraftCommitFits(move, kept, commit('move', {'x': 8, 'y': 0})),
      isTrue,
    );
    // Begun as a move, it cannot end as a turn or a resize.
    expect(
      websiteHtmlDraftCommitFits(
          move, kept, commit('rotate', {'rotation': 30})),
      isFalse,
    );
    expect(
      websiteHtmlDraftCommitFits(
          move, kept, commit('resize', {'w': 80, 'h': 40})),
      isFalse,
    );
    expect(
      websiteHtmlDraftCommitFits(
          move, kept, commit('move', {'x': 8, 'y': 0}, layer: 'l2')),
      isFalse,
    );
    // Past the left edge only where the document lets layers bleed.
    expect(
      websiteHtmlDraftCommitFits(move, kept, commit('move', {'x': -4, 'y': 0})),
      isFalse,
    );
    expect(
      websiteHtmlDraftCommitFits(
          move, bleeds, commit('move', {'x': -4, 'y': 0})),
      isTrue,
    );
    // A turn's negative degrees are not a place.
    expect(
      websiteHtmlDraftCommitFits(
        session(WebsiteCanvasManipulationMode.rotate),
        kept,
        commit('rotate', {'rotation': -30}),
      ),
      isTrue,
    );
  });

  // Dragging from «Agregar» over the page landed nowhere since the page
  // became the editor's (2026-12-10): the page answers where it would land.
  group('what is dragged from «Agregar» lands where the page says', () {
    test('a section, on a seam', () {
      final after = WebsiteHtmlDraftLanding.parse('{"seam":["b2","after"]}')
          as WebsiteHtmlDraftSeam;
      expect((after.anchor, after.after), ('b2', true));
      expect(after.indexIn(['b1', 'b2', 'b3']), 2);
      const before = WebsiteHtmlDraftSeam('b2', after: false);
      expect(before.indexIn(['b1', 'b2', 'b3']), 1);
      // The section it was shown beside is gone: at the end.
      expect(before.indexIn(['b1']), 1);
    });

    test('a layer, on a point of a composition', () {
      final slide = WebsiteHtmlDraftLanding.parse('{"layer":["b1",2,577,-4]}')
          as WebsiteHtmlDraftPoint;
      expect((slide.id, slide.slide, slide.x, slide.y), ('b1', 2, 577.0, -4.0));
      final own = WebsiteHtmlDraftLanding.parse('{"layer":["b1",null,10,20]}')
          as WebsiteHtmlDraftPoint;
      expect(own.slide, isNull);
    });

    test('anything else lands nowhere', () {
      for (final answer in [
        null,
        '',
        12,
        'b1',
        '[]',
        '{}',
        '{"seam":["b2"]}',
        '{"seam":["","after"]}',
        '{"seam":["b2","inside"]}',
        '{"layer":["b1",-1,0,0]}',
        '{"layer":["b1",1.5,0,0]}',
        '{"layer":["b1",0,"x",0]}',
      ]) {
        expect(WebsiteHtmlDraftLanding.parse(answer), isNull,
            reason: '$answer');
      }
    });
  });
}
