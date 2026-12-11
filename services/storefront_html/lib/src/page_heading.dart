import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_heading.dart';
import 'package:vinabike_public_core/modules/website/models/website_part_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';

import 'part_text.dart';
import 'site_layout.dart';

/// The heading a page draws around its blocks, as a person changes it in
/// the editor: its [title] and its [lead] are the page's, its look the one
/// of every page of its [kind].
class PageHeading {
  PageHeading(
    PageContext page,
    this.kind, {
    required this.title,
    required this.lead,
  }) : _page = page,
       _look = WebsitePageHeadingLook.decode(
         page.shell.setting(kind.settingKey),
       );

  final PageContext _page;
  final WebsitePageHeading kind;
  final String title;
  final String lead;
  final WebsitePageHeadingLook _look;

  late final PartTexts _texts = PartTexts(_page, _look.letters);

  /// In the editor's draft, the heading picked by a click on the element
  /// that has these.
  late final Map<String, String> picked = _page.pick(
    kind.selectionId,
    WebsitePageHeading.label,
    part: kind.part,
  );

  /// The sizes a person gave it, which the page's content carries: they
  /// change what is under it too.
  String? get style {
    final own = websitePartMeasureVars(kind.part, _look.sizes);
    return own.isEmpty ? null : own.join(';');
  }

  /// The attributes of the element that draws the title, whose design is
  /// [fontSize] px at [weight] with lines of [lineHeight].
  Map<String, String> titleOf({
    required int weight,
    required double fontSize,
    required double lineHeight,
    bool heading = false,
  }) => _texts.of(
    WebsitePartText.pageTitle,
    weight: weight,
    fontSize: fontSize,
    lineHeight: lineHeight,
    heading: heading,
  );

  /// The same of the lead.
  Map<String, String> leadOf({
    required int weight,
    required double fontSize,
    required double lineHeight,
  }) => _texts.of(
    WebsitePartText.pageLead,
    weight: weight,
    fontSize: fontSize,
    lineHeight: lineHeight,
  );

  List<Component> get titleWords =>
      _texts.words(WebsitePartText.pageTitle, title);
  List<Component> get leadWords => _texts.words(WebsitePartText.pageLead, lead);
}

/// A page's heading over its blocks, in the middle of the page: its title
/// and what its description says.
Component pageHeader(
  PageHeading heading,
) => section(classes: 'page-head', attributes: heading.picked, [
  div([
    h1(
      attributes: heading.titleOf(weight: 800, fontSize: 42, lineHeight: 1.5),
      heading.titleWords,
    ),
    if (heading.lead.isNotEmpty)
      p(
        attributes: heading.leadOf(weight: 400, fontSize: 18, lineHeight: 1.5),
        heading.leadWords,
      ),
  ]),
]);

/// The rules of [pageHeader].
const pageHeaderCss = '''
.page-head{padding:var(--ph-t,40px) 24px var(--ph-b,32px);text-align:center}
.page-head>div{max-width:var(--ph-w,1120px);margin:0 auto}
.page-head h1{margin:0;font:800 42px/1.5 var(--body);color:var(--w-on);text-wrap:balance}
.page-head p{margin:12px 0 0;font:400 18px/1.5 var(--body);letter-spacing:.25px;color:var(--w-onv);text-wrap:pretty}
@media (max-width:599.98px){.page-head h1{font-size:34px;line-height:1.25}.page-head p{font-size:16px}}
''';
