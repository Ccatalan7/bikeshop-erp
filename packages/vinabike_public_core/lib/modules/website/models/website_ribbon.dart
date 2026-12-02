import 'website_collage.dart';

/// A gallery drawn as a ribbon (`layout: ribbon`, «Cinta», 2026-12-02): the
/// text on the left and the photos passing slowly beside it, each as tall as
/// the whole block, with its date inside the photo. On the phone the block
/// is one line, the eyebrow («Instagram · @vina.bike») with two round icon
/// buttons, to follow and to pause, and the ribbon under it: the owner, on
/// the canvas with the title, the text and the button stacked over the
/// photos, «compacta mucho más la parte azul que dice "desde el taller"…
/// puedes poner simplemente instagram · vina.bike (y un botón tipo icono
/// minimalista para seguirnos)». The title stays for screen readers.
///
/// The owner chose it over the collage from the canvas «Portada con
/// Instagram» (option 1), with two changes: «que los posts de Instagram
/// cubran la altura completa del bloque» and the date «dentro del mismo
/// card». The photos and their order are the collage's
/// ([websiteCollagePhotos]): the featured one, the profile's publications
/// and reels, the stories, and the graphics last.
///
/// These numbers are shared by the Flutter canvas
/// (`WebsiteRibbonBlockContent`) and the HTML storefront
/// (`RibbonSectionView`), so both draw the same ribbon at the same width.
bool websiteGalleryIsRibbon(Map<String, dynamic> data) =>
    data['layout']?.toString().trim().toLowerCase() == 'ribbon';

/// A gallery whose photos are a collage or a ribbon: the two take the shop's
/// Instagram and the same per-photo controls in the editor.
bool websiteGalleryIsInstagramWall(Map<String, dynamic> data) =>
    websiteGalleryIsCollage(data) || websiteGalleryIsRibbon(data);

enum WebsiteRibbonBand { phone, tablet, desktop }

class WebsiteRibbonLayout {
  const WebsiteRibbonLayout._({
    required this.band,
    required this.height,
    required this.gap,
    required this.secondsPerPhoto,
    required this.titleSize,
    required this.ledeSize,
    required this.eyebrowSize,
    required this.noteSize,
    this.textLeft = 16,
    this.textWidth = 0,
  });

  final WebsiteRibbonBand band;

  /// The photos' height: the whole block beside the text; on the phone, the
  /// ribbon under it.
  final double height;
  final double gap;

  /// How long one photo takes to pass: the ribbon's speed.
  final double secondsPerPhoto;
  final double titleSize;
  final double ledeSize;
  final double eyebrowSize;
  final double noteSize;

  /// Where the text column starts on a block as wide as [contentWidth] or
  /// narrower; a wider block centers [contentWidth] and the text follows it.
  final double textLeft;
  final double textWidth;

  /// A photo is a story's shape, 9:16.
  double get photoWidth => height * 9 / 16;

  /// One photo and its gap: how far the ribbon moves per photo.
  double get pitch => photoWidth + gap;

  /// The first photo starts here, past the text and its fade.
  double get stripStart =>
      band == WebsiteRibbonBand.phone ? textLeft : textLeft + textWidth + 120;

  /// The photos fade out under the text from here to [stripStart].
  double get fadeFrom =>
      band == WebsiteRibbonBand.phone ? 0 : textLeft + textWidth + 32;

  bool get stacked => band == WebsiteRibbonBand.phone;

  static const contentWidth = 1200.0;
  static const tabletFrom = 600.0;
  static const desktopFrom = 1200.0;

  /// At most this many photos pass; the ribbon then starts again.
  static const maxPhotos = 24;

  /// With fewer photos than this the ribbon stays still: they do not fill a
  /// wide screen twice.
  static const minMoving = 6;

  /// The phone's one line over the ribbon: the eyebrow and the two icon
  /// buttons ([iconButton] wide).
  static const phoneHeaderHeight = 68.0;
  static const iconButton = 44.0;

  static const desktop = WebsiteRibbonLayout._(
    band: WebsiteRibbonBand.desktop,
    height: 620,
    gap: 16,
    secondsPerPhoto: 13.2,
    titleSize: 64,
    ledeSize: 18,
    eyebrowSize: 13,
    noteSize: 13,
    textLeft: 120,
    textWidth: 360,
  );

  static const tablet = WebsiteRibbonLayout._(
    band: WebsiteRibbonBand.tablet,
    height: 520,
    gap: 14,
    secondsPerPhoto: 12,
    titleSize: 50,
    ledeSize: 17,
    eyebrowSize: 12,
    noteSize: 13,
    textLeft: 40,
    textWidth: 310,
  );

  static const phone = WebsiteRibbonLayout._(
    band: WebsiteRibbonBand.phone,
    height: 391,
    gap: 12,
    secondsPerPhoto: 9.3,
    titleSize: 44,
    ledeSize: 16,
    eyebrowSize: 13,
    noteSize: 13,
  );

  static const all = [phone, tablet, desktop];

  static WebsiteRibbonLayout forWidth(double width) {
    if (width >= desktopFrom) return desktop;
    if (width >= tabletFrom) return tablet;
    return phone;
  }

  /// Where the text starts on a block [width] wide: [textLeft], or the edge
  /// of the centered [contentWidth] on a wider screen.
  double textLeftFor(double width) {
    if (stacked) return textLeft;
    final centered = (width - contentWidth) / 2;
    return centered > textLeft ? centered : textLeft;
  }
}
