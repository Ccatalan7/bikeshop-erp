import 'package:flutter/material.dart';

import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../models/stock_need.dart';
import '../services/stock_needs_controller.dart';
import '../widgets/stock_needs_view.dart';

/// Compras › Lo que no puede faltar (lienzo 5P3nShCQ9x4yBUCJeQ5afb, página 2).
///
/// El stock mirado por necesidad y no por código: «cámara 27.5, válvula auto»
/// junta todas las marcas que sirven para lo mismo. Dice cuánto se va al mes,
/// cuánto hay, cuánto viene y para cuándo alcanza; con eso arma el pedido por
/// proveedor y lo deja escrito en su chat. Nada se compra solo.
class StockNeedsPage extends StatefulWidget {
  const StockNeedsPage({
    super.key,
    this.controller,
    this.includeWorkspaceShell = true,
    this.clock = DateTime.now,
  });

  /// Costuras de prueba: los datos, la página sin el marco del ERP y la hora.
  final StockNeedsController? controller;
  final bool includeWorkspaceShell;
  final DateTime Function() clock;

  @override
  State<StockNeedsPage> createState() => _StockNeedsPageState();
}

class _StockNeedsPageState extends State<StockNeedsPage> {
  late final StockNeedsController _controller =
      widget.controller ?? StockNeedsController();
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  String? get _contextLine {
    final needs = _controller.needs;
    if (needs == null) return null;
    final always = [
      for (final need in needs)
        if (need.rhythm == StockRhythm.always) need,
    ];
    final missing = always.where((need) => need.suggest > 0).length;
    return missing == 0
        ? '${always.length} cosas'
        : '${always.length} cosas · $missing por pedir';
  }

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final body = ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: StockNeedsView(
        controller: _controller,
        search: _search,
        showsTitle: !compact,
        // En el teléfono la búsqueda va en la barra de arriba.
        showsSearch: !compact || !widget.includeWorkspaceShell,
        clock: widget.clock,
      ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => MainLayout(
        title: StockNeedsView.title,
        compactHeader: compact
            ? MainLayoutCompactHeader(
                title: StockNeedsView.title,
                contextLine: _contextLine,
                search: MainLayoutCompactSearch(
                  controller: _search,
                  // La lista escucha el texto directamente.
                  onChanged: (_) {},
                  onClear: _search.clear,
                  hintText: StockNeedsView.searchHint,
                ),
              )
            : null,
        body: body,
      ),
    );
  }
}
