import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../models/quote_kind.dart';

/// Esencial, Recomendado y Completo, con lo que suma cada uno: lo que cambia es
/// cuánto se hace ahora. En el Diagnóstico rápido y en «Ajustar presupuesto»,
/// donde además se escribe el tope del cliente.
class QuoteKindBar extends StatelessWidget {
  const QuoteKindBar({
    super.key,
    required this.kinds,
    required this.selected,
    required this.onSelected,
    this.cap,
    this.onCap,
  });

  final List<QuoteKindTotal> kinds;
  final String? selected;
  final ValueChanged<String>? onSelected;

  /// Lo que puede gastar el cliente. Sin [onCap] no se pregunta.
  final double? cap;
  final ValueChanged<double?>? onCap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, kind) in kinds.indexed) ...[
              if (index > 0)
                VerticalDivider(width: 1, color: scheme.outlineVariant),
              Expanded(child: _cell(scheme, kind, kind.key == selected)),
            ],
            if (onCap case final onCap?) ...[
              VerticalDivider(width: 1, color: scheme.outlineVariant),
              Expanded(child: _CapCell(cap: cap, onChanged: onCap)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cell(ColorScheme scheme, QuoteKindTotal kind, bool chosen) {
    final amount =
        '${kind.about ? '≈ ' : ''}${VbMoneyText.formatClp(kind.total)}';
    final tap = onSelected == null ? null : () => onSelected!(kind.key);
    return Semantics(
      key: ValueKey('quote-kind-${kind.key}'),
      label: '${kind.label} · $amount',
      inMutuallyExclusiveGroup: true,
      selected: chosen,
      button: true,
      excludeSemantics: true,
      onTap: tap,
      child: Ink(
        color: chosen ? scheme.onSurface : null,
        child: InkWell(
          onTap: tap,
          child: _Pair(
            label: kind.label,
            chosen: chosen,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(amount,
                  maxLines: 1,
                  softWrap: false,
                  style: _amountStyle(scheme, chosen)),
            ),
          ),
        ),
      ),
    );
  }
}

TextStyle _amountStyle(ColorScheme scheme, bool chosen) => TextStyle(
    fontSize: 16,
    height: 1.2,
    letterSpacing: 0,
    fontWeight: FontWeight.w800,
    color: chosen ? scheme.surface : scheme.onSurface);

/// El nombre arriba y la cifra debajo.
class _Pair extends StatelessWidget {
  const _Pair({required this.label, required this.chosen, required this.child});

  final String label;
  final bool chosen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Cada renglón mide lo mismo en todas las casillas, también cuando el texto
    // no cabe y se achica: así las cifras quedan en una sola línea.
    Widget line(double size, Widget child) => SizedBox(
          height: MediaQuery.textScalerOf(context).scale(size) * 1.2,
          child: Center(child: child),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 58),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 9),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            line(
              13,
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color:
                            chosen ? scheme.surface : scheme.onSurfaceVariant)),
              ),
            ),
            const SizedBox(height: 3),
            line(16, child),
          ],
        ),
      ),
    );
  }
}

/// «Tope»: se escribe ahí mismo y el presupuesto se arma con cada cifra.
class _CapCell extends StatefulWidget {
  const _CapCell({required this.cap, required this.onChanged});

  final double? cap;
  final ValueChanged<double?> onChanged;

  @override
  State<_CapCell> createState() => _CapCellState();
}

class _CapCellState extends State<_CapCell> {
  late final _text = TextEditingController(
      text: widget.cap == null ? '' : VbMoneyText.formatClp(widget.cap!));
  final _focus = FocusNode();

  double? get _written {
    final digits = _text.text.replaceAll(RegExp(r'[^0-9]'), '');
    // Con menos de mil todavía está escribiendo.
    return digits.length < 4 ? null : double.parse(digits);
  }

  @override
  void didUpdateWidget(_CapCell old) {
    super.didUpdateWidget(old);
    // Eligió otro presupuesto o movió una línea: ya no es hasta ese monto.
    if (widget.cap == null && _written != null) {
      _text.clear();
      _focus.unfocus();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chosen = widget.cap != null;
    final style = _amountStyle(scheme, chosen);
    return Ink(
      color: chosen ? scheme.onSurface : null,
      child: InkWell(
        canRequestFocus: false,
        excludeFromSemantics: true,
        onTap: _focus.requestFocus,
        child: _Pair(
          label: 'Tope',
          chosen: chosen,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Va detrás y no como pista del campo: el campo alinea su texto
              // con la pista, y un ícono dejaba la cifra más abajo.
              ListenableBuilder(
                listenable: Listenable.merge([_text, _focus]),
                builder: (context, _) => _text.text.isEmpty && !_focus.hasFocus
                    ? Icon(Icons.edit_outlined, size: 18, color: scheme.primary)
                    : const SizedBox.shrink(),
              ),
              Semantics(
                label: 'Tope del cliente',
                child: TextField(
                  key: const ValueKey('quote-cap'),
                  controller: _text,
                  focusNode: _focus,
                  onChanged: (_) => widget.onChanged(_written),
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: const [
                    ClpAmountInputFormatter(),
                    _WithPeso(),
                  ],
                  textAlign: TextAlign.center,
                  style: style,
                  cursorColor: style.color,
                  decoration: const InputDecoration(
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    constraints: BoxConstraints(),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WithPeso extends TextInputFormatter {
  const _WithPeso();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.isEmpty) return newValue;
    final text = '\$${newValue.text}';
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
