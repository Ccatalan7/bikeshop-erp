import 'package:flutter/material.dart';

import '../services/stock_needs_controller.dart';
import 'stock_needs_view.dart';

/// «Compras» en la barra derecha: lo que no puede faltar, desde cualquier
/// página. Ocupa el lugar de la «Lista Inteligente» (2026-12-16): una lista que
/// se llenaba sola por código, con quiebres que no existían, y en la que nadie
/// anotaba nada desde febrero.
class StockNeedsPanel extends StatefulWidget {
  const StockNeedsPanel({super.key, this.controller});

  /// Costura de prueba.
  final StockNeedsController? controller;

  @override
  State<StockNeedsPanel> createState() => _StockNeedsPanelState();
}

class _StockNeedsPanelState extends State<StockNeedsPanel> {
  late final StockNeedsController _controller =
      widget.controller ?? StockNeedsController();
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StockNeedsView(
        controller: _controller,
        search: _search,
        showsTitle: false,
      );
}
