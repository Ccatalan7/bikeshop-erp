import 'website_block_definition.dart';
import 'website_block_measures.dart';
import 'website_block_type.dart';
import 'website_responsive_authoring.dart';
import 'website_tyre_sizes.dart';

/// Canonical data contract for the Website Builder Products block.
///
/// Historical documents used `selectedProducts`, while the registry-created
/// document used `productIds`. Reading only either key made a manual collection
/// disappear depending on how the block had been created. The resolver keeps
/// both generations readable without dropping IDs; explicit selection writes
/// publish one normalized ordered list to the canonical key and its legacy
/// compatibility mirror atomically.
class WebsiteProductsBlockContract {
  const WebsiteProductsBlockContract({
    required this.title,
    required this.subtitle,
    required this.productSource,
    required this.categoryId,
    required this.productIds,
    required this.layout,
    required this.itemsPerRow,
    required this.maxProducts,
    required this.showPrice,
    required this.showSku,
    required this.showBrand,
    required this.showViewAll,
    this.showStock = false,
    this.tabs = const <WebsiteProductsTab>[],
    this.rotate = false,
    this.autoplay = false,
    this.bySize = false,
    this.sizeShown = '',
  });

  /// The most products a block shows: what a page reads ahead for all its
  /// blocks of one source (the home's featured ones).
  static const int maxProductsLimit = 16;

  static const String productIdsKey = 'productIds';
  static const String legacySelectedProductsKey = 'selectedProducts';

  final String title;
  final String subtitle;
  final String productSource;
  final String? categoryId;
  final List<String> productIds;
  final String layout;
  final int itemsPerRow;
  final int maxProducts;
  final bool showPrice;
  final bool showSku;
  final bool showBrand;
  final bool showViewAll;

  /// «En stock» beside the price (2026-10-24).
  final bool showStock;

  /// Several lists in one row, a tab each («Lo más visto», «Recién
  /// llegados», «Bicicletas»; owner, 2026-11-30: «que se vayan moviendo
  /// lateralmente para que no ocupen 2 filas verticalmente»). With two or
  /// more the block shows them instead of [productSource]; at most
  /// [tabsLimit].
  final List<WebsiteProductsTab> tabs;

  /// Each visit shows its lists in another order, the first ones more often
  /// (2026-11-30): the page the store keeps is one, the browser shuffles it.
  /// A shuffled list reads twice [maxProducts] and keeps [maxProducts].
  final bool rotate;

  /// A carousel moves on by itself, a card at a time, while it is on screen
  /// and nobody touches it (2026-11-30); never for a visitor who asks for
  /// less motion, and it can always be paused.
  final bool autoplay;

  /// The visitor picks the size printed on their tyre (its wheel, its width,
  /// the valve) and sees what of the category fits it (2026-12-31): the
  /// block reads the whole category in stock, not [maxProducts].
  final bool bySize;

  /// The size it opens with: `29 x 2.25` ([WebsiteTyreSizes.parse]).
  final String sizeShown;

  /// How many products a block that is chosen by size reads: a category of
  /// tubes or of tyres, whole.
  static const int sizePool = 100;

  /// Whether the block is chosen by size: only one that shows a category.
  bool get choosesSize =>
      bySize &&
      !hasTabs &&
      productSource == 'category' &&
      (categoryId ?? '').isNotEmpty;

  /// The size it opens with, or the most common one.
  WebsiteTyreSize get openingSize =>
      WebsiteTyreSizes.parse(sizeShown) ?? WebsiteTyreSizes.parse(defaultSize)!;

  static const String defaultSize = '29 x 2.25';

  static const int tabsLimit = 4;

  /// Whether the block shows its [tabs] (two or more) instead of its source.
  bool get hasTabs => tabs.length >= 2;

  /// The lists the block shows, in order: its [tabs], or its own source as
  /// the only one.
  List<WebsiteProductsTab> get shownLists => hasTabs
      ? tabs
      : <WebsiteProductsTab>[
          WebsiteProductsTab(
            id: 'main',
            label: title,
            productSource: productSource,
            categoryId: categoryId,
          ),
        ];

  factory WebsiteProductsBlockContract.fromData(Map<String, dynamic> data) {
    final rawSource = data['productSource']?.toString().trim();
    final productSource =
        const <String>{
          'featured',
          'category',
          'manual',
          'newest',
          'trending',
        }.contains(rawSource)
        ? rawSource!
        : 'featured';
    final rawLayout = data['layout']?.toString().trim();
    final layout = const {'carousel', 'list'}.contains(rawLayout)
        ? rawLayout!
        : 'grid';
    final rawCategoryId = data['categoryId']?.toString().trim();

    return WebsiteProductsBlockContract(
      title: data['title']?.toString() ?? 'Productos Destacados',
      subtitle: data['subtitle']?.toString() ?? '',
      productSource: productSource,
      categoryId: rawCategoryId == null || rawCategoryId.isEmpty
          ? null
          : rawCategoryId,
      productIds: resolveProductIds(data),
      layout: layout,
      itemsPerRow: _boundedInt(
        data['itemsPerRow'],
        fallback: 3,
        min: 2,
        max: 4,
      ),
      maxProducts: _boundedInt(
        data['maxProducts'],
        fallback: 8,
        min: 4,
        max: maxProductsLimit,
      ),
      showPrice: data['showPrice'] is bool ? data['showPrice'] as bool : true,
      showSku: data['showSku'] is bool ? data['showSku'] as bool : false,
      showBrand: data['showBrand'] is bool ? data['showBrand'] as bool : false,
      showViewAll: data['showViewAll'] is bool
          ? data['showViewAll'] as bool
          : true,
      showStock: data['showStock'] is bool ? data['showStock'] as bool : false,
      tabs: WebsiteProductsTab.listFrom(data['tabs']),
      rotate: data['rotate'] is bool ? data['rotate'] as bool : false,
      autoplay: data['autoplay'] is bool ? data['autoplay'] as bool : false,
      bySize: data['bySize'] is bool ? data['bySize'] as bool : false,
      sizeShown: data['sizeShown']?.toString().trim() ?? '',
    );
  }

  /// Resolves both persisted generations in stable order and without loss.
  ///
  /// Canonical IDs lead; legacy-only IDs are appended. Blank, null and
  /// duplicate representations are discarded, and numeric UUID-era payloads
  /// remain readable through their string representation.
  static List<String> resolveProductIds(Map<String, dynamic> data) {
    final result = <String>[];
    final seen = <String>{};

    void append(dynamic raw) {
      if (raw is! List) return;
      for (final value in raw) {
        if (value == null) continue;
        final id = value.toString().trim();
        if (id.isEmpty || !seen.add(id)) continue;
        result.add(id);
      }
    }

    append(data[productIdsKey]);
    append(data[legacySelectedProductsKey]);
    return List<String>.unmodifiable(result);
  }

  /// Atomic persisted representation used by the inspector selection command.
  static Map<String, dynamic> selectionWrite(Iterable<Object?> ids) {
    final normalized = resolveProductIds(<String, dynamic>{
      productIdsKey: ids.toList(growable: false),
    });
    return <String, dynamic>{
      productIdsKey: normalized,
      // Compatibility mirror for documents and clients created before the
      // registry key became canonical. It is never read as a second owner.
      legacySelectedProductsKey: normalized,
    };
  }

  String get selectionFingerprint => productIds.join('\u001f');

  static int _boundedInt(
    dynamic raw, {
    required int fallback,
    required int min,
    required int max,
  }) {
    final value = raw is num
        ? raw.toInt()
        : int.tryParse(raw?.toString() ?? '');
    return (value ?? fallback).clamp(min, max);
  }
}

/// One list of a products block shown in tabs ([WebsiteProductsBlockContract.tabs]):
/// its label and where its products come from — the most viewed
/// (`trending`, optionally of a category and its children), the newest, the
/// featured ones or a category's.
class WebsiteProductsTab {
  const WebsiteProductsTab({
    required this.id,
    required this.label,
    required this.productSource,
    this.categoryId,
  });

  /// The sources a tab can read. A hand-picked list stays the block's own.
  static const Set<String> sources = <String>{
    'trending',
    'newest',
    'featured',
    'category',
  };

  /// A stable id, so a tab keeps its place while it is renamed.
  final String id;
  final String label;

  /// `trending`, `newest`, `featured` or `category`.
  final String productSource;

  /// The category it shows (`category`), or keeps to (`trending`).
  final String? categoryId;

  /// What the tab says: its label, or its source's name without one.
  String get shownLabel {
    final written = label.trim();
    return written.isNotEmpty ? written : defaultLabel(productSource);
  }

  /// The name a source goes by in a tab.
  static String defaultLabel(String source) => switch (source) {
    'trending' => 'Lo más visto',
    'newest' => 'Recién llegados',
    'featured' => 'Destacados',
    'category' => 'Categoría',
    _ => 'Productos',
  };

  static WebsiteProductsTab? fromData(Object? raw) {
    if (raw is! Map) return null;
    final source = raw['productSource']?.toString().trim() ?? '';
    if (!sources.contains(source)) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final category = raw['categoryId']?.toString().trim() ?? '';
    return WebsiteProductsTab(
      id: id.isEmpty ? source : id,
      label: raw['label']?.toString() ?? '',
      productSource: source,
      categoryId: category.isEmpty ? null : category,
    );
  }

  /// The tabs a block keeps, in order, at most
  /// [WebsiteProductsBlockContract.tabsLimit], each id once.
  static List<WebsiteProductsTab> listFrom(Object? raw) {
    if (raw is! List) return const <WebsiteProductsTab>[];
    final seen = <String>{};
    final tabs = <WebsiteProductsTab>[];
    for (final entry in raw) {
      final tab = fromData(entry);
      if (tab == null || !seen.add(tab.id)) continue;
      tabs.add(tab);
      if (tabs.length == WebsiteProductsBlockContract.tabsLimit) break;
    }
    return List<WebsiteProductsTab>.unmodifiable(tabs);
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'label': label,
    'productSource': productSource,
    if (categoryId != null) 'categoryId': categoryId,
  };

  WebsiteProductsTab copyWith({
    String? label,
    String? productSource,
    String? categoryId,
    bool clearCategory = false,
  }) => WebsiteProductsTab(
    id: id,
    label: label ?? this.label,
    productSource: productSource ?? this.productSource,
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
  );
}

/// What the gallery's ribbon («Cinta») shows, or not. Its sizes are
/// measures (`websiteBlockDesignMeasures`).
const _ribbonOnly = (key: 'layout', values: {'ribbon'});
const _ribbonToggles = <WebsiteBlockFieldSchema>[
  WebsiteBlockFieldSchema(
    key: 'ribbonDates',
    label: 'Mostrar la fecha en la foto',
    type: WebsiteBlockFieldType.toggle,
    defaultValue: true,
    appliesWhen: _ribbonOnly,
  ),
  WebsiteBlockFieldSchema(
    key: 'ribbonLines',
    label: 'Mostrar las líneas del fondo',
    type: WebsiteBlockFieldType.toggle,
    defaultValue: true,
    appliesWhen: _ribbonOnly,
  ),
];

/// The small capitals above a section's title («Servicios», «El taller en
/// números»): what the section is about, before what it says. The section
/// blocks share it (`WebsiteSectionPalette`); empty, nothing is drawn.
const _sectionEyebrowField = WebsiteBlockFieldSchema(
  key: 'eyebrow',
  label: 'Antetítulo',
  type: WebsiteBlockFieldType.text,
  supportsFormatting: true,
  helpText: 'Palabras cortas sobre el título. Vacío, no se muestra.',
  group: 'content',
  textRole: WebsiteTextRole.caption,
  authoringSurfaces: {
    WebsiteAuthoringSurface.inline,
    WebsiteAuthoringSurface.inspector,
  },
);

/// The section's background (`WebsiteSectionTone`): the site's own, a light
/// band of the brand color or a dark one. Each section type keeps its own
/// default (`websiteSectionDefaultTone`), so these differ only in that.
const _sectionToneOptions = [
  WebsiteBlockFieldOption(value: 'light', label: 'Claro'),
  WebsiteBlockFieldOption(value: 'band', label: 'Gris'),
  WebsiteBlockFieldOption(value: 'dark', label: 'Oscuro'),
];
const _sectionToneHelp =
    'Alterna claro, gris y oscuro para separar una sección de la siguiente.';
const _sectionToneLight = WebsiteBlockFieldSchema(
  key: 'tone',
  label: 'Fondo de la sección',
  type: WebsiteBlockFieldType.select,
  defaultValue: 'light',
  options: _sectionToneOptions,
  helpText: _sectionToneHelp,
  group: 'layout',
);
const _sectionToneBand = WebsiteBlockFieldSchema(
  key: 'tone',
  label: 'Fondo de la sección',
  type: WebsiteBlockFieldType.select,
  defaultValue: 'band',
  options: _sectionToneOptions,
  helpText: _sectionToneHelp,
  group: 'layout',
);

/// The gallery's: a ribbon and a collage are on the brand's deep tone,
/// whatever it says.
const _galleryTone = WebsiteBlockFieldSchema(
  key: 'tone',
  appliesWhen: (key: 'layout', values: {'', 'masonry', 'grid'}),
  label: 'Fondo de la sección',
  type: WebsiteBlockFieldType.select,
  defaultValue: 'band',
  options: _sectionToneOptions,
  helpText: _sectionToneHelp,
  group: 'layout',
);
const _sectionToneDark = WebsiteBlockFieldSchema(
  key: 'tone',
  label: 'Fondo de la sección',
  type: WebsiteBlockFieldType.select,
  defaultValue: 'dark',
  options: _sectionToneOptions,
  helpText: _sectionToneHelp,
  group: 'layout',
);

/// Central catalogue of website block definitions used across the editor and
/// the public storefront. This enables declarative registration of block
/// metadata, default payloads, and generic field schemas for quick wins while
/// still allowing bespoke editors for complex layouts.
/// The baked-in definition of every block: its default data and its field
/// schema. The editor's registry merges the marketplace metadata over it, but
/// the schema and the default data here win (`WebsiteBlockRegistry
/// .definitionFor`), so the HTML storefront projects a block with exactly the
/// fields the editor writes. A block's fields are its own and the sizes of
/// its design (`websiteBlockDesignMeasures`).
final Map<WebsiteBlockType, WebsiteBlockDefinition>
websiteBaseBlockDefinitions = Map.unmodifiable({
  for (final MapEntry(:key, :value) in _definitions.entries)
    key: value.withFields(websiteBlockDesignMeasures(key)),
});

final _definitions = <WebsiteBlockType, WebsiteBlockDefinition>{
  WebsiteBlockType.hero: const WebsiteBlockDefinition(
    type: WebsiteBlockType.hero,
    title: 'Portada',
    description:
        'Encabezado destacado con imagen de fondo, título, subtítulo y botón.',
    defaultData: {
      'title': 'Tu tienda de bicicletas favorita',
      'subtitle': 'Reparamos, equipamos y acompañamos tu próxima aventura',
      // Prefer the newer keys used by the public renderer, while keeping
      // legacy keys compatible via normalization.
      'ctaText': 'Ver Catálogo',
      'ctaLink': '/productos',
      'imageUrl': null,
      'showOverlay': true,
      'overlayOpacity': 0.5,
      'isFullScreen': false,
      'alignment': 'center',
      // New blocks start on the canonical shared authority. Legacy mobile
      // aliases remain read-only compatibility inputs for existing pages.
      'focalPointX': 0.5,
      'focalPointY': 0.5,
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Subtítulo',
        type: WebsiteBlockFieldType.textarea,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'ctaText',
        label: 'Texto del botón',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.buttonLabel,
        migrationAliases: ['buttonText'],
      ),
      WebsiteBlockFieldSchema(
        key: 'ctaLink',
        label: 'Enlace del botón',
        type: WebsiteBlockFieldType.link,
        defaultValue: '/productos',
        actionRole: WebsiteActionRole.primary,
        actionLabelKey: 'ctaText',
        actionVariantKey: 'actionVariant',
        migrationAliases: ['buttonLink'],
      ),
      WebsiteBlockFieldSchema(
        key: 'isFullScreen',
        label: 'Pantalla completa',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: false,
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'alignment',
        label: 'Alineación',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'center',
        options: [
          WebsiteBlockFieldOption(value: 'left', label: 'Izquierda'),
          WebsiteBlockFieldOption(value: 'center', label: 'Centro'),
          WebsiteBlockFieldOption(value: 'right', label: 'Derecha'),
        ],
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      // Up and down over the photo (2026-12-10; «Posición» on the page):
      // at the top or the bottom the words keep the inset of
      // `websiteBlockSurfaceDefaultPadding` unless a padding is set.
      WebsiteBlockFieldSchema(
        key: 'verticalAlignment',
        label: 'Posición vertical',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'center',
        options: [
          WebsiteBlockFieldOption(value: 'top', label: 'Arriba'),
          WebsiteBlockFieldOption(value: 'center', label: 'Centro'),
          WebsiteBlockFieldOption(value: 'bottom', label: 'Abajo'),
        ],
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'imageUrl',
        label: 'Imagen de fondo',
        type: WebsiteBlockFieldType.image,
        mediaRole: WebsiteMediaRole.cover,
        supportsFocalPoint: true,
        supportsAltText: true,
        altTextKey: 'imageAltText',
        migrationAliases: ['backgroundImage'],
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.media,
        authoringSurfaces: {
          WebsiteAuthoringSurface.inline,
          WebsiteAuthoringSurface.contextSheet,
          WebsiteAuthoringSurface.inspector,
        },
        legacyResponsiveAliases: ['mobileImageUrl'],
      ),
      WebsiteBlockFieldSchema(
        key: 'showOverlay',
        label: 'Oscurecer la foto',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.color,
      ),
      WebsiteBlockFieldSchema(
        key: 'overlayOpacity',
        label: 'Cuánto se oscurece',
        type: WebsiteBlockFieldType.number,
        min: 0,
        max: 1,
        step: 0.1,
        defaultValue: 0.5,
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.color,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'subtitle', 'imageUrl'],
      ),
      WebsiteBlockControlSection(
        id: 'cta',
        label: 'Botón',
        fieldKeys: ['ctaText', 'ctaLink'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['isFullScreen', 'alignment', 'verticalAlignment'],
      ),
      WebsiteBlockControlSection(
        id: 'style',
        label: 'Estilo',
        fieldKeys: ['showOverlay', 'overlayOpacity'],
      ),
    ],
  ),
  WebsiteBlockType.carousel: const WebsiteBlockDefinition(
    type: WebsiteBlockType.carousel,
    title: 'Carrusel',
    description: 'Presenta varias diapositivas con título, subtítulo y botón.',
    defaultData: {
      'slides': [
        {
          'title': 'Servicio técnico certificado',
          'subtitle': 'Agendamos y ejecutamos mantenciones completas',
          'buttonText': 'Agendar ahora',
          'imageUrl': null,
        },
        {
          'title': 'Bicicletas urbanas',
          'subtitle': 'Modelos livianos para moverte por la ciudad',
          'buttonText': 'Ver bicicletas',
          'imageUrl': null,
        },
      ],
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'slides',
        label: 'Diapositivas',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Diapositiva',
        minItems: 1,
        propertyFamily: WebsiteResponsivePropertyFamily.collection,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'title',
            label: 'Título',
            type: WebsiteBlockFieldType.text,
            textRole: WebsiteTextRole.heading,
            supportsFormatting: true,
            formattingKey: 'titleFormatting',
          ),
          WebsiteBlockFieldSchema(
            key: 'subtitle',
            label: 'Subtítulo',
            type: WebsiteBlockFieldType.textarea,
            textRole: WebsiteTextRole.paragraph,
            supportsFormatting: true,
            formattingKey: 'subtitleFormatting',
          ),
          WebsiteBlockFieldSchema(
            key: 'ctaText',
            label: 'Texto del botón',
            type: WebsiteBlockFieldType.text,
            textRole: WebsiteTextRole.buttonLabel,
            migrationAliases: ['buttonText'],
          ),
          WebsiteBlockFieldSchema(
            key: 'ctaLink',
            label: 'Enlace del botón',
            type: WebsiteBlockFieldType.link,
            actionRole: WebsiteActionRole.primary,
            actionLabelKey: 'ctaText',
            actionVariantKey: 'actionVariant',
            migrationAliases: ['buttonLink'],
          ),
          WebsiteBlockFieldSchema(
            key: 'imageUrl',
            label: 'Imagen de fondo',
            type: WebsiteBlockFieldType.image,
            mediaRole: WebsiteMediaRole.cover,
            supportsFocalPoint: true,
            supportsAltText: true,
            altTextKey: 'altText',
            responsivePolicy:
                WebsiteResponsivePropertyPolicy.responsiveOptional,
            propertyFamily: WebsiteResponsivePropertyFamily.media,
            authoringSurfaces: {
              WebsiteAuthoringSurface.inline,
              WebsiteAuthoringSurface.contextSheet,
              WebsiteAuthoringSurface.inspector,
            },
            legacyResponsiveAliases: ['mobileImageUrl'],
          ),
          WebsiteBlockFieldSchema(
            key: 'showOverlay',
            label: 'Oscurecer la foto',
            type: WebsiteBlockFieldType.toggle,
            defaultValue: true,
            responsivePolicy:
                WebsiteResponsivePropertyPolicy.responsiveOptional,
            propertyFamily: WebsiteResponsivePropertyFamily.color,
          ),
          WebsiteBlockFieldSchema(
            key: 'overlayOpacity',
            label: 'Cuánto se oscurece',
            type: WebsiteBlockFieldType.number,
            min: 0,
            max: 1,
            step: 0.05,
            defaultValue: 0.55,
            responsivePolicy:
                WebsiteResponsivePropertyPolicy.responsiveOptional,
            propertyFamily: WebsiteResponsivePropertyFamily.color,
          ),
        ],
      ),
    ],
    usesCustomEditor: true,
  ),

  // =====================================================================
  // SIMPLE STRUCTURE / ELEMENT BLOCKS
  // =====================================================================
  WebsiteBlockType.canvas: const WebsiteBlockDefinition(
    type: WebsiteBlockType.canvas,
    title: 'Diseño libre',
    description:
        'Sección de diseño libre con elementos arrastrables (tipo Wix).',
    defaultData: {
      'canvasResponsiveVersion': 2,
      'blockHeight': 420.0,
      'heightMode': 'fixed',
      'vhPct': 0.7,
      'fullBleed': false,
      'backgroundColor': '#FFFFFF',
      'backgroundImageUrl': '',
      'backgroundImageAltText': '',
      'backgroundVideoUrl': '',
      'backgroundYoutubeId': '',
      'backgroundFit': 'cover',
      'focalPointX': 0.5,
      'focalPointY': 0.5,
      'overlayEnabled': false,
      'overlayOpacity': 0.35,
      'overlayColor': '#000000',
      'showGrid': true,
      'gridSize': 8.0,
      'snap': true,
      'snapDistance': 6.0,
      'constrainElementsToSafeArea': true,
      'elements': <Map<String, dynamic>>[],
    },
    usesCustomEditor: true,
  ),
  WebsiteBlockType.text: const WebsiteBlockDefinition(
    type: WebsiteBlockType.text,
    title: 'Texto',
    description: 'Sección simple de texto con editor inline.',
    defaultData: {
      'text': 'Escribe tu texto aquí',
      'preset': 'paragraph',
      'maxWidth': 800,
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'text',
        label: 'Texto',
        type: WebsiteBlockFieldType.textarea,
        group: 'content',
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
        migrationAliases: ['description'],
        formattingKey: 'formatting',
      ),
      WebsiteBlockFieldSchema(
        key: 'preset',
        label: 'Preset',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'paragraph',
        options: [
          WebsiteBlockFieldOption(value: 'heading', label: 'Título'),
          WebsiteBlockFieldOption(value: 'subheading', label: 'Subtítulo'),
          WebsiteBlockFieldOption(value: 'paragraph', label: 'Párrafo'),
          WebsiteBlockFieldOption(value: 'caption', label: 'Texto pequeño'),
        ],
        group: 'layout',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.typography,
      ),
      WebsiteBlockFieldSchema(
        key: 'maxWidth',
        label: 'Ancho máximo (px)',
        type: WebsiteBlockFieldType.number,
        min: 200,
        max: 1200,
        step: 10,
        defaultValue: 800,
        group: 'layout',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['text'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['preset', 'maxWidth'],
      ),
    ],
  ),
  WebsiteBlockType.button: const WebsiteBlockDefinition(
    type: WebsiteBlockType.button,
    title: 'Botón',
    description: 'Botón con enlace (CTA).',
    defaultData: {
      'label': 'Haz clic aquí',
      'link': '/productos',
      'style': 'filled',
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'label',
        label: 'Texto',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'Haz clic aquí',
        group: 'content',
        textRole: WebsiteTextRole.buttonLabel,
      ),
      WebsiteBlockFieldSchema(
        key: 'link',
        label: 'Enlace',
        type: WebsiteBlockFieldType.link,
        defaultValue: '/productos',
        group: 'content',
        actionRole: WebsiteActionRole.primary,
        actionLabelKey: 'label',
        actionVariantKey: 'style',
      ),
      WebsiteBlockFieldSchema(
        key: 'style',
        label: 'Estilo',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'filled',
        options: [
          WebsiteBlockFieldOption(value: 'filled', label: 'Relleno'),
          WebsiteBlockFieldOption(value: 'outline', label: 'Borde'),
          WebsiteBlockFieldOption(value: 'text', label: 'Texto'),
        ],
        group: 'design',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.action,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['label', 'link'],
      ),
      WebsiteBlockControlSection(
        id: 'design',
        label: 'Diseño',
        fieldKeys: ['style'],
      ),
    ],
  ),
  WebsiteBlockType.divider: const WebsiteBlockDefinition(
    type: WebsiteBlockType.divider,
    title: 'Separador',
    description: 'Línea divisoria para separar secciones.',
    defaultData: {'widthPct': 1.0, 'thickness': 1, 'color': '#E5E7EB'},
    fields: [
      // A divider is pure presentation: it carries no copy, no destination
      // and no business data, so all three of its properties may differ per
      // viewport. A hairline that reads correctly on a 1440 canvas is often
      // too heavy at 390, and the width percentage is geometry by
      // definition.
      WebsiteBlockFieldSchema(
        key: 'thickness',
        label: 'Grosor',
        type: WebsiteBlockFieldType.number,
        min: 0,
        max: 12,
        step: 1,
        defaultValue: 1,
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'widthPct',
        label: 'Ancho (%)',
        type: WebsiteBlockFieldType.number,
        min: 0.1,
        max: 1.0,
        step: 0.05,
        defaultValue: 1.0,
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'color',
        label: 'Color',
        type: WebsiteBlockFieldType.color,
        defaultValue: '#E5E7EB',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.color,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'appearance',
        label: 'Apariencia',
        fieldKeys: ['thickness', 'widthPct', 'color'],
      ),
    ],
  ),
  WebsiteBlockType.products: const WebsiteBlockDefinition(
    type: WebsiteBlockType.products,
    title: 'Productos',
    description: 'Lista productos seleccionados desde tu inventario.',
    defaultData: {
      'title': 'Productos Destacados',
      'subtitle': '',
      'productSource': 'featured',
      'layout': 'grid',
      'itemsPerRow': 3,
      'maxProducts': 8,
      'showPrice': true,
      'showSku': false,
      'showBrand': false,
      'productIds': <String>[],
      'showViewAll': true,
      'viewAllText': 'Ver todos los productos',
      'viewAllLink': '/productos',
      'actions': [
        {
          'type': 'navigate',
          'label': 'Ver todos los productos',
          'to': '/productos',
          'variant': 'outline',
        },
      ],
    },
    // Only the presentation properties that a renderer actually consumes are
    // declared, and the words the page writes where they are drawn (title,
    // subtitle and the «Ver todos» button, 2026-12-10), shared as the custom
    // controls write them. Everything else this block owns — catalogue
    // source, category, selected ids, maxProducts — is business identity and
    // stays shared, edited by the custom controls.
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Subtítulo',
        type: WebsiteBlockFieldType.textarea,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'viewAllText',
        label: 'Texto de «Ver todos»',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.buttonLabel,
      ),
      WebsiteBlockFieldSchema(
        key: 'viewAllLink',
        label: 'Destino de «Ver todos»',
        type: WebsiteBlockFieldType.link,
        actionRole: WebsiteActionRole.primary,
        actionLabelKey: 'viewAllText',
      ),
      WebsiteBlockFieldSchema(
        key: 'layout',
        label: 'Diseño',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'grid',
        options: [
          WebsiteBlockFieldOption(value: 'grid', label: 'Cuadrícula'),
          WebsiteBlockFieldOption(value: 'carousel', label: 'Carrusel'),
          WebsiteBlockFieldOption(value: 'list', label: 'Lista'),
        ],
        group: 'layout',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      // SHARED on purpose. The storefront computes the column count itself:
      // phone/tablet grids use their safe automatic density while Desktop
      // honours this base. A per-viewport override would still be a control
      // the renderer cannot honour, so the inspector states that explicitly.
      WebsiteBlockFieldSchema(
        key: 'itemsPerRow',
        label: 'Productos por fila',
        type: WebsiteBlockFieldType.number,
        min: 2,
        max: 4,
        step: 1,
        defaultValue: 3,
        group: 'layout',
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'showPrice',
        label: 'Mostrar precios',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        group: 'display',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.visibility,
      ),
      WebsiteBlockFieldSchema(
        key: 'showSku',
        label: 'Mostrar SKU',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: false,
        group: 'display',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.visibility,
      ),
      WebsiteBlockFieldSchema(
        key: 'showBrand',
        label: 'Mostrar marca',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: false,
        group: 'display',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.visibility,
      ),
      WebsiteBlockFieldSchema(
        key: 'showStock',
        label: 'Mostrar «En stock»',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: false,
        group: 'display',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.visibility,
      ),
      WebsiteBlockFieldSchema(
        key: 'showViewAll',
        label: 'Mostrar botón "Ver todos"',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        group: 'layout',
        // Presentation of the action; its label and destination stay shared.
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.action,
      ),
    ],
    usesCustomEditor: true,
  ),
  // Servicios es la carta del taller: filas numeradas con nombre, detalle y
  // precio, y una foto del taller al costado en escritorio. La composición
  // sale del ancho del bloque (sin número ni foto en el teléfono) y no
  // persiste nada por viewport: nombre, detalle y precio son el servicio.
  // El ícono de cada servicio se dejó de dibujar con el diseño de secciones
  // (2026-10-07); un `icon` guardado se conserva sin efecto. Matriz:
  // `website_content_responsive_policies_test.dart`.
  WebsiteBlockType.services: const WebsiteBlockDefinition(
    type: WebsiteBlockType.services,
    title: 'Servicios',
    description:
        'La carta del taller: cada servicio con su detalle y su precio.',
    defaultData: {
      'eyebrow': 'Servicios',
      'title': 'Carta del taller',
      'subtitle':
          'Precios con IVA incluido. Antes de empezar te mandamos el '
          'presupuesto para que lo apruebes.',
      'tone': 'light',
      'services': [
        {
          'title': 'Regulación de frenos',
          'description': '',
          'price': r'$4.000',
        },
        {
          'title': 'Regulación de cambios',
          'description': '',
          'price': r'$4.000',
        },
        {
          'title': 'Centrado de rueda',
          'description': 'Por rueda.',
          'price': r'$10.000',
        },
      ],
      'imageUrl': null,
    },
    fields: [
      _sectionEyebrowField,
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título de la sección',
        type: WebsiteBlockFieldType.text,
        group: 'content',
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Nota',
        type: WebsiteBlockFieldType.textarea,
        helpText: 'Junto al título: qué incluyen los precios, cómo se agenda.',
        group: 'content',
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'services',
        label: 'Servicios',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Servicio',
        migrationAliases: ['items'],
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'title',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Servicio',
            textRole: WebsiteTextRole.heading,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'description',
            label: 'Detalle',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: '',
            textRole: WebsiteTextRole.paragraph,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'price',
            label: 'Precio',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            helpText: 'Como se lee: \$8.000, desde \$8.000, a cotizar.',
            textRole: WebsiteTextRole.statValue,
            supportsFormatting: true,
          ),
        ],
      ),
      WebsiteBlockFieldSchema(
        key: 'imageUrl',
        label: 'Foto del taller',
        type: WebsiteBlockFieldType.image,
        helpText: 'Al costado de la carta en escritorio; no va en el teléfono.',
        group: 'media',
        mediaRole: WebsiteMediaRole.inline,
        supportsFocalPoint: true,
        supportsAltText: true,
        altTextKey: 'imageAltText',
        authoringSurfaces: {
          WebsiteAuthoringSurface.inline,
          WebsiteAuthoringSurface.contextSheet,
          WebsiteAuthoringSurface.inspector,
        },
      ),
      WebsiteBlockFieldSchema(
        key: 'caption',
        label: 'Pie de foto',
        type: WebsiteBlockFieldType.text,
        supportsFormatting: true,
        group: 'media',
        textRole: WebsiteTextRole.caption,
      ),
      WebsiteBlockFieldSchema(
        key: 'captionDetail',
        label: 'Pie de foto, a la derecha',
        type: WebsiteBlockFieldType.text,
        supportsFormatting: true,
        group: 'media',
        textRole: WebsiteTextRole.caption,
      ),
      _sectionToneLight,
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['eyebrow', 'title', 'subtitle', 'services'],
      ),
      WebsiteBlockControlSection(
        id: 'media',
        label: 'Foto',
        fieldKeys: ['imageUrl', 'caption', 'captionDetail'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['tone'],
      ),
    ],
  ),
  WebsiteBlockType.about: const WebsiteBlockDefinition(
    type: WebsiteBlockType.about,
    title: 'Sobre nosotros',
    description:
        'Bloque de texto/imágenes orientado a presentar la historia del taller.',
    defaultData: {
      'title': 'Somos Vinabike',
      'content':
          'Llevamos más de 10 años reparando bicicletas y asesorando ciclistas en Chile.',
      'imagePosition': 'right',
      'imageUrl': null,
    },
    usesCustomEditor: false,
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'Somos Vinabike',
        group: 'content',
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'content',
        label: 'Contenido',
        type: WebsiteBlockFieldType.textarea,
        defaultValue:
            'Llevamos más de 10 años reparando bicicletas y asesorando ciclistas en Chile.',
        group: 'content',
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      // Art direction real: el marco de esta imagen cambia de 4:3 en
      // escritorio a 16:9 en tablet y 3:2 en móvil, así que un recorte
      // centrado que funciona en uno corta mal en otro. Se permite otro
      // asset del MISMO sujeto y, sobre todo, su reencuadre por viewport,
      // que el renderer compartido resuelve en la alineación de la imagen.
      // El texto alternativo de abajo sigue compartido: un sujeto, una
      // descripción.
      WebsiteBlockFieldSchema(
        key: 'imageUrl',
        label: 'Imagen',
        type: WebsiteBlockFieldType.image,
        group: 'media',
        mediaRole: WebsiteMediaRole.inline,
        supportsFocalPoint: true,
        supportsAltText: true,
        altTextKey: 'imageAltText',
        migrationAliases: ['image'],
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.media,
        authoringSurfaces: {
          WebsiteAuthoringSurface.inline,
          WebsiteAuthoringSurface.contextSheet,
          WebsiteAuthoringSurface.inspector,
        },
      ),
      // COMPARTIDA a propósito. Sólo la composición horizontal la honra, y
      // esa composición existe únicamente desde 900 px, donde Escritorio ES
      // la base: bajo ese ancho el bloque apila y la imagen va siempre
      // primero. Un override de tablet o móvil no podría cambiar nada, así
      // que el inspector dice «siempre común» en vez de ofrecerlo.
      WebsiteBlockFieldSchema(
        key: 'imagePosition',
        label: 'Posición de la imagen',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'right',
        options: [
          WebsiteBlockFieldOption(value: 'left', label: 'Izquierda'),
          WebsiteBlockFieldOption(value: 'right', label: 'Derecha'),
        ],
        group: 'layout',
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'content'],
      ),
      WebsiteBlockControlSection(
        id: 'media',
        label: 'Medios',
        fieldKeys: ['imageUrl'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['imagePosition'],
      ),
    ],
  ),
  // Testimonios es una sección de dos columnas: a la izquierda la nota de la
  // tienda en Google (la que sincroniza «Reseñas de Google», nunca una cifra
  // escrita a mano que se queda vieja) y a la derecha las citas, cada una con
  // la inicial del cliente. No declara ninguna propiedad responsive: la
  // composición sale del ancho del bloque, y nombre, rol, comentario y
  // valoración son contenido del cliente. Sin citas de ejemplo a propósito:
  // un testimonio inventado publicado sería una reseña falsa. Matriz:
  // `website_collections_responsive_policies_test.dart`.
  WebsiteBlockType.testimonials: const WebsiteBlockDefinition(
    type: WebsiteBlockType.testimonials,
    title: 'Testimonios',
    description:
        'Lo que dicen tus clientes, junto a la nota de la tienda en Google.',
    defaultData: {
      'eyebrow': 'Reseñas en Google',
      'title': '',
      'subtitle': '',
      'showGoogleRating': true,
      'tone': 'light',
      'testimonials': <Map<String, dynamic>>[],
    },
    fields: [
      _sectionEyebrowField,
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        group: 'content',
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Nota',
        type: WebsiteBlockFieldType.text,
        helpText:
            'Bajo la nota de Google. Vacío, dice cuántas reseñas tiene la '
            'tienda.',
        group: 'content',
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'showGoogleRating',
        label: 'Mostrar la nota de Google',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        helpText:
            'La nota y las reseñas que trae la sincronización con Google, '
            'con el enlace al perfil del negocio.',
        group: 'content',
      ),
      WebsiteBlockFieldSchema(
        key: 'testimonials',
        label: 'Testimonios',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Testimonio',
        migrationAliases: ['items'],
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'comment',
            label: 'Comentario',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: 'Lo que dijo el cliente',
            textRole: WebsiteTextRole.quote,
            migrationAliases: ['quote', 'text'],
          ),
          WebsiteBlockFieldSchema(
            key: 'name',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Nombre',
            textRole: WebsiteTextRole.heading,
          ),
          WebsiteBlockFieldSchema(
            key: 'role',
            label: 'Detalle',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Cliente del taller',
            helpText: 'Junto al nombre: cuándo o por qué vino.',
            textRole: WebsiteTextRole.caption,
          ),
          WebsiteBlockFieldSchema(
            key: 'rating',
            label: 'Valoración',
            type: WebsiteBlockFieldType.number,
            min: 1,
            max: 5,
            step: 1,
            defaultValue: 5,
          ),
        ],
      ),
      _sectionToneLight,
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: [
          'eyebrow',
          'title',
          'subtitle',
          'showGoogleRating',
          'testimonials',
        ],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['tone'],
      ),
    ],
  ),
  WebsiteBlockType.features: const WebsiteBlockDefinition(
    type: WebsiteBlockType.features,
    title: 'Características',
    description:
        'Lista atributos destacados, diferenciales o garantías del negocio.',
    defaultData: {
      'title': 'Por qué elegirnos',
      'layout': 'grid',
      'features': <Map<String, dynamic>>[],
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título principal',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'Por qué elegirnos',
        group: 'content',
      ),
      // El renderer monta dos árboles distintos con este valor —cuadrícula
      // o lista— y lo lee igual en los tres anchos, así que un override es
      // una composición realmente distinta y no un control decorativo. Las
      // columnas de la cuadrícula las sigue calculando el propio renderer
      // por ancho: eso no se declara.
      WebsiteBlockFieldSchema(
        key: 'layout',
        label: 'Diseño',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'grid',
        options: [
          WebsiteBlockFieldOption(value: 'grid', label: 'Cuadrícula'),
          WebsiteBlockFieldOption(value: 'list', label: 'Lista'),
        ],
        group: 'layout',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'features',
        label: 'Características',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Característica',
        migrationAliases: ['items'],
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'icon',
            label: 'Ícono',
            type: WebsiteBlockFieldType.select,
            defaultValue: 'verified',
            options: [
              WebsiteBlockFieldOption(value: 'verified', label: 'Certificado'),
              WebsiteBlockFieldOption(value: 'pedal_bike', label: 'Bicicleta'),
              WebsiteBlockFieldOption(value: 'support_agent', label: 'Soporte'),
              WebsiteBlockFieldOption(value: 'build', label: 'Taller'),
              WebsiteBlockFieldOption(value: 'shopping_bag', label: 'Compras'),
              WebsiteBlockFieldOption(value: 'favorite', label: 'Favorito'),
              WebsiteBlockFieldOption(value: 'star', label: 'Estrella'),
              // 2026-11-17, la guía de Lo Vásquez: una lista para revisar
              // antes de salir, un horario y un lugar.
              WebsiteBlockFieldOption(
                value: 'check_circle',
                label: 'Visto bueno',
              ),
              WebsiteBlockFieldOption(value: 'schedule', label: 'Horario'),
              WebsiteBlockFieldOption(value: 'location', label: 'Lugar'),
            ],
          ),
          WebsiteBlockFieldSchema(
            key: 'title',
            label: 'Título',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Ventaja',
            textRole: WebsiteTextRole.heading,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'description',
            label: 'Descripción',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: 'Describe la característica',
            textRole: WebsiteTextRole.paragraph,
            supportsFormatting: true,
          ),
        ],
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'features'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['layout'],
      ),
    ],
  ),
  // El cierre de una página: el título grande sobre la foto (o sobre el
  // tono oscuro de la marca), dos botones y, a la derecha, cómo ubicar a la
  // tienda con los datos de Configuración → Contacto. El botón principal
  // vacío abre el WhatsApp de la tienda y el secundario vacío su mapa: así
  // el bloque nuevo ya lleva a algún lado sin que nadie escriba un enlace.
  WebsiteBlockType.cta: const WebsiteBlockDefinition(
    type: WebsiteBlockType.cta,
    title: 'Llamado a la acción',
    description:
        'Cierra la página con lo que el visitante debe hacer: escribir, '
        'agendar, venir.',
    defaultData: {
      'title': 'Agenda tu mantención',
      'subtitle':
          'Escríbenos por WhatsApp y coordinamos el día, o pasa por el taller.',
      'buttonText': 'Escribir por WhatsApp',
      'buttonLink': '',
      'actionVariant': 'filled',
      'secondaryText': 'Cómo llegar',
      'secondaryLink': '',
      'showContact': true,
      'backgroundImage': null,
      'overlayColor': '',
      'overlayOpacity': 0.8,
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'Agenda tu mantención hoy',
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Subtítulo',
        type: WebsiteBlockFieldType.textarea,
        defaultValue: 'Estamos listos para ayudarte',
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'buttonText',
        label: 'Texto del botón',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'Agendar',
        textRole: WebsiteTextRole.buttonLabel,
        migrationAliases: ['ctaText'],
      ),
      WebsiteBlockFieldSchema(
        key: 'buttonLink',
        label: 'Enlace del botón',
        type: WebsiteBlockFieldType.link,
        defaultValue: '',
        helpText: 'Vacío, abre el WhatsApp de la tienda.',
        actionRole: WebsiteActionRole.primary,
        actionLabelKey: 'buttonText',
        actionVariantKey: 'actionVariant',
        migrationAliases: ['ctaLink'],
      ),
      WebsiteBlockFieldSchema(
        key: 'secondaryText',
        label: 'Texto del segundo botón',
        type: WebsiteBlockFieldType.text,
        defaultValue: '',
        helpText: 'Vacío, no hay segundo botón.',
        textRole: WebsiteTextRole.buttonLabel,
      ),
      WebsiteBlockFieldSchema(
        key: 'secondaryLink',
        label: 'Enlace del segundo botón',
        type: WebsiteBlockFieldType.link,
        defaultValue: '',
        helpText: 'Vacío, abre el mapa del negocio.',
        actionRole: WebsiteActionRole.secondary,
        actionLabelKey: 'secondaryText',
      ),
      WebsiteBlockFieldSchema(
        key: 'showContact',
        label: 'Mostrar los datos de contacto',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        helpText:
            'WhatsApp, correo y dirección de Configuración → Contacto, al '
            'costado.',
      ),
      WebsiteBlockFieldSchema(
        key: 'backgroundImage',
        label: 'Imagen de fondo',
        type: WebsiteBlockFieldType.image,
        mediaRole: WebsiteMediaRole.cover,
        supportsFocalPoint: true,
        supportsAltText: true,
        altTextKey: 'backgroundImageAltText',
        migrationAliases: ['imageUrl'],
        // Art direction of the SAME subject; the alt text below stays
        // shared because one subject has one description.
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.media,
        authoringSurfaces: {
          WebsiteAuthoringSurface.inline,
          WebsiteAuthoringSurface.contextSheet,
          WebsiteAuthoringSurface.inspector,
        },
      ),
      WebsiteBlockFieldSchema(
        key: 'overlayColor',
        label: 'Color de superposición',
        type: WebsiteBlockFieldType.color,
        defaultValue: '',
        helpText: 'Vacío, el tono oscuro de la marca.',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.color,
      ),
      WebsiteBlockFieldSchema(
        key: 'overlayOpacity',
        label: 'Opacidad de superposición',
        type: WebsiteBlockFieldType.number,
        min: 0,
        max: 1,
        step: 0.05,
        defaultValue: 0.8,
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.color,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: [
          'title',
          'subtitle',
          'buttonText',
          'buttonLink',
          'secondaryText',
          'secondaryLink',
          'showContact',
          'backgroundImage',
        ],
      ),
      WebsiteBlockControlSection(
        id: 'design',
        label: 'Diseño',
        fieldKeys: ['overlayColor', 'overlayOpacity'],
      ),
    ],
  ),
  WebsiteBlockType.gallery: const WebsiteBlockDefinition(
    type: WebsiteBlockType.gallery,
    title: 'Galería',
    description:
        'Fotos del taller y de la ruta en un mosaico, con la dirección de la '
        'tienda.',
    defaultData: {
      'eyebrow': 'Galería',
      'title': 'Del taller a la ruta',
      'layout': 'masonry',
      'showAddress': true,
      'tone': 'band',
      // Four places for the shop's own photos: the editor draws the mosaic
      // with them so each photo is chosen where it goes, and a visitor's page
      // leaves out a place still without one. Never stock photos.
      'images': <Map<String, dynamic>>[
        {'imageUrl': '', 'caption': ''},
        {'imageUrl': '', 'caption': ''},
        {'imageUrl': '', 'caption': ''},
        {'imageUrl': '', 'caption': ''},
      ],
    },
    fields: [
      _sectionEyebrowField,
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      // El renderer arma con este valor dos composiciones distintas —el
      // mosaico (una foto grande, una alta, dos chicas y una ancha, en
      // grupos que nunca dejan huecos) o la cuadrícula pareja— en los tres
      // viewports, así que un override cambia la composición visible. Las
      // columnas las calcula el propio renderer por ancho y no se declaran.
      // El valor guardado del mosaico sigue siendo `masonry`, como antes del
      // diseño de secciones: los documentos existentes no cambian.
      // «Collage» (2026-12-01): las fotos cubren el bloque entero, sin
      // espacios y algunas montadas, con el texto encima
      // (`website_collage.dart`). Lo pidió el dueño para el inicio en lugar
      // del video, con las fotos de Instagram.
      // «Cinta» (2026-12-02): el texto a la izquierda y las fotos pasando a
      // su lado, cada una del alto del bloque y con su fecha adentro
      // (`website_ribbon.dart`). El dueño la eligió en lugar del collage.
      WebsiteBlockFieldSchema(
        key: 'layout',
        label: 'Diseño',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'masonry',
        options: [
          WebsiteBlockFieldOption(value: 'masonry', label: 'Mosaico'),
          WebsiteBlockFieldOption(value: 'grid', label: 'Cuadrícula'),
          WebsiteBlockFieldOption(value: 'collage', label: 'Collage'),
          WebsiteBlockFieldOption(value: 'ribbon', label: 'Cinta'),
        ],
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      ..._ribbonToggles,
      WebsiteBlockFieldSchema(
        key: 'source',
        appliesWhen: (key: 'layout', values: {'collage', 'ribbon'}),
        label: 'Fotos',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'images',
        options: [
          WebsiteBlockFieldOption(value: 'images', label: 'Las de este bloque'),
          WebsiteBlockFieldOption(
            value: 'instagram',
            label: 'Lo último de Instagram',
          ),
        ],
        helpText:
            'Instagram: las historias y publicaciones de la cuenta de la '
            'tienda, la más nueva primero. Se copian solas cada 15 minutos; '
            'en «Fotos de Instagram» se oculta una, se mueve su encuadre o se '
            'le da un enlace.',
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        appliesWhen: (key: 'layout', values: {'collage', 'ribbon'}),
        label: 'Texto',
        type: WebsiteBlockFieldType.textarea,
        supportsFormatting: true,
        textRole: WebsiteTextRole.paragraph,
        helpText:
            'Bajo el título del collage o la cinta. Vacío, no se muestra.',
      ),
      WebsiteBlockFieldSchema(
        key: 'buttonText',
        appliesWhen: (key: 'layout', values: {'collage', 'ribbon'}),
        label: 'Texto del botón',
        type: WebsiteBlockFieldType.text,
        supportsFormatting: true,
        textRole: WebsiteTextRole.buttonLabel,
        helpText: 'Del collage o la cinta. Vacío, sin botón.',
      ),
      WebsiteBlockFieldSchema(
        key: 'buttonLink',
        appliesWhen: (key: 'layout', values: {'collage', 'ribbon'}),
        label: 'Enlace del botón',
        type: WebsiteBlockFieldType.link,
        defaultValue: '',
        helpText: 'Vacío, abre el Instagram de la tienda.',
        actionRole: WebsiteActionRole.primary,
        actionLabelKey: 'buttonText',
      ),
      WebsiteBlockFieldSchema(
        key: 'note',
        appliesWhen: (key: 'layout', values: {'collage', 'ribbon'}),
        label: 'Nota bajo el botón',
        type: WebsiteBlockFieldType.text,
        supportsFormatting: true,
        textRole: WebsiteTextRole.caption,
        helpText: 'Del collage o la cinta. Vacío, no se muestra.',
      ),
      WebsiteBlockFieldSchema(
        key: 'images',
        label: 'Imágenes',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Imagen',
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'imageUrl',
            label: 'Imagen',
            type: WebsiteBlockFieldType.image,
            mediaRole: WebsiteMediaRole.galleryItem,
            supportsFocalPoint: true,
            supportsAltText: true,
            altTextKey: 'altText',
            // Art direction de la MISMA foto, por item: el tile pasa de un
            // tercio del ancho en escritorio a la pantalla completa en
            // móvil, y con `layout` personalizado también cambia su
            // proporción. El alt de abajo sigue compartido: un sujeto, una
            // descripción.
            responsivePolicy:
                WebsiteResponsivePropertyPolicy.responsiveOptional,
            propertyFamily: WebsiteResponsivePropertyFamily.media,
            authoringSurfaces: {
              WebsiteAuthoringSurface.inline,
              WebsiteAuthoringSurface.contextSheet,
              WebsiteAuthoringSurface.inspector,
            },
          ),
          WebsiteBlockFieldSchema(
            key: 'caption',
            label: 'Leyenda',
            type: WebsiteBlockFieldType.text,
            textRole: WebsiteTextRole.caption,
          ),
          WebsiteBlockFieldSchema(
            key: 'link',
            label: 'Enlace',
            type: WebsiteBlockFieldType.link,
            defaultValue: '',
            helpText:
                'En el collage, adónde lleva la foto. Vacío, a ninguna parte.',
          ),
        ],
      ),
      WebsiteBlockFieldSchema(
        key: 'showAddress',
        appliesWhen: (key: 'layout', values: {'', 'masonry'}),
        label: 'Mostrar la dirección',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        helpText:
            'Un recuadro del mosaico con la dirección de Configuración → '
            'Contacto (no va en el teléfono ni en el collage).',
      ),
      _galleryTone,
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: [
          'eyebrow',
          'title',
          'subtitle',
          'buttonText',
          'buttonLink',
          'note',
          'source',
          'images',
          'showAddress',
        ],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['layout', 'tone', 'ribbonDates', 'ribbonLines'],
      ),
    ],
  ),
  // Contacto cierra compartido. La composición ya es automática —el propio
  // renderer elige escritorio, media o compacta desde el ancho disponible— y
  // los dos interruptores que quedan no son presentación: `showForm` y
  // `showMap` deciden si existe una vía de contacto, y el renderer los honra
  // igual en los tres anchos. Ocultar el formulario sólo en el teléfono es
  // una decisión de negocio del dueño, no un ajuste de composición; si algún
  // día se quiere, entra como `responsiveVisibility` con esa decisión
  // tomada, no por conveniencia técnica.
  // What it says of the store (its phone, its address, its hours, its
  // networks) is the store's, in «Ajustes del sitio»; what it shows of it
  // and in what words is the block's.
  WebsiteBlockType.contact: const WebsiteBlockDefinition(
    type: WebsiteBlockType.contact,
    title: 'Contacto',
    description: 'Los datos de la tienda, su horario y un formulario.',
    defaultData: {
      'title': 'Contáctanos',
      'subtitle': '',
      'showForm': true,
      'formTitle': 'Envíanos un mensaje',
      'formText': 'Completa el formulario y nos contactaremos a la brevedad.',
      'nameLabel': 'Nombre completo',
      'emailLabel': 'Email',
      'phoneLabel': 'Teléfono (opcional)',
      'messageLabel': 'Mensaje',
      'formLabel': 'Enviar mensaje',
      'showInfo': true,
      'infoTitle': 'Información de contacto',
      'addressTitle': 'Dirección',
      'phoneTitle': 'Teléfono',
      'emailTitle': 'Email',
      'showHours': true,
      'hoursTitle': 'Horario de atención',
      'mapLabel': 'Ver en Google Maps',
      'showWhatsapp': true,
      'whatsappTitle': '¿Necesitas ayuda rápida?',
      'whatsappText': 'Escríbenos por WhatsApp.',
      'whatsappLabel': 'Abrir WhatsApp',
      'showSocial': true,
      'socialTitle': 'Síguenos',
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Subtítulo',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'showForm',
        label: 'Formulario',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'formTitle',
        label: 'Título del formulario',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'formText',
        label: 'Texto del formulario',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'nameLabel',
        label: 'Campo del nombre',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.caption,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'emailLabel',
        label: 'Campo del correo',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.caption,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'phoneLabel',
        label: 'Campo del teléfono',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.caption,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'messageLabel',
        label: 'Campo del mensaje',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.caption,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'formLabel',
        label: 'Botón del formulario',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.buttonLabel,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'showInfo',
        label: 'Dirección, teléfono y correo',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'infoTitle',
        label: 'Título de los datos',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'addressTitle',
        label: 'Título de la dirección',
        type: WebsiteBlockFieldType.text,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'phoneTitle',
        label: 'Título del teléfono',
        type: WebsiteBlockFieldType.text,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'emailTitle',
        label: 'Título del correo',
        type: WebsiteBlockFieldType.text,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'showHours',
        label: 'Horario y mapa',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'hoursTitle',
        label: 'Título del horario',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'mapLabel',
        label: 'Botón del mapa',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.buttonLabel,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'showWhatsapp',
        label: 'WhatsApp',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'whatsappTitle',
        label: 'Título de WhatsApp',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'whatsappText',
        label: 'Texto de WhatsApp',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'whatsappLabel',
        label: 'Botón de WhatsApp',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.buttonLabel,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'showSocial',
        label: 'Redes sociales',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'socialTitle',
        label: 'Título de las redes',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'subtitle'],
      ),
      WebsiteBlockControlSection(
        id: 'form',
        label: 'Formulario',
        fieldKeys: [
          'showForm',
          'formTitle',
          'formText',
          'nameLabel',
          'emailLabel',
          'phoneLabel',
          'messageLabel',
          'formLabel',
        ],
      ),
      WebsiteBlockControlSection(
        id: 'info',
        label: 'Datos de la tienda',
        fieldKeys: [
          'showInfo',
          'infoTitle',
          'addressTitle',
          'phoneTitle',
          'emailTitle',
          'showHours',
          'hoursTitle',
          'mapLabel',
        ],
      ),
      WebsiteBlockControlSection(
        id: 'whatsapp',
        label: 'WhatsApp y redes',
        fieldKeys: [
          'showWhatsapp',
          'whatsappTitle',
          'whatsappText',
          'whatsappLabel',
          'showSocial',
          'socialTitle',
        ],
      ),
    ],
  ),
  // FAQ tampoco declara propiedades responsive: la composición (título a la
  // izquierda y preguntas a la derecha en escritorio, una columna en el
  // teléfono) la deriva el renderer del ancho del bloque, y pregunta y
  // respuesta son contenido indexable que debe ser el mismo en los tres
  // dispositivos.
  WebsiteBlockType.faq: const WebsiteBlockDefinition(
    type: WebsiteBlockType.faq,
    title: 'Preguntas frecuentes',
    description:
        'Listado de dudas habituales con respuestas claras y editables.',
    defaultData: {
      'eyebrow': 'Preguntas frecuentes',
      'title': 'Lo que más nos preguntan',
      'subtitle': '',
      'showContact': true,
      'tone': 'band',
      // What the shop does for sure (the quote the client approves in the
      // workshop, the store's checkout): never a promise of times or
      // certifications the operator has not written.
      'items': [
        {
          'question': '¿Me avisan el precio antes de arreglar mi bici?',
          'answer':
              'Sí. La revisamos, te mandamos el presupuesto y empezamos '
              'cuando lo apruebas.',
        },
        {
          'question': '¿Cómo puedo pagar una compra en la tienda?',
          'answer': 'Con Mercado Pago o por transferencia bancaria.',
        },
      ],
    },
    fields: [
      // Both renderers draw them with their formatting (`titleFormatting`,
      // `subtitleFormatting`), as the questions and answers.
      _sectionEyebrowField,
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título principal',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Subtítulo',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'showContact',
        label: 'Invitar a escribir',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        helpText:
            '«¿Otra duda? Escríbenos…» con el WhatsApp y el correo de '
            'Configuración → Contacto.',
      ),
      WebsiteBlockFieldSchema(
        key: 'items',
        label: 'Preguntas frecuentes',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Pregunta',
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'question',
            label: 'Pregunta',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Nueva pregunta',
            textRole: WebsiteTextRole.heading,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'answer',
            label: 'Respuesta',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: 'Respuesta detallada',
            textRole: WebsiteTextRole.paragraph,
            supportsFormatting: true,
          ),
        ],
      ),
      _sectionToneBand,
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['eyebrow', 'title', 'subtitle', 'showContact', 'items'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['tone'],
      ),
    ],
  ),
  // Planes y Precios cierra compartido. La composición es automática —un
  // `Wrap` cuyo ancho de tarjeta sale del ancho disponible— y todo lo demás
  // es negocio: precio, beneficios, copy y destino del botón. `highlighted`
  // se evaluó como candidato y se descartó: el renderer lo honra idéntico en
  // los tres anchos, así que destacar un plan distinto según el dispositivo
  // sería una decisión comercial disfrazada de presentación. Matriz:
  // `website_conversion_responsive_policies_test.dart`.
  WebsiteBlockType.pricing: const WebsiteBlockDefinition(
    type: WebsiteBlockType.pricing,
    title: 'Planes y precios',
    description:
        'Niveles de un servicio lado a lado: precio, qué incluye y el botón '
        'para agendarlo.',
    defaultData: {
      'eyebrow': 'Mantenciones',
      'title': 'Tu bici, de punta a punta',
      'subtitle':
          'Tres niveles según lo que necesite tu bicicleta. Te confirmamos el '
          'precio al revisarla.',
      'tone': 'band',
      'plans': [
        {
          'name': 'Básica',
          'tag': 'Nivel 1',
          'price': r'$24.990',
          'features': [
            'Regulación de frenos y cambios',
            'Lubricación de cadena',
            'Revisión de presión y aprietes',
          ],
          'ctaText': 'Agendar',
          'ctaLink': '/contacto',
        },
        {
          'name': 'Semi',
          'tag': 'Nivel 2',
          'price': r'$40.000',
          'features': [
            'Limpieza profunda de transmisión',
            'Piolas nuevas',
            'Regulación de frenos y cambios',
            'Limpieza general de marco y ruedas',
          ],
          'ctaText': 'Agendar',
          'ctaLink': '/contacto',
        },
        {
          'name': 'Full',
          'tag': 'Nivel 3',
          'badge': 'Desarme completo',
          'price': r'$70.000',
          'note': '',
          'features': [
            'Desarme completo de la bicicleta',
            'Cables, piolas y fundas nuevas',
            'Mantención de frenos y cambios',
            'Apertura y limpieza de los ejes',
          ],
          'ctaText': 'Agendar la Full',
          'ctaLink': '/contacto',
          'highlighted': true,
        },
      ],
    },
    fields: [
      _sectionEyebrowField,
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Nota',
        type: WebsiteBlockFieldType.textarea,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'plans',
        label: 'Planes',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Plan',
        migrationAliases: ['items'],
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'name',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Nuevo plan',
            textRole: WebsiteTextRole.heading,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'tag',
            label: 'Etiqueta',
            type: WebsiteBlockFieldType.text,
            supportsFormatting: true,
            defaultValue: '',
            helpText: 'Junto al nombre, como «Nivel 1».',
            textRole: WebsiteTextRole.caption,
          ),
          WebsiteBlockFieldSchema(
            key: 'price',
            label: 'Precio',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            textRole: WebsiteTextRole.statValue,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'note',
            label: 'Nota del precio',
            type: WebsiteBlockFieldType.text,
            supportsFormatting: true,
            defaultValue: '',
            helpText: 'Bajo el precio: una condición o una variante.',
            textRole: WebsiteTextRole.paragraph,
          ),
          WebsiteBlockFieldSchema(
            key: 'features',
            label: 'Qué incluye',
            type: WebsiteBlockFieldType.chips,
            defaultValue: <String>[],
          ),
          WebsiteBlockFieldSchema(
            key: 'ctaText',
            label: 'Texto del botón',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Agendar',
            textRole: WebsiteTextRole.buttonLabel,
            migrationAliases: ['buttonText'],
          ),
          WebsiteBlockFieldSchema(
            key: 'ctaLink',
            label: 'Enlace del botón',
            type: WebsiteBlockFieldType.link,
            defaultValue: '/contacto',
            actionRole: WebsiteActionRole.primary,
            actionLabelKey: 'ctaText',
            actionVariantKey: 'actionVariant',
            migrationAliases: ['buttonLink'],
          ),
          WebsiteBlockFieldSchema(
            key: 'highlighted',
            label: 'Destacar plan',
            type: WebsiteBlockFieldType.toggle,
            defaultValue: false,
            helpText: 'Va en el tono oscuro, con el botón de acento.',
            migrationAliases: ['isFeatured'],
          ),
          WebsiteBlockFieldSchema(
            key: 'badge',
            label: 'Distintivo',
            type: WebsiteBlockFieldType.text,
            supportsFormatting: true,
            defaultValue: '',
            helpText:
                'Sólo en el plan destacado, en lugar de la etiqueta: '
                '«Desarme completo».',
            textRole: WebsiteTextRole.caption,
          ),
        ],
      ),
      _sectionToneBand,
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['eyebrow', 'title', 'subtitle', 'plans'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['tone'],
      ),
    ],
  ),

  // =====================================================================
  // MODERN BLOCKS
  // =====================================================================
  WebsiteBlockType.categoryGrid: const WebsiteBlockDefinition(
    type: WebsiteBlockType.categoryGrid,
    title: 'Categorías',
    description:
        'Cuadrícula de categorías con imagen, título y enlace (ideal para destacar líneas).',
    defaultData: {
      'title': 'Explora por categoría',
      'categories': [
        {
          'title': 'MTB',
          'subtitle': 'Trail, Enduro, Downhill',
          'imageUrl': null,
          'link': '/productos',
        },
        {
          'title': 'Ruta',
          'subtitle': 'Carretera y endurance',
          'imageUrl': null,
          'link': '/productos',
        },
      ],
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      // The renderer has always read a block-level subtitle; the schema
      // simply never exposed it, so the editor could not reach a value the
      // storefront was already printing. This declares the existing
      // contract — no renderer or business semantics change.
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Subtítulo',
        type: WebsiteBlockFieldType.textarea,
        textRole: WebsiteTextRole.paragraph,
      ),
      WebsiteBlockFieldSchema(
        key: 'categories',
        label: 'Categorías',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Categoría',
        minItems: 1,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'title',
            label: 'Título',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Categoría',
            textRole: WebsiteTextRole.heading,
          ),
          WebsiteBlockFieldSchema(
            key: 'subtitle',
            label: 'Subtítulo',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            textRole: WebsiteTextRole.paragraph,
          ),
          WebsiteBlockFieldSchema(
            key: 'imageUrl',
            label: 'Imagen',
            type: WebsiteBlockFieldType.image,
            mediaRole: WebsiteMediaRole.cover,
            supportsFocalPoint: true,
            supportsAltText: true,
            altTextKey: 'altText',
            // Art direction of the same category, per item. The alt text
            // below stays shared: one subject, one description.
            responsivePolicy:
                WebsiteResponsivePropertyPolicy.responsiveOptional,
            propertyFamily: WebsiteResponsivePropertyFamily.media,
            authoringSurfaces: {
              WebsiteAuthoringSurface.inline,
              WebsiteAuthoringSurface.contextSheet,
              WebsiteAuthoringSurface.inspector,
            },
          ),
          WebsiteBlockFieldSchema(
            key: 'imageFit',
            label: 'Tipo de imagen',
            type: WebsiteBlockFieldType.select,
            defaultValue: 'cover',
            options: [
              WebsiteBlockFieldOption(
                value: 'cover',
                label: 'Foto de ambiente (llena la tarjeta)',
              ),
              WebsiteBlockFieldOption(
                value: 'contain',
                label: 'Foto de producto (fondo claro)',
              ),
            ],
          ),
          // Both renderers draw the large cards first and the rest after
          // them; a value no control edited until 2026-12-10.
          WebsiteBlockFieldSchema(
            key: 'size',
            label: 'Tamaño',
            type: WebsiteBlockFieldType.select,
            defaultValue: 'medium',
            helpText: 'En pantalla ancha: 2 grandes arriba y 4 medianas.',
            options: [
              WebsiteBlockFieldOption(value: 'large', label: 'Grande'),
              WebsiteBlockFieldOption(value: 'medium', label: 'Mediana'),
            ],
          ),
          WebsiteBlockFieldSchema(
            key: 'link',
            label: 'Enlace',
            type: WebsiteBlockFieldType.link,
            defaultValue: '/productos',
            actionRole: WebsiteActionRole.card,
            migrationAliases: ['ctaLink'],
          ),
        ],
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'subtitle', 'categories'],
      ),
    ],
  ),
  WebsiteBlockType.videoBanner: const WebsiteBlockDefinition(
    type: WebsiteBlockType.videoBanner,
    title: 'Video',
    description: 'Banner con video (web) o imagen fallback.',
    defaultData: {
      'title': 'Vive la experiencia',
      'subtitle': 'Equipamiento, servicio y comunidad ciclista',
      'imageUrl': null,
      'videoUrl': '',
      'videoFileUrl': '',
      'showCta': true,
      'ctaText': 'Ver productos',
      'ctaLink': '/productos',
      'actions': [
        {'type': 'navigate', 'label': 'Ver productos', 'to': '/productos'},
      ],
      'overlayOpacity': 0.5,
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Subtítulo',
        type: WebsiteBlockFieldType.textarea,
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'imageUrl',
        label: 'Imagen de fondo',
        type: WebsiteBlockFieldType.image,
        helpText: 'Se usa como fallback en móvil o si el video no carga.',
        mediaRole: WebsiteMediaRole.cover,
        supportsFocalPoint: true,
        supportsAltText: true,
        altTextKey: 'imageAltText',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.media,
        authoringSurfaces: {
          WebsiteAuthoringSurface.inline,
          WebsiteAuthoringSurface.contextSheet,
          WebsiteAuthoringSurface.inspector,
        },
      ),
      // The two video sources stay SHARED. A video is the block's subject,
      // not its presentation: a per-viewport source would be a second piece
      // of content, and the fallback image above already covers the case the
      // help text describes.
      WebsiteBlockFieldSchema(
        key: 'videoUrl',
        label: 'Enlace de YouTube',
        type: WebsiteBlockFieldType.text,
        helpText:
            'Si ingresas un YouTube URL, se limpiará el archivo de video.',
      ),
      WebsiteBlockFieldSchema(
        key: 'videoFileUrl',
        label: 'Archivo de video',
        type: WebsiteBlockFieldType.video,
        helpText:
            'Sube un MP4/WebM. Al subir un archivo, se limpiará el YouTube URL.',
      ),
      WebsiteBlockFieldSchema(
        key: 'showCta',
        label: 'Mostrar botón',
        type: WebsiteBlockFieldType.toggle,
        defaultValue: true,
        // Presentation of the action, not the action: whether the button is
        // shown may differ per viewport, while its label and destination
        // below stay shared.
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.action,
      ),
      WebsiteBlockFieldSchema(
        key: 'ctaText',
        label: 'Texto del botón',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.buttonLabel,
      ),
      WebsiteBlockFieldSchema(
        key: 'ctaLink',
        label: 'Enlace del botón',
        type: WebsiteBlockFieldType.link,
        defaultValue: '/productos',
        actionRole: WebsiteActionRole.primary,
        actionLabelKey: 'ctaText',
        actionVariantKey: 'actionVariant',
      ),
      WebsiteBlockFieldSchema(
        key: 'overlayOpacity',
        label: 'Cuánto se oscurece',
        type: WebsiteBlockFieldType.number,
        min: 0,
        max: 1,
        step: 0.1,
        defaultValue: 0.5,
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.color,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'subtitle', 'imageUrl'],
      ),
      WebsiteBlockControlSection(
        id: 'video',
        label: 'Video',
        fieldKeys: ['videoUrl', 'videoFileUrl'],
      ),
      WebsiteBlockControlSection(
        id: 'cta',
        label: 'Botón',
        fieldKeys: ['showCta', 'ctaText', 'ctaLink'],
      ),
      WebsiteBlockControlSection(
        id: 'style',
        label: 'Estilo',
        fieldKeys: ['overlayOpacity'],
      ),
    ],
  ),
  // Una franja oscura y baja: la etiqueta en versalitas y los nombres en
  // fila con la tipografía de títulos (marcas, sucursales o garantías). Los
  // nombres van como texto y no como logos: para logos está «Logos de
  // Marcas». Una foto de fondo guardada se sigue dibujando bajo un velo.
  WebsiteBlockType.partnersBanner: const WebsiteBlockDefinition(
    type: WebsiteBlockType.partnersBanner,
    title: 'Franja de marcas',
    description:
        'Una franja oscura con los nombres de las marcas que trabajas, o de tus '
        'sucursales o garantías.',
    defaultData: {
      'title': 'Marcas que trabajamos',
      'imageUrl': null,
      'items': [
        {'label': 'Shimano'},
        {'label': 'SRAM'},
        {'label': 'Maxxis'},
        {'label': 'KMC'},
      ],
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Etiqueta',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.caption,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'items',
        label: 'Nombres',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Nombre',
        minItems: 1,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'label',
            label: 'Texto',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Marca',
            textRole: WebsiteTextRole.heading,
            supportsFormatting: true,
          ),
        ],
      ),
      WebsiteBlockFieldSchema(
        key: 'imageUrl',
        label: 'Imagen de fondo',
        type: WebsiteBlockFieldType.image,
        mediaRole: WebsiteMediaRole.cover,
        supportsFocalPoint: true,
        supportsAltText: true,
        altTextKey: 'imageAltText',
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.media,
        authoringSurfaces: {
          WebsiteAuthoringSurface.inline,
          WebsiteAuthoringSurface.contextSheet,
          WebsiteAuthoringSurface.inspector,
        },
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'items'],
      ),
      WebsiteBlockControlSection(
        id: 'media',
        label: 'Fondo',
        fieldKeys: ['imageUrl'],
      ),
    ],
  ),
  WebsiteBlockType.brandLogos: const WebsiteBlockDefinition(
    type: WebsiteBlockType.brandLogos,
    title: 'Logos de marcas',
    description: 'Carrusel/cuadrícula de logos de marcas.',
    defaultData: {
      'title': 'Marcas',
      'logoSize': 'medium',
      'brands': <Map<String, dynamic>>[],
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'logoSize',
        label: 'Tamaño de logos',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'medium',
        options: [
          WebsiteBlockFieldOption(value: 'small', label: 'Pequeño'),
          WebsiteBlockFieldOption(value: 'medium', label: 'Mediano'),
          WebsiteBlockFieldOption(value: 'large', label: 'Grande'),
          WebsiteBlockFieldOption(value: 'xlarge', label: 'Extra grande'),
        ],
        // How big the row of logos reads is geometry, and a size that works
        // on a wide canvas is often wrong at 390. The brands themselves —
        // name, logo, link — stay shared: a logo identifies the brand, it is
        // not art direction.
        responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'brands',
        label: 'Marcas',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Marca',
        minItems: 1,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'name',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Marca',
          ),
          WebsiteBlockFieldSchema(
            key: 'imageUrl',
            label: 'Logo',
            type: WebsiteBlockFieldType.image,
            mediaRole: WebsiteMediaRole.logo,
            supportsAltText: true,
            altTextKey: 'altText',
          ),
          WebsiteBlockFieldSchema(
            key: 'link',
            label: 'Enlace',
            type: WebsiteBlockFieldType.link,
            actionRole: WebsiteActionRole.card,
          ),
        ],
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['title', 'brands'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['logoSize'],
      ),
    ],
  ),
  // Google Reviews queda entero compartido. `minRating` y `maxItems` son
  // filtros del negocio sobre una fuente externa —no presentación—: el
  // carrusel los aplica a las reseñas reales, y el resultado tiene que ser
  // el mismo en los tres dispositivos. El bloque tampoco tiene propiedad de
  // composición por dispositivo: tarjeta de 320 y alto de 280 fijos.
  WebsiteBlockType.googleReviews: const WebsiteBlockDefinition(
    type: WebsiteBlockType.googleReviews,
    title: 'Reseñas de Google',
    description: 'Carrusel de reseñas desde Google Business Profile.',
    defaultData: {'title': 'Reseñas', 'minRating': 4, 'maxItems': 8},
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
        formattingKey: 'titleFormatting',
      ),
      WebsiteBlockFieldSchema(
        key: 'minRating',
        label: 'Calificación mínima',
        type: WebsiteBlockFieldType.number,
        min: 1,
        max: 5,
        step: 1,
        defaultValue: 4,
      ),
      WebsiteBlockFieldSchema(
        key: 'maxItems',
        label: 'Máximo de reseñas',
        type: WebsiteBlockFieldType.number,
        min: 1,
        max: 20,
        step: 1,
        defaultValue: 8,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        description:
            'La conexión y sincronización se administran en Google. Aquí sólo se edita la presentación del bloque.',
        fieldKeys: ['title', 'minRating', 'maxItems'],
      ),
    ],
  ),
  // Ruta (2026-11-17, la guía «En bici a Lo Vásquez»): lo que se escribe es
  // la ruta —el trazado, el perfil y los puntos—; la distancia, la subida,
  // el punto más alto y la altura de cada punto se calculan de ahí en
  // `website_route_content.dart`, igual para el lienzo y el HTML. Ningún
  // valor inicial afirma una ruta: un bloque nuevo pide la suya.
  WebsiteBlockType.route: const WebsiteBlockDefinition(
    type: WebsiteBlockType.route,
    title: 'Ruta',
    description:
        'Un recorrido sobre su mapa, con la subida, el perfil de altura y '
        'los puntos del camino. Con varias salidas, cada lector elige la '
        'suya.',
    defaultData: {
      'pick_label': 'Desde dónde sales',
      'profile_title': 'El perfil',
      'map_image': '',
      'map_credit': '© colaboradores de OpenStreetMap',
      'destination': '',
      'destination_note': '',
      'source':
          'Alturas de satélite (SRTM), aproximadas. Ruta calculada sobre '
          'OpenStreetMap.',
      'places': [],
      'routes': [
        {
          'label': 'Desde …',
          'start': '',
          'start_label': '',
          'road': '',
          'climb': '',
          'summary': '',
          'points': '',
          'track': '',
          'profile': '',
        },
      ],
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'pick_label',
        label: 'Pregunta sobre las salidas',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'Desde dónde sales',
        helpText: 'Va sobre los botones cuando hay más de una salida.',
        textRole: WebsiteTextRole.caption,
      ),
      WebsiteBlockFieldSchema(
        key: 'profile_title',
        label: 'Título del perfil',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'El perfil',
        textRole: WebsiteTextRole.heading,
      ),
      WebsiteBlockFieldSchema(
        key: 'routes',
        label: 'Salidas',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Salida',
        minItems: 1,
        maxItems: 4,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'label',
            label: 'Botón',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Desde …',
            helpText: 'Lo que elige el lector: «Desde Viña».',
            textRole: WebsiteTextRole.buttonLabel,
          ),
          WebsiteBlockFieldSchema(
            key: 'start',
            label: 'Salida',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            helpText:
                'El punto de partida completo: «Plaza Sucre, Viña '
                'del Mar».',
          ),
          WebsiteBlockFieldSchema(
            key: 'start_label',
            label: 'Nombre en el mapa',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            helpText: 'Corto, como se lee en el mapa: «Viña del Mar».',
          ),
          WebsiteBlockFieldSchema(
            key: 'road',
            label: 'Camino',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            helpText: 'Por dónde va: «Agua Santa y Ruta 68».',
          ),
          WebsiteBlockFieldSchema(
            key: 'climb',
            label: 'La subida larga',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            helpText:
                'Su nombre; se marca en el perfil entre los dos '
                'kilómetros de abajo.',
          ),
          WebsiteBlockFieldSchema(
            key: 'climb_from',
            label: 'Empieza en el km',
            type: WebsiteBlockFieldType.number,
            min: 0,
            step: 0.1,
          ),
          WebsiteBlockFieldSchema(
            key: 'climb_to',
            label: 'Termina en el km',
            type: WebsiteBlockFieldType.number,
            min: 0,
            step: 0.1,
          ),
          WebsiteBlockFieldSchema(
            key: 'summary',
            label: 'El perfil en palabras',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: '',
            textRole: WebsiteTextRole.paragraph,
          ),
          WebsiteBlockFieldSchema(
            key: 'points',
            label: 'Puntos del camino',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: '',
            helpText:
                'Uno por línea: kilómetro | nombre | nota. Un tramo '
                'se escribe «1,7 a 9,1». La altura de cada punto sale del '
                'perfil.',
          ),
          WebsiteBlockFieldSchema(
            key: 'track',
            label: 'Trazado',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: '',
            helpText:
                'Un lugar por línea: latitud, longitud con punto '
                'decimal (-33.0250, -71.5522), de la salida al destino.',
          ),
          WebsiteBlockFieldSchema(
            key: 'profile',
            label: 'Perfil de altura',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: '',
            helpText:
                'Una muestra por línea: kilómetro, altura en metros '
                '(12.8, 370). La distancia, la subida y el punto más alto '
                'se calculan de aquí.',
          ),
        ],
      ),
      WebsiteBlockFieldSchema(
        key: 'destination',
        label: 'Destino',
        type: WebsiteBlockFieldType.text,
        defaultValue: '',
        helpText:
            'Donde terminan todas las salidas: «Santuario Lo '
            'Vásquez».',
      ),
      WebsiteBlockFieldSchema(
        key: 'destination_note',
        label: 'Nota del destino',
        type: WebsiteBlockFieldType.text,
        defaultValue: '',
        helpText:
            'Va junto a su kilómetro en el mapa: «km 78,8 de la Ruta '
            '68».',
      ),
      WebsiteBlockFieldSchema(
        key: 'map_image',
        label: 'Mapa base',
        type: WebsiteBlockFieldType.image,
        // Inline, not cover: the picture is placed by its degrees, so it
        // has no focal point to move.
        mediaRole: WebsiteMediaRole.inline,
        supportsAltText: true,
        altTextKey: 'map_image_alt',
        helpText:
            'Una imagen que cubre justo los grados de abajo; el '
            'trazado se dibuja encima.',
      ),
      WebsiteBlockFieldSchema(
        key: 'map_west',
        label: 'Longitud del borde izquierdo',
        type: WebsiteBlockFieldType.number,
        min: -180,
        max: 180,
        step: 0.001,
      ),
      WebsiteBlockFieldSchema(
        key: 'map_east',
        label: 'Longitud del borde derecho',
        type: WebsiteBlockFieldType.number,
        min: -180,
        max: 180,
        step: 0.001,
      ),
      WebsiteBlockFieldSchema(
        key: 'map_north',
        label: 'Latitud del borde de arriba',
        type: WebsiteBlockFieldType.number,
        min: -90,
        max: 90,
        step: 0.001,
      ),
      WebsiteBlockFieldSchema(
        key: 'map_south',
        label: 'Latitud del borde de abajo',
        type: WebsiteBlockFieldType.number,
        min: -90,
        max: 90,
        step: 0.001,
      ),
      WebsiteBlockFieldSchema(
        key: 'map_credit',
        label: 'Crédito del mapa',
        type: WebsiteBlockFieldType.text,
        defaultValue: '© colaboradores de OpenStreetMap',
        textRole: WebsiteTextRole.caption,
      ),
      WebsiteBlockFieldSchema(
        key: 'places',
        label: 'Nombres en el mapa',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Nombre',
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'name',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
          ),
          WebsiteBlockFieldSchema(
            key: 'position',
            label: 'Dónde',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            helpText: 'Latitud, longitud: -33.0601, -71.4380.',
          ),
          WebsiteBlockFieldSchema(
            key: 'kind',
            label: 'Qué es',
            type: WebsiteBlockFieldType.select,
            defaultValue: 'place',
            options: [
              WebsiteBlockFieldOption(value: 'place', label: 'Un lugar'),
              WebsiteBlockFieldOption(value: 'water', label: 'Agua'),
            ],
          ),
        ],
      ),
      WebsiteBlockFieldSchema(
        key: 'source',
        label: 'De dónde salen las alturas',
        type: WebsiteBlockFieldType.text,
        defaultValue: '',
        textRole: WebsiteTextRole.caption,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Salidas',
        fieldKeys: [
          'pick_label',
          'routes',
          'destination',
          'destination_note',
          'profile_title',
        ],
      ),
      WebsiteBlockControlSection(
        id: 'map',
        label: 'Mapa',
        description:
            'El mapa base cubre un rectángulo de grados; el trazado de '
            'cada salida se proyecta encima con esos bordes.',
        fieldKeys: [
          'map_image',
          'map_west',
          'map_east',
          'map_north',
          'map_south',
          'map_credit',
          'places',
          'source',
        ],
      ),
    ],
  ),
  // Imagen es una foto o un dibujo con rótulos que apuntan a sus partes. El
  // lugar de cada rótulo se guarda en porcentaje de la foto, una sola vez: el
  // teléfono la muestra más cerca, alrededor de su punto focal, y el rótulo
  // sigue sobre su parte (`website_figure_content.dart`).
  WebsiteBlockType.figure: const WebsiteBlockDefinition(
    type: WebsiteBlockType.figure,
    title: 'Imagen',
    description:
        'Una foto o un dibujo de lado a lado o en la columna, con rótulos '
        'que apuntan a sus partes y lo que es cada una debajo.',
    defaultData: {
      'image': '',
      'image_alt': '',
      'aspect': 'screen',
      'placement': 'full',
      'names_at': 'top',
      'marks': <Map<String, dynamic>>[],
      'caption': '',
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'image',
        label: 'Imagen',
        type: WebsiteBlockFieldType.image,
        mediaRole: WebsiteMediaRole.cover,
        supportsFocalPoint: true,
        supportsAltText: true,
        altTextKey: 'image_alt',
        helpText:
            'En el teléfono una imagen ancha se ve más cerca, alrededor del '
            'punto de encuadre.',
      ),
      WebsiteBlockFieldSchema(
        key: 'aspect',
        label: 'Forma',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'screen',
        options: [
          WebsiteBlockFieldOption(value: 'panorama', label: 'Panorámica (3:1)'),
          WebsiteBlockFieldOption(value: 'wide', label: 'Ancha (2:1)'),
          WebsiteBlockFieldOption(value: 'screen', label: 'Pantalla (16:9)'),
          WebsiteBlockFieldOption(value: 'photo', label: 'Foto (3:2)'),
          WebsiteBlockFieldOption(value: 'square', label: 'Cuadrada'),
        ],
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'placement',
        label: 'Ancho',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'full',
        options: [
          WebsiteBlockFieldOption(value: 'full', label: 'De borde a borde'),
          WebsiteBlockFieldOption(value: 'column', label: 'En la columna'),
        ],
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'caption',
        label: 'Pie de la imagen',
        type: WebsiteBlockFieldType.text,
        defaultValue: '',
        textRole: WebsiteTextRole.caption,
      ),
      WebsiteBlockFieldSchema(
        key: 'names_at',
        label: 'Los rótulos van',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'top',
        options: [
          WebsiteBlockFieldOption(value: 'top', label: 'Arriba'),
          WebsiteBlockFieldOption(value: 'bottom', label: 'Abajo'),
        ],
        propertyFamily: WebsiteResponsivePropertyFamily.geometry,
      ),
      WebsiteBlockFieldSchema(
        key: 'marks',
        label: 'Rótulos',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Rótulo',
        maxItems: 8,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'label',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Nombre',
            helpText: 'Corto: una a tres palabras.',
          ),
          WebsiteBlockFieldSchema(
            key: 'x',
            label: 'Desde la izquierda (%)',
            type: WebsiteBlockFieldType.number,
            min: 0,
            max: 100,
            step: 0.5,
            defaultValue: 50,
          ),
          WebsiteBlockFieldSchema(
            key: 'y',
            label: 'Desde arriba (%)',
            type: WebsiteBlockFieldType.number,
            min: 0,
            max: 100,
            step: 0.5,
            defaultValue: 50,
          ),
          WebsiteBlockFieldSchema(
            key: 'text',
            label: 'Qué es',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: '',
            helpText: 'Se lee debajo de la imagen.',
            textRole: WebsiteTextRole.paragraph,
          ),
        ],
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Imagen',
        fieldKeys: ['image', 'aspect', 'placement', 'caption'],
      ),
      WebsiteBlockControlSection(
        id: 'marks',
        label: 'Rótulos',
        fieldKeys: ['names_at', 'marks'],
      ),
    ],
  ),
  // Tabla: las filas se escriben una por línea y las celdas se separan con
  // «|», como los puntos de la Ruta (`website_table_content.dart`). Con una
  // foto por columna compara cosas.
  WebsiteBlockType.table: const WebsiteBlockDefinition(
    type: WebsiteBlockType.table,
    title: 'Tabla',
    description:
        'Filas y columnas. Con una foto en cada columna sirve para comparar '
        'dos o tres cosas.',
    defaultData: {
      'title': '',
      'text': '',
      'first_column': 'data',
      'columns': [
        {'label': 'Columna', 'image': '', 'image_alt': ''},
        {'label': 'Columna', 'image': '', 'image_alt': ''},
      ],
      'rows': 'Celda | Celda\nCelda | Celda',
      'caption': '',
    },
    fields: [
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        defaultValue: '',
        textRole: WebsiteTextRole.heading,
      ),
      WebsiteBlockFieldSchema(
        key: 'text',
        label: 'Texto',
        type: WebsiteBlockFieldType.textarea,
        defaultValue: '',
        textRole: WebsiteTextRole.paragraph,
      ),
      WebsiteBlockFieldSchema(
        key: 'columns',
        label: 'Columnas',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Columna',
        minItems: 2,
        maxItems: 5,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'label',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Columna',
          ),
          WebsiteBlockFieldSchema(
            key: 'image',
            label: 'Foto',
            type: WebsiteBlockFieldType.image,
            mediaRole: WebsiteMediaRole.inline,
            supportsAltText: true,
            altTextKey: 'image_alt',
          ),
        ],
      ),
      WebsiteBlockFieldSchema(
        key: 'rows',
        label: 'Filas',
        type: WebsiteBlockFieldType.textarea,
        defaultValue: '',
        helpText: 'Una por línea, con sus celdas separadas por «|».',
      ),
      WebsiteBlockFieldSchema(
        key: 'first_column',
        label: 'La primera columna',
        type: WebsiteBlockFieldType.select,
        defaultValue: 'data',
        options: [
          WebsiteBlockFieldOption(value: 'data', label: 'Es un dato más'),
          WebsiteBlockFieldOption(value: 'names', label: 'Nombra la fila'),
        ],
      ),
      WebsiteBlockFieldSchema(
        key: 'caption',
        label: 'Pie de la tabla',
        type: WebsiteBlockFieldType.text,
        defaultValue: '',
        textRole: WebsiteTextRole.caption,
      ),
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: [
          'title',
          'text',
          'columns',
          'rows',
          'first_column',
          'caption',
        ],
      ),
    ],
  ),
  // Equipo se revisó como candidato a media responsive y se descartó con
  // razón verdadera: la foto se dibuja en un círculo de 96 px con
  // `BoxFit.cover` y alineación central en escritorio, tablet y móvil, así
  // que no hay reencuadre que resolver; un asset por viewport sólo podría
  // cambiar de sujeto, y el alt de la persona es compartido. Sigue
  // compartida hasta que el marco cambie por dispositivo.
  WebsiteBlockType.team: const WebsiteBlockDefinition(
    type: WebsiteBlockType.team,
    title: 'Equipo',
    description:
        'Presenta a los mecánicos del taller: foto, nombre, cargo y especialidad.',
    defaultData: {
      'eyebrow': 'Equipo',
      'title': 'Quién arregla tu bici',
      'description': '',
      'tone': 'light',
      'members': [
        {
          'name': 'Nombre',
          'role': 'Jefe de taller',
          'bio': 'Una línea sobre su especialidad.',
          'avatarUrl': null,
        },
        {
          'name': 'Nombre',
          'role': 'Mecánico',
          'bio': 'Una línea sobre su especialidad.',
          'avatarUrl': null,
        },
      ],
    },
    fields: [
      _sectionEyebrowField,
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'description',
        label: 'Nota',
        type: WebsiteBlockFieldType.textarea,
        migrationAliases: ['subtitle'],
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'members',
        label: 'Integrantes',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Integrante',
        migrationAliases: ['team', 'items'],
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'name',
            label: 'Nombre',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Integrante',
            textRole: WebsiteTextRole.heading,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'role',
            label: 'Rol',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Cargo',
            textRole: WebsiteTextRole.caption,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'bio',
            label: 'Descripción',
            type: WebsiteBlockFieldType.textarea,
            defaultValue: 'Resumen profesional',
            textRole: WebsiteTextRole.paragraph,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'avatarUrl',
            label: 'Foto',
            type: WebsiteBlockFieldType.image,
            mediaRole: WebsiteMediaRole.avatar,
            supportsAltText: true,
            altTextKey: 'avatarAltText',
            migrationAliases: ['image'],
          ),
          WebsiteBlockFieldSchema(
            key: 'instagram',
            label: 'Instagram',
            type: WebsiteBlockFieldType.link,
            actionRole: WebsiteActionRole.card,
          ),
          WebsiteBlockFieldSchema(
            key: 'linkedin',
            label: 'LinkedIn',
            type: WebsiteBlockFieldType.link,
            actionRole: WebsiteActionRole.card,
          ),
        ],
      ),
      _sectionToneLight,
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['eyebrow', 'title', 'description', 'members'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['tone'],
      ),
    ],
  ),
  // Indicadores es una sección: antetítulo, título y nota arriba, y las
  // cifras en fila separadas por líneas (dos columnas en el teléfono). La
  // composición sale del ancho del bloque y no persiste nada por viewport:
  // valor, sufijo y etiqueta son el dato del logro, y personalizarlos por
  // dispositivo sería publicar tres cifras distintas. El ícono de cada cifra
  // se dejó de dibujar con el diseño de secciones (2026-10-07): la cifra es
  // la imagen; un `icon` guardado se conserva sin efecto.
  WebsiteBlockType.stats: const WebsiteBlockDefinition(
    type: WebsiteBlockType.stats,
    title: 'Indicadores',
    description:
        'Cifras del taller en una banda: la nota y las reseñas en Google, y '
        'las que escribas.',
    defaultData: {
      'eyebrow': 'El taller en números',
      'title': 'Lo que dicen los ciclistas',
      'subtitle': '',
      'tone': 'dark',
      // The two figures the store has for sure, read from the Google sync.
      // A written figure is the operator's to add: none is invented here.
      'metrics': [
        {
          'source': 'google_rating',
          'value': '',
          'suffix': '★',
          'label': 'de nota en Google',
        },
        {
          'source': 'google_reviews',
          'value': '',
          'suffix': '',
          'label': 'reseñas en Google',
        },
      ],
    },
    fields: [
      _sectionEyebrowField,
      WebsiteBlockFieldSchema(
        key: 'title',
        label: 'Título',
        type: WebsiteBlockFieldType.text,
        textRole: WebsiteTextRole.heading,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'subtitle',
        label: 'Nota',
        type: WebsiteBlockFieldType.text,
        helpText: 'Una línea junto al título, como la dirección del taller.',
        textRole: WebsiteTextRole.paragraph,
        supportsFormatting: true,
      ),
      WebsiteBlockFieldSchema(
        key: 'metrics',
        label: 'Cifras',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Cifra',
        migrationAliases: ['stats', 'items'],
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'source',
            label: 'Cifra',
            type: WebsiteBlockFieldType.select,
            defaultValue: 'written',
            helpText:
                'La nota y las reseñas se leen de la sincronización con '
                'Google y se actualizan solas; el valor escrito queda de '
                'respaldo.',
            options: [
              WebsiteBlockFieldOption(
                value: 'written',
                label: 'La que escribo',
              ),
              WebsiteBlockFieldOption(
                value: 'google_rating',
                label: 'La nota en Google',
              ),
              WebsiteBlockFieldOption(
                value: 'google_reviews',
                label: 'Las reseñas en Google',
              ),
            ],
          ),
          WebsiteBlockFieldSchema(
            key: 'value',
            label: 'Valor',
            type: WebsiteBlockFieldType.text,
            defaultValue: '0',
            textRole: WebsiteTextRole.statValue,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'suffix',
            label: 'Sufijo',
            type: WebsiteBlockFieldType.text,
            defaultValue: '',
            helpText: 'Va junto al valor en el color de acento: +, %, ★.',
            textRole: WebsiteTextRole.statValue,
            supportsFormatting: true,
          ),
          WebsiteBlockFieldSchema(
            key: 'label',
            label: 'Etiqueta',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'qué cuenta esta cifra',
            textRole: WebsiteTextRole.caption,
            supportsFormatting: true,
          ),
        ],
      ),
      _sectionToneDark,
    ],
    controlSections: [
      WebsiteBlockControlSection(
        id: 'content',
        label: 'Contenido',
        fieldKeys: ['eyebrow', 'title', 'subtitle', 'metrics'],
      ),
      WebsiteBlockControlSection(
        id: 'layout',
        label: 'Diseño',
        fieldKeys: ['tone'],
      ),
    ],
  ),
  // El footer de la tienda NO es este bloque. El pie real es chrome del
  // sitio: lo compone `PublicStoreLayout` desde los settings del sitio
  // (pending→saved) y `WebsiteNavigation`, y elige su versión de escritorio
  // o de teléfono sólo por ancho. Este tipo de bloque existe en el registro
  // como cierre de página y su renderer sólo reserva alto; sus campos no
  // llegan a la tienda. Por eso queda entero compartido: declarar aquí una
  // propiedad responsive crearía un segundo dueño del pie y una superficie
  // persistida que nadie dibuja. Contratos:
  // `website_conversion_responsive_policies_test.dart`.
  WebsiteBlockType.footer: WebsiteBlockDefinition(
    type: WebsiteBlockType.footer,
    title: 'Pie de página',
    description:
        'Cierra la página con datos de contacto, links rápidos y redes sociales.',
    defaultData: {
      'companyName': 'Vinabike',
      'copyright':
          '© ${DateTime.now().year} Vinabike. Todos los derechos reservados.',
      'columns': [
        {
          'title': 'Contacto',
          'items': [
            {'label': '+56 9 1234 5678', 'link': 'tel:+56912345678'},
            {
              'label': 'contacto@vinabike.cl',
              'link': 'mailto:contacto@vinabike.cl',
            },
            {'label': 'Santiago, Chile', 'link': ''},
          ],
        },
        {
          'title': 'Servicios',
          'items': [
            {'label': 'Mantenciones', 'link': '/servicios'},
            {'label': 'Bike fitting', 'link': '/servicios'},
            {'label': 'Venta de repuestos', 'link': '/productos'},
          ],
        },
        {
          'title': 'Redes sociales',
          'items': [
            {'label': 'Instagram', 'link': 'https://instagram.com'},
            {'label': 'Strava', 'link': 'https://strava.com'},
            {'label': 'Facebook', 'link': 'https://facebook.com'},
          ],
        },
      ],
    },
    fields: const [
      WebsiteBlockFieldSchema(
        key: 'companyName',
        label: 'Nombre de la empresa',
        type: WebsiteBlockFieldType.text,
        defaultValue: 'Vinabike',
      ),
      WebsiteBlockFieldSchema(
        key: 'copyright',
        label: 'Texto de copyright',
        type: WebsiteBlockFieldType.text,
        defaultValue: '© 2025 Vinabike. Todos los derechos reservados.',
      ),
      WebsiteBlockFieldSchema(
        key: 'columns',
        label: 'Columnas',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Columna',
        minItems: 1,
        maxItems: 4,
        itemFields: [
          WebsiteBlockFieldSchema(
            key: 'title',
            label: 'Título de la columna',
            type: WebsiteBlockFieldType.text,
            defaultValue: 'Sección',
          ),
          WebsiteBlockFieldSchema(
            key: 'items',
            label: 'Enlaces',
            type: WebsiteBlockFieldType.repeater,
            itemLabel: 'Enlace',
            itemFields: [
              WebsiteBlockFieldSchema(
                key: 'label',
                label: 'Texto',
                type: WebsiteBlockFieldType.text,
                defaultValue: 'Link',
              ),
              WebsiteBlockFieldSchema(
                key: 'link',
                label: 'Destino',
                type: WebsiteBlockFieldType.link,
                defaultValue: '',
                actionRole: WebsiteActionRole.navigation,
              ),
            ],
          ),
        ],
      ),
    ],
    controlSections: const [
      WebsiteBlockControlSection(
        id: 'branding',
        label: 'Marca',
        fieldKeys: ['companyName', 'copyright'],
      ),
      WebsiteBlockControlSection(
        id: 'columns',
        label: 'Columnas de enlaces',
        fieldKeys: ['columns'],
      ),
    ],
  ),
};

/// The field schema of a block type, as the editor's registry resolves it:
/// the baked-in schema (only `canvas` has none, and no marketplace file gives
/// it one).
List<WebsiteBlockFieldSchema> websiteBlockFieldsFor(WebsiteBlockType type) =>
    websiteBaseBlockDefinitions[type]?.fields ??
    const <WebsiteBlockFieldSchema>[];
