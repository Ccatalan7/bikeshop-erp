import 'package:vinabike_public_core/modules/website/theme/website_theme_color_value.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/theme/public_header_contrast.dart';

/// How the header looks, as the editor's «Encabezado» holds it. Until
/// 2026-12-10 these settings were the Flutter store's only: the panel
/// offered them and the site did not move.
class SiteHeaderLook {
  const SiteHeaderLook._({
    required this.floats,
    required this.stays,
    required this.lightWords,
    required this.darkWordsOverCover,
    required this.background,
    required this.shadow,
    required this.uppercase,
  });

  factory SiteHeaderLook.of(String Function(String key) setting) {
    final style = setting('header_style');
    final contrast = PublicHeaderContrastModeX.parse(
      setting('header_color_mode'),
    );
    final argb =
        parseWebsiteThemeColorValue(setting('header_bg_color')) ?? 0xFFFFFFFF;
    return SiteHeaderLook._(
      floats: style != 'solid',
      stays: style != 'transparent',
      lightWords: contrast.usesLightForegroundOn(
        isOverlay: false,
        backgroundArgb: argb,
      ),
      darkWordsOverCover: contrast == PublicHeaderContrastMode.light,
      background: WebsiteRgba.fromArgb(argb),
      shadow: setting('header_shadow') == 'true',
      uppercase: setting('header_navigation_uppercase') != 'false',
    );
  }

  /// Over the home's first block while the page is at its top («Sólido»:
  /// never).
  final bool floats;

  /// In sight as the page scrolls («Sobre la portada»: it goes with it).
  final bool stays;

  /// White words on its background, and dark ones over the cover.
  final bool lightWords;
  final bool darkWordsOverCover;

  final WebsiteRgba background;
  final bool shadow;
  final bool uppercase;

  /// The header's classes besides its own.
  String get classes => [
    if (!stays) 'goes',
    if (lightWords) 'lit',
    if (darkWordsOverCover) 'ink',
  ].join(' ');

  /// The properties the header's stylesheet reads: only those that are not
  /// the design's.
  String get css => [
    if (background.css != WebsiteRgba.white.css) '--hd-bg:${background.css}',
    if (shadow) '--hd-shadow:0 1px 2px rgb(0 0 0 / .16),0 3px 8px rgb(0 0 0 / .1)',
    if (!uppercase) '--hd-case:none',
  ].join(';');
}
