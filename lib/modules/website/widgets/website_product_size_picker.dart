import 'package:flutter/material.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';

import '../../../public_store/utils/whatsapp_link.dart';
import '../../../shared/models/product.dart';

/// A product chosen by the size printed on the visitor's tyre, and what its
/// sheet says it fits.
typedef WebsiteSizedProduct = ({Product product, WebsiteProductSizes sizes});

/// The products block chosen by size, as the HTML store draws it
/// (`SizePickerView`, 2026-12-31): the wheel, the width and the valve in
/// strips of equal cells, and what the shop has in that size, a row each.
/// What fits what, and how it is said, comes from the shared core
/// ([WebsiteProductSizes.fit], [WebsiteSizeFinder]).
class WebsiteProductSizePicker extends StatefulWidget {
  const WebsiteProductSizePicker({
    super.key,
    required this.opening,
    required this.items,
    required this.rows,
    required this.phone,
    this.whatsapp = '',
    this.all,
    this.headingFont,
    this.bodyFont,
    this.interactive = true,
    this.onNavigate,
  });

  /// The size it opens with.
  final WebsiteTyreSize opening;
  final List<WebsiteSizedProduct> items;

  /// Draws the products of the size picked, a row each.
  final Widget Function(List<Product> products) rows;
  final bool phone;

  /// The shop's WhatsApp, to ask for a size it does not have.
  final String whatsapp;

  /// The way to the whole category, under the rows.
  final Widget? all;
  final String? headingFont;
  final String? bodyFont;

  /// Whether a size can be picked. Edit keeps the block inert, so a click
  /// selects it; Preview and Public do not.
  final bool interactive;
  final void Function(String route)? onNavigate;

  static const askKey = ValueKey<String>('products-size-ask');

  static ValueKey<String> cellKey(String strip, String value) =>
      ValueKey<String>('products-size-$strip-$value');

  @override
  State<WebsiteProductSizePicker> createState() =>
      _WebsiteProductSizePickerState();
}

class _WebsiteProductSizePickerState extends State<WebsiteProductSizePicker> {
  late String _wheel = widget.opening.wheel;
  final Map<String, WebsiteTyreSize> _picked = {};
  WebsiteValve? _valve;

  Iterable<WebsiteProductSizes> get _sheets =>
      widget.items.map((item) => item.sizes);

  WebsiteTyreSize get _size =>
      _picked[_wheel] ??
      (_wheel == widget.opening.wheel
          ? widget.opening
          : WebsiteSizeFinder.usual(
              WebsiteTyreSizes.byWheel[_wheel]!,
              _sheets,
            ));

  @override
  void didUpdateWidget(WebsiteProductSizePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another opening size in the panel: the block shows it.
    if (oldWidget.opening.key != widget.opening.key) {
      _wheel = widget.opening.wheel;
      _picked.clear();
      _valve = null;
    }
  }

  TextStyle _body(double size, FontWeight weight, Color color) => TextStyle(
        fontFamily: widget.bodyFont,
        fontSize: size,
        height: 1.4,
        fontWeight: weight,
        color: color,
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = _size;
    final sizes = WebsiteTyreSizes.byWheel[_wheel]!;
    final valves = WebsiteSizeFinder.valves(_sheets);
    final shown = [
      for (final item in widget.items)
        if (item.sizes.fit(size) &&
            (_valve == null || item.sizes.valve == _valve))
          item.product,
    ];
    final ask = shown.isEmpty
        ? whatsappChatUri(
            widget.whatsapp,
            text: WebsiteSizeFinder.question(
              widget.items.first.product.categoryName?.trim().toLowerCase() ??
                  '',
              size.label,
              _valve,
            ),
          )
        : null;
    final count = Text(
      WebsiteSizeFinder.count(shown.length),
      style: _body(15, FontWeight.w600, scheme.onSurface),
    );
    final rim = Text(
      WebsiteSizeFinder.rimNote(size.rim),
      style: _body(15, FontWeight.w400, scheme.onSurfaceVariant),
    );
    final named = Text(
      size.label,
      style: TextStyle(
        fontFamily: widget.headingFont,
        fontSize: 26,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Strip<String>(
          id: 'aro',
          name: 'Aro',
          value: _wheel,
          options: [
            for (final wheel in WebsiteTyreSizes.byWheel.keys)
              (wheel, wheel, WebsiteSizeFinder.wheelLabel(wheel)),
          ],
          perRow: widget.phone
              ? WebsiteSizeFinder.phoneWheels
              : WebsiteTyreSizes.byWheel.length,
          bodyFont: widget.bodyFont,
          onChanged: widget.interactive
              ? (wheel) => setState(() => _wheel = wheel)
              : null,
        ),
        const SizedBox(height: 20),
        _Strip<WebsiteTyreSize>(
          id: 'ancho',
          name: 'Ancho',
          value: size,
          options: [
            for (final option in sizes) (option, option.key, option.width),
          ],
          perRow:
              widget.phone ? WebsiteSizeFinder.phoneCells(sizes) : sizes.length,
          bodyFont: widget.bodyFont,
          onChanged: widget.interactive
              ? (picked) => setState(() => _picked[_wheel] = picked)
              : null,
        ),
        if (valves.isNotEmpty) ...[
          const SizedBox(height: 20),
          _Strip<WebsiteValve?>(
            id: 'valvula',
            name: 'Válvula',
            value: _valve,
            options: [
              (null, 'todas', 'Todas'),
              for (final valve in valves) (valve, valve.key, valve.label),
            ],
            perRow: valves.length + 1,
            bodyFont: widget.bodyFont,
            onChanged: widget.interactive
                ? (valve) => setState(() => _valve = valve)
                : null,
          ),
        ],
        const SizedBox(height: 32),
        Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: scheme.onSurface)),
            ),
            child: widget.phone
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Expanded(child: named),
                          const SizedBox(width: 16),
                          count,
                        ],
                      ),
                      const SizedBox(height: 2),
                      rim,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      named,
                      const SizedBox(width: 16),
                      Expanded(child: rim),
                      const SizedBox(width: 16),
                      count,
                    ],
                  ),
          ),
        ),
        if (shown.isNotEmpty) widget.rows(shown),
        if (ask != null)
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: WebsiteProductSizePicker.askKey,
                onPressed: widget.interactive
                    ? () => widget.onNavigate?.call(ask.toString())
                    : () {},
                style: TextButton.styleFrom(
                  foregroundColor: scheme.primary,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  textStyle: _body(16, FontWeight.w600, scheme.primary)
                      .copyWith(decoration: TextDecoration.underline),
                ),
                child: const Text('Preguntar por esta medida'),
              ),
            ),
          ),
        if (widget.all case final all?) ...[
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: all),
        ],
      ],
    );
  }
}

/// One question of the finder: its options in equal cells that touch.
class _Strip<T> extends StatelessWidget {
  const _Strip({
    required this.id,
    required this.name,
    required this.value,
    required this.options,
    required this.perRow,
    this.bodyFont,
    this.onChanged,
  });

  final String id;
  final String name;
  final T value;

  /// Each option: what it stands for, its name for the tests and a screen
  /// reader's order, and how its cell reads.
  final List<(T, String, String)> options;
  final int perRow;
  final String? bodyFont;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = BorderSide(color: scheme.outlineVariant);
    Widget cell((T, String, String) option) {
      final (stands, key, label) = option;
      final selected = stands == value;
      return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        enabled: onChanged != null,
        label: '$name $label',
        excludeSemantics: true,
        child: Material(
          color: selected ? scheme.primary : Colors.transparent,
          shape: Border(right: line, bottom: line),
          child: InkWell(
            key: WebsiteProductSizePicker.cellKey(id, key),
            onTap: onChanged == null ? null : () => onChanged!(stands),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.center,
              padding: const EdgeInsets.all(4),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: bodyFont,
                  fontSize: 16,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: selected ? Colors.white : scheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Text(
            name,
            style: TextStyle(
              fontFamily: bodyFont,
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(border: Border(top: line, left: line)),
          child: Column(
            children: [
              for (var from = 0; from < options.length; from += perRow)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < perRow; i++)
                        Expanded(
                          child: from + i < options.length
                              ? cell(options[from + i])
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
