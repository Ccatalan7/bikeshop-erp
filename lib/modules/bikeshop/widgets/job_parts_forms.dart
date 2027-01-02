import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/supplier.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../../shared/widgets/vb_searchable_select.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../../accounting/widgets/purchase_budget.dart';
import '../../inventory/widgets/stock_count_parts.dart' show StockCountPhoto;
import '../../purchases/models/stock_need_copy.dart';
import '../../purchases/models/supplier_box.dart' show SupplierBoxProduct;
import '../../purchases/services/intelligent_purchasing_service.dart';
import '../../purchases/services/purchase_service.dart';
import '../../purchases/services/stock_needs_controller.dart';
import '../../purchases/services/supplier_box_service.dart';
import '../../purchases/widgets/stock_controls.dart'
    show StockQuietButton, StockStepper;
import '../../purchases/widgets/stock_order_actions.dart';
import '../../purchases/widgets/stock_order_panel.dart';
import '../models/job_parts.dart';
import '../models/job_parts_copy.dart';

/// Los pasos de adentro del panel de repuestos: pedirlo, decir que ya se pidió y
/// anotar cuál falta. Van aparte para probar el panel sin la base.
class JobPartsForms {
  const JobPartsForms();

  Widget order({
    required String supplierId,
    required bool touch,
    required VoidCallback onDone,
  }) =>
      JobPartsOrder(supplierId: supplierId, touch: touch, onDone: onDone);

  Widget elsewhere({
    required List<JobPart> parts,
    required bool touch,
    required bool busy,
    required bool failed,
    required void Function(String? supplierId, DateTime? on) onSave,
  }) =>
      JobPartsElsewhere(
        parts: parts,
        touch: touch,
        busy: busy,
        failed: failed,
        onSave: onSave,
      );

  Widget note({
    required String jobId,
    required String? jobBikeId,
    required JobParts? job,
    required bool touch,
    required String changeLabel,
    required VoidCallback? onChangeStatus,
    required Future<void> Function() onNoted,
  }) =>
      JobPartsNote(
        jobId: jobId,
        jobBikeId: jobBikeId,
        job: job,
        touch: touch,
        changeLabel: changeLabel,
        onChangeStatus: onChangeStatus,
        onNoted: onNoted,
      );
}

double _sideOf(bool touch) => touch ? 20 : 18;

/// El pedido a ese proveedor, con lo que esperan los trabajos primero, lo que ya
/// toca reponer y lo que falta y también vende: se paga un solo flete. Es el mismo
/// de «Lo que no puede faltar».
class JobPartsOrder extends StatefulWidget {
  const JobPartsOrder({
    super.key,
    required this.supplierId,
    required this.touch,
    required this.onDone,
    this.controller,
    this.cashService,
  });

  final String supplierId;
  final bool touch;
  final VoidCallback onDone;
  final StockNeedsController? controller;

  /// Costura de prueba.
  final CashAheadService? cashService;

  @override
  State<JobPartsOrder> createState() => _JobPartsOrderState();
}

class _JobPartsOrderState extends State<JobPartsOrder> with StockOrderActions {
  late final StockNeedsController _controller =
      widget.controller ?? StockNeedsController();

  @override
  StockNeedsController get stockNeeds => _controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_controller.load());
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

  Future<void> _run(
      Future<bool> Function(StockOrder order) action, StockOrder order) async {
    if (await action(order) && mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller.needs == null) {
      return SizedBox(
        height: 160,
        child: Center(
          child: _controller.error == null
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : VbButton(
                  label: 'Reintentar',
                  variant: VbButtonVariant.secondary,
                  onPressed: () => unawaited(_controller.load()),
                ),
        ),
      );
    }
    StockOrder? order;
    for (final candidate in _controller.orders) {
      if (candidate.supplierId == widget.supplierId) order = candidate;
    }
    if (order == null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(_sideOf(widget.touch), 8, 20, 24),
        child: Text(
          'Ya está pedido',
          style: TextStyle(
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final current = order;
    return PurchaseBudget(
      amount: current.payable.round(),
      service: widget.cashService,
      // Cuánto queda se ve en su carro. Aquí corta lo que ya no cabe.
      builder: (context, _, month) => SingleChildScrollView(
        child: StockSupplierOrder(
          order: current,
          onOpen: () => openStockCart(current.supplierId),
          onAdded: _controller.editInOrder,
          offers: current.offersWithin(month),
          onTake: _controller.take,
          busy: _controller.cartBusy || _controller.isBusy(current.supplierId),
          inset: _sideOf(widget.touch),
          titled: false,
          onQuantity: _controller.setQuantity,
          onJob: _controller.toggleJob,
          onWrite: () => unawaited(_run(writeStockOrder, current)),
          onOrdered: () => unawaited(_run(markStockOrdered, current)),
          onBuy: aliPurchaseOf(current),
        ),
      ),
    );
  }
}

/// Se pidió sin pasar por el ERP: a quién, y para cuándo si se sabe. Lo que el
/// taller ya dijo por chat viene puesto.
class JobPartsElsewhere extends StatefulWidget {
  const JobPartsElsewhere({
    super.key,
    required this.parts,
    required this.touch,
    required this.busy,
    required this.failed,
    required this.onSave,
    this.suppliers,
  });

  /// Los que se pidieron juntos.
  final List<JobPart> parts;
  final bool touch;
  final bool busy;
  final bool failed;
  final void Function(String? supplierId, DateTime? on) onSave;

  /// Costura de prueba.
  final List<Supplier>? suppliers;

  @override
  State<JobPartsElsewhere> createState() => _JobPartsElsewhereState();
}

class _JobPartsElsewhereState extends State<JobPartsElsewhere> {
  late List<Supplier> _suppliers = widget.suppliers ?? const [];
  late String? _supplierId = widget.parts.first.heard?.supplierId;
  late DateTime? _on = widget.parts.first.heard?.on;

  @override
  void initState() {
    super.initState();
    if (widget.suppliers == null) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final suppliers =
          await context.read<PurchaseService>().getSuppliers(activeOnly: true);
      if (mounted) setState(() => _suppliers = suppliers);
    } catch (error) {
      // Se puede guardar sin decir a quién.
      debugPrint('[JobParts] suppliers: $error');
    }
  }

  Future<void> _pickDay() async {
    final today = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _on ?? today.add(const Duration(days: 3)),
      firstDate: today.subtract(const Duration(days: 60)),
      lastDate: today.add(const Duration(days: 240)),
      helpText: 'Llega',
    );
    if (day != null && mounted) setState(() => _on = day);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = _sideOf(widget.touch);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(side, 4, side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            [for (final part in widget.parts) stockProductName(part.name)]
                .join('\n'),
            style: TextStyle(
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 14),
          VbSearchableSelect<String>(
            key: const ValueKey('job-part-supplier'),
            value: _supplierId,
            options: [
              for (final supplier in _suppliers)
                if (supplier.id case final id)
                  VbSearchableSelectOption(value: id, label: supplier.name),
            ],
            onChanged: widget.busy
                ? null
                : (value) => setState(() => _supplierId = value),
            sheetTitle: 'A quién',
            label: 'A quién',
            placeholder: 'Proveedor o tienda',
            searchHint: 'Buscar proveedor…',
            allowClear: true,
            clearLabel: 'Otro',
          ),
          const SizedBox(height: 12),
          Text('Llega', style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: StockQuietButton(
              key: const ValueKey('job-part-day'),
              label: _on == null
                  ? 'Sin fecha'
                  : jobPartLongDay(_on!, now: DateTime.now().toUtc()),
              touch: widget.touch,
              onPressed: widget.busy ? null : () => unawaited(_pickDay()),
            ),
          ),
          if (widget.failed) ...[
            const SizedBox(height: 12),
            Text(
              'No se guardó',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: VinabikeThemeRoles.of(context).danger.accent,
              ),
            ),
          ],
          const SizedBox(height: 18),
          VbButton(
            key: const ValueKey('job-part-ordered'),
            label: 'Guardar',
            expand: true,
            busy: widget.busy,
            onPressed: () => widget.onSave(_supplierId, _on),
          ),
        ],
      ),
    );
  }
}

/// Busca en el catálogo lo que falta.
typedef JobPartsSearch = Future<List<SupplierBoxProduct>> Function(String text);

/// Cuál falta: algo que ya lleva el trabajo o, si no, del catálogo. Lo que no está
/// en el catálogo se anota con sus palabras.
class JobPartsNote extends StatefulWidget {
  const JobPartsNote({
    super.key,
    required this.jobId,
    required this.touch,
    required this.onNoted,
    this.jobBikeId,
    this.job,
    this.changeLabel = 'Cambiar estado',
    this.onChangeStatus,
    this.initialText = '',
    this.initialQuantity = 1,
    this.actionLabel = 'Falta',
    this.onSearch,
    this.onSave,
  });

  final String jobId;
  final String? jobBikeId;
  final JobParts? job;

  /// Lo que ya se dijo en otra parte: parte buscando eso.
  final String initialText;
  final int initialQuantity;

  /// Lo que dice el botón de cada fila.
  final String actionLabel;
  final bool touch;
  final Future<void> Function() onNoted;

  /// Está en REPUESTOS y no espera nada: se movió mal.
  final VoidCallback? onChangeStatus;
  final String changeLabel;

  /// Costuras de prueba.
  final JobPartsSearch? onSearch;
  final Future<void> Function(String name, String? productId, double quantity)?
      onSave;

  @override
  State<JobPartsNote> createState() => _JobPartsNoteState();
}

class _JobPartsNoteState extends State<JobPartsNote> {
  static const Duration _pause = Duration(milliseconds: 280);

  late final TextEditingController _text =
      TextEditingController(text: widget.initialText);
  Timer? _waiting;
  int _asking = 0;
  List<SupplierBoxProduct>? _found;
  late int _quantity = widget.initialQuantity;

  /// El que se está guardando.
  String? _saving;
  bool _failed = false;

  String get _query => _text.text.trim();

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void dispose() {
    _waiting?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _typed(String _) {
    _look();
    setState(() {});
  }

  /// Busca lo escrito al parar de escribir.
  void _look() {
    _waiting?.cancel();
    final asking = ++_asking;
    if (_query.length < 2) {
      _found = null;
      return;
    }
    _waiting = Timer(_pause, () async {
      var found = const <SupplierBoxProduct>[];
      try {
        found =
            await (widget.onSearch ?? SupplierBoxService().products)(_query);
      } catch (error) {
        // Lo que no se encontró se puede anotar igual.
        debugPrint('[JobParts] search: $error');
      }
      if (mounted && asking == _asking) setState(() => _found = found);
    });
  }

  Future<void> _save(String name, String? productId, double quantity) async {
    if (_saving != null) return;
    setState(() {
      _saving = productId ?? name;
      _failed = false;
    });
    try {
      await (widget.onSave ?? _create)(name, productId, quantity);
      await widget.onNoted();
    } catch (error) {
      debugPrint('[JobParts] note: $error');
      _failed = true;
    }
    if (mounted) setState(() => _saving = null);
  }

  Future<void> _create(String name, String? productId, double quantity) =>
      IntelligentPurchasingService().createNeed(
        originKind: 'mechanic_job',
        mechanicJobId: widget.jobId,
        jobBikeId: widget.jobBikeId,
        description: name,
        productId: productId,
        quantity: quantity,
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final side = _sideOf(widget.touch);
    final lines = widget.job?.lines ?? const <JobPartCandidate>[];
    final searching = _query.length >= 2;
    Widget title(String text) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 2),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        );
    final content = ListView(
      shrinkWrap: !widget.touch,
      padding: EdgeInsets.fromLTRB(side, 2, side, 16),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        VbSearchField(
          fieldKey: const ValueKey('job-part-search'),
          controller: _text,
          hint: 'Buscar en el catálogo',
          height: widget.touch ? VbSearchField.touchHeight : 40,
          onChanged: _typed,
          onClear: () {
            _text.clear();
            _typed('');
          },
        ),
        if (searching) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Cantidad',
                    style: TextStyle(fontSize: 14, color: scheme.onSurface),
                  ),
                ),
                StockStepper(
                  value: _quantity,
                  label: 'Cantidad',
                  touch: widget.touch,
                  onChanged: (value) =>
                      setState(() => _quantity = value.clamp(1, 50)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          if (_found == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Buscando…',
                style:
                    TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
              ),
            )
          else ...[
            for (final product in _found!.take(8))
              _Choice(
                key: ValueKey('job-part-choice-${product.id}'),
                name: product.name,
                imageUrl: product.imageUrl,
                detail: _inStock(product.stock),
                action: widget.actionLabel,
                busy: _saving == product.id,
                enabled: _saving == null,
                touch: widget.touch,
                onPressed: () =>
                    _save(product.name, product.id, _quantity.toDouble()),
              ),
            _Choice(
              key: const ValueKey('job-part-choice-words'),
              name: _query,
              detail: 'No está en el catálogo',
              action: widget.actionLabel,
              icon: Icons.edit_outlined,
              busy: _saving == _query,
              enabled: _saving == null,
              touch: widget.touch,
              onPressed: () => _save(_query, null, _quantity.toDouble()),
            ),
          ],
        ] else if (lines.isNotEmpty) ...[
          title('De este trabajo'),
          for (final line in lines)
            _Choice(
              key: ValueKey('job-part-choice-${line.productId}'),
              name: line.name,
              imageUrl: line.imageUrl,
              // El número que no calza: por eso hay que decirlo.
              detail: _inStock(line.stock),
              action: widget.actionLabel,
              busy: _saving == line.productId,
              enabled: _saving == null,
              touch: widget.touch,
              onPressed: () => _save(line.name, line.productId, line.quantity),
            ),
        ],
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                'No se guardó',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: roles.danger.accent,
                ),
              ),
            ),
          ),
      ],
    );
    final change = widget.onChangeStatus;
    return Column(
      mainAxisSize: widget.touch ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.touch)
          Expanded(child: content)
        else
          Flexible(child: content),
        if (change != null)
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            ),
            padding: EdgeInsets.symmetric(horizontal: side - 12, vertical: 4),
            alignment: Alignment.centerRight,
            child: VbButton(
              key: const ValueKey('job-parts-change-status'),
              label: widget.changeLabel,
              trailingIcon: Icons.chevron_right,
              variant: VbButtonVariant.text,
              onPressed: change,
            ),
          ),
      ],
    );
  }

  static String _inStock(int stock) =>
      stock > 0 ? 'El ERP tiene $stock' : 'No hay en el taller';
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.name,
    required this.detail,
    required this.action,
    required this.busy,
    required this.enabled,
    required this.touch,
    required this.onPressed,
    this.imageUrl,
    this.icon,
  });

  final String name;
  final String detail;
  final String action;
  final String? imageUrl;
  final IconData? icon;
  final bool busy;
  final bool enabled;
  final bool touch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          if (icon case final icon?)
            SizedBox.square(
              dimension: StockCountPhoto.size,
              child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
            )
          else
            ExcludeSemantics(child: StockCountPhoto(url: imageUrl)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stockProductName(name),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.28,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12.8,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: busy
                ? const Center(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : StockQuietButton(
                    label: action,
                    semanticLabel: '$action ${stockProductName(name)}',
                    touch: touch,
                    onPressed: enabled ? onPressed : null,
                  ),
          ),
        ],
      ),
    );
  }
}
