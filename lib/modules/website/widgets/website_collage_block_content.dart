import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vinabike_public_core/modules/website/models/website_collage.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_content.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_tone.dart';
import 'package:vinabike_public_core/public_store/models/storefront_logo_source.dart';

import 'website_section_frame.dart';

/// A gallery drawn as a collage (`layout: collage`, 2026-12-01): the photos
/// cover the whole block edge to edge, the text piece and the shop's badge
/// sit on them. The geometry, the order of the photos and the sizes are
/// `website_collage.dart`'s, shared with the HTML storefront
/// (`CollageSectionView`), so the Flutter canvas and the visitor's page
/// draw the same composition at the same width.
class WebsiteCollageBlockContent extends StatelessWidget {
  const WebsiteCollageBlockContent({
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

  /// The store's settings (the Instagram photos, the profile link and the
  /// logo), as the editor holds them.
  final String Function(String key) setting;
  final String? headingFont;
  final String? bodyFont;
  final WebsiteSectionImageProviderBuilder? imageProviderBuilder;

  /// The moment the dates are told from; now by default.
  final DateTime? now;

  static const rootKey = ValueKey<String>('website-collage-root');
  static const textKey = ValueKey<String>('website-collage-text');
  static const badgeKey = ValueKey<String>('website-collage-badge');

  static ValueKey<String> tileKey(int index) =>
      ValueKey<String>('website-collage-tile-$index');

  @override
  Widget build(BuildContext context) {
    final instagram = websiteGalleryUsesInstagram(data);
    final photos = websiteCollagePhotos(
      data: data,
      setting: setting,
      includeEmpty: !instagram,
    );
    final palette = _CollagePalette.of(context, primaryColor, data);
    final moment = now ?? DateTime.now();
    return KeyedSubtree(
      key: rootKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : WebsiteCollageComposition.desktop.designWidth;
          final composition = WebsiteCollageComposition.forWidth(width);
          final scale = composition.scaleFor(width);
          final height = composition.heightFor(width);
          final xf = width / composition.designWidth;
          final yf = height / composition.designHeight;
          Rect place(WebsiteCollageRect rect) => Rect.fromLTWH(
                rect.left * xf,
                rect.top * yf,
                rect.width * xf,
                rect.height * yf,
              );

          final shown = photos.take(composition.slots.length).toList();
          final order = [
            for (var index = 0; index < shown.length; index++) index,
          ]..sort(
              (a, b) => composition.slots[a].paint.compareTo(
                composition.slots[b].paint,
              ),
            );
          final badge = composition.badgeCenter;

          return Container(
            width: width,
            height: height,
            color: palette.ground,
            child: ClipRect(
              child: Stack(
                children: [
                  for (final index in order)
                    Positioned.fromRect(
                      rect: place(composition.slots[index].rect),
                      child: _CollageTile(
                        key: tileKey(index),
                        photo: shown[index],
                        dated: index < WebsiteCollageComposition.datedPlaces &&
                            shown[index].kind == WebsiteInstagramKind.story,
                        palette: palette,
                        accentColor: accentColor,
                        bodyFont: bodyFont,
                        now: moment,
                        imageProviderBuilder: imageProviderBuilder,
                      ),
                    ),
                  Positioned.fromRect(
                    rect: place(composition.text),
                    child: _CollageText(
                      key: textKey,
                      data: data,
                      composition: composition,
                      scale: scale,
                      palette: palette,
                      instagram: instagram,
                      headingFont: headingFont,
                      bodyFont: bodyFont,
                    ),
                  ),
                  if (badge != null)
                    Positioned(
                      left: (badge.x - composition.badgeSize / 2) * xf,
                      top: (badge.y - composition.badgeSize / 2) * yf,
                      width: composition.badgeSize * scale,
                      height: composition.badgeSize * scale,
                      child: _CollageBadge(
                        key: badgeKey,
                        logo: setting('logo_url').trim().startsWith('https://')
                            ? setting('logo_url').trim()
                            : storefrontBundledLogoAsset,
                        palette: palette,
                        accentColor: accentColor,
                      ),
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

/// The collage's colors, from the theme's primary as the storefront mixes
/// them (`collageCss`), or on the background the operator gave the block.
class _CollagePalette {
  _CollagePalette._(Color primary, {Color? own, bool onDark = false})
      : ground = own == null ? Color.lerp(primary, Colors.black, 0.42)! : null,
        tile = Color.lerp(primary, Colors.black, 0.28)!,
        mist = own ?? Color.lerp(Colors.white, primary, 0.09)!,
        ink = onDark ? Colors.white : Color.lerp(primary, Colors.black, 0.42)!,
        onInk = onDark ? own! : Colors.white,
        kicker = own == null
            ? Color.lerp(primary, Colors.white, 0.22)!
            : (onDark ? Colors.white : Color.lerp(primary, Colors.black, 0.42)!)
                .withValues(alpha: 0.78);

  factory _CollagePalette.of(
    BuildContext context,
    Color primary,
    Map<String, dynamic> data,
  ) {
    final own = websiteBlockGround(context, data);
    return _CollagePalette._(
      primary,
      own: own,
      onDark: own != null &&
          WebsiteSectionTone.light.under(data) == WebsiteSectionTone.dark,
    );
  }

  /// What shows between the photos; `null`: the block's own background,
  /// painted around it.
  final Color? ground;
  final Color tile;
  final Color mist;
  final Color ink;

  /// What is written on a button of its words' color.
  final Color onInk;
  final Color kicker;

  Color get lede => Color.lerp(ink, mist, 0.2)!;
  Color get meta => Color.lerp(ink, mist, 0.36)!;
}

class _CollageTile extends StatelessWidget {
  const _CollageTile({
    super.key,
    required this.photo,
    required this.palette,
    required this.accentColor,
    required this.now,
    this.dated = false,
    this.bodyFont,
    this.imageProviderBuilder,
  });

  final WebsiteCollagePhoto photo;

  /// It always says when ([WebsiteCollageComposition.datedPlaces]).
  final bool dated;
  final _CollagePalette palette;
  final Color accentColor;
  final DateTime now;
  final String? bodyFont;
  final WebsiteSectionImageProviderBuilder? imageProviderBuilder;

  @override
  Widget build(BuildContext context) {
    final takenAt = photo.takenAt;
    final recent = takenAt != null && now.difference(takenAt).inDays < 7;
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
          if (takenAt != null && (recent || dated))
            Positioned(
              left: 10,
              bottom: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xC70E2337),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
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
                        const SizedBox(width: 7),
                      ],
                      Text(
                        websiteCollageWhen(takenAt, now).toUpperCase(),
                        style: TextStyle(
                          fontFamily: bodyFont,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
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

class _CollageText extends StatelessWidget {
  const _CollageText({
    super.key,
    required this.data,
    required this.composition,
    required this.scale,
    required this.palette,
    required this.instagram,
    this.headingFont,
    this.bodyFont,
  });

  final Map<String, dynamic> data;
  final WebsiteCollageComposition composition;
  final double scale;
  final _CollagePalette palette;
  final bool instagram;
  final String? headingFont;
  final String? bodyFont;

  double _size(double design, {double min = 0}) =>
      math.max(min, design * scale);

  @override
  Widget build(BuildContext context) {
    final eyebrow = websiteSectionText(data, const ['eyebrow']).trim();
    final title = websiteSectionText(data, const ['title']).trim();
    final lede = websiteSectionText(data, const ['subtitle']).trim();
    final note = websiteSectionText(data, const ['note']).trim();
    final buttonText = websiteSectionText(data, const ['buttonText']).trim();
    final gap = _size(composition.textGap);
    final phone = composition.band == WebsiteCollageBand.phone;
    final children = <Widget>[
      if (eyebrow.isNotEmpty)
        Row(
          children: [
            if (instagram) ...[
              Icon(
                Icons.camera_alt_outlined,
                size: _size(composition.eyebrowSize, min: 11) * 1.4,
                color: palette.kicker,
              ),
              SizedBox(width: _size(composition.eyebrowSize) * 0.7),
            ],
            Flexible(
              child: Text(
                eyebrow.toUpperCase(),
                style: TextStyle(
                  fontFamily: bodyFont,
                  fontSize: _size(
                    composition.eyebrowSize,
                    min: WebsiteCollageComposition.minEyebrowSize,
                  ),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.8,
                  height: 1,
                  color: palette.kicker,
                ),
              ),
            ),
          ],
        ),
      if (title.isNotEmpty)
        Text(
          title.toUpperCase(),
          style: TextStyle(
            fontFamily: headingFont,
            fontSize: _size(composition.titleSize),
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
            fontSize: _size(
              composition.ledeSize,
              min: WebsiteCollageComposition.minLedeSize,
            ),
            height: 1.5,
            color: palette.lede,
          ),
        ),
      if (buttonText.isNotEmpty)
        Align(
          alignment: phone ? Alignment.center : Alignment.centerLeft,
          child: Container(
            constraints: BoxConstraints(
              minHeight: _size(
                composition.buttonHeight,
                min: WebsiteCollageComposition.minButtonHeight,
              ),
              minWidth: phone ? double.infinity : 0,
            ),
            padding: EdgeInsets.symmetric(horizontal: _size(22)),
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
                      fontSize: _size(16, min: 15),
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
      if (note.isNotEmpty)
        Text(
          note,
          style: TextStyle(
            fontFamily: bodyFont,
            fontSize: _size(
              composition.noteSize,
              min: WebsiteCollageComposition.minNoteSize,
            ),
            fontWeight: FontWeight.w500,
            height: 1.4,
            color: palette.meta,
          ),
        ),
    ];
    return ColoredBox(
      color: palette.mist,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _ContourPainter(palette.ink)),
            Padding(
              padding: EdgeInsets.all(_size(composition.textPadding)),
              // A piece too short for its words cuts them, as the HTML's
              // `overflow:hidden`, instead of overflowing its box.
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight.isFinite
                          ? constraints.maxHeight
                          : 0,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (index, child) in children.indexed) ...[
                          if (index > 0) SizedBox(height: gap),
                          child,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The contour lines behind the text, the desktop piece's rings sliced to
/// the piece that holds them (as the HTML's `preserveAspectRatio slice`).
class _ContourPainter extends CustomPainter {
  _ContourPainter(this.ink);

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
  bool shouldRepaint(_ContourPainter oldDelegate) => oldDelegate.ink != ink;
}

class _CollageBadge extends StatelessWidget {
  const _CollageBadge({
    super.key,
    required this.logo,
    required this.palette,
    required this.accentColor,
  });

  final String logo;
  final _CollagePalette palette;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        // Painted in order: the soft shadow, the accent ring, then the
        // light ring between the ring and the badge.
        boxShadow: [
          const BoxShadow(
            color: Color(0x4D0F2236),
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
          BoxShadow(color: accentColor, spreadRadius: 6),
          BoxShadow(color: palette.mist, spreadRadius: 3),
        ],
      ),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.76,
          child: logo.isEmpty
              ? const SizedBox.shrink()
              : logo.startsWith('http')
                  ? Image.network(logo,
                      errorBuilder: (_, __, ___) => const SizedBox())
                  : Image.asset(logo,
                      errorBuilder: (_, __, ___) => const SizedBox()),
        ),
      ),
    );
  }
}
