import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/guides/app_guide.dart';
import '../../../shared/models/product.dart' show Product, PurchaseTreatment;
import '../../../shared/services/inventory_service.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../accounting/widgets/cash_page_header.dart';
import '../../inventory/widgets/product_editor_dialog.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../messaging/services/messaging_service.dart';
import '../models/purchase_invoice_draft_seed.dart';
import '../models/supplier_box.dart';
import '../models/supplier_box_copy.dart';
import '../services/supplier_box_controller.dart';
import '../widgets/supplier_box_product_sheet.dart';
import '../widgets/supplier_pack_sheet.dart';
import '../widgets/supplier_box_view.dart';

/// Compras › Llegó la caja: lo que se pidió, revisado contra lo que viene.
class SupplierBoxPage extends StatefulWidget {
  const SupplierBoxPage({
    super.key,
    required this.orderId,
    this.controller,
    this.includeWorkspaceShell = true,
  });

  final String orderId;

  /// Costuras de prueba: los datos, y la página sin el marco del ERP.
  final SupplierBoxController? controller;
  final bool includeWorkspaceShell;

  static const String route = '/purchases/box';

  static String routeOf(String orderId) => '$route/$orderId';

  @override
  State<SupplierBoxPage> createState() => _SupplierBoxPageState();
}

class _SupplierBoxPageState extends State<SupplierBoxPage> {
  late final SupplierBoxController _controller =
      widget.controller ?? SupplierBoxController();
  late String _orderId = widget.orderId;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_controller.open(_orderId));
  }

  @override
  void didUpdateWidget(SupplierBoxPage old) {
    super.didUpdateWidget(old);
    if (old.orderId != widget.orderId) _open(widget.orderId);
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

  void _open(String orderId) {
    _orderId = orderId;
    unawaited(_controller.open(orderId));
  }

  void _close() => ReturnNavigation.close(context, fallbackRoute: '/purchases');

  Future<void> _save() async {
    final entered = await _controller.save();
    // Adentro, el teclado ya no tapa lo que quedó.
    if (entered && mounted) FocusScope.of(context).unfocus();
  }

  /// Dice qué producto es una línea. Si se estaba por ingresar, sigue con la
  /// próxima que falte.
  Future<void> _choose(SupplierBoxLine line) async {
    final box = _controller.box;
    if (box == null || _controller.isPacking) return;
    final chain = _controller.pending == SupplierBoxPending.product;
    if (line.pack != null && _controller.productOf(line) != null) {
      final parts = await showSupplierPackSheet(
        context,
        box: box,
        line: line,
        onFind: () => _find(box, line),
      );
      if (!mounted || parts == null) return;
      await _pack(line, parts);
      return;
    }
    final choice = await _ask(box, line);
    if (!mounted || choice == null) return;
    if (choice is SupplierBoxWithoutCard) {
      _controller.setLoose(line);
    } else {
      final product = await _productFor(choice, box, line);
      if (!mounted || product == null) return;
      if (line.pack == null) {
        _controller.setProduct(line, product);
      } else if (!await _pack(line, [
        SupplierPackPart(product: product, units: line.units ?? 1),
      ])) {
        return;
      }
    }
    if (!mounted) return;
    final next = _controller.pendingLine;
    if (chain && next != null && _controller.needsProduct(next)) {
      await _choose(next);
    }
  }

  Future<SupplierBoxChoice?> _ask(SupplierBox box, SupplierBoxLine line) =>
      showSupplierBoxProductSheet(
        context,
        box: box,
        line: line,
        current: line.pack == null ? _controller.productOf(line) : null,
        onSearch: _controller.search,
      );

  Future<SupplierBoxProduct?> _productFor(
    SupplierBoxChoice choice,
    SupplierBox box,
    SupplierBoxLine line,
  ) async =>
      switch (choice) {
        SupplierBoxPick(:final product) => product,
        SupplierBoxCreate() => await _create(box, line),
        SupplierBoxWithoutCard() => null,
      };

  /// Un producto para lo que trae el paquete.
  Future<SupplierBoxProduct?> _find(
    SupplierBox box,
    SupplierBoxLine line,
  ) async {
    final choice = await _ask(box, line);
    if (!mounted || choice == null) return null;
    return _productFor(choice, box, line);
  }

  Future<bool> _pack(SupplierBoxLine line, List<SupplierPackPart> parts) async {
    final saved = await _controller.setPack(line, parts);
    if (!saved && mounted) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No se guardó')));
    }
    return saved;
  }

  /// Deja escrito el reclamo en el chat del proveedor. Lo manda una persona.
  Future<void> _claim() async {
    final box = _controller.box;
    final chatId = box?.chatId;
    if (box == null || chatId == null) return;
    final messaging = context.read<MessagingService>();
    final chats = context.read<ChatProvider>();
    final toolbar = context.read<RightToolbarService>();
    String? greeting;
    if (box.supplierId case final supplierId?) {
      try {
        greeting =
            await messaging.getSupplierPrimaryContactGreeting(supplierId);
      } catch (error) {
        debugPrint('[SupplierBox] greeting: $error');
      }
    }
    chats.setConversationDraft(
      chatId,
      supplierBoxClaim(
        missing: _controller.claimed,
        number: _controller.entered?.number,
        ref: box.ref,
        greeting: greeting,
      ),
      title: 'Faltó en la caja de ${box.supplier}',
      subtitle: 'Sin enviar',
    );
    toolbar.openChat(chatId, supplier: true);
  }

  Future<SupplierBoxProduct?> _create(
    SupplierBox box,
    SupplierBoxLine line,
  ) async {
    final inventory = context.read<InventoryService>();
    final cost = box.unitCostOf(line);
    String? createdId;
    await showProductEditorDialog(
      context: context,
      initialName: supplierBoxLineName(line),
      // La base la copia a lo nuestro al guardar el producto (20261205084500).
      initialImageUrl: line.photoUrl,
      initialSupplierCode: line.code,
      initialCost: cost > 0 ? cost.toDouble() : null,
      initialSupplierId: box.supplierId,
      onSaved: (saved) => createdId = saved.id,
    );
    if (createdId case final String id) {
      final product = await inventory.getProductById(id, forceRefresh: true);
      if (product != null) return _productOf(product);
    }
    return null;
  }

  static SupplierBoxProduct _productOf(Product product) {
    final shown = product.websiteName?.trim() ?? '';
    final photo = [product.imageUrlOptimized, product.imageUrl]
        .whereType<String>()
        .where((url) => url.trim().isNotEmpty)
        .firstOrNull;
    return SupplierBoxProduct(
      id: product.id,
      name: shown.isEmpty ? product.name : shown,
      sku: product.sku,
      imageUrl: photo,
      stock: product.stockQuantity,
      cost: product.cost.round(),
      isSupply:
          product.purchaseTreatment == PurchaseTreatment.workshopConsumable,
    );
  }

  String get _heading {
    final supplier = _controller.box?.supplier;
    return supplier == null ? 'Caja de un proveedor' : 'Caja de $supplier';
  }

  /// «6 de 11» mientras se revisa.
  String? get _progress {
    final total = _controller.lines.length;
    if (_controller.entered != null ||
        total == 0 ||
        _controller.box?.purchaseId != null) {
      return null;
    }
    return '${_controller.marked} de $total';
  }

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final router = GoRouter.maybeOf(context);
    final opened = router?.canPop() ?? false;
    final body = SupplierBoxView(
      controller: _controller,
      onSave: () => unawaited(_save()),
      onChoose: (line) => unawaited(_choose(line)),
      onClose: _close,
      onPurchase: (id) => unawaited(context.push('/purchases/$id')),
      onForm: () => unawaited(context.push(
        '/purchases/new',
        extra: PurchaseInvoiceDraftSeed(
          supplierId: _controller.box?.supplierId,
        ),
      )),
      onNext: (box) => _open(box.id),
      onClaim: () => unawaited(_claim()),
      onJob: (job) => unawaited(context.push('/taller/pegas/${job.id}')),
      header: compact
          ? null
          : CashPageHeader(
              title: _heading,
              detail: _progress,
              onBack: opened ? _close : null,
              trailing: const AppGuideButton(AppGuide.purchases),
            ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: _heading,
      onBackPressed: compact && opened ? _close : null,
      compactHeader: compact
          ? MainLayoutCompactHeader(
              title: _heading,
              contextLine: _progress,
              actions: const [AppGuideButton.onBar(AppGuide.purchases)],
            )
          : null,
      body: body,
    );
  }
}
