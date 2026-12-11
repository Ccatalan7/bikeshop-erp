import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_content_scale.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_collage.dart';
import 'package:vinabike_public_core/modules/website/models/website_ribbon.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_content.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_tone.dart';

import 'website_section_frame.dart';

/// A gallery drawn as a ribbon (`layout: ribbon`, «Cinta», 2026-12-02): the
/// text on the left and the photos beside it, each as tall as the block,
/// with its date inside. On the phone the block is one line (the eyebrow and
/// two round icon buttons, follow and pause) over the ribbon. The sizes and
/// the order of the photos are
/// `website_ribbon.dart`'s and `website_collage.dart`'s, shared with the
/// HTML storefront (`RibbonSectionView`).
///
/// The canvas draws the ribbon still, from its first photo, and lets it be
/// dragged: the visitor's page is the one that moves it.
class WebsiteRibbonBlockContent extends StatelessWidget {
  const WebsiteRibbonBlockContent({
    super.key,
    required this.data,
    required this.primaryColor,
    required this.accentColor,
    required this.setting,
    this.headingFont,
    this.bodyFont,
    this.imageProviderBuilder,
    this.now,
  });

  final Map<String, dynamic> data;
  final Color primaryColor;
  final Color accentColor;

  /// The store's settings (the Instagram photos and the profile link), as
  /// the editor holds them.
  final String Function(String key) setting;
  final String? headingFont;
  final String? bodyFont;
  final WebsiteSectionImageProviderBuilder? imageProviderBuilder;

  /// The moment the dates are told from; now by default.
  final DateTime? now;

  static const rootKey = ValueKey<String>('website-ribbon-root');
  static const textKey = ValueKey<String>('website-ribbon-text');
  static const stripKey = ValueKey<String>('website-ribbon-strip');

  static ValueKey<String> cardKey(int index) =>
      ValueKey<String>('website-ribbon-card-$index');

  @override
  Widget build(BuildContext context) {
    final instagram = websiteGalleryUsesInstagram(data);
    final photos = websiteCollagePhotos(
      data: data,
      setting: setting,
      includeEmpty: !instagram,
    ).take(WebsiteRibbonLayout.maxPhotos).toList();
    final palette = _RibbonPalette.of(context, primaryColor, data);
    final moment = now ?? DateTime.now();
    final moving = photos.length >= WebsiteRibbonLayout.minMoving;
    return KeyedSubtree(
      key: rootKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : WebsiteRibbonLayout.desktopFrom;
          // The layout at the operator's own sizes, times the block's.
          final layout = WebsiteRibbonLayout.forWidth(width)
              .scaled(
                WebsiteBlockContentScale.resolve(
                  WebsiteBlockType.gallery,
                  data,
                ),
              )
              .withSizes(data);
          final text = _RibbonText(
            key: textKey,
            data: data,
            layout: layout,
            palette: palette,
            instagram: instagram,
            moving: moving,
            headingFont: headingFont,
            bodyFont: bodyFont,
          );
          Widget strip(double lead) => SizedBox(
                height: layout.height,
                child: ListView.separated(
                  key: stripKey,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(left: lead),
                  itemCount: photos.length,
                  separatorBuilder: (_, __) => SizedBox(width: layout.gap),
                  itemBuilder: (context, index) => SizedBox(
                    key: cardKey(index),
                    width: layout.photoWidth,
                    child: _RibbonCard(
                      photo: photos[index],
                      layout: layout,
                      palette: palette,
                      accentColor: accentColor,
                      bodyFont: bodyFont,
                      now: moment,
                      showsDate: data['ribbonDates'] != false,
                      imageProviderBuilder: imageProviderBuilder,
                    ),
                  ),
                ),
              );

          if (layout.stacked) {
            return ColoredBox(
              color: palette.backdrop,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  text,
                  if (photos.isNotEmpty) strip(layout.textLeft),
                ],
              ),
            );
          }

          final margin = layout.marginFor(width);
          final panel = layout.panelFor(width);
          const fade = WebsiteRibbonLayout.fade;
          return Container(
            width: width,
            height: layout.height,
            color: palette.backdrop,
            child: ClipRect(
              child: Stack(
                children: [
                  if (data['ribbonLines'] != false)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: panel,
                      child: CustomPaint(
                        painter: _RibbonContourPainter(palette.ink),
                      ),
                    ),
                  if (photos.isNotEmpty)
                    Positioned(
                      left: panel - fade,
                      top: 0,
                      right: 0,
                      bottom: 0,
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (rect) => LinearGradient(
                          colors: const [Colors.transparent, Colors.black],
                          stops: [
                            0,
                            rect.width > 0
                                ? math.min(1.0, fade / rect.width)
                                : 1.0,
                          ],
                        ).createShader(rect),
                        child: strip(fade),
                      ),
                    ),
                  Positioned(
                    left: margin,
                    top: 0,
                    bottom: 0,
                    width: layout.textWidth,
                    child: text,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The ribbon's colors, from the theme's primary as the storefront mixes
/// them (`ribbonCss`), or on the background the operator gave the block.
class _RibbonPalette {
  _RibbonPalette._({
    required Color primary,
    required this.ground,
    required this.backdrop,
    required bool own,
    required bool onLight,
  })  : tile = Color.lerp(primary, Colors.black, 0.28)!,
        ink = onLight ? Color.lerp(primary, Colors.black, 0.42)! : Colors.white,
        onInk = onLight ? Colors.white : ground,
        kicker = !own
            ? Color.lerp(primary, const Color(0xFFBFE0FF), 0.7)!
            : (onLight ? Color.lerp(primary, Colors.black, 0.42)! : Colors.white)
                .withValues(alpha: 0.78);

  factory _RibbonPalette.of(
    BuildContext context,
    Color primary,
    Map<String, dynamic> data,
  ) {
    final own = websiteBlockGround(context, data);
    final design = Color.lerp(primary, Colors.black, 0.42)!;
    return _RibbonPalette._(
      primary: primary,
      ground: own ?? design,
      // The block's own background is painted around it.
      backdrop: own == null ? design : Colors.transparent,
      own: own != null,
      onLight: own != null &&
          WebsiteSectionTone.dark.under(data) != WebsiteSectionTone.dark,
    );
  }

  final Color ground;
  final Color backdrop;
  final Color tile;
  final Color kicker;

  /// Its words, and what is written on a button of their color.
  final Color ink;
  final Color onInk;
}

class _RibbonCard extends StatelessWidget {
  const _RibbonCard({
    required this.photo,
    required this.layout,
    required this.palette,
    required this.accentColor,
    required this.now,
    required this.showsDate,
    this.bodyFont,
    this.imageProviderBuilder,
  });

  final bool showsDate;
  final WebsiteCollagePhoto photo;
  final WebsiteRibbonLayout layout;
  final _RibbonPalette palette;
  final Color accentColor;
  final DateTime now;
  final String? bodyFont;
  final WebsiteSectionImageProviderBuilder? imageProviderBuilder;

  @override
  Widget build(BuildContext context) {
    final takenAt = photo.takenAt;
    final recent = takenAt != null && now.difference(takenAt).inDays < 7;
    final desktop = layout.band == WebsiteRibbonBand.desktop;
    final inset = desktop ? 14.0 : 10.0;
    final alignment = Alignment(photo.focalX * 2 - 1, photo.focalY * 2 - 1);
    final provider = photo.imageUrl.isEmpty
        ? null
        : imageProviderBuilder?.call(photo.imageUrl) ??
            NetworkImage(photo.imageUrl);
    return ColoredBox(
      color: palette.tile,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (provider != null)
            Image(
              image: provider,
              fit: BoxFit.cover,
              alignment: alignment,
              semanticLabel: photo.altText.isEmpty ? null : photo.altText,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          if (photo.kind == WebsiteInstagramKind.story && takenAt != null)
            Positioned(
              left: inset,
              right: inset,
              top: inset,
              height: 2,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.circular(2)),
                  gradient: LinearGradient(
                    colors: [
                      Colors.white,
                      Colors.white,
                      Color(0x6BFFFFFF),
                      Color(0x6BFFFFFF),
                    ],
                    stops: [0, 0.34, 0.34, 1],
                  ),
                ),
              ),
            ),
          if (showsDate && takenAt != null)
            Positioned(
              left: inset,
              bottom: inset,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xC70E2337),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: desktop ? 12 : 10,
                    vertical: desktop ? 7 : 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (recent) ...[
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: accentColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: desktop ? 8 : 7),
                      ],
                      Text(
                        websiteCollageWhen(takenAt, now).toUpperCase(),
                        style: TextStyle(
                          fontFamily: bodyFont,
                          fontSize: desktop ? 12 : 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: desktop ? 1.44 : 1.2,
                          height: 1,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RibbonText extends StatelessWidget {
  const _RibbonText({
    super.key,
    required this.data,
    required this.layout,
    required this.palette,
    required this.instagram,
    required this.moving,
    this.headingFont,
    this.bodyFont,
  });

  final Map<String, dynamic> data;
  final WebsiteRibbonLayout layout;
  final _RibbonPalette palette;
  final bool instagram;
  final bool moving;
  final String? headingFont;
  final String? bodyFont;

  Widget _eyebrow(String eyebrow) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (instagram) ...[
            Icon(
              Icons.camera_alt_outlined,
              size: layout.eyebrowSize * 1.35,
              color: layout.stacked ? palette.ink : palette.kicker,
            ),
            SizedBox(width: layout.eyebrowSize * 0.7),
          ],
          Flexible(
            child: Text(
              eyebrow.toUpperCase(),
              maxLines: layout.stacked ? 1 : null,
              overflow: layout.stacked ? TextOverflow.ellipsis : null,
              style: TextStyle(
                fontFamily: bodyFont,
                fontSize: layout.eyebrowSize,
                // The phone's only heading: white and bold.
                fontWeight: layout.stacked ? FontWeight.w700 : FontWeight.w600,
                letterSpacing:
                    layout.eyebrowSize * (layout.stacked ? 0.12 : 0.14),
                height: 1,
                color: layout.stacked ? palette.ink : palette.kicker,
              ),
            ),
          ),
        ],
      );

  Widget _round(IconData icon, double size, {String? label}) => Semantics(
        label: label,
        button: label != null,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: palette.ink.withValues(alpha: 0.3)),
          ),
          child: Icon(icon, size: 18, color: palette.ink),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final eyebrow = websiteSectionText(data, const ['eyebrow']).trim();
    final title = websiteSectionText(data, const ['title']).trim();
    final lede = websiteSectionText(data, const ['subtitle']).trim();
    final note = websiteSectionText(data, const ['note']).trim();
    final buttonText = websiteSectionText(data, const ['buttonText']).trim();
    if (layout.stacked) {
      // The phone: one line, the eyebrow and the two icon buttons; the
      // title stays for screen readers.
      const icon = WebsiteRibbonLayout.iconButton;
      return Semantics(
        container: true,
        explicitChildNodes: true,
        header: title.isNotEmpty,
        label: title.isEmpty ? null : title,
        child: SizedBox(
          height: WebsiteRibbonLayout.phoneHeaderHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: layout.textLeft),
            child: Row(
              children: [
                Expanded(
                  child: eyebrow.isEmpty
                      ? const SizedBox.shrink()
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: _eyebrow(eyebrow),
                        ),
                ),
                _round(
                  Icons.person_add_alt,
                  icon,
                  label: buttonText.isNotEmpty
                      ? buttonText
                      : 'Síguenos en Instagram',
                ),
                if (moving) ...[
                  const SizedBox(width: 8),
                  _round(Icons.pause, icon, label: 'Pausar las fotos'),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final desktop = layout.band == WebsiteRibbonBand.desktop;
    final gap = desktop ? 20.0 : 18.0;
    final children = <Widget>[
      if (eyebrow.isNotEmpty) _eyebrow(eyebrow),
      if (title.isNotEmpty)
        Text(
          title.toUpperCase(),
          style: TextStyle(
            fontFamily: headingFont,
            fontSize: layout.titleSize,
            fontWeight: FontWeight.w600,
            height: 1.02,
            color: palette.ink,
          ),
        ),
      if (lede.isNotEmpty)
        Text(
          lede,
          style: TextStyle(
            fontFamily: bodyFont,
            fontSize: layout.ledeSize,
            height: 1.5,
            color: palette.ink.withValues(alpha: 0.8),
          ),
        ),
      if (buttonText.isNotEmpty || moving)
        Row(
          children: [
            if (buttonText.isNotEmpty)
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  decoration: BoxDecoration(
                    color: palette.ink,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          buttonText,
                          style: TextStyle(
                            fontFamily: bodyFont,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                            color: palette.onInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(Icons.arrow_forward, size: 18, color: palette.onInk),
                    ],
                  ),
                ),
              ),
            if (buttonText.isNotEmpty && moving) const SizedBox(width: 12),
            if (moving) _round(Icons.pause, 48, label: 'Pausar las fotos'),
          ],
        ),
      if (note.isNotEmpty)
        Text(
          note,
          style: TextStyle(
            fontFamily: bodyFont,
            fontSize: layout.noteSize,
            fontWeight: FontWeight.w500,
            height: 1.4,
            color: palette.ink.withValues(alpha: 0.62),
          ),
        ),
    ];
    final column = Column(
      mainAxisSize: MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0) SizedBox(height: gap),
          child,
        ],
      ],
    );
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: layout.height),
        child: column,
      ),
    );
  }
}

/// The contour lines behind the text, the collage's rings (as the HTML
/// slices them to the text).
class _RibbonContourPainter extends CustomPainter {
  _RibbonContourPainter(this.ink);

  final Color ink;

  static final _rings = websiteCollageContours(
    WebsiteCollageComposition.desktop,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final piece = WebsiteCollageComposition.desktop.text;
    final fit = math.max(size.width / piece.width, size.height / piece.height);
    final dx = (size.width - piece.width * fit) / 2;
    final dy = (size.height - piece.height * fit) / 2;
    for (final ring in _rings) {
      final path = Path();
      for (final (index, point) in ring.points.indexed) {
        final offset = Offset(dx + point.x * fit, dy + point.y * fit);
        if (index == 0) {
          path.moveTo(offset.dx, offset.dy);
        } else {
          path.lineTo(offset.dx, offset.dy);
        }
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ring.index ? 1.6 : 1.1
          ..color = ink.withValues(alpha: ring.index ? 0.13 : 0.075),
      );
    }
  }

  @override
  bool shouldRepaint(_RibbonContourPainter oldDelegate) =>
      oldDelegate.ink != ink;
}
