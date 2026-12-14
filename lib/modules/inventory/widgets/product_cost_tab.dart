import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/desktop_input.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../../shared/widgets/vb_skeleton.dart';
import '../models/product_cost_card.dart';
import '../services/product_merge_service.dart';
import '../services/stock_movement_detail_service.dart';
import 'stock_movement_peek.dart';

/// Pestaña «Costo» del panel de producto: costo promedio ponderado, valor en
/// bodega, margen al precio tienda, el promedio en el tiempo con sus compras y
/// la tarjeta de existencias del producto y de las fichas unidas a él. Cada
/// movimiento abre su compra, su venta o su conteo al lado, sin salir de aquí.
///
/// Lee `product_cost_card_v1`; no calcula costos por su cuenta.
class ProductCostTab extends StatefulWidget {
  const ProductCostTab({
    super.key,
    required this.productId,
    this.service,
    this.movementService,
  });

  final String productId;
  final ProductMergeService? service;
  final StockMovementDetailService? movementService;

  @override
  State<ProductCostTab> createState() => _ProductCostTabState();
}

class _ProductCostTabState extends State<ProductCostTab> {
  late ProductMergeService _service;
  ProductCostCard? _card;
  Object? _error;
  bool _loading = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? ProductMergeService();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProductCostTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) {
      _card = null;
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final card = await _service.loadCostCard(widget.productId);
      if (!mounted || generation != _generation) return;
      setState(() {
        _card = card;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    if (card != null) {
      return ProductCostView(
        card: card,
        movementService: widget.movementService,
        onDocumentVisited: _load,
      );
    }
    if (_loading) return const _CostSkeleton();
    return _CostError(
      error: _error,
      onRetry: _load,
    );
  }
}

/// La tarjeta ya leída. Separada del estado para probarla con datos fijos.
class ProductCostView extends StatefulWidget {
  const ProductCostView({
    super.key,
    required this.card,
    this.movementService,
    this.onDocumentVisited,
  });

  final ProductCostCard card;
  final StockMovementDetailService? movementService;

  /// Se volvió de la página de una compra o una venta abierta desde aquí.
  final VoidCallback? onDocumentVisited;

  static const Key fullCardKey = Key('product-cost-full-card');
  static const Key chartKey = Key('product-cost-chart');

  /// Bajo este ancho el panel se lee como en el teléfono. El panel de la lista
  /// de Productos mide 520: ahí la tarjeta de existencias se ve entera.
  static const double compactWidth = 480;

  @override
  State<ProductCostView> createState() => _ProductCostViewState();
}

class _ProductCostViewState extends State<ProductCostView> {
  final RecordPeekController _peek = RecordPeekController();
  bool _showFullCard = false;

  @override
  void dispose() {
    _peek.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    return StockMovementPeek(
      controller: _peek,
      service: widget.movementService,
      onDocumentVisited: widget.onDocumentVisited,
      movements: [
        for (final row in card.rows)
          StockMovementSeed(
            id: row.movementId,
            kindLabel: row.kindLabel,
            number: row.number,
            occurredAt: row.occurredAt,
            counterparty: row.counterparty,
          ),
      ],
      child: _buildCard(card),
    );
  }

  Widget _buildCard(ProductCostCard card) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < ProductCostView.compactWidth;
        final padding = compact
            ? const EdgeInsets.fromLTRB(16, 16, 16, 24)
            : const EdgeInsets.fromLTRB(24, 20, 24, 28);
        final type = _CostType.of(context);
        final children = <Widget>[
          _Identity(card: card, type: type, compact: compact),
          const SizedBox(height: 18),
          _Figures(card: card, type: type),
          const SizedBox(height: 16),
          _PriceRows(card: card, type: type, compact: compact),
        ];
        if (!card.tracked) {
          children.addAll([
            const SizedBox(height: 18),
            Text('Sin tarjeta: no lleva stock propio.', style: type.muted),
          ]);
        } else if (!card.hasHistory) {
          children.addAll([
            const SizedBox(height: 18),
            Text(
              'Sin movimientos todavía: el costo anotado es su costo de partida.',
              style: type.muted,
            ),
          ]);
        } else {
          children.addAll([
            const SizedBox(height: 20),
            _ChartBlock(card: card, type: type),
            const SizedBox(height: 20),
            if (compact && !_showFullCard)
              _RecentMovements(
                card: card,
                type: type,
                peek: _peek,
                onShowAll: () => setState(() => _showFullCard = true),
              )
            else
              _LedgerTable(card: card, type: type, peek: _peek),
          ]);
        }
        return SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Tipografía: Manrope del tema, cifras tabulares.

class _CostType {
  _CostType._({
    required this.eyebrow,
    required this.title,
    required this.meta,
    required this.figure,
    required this.figureSub,
    required this.rowLabel,
    required this.rowValue,
    required this.body,
    required this.bodyStrong,
    required this.muted,
    required this.faint,
    required this.ink,
    required this.mutedInk,
    required this.faintInk,
    required this.positive,
    required this.negative,
    required this.accent,
    required this.hairline,
    required this.divider,
    required this.surface,
    required this.raised,
    required this.onSelection,
  });

  final TextStyle eyebrow;
  final TextStyle title;
  final TextStyle meta;
  final TextStyle figure;
  final TextStyle figureSub;
  final TextStyle rowLabel;
  final TextStyle rowValue;
  final TextStyle body;
  final TextStyle bodyStrong;
  final TextStyle muted;
  final TextStyle faint;
  final Color ink;
  final Color mutedInk;
  final Color faintInk;
  final Color positive;
  final Color negative;
  final Color accent;
  final Color hairline;
  final Color divider;
  final Color surface;
  final Color raised;

  /// Tinta sobre la fila que tiene su bloque abierto.
  final Color onSelection;

  static _CostType of(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    const tabular = [FontFeature.tabularFigures()];
    TextStyle style(double size, FontWeight weight, Color color,
            {double? spacing, double? height}) =>
        base.copyWith(
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: spacing,
          height: height,
          fontFeatures: tabular,
        );
    final ink = scheme.onSurface;
    final mutedInk = scheme.onSurfaceVariant;
    final faintInk = roles.faintForeground;
    return _CostType._(
      eyebrow: style(11, FontWeight.w800, faintInk, spacing: 0.9),
      title: style(19, FontWeight.w800, ink, spacing: -0.2, height: 1.2),
      meta: style(12.5, FontWeight.w600, mutedInk),
      figure: style(26, FontWeight.w800, ink, spacing: -0.5, height: 1.15),
      figureSub: style(12, FontWeight.w600, faintInk),
      rowLabel: style(12.5, FontWeight.w700, mutedInk),
      rowValue: style(13.5, FontWeight.w800, ink),
      body: style(12.5, FontWeight.w600, ink),
      bodyStrong: style(12.5, FontWeight.w800, ink),
      muted: style(12.5, FontWeight.w600, mutedInk),
      faint: style(11.5, FontWeight.w700, faintInk),
      ink: ink,
      mutedInk: mutedInk,
      faintInk: faintInk,
      positive: roles.success.accent,
      negative: roles.danger.accent,
      accent: scheme.primary,
      hairline: scheme.outlineVariant,
      divider: roles.hairline,
      surface: scheme.surface,
      raised: scheme.surfaceContainerHigh,
      onSelection: roles.onSelectionContainer,
    );
  }
}

String _money(num value) => VbMoneyText.formatClp(value);

String _units(num value) {
  final rounded = value.round();
  return '${rounded < 0 ? '−' : ''}${rounded.abs()}';
}

String _signed(num value) {
  final rounded = value.round();
  if (rounded > 0) return '+$rounded';
  if (rounded < 0) return '−${rounded.abs()}';
  return '0';
}

const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun',
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];

String _date(DateTime value, {bool short = false}) {
  final local = shopTime(value);
  String two(int n) => n.toString().padLeft(2, '0');
  final year = short ? two(local.year % 100) : '${local.year}';
  return '${two(local.day)}/${two(local.month)}/$year';
}

String _shortDate(DateTime value) {
  final local = shopTime(value);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}';
}

String _dayMonth(DateTime value) {
  final local = shopTime(value);
  return '${local.day} ${_months[local.month - 1]}';
}

String _monthYear(DateTime value) {
  final local = shopTime(value);
  final year = (local.year % 100).toString().padLeft(2, '0');
  return '${_months[local.month - 1]} $year';
}

// ---------------------------------------------------------------------------

class _Identity extends StatelessWidget {
  const _Identity({
    required this.card,
    required this.type,
    required this.compact,
  });

  final ProductCostCard card;
  final _CostType type;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final eyebrow = [
      if ((card.brand ?? '').isNotEmpty) card.brand!,
      if ((card.categoryName ?? '').isNotEmpty) card.categoryName!,
    ].join(' · ');
    final codes = card.supplierCodes;
    final meta = [
      card.sku,
      if (codes > 0) '$codes ${codes == 1 ? 'código' : 'códigos'} de proveedor',
    ].join(' · ');
    final size = compact ? 60.0 : 76.0;
    final imageUrl = card.imageUrl ?? '';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            // La foto de catálogo viene sobre blanco: el marco blanco la deja
            // leerse igual en claro y en oscuro.
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: imageUrl.isEmpty
              ? Icon(Icons.inventory_2_outlined, color: type.faintInk)
              : Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Icon(Icons.inventory_2_outlined, color: type.faintInk),
                ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow.isNotEmpty)
                Text(eyebrow.toUpperCase(), style: type.eyebrow),
              if (eyebrow.isNotEmpty) const SizedBox(height: 4),
              Text(
                card.name,
                style: compact ? type.title.copyWith(fontSize: 17) : type.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(meta, style: type.meta),
            ],
          ),
        ),
      ],
    );
  }
}

class _Figures extends StatelessWidget {
  const _Figures({required this.card, required this.type});

  final ProductCostCard card;
  final _CostType type;

  @override
  Widget build(BuildContext context) {
    final average = card.averageCost ?? card.productCost;
    final withVat = average == null ? null : average * card.vatFactor;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _Figure(
            type: type,
            label: card.averageCost == null ? 'Costo' : 'Costo promedio',
            value: average == null ? '—' : _money(average),
            sub: withVat == null ? null : 'neto · con IVA ${_money(withVat)}',
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          child: _Figure(
            type: type,
            label: 'En bodega',
            value: '${_units(card.stock)} un.',
            sub: card.value == null ? null : 'valor ${_money(card.value!)}',
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.type,
    required this.label,
    required this.value,
    this.sub,
  });

  final _CostType type;
  final String label;
  final String value;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value${sub == null ? '' : ', $sub'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: type.eyebrow),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: type.figure),
          ),
          if (sub != null) ...[
            const SizedBox(height: 3),
            Text(sub!, style: type.figureSub),
          ],
        ],
      ),
    );
  }
}

class _PriceRows extends StatelessWidget {
  const _PriceRows({
    required this.card,
    required this.type,
    required this.compact,
  });

  final ProductCostCard card;
  final _CostType type;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final margin = card.margin;
    final ratio = card.marginRatio;
    final marginText = margin == null
        ? null
        : 'margen ${_money(margin)}${ratio == null ? '' : ' · ${(ratio * 100).round()} %'}';
    final marginColor =
        margin != null && margin < 0 ? type.negative : type.positive;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: type.hairline)),
      ),
      child: Column(
        children: [
          _PriceRow(
            type: type,
            label: 'Precio tienda',
            value: card.price == null ? '—' : _money(card.price!),
            trailing: marginText,
            trailingStyle: type.rowLabel.copyWith(color: marginColor),
            divider: true,
          ),
          _PriceRow(
            type: type,
            label: 'Precio online',
            value: card.websitePrice == null
                ? 'Igual a tienda'
                : _money(card.websitePrice!),
            trailing: compact ? null : 'Método: promedio ponderado',
            trailingStyle: type.muted.copyWith(color: type.faintInk),
            divider: false,
          ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.type,
    required this.label,
    required this.value,
    required this.trailing,
    required this.trailingStyle,
    required this.divider,
  });

  final _CostType type;
  final String label;
  final String value;
  final String? trailing;
  final TextStyle trailingStyle;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: divider
            ? Border(bottom: BorderSide(color: type.divider))
            : null,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 112,
            child: Text(label, style: type.rowLabel),
          ),
          Text(value, style: type.rowValue),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                trailing!,
                style: trailingStyle,
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// El promedio en el tiempo: una línea escalonada del promedio después de cada
// movimiento y un punto en el costo de cada compra.

class _ChartBlock extends StatelessWidget {
  const _ChartBlock({required this.card, required this.type});

  final ProductCostCard card;
  final _CostType type;

  @override
  Widget build(BuildContext context) {
    final purchases = card.purchases;
    final last = purchases.isEmpty ? null : purchases.last;
    final semantics = StringBuffer('Costo promedio en el tiempo: ');
    semantics.write(_money(card.rows.first.averageAfter));
    semantics.write(' al ${_date(card.rows.first.occurredAt)}');
    if (last != null) {
      semantics.write(', última compra ${_money(last.unitCost)} el ');
      semantics.write(_date(last.occurredAt));
    }
    if (card.averageCost != null) {
      semantics.write(', hoy ${_money(card.averageCost!)}');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'COSTO PROMEDIO EN EL TIEMPO',
                style: type.eyebrow,
              ),
            ),
            _LegendLine(type: type),
            const SizedBox(width: 12),
            _LegendDot(type: type),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          label: semantics.toString(),
          image: true,
          excludeSemantics: true,
          child: SizedBox(
            key: ProductCostView.chartKey,
            height: 136,
            child: CustomPaint(
              painter: _CostChartPainter(
                rows: card.rows,
                type: type,
                textScaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendLine extends StatelessWidget {
  const _LegendLine({required this.type});

  final _CostType type;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 14, height: 2.5, color: type.accent),
        const SizedBox(width: 5),
        Text('Promedio', style: type.faint.copyWith(color: type.mutedInk)),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.type});

  final _CostType type;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: type.ink, width: 2),
          ),
        ),
        const SizedBox(width: 5),
        Text('Compra', style: type.faint.copyWith(color: type.mutedInk)),
      ],
    );
  }
}

class _CostChartPainter extends CustomPainter {
  _CostChartPainter({
    required this.rows,
    required this.type,
    required this.textScaler,
  });

  final List<ProductCostRow> rows;
  final _CostType type;
  final TextScaler textScaler;

  static const double _left = 50;
  static const double _right = 8;
  static const double _top = 20;
  static const double _bottom = 26;

  TextPainter _text(String value, TextStyle style) {
    return TextPainter(
      text: TextSpan(text: value, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (rows.isEmpty || size.width <= _left + _right) return;
    final start = rows.first.occurredAt.millisecondsSinceEpoch.toDouble();
    final now = DateTime.now().millisecondsSinceEpoch.toDouble();
    final end = math.max(now, rows.last.occurredAt.millisecondsSinceEpoch.toDouble());
    final span = math.max(end - start, 1.0);

    final values = <double>[
      for (final row in rows) row.averageAfter,
      for (final row in rows)
        if (row.isPurchase) row.unitCost,
    ];
    var low = values.reduce(math.min);
    var high = values.reduce(math.max);
    if ((high - low).abs() < 1) {
      low = low * 0.9;
      high = high * 1.1 + 1;
    }
    final step = _niceStep((high - low) / 2);
    low = (low / step).floor() * step;
    high = (high / step).ceil() * step;
    if (high <= low) high = low + step;

    const plotLeft = _left;
    final plotRight = size.width - _right;
    const plotTop = _top;
    final plotBottom = size.height - _bottom;
    double x(double t) => plotLeft + (t - start) / span * (plotRight - plotLeft);
    double y(double v) =>
        plotBottom - (v - low) / (high - low) * (plotBottom - plotTop);

    final gridPaint = Paint()
      ..color = type.hairline
      ..strokeWidth = 1;
    final axisStyle = type.faint.copyWith(fontSize: 10.5);
    for (var v = low; v <= high + 0.5; v += step) {
      final gy = y(v);
      canvas.drawLine(Offset(plotLeft, gy), Offset(plotRight, gy), gridPaint);
      final label = _text(_money(v), axisStyle);
      label.paint(canvas, Offset(0, gy - label.height / 2));
    }

    // Meses: el primero, el del medio y el último.
    final startDate = rows.first.occurredAt;
    final endDate = DateTime.fromMillisecondsSinceEpoch(end.round());
    final midDate = DateTime.fromMillisecondsSinceEpoch(((start + end) / 2).round());
    final dates = [startDate, midDate, endDate];
    for (var i = 0; i < dates.length; i++) {
      final label = _text(_monthYear(dates[i]), axisStyle);
      final cx = x(dates[i].millisecondsSinceEpoch.toDouble());
      final dx = switch (i) {
        0 => plotLeft,
        2 => plotRight - label.width,
        _ => cx - label.width / 2,
      };
      label.paint(canvas, Offset(dx, size.height - label.height));
    }

    // Línea escalonada del promedio.
    final line = Path();
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final px = x(row.occurredAt.millisecondsSinceEpoch.toDouble());
      final py = y(row.averageAfter);
      if (i == 0) {
        line.moveTo(px, py);
      } else {
        line.lineTo(px, y(rows[i - 1].averageAfter));
        line.lineTo(px, py);
      }
    }
    line.lineTo(x(end), y(rows.last.averageAfter));
    canvas.drawPath(
      line,
      Paint()
        ..color = type.accent
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );

    // Compras: punto en su costo; rótulo para las dos últimas.
    final purchases = rows.where((row) => row.isPurchase).toList();
    final labelStyle = type.bodyStrong.copyWith(fontSize: 11, color: type.ink);
    final ring = Paint()
      ..color = type.ink
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = type.surface;
    for (var i = 0; i < purchases.length; i++) {
      final row = purchases[i];
      final center = Offset(
        x(row.occurredAt.millisecondsSinceEpoch.toDouble()),
        y(row.unitCost),
      );
      canvas.drawCircle(center, 4.5, fill);
      canvas.drawCircle(center, 4.5, ring);
      if (i < purchases.length - 2) continue;
      final who = (row.counterparty ?? '').trim();
      final text = [
        _dayMonth(row.occurredAt),
        if (who.isNotEmpty) '${_shortName(who)} ${_money(row.unitCost)}'
        else _money(row.unitCost),
      ].join(' · ');
      final label = _text(text, labelStyle);
      var lx = center.dx - label.width / 2;
      lx = lx.clamp(plotLeft, math.max(plotLeft, plotRight - label.width));
      // Del lado contrario a la línea que llega al punto: bajo el punto si la
      // compra bajó el promedio, sobre él si lo subió.
      final index = rows.indexOf(row);
      final before = index > 0 ? rows[index - 1].averageAfter : row.unitCost;
      final below = row.unitCost < before;
      var ly = below ? center.dy + 9 : center.dy - 9 - label.height;
      if (ly < 0) ly = center.dy + 9;
      if (ly + label.height > plotBottom + _bottom - 14) {
        ly = center.dy - 9 - label.height;
      }
      label.paint(canvas, Offset(lx, ly));
    }
  }

  static String _shortName(String name) {
    final words = name.split(RegExp(r'\s+'));
    return words.length <= 2 ? name : words.take(2).join(' ');
  }

  static double _niceStep(double raw) {
    if (raw <= 0) return 1000;
    final exponent = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final fraction = raw / exponent;
    final nice = fraction <= 1
        ? 1
        : fraction <= 2
            ? 2
            : fraction <= 5
                ? 5
                : 10;
    return nice * exponent;
  }

  @override
  bool shouldRepaint(covariant _CostChartPainter old) =>
      old.rows != rows || old.type.accent != type.accent;
}

// ---------------------------------------------------------------------------
// La tarjeta de existencias.

String _fichasLabel(ProductCostCard card) {
  final count = card.merged.length + 1;
  return count > 1 ? '$count fichas unidas' : '';
}

/// Lo que dice una fila entera, para quien la escucha en vez de verla.
String _rowSemantics(ProductCostRow item) => [
      item.label,
      if (item.isPurchase && (item.counterparty ?? '').isNotEmpty)
        item.counterparty!,
      _date(item.occurredAt),
      'cantidad ${_signed(item.signedQuantity)}',
      'costo ${_money(item.unitCost)}',
      'promedio ${_money(item.averageAfter)}',
      'stock ${_units(item.stockAfter)}',
    ].join(', ');

class _LedgerTable extends StatelessWidget {
  const _LedgerTable({
    required this.card,
    required this.type,
    required this.peek,
  });

  final ProductCostCard card;
  final _CostType type;
  final RecordPeekController peek;

  /// Desde este ancho la tarjeta cabe entera; más angosta se desplaza de lado.
  static const double minWidth = 430;

  static const double _inset = 10;

  @override
  Widget build(BuildContext context) {
    final note = [
      _fichasLabel(card),
      if (card.stockDiffers)
        'la tarjeta suma ${_units(card.ledgerStock!)}, la bodega ${_units(card.stock)}',
    ].where((part) => part.isNotEmpty).join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text('TARJETA DE EXISTENCIAS', style: type.eyebrow),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                note,
                style: card.stockDiffers
                    ? type.faint.copyWith(color: type.negative)
                    : type.faint,
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth >= minWidth
              ? _rows(constraints.maxWidth)
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(width: minWidth, child: _rows(minWidth)),
                ),
        ),
      ],
    );
  }

  Widget _rows(double width) {
    final columns = _LedgerColumns.of(width);
    final header = type.eyebrow.copyWith(fontSize: 10.5, letterSpacing: 0.6);
    final last = card.rows.last;
    // Con el mouse la fila es compacta; con el dedo, un objetivo completo.
    final rowHeight = usesDesktopPointerAndKeyboard ? 38.0 : 48.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.hairline)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              _inset,
              8,
              RecordPeekRow.chevronExtent,
              8,
            ),
            child: columns.row(
              date: _LedgerCell('FECHA', header),
              movement: Text('MOVIMIENTO', style: header),
              quantity: _LedgerCell('CANT.', header, right: true),
              cost: _LedgerCell('COSTO', header, right: true),
              average: _LedgerCell('PROMEDIO', header, right: true),
              stock: _LedgerCell('STOCK', header, right: true),
            ),
          ),
        ),
        for (final item in card.rows)
          RecordPeekRow(
            controller: peek,
            id: item.movementId,
            semanticLabel: _rowSemantics(item),
            minHeight: rowHeight,
            padding: const EdgeInsets.only(left: _inset, top: 6, bottom: 6),
            builder: (context, open) => _row(columns, item, open),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _inset,
            12,
            RecordPeekRow.chevronExtent,
            6,
          ),
          child: columns.row(
            date: _LedgerCell('Saldo', type.bodyStrong),
            movement: Text(
              card.value == null ? '' : 'valor ${_money(card.value!)}',
              style: type.muted.copyWith(fontWeight: FontWeight.w700),
            ),
            quantity: const SizedBox.shrink(),
            cost: const SizedBox.shrink(),
            average: _LedgerCell(
              _money(last.averageAfter),
              type.bodyStrong,
              right: true,
            ),
            stock: _LedgerCell(_units(card.stock), type.bodyStrong, right: true),
          ),
        ),
      ],
    );
  }

  Widget _row(_LedgerColumns columns, ProductCostRow item, bool open) {
    final purchase = item.isPurchase;
    final ink = open ? type.onSelection : null;
    // Bajo el nombre va lo que distingue a la fila: el proveedor de una
    // compra, o la ficha unida de la que vino el movimiento.
    final detail = [
      if (purchase && (item.counterparty ?? '').isNotEmpty) item.counterparty!,
      if ((item.fromMergedSku ?? '').isNotEmpty) item.fromMergedSku!,
    ].join(' · ');
    return columns.row(
      date: _LedgerCell(
        _date(item.occurredAt, short: true),
        type.muted.copyWith(color: ink),
      ),
      movement: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.label,
            style: purchase ? type.bodyStrong : type.body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (detail.isNotEmpty)
            Text(
              detail,
              style: type.faint.copyWith(color: ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      quantity: _LedgerCell(
        _signed(item.signedQuantity),
        item.isIn ? type.body : type.muted.copyWith(color: ink),
        right: true,
      ),
      cost: _LedgerCell(
        _money(item.unitCost),
        purchase ? type.bodyStrong : type.body,
        right: true,
      ),
      average: _LedgerCell(_money(item.averageAfter), type.body, right: true),
      stock: _LedgerCell(_units(item.stockAfter), type.body, right: true),
    );
  }
}

/// Las columnas de la tarjeta: las cifras tienen su ancho y el movimiento se
/// lleva el resto.
class _LedgerColumns {
  const _LedgerColumns._({
    required this.date,
    required this.quantity,
    required this.cost,
    required this.average,
    required this.stock,
  });

  factory _LedgerColumns.of(double width) => width >= 620
      ? const _LedgerColumns._(
          date: 78,
          quantity: 58,
          cost: 92,
          average: 96,
          stock: 60,
        )
      : const _LedgerColumns._(
          date: 68,
          quantity: 40,
          cost: 64,
          average: 78,
          stock: 50,
        );

  final double date;
  final double quantity;
  final double cost;
  final double average;
  final double stock;

  Widget row({
    required Widget date,
    required Widget movement,
    required Widget quantity,
    required Widget cost,
    required Widget average,
    required Widget stock,
  }) =>
      Row(
        children: [
          SizedBox(width: this.date, child: date),
          Expanded(child: movement),
          SizedBox(width: this.quantity, child: quantity),
          SizedBox(width: this.cost, child: cost),
          SizedBox(width: this.average, child: average),
          SizedBox(width: this.stock, child: stock),
        ],
      );
}

/// Una cifra de la tarjeta. Nunca se corta con «…»: si no cabe, se achica.
class _LedgerCell extends StatelessWidget {
  const _LedgerCell(this.text, this.style, {this.right = false});

  final String text;
  final TextStyle style;
  final bool right;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: right ? 8 : 0, right: right ? 0 : 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: right ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(text, style: style, maxLines: 1),
        ),
      );
}

/// En el teléfono: los últimos movimientos primero y la tarjeta completa a un
/// toque.
class _RecentMovements extends StatelessWidget {
  const _RecentMovements({
    required this.card,
    required this.type,
    required this.peek,
    required this.onShowAll,
  });

  final ProductCostCard card;
  final _CostType type;
  final RecordPeekController peek;
  final VoidCallback onShowAll;

  static const int visible = 4;

  @override
  Widget build(BuildContext context) {
    final recent = card.rows.reversed.take(visible).toList();
    final note = _fichasLabel(card);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('ÚLTIMOS MOVIMIENTOS', style: type.eyebrow),
            ),
            if (note.isNotEmpty) Text(note, style: type.faint),
          ],
        ),
        const SizedBox(height: 6),
        for (final item in recent)
          RecordPeekRow(
            controller: peek,
            id: item.movementId,
            semanticLabel: _rowSemantics(item),
            minHeight: 56,
            padding: const EdgeInsets.symmetric(vertical: 8),
            builder: (context, open) => Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          item.label,
                          if (item.isPurchase && (item.counterparty ?? '').isNotEmpty)
                            _CostChartPainter._shortName(item.counterparty!),
                          if ((item.fromMergedSku ?? '').isNotEmpty) item.fromMergedSku!,
                        ].join(' · '),
                        style: item.isPurchase ? type.bodyStrong : type.body,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.isPurchase
                            ? '${_shortDate(item.occurredAt)} · a ${_money(item.unitCost)} · promedio ${_money(item.averageAfter)}'
                            : '${_shortDate(item.occurredAt)} · a ${_money(item.unitCost)} · stock ${_units(item.stockAfter)}',
                        style: type.faint.copyWith(
                          color: open ? type.onSelection : null,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _signed(item.signedQuantity),
                  style: type.rowValue.copyWith(
                    color: item.isIn ? type.ink : type.mutedInk,
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: AppButton(
            key: ProductCostView.fullCardKey,
            text: 'Tarjeta completa · ${card.rows.length} movimientos',
            type: ButtonType.outline,
            onPressed: onShowAll,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _CostSkeleton extends StatelessWidget {
  const _CostSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              VbSkeleton.block(size: 76, radius: 12),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    VbSkeleton.bar(width: 120, height: VbSkeleton.labelHeight),
                    SizedBox(height: 8),
                    VbSkeleton.bar(height: 16),
                    SizedBox(height: 8),
                    VbSkeleton.bar(width: 180),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 24),
          VbSkeleton.bar(height: 26),
          SizedBox(height: 24),
          VbSkeleton.bar(height: 120),
        ],
      ),
    );
  }
}

class _CostError extends StatelessWidget {
  const _CostError({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final type = _CostType.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('No se pudo leer la tarjeta de costo', style: type.bodyStrong),
            const SizedBox(height: 12),
            AppButton(
              text: 'Reintentar',
              type: ButtonType.outline,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
