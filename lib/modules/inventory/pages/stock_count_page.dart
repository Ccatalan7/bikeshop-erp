import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../accounting/widgets/cash_page_header.dart';
import '../models/stock_count.dart';
import '../services/stock_count_controller.dart';
import '../widgets/product_image_viewer.dart';
import '../widgets/stock_count_view.dart';

/// Inventario › Contar: lo que hay en la bodega, de a un grupo.
class StockCountPage extends StatefulWidget {
  const StockCountPage({
    super.key,
    this.group,
    this.controller,
    this.includeWorkspaceShell = true,
  });

  /// El grupo que ofreció «Hoy». Sin él se abre el que toca.
  final String? group;

  /// Costuras de prueba: los datos, y la página sin el marco del ERP.
  final StockCountController? controller;
  final bool includeWorkspaceShell;

  static const String route = '/inventory/count';

  static String routeOf(String group) =>
      Uri(path: route, queryParameters: {'group': group}).toString();

  @override
  State<StockCountPage> createState() => _StockCountPageState();
}

class _StockCountPageState extends State<StockCountPage> {
  late final StockCountController _controller =
      widget.controller ?? StockCountController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_controller.open(group: widget.group));
  }

  @override
  void didUpdateWidget(StockCountPage old) {
    super.didUpdateWidget(old);
    if (old.group != widget.group) {
      unawaited(_controller.open(group: widget.group));
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _close() =>
      ReturnNavigation.close(context, fallbackRoute: '/inventory/products');

  Future<void> _save() async {
    final sent = await _controller.save();
    // Guardado, el teclado ya no tapa lo que quedó.
    if (sent && mounted) FocusScope.of(context).unfocus();
  }

  void _photo(StockCountItem item) => unawaited(ProductImageViewer.show(
        context,
        title: item.name,
        imageUrls: [if (item.imageUrl case final url?) url],
      ));

  /// «5 de 7» mientras se cuenta.
  String? get _progress {
    final total = _controller.items.length;
    if (_controller.group == null || _controller.isDone || total == 0) {
      return null;
    }
    return '${_controller.written} de $total';
  }

  /// En el escritorio el grupo va arriba: al bajar por la lista no se pierde.
  String get _heading {
    final label = _controller.isDone ? null : _controller.group?.label;
    if (label == null || label.isEmpty) return StockCountView.title;
    return 'Contar ${label[0].toLowerCase()}${label.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final opened = GoRouter.maybeOf(context)?.canPop() ?? false;
    final body = StockCountView(
      controller: _controller,
      onSave: () => unawaited(_save()),
      onClose: _close,
      onPhoto: _photo,
      header: compact
          ? null
          : CashPageHeader(
              title: _heading,
              detail: _progress,
              onBack: opened ? _close : null,
            ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: StockCountView.title,
      onBackPressed: compact && opened ? _close : null,
      compactHeader: compact
          ? MainLayoutCompactHeader(
              title: StockCountView.title,
              contextLine: _progress,
            )
          : null,
      body: body,
    );
  }
}
