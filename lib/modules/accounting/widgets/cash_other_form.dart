import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_count.dart';
import '../models/cash_count_copy.dart';
import 'cash_count_parts.dart';

/// Qué más pudo pasar con la plata de la caja.
enum CashOther {
  purchase('Compra chica', Icons.shopping_bag_outlined),
  wage('Sueldo o adelanto', Icons.person_outline),
  deposit('Se llevó al banco', Icons.account_balance_outlined),
  sale('Una venta sin anotar', Icons.point_of_sale_outlined),
  payment('Un cobro mal anotado', Icons.sell_outlined);

  const CashOther(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Las que sirven para el lado que falta, en dos columnas iguales.
class CashOtherTiles extends StatelessWidget {
  const CashOtherTiles({
    super.key,
    required this.options,
    required this.touch,
    required this.onPick,
  });

  final List<CashOther> options;
  final bool touch;
  final ValueChanged<CashOther> onPick;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // Con letra grande, una por línea: el texto no se corta.
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns = box.maxWidth / scale < 300 ? 1 : 2;
        final width = (box.maxWidth - _gap * (columns - 1)) / columns;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final option in options)
              SizedBox(width: width, child: _tile(context, option)),
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, CashOther option) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      key: ValueKey('cash-other-${option.name}'),
      onPressed: () => onPick(option),
      style: OutlinedButton.styleFrom(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outlineVariant),
        visualDensity: VisualDensity.standard,
        minimumSize: Size(0, touch ? 56 : 50),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: aiButtonText(context, 14, FontWeight.w600),
      ),
      child: Row(
        children: [
          Icon(option.icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(option.label, maxLines: 2)),
        ],
      ),
    );
  }
}

/// Lo mínimo para anotarla: cuánto, y qué o quién.
class CashOtherForm extends StatefulWidget {
  const CashOtherForm({
    super.key,
    required this.kind,
    required this.data,
    required this.difference,
    required this.payments,
    required this.touch,
    required this.now,
    required this.onAdd,
    required this.onClose,
  });

  final CashOther kind;
  final CashCountContext data;

  /// Lo que queda sin explicar: es el monto que se propone.
  final int difference;

  /// Los cobros que se pueden corregir hacia ese lado.
  final List<CashPayment> payments;
  final bool touch;
  final DateTime now;
  final ValueChanged<CashItem> onAdd;
  final VoidCallback onClose;

  @override
  State<CashOtherForm> createState() => _CashOtherFormState();
}

class _CashOtherFormState extends State<CashOtherForm> {
  final TextEditingController _what = TextEditingController();
  late int? _amount = widget.difference < 0 ? -widget.difference : null;
  CashPurchaseCategory _category = CashPurchaseCategory.other;
  CashWorker? _worker;
  String? _openPayment;
  bool _showsAll = false;

  static const int _firstPayments = 8;

  bool get _over => widget.difference > 0;

  @override
  void dispose() {
    _what.dispose();
    super.dispose();
  }

  bool get _ready => switch (widget.kind) {
        CashOther.purchase =>
          (_amount ?? 0) > 0 && _what.text.trim().isNotEmpty,
        CashOther.wage => (_amount ?? 0) > 0 && _worker != null,
        CashOther.deposit => (_amount ?? 0) > 0,
        _ => false,
      };

  void _add() {
    if (!_ready) return;
    final what = _what.text.trim();
    widget.onAdd(switch (widget.kind) {
      CashOther.wage => CashItem(
          key: 'wage:${const Uuid().v4()}',
          kind: CashItemKind.wage,
          amount: -_amount!,
          title: _worker!.name,
          employeeId: _worker!.id,
        ),
      CashOther.deposit => CashItem(
          key: 'deposit:${const Uuid().v4()}',
          kind: CashItemKind.deposit,
          amount: -_amount!,
          title: 'Para depositar',
          detail: what.isEmpty ? null : what,
        ),
      _ => CashItem(
          key: 'purchase:${const Uuid().v4()}',
          kind: CashItemKind.purchase,
          amount: -_amount!,
          title: what,
          category: _category,
        ),
    });
  }

  void _correct(CashPayment payment, {CashMethod? method}) {
    widget.onAdd(CashItem(
      key: 'payment:${payment.id}',
      kind: CashItemKind.saleMethod,
      amount: method == null ? payment.amount : -payment.amount,
      title: payment.title,
      detail: method?.name,
      paymentId: payment.id,
      methodId: method?.id,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final payments = widget.kind == CashOther.payment;
    return AISurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AISurface.inset, 4, 4, 0),
            child: Row(
              children: [
                Icon(widget.kind.icon,
                    size: 19, color: scheme.onSurfaceVariant),
                const SizedBox(width: 13),
                Expanded(
                  child: Text(
                    !payments
                        ? widget.kind.label
                        : _over
                            ? 'Cobro que fue en efectivo'
                            : 'Cobro que no fue en efectivo',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close, size: 19),
                ),
              ],
            ),
          ),
          if (payments)
            ..._payments(context)
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AISurface.inset, 8, AISurface.inset, AISurface.inset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _fields(context),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _fields(BuildContext context) {
    const gap = SizedBox(height: 18);
    final amount = CashAmountField(
      key: const ValueKey('cash-other-amount'),
      label: 'Cuánto',
      value: _amount,
      onChanged: (value) => setState(() => _amount = value),
      onSubmitted: _add,
    );
    Widget text(String label, {bool autofocus = false}) => TextField(
          key: const ValueKey('cash-other-what'),
          controller: _what,
          autofocus: autofocus,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            counterText: '',
          ),
        );
    return [
      ...switch (widget.kind) {
        CashOther.wage => [
            _Picks(children: [
              for (final worker in widget.data.workers)
                CashPick(
                  label: worker.name,
                  selected: _worker?.id == worker.id,
                  touch: widget.touch,
                  onPressed: () => setState(() => _worker = worker),
                ),
            ]),
            gap,
            amount,
          ],
        CashOther.deposit => [
            amount,
            gap,
            text('Quién se lo llevó'),
          ],
        _ => [
            text('Qué se compró', autofocus: true),
            gap,
            amount,
            gap,
            _Picks(children: [
              for (final category in CashPurchaseCategory.values)
                CashPick(
                  label: category.label,
                  selected: _category == category,
                  touch: widget.touch,
                  onPressed: () => setState(() => _category = category),
                ),
            ]),
          ],
      },
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: VbButton(
          key: const ValueKey('cash-other-add'),
          label: 'Agregar',
          variant: VbButtonVariant.secondary,
          expand: widget.touch,
          onPressed: _ready ? _add : null,
        ),
      ),
    ];
  }

  List<Widget> _payments(BuildContext context) {
    final all = widget.payments;
    final shown =
        _showsAll ? all : all.take(_firstPayments).toList(growable: false);
    return [
      for (final payment in shown) ...[
        const AISurfaceRule.inner(),
        CashRow(
          icon: Icons.receipt_long_outlined,
          touch: widget.touch,
          line: (
            title: payment.title,
            facts: [
              cashMoney(payment.amount),
              if (payment.method case final method?) method,
              if (cashWhen(day: payment.day, at: payment.at, now: widget.now)
                  case final moment?)
                moment,
              if (payment.detail case final detail?) detail,
            ],
          ),
          trailing: AIRowButton(
            key: ValueKey('cash-payment-${payment.id}'),
            label: _over ? 'En efectivo' : 'Cambiar',
            busy: false,
            touch: widget.touch,
            width: AIRowButton.columnWidth,
            semanticLabel:
                '${_over ? 'Fue en efectivo' : 'Cambiar el medio de pago'}: '
                '${payment.title}, ${cashMoney(payment.amount)}',
            onPressed: () => _over
                ? _correct(payment)
                : setState(() => _openPayment =
                    _openPayment == payment.id ? null : payment.id),
          ),
        ),
        if (_openPayment == payment.id && !_over)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset + 32, 0, AISurface.inset, 14),
            child: _Picks(children: [
              for (final method in widget.data.methods)
                CashPick(
                  key: ValueKey('cash-method-${method.code}'),
                  label: method.name,
                  selected: false,
                  touch: widget.touch,
                  semanticLabel: 'Fue con ${method.name}',
                  onPressed: () => _correct(payment, method: method),
                ),
            ]),
          ),
      ],
      if (shown.length < all.length) ...[
        const AISurfaceRule.inner(),
        TextButton(
          onPressed: () => setState(() => _showsAll = true),
          style: TextButton.styleFrom(
            minimumSize: Size(0, widget.touch ? 48 : 42),
            foregroundColor: Theme.of(context).colorScheme.onSurface,
            textStyle: aiButtonText(context, 13.5, FontWeight.w600),
          ),
          child: Text('Ver ${all.length - shown.length} más'),
        ),
      ] else
        const SizedBox(height: 4),
    ];
  }
}

class _Picks extends StatelessWidget {
  const _Picks({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 8, runSpacing: 8, children: children);
}

/// Algo de la lista que se anota al guardar: se quita igual de fácil.
class CashRemoveButton extends StatelessWidget {
  const CashRemoveButton({
    super.key,
    required this.title,
    required this.touch,
    required this.onPressed,
  });

  final String title;
  final bool touch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: touch ? 48 : 36,
        height: touch ? 48 : 36,
        child: IconButton(
          tooltip: 'Quitar: $title',
          padding: EdgeInsets.zero,
          onPressed: onPressed,
          icon: Icon(
            Icons.close,
            size: 18,
            color: VinabikeThemeRoles.of(context).faintForeground,
          ),
        ),
      );
}
