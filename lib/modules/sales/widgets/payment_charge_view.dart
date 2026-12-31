import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../shared/models/payment_method.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../../shared/widgets/payment_method_tile.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;

/// Cobrar una factura, con lo que se usa a la vista (dueño, 2026-12-29: «que
/// esté a la vista lo que precisamente tiene que estar a la vista»).
///
/// Medido en 90 días y 339 pagos: el medio cambia siempre, y casi todo lo demás
/// es igual (todo el saldo en 89 %, el mismo día en 92 %, el IVA lo decide el
/// medio, y nadie ha escrito una nota). Así que a la vista van el monto y los
/// medios; la fecha, el IVA y la referencia, en una línea que se abre.
///
/// **Ningún medio viene elegido.** Antes partía en efectivo, y tres de cada
/// cuatro pagos son con otro: olvidar cambiarlo deja la caja descuadrada.
///
/// Sólo dibuja: el estado, las reglas y el guardado son de `PaymentForm`.
class PaymentChargeView extends StatefulWidget {
  const PaymentChargeView({
    super.key,
    required this.balance,
    required this.total,
    required this.amount,
    required this.amountController,
    required this.methods,
    required this.method,
    required this.includesIva,
    required this.date,
    required this.referenceController,
    required this.isSaving,
    required this.onMethod,
    required this.onIva,
    required this.onDate,
    required this.onSubmit,
    this.note,
    this.isLoading = false,
  });

  final double balance;
  final double total;

  /// Lo escrito en el monto, en pesos enteros; `null` si no es un monto.
  final int? amount;
  final TextEditingController amountController;

  /// Vacío: el taller no tiene medios de pago configurados.
  final List<PaymentMethod> methods;
  final PaymentMethod? method;
  final bool includesIva;
  final DateTime date;
  final TextEditingController referenceController;

  /// De dónde salió un cobro que ya viene leído (el aviso del banco).
  final String? note;
  final bool isSaving;
  final bool isLoading;
  final ValueChanged<PaymentMethod> onMethod;
  final ValueChanged<bool> onIva;
  final VoidCallback onDate;
  final VoidCallback onSubmit;

  @override
  State<PaymentChargeView> createState() => _PaymentChargeViewState();
}

/// Los de siempre, en el orden en que se usan. El resto va en «Otro medio».
const _usual = ['card_debit', 'cash', 'transfer', 'card_credit'];

/// Los medios a la vista y los que esperan detrás de «Otro medio».
({List<PaymentMethod> shown, List<PaymentMethod> others}) chargeMethods(
    List<PaymentMethod> methods) {
  final shown = [
    for (final code in _usual) ...methods.where((m) => m.code == code).take(1),
  ];
  // Un taller con otros medios los ve todos, en su orden.
  if (shown.length < 2) {
    return (shown: methods.take(6).toList(), others: methods.skip(6).toList());
  }
  return (
    shown: shown,
    others: methods.where((m) => !shown.contains(m)).toList(),
  );
}

/// «Tarjeta de débito» → «Débito», como se dice en el mesón.
String chargeMethodName(PaymentMethod method) {
  final short = method.name
      .replaceFirst(RegExp(r'^Tarjeta de ', caseSensitive: false), '')
      .trim();
  if (short.isEmpty || short.contains('/')) return method.name;
  return short[0].toUpperCase() + short.substring(1);
}

class _PaymentChargeViewState extends State<PaymentChargeView> {
  bool _showsOthers = false;
  bool _showsDetails = false;
  bool _asksReference = false;

  int get _balance => widget.balance.round();

  bool get _needsReference => widget.method?.requiresReference == true;

  /// Lo que falta para poder cobrar; `null` si está todo.
  String? get _problem {
    final amount = widget.amount;
    if (amount == null || amount <= 0) return 'Falta el monto';
    if (amount > _balance) return 'Debe ${jobStepMoney(widget.balance)}';
    if (widget.method == null) return 'Falta el medio de pago';
    return null;
  }

  void _submit() {
    if (widget.isSaving || _problem != null) return;
    if (_needsReference && widget.referenceController.text.trim().isEmpty) {
      setState(() => _asksReference = true);
      return;
    }
    widget.onSubmit();
  }

  void _payAll() {
    final text = const ClpAmountInputFormatter()
        .formatEditUpdate(
            TextEditingValue.empty, TextEditingValue(text: '$_balance'))
        .text;
    widget.amountController.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  @override
  Widget build(BuildContext context) {
    final amount = widget.amount ?? 0;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _submit,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _submit,
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _amount(context),
          const SizedBox(height: 20),
          _methods(context),
          if (_needsReference) ...[
            const SizedBox(height: 16),
            _reference(context, label: 'N° de operación'),
          ],
          _details(context),
          const SizedBox(height: 16),
          VbButton(
            key: const ValueKey('payment-charge-submit'),
            label: amount > 0
                ? 'Cobrar ${jobStepMoney(amount.toDouble())}'
                : 'Cobrar',
            density: VbDensity.touch,
            expand: true,
            prominent: true,
            busy: widget.isSaving,
            onPressed: _problem == null ? _submit : null,
          ),
        ],
      ),
    );
  }

  // ───────────── El monto ─────────────

  Widget _amount(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final amount = widget.amount;
    final left = _balance - (amount ?? 0);
    final paidBefore = widget.total.round() - _balance;
    final big = theme.textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -.5,
        color: scheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
            paidBefore > 0
                ? 'Falta · abonó ${jobStepMoney(paidBefore.toDouble())} de ${jobStepMoney(widget.total)}'
                : 'Total',
            style: quiet),
        TextField(
          key: const ValueKey('payment-charge-amount'),
          controller: widget.amountController,
          keyboardType: TextInputType.number,
          inputFormatters: const [ClpAmountInputFormatter()],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          style: big,
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            prefixText: '\$',
            prefixStyle: big,
            semanticCounterText: 'Monto',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: scheme.primary, width: 2)),
          ),
        ),
        if (amount != null && left != 0)
          Row(children: [
            Expanded(
              child: Text(
                left > 0
                    ? 'Queda debiendo ${jobStepMoney(left.toDouble())}'
                    : 'Debe ${jobStepMoney(widget.balance)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: left > 0 ? roles.warning.onContainer : scheme.error),
              ),
            ),
            VbButton(
              label: 'Todo',
              variant: VbButtonVariant.text,
              onPressed: _payAll,
            ),
          ]),
      ],
    );
  }

  // ───────────── Cómo paga ─────────────

  Widget _methods(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (widget.isLoading) {
      return const SizedBox(
          height: 120, child: Center(child: CircularProgressIndicator()));
    }
    if (widget.methods.isEmpty) {
      return Text('No hay medios de pago configurados',
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error));
    }
    final (:shown, :others) = chargeMethods(widget.methods);
    // El elegido no se esconde aunque venga de «Otro medio».
    final open = _showsOthers || others.contains(widget.method);
    return LayoutBuilder(builder: (context, box) {
      const gap = 10.0;
      // Con menos, «Transferencia» no entra en cuatro.
      final columns = box.maxWidth >= 680 ? 4 : 2;
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: gap, runSpacing: gap, children: [
            for (final method in [...shown, if (open) ...others])
              SizedBox(
                width: width,
                child: PaymentMethodTile(
                  tapKey: ValueKey('payment-charge-method-${method.code}'),
                  method: method,
                  label: chargeMethodName(method),
                  isChosen: method.id == widget.method?.id,
                  onTap: widget.isSaving
                      ? null
                      : () {
                          setState(() => _asksReference = false);
                          widget.onMethod(method);
                        },
                ),
              ),
          ]),
          if (others.isNotEmpty && !open)
            InkWell(
              key: const ValueKey('payment-charge-others'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _showsOthers = true),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: Text('Otro medio',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.primary, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
        ],
      );
    });
  }

  Widget _reference(BuildContext context, {required String label}) => TextField(
        key: const ValueKey('payment-charge-reference'),
        controller: widget.referenceController,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          if (_asksReference) setState(() => _asksReference = false);
        },
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: label,
          errorText: _asksReference ? 'Falta el número' : null,
        ),
      );

  // ───────────── Lo que casi nunca cambia ─────────────

  static bool _isToday(DateTime day) {
    final now = DateTime.now();
    return day.year == now.year && day.month == now.month && day.day == now.day;
  }

  String get _day => _isToday(widget.date)
      ? 'Fecha de hoy'
      : 'Fecha ${DateFormat('d MMM', 'es').format(widget.date).replaceAll('.', '')}';

  String? get _iva {
    if (widget.method == null) return null;
    if (!widget.includesIva) return 'sin IVA';
    final amount = widget.amount ?? 0;
    return 'IVA ${jobStepMoney(amount - (amount / 1.19).roundToDouble())}';
  }

  Widget _details(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final said = [
      _day,
      if (_iva != null) _iva!,
      if (!_needsReference && widget.referenceController.text.trim().isNotEmpty)
        widget.referenceController.text.trim(),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _showsDetails,
          child: InkWell(
            key: const ValueKey('payment-charge-details'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _showsDetails = !_showsDetails),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(children: [
                Expanded(child: Text(said, style: quiet)),
                Icon(
                    _showsDetails
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: scheme.onSurfaceVariant),
              ]),
            ),
          ),
        ),
        if (_showsDetails) ...[
          Divider(height: 1, color: hair),
          InkWell(
            key: const ValueKey('payment-charge-date'),
            onTap: widget.isSaving ? null : widget.onDate,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(children: [
                Expanded(child: Text('Fecha', style: quiet)),
                Text(
                    _isToday(widget.date)
                        ? 'Hoy'
                        : DateFormat('EEEE d MMMM', 'es').format(widget.date),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
              ]),
            ),
          ),
          Divider(height: 1, color: hair),
          MergeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(children: [
                Expanded(child: Text('Lleva IVA', style: quiet)),
                Switch(
                  value: widget.includesIva,
                  onChanged: widget.isSaving ? null : widget.onIva,
                ),
              ]),
            ),
          ),
          if (!_needsReference) ...[
            Divider(height: 1, color: hair),
            const SizedBox(height: 12),
            _reference(context, label: 'Referencia'),
          ],
        ],
        if (widget.note?.trim().isNotEmpty == true) ...[
          const SizedBox(height: 8),
          Text(widget.note!.trim(), style: quiet),
        ],
      ],
    );
  }
}
