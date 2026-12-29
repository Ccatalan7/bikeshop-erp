import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/cash_count_copy.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../inventory/widgets/stock_count_parts.dart'
    show StockCountFact, StockCountFailure;
import '../models/supplier_box.dart';
import '../models/supplier_box_copy.dart';
import '../services/supplier_box_controller.dart';
import 'supplier_box_parts.dart';
import 'stock_cart_proposals.dart';

/// Llegó la caja (lienzo 5P3nShCQ9x4yBUCJeQ5afb, «Llegó la caja»).
///
/// El ERP ya sabe qué se pidió y cuánto se pagó: aquí se marca lo que sale de la
/// caja, se copia el número del papel y entra todo de una vez. En el escritorio
/// el papel va al lado de la lista; en el teléfono, debajo.
class SupplierBoxView extends StatefulWidget {
  const SupplierBoxView({
    super.key,
    required this.controller,
    required this.onSave,
    required this.onChoose,
    required this.onClose,
    required this.onPurchase,
    required this.onForm,
    required this.onNext,
    required this.onClaim,
    required this.onJob,
    this.header,
  });

  final SupplierBoxController controller;
  final VoidCallback onSave;

  /// Decir qué producto es una línea.
  final ValueChanged<SupplierBoxLine> onChoose;
  final VoidCallback onClose;

  /// Ver la compra en que quedó.
  final ValueChanged<String> onPurchase;

  /// Un pedido que llegó sin su detalle entra por el formulario.
  final VoidCallback onForm;
  final ValueChanged<SupplierBoxWaiting> onNext;

  /// Reclamar lo que cobraron y no venía.
  final VoidCallback onClaim;

  /// Un trabajo que esperaba algo de la caja.
  final ValueChanged<SupplierBoxJob> onJob;

  /// En el escritorio, el título con su flecha.
  final Widget? header;

  static const double paperWidth = 372;
  static const double wideMin = 700;
  static const double sideMin = 1000;

  @override
  State<SupplierBoxView> createState() => _SupplierBoxViewState();
}

class _SupplierBoxViewState extends State<SupplierBoxView> {
  SupplierBoxController get _controller => widget.controller;

  final ScrollController _scroll = ScrollController();
  final GlobalKey _paper = GlobalKey();
  final Map<String, FocusNode> _nodes = {};
  final Map<String, GlobalKey> _rows = {};
  SupplierBoxPending? _wasPending;
  bool _wasEntered = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(SupplierBoxView old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_changed);
    _controller.addListener(_changed);
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    for (final node in _nodes.values) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final entered = _controller.entered != null;
    if (entered && !_wasEntered && _scroll.hasClients) _scroll.jumpTo(0);
    _wasEntered = entered;
    final pending = _controller.pending;
    // Lo que falta puede haber quedado fuera de la vista.
    if (pending != null && pending != _wasPending) {
      final target = switch (_controller.pendingLine) {
        final line? => _keyOf(line),
        null => _paper,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(target));
    }
    _wasPending = pending;
    setState(() {});
  }

  void _show(GlobalKey target) {
    final context = target.currentContext;
    if (!mounted || context == null) return;
    unawaited(Scrollable.ensureVisible(
      context,
      alignment: 0.3,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    ));
  }

  GlobalKey _keyOf(SupplierBoxLine line) =>
      _rows.putIfAbsent(line.id, GlobalKey.new);

  FocusNode _nodeOf(SupplierBoxLine line) => _nodes.putIfAbsent(
      line.id, () => FocusNode(debugLabel: 'box-${line.id}'));

  void _move(SupplierBoxLine from, int by) {
    final lines = _controller.lines;
    final to = lines.indexWhere((line) => line.id == from.id) + by;
    if (to < 0) return;
    if (to >= lines.length) return _nodeOf(from).unfocus();
    _nodeOf(lines[to]).requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final purchase =
        _controller.entered?.purchaseId ?? _controller.box?.purchaseId;
    return ChangeMarksScope(
      // Quién la ingresó: se pregunta sólo de la que ya entró.
      kind: ChangeKind.order,
      ids: [if (purchase != null) _controller.box?.id ?? ''],
      version: purchase,
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= SupplierBoxView.wideMin;
            final side = wide ? 24.0 : 12.0;
            return Column(
              children: [
                if (widget.header case final header?)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: header,
                  ),
                Expanded(
                  child: _body(
                    context,
                    wide: wide,
                    beside: box.maxWidth >= SupplierBoxView.sideMin,
                    side: side,
                  ),
                ),
                if (!wide && _controller.box != null)
                  _Bar(child: _actions(context, wide: false)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context, {
    required bool wide,
    required bool beside,
    required double side,
  }) {
    final box = _controller.box;
    if (box == null) return _waiting(context);
    final top = widget.header == null ? 10.0 : 0.0;
    Widget page(List<Widget> children) => ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(side, top, side, wide ? 32 : 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ],
        );
    final entered = _controller.entered;
    if (entered != null) {
      return page([
        const SizedBox(height: 4),
        ..._result(entered, touch: !wide),
        if (wide) _actions(context, wide: true),
      ]);
    }
    if (!box.isReady || box.isClosed || box.purchaseId != null) {
      return page([
        const SizedBox(height: 4),
        _State(box: box, now: _controller.now),
        if (wide) _actions(context, wide: true),
      ]);
    }
    if (!beside) {
      return page([
        ..._lines(box, touch: !wide),
        ..._document(),
        if (wide) _actions(context, wide: true),
      ]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: page(_lines(box, touch: false))),
        // El papel sigue a la vista mientras se baja por la lista.
        SizedBox(
          width: SupplierBoxView.paperWidth + side,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(0, top, side, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [..._document(), _actions(context, wide: true)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _waiting(BuildContext context) {
    if (_controller.error == null) {
      return const Center(child: BrandedLoading(size: 96));
    }
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off_outlined,
              size: 30, color: scheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(
            'No cargó',
            style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          VbButton(
            label: 'Reintentar',
            variant: VbButtonVariant.secondary,
            onPressed: () => unawaited(_controller.retry()),
          ),
        ],
      ),
    );
  }

  List<Widget> _lines(SupplierBox box, {required bool touch}) {
    final lines = box.lines;
    final units = lines.fold(0, (sum, line) => sum + line.quantity);
    return [
      if (box.owedPieces case final owed when owed.isNotEmpty) ...[
        AISurfaceTitle(
          title: 'Pendiente de antes',
          trailing: '${owed.length}',
        ),
        AISurface.rows(children: [
          for (final (index, due) in owed.indexed) ...[
            if (index > 0) const AISurfaceRule.inner(),
            SupplierBoxDueRow(
              key: ValueKey('box-owed-${due.id}'),
              due: due,
              now: _controller.now.toUtc(),
              touch: touch,
            ),
          ],
        ]),
      ],
      AISurfaceTitle(
        title: [
          supplierBoxOrdered(box, now: _controller.now),
          if (supplierBoxArrives(
            on: box.arrivesOn,
            lateDays: box.lateDays,
            now: _controller.now,
          )
              case final arrives?)
            arrives,
        ].join(' · '),
        trailing: supplierBoxUnits(units),
      ),
      StockCartProposals.box(
        supplierId: box.supplierId,
        reference: box.ref,
        entries: lines.map((l) => (
              line: l.id,
              code: l.code,
              product: _controller.productOf(l)?.id,
            )),
      ),
      AISurface.rows(children: [
        for (final (index, line) in lines.indexed) ...[
          if (index > 0) const AISurfaceRule(),
          KeyedSubtree(
            key: _keyOf(line),
            child: SupplierBoxRow(
              key: ValueKey('box-line-${line.id}'),
              line: line,
              controller: _controller,
              touch: touch,
              focusNode: _nodeOf(line),
              last: index == lines.length - 1,
              onChoose: () => widget.onChoose(line),
              onNext: () => _move(line, 1),
              onPrevious: () => _move(line, -1),
            ),
          ),
        ],
      ]),
      if (box.unbilled case final unbilled when unbilled.isNotEmpty) ...[
        AISurfaceTitle(
          title: 'No facturado',
          trailing: supplierBoxUnits(
              unbilled.fold(0, (sum, item) => sum + item.quantity)),
        ),
        AISurface.rows(children: [
          for (final (index, item) in unbilled.indexed) ...[
            if (index > 0) const AISurfaceRule.inner(),
            SupplierBoxUnbilledRow(item: item),
          ],
        ]),
      ],
    ];
  }

  List<Widget> _document() => [
        AISurfaceTitle(
          title: _controller.box?.isOnline == true
              ? 'La compra'
              : 'Lo que dice el papel',
        ),
        SupplierBoxPaperCard(
          key: _paper,
          controller: _controller,
          onDone: () => FocusScope.of(context).unfocus(),
        ),
      ];

  // ── Lo que dejó ───────────────────────────────────────────────────────────

  List<Widget> _result(SupplierBoxEntered entered, {required bool touch}) => [
        SupplierBoxEnteredCard(
          entered: entered,
          online: _controller.box?.isOnline == true,
          orderId: _controller.box?.id,
        ),
        if (_controller.jobs case final jobs when jobs.isNotEmpty) ...[
          AISurfaceTitle(title: 'Esperaban esto', trailing: '${jobs.length}'),
          AISurface.rows(children: [
            for (final (index, job) in jobs.indexed) ...[
              if (index > 0) const AISurfaceRule.inner(),
              SupplierBoxJobRow(
                job: job,
                touch: touch,
                onOpen: () => widget.onJob(job),
              ),
            ],
          ]),
        ],
        if (entered.products.isNotEmpty) ...[
          AISurfaceTitle(
            title: 'Ahora hay',
            trailing: '${entered.products.length}',
          ),
          AISurface.rows(children: [
            for (final (index, product) in entered.products.indexed) ...[
              if (index > 0) const AISurfaceRule(),
              SupplierBoxStockRow(product: product),
            ],
          ]),
        ],
        if (entered.missing > 0) ...[
          const SizedBox(height: 14),
          AISurface.rows(children: [
            StockCountFact(
              icon: Icons.report_gmailerrorred_outlined,
              title: 'Cobradas que no venían',
              count: entered.missing,
            ),
            if (_controller.box?.chatId != null) ...[
              const AISurfaceRule.inner(indent: 32),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(
                    left: AISurface.inset + 32 - AILink.padding,
                  ),
                  child: AILink(
                    key: const ValueKey('box-claim'),
                    label: 'Escribirle a ${_controller.box!.supplier}',
                    touch: true,
                    onPressed: widget.onClaim,
                  ),
                ),
              ),
            ],
          ]),
        ],
      ];

  // ── Los botones ───────────────────────────────────────────────────────────

  /// En el teléfono van al pie; en el escritorio, debajo del papel.
  Widget _actions(BuildContext context, {required bool wide}) {
    final controller = _controller;
    final box = controller.box!;
    final entered = controller.entered;
    final purchase = entered?.purchaseId ?? box.purchaseId;
    final Widget buttons;
    if (purchase != null || box.isClosed) {
      final next = (entered?.waiting ?? box.waiting).firstOrNull;
      buttons = _pair(
        wide: wide,
        main: next != null
            ? VbButton(
                key: const ValueKey('box-next'),
                label: 'Seguir · Caja de ${next.supplier}',
                expand: !wide,
                onPressed: () => widget.onNext(next),
              )
            : VbButton(
                key: const ValueKey('box-done'),
                label: 'Listo',
                expand: !wide,
                onPressed: widget.onClose,
              ),
        others: [
          if (purchase != null)
            AILink(
              key: const ValueKey('box-purchase'),
              label: 'Ver la compra',
              touch: !wide,
              onPressed: () => widget.onPurchase(purchase),
            ),
          if (next != null)
            AILink(
              key: const ValueKey('box-done'),
              label: 'Listo',
              touch: !wide,
              onPressed: widget.onClose,
            ),
        ],
      );
    } else if (!box.isReady) {
      buttons = _pair(
        wide: wide,
        main: VbButton(
          key: const ValueKey('box-form'),
          label: 'Ingresar con la factura',
          expand: !wide,
          onPressed: widget.onForm,
        ),
      );
    } else if (controller.pending == SupplierBoxPending.unmarked) {
      final left = controller.unmarked.length;
      buttons = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              left == 1 ? '1 sin marcar' : '$left sin marcar',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: VinabikeThemeRoles.of(context).warning.onContainer,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: VbButton(
                  key: const ValueKey('box-rest-missing'),
                  label: left == 1 ? 'No venía' : 'No venían',
                  variant: VbButtonVariant.secondary,
                  expand: true,
                  onPressed: () => controller.markRest(came: false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: VbButton(
                  key: const ValueKey('box-rest-came'),
                  label: left == 1 ? 'Venía' : 'Venían',
                  expand: true,
                  onPressed: () => controller.markRest(came: true),
                ),
              ),
            ],
          ),
        ],
      );
    } else {
      final choosing = controller.pending == SupplierBoxPending.product;
      final without = controller.lines.where(controller.needsProduct).length;
      buttons = VbButton(
        key: const ValueKey('box-save'),
        label: controller.isSaving
            ? 'Ingresando'
            : choosing
                ? 'Elegir producto · $without'
                : controller.pending == SupplierBoxPending.paper
                    ? 'Ingresar igual'
                    : 'Ingresar',
        busy: controller.isSaving,
        expand: true,
        onPressed: choosing
            ? () => widget.onChoose(controller.pendingLine!)
            : controller.canSave
                ? widget.onSave
                : null,
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: wide ? 16 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Un aviso flotante taparía el botón para reintentar.
          if (controller.saveError case final error?)
            StockCountFailure(
              message: supplierBoxFailure(error, supplier: box.supplier),
            ),
          buttons,
        ],
      ),
    );
  }

  Widget _pair({
    required bool wide,
    required Widget main,
    List<Widget> others = const [],
  }) =>
      Wrap(
        alignment: wide ? WrapAlignment.end : WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 2,
        children: wide
            ? [...others, main]
            : [SizedBox(width: double.infinity, child: main), ...others],
      );
}

/// Un pedido que no se revisa aquí: ya entró, se cerró o llegó sin su detalle.
class _State extends StatelessWidget {
  const _State({required this.box, required this.now});

  final SupplierBox box;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, title) = box.purchaseId != null
        ? (Icons.check, 'Ya está ingresada')
        : box.isClosed
            ? (Icons.block, 'Pedido cerrado')
            : (Icons.receipt_long_outlined, 'Sin el detalle del pedido');
    return AISurface(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
      child: Row(
        children: [
          Icon(icon, size: 24, color: scheme.onSurfaceVariant),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    supplierBoxOrdered(box, now: now),
                    if (box.total case final total? when total > 0)
                      cashMoney(total),
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ChangeMark(recordId: box.id, slot: 'received'),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
            top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: child,
          ),
        ),
      );
}
