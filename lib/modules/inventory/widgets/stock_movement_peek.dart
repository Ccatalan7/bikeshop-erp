import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../../shared/widgets/record_peek_beside.dart';
import '../models/stock_movement_detail.dart';
import '../services/stock_movement_detail_service.dart';
import 'stock_movement_preview.dart';

export '../../../shared/widgets/record_peek_beside.dart'
    show RecordPeekController, RecordPeekRow;
export 'stock_movement_preview.dart' show StockMovementSeed;

/// Una lista de movimientos de la bodega cuyas filas se abren sin salir de
/// ella: la compra, la venta o el conteo de cada una, en un bloque al lado (o
/// en una hoja, en el teléfono). Lo usan «Costo» y «Movimientos» de la ficha
/// de un producto; las filas son [RecordPeekRow] con el id del movimiento.
class StockMovementPeek extends StatefulWidget {
  const StockMovementPeek({
    super.key,
    required this.controller,
    required this.movements,
    required this.child,
    this.service,
    this.onDocumentVisited,
  });

  final RecordPeekController controller;

  /// Los movimientos en el orden en que se ven.
  final List<StockMovementSeed> movements;
  final Widget child;
  final StockMovementDetailService? service;

  /// Se volvió de la página de un documento: pudo cambiar el costo o el stock.
  final VoidCallback? onDocumentVisited;

  @override
  State<StockMovementPeek> createState() => _StockMovementPeekState();
}

class _StockMovementPeekState extends State<StockMovementPeek> {
  late final StockMovementDetailService _service =
      widget.service ?? StockMovementDetailService();

  StockMovementSeed? _seed(Object id) {
    for (final movement in widget.movements) {
      if (movement.id == id) return movement;
    }
    return null;
  }

  /// Las filas de arriba y de abajo: se leen mientras se mira ésta, para que
  /// pasar con ↑ y ↓ sea al tiro.
  List<String> _neighbors(Object id) {
    final movements = widget.movements;
    final index = movements.indexWhere((movement) => movement.id == id);
    return [
      if (index >= 0 && index + 1 < movements.length) movements[index + 1].id,
      if (index > 0) movements[index - 1].id,
    ];
  }

  /// La página del documento se empuja en el espacio activo, para que vuelva a
  /// esta ficha. Si la ficha está en un diálogo (la línea de una factura), el
  /// diálogo se cierra primero: taparía la página.
  Future<void> _openRoute(String route, VoidCallback close) async {
    WorkspaceManager? workspace;
    try {
      workspace = context.read<WorkspaceManager>();
    } on ProviderNotFoundException {
      workspace = null;
    }
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    final host = ModalRoute.of(context);
    close();
    if (host is PopupRoute && host.isCurrent) navigator.pop();
    if (workspace != null) {
      await workspace.pushActiveWorkspace<void>(route);
    } else {
      await router?.push<void>(route);
    }
    _service.forget();
    if (mounted) widget.onDocumentVisited?.call();
  }

  @override
  Widget build(BuildContext context) {
    return RecordPeekBeside(
      controller: widget.controller,
      order: [for (final movement in widget.movements) movement.id],
      semanticLabel: (id) => 'Detalle de ${_seed(id)?.title ?? 'movimiento'}',
      builder: (context, id, host) {
        final seed = _seed(id);
        if (seed == null) return const SizedBox.shrink();
        return _PreviewLoader(
          key: ValueKey(id),
          seed: seed,
          service: _service,
          neighbors: host.beside ? _neighbors(id) : const [],
          beside: host.beside,
          onClose: host.close,
          onOpenRoute: (route) => unawaited(_openRoute(route, host.close)),
        );
      },
      child: widget.child,
    );
  }
}

class _PreviewLoader extends StatefulWidget {
  const _PreviewLoader({
    super.key,
    required this.seed,
    required this.service,
    required this.neighbors,
    required this.beside,
    required this.onClose,
    required this.onOpenRoute,
  });

  final StockMovementSeed seed;
  final StockMovementDetailService service;
  final List<String> neighbors;
  final bool beside;
  final VoidCallback onClose;
  final ValueChanged<String> onOpenRoute;

  @override
  State<_PreviewLoader> createState() => _PreviewLoaderState();
}

class _PreviewLoaderState extends State<_PreviewLoader> {
  StockMovementDetail? _detail;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _detail = widget.service.peek(widget.seed.id);
    if (_detail == null) {
      unawaited(_load());
    } else {
      _readNeighbors();
    }
  }

  Future<void> _load() async {
    try {
      final detail = await widget.service.load(widget.seed.id);
      if (!mounted) return;
      setState(() => _detail = detail);
      _readNeighbors();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _readNeighbors() {
    for (final id in widget.neighbors) {
      // Si falla, se sabrá al abrirla.
      widget.service.load(id).ignore();
    }
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    return StockMovementPreview(
      seed: widget.seed,
      detail: _detail,
      failed: _failed,
      beside: widget.beside,
      onClose: widget.onClose,
      onRetry: _retry,
      onOpenRoute: widget.onOpenRoute,
    );
  }
}
