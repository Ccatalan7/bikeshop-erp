/// Canonical set of supported website block types for the visual editor
/// and the public storefront renderer. Serialized name is always the enum's
/// Dart name (e.g. `hero`, `pricing`, `faq`).
enum WebsiteBlockType {
  hero,
  carousel,

  /// Free-position canvas section (Wix-like)
  canvas,

  /// Simple text element (freeform text section)
  text,

  /// Button element (CTA button with link)
  button,

  /// Horizontal divider/separator
  divider,
  products,
  services,
  about,
  testimonials,
  features,
  cta,
  gallery,
  contact,
  faq,
  pricing,
  team,
  stats,
  footer,
  // New modern blocks
  categoryGrid, // Large image cards for categories (MTB, Road, Kids, etc.)
  videoBanner, // Full-width video/image banner section
  partnersBanner, // Dark banner with text list (partners, locations)
  brandLogos, // Brand logos carousel/grid (like Commencal's accessory brands)
  googleReviews, // Google Reviews Carousel

  /// A route on its base map, with its climb, its height profile and its
  /// points; with several starts the reader picks theirs (2026-11-17,
  /// `website_route_content.dart`).
  route,

  /// A photo or a drawing with names that point at its parts and what each
  /// one is under it (2026-12-31, `website_figure_content.dart`).
  figure,

  /// Rows and columns, with a photo over a column when things are compared
  /// (2026-12-31, `website_table_content.dart`).
  table,
}

extension WebsiteBlockTypeX on WebsiteBlockType {
  String get serialized => name;

  /// Where the editor's «Agregar» lists it.
  String get editorCategory => switch (this) {
        WebsiteBlockType.hero ||
        WebsiteBlockType.carousel ||
        WebsiteBlockType.canvas =>
          'Portadas',
        WebsiteBlockType.text ||
        WebsiteBlockType.button ||
        WebsiteBlockType.divider =>
          'Texto y botones',
        WebsiteBlockType.products ||
        WebsiteBlockType.categoryGrid ||
        WebsiteBlockType.about ||
        WebsiteBlockType.services ||
        WebsiteBlockType.features ||
        WebsiteBlockType.table ||
        WebsiteBlockType.route =>
          'Contenido',
        WebsiteBlockType.figure ||
        WebsiteBlockType.gallery ||
        WebsiteBlockType.videoBanner ||
        WebsiteBlockType.brandLogos ||
        WebsiteBlockType.partnersBanner =>
          'Fotos y videos',
        WebsiteBlockType.testimonials ||
        WebsiteBlockType.googleReviews ||
        WebsiteBlockType.team ||
        WebsiteBlockType.stats =>
          'Clientes y equipo',
        WebsiteBlockType.cta ||
        WebsiteBlockType.pricing ||
        WebsiteBlockType.contact ||
        WebsiteBlockType.faq =>
          'Contacto y venta',
        WebsiteBlockType.footer => 'Todo el sitio',
      };
}

WebsiteBlockType parseWebsiteBlockType(
  String raw, {
  WebsiteBlockType fallback = WebsiteBlockType.hero,
}) {
  final normalised = raw.trim();
  for (final value in WebsiteBlockType.values) {
    // Case-insensitive comparison to handle both "categoryGrid" and "categorygrid"
    if (value.name.toLowerCase() == normalised.toLowerCase()) {
      return value;
    }
  }
  return fallback;
}
