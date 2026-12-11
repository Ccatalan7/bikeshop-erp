import 'website_block_type.dart';

/// Whether the block has a surface of its own for the operator to dress (a
/// background, a border, corners, a shadow): a canvas paints its own
/// («Lienzo») and the footer is the site's.
bool websiteBlockHasSurface(WebsiteBlockType? type) =>
    type != null &&
    type != WebsiteBlockType.canvas &&
    type != WebsiteBlockType.footer;

/// Whether the block with [data] covers its own background from edge to
/// edge, with a photo, a video or the slides it shows: a background color
/// would not be seen, so the editor offers none (2026-12-10).
bool websiteBlockCoversGround(
  WebsiteBlockType? type,
  Map<String, dynamic> data,
) => switch (type) {
  WebsiteBlockType.hero ||
  WebsiteBlockType.cta => _says(data, const ['backgroundImage', 'imageUrl']),
  WebsiteBlockType.videoBanner => _says(data, const [
    'imageUrl',
    'videoUrl',
    'videoFileUrl',
  ]),
  WebsiteBlockType.carousel => switch (data['slides']) {
    final List<dynamic> slides when slides.isNotEmpty => slides.every(
      (slide) => slide is Map && _slideCovers(slide),
    ),
    _ => false,
  },
  _ => false,
};

bool _slideCovers(Map<dynamic, dynamic> slide) {
  if (_says(slide, const ['imageUrl', 'videoUrl', 'videoFileUrl'])) {
    return true;
  }
  final style = slide['style'];
  return style is Map && _says(style, const ['backgroundColor']);
}

bool _says(Map<dynamic, dynamic> data, List<String> keys) =>
    keys.any((key) => (data[key]?.toString().trim() ?? '').isNotEmpty);
