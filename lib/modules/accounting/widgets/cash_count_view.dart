import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_count.dart';
import '../models/cash_count_copy.dart';
import '../services/cash_count_controller.dart';
import 'cash_count_parts.dart';
import 'cash_other_form.dart';

/// Contar la caja y explicar lo que falta (lienzo 5P3nShCQ9x4yBUCJeQ5afb,
/// «Contar la caja»).
///
/// Primero se cuenta sin ver cuánto debería haber: una cifra a la vista
/// empuja a contar hasta llegar a ella. Con «Listo» sale la diferencia y lo que
/// parece faltar por anotar. Nada detiene: se guarda aunque no cuadre.
class CashCountView extends StatefulWidget {
  const CashCountView({
    super.key,
    required this.controller,
    required this.onSave,
    required this.onSell,
    required this.onOpenRoute,
    this.header,
    this.clock = DateTime.now,
  });

  final CashCountController controller;
  final VoidCallback onSave;

  /// Una venta que nadie anotó: se hace en la venta rápida.
  final VoidCallback onSell;

  /// El documento de una entrada o salida, o el cobro que falta.
  final ValueChanged<String> onOpenRoute;

  /// En el escritorio, el título con su flecha.
  final Widget? header;
  final DateTime Function() clock;

  static const String title = 'Contar la caja';

  /// Desde aquí lo contado y la diferencia van uno al lado del otro.
  static const double wideMin = 860;

  @override
  State<CashCountView> createState() => _CashCountViewState();
}

class _CashCountViewState extends State<CashCountView> {
  CashCountController get _controller => widget.controller;

  final List<FocusNode> _nodes = [
    for (final piece in cashPieces) FocusNode(debugLabel: 'cash-$piece'),
  ];
  late final TextEditingController _note =
      TextEditingController(text: _controller.note);

  CashOther? _other;
  bool _showsMoves = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    for (final node in _nodes) {
      node.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // La nota de un borrador llega con la primera lectura.
    if (_note.text.isEmpty || _controller.note.isEmpty) {
      if (_note.text != _controller.note) _note.text = _controller.note;
    }
    setState(() {
      if (!_controller.isExplaining) _other = null;
    });
  }

  DateTime get _now => widget.clock().toUtc();

  @override
  Widget build(BuildContext context) {
    final data = _controller.data;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: data == null
          ? _waiting(context)
          : LayoutBuilder(
              builder: (context, box) => box.maxWidth >= CashCountView.wideMin
                  ? _wide(context, data)
                  : _narrow(context, data),
            ),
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
            onPressed: () => unawaited(_controller.load()),
          ),
        ],
      ),
    );
  }

  Widget _wide(BuildContext context, CashCountContext data) {
    final explaining = _controller.isExplaining;
    return ListView(
      key: const PageStorageKey('cash-count'),
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 40),
      children: [
        if (widget.header case final header?) header,
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _pieces(context, data, touch: false)),
                const SizedBox(width: 28),
                Expanded(
                  child: explaining
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ..._explain(context, data, touch: false),
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                _saveButton(touch: false),
                                const SizedBox(width: 16),
                                Expanded(child: _left(context)),
                              ],
                            ),
                          ],
                        )
                      : _totalCard(context, data),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _narrow(BuildContext context, CashCountContext data) {
    final explaining = _controller.isExplaining;
    final left = explaining ? _left(context) : null;
    return Column(
      children: [
        // En el escritorio con un panel abierto al lado.
        if (widget.header case final header?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: header,
          ),
        Expanded(
          child: ListView(
            key: PageStorageKey('cash-count-$explaining'),
            padding:
                EdgeInsets.fromLTRB(12, widget.header == null ? 12 : 2, 12, 20),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: explaining
                ? _explain(context, data, touch: true)
                : [_pieces(context, data, touch: true)],
          ),
        ),
        _Bar(
          child: explaining
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (left != null &&
                        _controller.state != CashState.even) ...[
                      left,
                      const SizedBox(height: 10),
                    ],
                    _saveButton(touch: true),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_controller.isTotalOnly) ...[
                      _Total(amount: _controller.counted),
                      const SizedBox(height: 10),
                    ],
                    _doneButton(touch: true),
                  ],
                ),
        ),
      ],
    );
  }

  // ── Lo que se cuenta ──────────────────────────────────────────────────────

  Widget _pieces(
    BuildContext context,
    CashCountContext data, {
    required bool touch,
  }) {
    final link = AILink(
      key: const ValueKey('cash-mode'),
      label: _controller.isTotalOnly
          ? 'Contar por billete'
          : 'Escribir sólo el total',
      touch: touch,
      onPressed: () => _controller.isTotalOnly = !_controller.isTotalOnly,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data.replaces != null && data.last != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              'Corrige el de las ${cashClock(data.last!.at)}, '
              '${cashMoney(data.last!.counted)}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_controller.isTotalOnly)
          AISurface(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: CashAmountField(
              key: const ValueKey('cash-total'),
              label: 'Contado',
              value: _controller.typedTotal,
              large: true,
              autofocus: true,
              onChanged: _controller.setTotal,
              onSubmitted: _controller.finish,
            ),
          )
        else
          AISurface.rows(
            children: [
              for (final (index, piece) in cashPieces.indexed) ...[
                if (index > 0) const AISurfaceRule(),
                CashPieceRow(
                  piece: piece,
                  count: _controller.piecesOf(piece),
                  touch: touch,
                  focusNode: _nodes[index],
                  last: index == cashPieces.length - 1,
                  autofocus: !touch && index == 0 && _controller.counted == 0,
                  onChanged: (count) => _controller.setPieces(piece, count),
                  onSubmitted: () => index == cashPieces.length - 1
                      ? _controller.finish()
                      : _nodes[index + 1].requestFocus(),
                ),
              ],
            ],
          ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: link),
            if (_controller.canClear)
              AILink(
                key: const ValueKey('cash-clear'),
                label: 'Limpiar',
                touch: touch,
                onPressed: _controller.clear,
              ),
          ],
        ),
      ],
    );
  }

  Widget _totalCard(BuildContext context, CashCountContext data) => AISurface(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Total(amount: _controller.counted),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: _doneButton(touch: false),
            ),
          ],
        ),
      );

  Widget _doneButton({required bool touch}) => VbButton(
        key: const ValueKey('cash-done'),
        label: 'Listo',
        expand: touch,
        onPressed: _controller.canFinish ? _finish : null,
      );

  void _finish() {
    FocusManager.instance.primaryFocus?.unfocus();
    _controller.finish();
  }

  // ── La diferencia ─────────────────────────────────────────────────────────

  List<Widget> _explain(
    BuildContext context,
    CashCountContext data, {
    required bool touch,
  }) {
    final hints = _controller.hints;
    final others = _controller.otherItems;
    final even = _controller.state == CashState.even;
    final options = _options(data);
    final waiting = hints.any((hint) => !_controller.hasItem(hint.key));
    return [
      CashResultCard(
        difference: _controller.difference,
        counted: _controller.counted,
        expected: _controller.expected,
        onRecount: touch ? _controller.recount : null,
      ),
      if (hints.isNotEmpty) ...[
        AISurfaceTitle(title: waiting ? 'Sin anotar' : 'Lo que faltaba anotar'),
        AISurface.rows(children: [
          for (final (index, hint) in hints.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            _hint(hint, touch: touch),
          ],
        ]),
      ],
      if (others.isNotEmpty) ...[
        const AISurfaceTitle(title: 'Se anota al guardar'),
        AISurface.rows(children: [
          for (final (index, item) in others.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            CashRow(
              icon: _iconOf(item.kind),
              line: cashItemLine(item),
              touch: touch,
              trailing: CashRemoveButton(
                title: item.title,
                touch: touch,
                onPressed: () => _controller.remove(item.key),
              ),
            ),
          ],
        ]),
      ],
      if (_other case final other?) ...[
        const SizedBox(height: 20),
        CashOtherForm(
          key: ValueKey('cash-form-${other.name}'),
          kind: other,
          data: data,
          difference: _controller.difference,
          payments: _controller.correctable,
          touch: touch,
          now: _now,
          onAdd: (item) {
            setState(() => _other = null);
            _controller.add(item);
          },
          onClose: () => setState(() => _other = null),
        ),
      ] else if (!even && options.isNotEmpty) ...[
        const AISurfaceTitle(title: 'Otra cosa'),
        CashOtherTiles(
          options: options,
          touch: touch,
          onPick: (option) => option == CashOther.sale
              ? widget.onSell()
              : setState(() => _other = option),
        ),
      ],
      if (!even) ...[
        const SizedBox(height: 18),
        TextField(
          key: const ValueKey('cash-note'),
          controller: _note,
          maxLength: 300,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (text) => _controller.note = text,
          decoration: const InputDecoration(
            labelText: 'Nota',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            counterText: '',
          ),
        ),
      ],
      if (data.movements.isNotEmpty || data.earlier != 0) ...[
        const SizedBox(height: 18),
        AISurface.rows(children: [_moves(context, data, touch: touch)]),
      ],
    ];
  }

  List<CashOther> _options(CashCountContext data) {
    final corrects = _controller.correctable.isNotEmpty;
    return switch (_controller.state) {
      CashState.even => const [],
      CashState.short => [
          CashOther.purchase,
          if (data.canPayWages && data.workers.isNotEmpty) CashOther.wage,
          CashOther.deposit,
          if (corrects) CashOther.payment,
        ],
      CashState.over => [
          CashOther.sale,
          if (corrects) CashOther.payment,
        ],
    };
  }

  Widget _hint(CashHint hint, {required bool touch}) {
    final line = cashHintLine(hint, now: _now);
    final action = cashHintAction(hint);
    final here = _controller.itemOf(hint) != null;
    return CashRow(
      icon: switch (hint.kind) {
        CashHintKind.freight => Icons.inventory_2_outlined,
        CashHintKind.saleTransferred => Icons.account_balance_outlined,
        CashHintKind.owes => Icons.pedal_bike_outlined,
      },
      line: line,
      touch: touch,
      trailing: _controller.hasItem(hint.key)
          ? CashDoneButton(
              key: ValueKey('cash-hint-${hint.key}'),
              label:
                  hint.kind == CashHintKind.freight ? 'Anotado' : 'Corregido',
              semanticLabel: 'Quitar: ${line.title}',
              touch: touch,
              onPressed: () => _controller.toggleHint(hint),
            )
          : AIRowButton(
              key: ValueKey('cash-hint-${hint.key}'),
              label: action,
              busy: false,
              touch: touch,
              width: AIRowButton.columnWidth,
              semanticLabel: '$action: ${line.title}',
              onPressed: () => here
                  ? _controller.toggleHint(hint)
                  : widget.onOpenRoute(
                      '/sales/invoices/${hint.invoiceId}/payment?method=cash'),
            ),
    );
  }

  Widget _moves(
    BuildContext context,
    CashCountContext data, {
    required bool touch,
  }) {
    final moves = data.movements;
    return CashDisclosure(
      key: const ValueKey('cash-moves'),
      icon: Icons.history,
      title: data.since == null
          ? 'Anotado estos días'
          : 'Anotado desde ${cashSinceDay(data.since!, now: _now)}',
      trailing: moves.isEmpty ? null : '${moves.length}',
      open: _showsMoves,
      onToggle: () => setState(() => _showsMoves = !_showsMoves),
      children: [
        for (final move in moves)
          CashRow(
            icon: switch (move.kind) {
              'sale' => Icons.receipt_long_outlined,
              'expense' => Icons.shopping_bag_outlined,
              'wage' => Icons.person_outline,
              'deposit' => Icons.account_balance_outlined,
              'purchase' => Icons.local_shipping_outlined,
              _ => Icons.swap_horiz,
            },
            touch: touch,
            line: (
              title: move.title,
              facts: [
                cashSigned(move.amount),
                if (cashWhen(day: move.day, at: move.at, now: _now)
                    case final moment?)
                  moment,
                if (move.detail case final detail?) detail,
              ],
            ),
            onTap: switch (move) {
              CashMovement(:final invoiceId?) => () =>
                  widget.onOpenRoute('/sales/invoices/$invoiceId'),
              CashMovement(:final expenseId?) => () =>
                  widget.onOpenRoute('/accounting/expenses/$expenseId'),
              _ => null,
            },
          ),
        if (data.earlier != 0)
          CashRow(
            icon: Icons.edit_outlined,
            touch: touch,
            line: (
              title: 'Cambios en lo de antes',
              facts: [cashSigned(data.earlier)],
            ),
          ),
      ],
    );
  }

  IconData _iconOf(CashItemKind kind) => switch (kind) {
        CashItemKind.freight => Icons.inventory_2_outlined,
        CashItemKind.saleMethod => Icons.sell_outlined,
        CashItemKind.purchase => Icons.shopping_bag_outlined,
        CashItemKind.wage => Icons.person_outline,
        CashItemKind.deposit => Icons.account_balance_outlined,
      };

  Widget _saveButton({required bool touch}) => VbButton(
        key: const ValueKey('cash-save'),
        label: 'Guardar',
        expand: touch,
        busy: _controller.isSaving,
        onPressed: widget.onSave,
      );

  /// Cuánto queda sin explicar. No detiene: se guarda igual.
  Widget _left(BuildContext context) {
    final left = _controller.difference;
    final text = switch (_controller.state) {
      CashState.even => '',
      CashState.short => 'Quedan ${cashMoney(-left)} sin explicar',
      CashState.over => 'Sobran ${cashMoney(left)} sin explicar',
    };
    return Text(
      text,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.amount});

  final int amount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            'Contado',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                cashMoney(amount),
                style: TextStyle(
                  fontSize: 33,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.1,
                  color: scheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lo que se aprieta, siempre a mano abajo en el teléfono.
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
