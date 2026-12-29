import 'dart:convert';

/// The widths of the copies kept of each photo the public store shows: a
/// phone card is ~160–190 px wide, a desktop card ~250–300 px, at a density
/// of 1 to 3 (2026-10-05), 430 to 560 px on most of them, and a browser
/// brings the next one up: without 600 they brought the 800; a product
/// page's photo and a slide take the whole of a phone, and a banner a
/// desktop's screen (2026-12-10).
const publicImageThumbnailWidths = [400, 600, 800, 1200, 1600, 2000];

/// One smaller copy of a photo.
typedef PublicImageVariant = ({int width, int height, String url});

/// The lighter copies of a photo a card or the site shows
/// (`public.public_image_thumbnails`, 20261005130000):
/// `scripts/generate_public_image_thumbnails.dart` writes them and the HTML
/// storefront reads them through `get_public_image_thumbnails_v1`. A photo
/// without a record is shown itself.
class PublicImageThumbnail {
  const PublicImageThumbnail({
    required this.sourceUrl,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.variants,
  });

  /// A row of the record; `null` when it is not one.
  static PublicImageThumbnail? fromRow(Object? row) {
    if (row is! Map) return null;
    final source = (row['source_url'] ?? '').toString();
    final width = (row['source_width'] as num?)?.toInt() ?? 0;
    final height = (row['source_height'] as num?)?.toInt() ?? 0;
    if (source.isEmpty || width <= 0 || height <= 0) return null;
    final variants = <PublicImageVariant>[
      for (final item
          in row['variants'] is List ? row['variants'] as List : const [])
        if (item is Map &&
            (item['width'] as num?) != null &&
            (item['height'] as num?) != null &&
            (item['url'] ?? '').toString().startsWith('https://'))
          (
            width: (item['width'] as num).toInt(),
            height: (item['height'] as num).toInt(),
            url: item['url'].toString(),
          ),
    ]..sort((a, b) => a.width.compareTo(b.width));
    return PublicImageThumbnail(
      sourceUrl: source,
      sourceWidth: width,
      sourceHeight: height,
      variants: variants.where((variant) => variant.width <= width).toList(),
    );
  }

  /// The rows of `get_public_image_thumbnails_v1`, by photo.
  static Map<String, PublicImageThumbnail> byUrl(Iterable<Object?> rows) {
    final byUrl = <String, PublicImageThumbnail>{};
    for (final row in rows) {
      final thumbnail = fromRow(row);
      if (thumbnail != null) byUrl[thumbnail.sourceUrl] = thumbnail;
    }
    return byUrl;
  }

  final String sourceUrl;
  final int sourceWidth;
  final int sourceHeight;

  /// No wider than the photo, narrowest first. One as wide as it is the
  /// same photo, lighter.
  final List<PublicImageVariant> variants;

  /// Whether its copies look like the photo on any ground: a WebP keeps what
  /// is transparent. The ones made until 2026-12-10 are JPEGs on white, good
  /// only where the ground is white: a product's card.
  bool get faithful =>
      variants.isNotEmpty &&
      variants.every((variant) => variant.url.endsWith('.webp'));

  /// Whether the photo can stand for a page in a shared link or a result:
  /// sharp in a large preview (600 px or more on each side) and not a strip
  /// (Google asks to avoid extreme proportions).
  bool get standsForAPage {
    final short = sourceWidth < sourceHeight ? sourceWidth : sourceHeight;
    final long = sourceWidth < sourceHeight ? sourceHeight : sourceWidth;
    return short >= 600 && long <= short * 2;
  }

  /// The smallest copy, where a photo shows as small as a stamp; the photo
  /// itself when there is none.
  String get smallestUrl => variants.isEmpty ? sourceUrl : variants.first.url;

  /// Every copy and the photo at its own width, for `srcset`. A comma or a
  /// space would split a candidate, so they are escaped.
  String get srcset => [
    for (final variant in variants)
      '${_srcsetUrl(variant.url)} ${variant.width}w',
    if (!_coveredByCopies) '${_srcsetUrl(sourceUrl)} ${sourceWidth}w',
  ].join(', ');

  /// Whether a copy does for the photo itself: one as wide as it, or the
  /// widest there is of a photo no screen needs whole (a camera's, of
  /// several MB).
  bool get _coveredByCopies =>
      variants.isNotEmpty &&
      (variants.last.width >= sourceWidth ||
          sourceWidth > _widestScreen &&
              variants.last.width >= publicImageThumbnailWidths.last);

  /// What a 1.440 px window shows edge to edge at twice the density.
  static const _widestScreen = 2880;

  /// The `variants` value the record stores.
  static List<Map<String, Object>> variantsJson(
    Iterable<PublicImageVariant> variants,
  ) => [
    for (final variant in variants)
      {'width': variant.width, 'height': variant.height, 'url': variant.url},
  ];
}

/// The photos a piece of the site's content names ([content]: the blocks of
/// a page, the public settings, the categories), whatever the field or the
/// device's version that holds them: every `https` address of a JPG, a PNG
/// or a WebP in it. A setting keeps JSON inside its text; it is read too.
///
/// One owner for the job that makes their copies and for the storefront that
/// asks for them, so a block or a field added later needs no change here.
Set<String> publicSitePhotos(Object? content) {
  final photos = <String>{};
  void read(Object? value) {
    switch (value) {
      case final Map<Object?, Object?> map:
        map.values.forEach(read);
      case final List<Object?> list:
        list.forEach(read);
      case final String text:
        final trimmed = text.trim();
        if (_photoUrl.hasMatch(trimmed)) {
          photos.add(trimmed);
        } else if ((trimmed.startsWith('{') || trimmed.startsWith('[')) &&
            trimmed.contains('https:')) {
          try {
            read(jsonDecode(trimmed));
          } on FormatException {
            // Text that only looks like JSON names no photo.
          }
        }
    }
  }

  read(content);
  return photos;
}

final _photoUrl = RegExp(
  r'^https://[^\s"<>]+\.(?:jpe?g|png|webp)(?:\?[^\s"<>]*)?$',
  caseSensitive: false,
);

String _srcsetUrl(String url) =>
    url.replaceAll(' ', '%20').replaceAll(',', '%2C');
