import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_catalog_canvas.dart';
import 'package:vinabike_erp/modules/website/models/website_page_models.dart';
import 'package:vinabike_erp/modules/website/models/website_product_canvas.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/services/website_part_editing.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_button_look.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_heading.dart';
import 'package:vinabike_public_core/modules/website/models/website_part_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';

/// What a page draws that is not a block — a page of the catalog, the
/// product page, the heading of a page, the site's header and footer — is
/// written, formatted and sized as a block is (owner, 2026-12-10: «toda implementación, recuadro o elemento
/// del website debe ser ajustable»).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  WebsiteEditModeProvider editor() {
    final provider = WebsiteEditModeProvider()
      ..enterEditMode(const [], <String, dynamic>{});
    addTearDown(provider.dispose);
    return provider;
  }

  final services =
      WebsiteCatalogPresentation.catalogRoot(WebsiteCatalogRoot.services)
          .copyWith(
    layout: WebsiteCatalogLayout.priceList,
    heroTitle: 'Servicios del taller',
  );

  WebsitePartEditing onServices(
    WebsiteEditModeProvider provider,
    WebsiteCatalogSection section,
  ) {
    provider.publishCatalogCanvas(
      WebsiteCatalogCanvasContext(
        saved: services,
        rootLabel: 'Servicios',
        noun: 'servicios',
        itemCount: 4,
        groupCount: 1,
        planCount: 0,
        categories: const [],
        offersPriceList: true,
      ),
      publisher: 'page',
    );
    return WebsitePartEditing.of(
      provider,
      WebsiteCatalogSectionTarget(services.ownerId, section).selectionId,
    )!;
  }

  WebsitePartEditing onCategory(
    WebsiteEditModeProvider provider,
    WebsiteCatalogSection section, {
    bool ownLook = false,
  }) {
    final saved = WebsiteCatalogPresentation(
      categoryId: 'camaras',
      slug: 'camaras',
      ownLook: ownLook,
    );
    provider.publishCatalogCanvas(
      WebsiteCatalogCanvasContext(
        saved: saved,
        rootLabel: 'Cámaras',
        noun: 'productos',
        itemCount: 17,
        groupCount: 0,
        planCount: 0,
        categories: const [],
        collection: true,
        template: WebsiteCatalogPresentation.categoryTemplate(),
      ),
      publisher: 'page',
    );
    return WebsitePartEditing.of(
      provider,
      WebsiteCatalogSectionTarget('camaras', section).selectionId,
    )!;
  }

  WebsitePartEditing onProduct(
    WebsiteEditModeProvider provider,
    WebsiteProductPageSection section,
  ) {
    provider.publishProductCanvas(
      const WebsiteProductCanvasContext(
        productName: 'Cámara aro 29',
        technical: true,
        highlightCount: 0,
        relatedCount: 4,
        hasPromises: false,
        service: false,
      ),
      publisher: 'page',
    );
    return WebsitePartEditing.of(
      provider,
      WebsiteProductSectionTarget(section).selectionId,
    )!;
  }

  WebsitePage page(
    String slug, {
    String title = 'Sobre Nosotros',
    String? description = 'Quiénes somos.',
    PageTemplate template = PageTemplate.defaultTemplate,
  }) =>
      WebsitePage(
        id: 'page-$slug',
        tenantId: 't',
        slug: slug,
        title: title,
        metaDescription: description,
        template: template,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  WebsitePartEditing onPage(
      WebsiteEditModeProvider provider, WebsitePage page) {
    provider.publishBlockCanvas(publisher: 'page', page: page);
    return WebsitePartEditing.of(provider, provider.pageHeading?.selectionId)!;
  }

  test('only a part on the canvas is edited, and only its own texts', () {
    final provider = editor();
    final hero = const WebsiteCatalogSectionTarget(
      '@catalog/services',
      WebsiteCatalogSection.hero,
    ).selectionId;
    expect(WebsitePartEditing.of(provider, hero), isNull);
    expect(WebsitePartEditing.of(provider, 'product-page:buy'), isNull);
    expect(WebsitePartEditing.of(provider, 'b1'), isNull);
    expect(WebsitePartEditing.of(provider, null), isNull);
    final part = onServices(provider, WebsiteCatalogSection.hero);
    expect(part.begin('heroTitle'), isNotNull);
    expect(part.begin('closingTitle'), isNull);
    expect(part.begin('title'), isNull);
    expect(WebsitePartEditing.of(provider, 'catalog:otra:hero'), isNull);
  });

  test('each text the site has is of one part, with its name', () {
    final provider = editor();
    final named = <WebsitePartText>[
      for (final section in [
        WebsiteCatalogSection.hero,
        WebsiteCatalogSection.closing,
      ])
        ...onServices(provider, section).names.keys,
      ...onCategory(provider, WebsiteCatalogSection.guide).names.keys,
      for (final section in WebsiteProductPageSection.values)
        ...onProduct(provider, section).names.keys,
      ...onPage(provider, page('nosotros')).names.keys,
      for (final site in WebsiteSitePart.values)
        ...WebsitePartEditing.of(provider, site.id)!.names.keys,
    ];
    expect(named.toSet(), WebsitePartText.values.toSet());
    expect(named, hasLength(WebsitePartText.values.length));
  });

  test('a text is written with its letters as one step', () {
    final provider = editor();
    final part = onServices(provider, WebsiteCatalogSection.hero);
    final write = part.begin('heroTitle', drawn: 'Servicios del taller')!;
    expect(write.text, 'Servicios del taller');
    expect(write.formatting, isEmpty);
    expect(
      write.commit(
        'Taller\n  de bicis ',
        formatting: write.formattingWith({'bold': true, 'fontSize': 60}),
      ),
      isTrue,
    );
    final drawn = provider.effectiveCatalogPresentation(services);
    expect(drawn.heroTitle, 'Taller de bicis');
    expect(drawn.letters['heroTitle'], {'bold': true, 'fontSize': 60});
    provider.undo();
    expect(
      provider
          .effectiveCatalogPresentation(services)
          .hasSamePersistedValue(services),
      isTrue,
    );
    expect(provider.canUndo, isFalse);
  });

  test('words left as they are drawn are not written', () {
    final provider = editor();
    final part = onCategory(provider, WebsiteCatalogSection.hero);
    final write = part.begin('heroTitle', drawn: 'Cámaras')!;
    expect(write.text, 'Cámaras');
    expect(write.commit('Cámaras '), isFalse);
    expect(provider.hasCatalogPresentationChanges, isFalse);
    expect(part.begin('heroTitle', drawn: 'Cámaras')!.commit('Tubos'), isTrue);
    expect(part.wordsOf(WebsitePartText.heroTitle), 'Tubos');
    // Emptied, it is drawn with the category's name again.
    expect(part.begin('heroTitle', drawn: 'Tubos')!.commit(''), isTrue);
    expect(part.wordsOf(WebsitePartText.heroTitle), '');
  });

  test('a text of lines keeps them', () {
    final provider = editor();
    final part = onServices(provider, WebsiteCatalogSection.closing);
    expect(part.begin('closingText')!.commit('Uno\nDos\n'), isTrue);
    expect(part.wordsOf(WebsitePartText.closingText), 'Uno\nDos');
  });

  test('what changed meanwhile is not written over', () {
    final provider = editor();
    final part = onServices(provider, WebsiteCatalogSection.hero);
    final write = part.begin('heroTitle')!;
    part.write(WebsitePartText.heroTitle, words: 'Otra');
    expect(write.commit('La mía'), isFalse);
    expect(part.wordsOf(WebsitePartText.heroTitle), 'Otra');
    final formatted = part.begin('heroTitle')!;
    part.write(WebsitePartText.heroTitle, letters: {'bold': true});
    expect(formatted.commit('La mía'), isFalse);
  });

  test(
      'a category takes the letters and the sizes of all of them, and its '
      'words are its own', () {
    final provider = editor();
    final part = onCategory(provider, WebsiteCatalogSection.hero);
    expect(part.lettersOfAll, 'todas las categorías');
    part.write(
      WebsitePartText.heroTitle,
      words: 'Tubos',
      letters: {'fontSize': 30.0},
    );
    final height = part.measures.single;
    // As tall as the size chosen for it, until it has one of its own.
    expect(part.sizeOf(height), isNull);
    expect(part.designOf(height), 180);
    part.resize(height, 260.4);
    expect(part.sizeOf(height), 260);

    final drafts = provider.pendingCatalogPresentations;
    expect(drafts['camaras']!.heroTitle, 'Tubos');
    expect(drafts['camaras']!.letters, isEmpty);
    expect(drafts['camaras']!.sizes, isEmpty);
    final template = drafts[websiteCategoryTemplatePresentationId]!;
    expect(template.letters['heroTitle'], {'fontSize': 30.0});
    expect(template.sizes, {'heroHeight': 260.0});
    part.resize(height, null);
    expect(part.sizeOf(height), isNull);
  });

  test('a category with its own look changes only its own', () {
    final provider = editor();
    final part = onCategory(
      provider,
      WebsiteCatalogSection.hero,
      ownLook: true,
    );
    expect(part.lettersOfAll, isNull);
    part
      ..write(WebsitePartText.heroTitle, letters: {'italic': true})
      ..resize(part.measures.single, 9000);
    final drafts = provider.pendingCatalogPresentations;
    expect(drafts.keys, ['camaras']);
    expect(drafts['camaras']!.letters['heroTitle'], {'italic': true});
    // Inside its range.
    expect(drafts['camaras']!.sizes, {'heroHeight': 700.0});
  });

  test('the button of the services is worked where it is drawn', () {
    final provider = editor();
    final part = onServices(provider, WebsiteCatalogSection.hero);
    expect(part.beginButton(), isNull);
    const button = WebsiteActionValue(label: 'Agendar', href: '/contacto');
    part.writeAction(button);
    final write = part.beginButton()!;
    expect(write.value.label, 'Agendar');
    expect(
      write.commit(
        const WebsiteActionValue(
          label: 'Pide tu hora',
          href: '/contacto',
          look: WebsiteButtonLook(fill: '#FF6600', scale: 1.2),
        ),
      ),
      isTrue,
    );
    final drawn = provider.effectiveCatalogPresentation(services).heroAction!;
    expect(drawn.label, 'Pide tu hora');
    expect(drawn.look?.fill, '#FF6600');
    // Read before that change, it is not written over it.
    expect(
      write.commit(const WebsiteActionValue(label: 'Otra', href: '/contacto')),
      isFalse,
    );
    // One that leads nowhere is none: that is the panel's to do.
    expect(
      part
          .beginButton()!
          .commit(const WebsiteActionValue(label: 'Otra', href: ' ')),
      isFalse,
    );
    expect(
      onCategory(provider, WebsiteCatalogSection.hero).beginButton(),
      isNull,
    );
  });

  test('the product page is one for all the products', () {
    final provider = editor();
    final part = onProduct(provider, WebsiteProductPageSection.sheet);
    final write = part.begin('helpTitle', drawn: '¿Le sirve a tu bicicleta?')!;
    expect(write.commit('¿Dudas?', formatting: {'bold': true}), isTrue);
    part.resize(part.measures.single, 400);
    final template = provider.effectiveProductPageTemplate;
    expect(template.helpTitle, '¿Dudas?');
    expect(template.letters['helpTitle'], {'bold': true});
    expect(template.sizes, {'helpWidth': 400.0});
    expect(part.part, WebsitePagePart.productSheet);
    expect(
      onProduct(provider, WebsiteProductPageSection.related).measures,
      isEmpty,
    );
  });

  group('the heading of a page', () {
    test('is the one of its kind, and a page of blocks alone has none', () {
      final provider = editor();
      expect(provider.pageHeading, isNull);
      void of(WebsitePage? page, WebsitePageHeading? heading) {
        provider.publishBlockCanvas(publisher: 'page', page: page);
        expect(provider.pageHeading, heading);
        for (final each in WebsitePageHeading.values) {
          expect(provider.isOnCanvas(each.selectionId), each == heading);
        }
      }

      of(page('nosotros'), WebsitePageHeading.info);
      of(page('guias'), WebsitePageHeading.guides);
      of(
        page('cadena', template: PageTemplate.blog),
        WebsitePageHeading.guide,
      );
      of(page('packs-lo-vasquez'), null);
      of(null, null);
      of(page('envios'), WebsitePageHeading.info);
      provider
        ..selectBlock(WebsitePageHeading.info.selectionId)
        ..releaseBlockCanvas('page');
      expect(provider.pageHeading, isNull);
      expect(provider.selectedBlockId, isNull);
    });

    test(
        'its words are the page\'s and its letters every page\'s of its kind, '
        'written as one step', () {
      final provider = editor();
      final part = onPage(provider, page('nosotros'));
      expect(part.lettersOfAll, 'todas las páginas de información');
      final write = part.begin('pageTitle', drawn: 'Sobre Nosotros')!;
      expect(write.text, 'Sobre Nosotros');
      expect(
        write.commit(
          'Quiénes\nsomos',
          formatting: write.formattingWith({'fontSize': 40}),
        ),
        isTrue,
      );
      expect(provider.pendingPageSeo, {
        'nosotros': {'title': 'Quiénes somos'},
      });
      expect(
        provider.pendingSiteSettings,
        {'page_heading_info': '{"letters":{"pageTitle":{"fontSize":40.0}}}'},
      );
      expect(provider.draftedPage(page('nosotros')).title, 'Quiénes somos');

      provider.undo();
      expect(provider.hasUnsavedChanges, isFalse);
      expect(part.wordsOf(WebsitePartText.pageTitle), 'Sobre Nosotros');
      expect(part.letters, isEmpty);
      expect(provider.canUndo, isFalse);
      provider.redo();
      expect(part.wordsOf(WebsitePartText.pageTitle), 'Quiénes somos');
      expect(part.lettersOf(WebsitePartText.pageTitle), {'fontSize': 40});
    });

    test('what is written back as it was leaves nothing to save', () {
      final provider = editor();
      final part = onPage(provider, page('nosotros'));
      part
        ..write(WebsitePartText.pageLead, words: 'Otra')
        ..write(WebsitePartText.pageLead, words: 'Quiénes somos.')
        ..write(WebsitePartText.pageLead, letters: {'bold': true})
        ..write(WebsitePartText.pageLead, letters: {});
      expect(provider.hasUnsavedChanges, isFalse);
    });

    test('a page without a name is not one; its text may be none', () {
      final provider = editor();
      final part = onPage(provider, page('nosotros'));
      expect(part.begin('pageTitle')!.commit('  '), isFalse);
      part.write(WebsitePartText.pageTitle, words: '');
      expect(part.wordsOf(WebsitePartText.pageTitle), 'Sobre Nosotros');
      expect(part.begin('pageLead')!.commit(''), isTrue);
      expect(part.wordsOf(WebsitePartText.pageLead), '');
      expect(provider.pendingPageSeo, {
        'nosotros': {'meta_description': ''},
      });
    });

    test('its sizes are every page\'s of its kind', () {
      final provider = editor();
      final part = onPage(provider, page('nosotros'));
      final width = part.measures.first;
      expect(part.designOf(width), 1120);
      part.resize(width, 1300);
      onPage(provider, page('envios'));
      final other = WebsitePartEditing.of(
        provider,
        WebsitePageHeading.info.selectionId,
      )!;
      expect(other.sizeOf(width), 1300);
      other.resize(width, null);
      expect(provider.hasUnsavedChanges, isFalse);
    });

    test('a save keeps what was written meanwhile', () {
      final provider = editor();
      final part = onPage(provider, page('nosotros'));
      part
        ..write(WebsitePartText.pageTitle, words: 'Uno')
        ..write(WebsitePartText.pageLead, words: 'Dos');
      final saving = {
        for (final entry in provider.pendingPageSeo.entries)
          entry.key: Map.of(entry.value),
      };
      part.write(WebsitePartText.pageLead, words: 'Tres');
      provider.acknowledgeSavedPageSeo(saving);
      expect(provider.pendingPageSeo, {
        'nosotros': {'meta_description': 'Tres'},
      });
      // The page still says what it was read with: what was saved since is
      // what it is compared with.
      expect(part.wordsOf(WebsitePartText.pageTitle), 'Uno');
      part.write(WebsitePartText.pageTitle, words: 'Sobre Nosotros');
      expect(
        provider.pendingPageSeo['nosotros']!['title'],
        'Sobre Nosotros',
      );
    });
  });

  group('the site\'s header and footer', () {
    WebsiteEditModeProvider site([Map<String, dynamic> saved = const {}]) {
      final provider = WebsiteEditModeProvider()
        ..enterEditMode(
          [
            {
              'id': 'texto',
              'block_type': 'text',
              'block_data': <String, dynamic>{'text': 'Hola'},
            },
          ],
          Map<String, dynamic>.of(saved),
        );
      addTearDown(provider.dispose);
      return provider;
    }

    test('are written where they are, each text where it is kept', () {
      final provider = site({'store_description': 'Taller'});
      final header = WebsitePartEditing.of(provider, 'header')!;
      final footer = WebsitePartEditing.of(provider, 'footer')!;
      expect(header.label, 'Encabezado');
      expect(footer.label, 'Pie de página');

      final about = footer.begin(
        'footAbout@site#store_description',
        drawn: 'Taller',
      )!;
      expect(about.text, 'Taller');
      expect(about.commit('Taller y tienda'), isTrue);
      expect(
        provider.pendingFooterSettings,
        {'store_description': 'Taller y tienda'},
      );

      final login = header.begin(
        'loginLabel@site#header_login_label',
        drawn: 'Iniciar sesión',
      )!;
      // The design's own words are nothing to write.
      expect(login.text, 'Iniciar sesión');
      expect(login.commit('Iniciar sesión'), isFalse);
      expect(provider.pendingHeaderSettings, isEmpty);

      // The year goes on changing by itself.
      final year = DateTime.now().year;
      final legal = footer.begin(
        'footLegal@site#footer_legal',
        drawn: '© $year. Todos los derechos reservados.',
      )!;
      expect(legal.commit('© $year Taller Norte'), isTrue);
      expect(
        provider.pendingFooterSettings['footer_legal'],
        '© {año} Taller Norte',
      );
      expect(
        footer.begin('footLegal@site#footer_legal')!.text,
        '© $year Taller Norte',
      );

      // A text that is not one of theirs, or that says not where it is.
      for (final name in [
        'footAbout',
        'footAbout@site#store_name',
        'footAbout@menu#',
        'pageTitle@site#store_description',
        'menuLink@menu#a1',
      ]) {
        expect(footer.begin(name), isNull, reason: name);
      }
    });

    test(
        'an entry of a menu is renamed as a step of the history, and is '
        'saved with the rest', () {
      final provider = site();
      final header = WebsitePartEditing.of(provider, 'header')!;
      final footer = WebsitePartEditing.of(provider, 'footer')!;
      expect(
        header.begin('menuLink@menu#m1', drawn: 'Bicicletas')!.commit('Bicis'),
        isTrue,
      );
      expect(
        footer.begin('footLink@menu#f1', drawn: 'Envíos')!.commit('Despachos'),
        isTrue,
      );
      expect(
        provider.draftedMenuLabels,
        {'m1': 'Bicis', 'f1': 'Despachos'},
      );
      expect(provider.pendingFooterNavLabels, provider.draftedMenuLabels);
      expect(provider.hasUnsavedChanges, isTrue);
      // An entry says something.
      final empty = footer.begin('footLink@menu#f1', drawn: 'Despachos')!;
      expect(empty.commit('  '), isFalse);

      provider.undo();
      expect(provider.draftedMenuLabels, {'m1': 'Bicis'});
      provider.undo();
      expect(provider.draftedMenuLabels, isEmpty);
      expect(provider.hasUnsavedChanges, isFalse);
      provider
        ..redo()
        ..redo();
      expect(
        provider.draftedMenuLabels,
        {'m1': 'Bicis', 'f1': 'Despachos'},
      );

      // Written back as the base has it, it is no change.
      provider.updateMenuLabel('f1', 'Envíos', drawn: 'Despachos');
      expect(provider.draftedMenuLabels, {'m1': 'Bicis'});

      // Once saved, undoing it is a change of what is saved.
      provider.acknowledgeSavedNavigationUpdate(
        navigationId: 'm1',
        navigationLabels: {'m1': 'Bicis'},
        navigationLinkTypes: const {},
        navigationLinkValues: const {},
        navigationOpenInNewTab: const {},
        navigationItems: const {},
      );
      expect(provider.hasFooterChanges, isFalse);
      provider
        ..undo()
        ..undo()
        ..undo();
      expect(provider.draftedMenuLabels, {'m1': 'Bicicletas'});
    });

    test('the texts that share a name share their letters', () {
      final provider = site();
      final footer = WebsitePartEditing.of(provider, 'footer')!;
      final write = footer.begin('footLink@menu#f1', drawn: 'Envíos')!;
      expect(
        write.commit(
          'Despachos',
          formatting: write.formattingWith({'fontSize': 20}),
        ),
        isTrue,
      );
      expect(
        provider.pendingFooterSettings,
        {'footer_letters': '{"footLink":{"fontSize":20.0}}'},
      );
      expect(
        footer.begin('footLink@menu#f2', drawn: 'Nosotros')!.formatting,
        {'fontSize': 20},
      );
      expect(footer.lettersOf(WebsitePartText.footTitle), isEmpty);
      // The words and the letters are one step.
      provider.undo();
      expect(provider.hasUnsavedChanges, isFalse);
      expect(footer.letters, isEmpty);
    });

    test('their sizes are changed as a block\'s', () {
      final provider = site();
      final footer = WebsitePartEditing.of(provider, 'footer')!;
      final width =
          footer.measures.firstWhere((field) => field.key == 'footer_width');
      expect(footer.sizeOf(width), isNull);
      expect(footer.designOf(width), 1200);
      footer.resize(width, 900);
      expect(footer.sizeOf(width), 900);
      provider.undo();
      expect(footer.sizeOf(width), isNull);
    });
  });
}
