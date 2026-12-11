import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_catalog_canvas.dart';
import 'package:vinabike_erp/modules/website/models/website_product_canvas.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/services/website_part_editing.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_button_look.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_part_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';

/// The pages that are not made of blocks — a page of the catalog, the
/// product page — are written, formatted and sized as a block is (owner,
/// 2026-12-10: «toda implementación, recuadro o elemento del website debe
/// ser ajustable»).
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
    expect(part.sharesLetters, isTrue);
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
    expect(part.sharesLetters, isFalse);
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
}
