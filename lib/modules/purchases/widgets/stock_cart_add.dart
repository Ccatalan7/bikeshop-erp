import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/utils/row_search.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../inventory/models/inventory_models.dart';
import '../../inventory/services/inventory_service.dart';
import '../models/stock_cart.dart';
import '../models/stock_need.dart';
import '../services/stock_needs_controller.dart';
import 'stock_controls.dart';

/// También se puede comenzar con un proveedor sin sugerencias.
Future<void> chooseStockSupplier(BuildContext context,
    List<StockSupplier> suppliers, ValueChanged<String> open) async {
  var query = RowSearch('');
  final id = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, refresh) {
            final results =
                suppliers.where((s) => query.matches([s.name])).toList();
            return AlertDialog(
                title: const Text('Abrir carro'),
                content: SizedBox(
                    width: 400,
                    height: 380,
                    child: Column(children: [
                      TextField(
                          autofocus: true,
                          onChanged: (s) => refresh(() => query = RowSearch(s)),
                          decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: 'Proveedor')),
                      Expanded(
                          child: results.isEmpty
                              ? const Center(child: Text('Sin proveedores'))
                              : ListView.builder(
                                  itemCount: results.length,
                                  itemBuilder: (_, i) => ListTile(
                                        title: Text(results[i].name),
                                        trailing:
                                            const Icon(Icons.chevron_right),
                                        onTap: () => Navigator.pop(
                                            context, results[i].id),
                                      ))),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cerrar'))
                ]);
          }));
  if (id != null && context.mounted) open(id);
}

Future<void> addToStockCart(BuildContext context,
        StockNeedsController controller, String supplierId) =>
    showDialog<void>(
        context: context,
        builder: (_) => _CartAdd(
            controller: controller,
            supplierId: supplierId,
            inventory: context.read<InventoryService?>()));

class _CartAdd extends StatefulWidget {
  const _CartAdd(
      {required this.controller, required this.supplierId, this.inventory});
  final StockNeedsController controller;
  final String supplierId;
  final InventoryService? inventory;
  @override
  State<_CartAdd> createState() => _CartAddState();
}

class _CartAddState extends State<_CartAdd> {
  Timer? _debounce;
  String _query = '';
  bool _searching = false, _saving = false;
  List<Product> _products = const [];
  StockCartLine? _change, _previous;
  String _name = '';
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String raw) {
    _debounce?.cancel();
    final query = raw.trim();
    setState(() {
      _query = query;
      _products = const [];
      _error = null;
      _searching = query.isNotEmpty && widget.inventory != null;
    });
    if (!_searching) return;
    _debounce = Timer(const Duration(milliseconds: 240), () async {
      try {
        final rows =
            await widget.inventory!.searchProductPreviews(query, limit: 30);
        if (!mounted || _query != query) return;
        setState(() {
          _products = rows
              .where((p) => !p.isService && p.isActive && p.id != null)
              .toList();
          _searching = false;
        });
      } catch (_) {
        if (!mounted || _query != query) return;
        setState(() {
          _error = 'No cargó el catálogo';
          _searching = false;
        });
      }
    });
  }

  void _select({StockNeed? need, Product? product}) {
    final c = widget.controller, id = widget.supplierId;
    final before =
        need != null ? c.needLine(need) : c.productLine(id, product!.id!);
    final preferred = need == null ? null : c.buyOf(need);
    final buy = product == null
        ? (preferred?.supplierId == id ? preferred : null)
        : StockNeedBuy(
            productId: product.id!,
            name: product.name,
            sku: product.sku,
            stock: product.inventoryQty,
            imageUrl: product.imageUrl,
            cost: product.cost,
            price: product.price,
            supplierId: id,
            supplier: c.supplier(id)?.name);
    final qty = before?.quantity ?? (need != null ? c.quantityOf(need) : 0);
    setState(() {
      _error = null;
      _name = need?.label ?? product!.name;
      _previous = before;
      _change = StockCartLine(
          kind: need != null ? 'need' : 'product',
          quantity: qty > 0 ? qty : 1,
          revision: before?.revision ?? 0,
          needKey: need?.key,
          supplierId: id,
          supplier: c.supplier(id)?.name,
          productId: buy?.productId == '' ? null : buy?.productId,
          buy: buy);
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final collision = await widget.controller.saveChoice(_change!);
      if (!mounted) return;
      if (collision == null) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _error = 'El carro cambió';
        _previous = collision;
        _change = _change!.edit(
            expected: collision.revision,
            units: collision.quantity > 0 ? collision.quantity : 1);
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'No se guardó el cambio');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final change = _change, previous = _previous;
    final query = RowSearch(_query);
    final needs =
        widget.controller.needs?.where((n) => n.matches(query)).toList() ?? [];
    final already = previous != null && previous.quantity > 0;
    final moving = already &&
        previous.supplierId != null &&
        previous.supplierId != widget.supplierId;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      title: Text(change == null ? 'Agregar al carro' : _name,
          maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
          width: 430,
          child: change == null
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  TextFormField(
                      initialValue: _query,
                      autofocus: true,
                      onChanged: _search,
                      decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Necesidad o producto')),
                  if (_searching) const LinearProgressIndicator(),
                  if (_error != null) Text(_error!),
                  Flexible(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 400),
                          child: ListView(shrinkWrap: true, children: [
                            if (needs.isEmpty &&
                                _products.isEmpty &&
                                !_searching)
                              const ListTile(title: Text('Sin coincidencias')),
                            for (final p in _products)
                              ListTile(
                                  title: Text(p.name),
                                  subtitle: Text(
                                      'Ficha · ${p.sku} · Hay ${p.inventoryQty}'),
                                  onTap: () => _select(product: p)),
                            for (final n in needs.take(40))
                              ListTile(
                                  title: Text(n.label),
                                  subtitle: Text(n.byEye
                                      ? 'Necesidad'
                                      : 'Necesidad · Hay ${n.have}'),
                                  onTap: () => _select(need: n)),
                          ]))),
                ])
              : SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                      if (already) ...[
                        Text(
                            [
                              'Ya está en el carro',
                              '${previous.quantity}',
                              previous.actor,
                              if (moving) previous.supplier ?? 'Otro proveedor'
                            ].where((s) => s.isNotEmpty).join(' · '),
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 14),
                      ],
                      if (change.buy != null && change.buy!.name != _name)
                        Text(change.buy!.name),
                      const SizedBox(height: 8),
                      Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('Llevar en total'),
                            StockStepper(
                                value: change.quantity,
                                label: _name,
                                limit: 500,
                                touch: true,
                                onChanged: _saving
                                    ? null
                                    : (n) {
                                        if (n > 0) {
                                          setState(() =>
                                              _change = change.edit(units: n));
                                        }
                                      }),
                          ]),
                      if (_error != null)
                        Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                    ]))),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        if (change != null)
          VbButton(
              label: moving
                  ? 'Mover a este carro'
                  : already
                      ? 'Cambiar total'
                      : 'Al carro',
              busy: _saving,
              onPressed: _save)
      ],
    );
  }
}
