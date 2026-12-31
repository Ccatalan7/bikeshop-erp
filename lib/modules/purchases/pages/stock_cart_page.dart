import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../services/ali_account_service.dart';
import '../services/stock_needs_controller.dart';
import '../widgets/stock_cart_view.dart';
import '../widgets/stock_order_actions.dart';

/// El mismo pedido del panel, abierto para un proveedor.
class StockCartPage extends StatefulWidget {
  const StockCartPage(
      {super.key,
      required this.supplierId,
      this.controller,
      this.cashService,
      this.aliAccount,
      this.clock = shopNow,
      this.includeWorkspaceShell = true});
  final String supplierId;
  final StockNeedsController? controller;
  final CashAheadService? cashService;
  final AliAccountService? aliAccount;
  final DateTime Function() clock;
  final bool includeWorkspaceShell;

  @override
  State<StockCartPage> createState() => _StockCartPageState();
}

class _StockCartPageState extends State<StockCartPage>
    with WidgetsBindingObserver, StockOrderActions {
  @override
  late final StockNeedsController stockNeeds =
      widget.controller ?? StockNeedsController();

  /// Sólo en el carro de AliExpress, que se sabe al cargar los proveedores.
  AliAccountController? _ali;

  void _findAli() {
    if (_ali != null || stockNeeds.supplier(widget.supplierId)?.ali != true) {
      return;
    }
    _ali = AliAccountController(
        service: widget.aliAccount, onRead: () => unawaited(stockNeeds.load()));
    unawaited(_ali!.load());
  }

  Future<void> _reload() async {
    unawaited(stockNeeds.load());
    if (await _ali?.load() == true) stockToast('AliExpress conectado');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stockNeeds.addListener(_findAli);
    unawaited(stockNeeds.load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_reload());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stockNeeds.removeListener(_findAli);
    _ali?.dispose();
    if (widget.controller == null) stockNeeds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: stockNeeds,
      builder: (context, _) {
        final id = widget.supplierId;
        final order =
            stockNeeds.orders.where((o) => o.supplierId == id).firstOrNull;
        final name = order?.supplier ?? stockNeeds.supplier(id)?.name;
        final body = stockNeeds.error != null
            ? Center(
                child:
                    VbButton(label: 'Reintentar', onPressed: stockNeeds.load))
            : stockNeeds.needs == null
                ? const Center(child: BrandedLoading())
                : name == null
                    ? const Center(child: Text('Proveedor no disponible'))
                    : StockCartView(
                        order: order ??
                            StockOrder(
                                supplierId: id,
                                supplier: name,
                                lines: const [],
                                extras: const []),
                        controller: stockNeeds,
                        cashService: widget.cashService,
                        ali: _ali,
                        clock: widget.clock,
                        write: writeStockOrder,
                        ordered: markStockOrdered,
                      );
        if (!widget.includeWorkspaceShell) return Scaffold(body: body);
        return MainLayout(title: 'Carro de compras', body: body);
      });
}
