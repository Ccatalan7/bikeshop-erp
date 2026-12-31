import 'package:flutter/material.dart';
import 'package:vinabike_public_core/modules/website/models/website_figure_content.dart';

// The store's own neutrals (`--ink`, `--muted`, `--line`… in the HTML), so
// the canvas and the published page read the same.
const _ink = Color(0xFF1E293B);
const _onVariant = Color(0xFF475569);
const _muted = Color(0xFF5B6B7F);
const _line = Color(0xFFE2E8F0);
const _soft = Color(0xFFF4F6F9);

/// Shared visitor content for the «Imagen» block (2026-12-31): the picture
/// from edge to edge or in its column, the names that point at its parts and,
/// under it, what each one is. The HTML storefront draws the same
/// (`FigureBlockView`); where every name goes comes from
/// [WebsiteFigureContent], so both place them on the same part.
class WebsiteFigureBlockContent extends StatelessWidget {
  const WebsiteFigureBlockContent({
    super.key,
    required this.data,
    required this.accentColor,
    this.headingFont,
    this.bodyFont,
    this.showEmptyHint = false,
  });

  static const pictureKey = ValueKey<String>('website-figure-picture');
  static const legendKey = ValueKey<String>('website-figure-legend');

  static ValueKey<String> nameKey(int index) =>
      ValueKey<String>('website-figure-name-$index');

  final Map<String, dynamic> data;
  final Color accentColor;
  final String? headingFont;
  final String? bodyFont;

  /// In the editor, a block without a picture says what it needs; a visitor
  /// sees nothing.
  final bool showEmptyHint;

  TextStyle _body(double size, {FontWeight? weight, Color color = _ink}) =>
      TextStyle(
        fontFamily: bodyFont,
        fontSize: size,
        height: 1.5,
        fontWeight: weight,
        color: color,
      );

  @override
  Widget build(BuildContext context) {
    final content = WebsiteFigureContent.fromData(data);
    if (content.isEmpty) {
      if (!showEmptyHint) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
        child: Text(
          'Elige la imagen en el panel.',
          textAlign: TextAlign.center,
          style: _body(16, color: _muted),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final phone = constraints.maxWidth < 600;
        const column = 1136.0;
        final pad = phone ? 16.0 : 24.0;
        Widget inColumn(Widget child, {bool padded = true}) => Center(
              child: ConstrainedBox(
                constraints:
                    BoxConstraints(maxWidth: column + (padded ? 2 * pad : 0)),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: padded ? pad : 0),
                  child: SizedBox(width: double.infinity, child: child),
                ),
              ),
            );
        final picture = _picture(content, phone: phone);
        final explained = content.explained;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (content.edgeToEdge)
              DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _line)),
                ),
                child: picture,
              )
            else
              inColumn(picture, padded: false),
            if (explained.isNotEmpty)
              KeyedSubtree(
                key: legendKey,
                child: phone
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final mark in explained) _legendRow(mark, pad),
                        ],
                      )
                    : inColumn(_legendCells(explained)),
              ),
            if (content.caption.isNotEmpty)
              inColumn(
                Padding(
                  padding: EdgeInsets.only(
                    top: phone && explained.isNotEmpty ? 14 : 16,
                  ),
                  child: Text(
                    content.caption,
                    style: _body(14, color: _muted),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The picture and the names over it. A phone draws it closer, its sides
  /// left out around the focal point, with the names still on their parts.
  Widget _picture(WebsiteFigureContent content, {required bool phone}) {
    final zoom = phone ? content.phoneZoom : 1.0;
    final start = phone ? content.phoneWindow.start : 0.0;
    return AspectRatio(
      key: pictureKey,
      aspectRatio: content.aspect / zoom,
      child: ClipRect(
        child: ColoredBox(
          color: _soft,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth,
                  height = constraints.maxHeight;
              const inset = WebsiteFigureContent.namesInset / 100;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: -start * zoom * width,
                    width: zoom * width,
                    top: 0,
                    bottom: 0,
                    child: Image.network(
                      content.image,
                      fit: BoxFit.cover,
                      alignment: Alignment(
                        content.focalX * 2 - 1,
                        content.focalY * 2 - 1,
                      ),
                      semanticLabel:
                          content.imageAlt.isEmpty ? null : content.imageAlt,
                      excludeFromSemantics: content.imageAlt.isEmpty,
                      errorBuilder: (_, __, ___) => const SizedBox.expand(),
                    ),
                  ),
                  for (final place in content.places(phone: phone)) ...[
                    Positioned(
                      left: place.x * width - 1,
                      width: 2,
                      top: content.namesBelow
                          ? place.mark.y / 100 * height
                          : inset * height,
                      height: (content.namesBelow
                              ? (1 - inset - place.mark.y / 100) * height
                              : (place.mark.y / 100 - inset) * height)
                          .clamp(0, height),
                      child: ColoredBox(
                        color: Color.lerp(accentColor, Colors.black, .12)!,
                      ),
                    ),
                    Positioned(
                      key: nameKey(place.mark.index),
                      left: (place.x - place.room / 2) * width,
                      width: place.room * width,
                      top: content.namesBelow ? (1 - inset) * height : null,
                      bottom: content.namesBelow ? null : (1 - inset) * height,
                      child: ExcludeSemantics(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            phone ? 1 : 4,
                            content.namesBelow ? 6 : 0,
                            phone ? 1 : 4,
                            content.namesBelow ? 0 : 6,
                          ),
                          child: Text(
                            place.mark.label,
                            textAlign: TextAlign.center,
                            style: _body(
                              phone ? 13 : 17,
                              weight: FontWeight.w600,
                            ).copyWith(height: 1.22),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _name(WebsiteFigureMark mark, double size) => Text(
        mark.label,
        style: TextStyle(
          fontFamily: headingFont,
          fontSize: size,
          height: 1.2,
          fontWeight: FontWeight.w500,
          color: _ink,
        ),
      );

  /// A phone: a row each, from edge to edge, the name beside what it is.
  Widget _legendRow(WebsiteFigureMark mark, double pad) => Container(
        padding: EdgeInsets.symmetric(horizontal: pad, vertical: 14),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 104, child: _name(mark, 17)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(mark.text, style: _body(16, color: _onVariant)),
            ),
          ],
        ),
      );

  /// Cells that touch, split by lines, four a row at most.
  Widget _legendCells(List<WebsiteFigureMark> marks) {
    final perRow = marks.length <= 4 ? marks.length : (marks.length / 2).ceil();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var from = 0; from < marks.length; from += perRow)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < perRow; i++)
                  Expanded(
                    child: from + i >= marks.length
                        ? const SizedBox.shrink()
                        : Container(
                            padding: EdgeInsets.fromLTRB(
                              i == 0 ? 0 : 20,
                              24,
                              i == perRow - 1 ? 0 : 20,
                              20,
                            ),
                            decoration: BoxDecoration(
                              border: i == 0
                                  ? null
                                  : const Border(
                                      left: BorderSide(color: _line),
                                    ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _name(marks[from + i], 20),
                                const SizedBox(height: 8),
                                Text(
                                  marks[from + i].text,
                                  style: _body(16, color: _onVariant),
                                ),
                              ],
                            ),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
