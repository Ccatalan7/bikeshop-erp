import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vinabike_public_core/modules/website/models/website_table_content.dart';

// The store's own neutrals (`--ink`, `--muted`, `--line`… in the HTML), so
// the canvas and the published page read the same.
const _ink = Color(0xFF1E293B);
const _onVariant = Color(0xFF475569);
const _muted = Color(0xFF5B6B7F);
const _line = Color(0xFFE2E8F0);

/// Shared visitor content for the «Tabla» block (2026-12-31): rows split by
/// lines, with a photo over each column when things are compared. When the
/// first column names each row, a phone gives that name a line of its own.
/// The HTML storefront draws the same (`TableBlockView`), from the same
/// [WebsiteTableContent].
class WebsiteTableBlockContent extends StatelessWidget {
  const WebsiteTableBlockContent({
    super.key,
    required this.data,
    this.headingFont,
    this.bodyFont,
    this.headingSize = 48,
    this.showEmptyHint = false,
    this.padding = const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
  });

  static const tableKey = ValueKey<String>('website-table');

  final Map<String, dynamic> data;
  final String? headingFont;
  final String? bodyFont;

  /// The theme's title size, as the store's other sections.
  final double headingSize;

  /// In the editor, a table without rows says what it needs; a visitor sees
  /// nothing.
  final bool showEmptyHint;

  final EdgeInsets padding;

  TextStyle _body(double size, {FontWeight? weight, Color color = _ink}) =>
      TextStyle(
        fontFamily: bodyFont,
        fontSize: size,
        height: 1.45,
        fontWeight: weight,
        color: color,
      );

  TextStyle _head(double size) => TextStyle(
        fontFamily: headingFont,
        fontSize: size,
        height: 1.25,
        fontWeight: FontWeight.w500,
        color: _ink,
      );

  @override
  Widget build(BuildContext context) {
    final content = WebsiteTableContent.fromData(data);
    if (content.isEmpty) {
      if (!showEmptyHint) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
        child: Text(
          'Escribe en el panel las columnas y las filas.',
          textAlign: TextAlign.center,
          style: _body(16, color: _muted),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final phone = constraints.maxWidth < 600;
        return Padding(
          padding: padding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1136),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (content.title.isNotEmpty)
                      Semantics(
                        header: true,
                        child: Text(
                          content.title,
                          style: _head(
                            phone ? math.min(headingSize, 30) : headingSize,
                          ).copyWith(fontWeight: FontWeight.w400, height: 1.15),
                        ),
                      ),
                    if (content.text.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        content.text,
                        style:
                            _body(17, color: _onVariant).copyWith(height: 1.6),
                      ),
                    ],
                    if (content.title.isNotEmpty || content.text.isNotEmpty)
                      const SizedBox(height: 28),
                    KeyedSubtree(
                      key: tableKey,
                      child: content.rowNames && phone
                          ? _phoneComparison(content)
                          : _table(content, phone: phone),
                    ),
                    if (content.caption.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(content.caption, style: _body(14, color: _muted)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _photo(WebsiteTableColumn column, double height) => SizedBox(
        height: height,
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Image.network(
            column.image,
            height: height,
            fit: BoxFit.contain,
            alignment: Alignment.bottomLeft,
            semanticLabel: column.imageAlt.isEmpty ? null : column.imageAlt,
            excludeFromSemantics: column.imageAlt.isEmpty,
            errorBuilder: (_, __, ___) => SizedBox(height: height),
          ),
        ),
      );

  Widget _table(WebsiteTableContent content, {required bool phone}) {
    final names = content.rowNames;
    final gap = phone ? 14.0 : 24.0;
    Widget cell(Widget child, {required int index, bool head = false}) =>
        Padding(
          padding: EdgeInsets.fromLTRB(
            0,
            head ? 0 : 12,
            index == content.columns.length - 1 ? 0 : gap,
            12,
          ),
          child: child,
        );
    return Table(
      columnWidths: {
        for (final (i, _) in content.columns.indexed)
          i: names
              ? FlexColumnWidth(i == 0 ? 26 : 74 / (content.columns.length - 1))
              // As a browser's table: each column as wide as what it says,
              // and on a phone none under its longest word.
              : const IntrinsicColumnWidth(flex: 1),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        TableRow(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: _ink)),
          ),
          children: [
            for (final (i, column) in content.columns.indexed)
              TableCell(
                verticalAlignment: TableCellVerticalAlignment.bottom,
                child: cell(
                  index: i,
                  head: true,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (column.image.isNotEmpty) ...[
                        _photo(column, 200),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        column.label,
                        style: names && i > 0
                            ? _head(21)
                            : _body(
                                14,
                                weight: FontWeight.w600,
                                color: _onVariant,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        for (final row in content.rows)
          TableRow(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _line)),
            ),
            children: [
              for (final (i, value) in row.indexed)
                cell(
                  index: i,
                  Text(
                    // A measure is read in one piece: its spaces do not
                    // break, so its column is never narrower than it.
                    names || i > 0 ? value : value.replaceAll(' ', '\u00A0'),
                    semanticsLabel: value,
                    style: switch (i) {
                      0 when names => _body(
                          14,
                          weight: FontWeight.w600,
                          color: _onVariant,
                        ),
                      0 => _head(phone ? 17 : 19),
                      1 when !names => _body(
                          phone ? 15 : 16,
                          weight: FontWeight.w600,
                        ),
                      _ => _body(
                          phone ? 15 : 16,
                          color: names ? _ink : _onVariant,
                        ),
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }

  /// What is compared, side by side, with each row's name over it.
  Widget _phoneComparison(WebsiteTableContent content) {
    Widget sides(Widget Function(int index) build) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 1; i < content.columns.length; i++) ...[
              if (i > 1) const SizedBox(width: 20),
              Expanded(child: build(i)),
            ],
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.only(bottom: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: _ink)),
          ),
          child: sides(
            (i) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (content.hasPhotos) ...[
                  if (content.columns[i].image.isNotEmpty)
                    _photo(content.columns[i], 136)
                  else
                    const SizedBox(height: 136),
                  const SizedBox(height: 12),
                ],
                Text(content.columns[i].label, style: _head(18)),
              ],
            ),
          ),
        ),
        for (final row in content.rows)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  row.first,
                  style: _body(14, weight: FontWeight.w600, color: _onVariant),
                ),
                const SizedBox(height: 4),
                sides((i) => Text(row[i], style: _body(15))),
              ],
            ),
          ),
      ],
    );
  }
}
