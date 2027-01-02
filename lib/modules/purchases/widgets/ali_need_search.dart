import 'package:flutter/material.dart';

import '../../../shared/services/ali_listing_advisor.dart';
import '../../../shared/services/aliexpress_listing.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_overlay_surfaces.dart';
import '../models/stock_forecast.dart';
import '../models/stock_need.dart';

typedef AliSearchOpener = Future<bool> Function(BuildContext context, Uri url,
    {String? variant, String? needKey});

/// Busca una necesidad en AliExpress. Sale sólo lo que la persona revisó: la
/// necesidad queda en la pestaña del ERP y no se adjunta a la dirección.
Future<void> searchAliNeed(
  BuildContext context, {
  required StockNeed need,
  required Future<StockFit> fit,
  AliListingAdvisor advisor = const AliListingAdvisor(),
  AliSearchOpener open = openAliExpressListing,
}) async {
  final query = await showVbSurface<String>(
    anchorContext: context,
    title: 'Buscar en AliExpress',
    builder: (_) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: _Editor(need: need, fit: fit, advisor: advisor),
    ),
  );
  if (query == null || query.isEmpty || !context.mounted) return;
  final url =
      Uri.https('www.aliexpress.com', '/wholesale', {'SearchText': query});
  final ok = await open(context, url, needKey: need.key);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir AliExpress')));
  }
}

class AliNeedSearch extends StatelessWidget {
  const AliNeedSearch(
      {super.key,
      required this.need,
      required this.fit,
      this.advisor = const AliListingAdvisor(),
      this.open = openAliExpressListing});

  final StockNeed need;
  final StockFit fit;
  final AliListingAdvisor advisor;
  final AliSearchOpener open;

  @override
  Widget build(BuildContext context) => VbButton(
        label: 'Buscar en AliExpress',
        icon: Icons.search,
        variant: VbButtonVariant.text,
        onPressed: () => searchAliNeed(context,
            need: need, fit: Future.value(fit), advisor: advisor, open: open),
      );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.need, required this.fit, required this.advisor});
  final StockNeed need;

  /// Lo que tiene que calzar: puede estar leyéndose.
  final Future<StockFit> fit;
  final AliListingAdvisor advisor;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _query = TextEditingController();
  bool _loading = true;
  bool _edited = false;

  @override
  void initState() {
    super.initState();
    _suggest();
  }

  Future<void> _suggest() async {
    StockFit fit;
    try {
      fit = await widget.fit;
    } catch (_) {
      // Sin la ficha se busca por lo que es.
      fit = StockFit.fromMap(const {});
    }
    final query = await widget.advisor.search(need: widget.need, fit: fit);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (!_edited) _query.text = query;
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _accept() {
    final text = _query.text.trim();
    if (text.isNotEmpty) Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _query,
              autofocus: true,
              onChanged: (_) => setState(() => _edited = true),
              onSubmitted: (_) => _accept(),
              textInputAction: TextInputAction.search,
              maxLength: 160,
              decoration: InputDecoration(
                labelText: 'Búsqueda',
                counterText: '',
                suffixIcon: _loading && !_edited
                    ? const Center(
                        widthFactor: 1,
                        child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2)))
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            VbButton(
                label: 'Buscar',
                icon: Icons.search,
                onPressed: _query.text.trim().isEmpty ? null : _accept),
          ]);
}
