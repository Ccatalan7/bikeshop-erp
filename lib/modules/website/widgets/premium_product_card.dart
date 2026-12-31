import 'package:flutter/material.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';

import '../../../public_store/utils/product_url.dart';
import '../../../public_store/widgets/public_link_semantics.dart';
import '../../../shared/utils/chilean_utils.dart';
import 'website_section_frame.dart';

/// The product card of the website (2026-11-30), as the HTML storefront's
/// `productCard` draws it: the photo on a rounded tile lit from above, which
/// a white supplier photo melts into, with «Nuevo» in the site's accent on
/// what arrived in the last 30 days. Under it go the brand in small capitals,
/// the name as the catalog writes it and the price in the heading font, calm
/// in ink, with «En stock» when asked. The «+» is a round button on the
/// photo's corner.
///
/// - [interactionsEnabled] is an EXPLICIT interaction flag: visitor surfaces
///   (public AND Preview) enable it; editors (Edit blocks, editable Canvas)
///   disable it. It carries no preview-data semantics.
/// - When interactive, tapping navigates to the product's public URL.
/// - [showAdd] puts a «+» on the photo; [onAdd] adds one to the cart (inert
///   while editing).
/// - [row] lays it on its side, a row of the products block's list layout.
class PremiumProductCard extends StatefulWidget {
  final String productId;
  final String? productSku;
  final String? productBrand;
  final String name;
  final double price;
  final String? imageUrl;

  /// The price's font, the site's heading font (the theme's headline font
  /// when null).
  final String? headingFont;
  final String? bodyFont;
  final bool showPrice;
  final bool showSku;
  final bool showBrand;
  final bool showStock;
  final bool showAdd;
  final VoidCallback? onAdd;
  final bool interactionsEnabled;
  final void Function(String route)? onNavigate;

  /// «Nuevo» on the photo: the product arrived in the last 30 days.
  final bool isNew;

  /// The badge's color, the site's accent (the theme's tertiary when null).
  final Color? accentColor;

  /// How it lies down as a row; an upright card when null.
  final PremiumProductRow? row;

  const PremiumProductCard({
    super.key,
    required this.productId,
    this.productSku,
    this.productBrand,
    required this.name,
    required this.price,
    this.imageUrl,
    this.headingFont,
    this.bodyFont,
    this.showPrice = true,
    this.showSku = false,
    this.showBrand = false,
    this.showStock = false,
    this.showAdd = false,
    this.onAdd,
    required this.interactionsEnabled,
    this.onNavigate,
    this.isNew = false,
    this.accentColor,
    this.row,
  });

  /// Whether a product created at [createdAt] is «Nuevo» (30 days).
  static bool arrivedRecently(DateTime createdAt) =>
      DateTime.now().toUtc().difference(createdAt.toUtc()).inDays < 30;

  /// The «+» on the photo.
  static const addKey = ValueKey<String>('premium-product-card-add');

  /// How tall the words under the photo are for a [width]: a grid gives each
  /// card its square photo plus this ([PremiumProductCard.heightFor]).
  static double infoHeight({required bool brand, required bool sku}) =>
      12 + (brand ? 20 : 0) + 41 + (sku ? 21 : 0) + 30;

  /// The card's height for [width]: a square photo and its words.
  static double heightFor(
    double width, {
    required bool brand,
    required bool sku,
  }) =>
      width + infoHeight(brand: brand, sku: sku);

  @override
  State<PremiumProductCard> createState() => _PremiumProductCardState();
}

class _PremiumProductCardState extends State<PremiumProductCard> {
  bool _isHovered = false;

  bool get _isInteractive =>
      widget.interactionsEnabled && widget.onNavigate != null;

  String get _semanticLabel {
    final parts = <String>[
      widget.name.trim().isEmpty ? 'Producto' : widget.name.trim(),
      if (widget.isNew) 'Nuevo',
      if (widget.showBrand && (widget.productBrand?.trim().isNotEmpty ?? false))
        'Marca ${widget.productBrand!.trim()}',
      if (widget.showSku && (widget.productSku?.trim().isNotEmpty ?? false))
        'SKU ${widget.productSku!.trim()}',
      if (widget.showPrice) ChileanUtils.formatCurrency(widget.price),
    ];
    return parts.join('. ');
  }

  String get _productPath => buildPublicProductPath(
        name: widget.name,
        sku: widget.productSku ?? '',
        fallbackProductId: widget.productId,
      );

  bool get _declaresLink =>
      _isInteractive && PublicLinkSemantics.publicStoreRuntime;

  void _openProduct() {
    widget.onNavigate?.call(_productPath);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasImage = widget.imageUrl != null && widget.imageUrl!.isNotEmpty;
    final hovered = _isInteractive && _isHovered;
    // The tile lit from above, as the HTML's radial gradient: white at the
    // top center, the page's ink at 4 % and 9 % toward the edges. The photo
    // is multiplied by its middle tone, so a white background melts in.
    Color ink(double alpha) => Color.alphaBlend(
        scheme.onSurface.withValues(alpha: alpha), Colors.white);
    final tile = ink(0.035);
    final light = RadialGradient(
      center: const Alignment(0, -0.4),
      radius: 1.05,
      colors: [Colors.white, ink(0.04), ink(0.09)],
      stops: const [0, 0.55, 1],
    );
    final brand = widget.productBrand?.trim() ?? '';
    final sku = widget.productSku?.trim() ?? '';
    final name = widget.name.trim().isEmpty ? 'Producto' : widget.name.trim();
    TextStyle text(double size, FontWeight weight, Color color) => TextStyle(
          fontFamily: widget.bodyFont,
          fontSize: size,
          fontWeight: weight,
          height: 1.35,
          color: color,
        );
    final placeholder = Center(
      child: Icon(
        Icons.pedal_bike_outlined,
        size: widget.row == null ? 48 : 40,
        color: Colors.grey.shade400,
      ),
    );

    // The «+»: a round button on the photo's corner, or the square at a
    // row's end.
    Widget addButton({required bool square}) => Semantics(
          button: true,
          label: 'Agregar $name al carrito',
          child: ExcludeSemantics(
            child: Material(
              key: PremiumProductCard.addKey,
              color: Colors.white,
              shape: square
                  ? Border.all(color: scheme.outlineVariant)
                  : const CircleBorder(),
              elevation: square ? 0 : 2,
              shadowColor: Colors.black26,
              child: InkWell(
                customBorder: square ? null : const CircleBorder(),
                onTap: widget.interactionsEnabled ? widget.onAdd : () {},
                child: SizedBox.square(
                  dimension: square ? 44 : 42,
                  child: Icon(Icons.add, size: 20, color: scheme.primary),
                ),
              ),
            ),
          ),
        );

    final price = Text(
      ChileanUtils.formatCurrency(widget.price),
      style: text(19, FontWeight.w500, scheme.onSurface).copyWith(
        fontFamily: widget.headingFont ??
            Theme.of(context).textTheme.headlineSmall?.fontFamily,
        height: 1.15,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final stock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: const BoxDecoration(
            color: _inStock,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text('En stock', style: text(13, FontWeight.w600, _inStock)),
      ],
    );
    final brandLine = Text(
      brand.toUpperCase(),
      style: text(11, FontWeight.w600, scheme.onSurfaceVariant)
          .copyWith(letterSpacing: 1.2, height: 1.3),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final nameLines = Text(
      name,
      style: text(15, FontWeight.w500, scheme.onSurface).copyWith(
        decoration: hovered ? TextDecoration.underline : null,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final skuLine = Text(
      'SKU: $sku',
      style: text(12, FontWeight.w500, scheme.onSurfaceVariant),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    if (widget.row case final row?) {
      final words = [
        if (widget.showBrand && brand.isNotEmpty) ...[
          brandLine,
          const SizedBox(height: 2),
        ],
        nameLines,
        if (widget.showSku && sku.isNotEmpty) ...[
          const SizedBox(height: 2),
          skuLine,
        ],
      ];
      final cost = widget.showPrice || widget.showStock
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.showPrice) price,
                if (widget.showPrice && widget.showStock)
                  const SizedBox(width: 12),
                if (widget.showStock) stock,
              ],
            )
          : null;
      final side = row.phone ? 56.0 : 72.0;
      final gap = SizedBox(width: row.phone ? 14 : 20);
      return _link(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              ExcludeSemantics(
                child: SizedBox.square(
                  dimension: side,
                  child: hasImage
                      ? Image.network(
                          widget.imageUrl!,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) =>
                              placeholder,
                        )
                      : placeholder,
                ),
              ),
              gap,
              Expanded(
                child: ExcludeSemantics(
                  child: row.phone
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ...words,
                            if (cost != null) ...[
                              const SizedBox(height: 4),
                              cost,
                            ],
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: words,
                              ),
                            ),
                            if (cost != null) ...[gap, cost],
                          ],
                        ),
                ),
              ),
              gap,
              // Its room is kept without one, so the prices line up.
              SizedBox(
                width: 44,
                child: widget.showAdd ? addButton(square: true) : null,
              ),
            ],
          ),
        ),
      );
    }

    final photo = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: light),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              child: FractionallySizedBox(
                widthFactor: 0.8,
                heightFactor: 0.8,
                child: hasImage
                    // Multiplied by the tile, as the HTML's `mix-blend-mode`:
                    // a white background takes the tile's color.
                    ? ColorFiltered(
                        colorFilter: ColorFilter.mode(tile, BlendMode.multiply),
                        child: AnimatedScale(
                          scale: hovered ? 1.05 : 1,
                          duration: const Duration(milliseconds: 500),
                          curve: Curves.easeOutCubic,
                          child: Image.network(
                            widget.imageUrl!,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) =>
                                placeholder,
                          ),
                        ),
                      )
                    : placeholder,
              ),
            ),
            if (widget.isNew)
              Positioned(
                left: 12,
                top: 12,
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.accentColor ?? scheme.tertiary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      // The ink the theme picks for its accent (dark on the
                      // shop's orange): white there fails contrast.
                      child: Text(
                        'NUEVO',
                        style: text(
                          10.5,
                          FontWeight.w700,
                          websiteSectionColor(
                            WebsiteRgba.readableOn(
                              websiteSectionRgba(
                                widget.accentColor ?? scheme.tertiary,
                              ),
                            ),
                          ),
                        ).copyWith(height: 1, letterSpacing: 0.95),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.showAdd)
              Positioned(
                right: 12,
                bottom: 12,
                child: addButton(square: false),
              ),
          ],
        ),
      ),
    );

    final info = Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Its line is kept without a brand, so a row of cards lines up.
          if (widget.showBrand) ...[brandLine, const SizedBox(height: 4)],
          SizedBox(height: 41, child: nameLines),
          if (widget.showSku && sku.isNotEmpty) ...[
            const SizedBox(height: 4),
            skuLine,
          ],
          if (widget.showPrice || widget.showStock) ...[
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (widget.showPrice)
                  Expanded(child: price)
                else
                  const Spacer(),
                if (widget.showStock) stock,
              ],
            ),
          ],
        ],
      ),
    );

    return _link(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: photo),
          ExcludeSemantics(child: info),
        ],
      ),
    );
  }

  /// The whole card leads to the product.
  Widget _link(Widget child) {
    return Semantics(
      button: _isInteractive,
      // En la tienda pública, con la semántica activa (rastreadores), sale
      // como `<a href>`; en Edit/Preview del ERP sigue siendo un botón.
      link: _declaresLink,
      linkUrl: _declaresLink ? publicLinkUri(_productPath) : null,
      enabled: _isInteractive ? true : null,
      label: _semanticLabel,
      child: MouseRegion(
        onEnter:
            _isInteractive ? (_) => setState(() => _isHovered = true) : null,
        onExit:
            _isInteractive ? (_) => setState(() => _isHovered = false) : null,
        cursor: _isInteractive ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _isInteractive ? _openProduct : null,
          child: child,
        ),
      ),
    );
  }
}

/// How a [PremiumProductCard] lies down as a row.
class PremiumProductRow {
  const PremiumProductRow({required this.phone});

  /// On a phone the photo is smaller and the price goes under the name.
  final bool phone;
}

/// «En stock», the green the HTML card writes (#1F7A46).
const _inStock = Color(0xFF1F7A46);
