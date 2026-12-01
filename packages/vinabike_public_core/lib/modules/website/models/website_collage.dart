import 'dart:convert';
import 'dart:math' as math;

/// The collage of a gallery (`layout: collage`, 2026-12-01).
///
/// Photos that cover the whole block, edge to edge, with no gaps between
/// them and some of them overlapping, as the owner asked («no tienen que
/// quedar márgenes… tiene que cubrir todo el bloque») and approved in the
/// canvas «Portada con Instagram» (v5). A text piece (the eyebrow, the title,
/// the lede, a button and a short note) and the shop's badge sit on them.
///
/// There are three compositions, each drawn in its own design size: the
/// desktop and the phone are the canvas's, the tablet is made of the same
/// pieces. A page draws one by the block's width
/// ([WebsiteCollageComposition.forWidth]) and scales it: the height and the
/// letters follow the width inside [WebsiteCollageComposition.minScale] and
/// [WebsiteCollageComposition.maxScale]; past them the pieces only widen or
/// narrow, so the block always covers its width.
///
/// The photos fill the composition's places in order: the first photo (the
/// newest publication; stories and graphics go after,
/// [websiteCollageInstagramOrder]) takes
/// [WebsiteCollageComposition.slots] first (the tall places, where a story
/// shows whole), the next one the second, and so on. A composition with
/// fewer places shows fewer photos.
class WebsiteCollageRect {
  const WebsiteCollageRect(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
}

/// One place of a composition: where it is and in which order it is painted
/// (a higher [paint] covers a lower one where they overlap).
class WebsiteCollageSlot {
  const WebsiteCollageSlot(this.rect, this.paint);

  final WebsiteCollageRect rect;
  final int paint;
}

enum WebsiteCollageBand { phone, tablet, desktop }

class WebsiteCollageComposition {
  const WebsiteCollageComposition._({
    required this.band,
    required this.designWidth,
    required this.designHeight,
    required this.minScale,
    required this.maxScale,
    required this.text,
    required this.slots,
    required this.textPadding,
    required this.textGap,
    required this.eyebrowSize,
    required this.titleSize,
    required this.ledeSize,
    required this.noteSize,
    required this.buttonHeight,
    this.badgeCenter,
    this.badgeSize = 0,
  });

  final WebsiteCollageBand band;
  final double designWidth;
  final double designHeight;
  final double minScale;
  final double maxScale;

  /// The text piece, painted above every photo.
  final WebsiteCollageRect text;

  /// The places for the photos, newest first.
  final List<WebsiteCollageSlot> slots;

  /// The shop's badge (its logo in a ringed circle) on the text piece's
  /// corner, or none (the phone has none, as in the canvas).
  final ({double x, double y})? badgeCenter;
  final double badgeSize;

  // The text piece's measures in design pixels.
  final double textPadding;
  final double textGap;
  final double eyebrowSize;
  final double titleSize;
  final double ledeSize;
  final double noteSize;
  final double buttonHeight;

  /// The smallest the letters may get, whatever the scale.
  static const minEyebrowSize = 11.0;
  static const minLedeSize = 14.0;
  static const minNoteSize = 12.0;
  static const minButtonHeight = 44.0;

  /// The widths where a composition starts: the tablet from 600, the desktop
  /// from 1200 (below it the desktop's text piece no longer holds its words).
  static const tabletFrom = 600.0;
  static const desktopFrom = 1200.0;

  static WebsiteCollageComposition forWidth(double width) {
    if (width >= desktopFrom) return desktop;
    if (width >= tabletFrom) return tablet;
    return phone;
  }

  /// How much this composition is scaled at [width].
  double scaleFor(double width) =>
      (width / designWidth).clamp(minScale, maxScale).toDouble();

  /// The block's height at [width].
  double heightFor(double width) => designHeight * scaleFor(width);

  /// The canvas's desktop (1440 × 640).
  static const desktop = WebsiteCollageComposition._(
    band: WebsiteCollageBand.desktop,
    designWidth: 1440,
    designHeight: 640,
    minScale: 0.85,
    maxScale: 1.2,
    text: WebsiteCollageRect(120, 120, 440, 400),
    badgeCenter: (x: 540, y: 140),
    badgeSize: 84,
    textPadding: 36,
    textGap: 16,
    eyebrowSize: 13,
    titleSize: 52,
    ledeSize: 16,
    noteSize: 13,
    buttonHeight: 48,
    slots: [
      // The two tall places, where a story shows whole.
      WebsiteCollageSlot(WebsiteCollageRect(560, 0, 300, 533), 9),
      WebsiteCollageSlot(WebsiteCollageRect(1180, 120, 260, 520), 11),
      WebsiteCollageSlot(WebsiteCollageRect(780, 470, 400, 170), 8),
      WebsiteCollageSlot(WebsiteCollageRect(0, 520, 300, 120), 3),
      WebsiteCollageSlot(WebsiteCollageRect(300, 520, 340, 120), 4),
      WebsiteCollageSlot(WebsiteCollageRect(0, 120, 120, 400), 2),
      WebsiteCollageSlot(WebsiteCollageRect(0, 0, 330, 120), 0),
      WebsiteCollageSlot(WebsiteCollageRect(330, 0, 230, 120), 1),
      WebsiteCollageSlot(WebsiteCollageRect(860, 0, 320, 360), 6),
      WebsiteCollageSlot(WebsiteCollageRect(860, 360, 320, 110), 7),
      WebsiteCollageSlot(WebsiteCollageRect(1100, 0, 340, 120), 10),
      WebsiteCollageSlot(WebsiteCollageRect(640, 533, 140, 107), 5),
    ],
  );

  /// The tablet (768 × 900): the desktop's pieces, the two tall places on
  /// the right and the left.
  static const tablet = WebsiteCollageComposition._(
    band: WebsiteCollageBand.tablet,
    designWidth: 768,
    designHeight: 900,
    minScale: 0.78,
    maxScale: 1.2,
    text: WebsiteCollageRect(90, 110, 400, 420),
    badgeCenter: (x: 470, y: 130),
    badgeSize: 76,
    textPadding: 32,
    textGap: 14,
    eyebrowSize: 13,
    titleSize: 48,
    ledeSize: 17,
    noteSize: 13,
    buttonHeight: 48,
    // The places in the desktop's order of shapes (two tall, three wide,
    // then the narrow one), so a photo falls on the same kind of place, and
    // its framing holds, on every device.
    slots: [
      WebsiteCollageSlot(WebsiteCollageRect(490, 0, 278, 494), 4),
      WebsiteCollageSlot(WebsiteCollageRect(0, 530, 208, 370), 5),
      WebsiteCollageSlot(WebsiteCollageRect(208, 530, 282, 190), 6),
      WebsiteCollageSlot(WebsiteCollageRect(490, 494, 278, 226), 3),
      WebsiteCollageSlot(WebsiteCollageRect(0, 0, 300, 110), 0),
      WebsiteCollageSlot(WebsiteCollageRect(0, 110, 90, 420), 2),
      WebsiteCollageSlot(WebsiteCollageRect(300, 0, 190, 110), 1),
      WebsiteCollageSlot(WebsiteCollageRect(208, 720, 282, 180), 7),
      WebsiteCollageSlot(WebsiteCollageRect(490, 720, 278, 180), 8),
    ],
  );

  /// The phone (390 × 680, 2026-12-01). The canvas's 390 × 930, seen live
  /// on the owner's phone, was «muy alto… alargado… no se ve simétrico»: a
  /// screen and a half, a 90 px strip beside the text, the two stories of
  /// different sizes and the seams below them out of line by 20 px. Now it
  /// is mirrored and fits a screen: the two newest whole (9:16) as
  /// bookends, two pieces between them, the text the whole width (so its
  /// title holds one line) and two equal halves under it. The pieces tile
  /// the block exactly; none overlaps another.
  static const phone = WebsiteCollageComposition._(
    band: WebsiteCollageBand.phone,
    designWidth: 390,
    designHeight: 680,
    minScale: 0.82,
    maxScale: 1.2,
    text: WebsiteCollageRect(0, 256, 390, 296),
    textPadding: 24,
    textGap: 14,
    eyebrowSize: 12,
    titleSize: 44,
    ledeSize: 15,
    noteSize: 13,
    buttonHeight: 48,
    // In the desktop's order of shapes, so a photo's framing holds: the two
    // tall, then the wide (the halves; the squat piece between the stories
    // takes the third wide), then the narrow one (the taller piece there).
    slots: [
      WebsiteCollageSlot(WebsiteCollageRect(0, 0, 144, 256), 0),
      WebsiteCollageSlot(WebsiteCollageRect(246, 0, 144, 256), 1),
      WebsiteCollageSlot(WebsiteCollageRect(0, 552, 195, 128), 2),
      WebsiteCollageSlot(WebsiteCollageRect(195, 552, 195, 128), 3),
      WebsiteCollageSlot(WebsiteCollageRect(144, 144, 102, 112), 4),
      WebsiteCollageSlot(WebsiteCollageRect(144, 0, 102, 144), 5),
    ],
  );

  static const all = [phone, tablet, desktop];

  /// A story in the first places (the tall ones in every composition)
  /// always says when it was taken: it shows whole there, words and all, and
  /// an old «¡Hoy hasta las 18:30!» must read as August's, not today's. A
  /// publication says it only when it is of this week, as everywhere.
  static const datedPlaces = 2;

  /// The most photos any composition shows.
  static int get maxPhotos =>
      all.map((composition) => composition.slots.length).reduce(math.max);
}

/// One photo of a collage, from the shop's Instagram or from the block.
class WebsiteCollagePhoto {
  const WebsiteCollagePhoto({
    required this.id,
    required this.imageUrl,
    this.altText = '',
    this.focalX = 0.5,
    this.focalY = 0.5,
    this.link = '',
    this.takenAt,
    this.kind = WebsiteInstagramKind.post,
    this.sourceIndex,
  });

  final String id;
  final String imageUrl;
  final String altText;
  final double focalX;
  final double focalY;
  final String link;
  final DateTime? takenAt;
  final WebsiteInstagramKind kind;

  /// Its index in the block's own photos (`images`), for the editor.
  final int? sourceIndex;
}

enum WebsiteInstagramKind { story, post }

/// One photo the sweep kept from the shop's Instagram (`instagram_media_v1`,
/// written by `record_website_instagram_media_v1`).
class WebsiteInstagramMediaItem {
  const WebsiteInstagramMediaItem({
    required this.id,
    required this.kind,
    required this.image,
    required this.takenAt,
    this.permalink = '',
    this.isVideo = false,
  });

  final String id;
  final WebsiteInstagramKind kind;
  final String image;
  final DateTime takenAt;
  final String permalink;
  final bool isVideo;

  /// The setting's items, newest first; none when it is missing or not
  /// what the sweep writes.
  static List<WebsiteInstagramMediaItem> fromSetting(String raw) {
    if (raw.trim().isEmpty) return const [];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const [];
    }
    if (decoded is! Map || decoded['items'] is! List) return const [];
    final items = <WebsiteInstagramMediaItem>[];
    for (final entry in decoded['items'] as List) {
      if (entry is! Map) continue;
      final id = (entry['id'] ?? '').toString().trim();
      final image = (entry['image'] ?? '').toString().trim();
      final takenAt = DateTime.tryParse((entry['taken_at'] ?? '').toString());
      if (id.isEmpty || !image.startsWith('https://') || takenAt == null) {
        continue;
      }
      final permalink = (entry['permalink'] ?? '').toString().trim();
      items.add(
        WebsiteInstagramMediaItem(
          id: id,
          kind: entry['kind'] == 'story'
              ? WebsiteInstagramKind.story
              : WebsiteInstagramKind.post,
          image: image,
          takenAt: takenAt.toUtc(),
          permalink: permalink.startsWith('https://www.instagram.com/')
              ? permalink
              : '',
          isVideo: entry['type'] == 'VIDEO',
        ),
      );
    }
    items.sort((a, b) => b.takenAt.compareTo(a.takenAt));
    return items;
  }
}

/// The settings key the sweep writes.
const websiteInstagramMediaSettingKey = 'instagram_media_v1';

/// What the block says about one Instagram photo (`instagramItems.<id>`):
/// hidden, a graphic, its framing, and where it leads. Written by the
/// inspector's «Fotos de Instagram» control.
class WebsiteInstagramItemOverride {
  const WebsiteInstagramItemOverride({
    this.hidden = false,
    this.featured = false,
    this.graphic = false,
    this.focalX,
    this.focalY,
    this.link = '',
  });

  final bool hidden;

  /// Chosen for the main place (the large one at the desktop's center): it
  /// goes before every other photo ([websiteCollageInstagramOrder]).
  final bool featured;

  /// A piece made in a design tool (a promotion, an announcement), not a
  /// photo: it goes after the real ones ([websiteCollagePhotos]).
  final bool graphic;
  final double? focalX;
  final double? focalY;
  final String link;

  WebsiteInstagramItemOverride copyWith({
    bool? hidden,
    bool? featured,
    bool? graphic,
    double? focalX,
    double? focalY,
    String? link,
  }) => WebsiteInstagramItemOverride(
    hidden: hidden ?? this.hidden,
    featured: featured ?? this.featured,
    graphic: graphic ?? this.graphic,
    focalX: focalX ?? this.focalX,
    focalY: focalY ?? this.focalY,
    link: link ?? this.link,
  );

  static Map<String, WebsiteInstagramItemOverride> fromData(
    Map<String, dynamic> data,
  ) {
    final raw = data[websiteInstagramItemsKey];
    if (raw is! Map) return const {};
    final overrides = <String, WebsiteInstagramItemOverride>{};
    raw.forEach((key, value) {
      if (value is! Map) return;
      double? unit(Object? number) {
        final parsed = number is num
            ? number.toDouble()
            : double.tryParse('${number ?? ''}');
        if (parsed == null || !parsed.isFinite) return null;
        return parsed.clamp(0.0, 1.0).toDouble();
      }

      overrides['$key'] = WebsiteInstagramItemOverride(
        hidden: value['hidden'] == true,
        featured: value['featured'] == true,
        graphic: value['graphic'] == true,
        focalX: unit(value['focalPointX']),
        focalY: unit(value['focalPointY']),
        link: websiteCollageSafeLink((value['link'] ?? '').toString()),
      );
    });
    return overrides;
  }
}

/// The block key with what the editor says about each Instagram photo.
const websiteInstagramItemsKey = 'instagramItems';

/// A gallery's photo source (`source`): its own photos or the shop's
/// Instagram.
bool websiteGalleryUsesInstagram(Map<String, dynamic> data) =>
    data['source']?.toString().trim().toLowerCase() == 'instagram';

/// A gallery drawn as a collage (`layout: collage`).
bool websiteGalleryIsCollage(Map<String, dynamic> data) =>
    data['layout']?.toString().trim().toLowerCase() == 'collage';

/// A link a person may give a photo or the button: a path of the site or an
/// https address; anything else leads nowhere.
String websiteCollageSafeLink(String raw) {
  final link = raw.trim();
  if (link.isEmpty || link.length > 500) return '';
  if (link.startsWith('/') && !link.startsWith('//')) return link;
  final uri = Uri.tryParse(link);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return '';
  return link;
}

/// The shop's Instagram photos in the order a collage places them: the
/// publications of the profile (its photos and reels) first, then the
/// stories, then the graphics («Gráfica»); each group newest first. The
/// owner, 2026-12-01, with the two promotions just made for Instagram in the
/// collage's two tall places: «dale prioridad a que se vean fotos reales…
/// del taller… gente trabajando… bicicletas reales… esas historias…
/// artificiales… está bien que salgan, pero no… en la primera capa…
/// siempre darle prioridad a lo más real, a las publicaciones», and then,
/// with his profile's reels: «Cant you use those images of the reels? Like
/// that blue bicycle». Before all of them go the ones marked «Destacada»
/// («pon la de la bici azul al centro»). Hidden ones stay in the list (the
/// panel shows them), in their place.
List<WebsiteInstagramMediaItem> websiteCollageInstagramOrder(
  List<WebsiteInstagramMediaItem> items,
  Map<String, WebsiteInstagramItemOverride> overrides,
) {
  bool featured(WebsiteInstagramMediaItem item) =>
      overrides[item.id]?.featured == true;
  bool graphic(WebsiteInstagramMediaItem item) =>
      !featured(item) && overrides[item.id]?.graphic == true;
  bool plain(WebsiteInstagramMediaItem item) =>
      !featured(item) && !graphic(item);
  return [
    for (final item in items)
      if (featured(item)) item,
    for (final item in items)
      if (plain(item) && item.kind == WebsiteInstagramKind.post) item,
    for (final item in items)
      if (plain(item) && item.kind == WebsiteInstagramKind.story) item,
    for (final item in items)
      if (graphic(item)) item,
  ];
}

/// The photos a collage shows, in their places' order: the shop's
/// Instagram (minus what the editor hid: publications, stories, graphics,
/// [websiteCollageInstagramOrder]) or the block's own photos.
List<WebsiteCollagePhoto> websiteCollagePhotos({
  required Map<String, dynamic> data,
  required String Function(String key) setting,
  bool includeEmpty = false,
}) {
  if (websiteGalleryUsesInstagram(data)) {
    final overrides = WebsiteInstagramItemOverride.fromData(data);
    final profile = websiteCollageSafeLink(setting('instagram'));
    return [
      for (final item in websiteCollageInstagramOrder(
        WebsiteInstagramMediaItem.fromSetting(
          setting(websiteInstagramMediaSettingKey),
        ),
        overrides,
      ))
        if (overrides[item.id]?.hidden != true)
          WebsiteCollagePhoto(
            id: item.id,
            imageUrl: item.image,
            focalX: overrides[item.id]?.focalX ?? 0.5,
            focalY: overrides[item.id]?.focalY ?? 0.5,
            link: (overrides[item.id]?.link ?? '').isNotEmpty
                ? overrides[item.id]!.link
                : item.permalink.isNotEmpty
                ? item.permalink
                : profile,
            takenAt: item.takenAt,
            kind: item.kind,
          ),
    ];
  }
  final images = data['images'];
  if (images is! List) return const [];
  return [
    for (final (index, raw) in images.indexed)
      if (raw is Map &&
          (includeEmpty ||
              (raw['imageUrl'] ?? '').toString().trim().isNotEmpty))
        WebsiteCollagePhoto(
          id: 'image-$index',
          imageUrl: (raw['imageUrl'] ?? '').toString().trim(),
          altText: (raw['altText'] ?? '').toString().trim(),
          focalX: _unit(raw['focalPointX']),
          focalY: _unit(raw['focalPointY']),
          link: websiteCollageSafeLink((raw['link'] ?? '').toString()),
          sourceIndex: index,
        ),
  ];
}

double _unit(Object? raw) {
  final number = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
  return (number != null && number.isFinite ? number : 0.5)
      .clamp(0.0, 1.0)
      .toDouble();
}

/// When a photo was taken, as the collage's chip says it: «Hoy», «Ayer»,
/// «Hace 3 días» within a week, then the day and month («6 ago»).
String websiteCollageWhen(DateTime takenAt, DateTime now) {
  // The shop's days are Chile's (UTC−3 in summer, −4 in winter; the
  // difference never moves a story across more than an hour).
  final local = takenAt.toUtc().subtract(const Duration(hours: 3));
  final today = now.toUtc().subtract(const Duration(hours: 3));
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (days <= 0) return 'Hoy';
  if (days == 1) return 'Ayer';
  if (days < 7) return 'Hace $days días';
  const months = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];
  final label = '${local.day} ${months[local.month - 1]}';
  return local.year == today.year ? label : '$label ${local.year}';
}

/// The light contour lines behind the text piece (the canvas's «curvas de
/// nivel»): wobbly concentric rings around a point below the piece, in the
/// piece's design pixels. Each ring is a closed list of points; every fourth
/// is an index line (drawn a little stronger).
List<({List<({double x, double y})> points, bool index})>
websiteCollageContours(WebsiteCollageComposition composition) {
  final text = composition.text;
  // The canvas's rings, moved from the block's coordinates to the piece's.
  final (cx, cy, sx, count, r0, step) = switch (composition.band) {
    WebsiteCollageBand.desktop => (130.0, 610.0, 1.5, 14, 56.0, 44.0),
    WebsiteCollageBand.tablet => (110.0, 600.0, 1.4, 14, 56.0, 44.0),
    WebsiteCollageBand.phone => (40.0, 600.0, 1.25, 16, 50.0, 40.0),
  };
  const samples = 96;
  final rings = <({List<({double x, double y})> points, bool index})>[];
  for (var i = 0; i < count; i++) {
    final r = r0 + i * step;
    final points = <({double x, double y})>[];
    var near = false;
    for (var k = 0; k < samples; k++) {
      final t = k / samples * 2 * math.pi;
      final f =
          1 +
          0.10 * math.sin(2 * t + 0.7 + i * 0.16) +
          0.065 * math.sin(3 * t + 2.1 - i * 0.11) +
          0.035 * math.sin(5 * t + 0.4 + i * 0.23) +
          0.015 * math.sin(9 * t + i * 0.5);
      final x = cx + r * f * math.cos(t) * sx;
      final y = cy + r * f * math.sin(t);
      if (x > -40 && x < text.width + 40 && y > -40 && y < text.height + 40) {
        near = true;
      }
      points.add((x: x, y: y));
    }
    // A ring that never comes near the piece is not drawn.
    if (near) rings.add((points: points, index: i % 4 == 3));
  }
  return rings;
}
