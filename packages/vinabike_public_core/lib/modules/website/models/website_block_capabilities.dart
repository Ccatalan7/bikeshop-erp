import 'website_block_geometry.dart';
import 'website_block_type.dart';

enum WebsiteBlockControlMode {
  genericSchema,
  custom,
  hybrid,
  specialElement,
  fallbackRenderer,
}

enum WebsiteBlockSaveMode {
  staged,
  mixed,
  operationalImmediate,
  noContentConfig,
}

enum WebsiteEditorCapability {
  sidePanelEditing,
  inlineEditing,
  inlineText,
  formattedText,
  textOnly,
  linkAction,
  coverMedia,
  inlineMedia,
  repeater,
  structuredList,
  productData,
  themeTokens,
  responsiveVisibility,
  responsiveFocalPoint,
  animation,
  externalSync,
  specialElement,
}

enum WebsiteEditorGap {
  missingExplicitEditableRenderer,
  nonPersistedTextFormatting,
  missingTextStyleInspector,
  blockLocalTextToolbar,
  missingCoverMediaControl,
  missingInlineMediaControl,
  missingMediaMetadata,
  shallowRepeater,
  missingActionModel,
  mixedSaveSemantics,
  incompleteThemeConsumption,
  unsupportedFontRegistry,
  missingResponsiveOverrides,
}

class WebsiteBlockCapabilityProfile {
  const WebsiteBlockCapabilityProfile({
    required this.type,
    required this.controlMode,
    required this.saveMode,
    required this.hasExplicitEditableRenderer,
    required this.capabilities,
    this.heightBehavior = WebsitePageBlockHeightBehavior.intrinsic,
    this.usesSharedContentRendererInEdit = false,
    this.gaps = const <WebsiteEditorGap>{},
  });

  final WebsiteBlockType type;
  final WebsiteBlockControlMode controlMode;
  final WebsiteBlockSaveMode saveMode;
  final bool hasExplicitEditableRenderer;
  final Set<WebsiteEditorCapability> capabilities;

  /// How a persisted `blockHeight` constrains the block. Only a family
  /// whose drawing fills a height has one: a photo or a video that covers
  /// it (hero, carousel, canvas, video: exact) or a band with a ground of
  /// its own (call to action, partners: a minimum). Every other family is
  /// as tall as its content (2026-12-10): a minimum there only added empty
  /// space, which is the padding's job, and the families whose content can
  /// grow take a size instead (`WebsiteBlockContentScale`).
  final WebsitePageBlockHeightBehavior heightBehavior;
  final bool usesSharedContentRendererInEdit;
  final Set<WebsiteEditorGap> gaps;

  bool get usesLegacyDedicatedRenderer => hasExplicitEditableRenderer;

  bool get needsEditableRendererWork => usesLegacyDedicatedRenderer;

  bool get hasMixedSaveSemantics => saveMode == WebsiteBlockSaveMode.mixed;

  bool supports(WebsiteEditorCapability capability) =>
      capabilities.contains(capability);

  bool hasGap(WebsiteEditorGap gap) => gaps.contains(gap);
}

class WebsiteBlockCapabilityRegistry {
  const WebsiteBlockCapabilityRegistry._();

  static const Map<WebsiteBlockType, WebsiteBlockCapabilityProfile> _profiles =
      <WebsiteBlockType, WebsiteBlockCapabilityProfile>{
        WebsiteBlockType.hero: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.hero,
          controlMode: WebsiteBlockControlMode.hybrid,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.exact,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.formattedText,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.coverMedia,
            WebsiteEditorCapability.responsiveFocalPoint,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.carousel: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.carousel,
          controlMode: WebsiteBlockControlMode.custom,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.exact,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.formattedText,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.coverMedia,
            WebsiteEditorCapability.repeater,
            WebsiteEditorCapability.responsiveFocalPoint,
            WebsiteEditorCapability.animation,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.canvas: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.canvas,
          controlMode: WebsiteBlockControlMode.custom,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.exact,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.coverMedia,
            WebsiteEditorCapability.inlineMedia,
            WebsiteEditorCapability.responsiveFocalPoint,
            WebsiteEditorCapability.structuredList,
            WebsiteEditorCapability.animation,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.text: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.text,
          controlMode: WebsiteBlockControlMode.hybrid,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.intrinsic,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.formattedText,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.button: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.button,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.intrinsic,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.textOnly,
            WebsiteEditorCapability.linkAction,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.divider: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.divider,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.intrinsic,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.themeTokens,
          },
        ),
        WebsiteBlockType.products: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.products,
          controlMode: WebsiteBlockControlMode.custom,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.productData,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.themeTokens,
          },
        ),
        WebsiteBlockType.services: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.services,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.about: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.about,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.formattedText,
            WebsiteEditorCapability.inlineMedia,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.testimonials: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.testimonials,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.features: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.features,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.cta: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.cta,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.minimum,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.formattedText,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.coverMedia,
            WebsiteEditorCapability.responsiveFocalPoint,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.gallery: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.gallery,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.inlineMedia,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.contact: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.contact,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.faq: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.faq,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.pricing: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.pricing,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
            WebsiteEditorCapability.linkAction,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.team: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.team,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.inlineMedia,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.stats: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.stats,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
            WebsiteEditorCapability.animation,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.footer: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.footer,
          controlMode: WebsiteBlockControlMode.specialElement,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.intrinsic,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.structuredList,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.specialElement,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.categoryGrid: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.categoryGrid,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.coverMedia,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.videoBanner: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.videoBanner,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.exact,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.coverMedia,
          },
        ),
        WebsiteBlockType.partnersBanner: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.partnersBanner,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          heightBehavior: WebsitePageBlockHeightBehavior.minimum,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
            WebsiteEditorCapability.coverMedia,
            WebsiteEditorCapability.responsiveFocalPoint,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        WebsiteBlockType.brandLogos: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.brandLogos,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.inlineMedia,
            WebsiteEditorCapability.linkAction,
            WebsiteEditorCapability.repeater,
          },
        ),
        WebsiteBlockType.googleReviews: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.googleReviews,
          controlMode: WebsiteBlockControlMode.custom,
          saveMode: WebsiteBlockSaveMode.operationalImmediate,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.externalSync,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        // Ruta (2026-11-17): todo se escribe en el panel —salidas, trazado,
        // perfil, puntos y mapa— y se guarda con el resto de la página; las
        // cifras que muestra se calculan, no se editan.
        WebsiteBlockType.route: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.route,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineMedia,
            WebsiteEditorCapability.repeater,
            WebsiteEditorCapability.structuredList,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        // Imagen (2026-12-31): la foto se cambia en la página y sus rótulos,
        // en el panel, con su lugar en porcentaje de la foto.
        WebsiteBlockType.figure: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.figure,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.inlineMedia,
            WebsiteEditorCapability.repeater,
          },
          gaps: <WebsiteEditorGap>{},
        ),
        // Tabla (2026-12-31): las filas se escriben una por línea, como los
        // puntos de la Ruta.
        WebsiteBlockType.table: WebsiteBlockCapabilityProfile(
          type: WebsiteBlockType.table,
          controlMode: WebsiteBlockControlMode.genericSchema,
          saveMode: WebsiteBlockSaveMode.staged,
          hasExplicitEditableRenderer: false,
          usesSharedContentRendererInEdit: true,
          capabilities: <WebsiteEditorCapability>{
            WebsiteEditorCapability.sidePanelEditing,
            WebsiteEditorCapability.inlineText,
            WebsiteEditorCapability.repeater,
            WebsiteEditorCapability.structuredList,
          },
          gaps: <WebsiteEditorGap>{},
        ),
      };

  static Iterable<WebsiteBlockCapabilityProfile> get all =>
      WebsiteBlockType.values.map(profileFor);

  static WebsiteBlockCapabilityProfile profileFor(WebsiteBlockType type) {
    final profile = _profiles[type];
    if (profile == null) {
      throw StateError('Missing website block capability profile for $type');
    }
    return profile;
  }

  static List<WebsiteBlockType> missingProfileTypes() => WebsiteBlockType.values
      .where((type) => !_profiles.containsKey(type))
      .toList();

  static List<WebsiteBlockType> typesWithoutExplicitEditableRenderer() => all
      .where((profile) => !profile.hasExplicitEditableRenderer)
      .map((profile) => profile.type)
      .toList();

  static List<WebsiteBlockType> blockTypesNeedingRendererWork() => all
      .where((profile) => profile.needsEditableRendererWork)
      .map((profile) => profile.type)
      .toList();

  static List<WebsiteBlockType> typesUsingSharedContentRendererInEdit() => all
      .where((profile) => profile.usesSharedContentRendererInEdit)
      .map((profile) => profile.type)
      .toList();

  static List<WebsiteBlockType> typesUsingLegacyDedicatedRenderer() => all
      .where((profile) => profile.usesLegacyDedicatedRenderer)
      .map((profile) => profile.type)
      .toList();

  static List<WebsiteBlockType> typesWithMixedSaveSemantics() => all
      .where((profile) => profile.hasMixedSaveSemantics)
      .map((profile) => profile.type)
      .toList();
}

/// Whether a block of [type] spans the whole page width when its data does
/// not say (`fullBleed`). The Flutter page composition and the HTML
/// storefront read it here. The section blocks (stats, services, plans,
/// testimonials, gallery, team, questions, call to action, contact) are
/// bands of the page since the sections design (2026-10-07): their
/// background runs to the edges and they keep their own content to a
/// centered column.
bool websiteBlockDefaultFullBleed(WebsiteBlockType? type) => switch (type) {
  WebsiteBlockType.hero ||
  WebsiteBlockType.carousel ||
  WebsiteBlockType.categoryGrid ||
  WebsiteBlockType.videoBanner ||
  WebsiteBlockType.partnersBanner ||
  WebsiteBlockType.stats ||
  WebsiteBlockType.services ||
  WebsiteBlockType.pricing ||
  WebsiteBlockType.testimonials ||
  WebsiteBlockType.gallery ||
  WebsiteBlockType.team ||
  WebsiteBlockType.faq ||
  WebsiteBlockType.cta ||
  WebsiteBlockType.contact ||
  // The map runs to the window's edge; its columns line up inside.
  WebsiteBlockType.route ||
  // The picture does too, unless it is kept to its column.
  WebsiteBlockType.figure ||
  // The rows line up with the page's column, as the other sections do.
  WebsiteBlockType.table => true,
  _ => false,
};
