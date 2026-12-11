import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_texts.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';

import 'site_layout.dart';
import 'website_blocks_view.dart' show BlockRenderContext, writtenText;

/// The texts of a page that is not made of blocks (a page of the catalog,
/// the product page), or of the site's header and footer, and that a person
/// writes in the editor: each takes the
/// letters it was given there ([letters]), and in the editor's draft it is
/// written and formatted where it is, as a text of a block.
class PartTexts {
  PartTexts(this._page, this.letters);

  final PageContext _page;
  final WebsiteTextLetters letters;

  late final BlockRenderContext _context = BlockRenderContext(
    shell: _page.shell,
    theme: WebsiteThemeRoles.resolve(_page.shell.setting),
    storeUrl: _page.storeUrl,
    draft: _page.showsHidden,
    now: _page.now,
  );

  /// The attributes of the element that draws [text], whose design is
  /// [fontSize] px at [weight] with lines of [lineHeight], in the theme's
  /// body font or its [heading] one; of one of several, where it is kept
  /// ([place]).
  Map<String, String> of(
    WebsitePartText text, {
    required int weight,
    required double fontSize,
    required double lineHeight,
    bool heading = false,
    WebsiteSiteTextPlace? place,
  }) => letters[text.name] == null && !_page.showsHidden
      ? const {}
      : {
          ...writtenText(
            _context,
            [text.name],
            letters[text.name],
            weight: weight,
            fontSize: fontSize,
            lineHeight: lineHeight,
            heading: heading,
            responsiveSize: true,
          ),
          if (place != null && _page.showsHidden)
            'data-edit-text': '${text.name}@${place.spec}',
        };

  /// The [words] of [text], each line of them on its own; a link, where its
  /// letters have one.
  List<Component> words(WebsitePartText text, String words) {
    final href = _context.linkOf(letters[text.name]);
    final lines = [
      for (final (index, line) in words.split('\n').indexed) ...[
        if (index > 0) br(),
        Component.text(line),
      ],
    ];
    return href == null ? lines : [a(classes: 'ft-a', href: href, lines)];
  }
}
