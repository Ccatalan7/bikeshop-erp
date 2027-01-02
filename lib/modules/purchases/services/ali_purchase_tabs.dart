import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../shared/services/workspace_manager.dart';
import '../models/ali_purchase_run.dart';
import '../models/ali_sale.dart';
import '../models/stock_cart_row.dart';
import 'ali_account_service.dart';
import 'stock_needs_controller.dart';

/// La compra que se está haciendo en cada pestaña del navegador del ERP. Vive en
/// la pestaña: la página de AliExpress no la recibe.
final _runs = Expando<AliPurchaseRun>();

AliPurchaseRun? aliPurchaseRun(Workspace? workspace) =>
    workspace == null ? null : _runs[workspace];

/// Lo de un pedido que hoy se puede comprar en AliExpress, con su opción exacta.
/// Vacío si el pedido es a otro proveedor.
List<AliPurchaseStep> aliPurchaseSteps(
  StockNeedsController needs,
  StockOrder order, {
  required DateTime now,
}) =>
    needs.supplier(order.supplierId)?.ali != true
        ? const []
        : [
            for (final row
                in stockCartRows(order, needFor: needs.needFor, now: now))
              if (row.buyable) row.step,
          ];

/// Abre en AliExpress la confirmación con todo ese pedido adentro: falta poner el
/// cupón y pagar. Es lo mismo desde el carro, desde «Hoy» y desde el asistente.
/// Falso si no se pudo abrir.
bool openAliOrder(
  WorkspaceManager spaces,
  StockNeedsController needs,
  StockOrder order, {
  required DateTime now,
  AliSale? sale,
}) {
  final steps = aliPurchaseSteps(needs, order, now: now);
  return openAliPurchase(spaces, steps,
      sale: order.sale ?? sale, missing: order.apart.length);
}

/// La misma compra a medias sigue en su pestaña.
bool openAliPurchase(
  WorkspaceManager spaces,
  List<AliPurchaseStep> steps, {
  AliSale? sale,
  int missing = 0,
  AliAccountService? account,
}) {
  if (!steps.any((step) => step.exact)) return false;
  final before = [
    for (final tab in spaces.workspaces)
      if (_runs[tab] case final run? when !run.ended) (tab: tab, run: run),
  ].lastOrNull;
  final run = AliPurchaseRun(steps, sale: sale, missing: missing);
  if (before != null &&
      before.run.isFresh(DateTime.now()) &&
      before.run.sameSteps(steps)) {
    before.run.refresh(run);
    spaces.switchToWorkspaceById(before.tab.id);
    return true;
  }
  unawaited(() async {
    try {
      await (account ?? AliAccountService()).noteCheckout(run.taken);
    } catch (error) {
      // La compra sigue igual: lo que falte se reconoce al leerla.
      debugPrint('[AliPurchase] checkout not noted: $error');
    }
  }());
  final id = spaces.openBrowserWorkspace(run.url.toString(),
      title: 'Compra en AliExpress');
  if (id == null) return false;
  // En la web la página se abre aparte, y no hay pestaña que acompañar.
  if (spaces.openPageOutside != null) return true;
  final tab = spaces.workspaceById(id);
  if (tab == null) return false;
  before?.run.end();
  _runs[tab] = run;
  return true;
}

/// Sigue la compra que se acaba de hacer hasta que el ERP la tiene entera. Sin
/// pagar se mira más de tarde en tarde: el pago puede demorar.
Future<void> followAliPurchase(
  AliPurchaseRun run,
  AliPurchase found, {
  AliAccountService? account,
  Duration every = const Duration(seconds: 3),
  int looks = 60,
}) async {
  final service = account ?? AliAccountService();
  var now = found;
  for (var look = 0; !run.ended; look++) {
    run.bought(
      switch (now.state) {
        AliPurchaseState.ready => AliRunState.done,
        AliPurchaseState.unpaid => AliRunState.unpaid,
        AliPurchaseState.reading => AliRunState.reading,
        // Se anuló o no se pudo leer: ese pedido no es la compra.
        AliPurchaseState.cancelled ||
        AliPurchaseState.failed =>
          AliRunState.unread,
      },
      orderId: now.orderId,
      ref: now.ref,
      total: now.total,
    );
    final waiting = now.state == AliPurchaseState.reading ||
        now.state == AliPurchaseState.unpaid;
    if (!waiting) return;
    if (look >= looks) return run.bought(AliRunState.unread);
    await Future<void>.delayed(
        now.state == AliPurchaseState.unpaid ? every * 3 : every);
    try {
      now = await service.purchase(now.number);
    } catch (error) {
      debugPrint('[AliPurchase] not read: $error');
    }
  }
}
