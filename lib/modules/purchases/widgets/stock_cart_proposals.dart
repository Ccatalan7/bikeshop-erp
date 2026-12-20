import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../inventory/models/product_spec_proposal.dart';
import '../../inventory/widgets/product_editor_dialog.dart';
import '../models/purchase_invoice.dart';

typedef CartFactsLoader = Future<List<dynamic>> Function(
    String supplier, List<Map<String, dynamic>> items);

/// Sólo existe una propuesta si el producto se vinculó a una línea de origen.
/// Nunca repartir la ficha de una publicación entre los componentes de un kit.
class StockCartProposals extends StatefulWidget {
  StockCartProposals(
      {super.key,
      required this.supplierId,
      required Iterable<PurchaseInvoiceItem> items,
      this.load})
      : sources = _sources(items);

  StockCartProposals.box(
      {super.key,
      required this.supplierId,
      required String? reference,
      required Iterable<({String line, String? code, String? product})> entries,
      this.load})
      : sources = [
          if (RegExp(r'^\d{5,60}$').hasMatch(reference ?? ''))
            for (final row in entries)
              if ((row.product ?? '').isNotEmpty &&
                  RegExp(r'^\d{5,24}$').hasMatch(row.code ?? ''))
                {
                  'box_line': row.line,
                  'item_id': row.code,
                  'product_id': row.product,
                  'refs': [reference]
                }
        ];

  final String? supplierId;
  final List<Map<String, dynamic>> sources;
  final CartFactsLoader? load;

  static List<Map<String, dynamic>> _sources(
      Iterable<PurchaseInvoiceItem> items) {
    final groups = <String, List<PurchaseInvoiceItem>>{};
    for (final line in items) {
      if (line.productId.isEmpty ||
          (line.supplierListingId ?? '').isEmpty ||
          (line.supplierVariantKey ?? '').isEmpty ||
          line.sourceOrderNumbers.isEmpty) {
        continue;
      }
      (groups[jsonEncode([line.supplierListingId, line.supplierVariantKey])] ??=
              [])
          .add(line);
    }
    return [
      for (final group in groups.values)
        if (group.map((i) => i.productId).toSet().length == 1)
          {
            'product_id': group.first.productId,
            'item_id': group.first.supplierListingId,
            'variant_key': group.first.supplierVariantKey,
            'variant': group.first.selectedOption,
            'refs': group.expand((i) => i.sourceOrderNumbers).toSet().toList()
              ..sort()
          }
    ];
  }

  @override
  State<StockCartProposals> createState() => _StockCartProposalsState();
}

class _StockCartProposalsState extends State<StockCartProposals> {
  Future<List<dynamic>>? _read;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(StockCartProposals oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.supplierId != oldWidget.supplierId ||
        jsonEncode(widget.sources) != jsonEncode(oldWidget.sources)) {
      _refresh();
    }
  }

  static Future<List<dynamic>> _load(
          String supplier, List<Map<String, dynamic>> items) async =>
      await Supabase.instance.client.rpc('stock_cart_proposals_v1',
          params: {'p_supplier_id': supplier, 'p_items': items}) as List;

  void _refresh() {
    final supplier = widget.supplierId;
    _read = supplier == null || supplier.isEmpty || widget.sources.isEmpty
        ? null
        : (widget.load ?? _load)(supplier, widget.sources);
  }

  @override
  Widget build(BuildContext context) {
    if (_read == null) return const SizedBox.shrink();
    return FutureBuilder<List<dynamic>>(
        future: _read,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox.shrink();
          }
          if (snapshot.hasError) {
            return TextButton.icon(
                onPressed: () => setState(_refresh),
                icon: const Icon(Icons.refresh),
                label: const Text('Volver a leer las propuestas de ficha'));
          }
          return Column(children: [
            for (final item in snapshot.data?.whereType<Map>() ?? const <Map>[])
              _proposal(context, item),
          ]);
        });
  }

  Widget _proposal(BuildContext context, Map row) {
    final facts = (row['facts'] as List)
        .whereType<Map>()
        .map((f) => Map<String, dynamic>.from(f))
        .toList();
    final theme = Theme.of(context);
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Propuesta de ficha · Sin confirmar',
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: theme.colorScheme.primary)),
                  Text(
                      [row['name'], row['variant']]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      style: theme.textTheme.titleMedium),
                  if (row['verdict'] == 'conflict')
                    Text('No calza con la necesidad',
                        style: TextStyle(color: theme.colorScheme.error)),
                  const SizedBox(height: 8),
                  for (final f in facts)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: SelectableText(
                            '${f['label'] ?? f['key']} · ${f['value']} ${f['unit'] ?? ''}\n${_origin(f['source'])} · «${f['quote']}»'
                            '${f['brand_evidence'] is Map ? ' · ${_origin(f['brand_evidence']['source'])} · «${f['brand_evidence']['quote']}»' : ''}',
                            style: theme.textTheme.bodyMedium)),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                          icon: const Icon(Icons.fact_check_outlined),
                          label: const Text('Revisar en la ficha'),
                          onPressed: () async {
                            final saved = await showProductEditorDialog(
                                context: context,
                                productId: row['product_id'] as String,
                                specProposals: [
                                  for (final f in facts)
                                    if (f['state'] != 'conflict' &&
                                        f['value'] != null &&
                                        f['key'] is String)
                                      ProductSpecProposal(
                                          key: f['key'],
                                          value: f['value'],
                                          unit: f['unit']?.toString() ?? '',
                                          citation:
                                              '${_origin(f['source'])} · «${f['quote']}»'),
                                ]);
                            if (mounted && saved == true) setState(_refresh);
                          })),
                ])));
  }

  String _origin(Object? source) => switch (source) {
        'title' => 'Título',
        'variant' => 'Variante',
        String s when s.startsWith('photo:') => 'Foto ${s.split(':').last}',
        String s when s.startsWith('property:') =>
          'Propiedad ${s.split(':').last}',
        _ => 'Publicación',
      };
}
