import 'website_block_registry.dart';
import 'website_block_type.dart';

/// How the editor names a section of a page wherever it lists them: what
/// kind it is, and its own words, so two banners in a row are told apart.
abstract final class WebsiteBlockOutline {
  static WebsiteBlockType? type(String raw) {
    final normalised = raw.trim().toLowerCase();
    if (normalised.isEmpty) return null;
    for (final type in WebsiteBlockType.values) {
      if (type.name.toLowerCase() == normalised) return type;
    }
    return null;
  }

  static String typeOf(Map<String, dynamic> block) =>
      (block['block_type'] ?? block['type'] ?? '').toString();

  static String label(String raw) {
    final blockType = type(raw);
    if (blockType == null) return raw.isEmpty ? 'Bloque' : raw;
    return WebsiteBlockRegistry.definitionFor(blockType).title;
  }

  /// The block's own words. Words that only repeat the kind («Productos»
  /// under «Productos») say nothing and are left out.
  static String? words(Map<String, dynamic> block, {required String label}) {
    final data = block['block_data'];
    if (data is! Map) return null;
    String? clean(Object? raw) {
      if (raw is! String) return null;
      final text = raw
          .replaceAll(RegExp(r'<[^>]*>'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty || text.toLowerCase() == label.toLowerCase()) {
        return null;
      }
      return text;
    }

    for (final key in const ['title', 'heading', 'headline']) {
      if (clean(data[key]) case final text?) return text;
    }
    final slides = data['slides'];
    if (slides is List) {
      for (final slide in slides) {
        if (slide is Map) {
          if (clean(slide['title']) case final text?) return text;
        }
      }
    }
    return null;
  }
}
