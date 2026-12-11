import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/website_editor_catalog.dart';
import 'website_catalog_search.dart';
import 'website_editor_dialog.dart';
import 'website_editor_host_theme.dart';
import 'website_editor_look.dart';

/// Opens the editor's list of products, the same for every control that
/// chooses them, and answers the ids in the order they were chosen (null
/// when it is closed without choosing).
Future<List<String>?> showWebsiteProductPicker({
  required BuildContext context,
  required WebsiteEditorProductSearch search,
  List<String> selectedIds = const <String>[],
  List<Map<String, dynamic>> selected = const <Map<String, dynamic>>[],
  bool single = false,
}) =>
    showWebsiteEditorDialog<List<String>>(
      context,
      builder: (_) => WebsiteProductPickerDialog(
        search: search,
        selectedIds: selectedIds,
        selected: selected,
        single: single,
      ),
    );

class WebsiteProductPickerDialog extends StatefulWidget {
  const WebsiteProductPickerDialog({
    super.key,
    required this.search,
    this.selectedIds = const <String>[],
    this.selected = const <Map<String, dynamic>>[],
    this.single = false,
  });

  final WebsiteEditorProductSearch search;
  final List<String> selectedIds;

  /// The chosen ones the control already knows: they come first while
  /// nothing is looked for.
  final List<Map<String, dynamic>> selected;

  /// Only one is chosen: the one that is touched, and the list closes.
  final bool single;

  @override
  State<WebsiteProductPickerDialog> createState() =>
      _WebsiteProductPickerDialogState();
}

class _WebsiteProductPickerDialogState
    extends State<WebsiteProductPickerDialog> {
  late final Set<String> _selected = Set<String>.of(widget.selectedIds);

  void _touch(Map<String, dynamic> product) {
    final id = product['id'].toString();
    if (widget.single) return Navigator.pop(context, <String>[id]);
    setState(() => _selected.remove(id) || _selected.add(id));
  }

  @override
  Widget build(BuildContext context) => WebsiteEditorDialog(
        title: widget.single ? 'Elegir producto' : 'Elegir productos',
        height: 620,
        actions: [
          if (!widget.single) ...[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                _selected.toList(growable: false),
              ),
              child: const Text('Aplicar'),
            ),
          ],
        ],
        child: WebsiteProductSearchList(
          search: widget.search,
          selectedIds: _selected,
          selected: widget.selected,
          single: widget.single,
          onTouch: _touch,
        ),
      );
}

/// The shop's products as they are searched: what is written, how many
/// answer it, and them.
class WebsiteProductSearchList extends StatefulWidget {
  const WebsiteProductSearchList({
    super.key,
    required this.search,
    required this.onTouch,
    this.selectedIds = const <String>{},
    this.selected = const <Map<String, dynamic>>[],
    this.single = false,
  });

  final WebsiteEditorProductSearch search;
  final ValueChanged<Map<String, dynamic>> onTouch;
  final Set<String> selectedIds;

  /// The chosen ones already known: they come first while nothing is looked
  /// for.
  final List<Map<String, dynamic>> selected;
  final bool single;

  @override
  State<WebsiteProductSearchList> createState() =>
      _WebsiteProductSearchListState();
}

class _WebsiteProductSearchListState extends State<WebsiteProductSearchList> {
  final ScrollController _scroll = ScrollController();
  bool _inStock = false;

  late final WebsiteCatalogSearch<Map<String, dynamic>> _search =
      WebsiteCatalogSearch<Map<String, dynamic>>((query, offset) async {
    final page = await widget.search(
      query: query,
      inStock: _inStock,
      offset: offset,
    );
    if (offset == 0 && _scroll.hasClients) _scroll.jumpTo(0);
    return (found: page.products, total: page.total);
  });

  @override
  void initState() {
    super.initState();
    _search
      ..addListener(() {
        if (mounted) setState(() {});
      })
      ..read();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _rows {
    final found = _search.found;
    if (_inStock || _search.query.isNotEmpty || widget.selected.isEmpty) {
      return found;
    }
    final first = <String>{
      for (final product in widget.selected) product['id'].toString(),
    };
    return <Map<String, dynamic>>[
      ...widget.selected,
      for (final product in found)
        if (!first.contains(product['id'].toString())) product,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: TextField(
            key: const Key('products-search'),
            autofocus: !VbDensity.resolve(context).isTouch,
            style: WebsiteEditorLook.value(context),
            decoration: WebsiteEditorLook.search(
              context,
              hint: 'Nombre, SKU, marca o categoría',
            ),
            onChanged: _search.write,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 10, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (_search.error == null)
                      _search.reading && _search.found.isEmpty
                          ? 'Buscando…'
                          : '${_figures.format(_search.total)} '
                              '${_search.total == 1 ? 'producto' : 'productos'}',
                    if (!widget.single && widget.selectedIds.isNotEmpty)
                      widget.selectedIds.length == 1
                          ? '1 elegido'
                          : '${widget.selectedIds.length} elegidos',
                  ].join(' · '),
                  style: WebsiteEditorLook.label(context),
                ),
              ),
              WebsiteEditorChip(
                key: const Key('products-stock-filter'),
                label: 'Con stock',
                semanticLabel: 'Solo productos con stock',
                selected: _inStock,
                onTap: () {
                  _inStock = !_inStock;
                  _search.read();
                },
              ),
            ],
          ),
        ),
        // The line under the search is also its sign of looking.
        SizedBox(
          height: 2,
          child: _search.reading
              ? const LinearProgressIndicator(
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                )
              : Align(
                  alignment: Alignment.topCenter,
                  child: Divider(height: 1, color: colors.outlineVariant),
                ),
        ),
        Expanded(child: _results(context)),
      ],
    );
  }

  static final NumberFormat _figures = NumberFormat('#,###', 'es_CL');

  Widget _results(BuildContext context) {
    final rows = _rows;
    if (_search.error != null && rows.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No se pudo buscar',
              style: WebsiteEditorLook.label(context),
            ),
            TextButton(
              onPressed: _search.read,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }
    if (rows.isEmpty) {
      return Center(
        child: Text(
          _search.reading ? '' : 'Sin resultados',
          style: WebsiteEditorLook.label(context),
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _search.follow,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        itemCount: rows.length,
        itemBuilder: (context, index) => _result(context, rows[index]),
      ),
    );
  }

  Widget _result(BuildContext context, Map<String, dynamic> product) {
    final colors = Theme.of(context).colorScheme;
    final id = product['id'].toString();
    final chosen = widget.selectedIds.contains(id);
    final name = product['name']?.toString() ?? '';
    final photo = product['image_url']?.toString() ?? '';
    final state = product['is_active'] == false
        ? 'Inactivo'
        : !WebsiteEditorCatalog.hasStock(product)
            ? 'Sin stock'
            : product['is_published'] != true
                ? 'No publicado'
                : null;
    return Semantics(
      button: true,
      selected: chosen,
      label: 'Seleccionar ${name.isEmpty ? 'producto' : name}',
      child: WebsiteEditorRow(
        key: ValueKey<String>('products-result-$id'),
        title: name,
        detail: [
          if (state != null) state,
          if ((product['sku']?.toString() ?? '').isNotEmpty)
            product['sku'].toString(),
          '\$${_figures.format(product['price'] ?? 0)}',
        ].join(' · '),
        selected: chosen,
        faded: state != null,
        leading: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox.square(
              dimension: 40,
              child: photo.isEmpty
                  ? ColoredBox(
                      color: WebsiteEditorLook.field(context),
                      child: Icon(
                        Icons.image_outlined,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  : Image.network(
                      photo,
                      cacheWidth: 120,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          ColoredBox(color: WebsiteEditorLook.field(context)),
                    ),
            ),
          ),
        ),
        mark: Icon(
          chosen
              ? (widget.single
                  ? Icons.radio_button_checked_rounded
                  : Icons.check_box_rounded)
              : (widget.single
                  ? Icons.radio_button_unchecked_rounded
                  : Icons.check_box_outline_blank_rounded),
          size: 19,
          color: chosen
              ? websiteEditorAccent(context)
              : colors.onSurfaceVariant.withValues(alpha: .6),
        ),
        onTap: () => widget.onTouch(product),
      ),
    );
  }
}
