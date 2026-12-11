import 'website_block_definition.dart';
import 'website_block_type.dart';
import 'website_collage.dart';

/// The size of a block's content (`contentScale`): which blocks have one,
/// within which limits, and the value a drawing uses.
///
/// A block's bottom edge used to write a minimum height on every family, and
/// on most of them that only added empty space above and below a content
/// that stayed the same (owner, 2026-12-10: «lo único que hace… es ponerle
/// más franja… ¿por qué el contenido no se adapta a la nueva altura?», and
/// of every block: «toda implementación, recuadro o elemento del sitio debe
/// ser ajustable y se debe ajustar al recuadro de sus contenedores»). A
/// block that does not fill a height of its own takes a scale instead: what
/// it holds —its letters, cards, photos and the space between them— is drawn
/// that many times its design size, in the same column of the page, and the
/// block is as tall as its content. The space around it is the padding's and
/// the gap's.
///
/// The Flutter canvas and the HTML storefront read the value here, so both
/// draw the same block.
abstract final class WebsiteBlockContentScale {
  /// The design's own size.
  static const double standard = 1.0;

  /// Whether a block of [type] holding [data] grows with its scale: every
  /// block but a carousel and a canvas (composed at a height), a line, the
  /// footer, and a collage, a composition of fixed proportions.
  static bool appliesTo(WebsiteBlockType? type, Map<String, dynamic> data) =>
      switch (type) {
        null ||
        WebsiteBlockType.carousel ||
        WebsiteBlockType.canvas ||
        WebsiteBlockType.divider ||
        WebsiteBlockType.footer =>
          false,
        WebsiteBlockType.gallery => !websiteGalleryIsCollage(data),
        _ => true,
      };

  /// Whether the block has a height of its own and its size is that of the
  /// words on it (a hero's, a video's): its bottom edge writes both, the
  /// words growing with the height (owner, 2026-12-10: «si ese contenido
  /// fuera adaptable, también se adaptaría al nuevo alto del bloque»).
  static bool goesWithHeight(WebsiteBlockType? type) =>
      type == WebsiteBlockType.hero || type == WebsiteBlockType.videoBanner;

  /// Whether the size enlarges the block as a whole, as a magnifier would
  /// (the storefront's `zoom`): every block with a size but a ribbon, whose
  /// photos, words and speed each go with it in their own way, and one that
  /// has a height of its own.
  static bool magnifies(WebsiteBlockType? type, Map<String, dynamic> data) =>
      appliesTo(type, data) &&
      !goesWithHeight(type) &&
      !(type == WebsiteBlockType.gallery && _isRibbon(data));

  /// The limits of the scale of a block of [type] holding [data]. A ribbon
  /// keeps its text beside its photos: under 0.6 the text does not fit.
  static ({double min, double max}) rangeFor(
    WebsiteBlockType? type,
    Map<String, dynamic> data,
  ) {
    final field = WebsiteBlockMetaFields.contentScale;
    final min = field.min!.toDouble();
    final max = field.max!.toDouble();
    return switch (type) {
      WebsiteBlockType.gallery when _isRibbon(data) => (min: 0.6, max: 1.6),
      WebsiteBlockType.brandLogos => (min: min, max: max),
      _ => (min: min, max: 2.0),
    };
  }

  /// The scale a drawing of a block of [type] uses, from [data] as projected
  /// for the viewport: [standard] for a family that has none, or without a
  /// valid value; otherwise inside the family's limits.
  static double resolve(WebsiteBlockType? type, Map<String, dynamic> data) {
    if (!appliesTo(type, data)) return standard;
    final raw = data[WebsiteBlockMetaFields.contentScale.key];
    final value = switch (raw) {
      final num value when value.isFinite && value > 0 => value.toDouble(),
      final String text => double.tryParse(text.trim()),
      _ => null,
    };
    if (value == null || !value.isFinite || value <= 0) return standard;
    final range = rangeFor(type, data);
    // Two decimals: the page, the panel and both drawings say the same.
    return (value.clamp(range.min, range.max) * 100).round() / 100;
  }

  static bool _isRibbon(Map<String, dynamic> data) =>
      data['layout']?.toString().trim().toLowerCase() == 'ribbon';
}
