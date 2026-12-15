import 'package:flutter/foundation.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_definition.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measure.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_heading.dart';
import 'package:vinabike_public_core/modules/website/models/website_part_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_product_page_template.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_texts.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';

import '../models/website_action.dart';
import '../models/website_catalog_canvas.dart';
import '../models/website_page_models.dart';
import '../models/website_product_canvas.dart';
import '../providers/website_edit_mode_provider.dart';
import '../widgets/website_inline_field_binding.dart';
import 'website_site_measure_binding.dart';

/// A page of the catalog as the editor changes it: what its draft holds
/// ([value]) and the look it is drawn with ([look]). A category's look is
/// the template's, one for all of them, unless it has its own.
class WebsiteCatalogEditing {
  const WebsiteCatalogEditing(
    this.provider, {
    required this.saved,
    this.template,
  });

  /// The page on the canvas, while it is [ownerId]'s.
  static WebsiteCatalogEditing? onCanvas(
    WebsiteEditModeProvider provider,
    String ownerId,
  ) {
    final canvas = provider.catalogCanvas;
    return canvas == null || canvas.ownerId != ownerId
        ? null
        : WebsiteCatalogEditing.of(provider, canvas);
  }

  /// The page the [canvas] describes.
  WebsiteCatalogEditing.of(
    this.provider,
    WebsiteCatalogCanvasContext canvas,
  )   : saved = canvas.saved,
        template = canvas.collection
            ? canvas.template ?? WebsiteCatalogPresentation.categoryTemplate()
            : null;

  final WebsiteEditModeProvider provider;

  /// The page as saved and, on a category's, the template as saved.
  final WebsiteCatalogPresentation saved;
  final WebsiteCatalogPresentation? template;

  WebsiteCatalogPresentation get value =>
      provider.effectiveCatalogPresentation(saved);

  /// Whether its look is the one of every category.
  bool get followsTemplate => template != null && !value.ownLook;

  WebsiteCatalogPresentation get look => followsTemplate
      ? provider.effectiveCatalogPresentation(template!)
      : value;

  void stage(WebsiteCatalogPresentation next) =>
      provider.stageCatalogPresentation(next, saved: saved);

  void stageLook(WebsiteCatalogPresentation next) =>
      provider.stageCatalogPresentation(
        next,
        saved: followsTemplate ? template! : saved,
      );
}

/// A part of the site that is not a block — a section of a page of the
/// catalog, or of the product page, the heading of a page, the site's
/// header or its footer — as the editor's draft holds it: its texts are
/// written and formatted, and its sizes changed, as a block's are, on the
/// page or in the panel.
sealed class WebsitePartEditing {
  const WebsitePartEditing();

  /// The part [selectionId], while it is on the canvas.
  static WebsitePartEditing? of(
    WebsiteEditModeProvider provider,
    String? selectionId,
  ) {
    if (WebsiteCatalogSectionTarget.parse(selectionId) case final target?) {
      final page = provider.isCatalogSectionAvailable(target)
          ? WebsiteCatalogEditing.onCanvas(provider, target.ownerId)
          : null;
      return page == null
          ? null
          : WebsiteCatalogPartEditing(
              page,
              target,
              noun: provider.catalogCanvas?.noun,
            );
    }
    if (WebsiteSitePart.of(selectionId) case final site?) {
      return WebsiteSitePartEditing(provider, site);
    }
    if (WebsitePageHeading.parse(selectionId) case final heading?) {
      final page = provider.canvasPage;
      return page == null || heading != provider.pageHeading
          ? null
          : WebsitePageHeadingEditing(provider, heading, page);
    }
    final target = WebsiteProductSectionTarget.parse(selectionId);
    return target == null || provider.productCanvas == null
        ? null
        : WebsiteProductPartEditing(provider, target);
  }

  WebsiteEditModeProvider get provider;

  /// The part, as the selection carries it and as the panel calls it.
  String get selectionId;
  String get label;

  /// What each of its texts is called.
  Map<WebsitePartText, String> get names;

  /// The words the draft holds of [text]; none where it is drawn with
  /// others (a category's name, the design's own).
  String wordsOf(WebsitePartText text);

  /// The letters its texts are drawn with.
  WebsiteTextLetters get letters;

  Map<String, dynamic> lettersOf(WebsitePartText text) =>
      letters[text.name] ?? const {};

  /// The pages those letters are of, when they are more than this one
  /// («todas las categorías»).
  String? get lettersOfAll => null;

  /// Whether [words] may be its [text].
  bool takes(WebsitePartText text, String words) => true;

  /// Changes the draft's words of [text], its letters, or both.
  void write(
    WebsitePartText text, {
    String? words,
    Map<String, Object?>? letters,
  });

  /// The part, as its sizes know it; `null` for one that has none.
  WebsitePagePart? get part;

  /// The sizes of it a person changes.
  List<WebsiteBlockFieldSchema> get measures => switch (part) {
        final part? => websitePartMeasures(part),
        null => const [],
      };

  /// What the draft holds of its sizes.
  WebsitePartSizes get sizes;

  /// The one of [field], where it is not the design's.
  double? sizeOf(WebsiteBlockFieldSchema field) =>
      websiteBlockMeasureValue(field, sizes);

  /// What the design has of it.
  double designOf(WebsiteBlockFieldSchema field) =>
      (field.defaultValue! as num).toDouble();

  /// Changes the draft's, inside its range; `null` takes it back to the
  /// design's.
  void resize(WebsiteBlockFieldSchema field, double? value) => writeSizes(
        websitePartSizesWith(
          sizes,
          field.key,
          value
              ?.clamp(field.min!.toDouble(), field.max!.toDouble())
              .roundToDouble(),
        ),
      );

  void writeSizes(WebsitePartSizes next);

  /// Its button, for one that has it.
  WebsiteActionValue? get action => null;

  /// Changes the draft's.
  void writeAction(WebsiteActionValue next) {}

  /// Its button worked where it is drawn; `null` where it has none.
  WebsitePartButtonWrite? beginButton() => switch (action) {
        final action? => WebsitePartButtonWrite._(this, action),
        null => null,
      };

  /// The text a page calls [name] written where it is drawn, with the words
  /// [drawn] there.
  WebsitePartTextWrite? begin(String name, {String? drawn}) =>
      _beginText(name, drawn);

  WebsitePartTextWrite? _beginText(String name, String? drawn) {
    final text = WebsitePartText.of(name);
    if (text == null || !names.containsKey(text)) return null;
    final held = wordsOf(text);
    return WebsitePartTextWrite._(
      this,
      text,
      held: held,
      text: held.trim().isEmpty ? (drawn ?? '').trim() : held,
      formatting: Map<String, Object?>.of(lettersOf(text)),
    );
  }
}

/// A section of a page of the catalog.
final class WebsiteCatalogPartEditing extends WebsitePartEditing {
  const WebsiteCatalogPartEditing(this.page, this.target, {this.noun});

  final WebsiteCatalogEditing page;
  final WebsiteCatalogSectionTarget target;

  /// What the page lists («servicios»).
  final String? noun;

  @override
  WebsiteEditModeProvider get provider => page.provider;

  @override
  String get selectionId => target.selectionId;

  @override
  String get label =>
      noun == null ? target.labelFor() : target.labelFor(noun: noun!);

  @override
  Map<WebsitePartText, String> get names => switch (target.section) {
        WebsiteCatalogSection.hero => const {
            WebsitePartText.heroEyebrow: 'Etiqueta sobre el título',
            WebsitePartText.heroTitle: 'Título',
            WebsitePartText.heroDescription: 'Texto bajo el título',
          },
        WebsiteCatalogSection.closing => const {
            WebsitePartText.closingTitle: 'Título',
            WebsitePartText.closingText: 'Texto',
          },
        WebsiteCatalogSection.guide => const {
            WebsitePartText.guideTitle: 'Título',
          },
        _ => const {},
      };

  @override
  String wordsOf(WebsitePartText text) {
    final value = page.value;
    return switch (text) {
      WebsitePartText.heroEyebrow => value.heroEyebrow,
      WebsitePartText.heroTitle => value.heroTitle,
      WebsitePartText.heroDescription => value.heroDescription,
      WebsitePartText.closingTitle => value.closingTitle,
      WebsitePartText.closingText => value.closingText,
      WebsitePartText.guideTitle => value.guide.title,
      _ => '',
    };
  }

  static WebsiteCatalogPresentation _worded(
    WebsiteCatalogPresentation value,
    WebsitePartText text,
    String words,
  ) =>
      switch (text) {
        WebsitePartText.heroEyebrow => value.copyWith(heroEyebrow: words),
        WebsitePartText.heroTitle => value.copyWith(heroTitle: words),
        WebsitePartText.heroDescription =>
          value.copyWith(heroDescription: words),
        WebsitePartText.closingTitle => value.copyWith(closingTitle: words),
        WebsitePartText.closingText => value.copyWith(closingText: words),
        WebsitePartText.guideTitle =>
          value.copyWith(guide: value.guide.copyWith(title: words)),
        _ => value,
      };

  @override
  WebsitePagePart? get part => switch (target.section) {
        WebsiteCatalogSection.hero => page.template == null
            ? WebsitePagePart.servicesHero
            : WebsitePagePart.categoryHero,
        WebsiteCatalogSection.closing => WebsitePagePart.servicesClosing,
        WebsiteCatalogSection.guide => WebsitePagePart.categoryGuide,
        WebsiteCatalogSection.list =>
          page.template == null && page.value.isPriceList
              ? null
              : WebsitePagePart.catalogList,
        _ => null,
      };

  @override
  WebsitePartSizes get sizes => page.look.sizes;

  @override
  WebsiteActionValue? get action => switch (part) {
        WebsitePagePart.servicesHero => page.value.heroAction,
        WebsitePagePart.servicesClosing => page.value.closingAction,
        _ => null,
      };

  @override
  void writeAction(WebsiteActionValue next) {
    switch (part) {
      case WebsitePagePart.servicesHero:
        page.stage(page.value.copyWith(heroAction: next));
      case WebsitePagePart.servicesClosing:
        page.stage(page.value.copyWith(closingAction: next));
      default:
    }
  }

  /// (A portada is as tall as the size chosen for it.)
  @override
  double designOf(WebsiteBlockFieldSchema field) =>
      field.key == websiteCategoryHeroHeight
          ? page.look.heroSize.portadaHeight
          : super.designOf(field);

  @override
  void writeSizes(WebsitePartSizes next) =>
      page.stageLook(page.look.copyWith(sizes: next));

  @override
  WebsiteTextLetters get letters => page.look.letters;

  @override
  String? get lettersOfAll =>
      page.followsTemplate ? 'todas las categorías' : null;

  @override
  void write(
    WebsitePartText text, {
    String? words,
    Map<String, Object?>? letters,
  }) {
    // A page that has its own look is written once.
    final own = letters == null || page.followsTemplate ? null : letters;
    if (words != null || own != null) {
      var next = page.value;
      if (words != null) next = _worded(next, text, words);
      if (own != null) {
        next = next.copyWith(
          letters: websiteTextLettersWith(next.letters, text.name, own),
        );
      }
      page.stage(next);
    }
    if (letters != null && own == null) {
      final look = page.look;
      page.stageLook(
        look.copyWith(
          letters: websiteTextLettersWith(look.letters, text.name, letters),
        ),
      );
    }
  }
}

/// A section of the product page, the same on every product's.
final class WebsiteProductPartEditing extends WebsitePartEditing {
  const WebsiteProductPartEditing(this.provider, this.target);

  @override
  final WebsiteEditModeProvider provider;
  final WebsiteProductSectionTarget target;

  @override
  String get selectionId => target.selectionId;

  @override
  String get label => target.section.label;

  @override
  Map<WebsitePartText, String> get names => switch (target.section) {
        WebsiteProductPageSection.buy => const {
            WebsitePartText.taxNote: 'Nota bajo el precio',
            WebsitePartText.sizeGuideTitle: 'Guía de tallas',
            WebsitePartText.sizeGuideNote: 'Nota de las medidas',
          },
        WebsiteProductPageSection.sheet => const {
            WebsitePartText.sheetTitle: 'Título de la sección',
            WebsitePartText.helpTitle: 'Pregunta',
            WebsitePartText.helpText: 'Texto',
          },
        WebsiteProductPageSection.fits => const {
            WebsitePartText.fitsTitle: 'Título',
          },
        WebsiteProductPageSection.related => const {
            WebsitePartText.relatedTitle: 'Título',
          },
      };

  @override
  String wordsOf(WebsitePartText text) {
    final value = provider.effectiveProductPageTemplate;
    return switch (text) {
      WebsitePartText.taxNote => value.taxNote,
      WebsitePartText.sizeGuideTitle => value.sizeGuideTitle,
      WebsitePartText.sizeGuideNote => value.sizeGuideNote,
      WebsitePartText.sheetTitle => value.sheetTitle,
      WebsitePartText.helpTitle => value.helpTitle,
      WebsitePartText.helpText => value.helpText,
      WebsitePartText.fitsTitle => value.fitsTitle,
      WebsitePartText.relatedTitle => value.relatedTitle,
      _ => '',
    };
  }

  static WebsiteProductPageTemplate _worded(
    WebsiteProductPageTemplate value,
    WebsitePartText text,
    String words,
  ) =>
      switch (text) {
        WebsitePartText.taxNote => value.copyWith(taxNote: words),
        WebsitePartText.sizeGuideTitle => value.copyWith(sizeGuideTitle: words),
        WebsitePartText.sizeGuideNote => value.copyWith(sizeGuideNote: words),
        WebsitePartText.sheetTitle => value.copyWith(sheetTitle: words),
        WebsitePartText.helpTitle => value.copyWith(helpTitle: words),
        WebsitePartText.helpText => value.copyWith(helpText: words),
        WebsitePartText.fitsTitle => value.copyWith(fitsTitle: words),
        WebsitePartText.relatedTitle => value.copyWith(relatedTitle: words),
        _ => value,
      };

  @override
  WebsitePagePart? get part => switch (target.section) {
        WebsiteProductPageSection.buy => WebsitePagePart.productBuy,
        WebsiteProductPageSection.sheet => WebsitePagePart.productSheet,
        _ => null,
      };

  @override
  WebsitePartSizes get sizes => provider.effectiveProductPageTemplate.sizes;

  @override
  void writeSizes(WebsitePartSizes next) => provider.stageProductPageTemplate(
        provider.effectiveProductPageTemplate.copyWith(sizes: next),
      );

  @override
  WebsiteTextLetters get letters =>
      provider.effectiveProductPageTemplate.letters;

  @override
  void write(
    WebsitePartText text, {
    String? words,
    Map<String, Object?>? letters,
  }) {
    var next = provider.effectiveProductPageTemplate;
    if (words != null) next = _worded(next, text, words);
    if (letters != null) {
      next = next.copyWith(
        letters: websiteTextLettersWith(next.letters, text.name, letters),
      );
    }
    provider.stageProductPageTemplate(next);
  }
}

/// The heading of the page on the canvas: what it says is the page's, how
/// it looks is the same on every page of its kind.
final class WebsitePageHeadingEditing extends WebsitePartEditing {
  const WebsitePageHeadingEditing(this.provider, this.heading, this.page);

  @override
  final WebsiteEditModeProvider provider;
  final WebsitePageHeading heading;

  /// The page as the base has it.
  final WebsitePage page;

  @override
  String get selectionId => heading.selectionId;

  @override
  String get label => WebsitePageHeading.label;

  @override
  Map<WebsitePartText, String> get names => const {
        WebsitePartText.pageTitle: 'Título',
        WebsitePartText.pageLead: 'Texto bajo el título',
      };

  /// What the base calls each of them.
  static const _columns = {
    WebsitePartText.pageTitle: 'title',
    WebsitePartText.pageLead: 'meta_description',
  };

  Map<String, String> get _saved => {
        'title': page.title,
        'meta_description': page.metaDescription ?? '',
      };

  @override
  String wordsOf(WebsitePartText text) => switch (_columns[text]) {
        final column? =>
          provider.pageWords(page.slug, column, saved: _saved[column]),
        null => '',
      };

  /// A page without a name is not one.
  @override
  bool takes(WebsitePartText text, String words) =>
      text != WebsitePartText.pageTitle || words.trim().isNotEmpty;

  WebsitePageHeadingLook get _look => WebsitePageHeadingLook.decode(
        provider.getEffectiveSiteSetting(heading.settingKey, ''),
      );

  void _stage(WebsitePageHeadingLook next) =>
      provider.stageSiteSetting(heading.settingKey, next.encode());

  @override
  WebsiteTextLetters get letters => _look.letters;

  @override
  String? get lettersOfAll => switch (heading) {
        WebsitePageHeading.info => 'todas las páginas de información',
        WebsitePageHeading.guide => 'todas las guías',
        WebsitePageHeading.guides || WebsitePageHeading.contact => null,
      };

  @override
  WebsitePagePart get part => heading.part;

  @override
  WebsitePartSizes get sizes => _look.sizes;

  @override
  void writeSizes(WebsitePartSizes next) => _stage(_look.copyWith(sizes: next));

  @override
  void write(
    WebsitePartText text, {
    String? words,
    Map<String, Object?>? letters,
  }) {
    final column = _columns[text];
    if (column == null) return;
    provider.asOneStep(() {
      if (words != null && takes(text, words)) {
        provider.updatePage(page.slug, {column: words}, saved: _saved);
      }
      if (letters != null) {
        final look = _look;
        _stage(
          look.copyWith(
            letters: websiteTextLettersWith(look.letters, text.name, letters),
          ),
        );
      }
    });
  }
}

/// The site's header or its footer, the same on every page. Its texts are
/// settings of the site or what its menus say; those that share a name (the
/// links of the footer) share their letters.
final class WebsiteSitePartEditing extends WebsitePartEditing {
  const WebsiteSitePartEditing(this.provider, this.site)
      : _place = null,
        _drawn = '';

  const WebsiteSitePartEditing._at(
    this.provider,
    this.site,
    WebsiteSiteTextPlace place,
    String drawn,
  )   : _place = place,
        _drawn = drawn;

  @override
  final WebsiteEditModeProvider provider;
  final WebsiteSitePart site;

  /// Where the text being written is kept, and what it said.
  final WebsiteSiteTextPlace? _place;
  final String _drawn;

  @override
  String get selectionId => site.id;

  @override
  String get label => switch (site) {
        WebsiteSitePart.header => 'Encabezado',
        WebsiteSitePart.footer => 'Pie de página',
      };

  @override
  Map<WebsitePartText, String> get names => switch (site) {
        WebsiteSitePart.header => const {
            WebsitePartText.menuLink: 'Enlace del menú',
            WebsitePartText.loginLabel: 'Entrada a la cuenta',
            WebsitePartText.topBanner: 'Franja de aviso',
          },
        WebsiteSitePart.footer => const {
            WebsitePartText.footAbout: 'Texto bajo el logo',
            WebsitePartText.footTitle: 'Título',
            WebsitePartText.footLink: 'Enlace',
            WebsitePartText.footContact: 'Contacto',
            WebsitePartText.footPayments: 'Medios de pago',
            WebsitePartText.footLegal: 'Última línea',
          },
      };

  String _setting(String key) => switch (site) {
        WebsiteSitePart.header => provider.getEffectiveHeaderSetting(key, ''),
        WebsiteSitePart.footer => provider.getEffectiveFooterSetting(key, ''),
      };

  void _set(Map<String, String> values) => switch (site) {
        WebsiteSitePart.header => provider.updateHeaderSettings(values),
        WebsiteSitePart.footer => provider.updateFooterSettings(values),
      };

  static const _legal = 'footer_legal';

  String get _store => _setting('store_name');

  @override
  String wordsOf(WebsitePartText text) {
    final place = _place;
    if (place == null) return '';
    if (place.inMenu) return provider.menuLabel(place.key) ?? '';
    final held = _setting(place.key);
    return place.key == _legal && held.trim().isNotEmpty
        ? websiteFooterLegal(held, year: DateTime.now().year, store: _store)
        : held;
  }

  /// An entry of a menu says something.
  @override
  bool takes(WebsitePartText text, String words) =>
      !(_place?.inMenu ?? false) || words.trim().isNotEmpty;

  @override
  WebsiteTextLetters get letters => websiteSiteLetters(site, _setting);

  @override
  WebsitePagePart? get part => null;

  @override
  List<WebsiteBlockFieldSchema> get measures => websiteSitePartFields(site);

  @override
  WebsitePartSizes get sizes => const {};

  @override
  double? sizeOf(WebsiteBlockFieldSchema field) =>
      WebsiteSiteMeasureBinding.read(provider, site, field);

  @override
  void resize(WebsiteBlockFieldSchema field, double? value) =>
      WebsiteSiteMeasureBinding.write(provider, site, field, value);

  @override
  void writeSizes(WebsitePartSizes next) {}

  /// The text of it kept at [place], which says [drawn].
  WebsiteSitePartEditing at(WebsiteSiteTextPlace place, {String drawn = ''}) =>
      WebsiteSitePartEditing._at(provider, site, place, drawn);

  @override
  WebsitePartTextWrite? begin(String name, {String? drawn}) =>
      switch (WebsiteSiteTextPlace.of(name)) {
        final place? =>
          at(place, drawn: (drawn ?? '').trim())._beginText(name, drawn),
        null => null,
      };

  @override
  void write(
    WebsitePartText text, {
    String? words,
    Map<String, Object?>? letters,
  }) {
    provider.asOneStep(() {
      if (words != null && takes(text, words)) _say(words);
      if (letters != null) {
        _set({
          websiteSiteLettersKey(site): websiteSiteLettersSetting(
            websiteTextLettersWith(this.letters, text.name, letters),
          ),
        });
      }
    });
  }

  void _say(String words) {
    final place = _place;
    if (place == null) return;
    if (place.inMenu) {
      provider.updateMenuLabel(place.key, words, drawn: _drawn);
      return;
    }
    _set({
      place.key: place.key == _legal
          ? websiteFooterLegalSetting(
              words,
              year: DateTime.now().year,
              store: _store,
            )
          : words,
    });
  }
}

/// The button of a [WebsitePartEditing] being worked where it is drawn.
class WebsitePartButtonWrite implements WebsiteButtonWrite {
  const WebsitePartButtonWrite._(this._part, this.value);

  final WebsitePartEditing _part;

  @override
  final WebsiteActionValue value;

  @override
  bool commit(WebsiteActionValue action) {
    // (A button with no words or that leads nowhere is none: it is taken
    // away in the panel.)
    if (action.sameAs(value) ||
        action.label.trim().isEmpty ||
        action.href.trim().isEmpty ||
        !(_part.action?.sameAs(value) ?? false)) {
      return false;
    }
    _part.writeAction(action);
    return true;
  }
}

/// A text of a [WebsitePartEditing] being written, or formatted, where it is
/// drawn. Words left as they are drawn are not written: a category's title
/// is still its name, and the design's own are still the design's.
class WebsitePartTextWrite extends WebsiteTextWrite {
  const WebsitePartTextWrite._(
    this._part,
    this._of, {
    required String held,
    required this.text,
    required this.formatting,
  }) : _held = held;

  final WebsitePartEditing _part;
  final WebsitePartText _of;

  /// The words the draft held when the writing began.
  final String _held;

  @override
  final String text;

  @override
  final Map<String, Object?> formatting;

  @override
  bool commit(String value, {Map<String, Object?>? formatting}) {
    if (_part.wordsOf(_of) != _held ||
        !mapEquals<String, Object?>(_part.lettersOf(_of), this.formatting)) {
      return false;
    }
    final said = _of.hasLines
        ? value.trim()
        : value.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();
    final words = said == text.trim() ? null : said;
    if (words == null && formatting == null) return false;
    if (words != null && !_part.takes(_of, words)) return false;
    _part.write(_of, words: words, letters: formatting);
    return true;
  }

  @override
  void cancel() {}
}
