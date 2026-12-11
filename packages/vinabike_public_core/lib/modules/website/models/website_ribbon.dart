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
    this.photoShape = 56.25,
    this.insetAuthored = false,
    this.scale = 1,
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

  /// The space at each side of the text: on the phone, where its line
  /// starts; beside the photos, only where the operator set it
  /// ([insetAuthored]), in place of [marginFor].
  final double textLeft;
  final double textWidth;

  /// A photo's width, in hundredths of its height: a story's shape, 9:16,
  /// unless the operator changes it.
  final double photoShape;

  /// The operator set where the text starts ([textLeft]): it no longer
  /// follows the page's margin.
  final bool insetAuthored;

  /// How many times its design size the block is ([scaled]).
  final double scale;

  double get photoWidth => height * photoShape / 100;

  /// One photo and its gap: how far the ribbon moves per photo.
  double get pitch => photoWidth + gap;

  /// The photos fade out over the last of the text's side.
  static const fade = 48.0;

  /// A text column this narrow still holds its buttons on one line.
  static const minTextWidth = 240.0;

  /// The space at each side of the text beside the photos, on a block
  /// [width] wide: the same on both, so the text is in the middle of its
  /// side at every width (owner, 2026-12-10: «el contenido no quedó
  /// centrado dentro del cuadro azul»).
  double marginFor(double width) {
    if (stacked || insetAuthored) return textLeft;
    final space = width * 0.05 * (scale < 1 ? scale : 1);
    return space < 32
        ? 32
        : space > 80
        ? 80
        : space;
  }

  /// How wide the text's side is: the photos start where it ends.
  double panelFor(double width) =>
      stacked ? 0 : textWidth + marginFor(width) * 2;

  bool get stacked => band == WebsiteRibbonBand.phone;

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
    textWidth: 340,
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
    textWidth: 290,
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

  /// This layout as the block with [data] draws it: the operator's sizes
  /// (the fields `ribbonTextWidth`, `ribbonInset`, `ribbonPhotoShape` and
  /// `ribbonGap`, which the storefront's stylesheet reads as `--m-*`) in
  /// place of the design's, after its scale ([scaled]).
  WebsiteRibbonLayout withSizes(Map<String, dynamic> data) {
    double? size(String key) => switch (data[key]) {
      final num value when value.isFinite && value >= 0 => value.toDouble(),
      _ => null,
    };
    final width = size('ribbonTextWidth');
    final inset = size('ribbonInset');
    final shape = size('ribbonPhotoShape');
    final space = size('ribbonGap');
    if (width == null && inset == null && shape == null && space == null) {
      return this;
    }
    return _with(
      textWidth: stacked ? null : width,
      textLeft: stacked ? null : inset,
      insetAuthored: !stacked && inset != null,
      photoShape: shape,
      gap: space,
    );
  }

  /// This layout at [scale] times its size (the block's own,
  /// `WebsiteBlockContentScale`): its photos and, beside them, its text and
  /// the column it takes, so a shorter block is the same composition,
  /// smaller, with the rest for the photos. The storefront's stylesheet does
  /// the same with `--cs`.
  WebsiteRibbonLayout scaled(double scale) {
    if (scale == 1) return this;
    if (stacked) return _with(height: height * scale, scale: scale);
    double atLeast(double value, double floor) => value < floor ? floor : value;
    return _with(
      height: height * scale,
      titleSize: titleSize * scale,
      ledeSize: atLeast(ledeSize * scale, 12),
      eyebrowSize: atLeast(eyebrowSize * scale, 10),
      noteSize: atLeast(noteSize * scale, 11),
      textWidth: atLeast(textWidth * scale, minTextWidth),
      scale: scale,
    );
  }

  WebsiteRibbonLayout _with({
    double? height,
    double? gap,
    double? titleSize,
    double? ledeSize,
    double? eyebrowSize,
    double? noteSize,
    double? textLeft,
    double? textWidth,
    double? photoShape,
    bool? insetAuthored,
    double? scale,
  }) => WebsiteRibbonLayout._(
    band: band,
    height: height ?? this.height,
    gap: gap ?? this.gap,
    secondsPerPhoto: secondsPerPhoto,
    titleSize: titleSize ?? this.titleSize,
    ledeSize: ledeSize ?? this.ledeSize,
    eyebrowSize: eyebrowSize ?? this.eyebrowSize,
    noteSize: noteSize ?? this.noteSize,
    textLeft: textLeft ?? this.textLeft,
    textWidth: textWidth ?? this.textWidth,
    photoShape: photoShape ?? this.photoShape,
    insetAuthored: insetAuthored ?? this.insetAuthored,
    scale: scale ?? this.scale,
  );
}
