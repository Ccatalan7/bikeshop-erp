import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../models/stock_need.dart';

// Las piezas chicas de «Lo que no puede faltar»: la barra de cuánto alcanza,
// la cantidad que va en el pedido, el más y menos, y lo que se vio en el
// estante. Las usan la página y «Hoy».

/// La cifra de una columna.
TextStyle stockCell(
  BuildContext context, {
  required Color color,
  FontWeight weight = FontWeight.w500,
}) =>
    TextStyle(
      fontSize: 14,
      fontWeight: weight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// La tinta de lo que ya no queda, legible en claro y en oscuro.
Color stockUrgentInk(BuildContext context) {
  final warning = VinabikeThemeRoles.of(context).warning;
  return Theme.of(context).brightness == Brightness.dark
      ? warning.accent
      : warning.onContainer;
}

/// La tinta de lo que conviene: verde y legible en los dos temas.
Color stockGoodInk(BuildContext context) {
  final success = VinabikeThemeRoles.of(context).success;
  return Theme.of(context).brightness == Brightness.dark
      ? success.accent
      : success.onContainer;
}

/// Para cuánto alcanza: lo que hay y, más claro, lo que viene. La raya marca
/// cuándo hay que pedir.
class StockGauge extends StatelessWidget {
  const StockGauge({
    super.key,
    required this.need,
    this.width = 92,
    this.extra = 0,
    this.over = false,
  });

  final StockNeed need;
  final double width;
  final int extra;
  final bool over;

  /// La barra llena son cuatro meses.
  static const double _full = 4;

  /// Cinco semanas: bajo esto se pide (`stock_needs_now_internal`).
  static const double _reorder = 1.25;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final rate = need.perMonth <= 0 ? 0.1 : need.perMonth;
    final have = (need.have + need.onSite) / rate;
    final coming = (need.coming + extra) / rate;
    final short = need.perMonth > 0 && have + coming < _reorder;
    final ink = short || over ? roles.warning.accent : scheme.primary;
    return SizedBox(
      width: width,
      height: 16,
      child: CustomPaint(
        painter: _GaugePainter(
          have: (have / _full).clamp(0, 1),
          coming: (coming / _full).clamp(0, 1),
          mark: _reorder / _full,
          track: scheme.surfaceContainerHighest,
          ink: ink,
          comingInk: Color.lerp(scheme.surface, ink, 0.42)!,
          markInk: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({
    required this.have,
    required this.coming,
    required this.mark,
    required this.track,
    required this.ink,
    required this.comingInk,
    required this.markInk,
  });

  final double have;
  final double coming;
  final double mark;
  final Color track;
  final Color ink;
  final Color comingInk;
  final Color markInk;

  @override
  void paint(Canvas canvas, Size size) {
    const bar = 8.0;
    final top = (size.height - bar) / 2;
    final rail = RRect.fromLTRBR(
      0,
      top,
      size.width,
      top + bar,
      const Radius.circular(bar / 2),
    );
    canvas
      ..drawRRect(rail, Paint()..color = track)
      ..save()
      ..clipRRect(rail);
    final end = size.width * have;
    canvas
      ..drawRect(
        Rect.fromLTWH(end, top, size.width * coming, bar),
        Paint()..color = comingInk,
      )
      ..drawRect(Rect.fromLTWH(0, top, end, bar), Paint()..color = ink)
      ..restore()
      ..drawRect(
        Rect.fromLTWH(size.width * mark - 0.75, top - 3, 1.5, bar + 6),
        Paint()..color = markInk,
      );
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.have != have ||
      old.coming != coming ||
      old.track != track ||
      old.ink != ink ||
      old.comingInk != comingInk ||
      old.markInk != markInk;
}

/// Cuánto va en el pedido. Lleno, va; con «+», se puede sumar.
class StockOrderPill extends StatelessWidget {
  const StockOrderPill({
    super.key,
    required this.quantity,
    required this.selected,
    required this.label,
    required this.onPressed,
    this.touch = false,
  });

  final int quantity;
  final bool selected;

  /// De qué, para quien no ve la pantalla.
  final String label;
  final VoidCallback onPressed;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(touch ? 11 : 8);
    return Semantics(
      button: true,
      toggled: selected,
      label: selected
          ? 'Pedir $quantity de $label'
          : 'Sumar $quantity de $label al pedido',
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: selected ? scheme.onSurface : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: touch ? 52 : 40,
              minHeight: touch ? 48 : 30,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  selected ? '$quantity' : '+$quantity',
                  style: TextStyle(
                    fontSize: touch ? 15 : 13.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? scheme.surface : scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Menos, la cantidad y más.
class StockStepper extends StatefulWidget {
  const StockStepper({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.empty,
    this.stepSize = 1,
    this.least = 0,
    this.limit,
    this.touch = false,
    this.face,
    this.spoken,
    this.removes = false,
    this.valueWidth,
  });

  final int value;

  /// Bajar del último saca la línea: el menos pasa a ser un tarro de basura.
  final bool removes;

  /// Lo que ocupa la cifra, donde hay lugar.
  final double? valueWidth;

  /// De a cuántas: las de un paquete. Con 7 y paquetes de 4, más son 8 y
  /// menos son 4.
  final int stepSize;

  /// Hasta dónde baja.
  final int least;
  final int? limit;

  /// Lo que se ve en vez de la cifra, y cómo se lee: una nota va de a media y
  /// con su estrella. No se escribe, se elige.
  final Widget? face;
  final String? spoken;

  /// De qué, para quien no ve la pantalla.
  final String label;

  /// Qué se lee cuando es cero.
  final String? empty;
  final ValueChanged<int>? onChanged;
  final bool touch;

  /// Lo que ocupa con una o dos cifras, para que lo de al lado parta de la misma
  /// línea.
  static double widthOf({required bool touch}) => touch ? 144 : 82;

  @override
  State<StockStepper> createState() => _StockStepperState();
}

class _StockStepperState extends State<StockStepper> {
  final _text = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: _key)..addListener(_left);
  bool _typing = false;

  @override
  void dispose() {
    _focus
      ..removeListener(_left)
      ..dispose();
    _text.dispose();
    super.dispose();
  }

  /// Tocar la cifra la deja escribir: 70 no se suman de a uno.
  void _type() {
    final now = widget.value == 0 ? '' : '${widget.value}';
    _text.value = TextEditingValue(
      text: now,
      selection: TextSelection(baseOffset: 0, extentOffset: now.length),
    );
    setState(() => _typing = true);
  }

  void _close({required bool save}) {
    if (!_typing) return;
    setState(() => _typing = false);
    final typed = int.tryParse(_text.text);
    if (!save || typed == null) return;
    final next = _whole(typed);
    if (next != widget.value) widget.onChanged?.call(next);
  }

  /// De un paquete no se compra una parte: 7, si vienen de a cuatro, son 8.
  int _whole(int typed) {
    final step = widget.stepSize, limit = widget.limit;
    final next = (typed / step).ceil() * step;
    return limit != null && next > limit ? limit ~/ step * step : next;
  }

  void _left() {
    if (!_focus.hasFocus) _close(save: true);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _close(save: false);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final StockStepper(:value, :stepSize, :limit, :touch, :onChanged) = widget;
    final label = widget.label;
    final height = touch ? 48.0 : 32.0;
    final more = (value ~/ stepSize + 1) * stepSize;
    final less =
        value <= widget.least ? -1 : (value - 1) ~/ stepSize * stepSize;
    Widget step(IconData icon, String name, int next) => Semantics(
          button: true,
          enabled: onChanged != null && next >= 0,
          label: '$name: $label',
          excludeSemantics: true,
          onTap: onChanged == null || next < 0 ? null : () => onChanged(next),
          child: InkWell(
            onTap: onChanged == null || next < 0 ? null : () => onChanged(next),
            child: SizedBox(
              width: touch ? 48 : 30,
              height: height,
              child: Icon(
                icon,
                size: touch ? 19 : 15,
                color: next < 0
                    ? VinabikeThemeRoles.of(context).disabledForeground
                    : scheme.onSurface,
              ),
            ),
          ),
        );
    final style = stockCell(
      context,
      color: scheme.onSurface,
      weight: FontWeight.w700,
    );
    final face = widget.face;
    final typed = onChanged == null || face != null ? null : _type;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(touch ? 12 : 9),
        side: BorderSide(
          color: _typing ? scheme.primary : scheme.outlineVariant,
          width: _typing ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.removes && less == 0)
            step(Icons.delete_outline, 'Sacar', less)
          else
            step(Icons.remove, 'Menos', less),
          if (_typing)
            ConstrainedBox(
              constraints: BoxConstraints(
                  minWidth: widget.valueWidth ?? (touch ? 48 : 30)),
              child: IntrinsicWidth(
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  style: style,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    semanticCounterText: '',
                    hintText: '0',
                    hintStyle: style.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  onSubmitted: (_) => _close(save: true),
                  onTapOutside: (_) => _close(save: true),
                ),
              ),
            )
          else
            Semantics(
              button: typed != null,
              label: '$label: ${widget.spoken ?? value}',
              hint: typed == null ? null : 'Escribir la cantidad',
              excludeSemantics: true,
              onTap: typed,
              child: InkWell(
                mouseCursor:
                    typed == null ? MouseCursor.defer : SystemMouseCursors.text,
                onTap: typed,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: widget.valueWidth ?? (touch ? 48 : 22),
                    minHeight: height,
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: face ??
                        Text(
                          value == 0 ? widget.empty ?? '0' : '$value',
                          textAlign: TextAlign.center,
                          style: style,
                        ),
                  ),
                ),
              ),
            ),
          step(Icons.add, 'Más', limit != null && more > limit ? -1 : more),
        ],
      ),
    );
  }
}

/// Harto, poco o nada: lo que se vio en el estante. Sin elegir, ninguno va
/// marcado.
class StockSeenControl extends StatelessWidget {
  const StockSeenControl({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.touch = false,
  });

  final StockSeen? value;
  final String label;
  final ValueChanged<StockSeen>? onChanged;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: label,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(touch ? 12 : 9),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, seen) in StockSeen.values.indexed) ...[
              if (index > 0)
                Container(
                  width: 1,
                  height: touch ? 48 : 30,
                  color: scheme.outlineVariant,
                ),
              Semantics(
                button: true,
                selected: value == seen,
                label: '${seen.label}: $label',
                excludeSemantics: true,
                onTap: onChanged == null ? null : () => onChanged!(seen),
                child: InkWell(
                  onTap: onChanged == null ? null : () => onChanged!(seen),
                  child: Ink(
                    color: value == seen ? scheme.onSurface : null,
                    height: touch ? 48 : 30,
                    width: touch ? 72 : 56,
                    child: Center(
                      child: Text(
                        seen.label,
                        style: TextStyle(
                          fontSize: touch ? 14 : 12.8,
                          fontWeight: FontWeight.w600,
                          color:
                              value == seen ? scheme.surface : scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Una acción de texto.
class StockLink extends StatelessWidget {
  const StockLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.touch = false,
  });

  final String label;
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final bool touch;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: Size(0, touch ? 48 : 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
        ),
        child: Text(label, semanticsLabel: semanticLabel),
      );
}

/// Un botón que no es el paso siguiente: sólo el contorno.
class StockQuietButton extends StatelessWidget {
  const StockQuietButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.touch = false,
  });

  final String label;
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        backgroundColor: scheme.surface,
        side: BorderSide(color: scheme.outlineVariant),
        minimumSize: Size(0, touch ? 48 : 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        // En el escritorio Material encoge los botones ocho píxeles: quedaba
        // más bajo que el de al lado.
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(touch ? 12 : 9),
        ),
        textStyle: Theme.of(context)
            .textTheme
            .labelLarge
            // Va al lado de un `VbButton`: su misma letra.
            ?.copyWith(
              fontSize: VbButton.fontSize,
              fontWeight: VbButton.fontWeight,
              height: 1.2,
            ),
      ),
      child: Text(label, semanticsLabel: semanticLabel),
    );
  }
}
