import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_collage.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_content.dart';
import 'package:vinabike_public_core/public_store/models/storefront_logo_source.dart';

import 'block_composition.dart';
import 'block_surface.dart';
import 'photo_sources.dart';
import 'website_blocks_view.dart';

/// `WebsiteGalleryBlockContent` as a collage (`layout: collage`,
/// 2026-12-01): the photos cover the whole block edge to edge, the text
/// piece and the shop's badge sit on them (`website_collage.dart`).
///
/// The three compositions are one list of photos: the i-th newest photo is
/// the i-th tile, and each tile carries its place in the phone, tablet and
/// desktop composition as custom properties the stylesheet picks by the
/// block's own width ([collageCss]). A tile a composition has no place for
/// is hidden there.
class CollageSectionView extends StatelessComponent {
  const CollageSectionView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final instagram = websiteGalleryUsesInstagram(data);
    final photos = websiteCollagePhotos(
      data: data,
      setting: context.shell.setting,
      // The editor's draft keeps a place still without a photo, as the
      // mosaic does, to choose one where it goes.
      includeEmpty: context.draft && !instagram,
    ).take(WebsiteCollageComposition.maxPhotos).toList();
    final now = DateTime.now();
    final eyebrow = websiteSectionText(data, const ['eyebrow']).trim();
    final title = websiteSectionText(data, const ['title']).trim();
    final lede = websiteSectionText(data, const ['subtitle']).trim();
    final note = websiteSectionText(data, const ['note']).trim();
    final buttonText = websiteSectionText(data, const ['buttonText']).trim();
    final profile = websiteCollageSafeLink(context.shell.setting('instagram'));
    final buttonLink = websiteCollageSafeLink(
      (data['buttonLink'] ?? '').toString(),
    );
    final buttonHref = context.publicHref(
      buttonLink.isNotEmpty ? buttonLink : profile,
    );
    final handle = collageInstagramHandle(profile);
    final titleId = 'clg-${composed.block.id}';
    final logo = storefrontFirstLogoSource(
      configuredUrl: context.shell.setting('logo_url'),
      tenantId: context.tenantId,
    );

    final tiles = <Component>[
      for (final (index, photo) in photos.indexed)
        _tile(index, photo, instagram: instagram, now: now),
    ];

    // The operator's background: what shows between the photos and the
    // piece with the words, in an ink that reads on it.
    final ground = websiteBlockGround(data, context.theme);
    return section(
      classes: [
        'clg',
        if (ground != null) ground.isDark ? 'clg-own clg-dk' : 'clg-own',
      ].join(' '),
      attributes: {
        if (title.isNotEmpty) 'aria-labelledby': titleId,
        if (ground != null)
          'style': '--clg-mist:${ground.css}',
      },
      [
        div(classes: 'clg-in', [
          if (tiles.isNotEmpty)
            ul(
              classes: 'clg-ph',
              attributes: {
                'aria-label': instagram && handle.isNotEmpty
                    ? 'Lo último de @$handle'
                    : 'Fotos',
              },
              tiles,
            ),
          div(classes: 'clg-tx', [
            RawText(collageContoursSvg),
            if (eyebrow.isNotEmpty)
              p(
                classes: 'clg-eye',
                attributes: writtenText(
                  context,
                  const ['eyebrow'],
                  data['eyebrowFormatting'],
                  weight: 600,
                  fontSize: WebsiteCollageComposition.desktop.eyebrowSize,
                  lineHeight: 1,
                  responsiveSize: true,
                ),
                [
                  if (instagram) RawText(collageInstagramGlyph),
                  formattedWords(context, eyebrow, data['eyebrowFormatting']),
                ],
              ),
            if (title.isNotEmpty)
              h2(
                classes: 'clg-title',
                attributes: {
                  'id': titleId,
                  ...context.editText(const ['title']),
                  ...formattedStyle(
                    data['titleFormatting'],
                    context: context,
                    family: context.theme.headingFont,
                    weight: 600,
                    fallback: 'var(--head)',
                    fontSize: WebsiteCollageComposition.desktop.titleSize,
                    lineHeight: 1.02,
                    responsiveSize: true,
                  ),
                },
                [formattedWords(context, title, data['titleFormatting'])],
              ),
            if (lede.isNotEmpty)
              p(
                classes: 'clg-lede',
                attributes: writtenText(
                  context,
                  const ['subtitle'],
                  data['subtitleFormatting'],
                  weight: 400,
                  fontSize: WebsiteCollageComposition.desktop.ledeSize,
                  lineHeight: 1.5,
                  responsiveSize: true,
                ),
                [formattedWords(context, lede, data['subtitleFormatting'])],
              ),
            if (buttonText.isNotEmpty && buttonHref != null)
              div(classes: 'clg-act', [
                a(
                  classes: 'clg-btn',
                  href: buttonHref,
                  attributes: {
                    ...writtenText(
                      context,
                      const ['buttonText'],
                      data['buttonTextFormatting'],
                      weight: 700,
                      fontSize: 16,
                      lineHeight: 1.1,
                    ),
                    if (buttonHref.startsWith('https://')) ...{
                      'target': '_blank',
                      'rel': 'noopener',
                    },
                  },
                  [.text(buttonText), RawText(collageArrowSvg)],
                ),
              ]),
            if (note.isNotEmpty)
              p(
                classes: 'clg-note',
                attributes: writtenText(
                  context,
                  const ['note'],
                  data['noteFormatting'],
                  weight: 500,
                  fontSize: WebsiteCollageComposition.desktop.noteSize,
                  lineHeight: 1.4,
                  responsiveSize: true,
                ),
                [formattedWords(context, note, data['noteFormatting'])],
              ),
          ]),
          if (logo.isNotEmpty)
            span(
              classes: 'clg-av',
              attributes: {'aria-hidden': 'true'},
              [
                img(
                  src: logo.startsWith('http') ? logo : '/$logo',
                  alt: '',
                  attributes: {'loading': 'lazy', 'decoding': 'async'},
                ),
              ],
            ),
        ]),
      ],
    );
  }

  Component _tile(
    int index,
    WebsiteCollagePhoto photo, {
    required bool instagram,
    required DateTime now,
  }) {
    final places = <String>[];
    // As wide and as tall as it is drawn, in shares of the window: the
    // composition grows with it.
    final drawn = <PhotoPlace>[];
    for (final composition in WebsiteCollageComposition.all) {
      if (index >= composition.slots.length) continue;
      final slot = composition.slots[index];
      final band = _bandPrefix(composition.band);
      drawn.add(
        PhotoPlace.window(
          slot.rect.width / composition.designWidth,
          tall: slot.rect.height / composition.designWidth,
          upTo: switch (composition.band) {
            WebsiteCollageBand.phone =>
              WebsiteCollageComposition.tabletFrom - 1,
            WebsiteCollageBand.tablet =>
              WebsiteCollageComposition.desktopFrom - 1,
            WebsiteCollageBand.desktop => null,
          },
        ),
      );
      places
        ..add('--clg-${band}l:${_pct(slot.rect.left, composition.designWidth)}')
        ..add('--clg-${band}t:${_pct(slot.rect.top, composition.designHeight)}')
        ..add(
          '--clg-${band}w:${_pct(slot.rect.width, composition.designWidth)}',
        )
        ..add(
          '--clg-${band}h:${_pct(slot.rect.height, composition.designHeight)}',
        )
        ..add('--clg-${band}z:${slot.paint + 1}');
    }
    final classes = [
      'clg-t',
      if (index < WebsiteCollageComposition.datedPlaces &&
          photo.kind == WebsiteInstagramKind.story &&
          photo.takenAt != null)
        'clg-lead',
      if (index >= WebsiteCollageComposition.phone.slots.length) 'clg-np',
      if (index >= WebsiteCollageComposition.tablet.slots.length) 'clg-nt',
    ].join(' ');
    final focal =
        '${collageNum(photo.focalX * 100)}% ${collageNum(photo.focalY * 100)}%';
    final takenAt = photo.takenAt;
    final when = takenAt == null ? '' : websiteCollageWhen(takenAt, now);
    final recent = takenAt != null && now.difference(takenAt).inDays < 7;
    final picture = [
      if (photo.imageUrl.isNotEmpty)
        img(
          src: photo.imageUrl,
          alt: photo.altText,
          attributes: {
            ...context.photo(photo.imageUrl, drawn),
            'loading': 'lazy',
            'decoding': 'async',
            if (focal != '50% 50%') 'style': 'object-position:$focal',
            if (!instagram && photo.sourceIndex != null)
              ...context.editImage(
                WebsiteImageFields.gallery,
                index: photo.sourceIndex!,
              ),
          },
        ),
      if (when.isNotEmpty)
        span(classes: recent ? 'clg-when clg-on' : 'clg-when', [.text(when)]),
    ];
    final link = photo.link;
    final href = link.isEmpty ? null : context.publicHref(link);
    return li(
      classes: classes,
      attributes: {'style': places.join(';')},
      [
        if (href != null)
          a(
            href: href,
            attributes: {
              'aria-label': collagePhotoLabel(photo, when, link),
              if (link.startsWith('https://')) ...{
                'target': '_blank',
                'rel': 'noopener',
              },
            },
            picture,
          )
        else
          span(classes: 'clg-f', picture),
      ],
    );
  }
}

String _bandPrefix(WebsiteCollageBand band) => switch (band) {
  WebsiteCollageBand.phone => 'p',
  WebsiteCollageBand.tablet => 't',
  WebsiteCollageBand.desktop => 'd',
};

/// What a photo's link says to a screen reader: what it is, when, and where
/// it leads.
String collagePhotoLabel(WebsiteCollagePhoto photo, String when, String link) {
  final what = photo.altText.isNotEmpty
      ? photo.altText
      : photo.takenAt == null
      ? 'Foto'
      : photo.kind == WebsiteInstagramKind.story
      ? 'Historia'
      : 'Publicación';
  final whenText = when.isEmpty
      ? ''
      : when.startsWith('Hoy') ||
            when.startsWith('Ayer') ||
            when.startsWith('Hace')
      ? ' de ${when[0].toLowerCase()}${when.substring(1)}'
      : ' del $when';
  final where = link.contains('instagram.com')
      ? 'Abre Instagram'
      : 'Abre el enlace';
  return '$what$whenText. $where';
}

String collageInstagramHandle(String profile) {
  final uri = Uri.tryParse(profile);
  if (uri == null || !uri.host.endsWith('instagram.com')) return '';
  return uri.pathSegments.where((part) => part.isNotEmpty).firstOrNull ?? '';
}

String collageNum(double value) {
  if (value == value.roundToDouble()) return value.round().toString();
  return value
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String _pct(double value, double total) =>
    '${collageNum(value / total * 100)}%';

/// A design length of [composition] at the block's width: it follows the
/// width inside the composition's scales, never under [min].
String _scaled(
  WebsiteCollageComposition composition,
  double px, {
  double? min,
}) {
  final low = px * composition.minScale;
  final high = px * composition.maxScale;
  final fluid = px / composition.designWidth * 100;
  final clamp =
      'clamp(${collageNum(low)}px,${collageNum(fluid)}cqw,${collageNum(high)}px)';
  return min == null || min <= low ? clamp : 'max(${collageNum(min)}px,$clamp)';
}

String _bandRules(WebsiteCollageComposition c) {
  final text = c.text;
  final band = _bandPrefix(c.band);
  final badge = c.badgeCenter;
  return [
    '.clg-in{height:${_scaled(c, c.designHeight)}}',
    '.clg-t{left:var(--clg-${band}l);top:var(--clg-${band}t);width:var(--clg-${band}w);'
        'height:var(--clg-${band}h);z-index:var(--clg-${band}z)}',
    '.clg-tx{left:${_pct(text.left, c.designWidth)};top:${_pct(text.top, c.designHeight)};'
        'width:${_pct(text.width, c.designWidth)};height:${_pct(text.height, c.designHeight)};'
        'padding:${_scaled(c, c.textPadding)};gap:${_scaled(c, c.textGap)}}',
    '.clg-eye{font-size:${_scaled(c, c.eyebrowSize, min: WebsiteCollageComposition.minEyebrowSize)}}',
    '.clg-title{font-size:${_scaled(c, c.titleSize)}}',
    '.clg-lede{font-size:${_scaled(c, c.ledeSize, min: WebsiteCollageComposition.minLedeSize)}}',
    '.clg-note{font-size:${_scaled(c, c.noteSize, min: WebsiteCollageComposition.minNoteSize)}}',
    '.clg-btn{min-height:${_scaled(c, c.buttonHeight, min: WebsiteCollageComposition.minButtonHeight)};'
        'padding:0 ${_scaled(c, 22)};font-size:${_scaled(c, 16, min: 15)}}',
    if (badge == null)
      '.clg-av{display:none}'
    else
      '.clg-av{display:grid;left:${_pct(badge.x - c.badgeSize / 2, c.designWidth)};'
          'top:${_pct(badge.y - c.badgeSize / 2, c.designHeight)};'
          'width:${_scaled(c, c.badgeSize)};height:${_scaled(c, c.badgeSize)}}',
  ].join('\n');
}

/// The collage's stylesheet: the colors come from the theme's primary and
/// accent, the sizes from the three compositions, picked by the block's own
/// width (the phone below 600, the tablet below 1200, the desktop from it).
String collageCss() =>
    '''
/* Collage: photos edge to edge, the text piece and the badge on them. Its
   own stacking context: the pieces' z-index (up to 21) never climbs over
   the sticky header (.top, z-index 10). */
.clg{container-type:inline-size;position:relative;isolation:isolate;overflow:hidden;--clg-ground:color-mix(in srgb,var(--primary) 58%,#000);--clg-tile:color-mix(in srgb,var(--primary) 72%,#000);--clg-mist:color-mix(in srgb,var(--primary) 9%,#fff);--clg-ink:color-mix(in srgb,var(--primary) 58%,#000);--clg-kick:color-mix(in srgb,var(--primary) 78%,#fff);--clg-lede:color-mix(in srgb,var(--clg-ink) 80%,var(--clg-mist));--clg-meta:color-mix(in srgb,var(--clg-ink) 64%,var(--clg-mist));--clg-on:#fff;background:var(--clg-ground)}
.clg.clg-dk{--clg-ink:#fff;--clg-on:var(--clg-mist)}
.clg.clg-own{--clg-kick:color-mix(in srgb,var(--clg-ink) 78%,transparent);background:transparent}
.clg-in{position:relative}
.clg-ph{list-style:none;margin:0;padding:0}
.clg-t{position:absolute;overflow:hidden;background:var(--clg-tile)}
.clg-t.clg-np{display:none}
.clg-t>a,.clg-t>.clg-f{position:relative;display:block;width:100%;height:100%}
.clg-t img{display:block;width:100%;height:100%;object-fit:cover;transition:transform .6s cubic-bezier(.2,.7,.2,1)}
.clg-t a:hover img{transform:scale(1.05)}
.clg-t a:focus-visible{outline:3px solid var(--accent);outline-offset:-3px}
.clg-when{position:absolute;left:10px;bottom:10px;display:inline-flex;align-items:center;gap:7px;padding:6px 10px;border-radius:999px;background:rgba(14,35,55,.78);font:600 11px/1 var(--body);letter-spacing:.11em;text-transform:uppercase;color:#fff;opacity:0;transition:opacity .2s}
.clg-when.clg-on,.clg-lead .clg-when,.clg-t a:hover .clg-when,.clg-t a:focus-visible .clg-when{opacity:1}
.clg-when.clg-on::before{content:'';width:7px;height:7px;border-radius:50%;background:var(--accent)}
.clg-tx{position:absolute;z-index:20;box-sizing:border-box;overflow:hidden;display:flex;flex-direction:column;justify-content:center;background:var(--clg-mist);color:var(--clg-ink)}
.clg-cn{position:absolute;inset:0;width:100%;height:100%;pointer-events:none;color:var(--clg-ink)}
.clg-tx>:not(.clg-cn){position:relative;margin:0}
.clg-eye{display:flex;align-items:center;gap:.7em;font-family:var(--body);font-weight:600;line-height:1;letter-spacing:.14em;text-transform:uppercase;color:var(--clg-kick)}
.clg-eye svg{width:1.4em;height:1.4em;flex:none}
.clg-title{font-family:var(--head);font-weight:600;line-height:1.02;letter-spacing:.005em;text-transform:uppercase;color:var(--clg-ink);text-wrap:balance}
.clg-lede{font-family:var(--body);font-weight:400;line-height:1.5;color:var(--clg-lede)}
.clg-act{margin-top:.25em}
.clg-btn{display:flex;align-items:center;justify-content:center;gap:10px;box-sizing:border-box;border-radius:10px;background:var(--clg-ink);color:var(--clg-on);font-family:var(--body);font-weight:700;line-height:1.1;text-decoration:none}
.clg-btn:hover{background:var(--primary);color:#fff}.clg.clg-dk .clg-btn:hover{background:color-mix(in srgb,var(--primary) 10%,var(--clg-ink));color:var(--clg-on)}
.clg-btn svg{width:18px;height:18px;flex:none}
.clg-note{font-family:var(--body);font-weight:500;line-height:1.4;color:var(--clg-meta)}
.clg-av{position:absolute;z-index:21;place-items:center;border-radius:50%;background:#fff;box-shadow:0 0 0 3px var(--clg-mist),0 0 0 6px var(--accent),0 10px 28px rgba(15,34,54,.3)}
.clg-av img{display:block;width:76%;height:auto}
@media (prefers-reduced-motion:reduce){.clg-t img,.clg-when{transition:none}.clg-t a:hover img{transform:none}}
${_bandRules(WebsiteCollageComposition.phone)}
@container (min-width:${collageNum(WebsiteCollageComposition.tabletFrom)}px){
${_bandRules(WebsiteCollageComposition.tablet)}
.clg-t.clg-np{display:block}
.clg-t.clg-nt{display:none}
.clg-btn{display:inline-flex}
.clg-act{align-self:flex-start}
}
@container (min-width:${collageNum(WebsiteCollageComposition.desktopFrom)}px){
${_bandRules(WebsiteCollageComposition.desktop)}
.clg-t.clg-nt{display:block}
}
''';

/// The contour lines behind the text piece, drawn once in the desktop
/// piece's design pixels and sliced to whichever piece holds them: only the
/// runs of each ring that cross the piece, in whole pixels.
final String collageContoursSvg = () {
  final piece = WebsiteCollageComposition.desktop.text;
  final paths = StringBuffer();
  for (final ring in websiteCollageContours(
    WebsiteCollageComposition.desktop,
  )) {
    final runs = <List<({double x, double y})>>[];
    var run = <({double x, double y})>[];
    for (final point in [...ring.points, ring.points.first]) {
      final inside =
          point.x > -24 &&
          point.x < piece.width + 24 &&
          point.y > -24 &&
          point.y < piece.height + 24;
      if (inside) {
        run.add(point);
      } else if (run.isNotEmpty) {
        runs.add(run);
        run = [];
      }
    }
    if (run.isNotEmpty) runs.add(run);
    final d = [
      for (final run in runs)
        if (run.length > 1)
          'M${run.map((point) => '${point.x.round()} ${point.y.round()}').join('L')}',
    ].join();
    if (d.isEmpty) continue;
    paths.write(
      '<path d="$d" fill="none" stroke="currentColor" '
      'stroke-opacity="${ring.index ? '.13' : '.075'}" '
      'stroke-width="${ring.index ? '1.6' : '1.1'}"/>',
    );
  }
  return '<svg class="clg-cn" viewBox="0 0 ${collageNum(piece.width)} ${collageNum(piece.height)}" '
      'preserveAspectRatio="xMidYMid slice" aria-hidden="true" focusable="false">'
      '$paths</svg>';
}();

const collageInstagramGlyph =
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
    'stroke-width="1.8" aria-hidden="true" focusable="false">'
    '<rect x="3" y="3" width="18" height="18" rx="5"/>'
    '<circle cx="12" cy="12" r="4.2"/>'
    '<circle cx="17.3" cy="6.7" r="1.1" fill="currentColor" stroke="none"/></svg>';

const collageArrowSvg =
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" '
    'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" '
    'focusable="false"><path d="M5 12h14M13 6l6 6-6 6"/></svg>';
