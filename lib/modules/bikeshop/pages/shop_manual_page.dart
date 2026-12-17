import 'package:flutter/material.dart';

import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../services/shop_manual_controller.dart';
import '../widgets/shop_manual_view.dart';

/// Taller › Manual del taller: cómo se hace cada cosa aquí, para buscarlo
/// mientras se trabaja y para quien recién llega.
class ShopManualPage extends StatefulWidget {
  const ShopManualPage({
    super.key,
    this.controller,
    this.includeWorkspaceShell = true,
  });

  /// Costuras de prueba: los datos y la página sin el marco del ERP.
  final ShopManualController? controller;
  final bool includeWorkspaceShell;

  static const String route = '/taller/manual';

  @override
  State<ShopManualPage> createState() => _ShopManualPageState();
}

class _ShopManualPageState extends State<ShopManualPage> {
  late final ShopManualController _controller =
      widget.controller ?? ShopManualController();
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final body = ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: ShopManualView(
        controller: _controller,
        search: _search,
        // En el teléfono el título va en la barra de arriba.
        showsTitle: !compact || !widget.includeWorkspaceShell,
      ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: ShopManualView.title,
      compactHeader: compact
          ? const MainLayoutCompactHeader(title: ShopManualView.title)
          : null,
      body: body,
    );
  }
}
