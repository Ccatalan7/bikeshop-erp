import '../theme/website_theme_roles.dart';

/// The width bands a page's texts are sized for, measured on the window as
/// the store's stylesheet measures it: phone under 600, tablet to 1023,
/// desktop from 1024.
enum WebsiteTextBand {
  desktop,
  tablet,
  phone;

  static WebsiteTextBand forWidth(double width) => width < 600
      ? WebsiteTextBand.phone
      : width < 1024
          ? WebsiteTextBand.tablet
          : WebsiteTextBand.desktop;

  /// How much of its desktop size a title keeps: the section titles' 48,
  /// 42 and 36 px.
  double get titleScale => switch (this) {
        WebsiteTextBand.desktop => 1,
        WebsiteTextBand.tablet => 0.875,
        WebsiteTextBand.phone => 0.75,
      };
}

/// The keys of a text's formatting (`TextFormatting`'s JSON) that name the
/// theme instead of a value of their own.
abstract final class WebsiteTextFormattingKeys {
  /// One of the theme's text styles ([WebsiteTextStyle]).
  static const textStyle = 'textStyle';

  /// One of the theme's colors ([WebsiteTextColorRole]). Not in `textColor`:
  /// the apps before it read that key as a number.
  static const colorRole = 'colorRole';

  /// How wide the text's box is, in pixels, never wider than its block:
  /// its words fall into place inside, as in a text of a composed slide
  /// (owner, 2026-12-10: «¿por qué un recuadro de texto del carrusel se
  /// puede cambiar de tamaño y el de Instagram no?»).
  static const boxWidth = 'boxWidth';
  static const boxWidthMin = 60.0;
  static const boxWidthMax = 2400.0;

  /// The box's width [formatting] holds, inside its range; `null` for none.
  static double? boxWidthOf(Map<dynamic, dynamic> formatting) =>
      switch (formatting[boxWidth]) {
        final num width when width.isFinite && width > 0 =>
          width.toDouble().clamp(boxWidthMin, boxWidthMax).toDouble(),
        _ => null,
      };
}

/// A style of the site's theme a text takes (`formatting.textStyle`): the
/// type scale every block shares, sized from the theme's title and body
/// sizes, so a theme change moves every text that names one. One owner for
/// the store's HTML (its `--ts-*` variables) and the Flutter canvas.
///
/// The titles are the sections' own (`.sec-t`: the heading font in
/// capitals, 48, 42 and 36 px for a 48 px theme); the eyebrow is the
/// sections' eyebrow; the paragraph is the body text.
enum WebsiteTextStyle {
  title1('title1', 'Título 1'),
  title2('title2', 'Título 2'),
  title3('title3', 'Título 3'),
  eyebrow('eyebrow', 'Antetítulo'),
  body('body', 'Párrafo'),
  note('note', 'Nota');

  const WebsiteTextStyle(this.storageValue, this.label);

  final String storageValue;
  final String label;

  static WebsiteTextStyle? fromStorage(Object? raw) {
    for (final style in values) {
      if (style.storageValue == raw) return style;
    }
    return null;
  }

  bool get isTitle =>
      this == WebsiteTextStyle.title1 ||
      this == WebsiteTextStyle.title2 ||
      this == WebsiteTextStyle.title3;

  /// Drawn in the theme's heading font; the rest in its body font.
  bool get usesHeadingFont => isTitle;

  /// The design's weight, before a family that only has its regular face
  /// changes how it is drawn.
  int get weight => switch (this) {
        WebsiteTextStyle.title1 ||
        WebsiteTextStyle.title2 ||
        WebsiteTextStyle.title3 =>
          500,
        WebsiteTextStyle.eyebrow => 600,
        WebsiteTextStyle.body || WebsiteTextStyle.note => 400,
      };

  /// Drawn in capitals.
  bool get uppercase => isTitle || this == WebsiteTextStyle.eyebrow;

  /// The space between letters, in ems of its size.
  double get letterSpacingEm => this == WebsiteTextStyle.eyebrow ? 0.18 : 0;

  /// Line height as a multiple of its size.
  double get lineHeight => switch (this) {
        WebsiteTextStyle.title1 ||
        WebsiteTextStyle.title2 ||
        WebsiteTextStyle.title3 =>
          1.05,
        WebsiteTextStyle.eyebrow => 1.3,
        WebsiteTextStyle.body || WebsiteTextStyle.note => 1.5,
      };

  /// Its size in px at [band], for a theme whose titles are [headingSize]
  /// and whose body text is [bodySize].
  double size(
    WebsiteTextBand band, {
    required double headingSize,
    required double bodySize,
  }) {
    final scale = band.titleScale;
    return switch (this) {
      WebsiteTextStyle.title1 => (headingSize * 4 / 3 * scale).roundToDouble(),
      WebsiteTextStyle.title2 => (headingSize * scale).roundToDouble(),
      WebsiteTextStyle.title3 => (headingSize * 3 / 4 * scale).roundToDouble(),
      WebsiteTextStyle.eyebrow =>
        (bodySize * (band == WebsiteTextBand.phone ? 12 : 13) / 16)
            .roundToDouble(),
      WebsiteTextStyle.body => bodySize,
      WebsiteTextStyle.note => (bodySize * 7 / 8).roundToDouble(),
    };
  }

  /// Its line height in px at [band], whole as the stylesheet draws it.
  double lineHeightPx(
    WebsiteTextBand band, {
    required double headingSize,
    required double bodySize,
  }) =>
      (size(band, headingSize: headingSize, bodySize: bodySize) * lineHeight)
          .roundToDouble();

  /// The CSS variable of its size (`--ts-title1`); its line height is the
  /// same name with `-lh`.
  String get cssVariable => '--ts-$storageValue';
}

/// A color of the site's theme a text takes (`formatting.colorRole`): it
/// follows the theme when the theme changes, where `textColor` keeps the
/// value chosen.
enum WebsiteTextColorRole {
  text('text', 'Texto'),
  brand('brand', 'Marca'),
  accent('accent', 'Acento'),
  muted('muted', 'Suave'),
  white('white', 'Blanco');

  const WebsiteTextColorRole(this.storageValue, this.label);

  final String storageValue;
  final String label;

  static WebsiteTextColorRole? fromStorage(Object? raw) {
    for (final role in values) {
      if (role.storageValue == raw) return role;
    }
    return null;
  }

  /// The color [theme] gives it.
  WebsiteRgba colorIn(WebsiteThemeRoles theme) => switch (this) {
        WebsiteTextColorRole.text => theme.onSurface,
        WebsiteTextColorRole.brand => theme.primary,
        WebsiteTextColorRole.accent => theme.accent,
        WebsiteTextColorRole.muted => theme.onSurfaceVariant,
        WebsiteTextColorRole.white => WebsiteRgba.fromArgb(0xFFFFFFFF),
      };

  /// The page's variable for it (`websiteBlocksCss`'s `:root`).
  String get css => switch (this) {
        WebsiteTextColorRole.text => 'var(--w-on)',
        WebsiteTextColorRole.brand => 'var(--w-prim)',
        WebsiteTextColorRole.accent => 'var(--w-accent)',
        WebsiteTextColorRole.muted => 'var(--w-onv)',
        WebsiteTextColorRole.white => '#fff',
      };
}
