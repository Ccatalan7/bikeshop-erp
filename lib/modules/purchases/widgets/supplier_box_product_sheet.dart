import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../accounting/models/cash_count_copy.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../inventory/widgets/stock_count_parts.dart' show StockCountPhoto;
import '../models/supplier_box.dart';
import '../models/supplier_box_copy.dart';
import 'supplier_pack_sheet.dart'
    show SupplierListingFacts, SupplierListingPhoto;

/// Lo que se resolvió de una línea.
sealed class SupplierBoxChoice {
  const SupplierBoxChoice();
}

/// Es éste.
class SupplierBoxPick extends SupplierBoxChoice {
  const SupplierBoxPick(this.product);

  final SupplierBoxProduct product;
}

/// No está en el catálogo: se crea.
class SupplierBoxCreate extends SupplierBoxChoice {
  const SupplierBoxCreate();
}

/// Se gasta en el taller y no lleva ficha.
class SupplierBoxWithoutCard extends SupplierBoxChoice {
  const SupplierBoxWithoutCard();
}

typedef SupplierBoxSearch = Future<List<SupplierBoxProduct>> Function(
    String text);

/// Qué producto es una línea del pedido. En el teléfono sube desde abajo; en el
/// escritorio va al centro.
Future<SupplierBoxChoice?> showSupplierBoxProductSheet(
  BuildContext context, {
  required SupplierBox box,
  required SupplierBoxLine line,
  required SupplierBoxSearch onSearch,
  SupplierBoxProduct? current,
}) {
  final size = MediaQuery.sizeOf(context);
  final wide = size.width >= 700;
  Widget sheet(BuildContext context) => SupplierBoxProductSheet(
        box: box,
        line: line,
        current: current,
        onSearch: onSearch,
        touch: !wide,
        onChoice: Navigator.of(context).pop,
        onClose: () => Navigator.of(context).pop(),
      );
  if (!wide) {
    return showModalBottomSheet<SupplierBoxChoice>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: FractionallySizedBox(heightFactor: 0.94, child: sheet(context)),
      ),
    );
  }
  return showDialog<SupplierBoxChoice>(
    context: context,
    useRootNavigator: true,
    barrierLabel: 'Cerrar',
    builder: (context) => Dialog(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 620),
        child: sheet(context),
      ),
    ),
  );
}

class SupplierBoxProductSheet extends StatefulWidget {
  const SupplierBoxProductSheet({
    super.key,
    required this.box,
    required this.line,
    required this.onSearch,
    required this.touch,
    required this.onChoice,
    required this.onClose,
    this.current,
  });

  final SupplierBox box;
  final SupplierBoxLine line;

  /// El que tiene puesto, si ya tiene.
  final SupplierBoxProduct? current;
  final SupplierBoxSearch onSearch;
  final bool touch;
  final ValueChanged<SupplierBoxChoice> onChoice;
  final VoidCallback onClose;

  @override
  State<SupplierBoxProductSheet> createState() =>
      _SupplierBoxProductSheetState();
}

class _SupplierBoxProductSheetState extends State<SupplierBoxProductSheet> {
  static const Duration _pause = Duration(milliseconds: 280);

  final TextEditingController _text = TextEditingController();
  Timer? _waiting;
  int _asking = 0;

  /// Nulo mientras nadie busca.
  List<SupplierBoxProduct>? _found;
  bool _searching = false;
  bool _failed = false;

  bool get _hasQuery => _text.text.trim().length >= 2;

  @override
  void dispose() {
    _waiting?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _waiting?.cancel();
    if (!_hasQuery) {
      _asking++;
      setState(() {
        _found = null;
        _searching = false;
        _failed = false;
      });
      return;
    }
    setState(() => _searching = true);
    _waiting = Timer(_pause, () => unawaited(_search()));
  }

  Future<void> _search() async {
    final asking = ++_asking;
    final text = _text.text.trim();
    setState(() {
      _searching = true;
      _failed = false;
    });
    try {
      final found = await widget.onSearch(text);
      if (!mounted || asking != _asking) return;
      setState(() {
        _found = found;
        _searching = false;
      });
    } catch (error) {
      debugPrint('[SupplierBox] search failed: $error');
      if (!mounted || asking != _asking) return;
      setState(() {
        _failed = true;
        _searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = widget.line;
    final current = widget.current;
    final unitCost = widget.box.unitCostOf(line);
    final candidates = [
      for (final product in line.candidates)
        if (product.id != current?.id) product,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (line.pack != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SupplierListingPhoto(url: line.photoUrl, size: 84),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: line.pack != null
                      ? SupplierListingFacts(
                          box: widget.box,
                          line: line,
                          touch: widget.touch,
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                line.description,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17.5,
                                  height: 1.24,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                supplierBoxUnits(line.quantity),
                                if (unitCost > 0)
                                  '${cashMoney(unitCost)} '
                                      '${widget.box.noTax ? '' : 'neto '}cada una',
                                if (line.code case final code?) 'código $code',
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.35,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              SizedBox.square(
                dimension: 48,
                child: IconButton(
                  key: const ValueKey('box-product-close'),
                  tooltip: 'Cerrar',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close, size: 21),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: VbSearchField(
            fieldKey: const ValueKey('box-product-search'),
            controller: _text,
            hint: 'Buscar en el catálogo',
            height: widget.touch ? VbSearchField.touchHeight : 42,
            onChanged: _changed,
            onClear: () {
              _text.clear();
              _changed('');
            },
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              if (_hasQuery)
                ..._results(context)
              else ...[
                if (current != null) ...[
                  const AISurfaceTitle(title: 'Ahora'),
                  AISurface(child: _row(current, chosen: true)),
                ],
                if (candidates.isNotEmpty) ...[
                  AISurfaceTitle(
                    title: current == null ? 'Puede ser' : 'Se parecen',
                  ),
                  _list(candidates),
                ],
              ],
              const SizedBox(height: 16),
              AISurface.rows(children: [
                _Other(
                  key: const ValueKey('box-product-new'),
                  icon: Icons.add,
                  label: 'Es nuevo: crear el producto',
                  onTap: () => widget.onChoice(const SupplierBoxCreate()),
                ),
                const AISurfaceRule.inner(indent: 32),
                _Other(
                  key: const ValueKey('box-product-loose'),
                  icon: Icons.build_outlined,
                  label: 'Insumo del taller, sin ficha',
                  onTap: () => widget.onChoice(const SupplierBoxWithoutCard()),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _results(BuildContext context) {
    final found = _found;
    if (_failed) {
      return [
        const _Quiet('No cargó'),
        Center(
          child: VbButton(
            label: 'Reintentar',
            variant: VbButtonVariant.secondary,
            onPressed: () => unawaited(_search()),
          ),
        ),
      ];
    }
    if (found == null) return const [_Quiet('Buscando…')];
    if (found.isEmpty && !_searching) {
      return const [_Quiet('No está en el catálogo')];
    }
    return [
      const AISurfaceTitle(title: 'En el catálogo'),
      _list(found),
    ];
  }

  Widget _list(List<SupplierBoxProduct> products) => AISurface.rows(children: [
        for (final (index, product) in products.indexed) ...[
          if (index > 0) const AISurfaceRule(),
          _row(product),
        ],
      ]);

  Widget _row(SupplierBoxProduct product, {bool chosen = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: ValueKey('box-product-${product.id}'),
      padding: const EdgeInsets.fromLTRB(11, 9, 12, 9),
      child: Row(
        children: [
          StockCountPhoto(url: product.imageUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.27,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  supplierBoxProductFacts(product),
                  style: TextStyle(
                    fontSize: 12.8,
                    height: 1.3,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (chosen)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                Icons.check,
                size: 20,
                color: VinabikeThemeRoles.of(context).success.accent,
              ),
            )
          else
            AIRowButton(
              label: 'Es éste',
              busy: false,
              touch: widget.touch,
              width: 84,
              semanticLabel: 'Es ${product.name}',
              onPressed: () => widget.onChoice(SupplierBoxPick(product)),
            ),
        ],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 26),
        child: Center(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
}

class _Other extends StatelessWidget {
  const _Other({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AISurface.inset,
              vertical: 12,
            ),
            child: Row(
              children: [
                Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
