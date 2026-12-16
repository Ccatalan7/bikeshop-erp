import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/service_price.dart';

// Las piezas chicas de «Precios de servicios»: el precio nuevo, si va en la
// tanda, y dónde queda frente a lo que cobran otros.

/// La cifra de una columna.
TextStyle servicePriceCell(
  BuildContext context, {
  Color? color,
  FontWeight weight = FontWeight.w500,
  double size = 14,
}) =>
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// La tinta de una lista que quedó atrás, legible en claro y en oscuro.
Color servicePriceLateInk(BuildContext context) {
  final warning = VinabikeThemeRoles.of(context).warning;
  return Theme.of(context).brightness == Brightness.dark
      ? warning.accent
      : warning.onContainer;
}

/// `$12.000` mientras se escribe, con su signo pegado a la cifra.
class _PesosFormatter extends TextInputFormatter {
  const _PesosFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = const ClpAmountInputFormatter()
        .formatEditUpdate(oldValue, newValue)
        .text;
    if (digits.isEmpty) return TextEditingValue.empty;
    return TextEditingValue(
      text: '\$$digits',
      selection: TextSelection.collapsed(offset: digits.length + 1),
    );
  }
}

/// Un precio que se escribe. Vacío, muestra [hint].
class ServicePriceField extends StatefulWidget {
  const ServicePriceField({
    super.key,
    required this.value,
    required this.hint,
    required this.label,
    required this.onChanged,
    this.enabled = true,
    this.touch = false,
    this.last = false,
  });

  final double? value;
  final double? hint;

  /// De qué, para quien no ve la pantalla.
  final String label;
  final ValueChanged<double?> onChanged;
  final bool enabled;
  final bool touch;

  /// Con «Siguiente» el teclado pasa al otro precio.
  final bool last;

  @override
  State<ServicePriceField> createState() => _ServicePriceFieldState();
}

class _ServicePriceFieldState extends State<ServicePriceField> {
  late final TextEditingController _text =
      TextEditingController(text: _show(widget.value));

  static String _show(double? value) =>
      value == null ? '' : jobStepMoney(value);

  double? get _value =>
      double.tryParse(_text.text.replaceAll(RegExp(r'[^0-9]'), ''));

  @override
  void didUpdateWidget(ServicePriceField old) {
    super.didUpdateWidget(old);
    // Cambió por fuera: se aprobó, se deshizo o llegó otra propuesta.
    if (widget.value != _value) _text.text = _show(widget.value);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hint = widget.hint;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(widget.touch ? 11 : 8),
          borderSide: BorderSide(color: color, width: width),
        );
    final style = servicePriceCell(
      context,
      color: scheme.primary,
      weight: FontWeight.w700,
      size: widget.touch ? 16 : 14,
    ).copyWith(height: 1.2);
    final height = widget.touch ? 48.0 : 34.0;
    // El borde llega a todo el alto, también con la letra grande.
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * 1.2;
    return Semantics(
      label: 'Precio nuevo de ${widget.label}',
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: TextField(
          controller: _text,
          enabled: widget.enabled,
          keyboardType: TextInputType.number,
          textInputAction:
              widget.last ? TextInputAction.done : TextInputAction.next,
          inputFormatters: [
            LengthLimitingTextInputFormatter(10),
            const _PesosFormatter(),
          ],
          textAlign: TextAlign.right,
          textAlignVertical: TextAlignVertical.center,
          style: style,
          decoration: InputDecoration(
            isDense: true,
            // En el Mac Material encoge el campo y quedaba más arriba que el
            // resto de la fila.
            visualDensity: VisualDensity.standard,
            filled: true,
            fillColor: scheme.surface,
            hintText: hint == null ? 'Precio' : jobStepMoney(hint),
            hintStyle: servicePriceCell(context, size: style.fontSize!)
                .copyWith(height: 1.2),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 10,
              vertical: math.max(5, (height - line) / 2),
            ),
            border: border(scheme.outlineVariant),
            enabledBorder: border(scheme.outlineVariant),
            disabledBorder: border(scheme.outlineVariant),
            focusedBorder: border(scheme.primary, 1.6),
          ),
          onChanged: (_) => widget.onChanged(_value),
        ),
      ),
    );
  }
}

/// Va o no va en la tanda.
class ServicePriceSwitch extends StatelessWidget {
  const ServicePriceSwitch({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.touch = false,
  });

  final bool value;
  final String label;
  final VoidCallback? onChanged;
  final bool touch;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: SizedBox(
          height: touch ? 48 : 34,
          width: touch ? 56 : 44,
          child: FittedBox(
            child: Switch(
              value: value,
              onChanged: onChanged == null ? null : (_) => onChanged!(),
              materialTapTargetSize: MaterialTapTargetSize.padded,
            ),
          ),
        ),
      );
}

/// Dónde queda el precio frente a otros talleres. La raya es el precio del
/// medio; la franja, del más barato al más caro. El punto lleno es la lista de
/// hoy y el anillo, el precio nuevo.
class ServiceMarketBand extends StatelessWidget {
  const ServiceMarketBand({super.key, required this.service, this.next});

  final ServicePrice service;
  final double? next;

  /// De 70 % bajo el precio del medio a 50 % sobre él.
  static const double from = -0.7;
  static const double to = 0.5;

  /// De 0 a 1, dónde cae [price] en la banda.
  static double place(double price, double middle) =>
      ((price / middle - 1 - from) / (to - from)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final middle = service.marketPrice;
    final scheme = Theme.of(context).colorScheme;
    if (middle == null || middle <= 0) {
      return Align(
        alignment: Alignment(place(1, 1) * 2 - 1, 0),
        child: Text(
          'Sin referencia',
          style: servicePriceCell(context, size: 12.5),
        ),
      );
    }
    final prices = [for (final other in service.market) other.price];
    final next = this.next;
    return CustomPaint(
      size: const Size(double.infinity, 40),
      painter: _BandPainter(
        low: place(prices.reduce(math.min), middle),
        high: place(prices.reduce(math.max), middle),
        middle: place(middle, middle),
        today: place(service.price, middle),
        next:
            next == null || next == service.price ? null : place(next, middle),
        rangeInk: Color.lerp(
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
          0.22,
        )!,
        lineInk: scheme.outline,
        todayInk: next == null || next == service.price
            ? scheme.onSurface
            : VinabikeThemeRoles.of(context).warning.accent,
        nextInk: scheme.primary,
        ground: scheme.surface,
      ),
    );
  }
}

class _BandPainter extends CustomPainter {
  const _BandPainter({
    required this.low,
    required this.high,
    required this.middle,
    required this.today,
    required this.next,
    required this.rangeInk,
    required this.lineInk,
    required this.todayInk,
    required this.nextInk,
    required this.ground,
  });

  final double low;
  final double high;
  final double middle;
  final double today;
  final double? next;
  final Color rangeInk;
  final Color lineInk;
  final Color todayInk;
  final Color nextInk;
  final Color ground;

  static const double _dot = 6.5;

  @override
  void paint(Canvas canvas, Size size) {
    // Los puntos de la orilla no se cortan.
    final width = size.width - _dot * 2;
    double x(double place) => _dot + place * width;
    final y = size.height / 2;
    canvas.drawLine(
      Offset(x(middle), y - 15),
      Offset(x(middle), y + 15),
      Paint()
        ..color = lineInk
        ..strokeWidth = 1.2,
    );
    final range = RRect.fromLTRBR(
      math.min(x(low), x(middle) - 4.5),
      y - 4.5,
      math.max(x(high), x(middle) + 4.5),
      y + 4.5,
      const Radius.circular(4.5),
    );
    canvas.drawRRect(range, Paint()..color = rangeInk);
    final next = this.next;
    if (next != null) {
      final line = Paint()
        ..color = nextInk
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final side = next > today ? 1 : -1;
      final start = x(today) + side * (_dot + 2);
      final end = x(next) - side * (_dot + 2);
      if ((end - start) * side > 5) {
        canvas
          ..drawLine(Offset(start, y), Offset(end, y), line)
          ..drawPath(
            Path()
              ..moveTo(end - side * 5, y - 4.5)
              ..lineTo(end, y)
              ..lineTo(end - side * 5, y + 4.5),
            line,
          );
      }
      canvas
        ..drawCircle(Offset(x(next), y), _dot, Paint()..color = ground)
        ..drawCircle(Offset(x(next), y), _dot - 1.2, line..strokeWidth = 2.4);
    }
    canvas
      ..drawCircle(Offset(x(today), y), _dot + 1.4, Paint()..color = ground)
      ..drawCircle(Offset(x(today), y), _dot, Paint()..color = todayInk);
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.low != low ||
      old.high != high ||
      old.today != today ||
      old.next != next ||
      old.rangeInk != rangeInk ||
      old.lineInk != lineInk ||
      old.todayInk != todayInk ||
      old.nextInk != nextInk ||
      old.ground != ground;
}

/// La escala de la banda, en el encabezado de la tabla.
class ServiceMarketScale extends StatelessWidget {
  const ServiceMarketScale({super.key, required this.style});

  final TextStyle style;

  static const _marks = [
    (-0.6, '−60 %'),
    (-0.3, '−30 %'),
    (0.0, 'Otros'),
    (0.3, '+30 %')
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          const span = ServiceMarketBand.to - ServiceMarketBand.from;
          const dot = _BandPainter._dot;
          final width = constraints.maxWidth - dot * 2;
          return SizedBox(
            height: 18,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (value, label) in _marks)
                  // Angosta, sólo los extremos y el medio.
                  if (width >= 260 || value != -0.3)
                    Positioned(
                      left: dot +
                          (value - ServiceMarketBand.from) / span * width -
                          32,
                      width: 64,
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: style,
                      ),
                    ),
              ],
            ),
          );
        },
      );
}
