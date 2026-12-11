import 'dart:convert';

import '../../../public_store/models/public_policy_content.dart';
import '../../../public_store/seo/public_guide.dart';
import 'website_part_measures.dart';
import 'website_text_letters.dart';

/// The editor page of `/contacto`.
const websiteContactSlug = 'contacto';

/// The pages that draw a heading of their own around their blocks, by kind.
///
/// What a page's heading says is the page's: its title and its description
/// (`website_pages.title`, `meta_description`, the one Google shows too).
/// How it looks is the same on every page of its kind
/// ([WebsitePageHeadingLook]), as a category's portada.
enum WebsitePageHeading {
  /// An information page (`/nosotros`, `/envios`…): beside its blocks.
  info,

  /// A guide, and the list of them: a band over the blocks.
  guide,
  guides,

  /// `/contacto`: over its blocks, in the middle.
  contact;

  static const _prefix = 'page-heading:';

  /// The one a page draws; `null` for a page made of blocks alone.
  static WebsitePageHeading? of(Map<Object?, Object?> page) {
    if (page['is_home'] == true) return null;
    final slug = (page['slug'] ?? '').toString().trim().toLowerCase();
    if (publicPolicySlugs.contains(slug)) return info;
    if (slug == websiteGuidesIndexSlug) return guides;
    if (slug == websiteContactSlug) return contact;
    return isWebsiteGuidePageRow(page) ? guide : null;
  }

  /// The one a selection of the editor names.
  static WebsitePageHeading? parse(String? selectionId) {
    for (final heading in values) {
      if (heading.selectionId == selectionId) return heading;
    }
    return null;
  }

  /// How the editor names it where it selects it.
  String get selectionId => '$_prefix$name';

  /// The site's setting that holds its look.
  String get settingKey => 'page_heading_$name';

  /// What has its sizes.
  WebsitePagePart get part => switch (this) {
    info => WebsitePagePart.infoHeading,
    guide || guides => WebsitePagePart.guideHeading,
    contact => WebsitePagePart.contactHeading,
  };

  static const label = 'Título de la página';
}

/// How the headings of one kind of page look: the letters of their texts and
/// their sizes, where a person changed them.
class WebsitePageHeadingLook {
  const WebsitePageHeadingLook({
    this.letters = const {},
    this.sizes = const {},
  });

  /// What the site's setting holds of it.
  factory WebsitePageHeadingLook.decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const WebsitePageHeadingLook();
    }
    try {
      final held = jsonDecode(raw);
      if (held is! Map) return const WebsitePageHeadingLook();
      return WebsitePageHeadingLook(
        letters: websiteTextLetters(held['letters']),
        sizes: websitePartSizes(held['sizes']),
      );
    } on FormatException {
      return const WebsitePageHeadingLook();
    }
  }

  final WebsiteTextLetters letters;
  final WebsitePartSizes sizes;

  /// Nothing where it is the design's.
  String encode() => letters.isEmpty && sizes.isEmpty
      ? ''
      : jsonEncode({
          if (letters.isNotEmpty) 'letters': letters,
          if (sizes.isNotEmpty) 'sizes': sizes,
        });

  WebsitePageHeadingLook copyWith({
    WebsiteTextLetters? letters,
    WebsitePartSizes? sizes,
  }) => WebsitePageHeadingLook(
    letters: letters ?? this.letters,
    sizes: sizes ?? this.sizes,
  );
}
