import 'package:flutter/material.dart';

import '../../../shared/services/image_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../../shared/widgets/vb_skeleton.dart';
import '../../../shared/widgets/vb_status_badge.dart';
import '../models/stock_movement_detail.dart';

/// Lo que la fila ya sabe del movimiento: encabeza el bloque mientras llega su
/// documento.
class StockMovementSeed {
  const StockMovementSeed({
    required this.id,
    required this.kindLabel,
    required this.occurredAt,
    this.number,
    this.counterparty,
  });

  final String id;

  /// «Compra», «Venta», «Conteo»…
  final String kindLabel;
  final DateTime occurredAt;
  final String? number;
  final String? counterparty;

  String get title => [kindLabel, if (number != null) number!].join(' ');
}

/// Un movimiento de la bodega, leído sin salir de la ficha: qué documento es,
/// qué hizo con el stock, el costo y el margen, sus líneas con foto, sus
/// totales y cómo se pagó. Sólo «Abrir …» sale a la página del documento.
class StockMovementPreview extends StatelessWidget {
  const StockMovementPreview({
    super.key,
    required this.seed,
    required this.detail,
    required this.failed,
    required this.onClose,
    required this.onRetry,
    required this.onOpenRoute,
    this.beside = true,
  });

  final StockMovementSeed seed;

  /// `null` mientras se lee.
  final StockMovementDetail? detail;
  final bool failed;
  final VoidCallback onClose;
  final VoidCallback onRetry;

  /// Cierra el bloque y abre la página (`/purchases/<id>`…).
  final ValueChanged<String> onOpenRoute;

  /// En el bloque que flota; si no, en la hoja del teléfono.
  final bool beside;

  static const Key closeKey = Key('stock-movement-preview-close');
  static const Key openKey = Key('stock-movement-preview-open');
  static const Key moreLinesKey = Key('stock-movement-preview-more-lines');
  static const Key skeletonKey = Key('stock-movement-preview-skeleton');

  @override
  Widget build(BuildContext context) {
    final type = _PreviewType.of(context);
    final detail = this.detail;
    final document = detail?.document;
    final route = document?.route;
    final lines = document?.lines ?? const <StockMovementLine>[];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!beside) _Grabber(color: type.hairline),
        _Header(
          seed: seed,
          detail: detail,
          type: type,
          onClose: onClose,
        ),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (failed)
                  _Failure(type: type, onRetry: onRetry)
                else if (detail == null)
                  _PreviewSkeleton(type: type)
                else ...[
                  _Figures(detail: detail, type: type),
                  if (lines.isNotEmpty)
                    _Lines(
                      key: ValueKey(detail.id),
                      lines: lines,
                      title:
                          document!.kind == StockMovementDocumentKind.purchase
                              ? 'Productos'
                              : 'Líneas',
                      type: type,
                    ),
                  if (document != null && document.hasMoney) ...[
                    _Totals(document: document, type: type),
                    _Payments(document: document, type: type),
                  ],
                ],
              ],
            ),
          ),
        ),
        if (route != null)
          _Footer(
            label: document!.kind == StockMovementDocumentKind.purchase
                ? 'Abrir compra'
                : 'Abrir venta',
            type: type,
            onOpen: () => onOpenRoute(route),
          )
        else if (!beside)
          SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Letra y color: los del tema, con cifras tabulares.

class _PreviewType {
  _PreviewType._({
    required this.eyebrow,
    required this.title,
    required this.lead,
    required this.meta,
    required this.figureLabel,
    required this.figure,
    required this.figureSub,
    required this.lineName,
    required this.lineMeta,
    required this.amount,
    required this.total,
    required this.action,
    required this.ink,
    required this.mutedInk,
    required this.faintInk,
    required this.positive,
    required this.negative,
    required this.pending,
    required this.accent,
    required this.selection,
    required this.onSelection,
    required this.hairline,
    required this.divider,
    required this.raised,
  });

  final TextStyle eyebrow;
  final TextStyle title;
  final TextStyle lead;
  final TextStyle meta;
  final TextStyle figureLabel;
  final TextStyle figure;
  final TextStyle figureSub;
  final TextStyle lineName;
  final TextStyle lineMeta;
  final TextStyle amount;
  final TextStyle total;
  final TextStyle action;
  final Color ink;
  final Color mutedInk;
  final Color faintInk;
  final Color positive;
  final Color negative;
  final Color pending;
  final Color accent;
  final Color selection;
  final Color onSelection;
  final Color hairline;
  final Color divider;
  final Color raised;

  static const double gutter = 20;

  static _PreviewType of(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    TextStyle style(
      double size,
      FontWeight weight,
      Color color, {
      double? spacing,
      double? height,
    }) =>
        base.copyWith(
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: spacing,
          height: height,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final ink = scheme.onSurface;
    final mutedInk = scheme.onSurfaceVariant;
    final faintInk = roles.faintForeground;
    return _PreviewType._(
      eyebrow: style(11, FontWeight.w800, faintInk, spacing: 0.9),
      title: style(20, FontWeight.w800, ink, spacing: -0.3, height: 1.2),
      lead: style(13, FontWeight.w700, ink, height: 1.3),
      meta: style(12.5, FontWeight.w600, mutedInk, height: 1.3),
      figureLabel: style(12, FontWeight.w600, mutedInk),
      figure: style(17, FontWeight.w800, ink, spacing: -0.3, height: 1.25),
      figureSub: style(12, FontWeight.w600, faintInk),
      lineName: style(13, FontWeight.w700, ink, height: 1.25),
      lineMeta: style(12, FontWeight.w600, mutedInk),
      amount: style(13, FontWeight.w800, ink),
      total: style(14.5, FontWeight.w800, ink),
      action: style(13.5, FontWeight.w800, scheme.primary),
      ink: ink,
      mutedInk: mutedInk,
      faintInk: faintInk,
      positive: roles.success.accent,
      negative: roles.danger.accent,
      pending: roles.warning.accent,
      accent: scheme.primary,
      selection: roles.selectionContainer,
      onSelection: roles.onSelectionContainer,
      hairline: scheme.outlineVariant,
      divider: roles.hairline,
      raised: scheme.surfaceContainerLow,
    );
  }
}

String _money(num value) => VbMoneyText.formatClp(value);

String _units(num value) {
  final magnitude = value.abs();
  if ((magnitude - magnitude.round()).abs() < 0.001) {
    return '${magnitude.round()}';
  }
  return magnitude
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceAll('.', ',');
}

String _signedUnits(num value) =>
    '${value < 0 ? '−' : '+'}${_units(value)} un.';

String _signedMoney(num value) =>
    value < 0 ? '−${_money(value.abs())}' : _money(value);

String _two(int value) => value.toString().padLeft(2, '0');

/// El día escrito en un documento. Los pagos que sólo guardaron el día quedaron
/// a medianoche UTC: leídos en la hora de Chile saldrían el día anterior
/// (77 de los 96 pagos a proveedores, 2026-12-14).
String _day(DateTime value) {
  final utc = value.toUtc();
  final onlyDate = utc.hour == 0 &&
      utc.minute == 0 &&
      utc.second == 0 &&
      utc.millisecond == 0 &&
      utc.microsecond == 0;
  final local = onlyDate ? utc : shopTime(value);
  return '${_two(local.day)}/${_two(local.month)}/${local.year}';
}

String _moment(DateTime value) {
  final local = shopTime(value);
  return '${_two(local.day)}/${_two(local.month)}/${local.year} '
      '${_two(local.hour)}:${_two(local.minute)}';
}

({String label, VbStatusTone tone})? _status(StockMovementDocument document) {
  final status = document.status;
  if (status == null || !document.hasMoney) return null;
  return switch (status) {
    'draft' => (label: 'Borrador', tone: VbStatusTone.neutral),
    'sent' => (label: 'Enviada', tone: VbStatusTone.info),
    'confirmed' => (label: 'Confirmada', tone: VbStatusTone.info),
    'received' => (label: 'Recibida', tone: VbStatusTone.info),
    'paid' => (label: 'Pagada', tone: VbStatusTone.success),
    'overdue' => (label: 'Vencida', tone: VbStatusTone.danger),
    'cancelled' => (label: 'Anulada', tone: VbStatusTone.neutral),
    _ => null,
  };
}

// ---------------------------------------------------------------------------

class _Grabber extends StatelessWidget {
  const _Grabber({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.seed,
    required this.detail,
    required this.type,
    required this.onClose,
  });

  final StockMovementSeed seed;
  final StockMovementDetail? detail;
  final _PreviewType type;
  final VoidCallback onClose;

  /// La segunda línea: por dónde entró o salió, quién lo hizo.
  ({IconData? icon, String text})? _context(StockMovementDetail detail) {
    final document = detail.document;
    final job = document?.job;
    if (job != null && job.number.isNotEmpty) {
      return (
        icon: Icons.build_outlined,
        text: [
          'Trabajo ${job.number}',
          if (job.subject != null) job.subject!,
        ].join(' · '),
      );
    }
    final receipt = document?.receipt;
    if (receipt != null) {
      final at = receipt.receivedAt;
      return (
        icon: null,
        text: [
          if (at != null) 'Recibida ${_moment(at)}' else 'Recibida',
          if (receipt.number != null) receipt.number!,
          if (receipt.actor != null) receipt.actor!,
        ].join(' · '),
      );
    }
    if (detail.isReversal && document != null) {
      return (
        icon: null,
        text: detail.isSale ? 'Reverso de la salida' : 'Reverso de la entrada',
      );
    }
    if (document?.kind == StockMovementDocumentKind.sale) {
      final origin = switch (document!.source) {
        'mechanic_job' => 'Taller',
        'quick_sale' => 'Venta rápida',
        'pos' => 'Punto de venta',
        'ecommerce' => 'Pedido de la tienda',
        'manual_sale' => 'Venta manual',
        _ => null,
      };
      return origin == null ? null : (icon: null, text: origin);
    }
    if (document?.kind == StockMovementDocumentKind.purchase) return null;
    if (document?.kind == StockMovementDocumentKind.reconciliation) {
      return (icon: null, text: 'Regularización de inventario');
    }
    final notes = document?.notes ?? detail.readableNotes;
    final text = [
      if (notes != null && notes.toLowerCase() != seed.kindLabel.toLowerCase())
        notes,
      if ((document?.actor ?? detail.actor) != null)
        document?.actor ?? detail.actor!,
    ].join(' · ');
    return text.isEmpty ? null : (icon: null, text: text);
  }

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    final document = detail?.document;
    final number = document?.number ?? seed.number;
    final title = number ??
        (detail == null ? seed.kindLabel : _signedUnits(detail.signedQuantity));
    final counterparty = document?.counterparty ?? seed.counterparty;
    // Una factura se nombra por su día; lo demás, por el momento en que pasó.
    final isDocument = document?.hasMoney ?? seed.number != null;
    final when = isDocument && !(detail?.isReversal ?? false)
        ? _day(document?.date ?? seed.occurredAt)
        : _moment(detail?.occurredAt ?? seed.occurredAt);
    final status = document == null ? null : _status(document);
    final extra = detail == null ? null : _context(detail);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: type.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_PreviewType.gutter, 14, 8, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (detail?.kindLabel ?? seed.kindLabel).toUpperCase(),
                      style: type.eyebrow,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title, style: type.title),
                        if (status != null)
                          VbStatusBadge(
                            label: status.label,
                            tone: status.tone,
                            large: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [if (counterparty != null) counterparty, when]
                          .join(' · '),
                      style: type.lead,
                    ),
                    if (extra != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (extra.icon != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 1, right: 6),
                              child: Icon(
                                extra.icon,
                                size: 14,
                                color: type.mutedInk,
                              ),
                            ),
                          Expanded(child: Text(extra.text, style: type.meta)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            IconButton(
              key: StockMovementPreview.closeKey,
              onPressed: onClose,
              iconSize: 20,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              color: type.mutedInk,
              tooltip: 'Cerrar',
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Las cifras del movimiento: cuánto, a qué costo y qué dejó.

class _FigureData {
  const _FigureData(this.label, this.value, this.sub, {this.color});

  final String label;
  final String value;
  final String? sub;
  final Color? color;
}

class _Figures extends StatelessWidget {
  const _Figures({required this.detail, required this.type});

  final StockMovementDetail detail;
  final _PreviewType type;

  List<_FigureData> _build() {
    final card = detail.card;
    final one = (detail.quantity - 1).abs() < 0.001;
    final stock = card == null
        ? null
        : 'stock ${_signedStock(card.stockBefore)} → '
            '${_signedStock(card.stockAfter)}';
    final units = _signedUnits(detail.signedQuantity);

    String verb() {
      if (detail.isCount) return 'Diferencia';
      if (detail.isReversal && detail.isIn) return one ? 'Volvió' : 'Volvieron';
      if (detail.isIn) return one ? 'Entró' : 'Entraron';
      return one ? 'Salió' : 'Salieron';
    }

    _FigureData average() => _FigureData(
          'Promedio',
          _money(card!.averageAfter),
          card.averageBefore == null
              ? null
              : card.averageChanged
                  ? 'antes ${_money(card.averageBefore!)}'
                  : 'sin cambio',
        );

    final figures = <_FigureData>[_FigureData(verb(), units, stock)];

    if (detail.isSale && !detail.isReversal) {
      final price = detail.soldUnitPrice;
      final margin = detail.unitMargin;
      final ratio = detail.marginRatio;
      if (price != null) {
        figures.add(
          _FigureData(
              'Vendido', _money(price), one ? 'con IVA' : 'c/u con IVA'),
        );
      }
      if (card != null) {
        figures.add(
          _FigureData(
              'Costo', _money(card.unitCost), one ? 'neto' : 'c/u neto'),
        );
        if (margin != null) {
          figures.add(
            _FigureData(
              'Margen',
              _signedMoney(margin),
              ratio == null ? null : '${(ratio * 100).round()} %',
              color: margin < 0 ? type.negative : type.positive,
            ),
          );
        } else {
          figures.add(average());
        }
      }
      return figures;
    }

    if (card == null) return figures;

    if (detail.isPurchase || detail.isReversal) {
      figures
        ..add(
          _FigureData(
            'Costo',
            _money(card.unitCost),
            detail.isReversal
                ? (detail.isSale ? 'el de la venta' : 'el de la compra')
                : 'neto',
          ),
        )
        ..add(average());
      return figures;
    }

    final value = card.unitCost * detail.signedQuantity;
    figures
      ..add(
        _FigureData(
          'Costo',
          _money(card.unitCost),
          card.costSource == 'opening' ? 'de partida' : 'promedio',
        ),
      )
      ..add(_FigureData('Valor', _signedMoney(value), 'neto'));
    return figures;
  }

  static String _signedStock(double value) =>
      '${value < 0 ? '−' : ''}${_units(value)}';

  @override
  Widget build(BuildContext context) {
    final figures = _build();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: type.raised,
        border: Border(bottom: BorderSide(color: type.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: _PreviewType.gutter,
          vertical: 12,
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < figures.length; i++) ...[
                if (i > 0)
                  Container(
                    width: 1,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: type.divider,
                  ),
                Expanded(child: _FigureCell(data: figures[i], type: type)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FigureCell extends StatelessWidget {
  const _FigureCell({required this.data, required this.type});

  final _FigureData data;
  final _PreviewType type;

  @override
  Widget build(BuildContext context) {
    Widget line(String text, TextStyle style) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(text, style: style, maxLines: 1),
        );
    return Semantics(
      label: [
        '${data.label} ${data.value}',
        if (data.sub != null) data.sub!,
      ].join(', '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(data.label, type.figureLabel),
          const SizedBox(height: 2),
          line(data.value, type.figure.copyWith(color: data.color)),
          if (data.sub != null) ...[
            const SizedBox(height: 2),
            line(data.sub!, type.figureSub),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Las líneas del documento: la del producto primero, el resto plegado si es
// largo.

class _Lines extends StatefulWidget {
  const _Lines({
    super.key,
    required this.lines,
    required this.title,
    required this.type,
  });

  final List<StockMovementLine> lines;
  final String title;
  final _PreviewType type;

  /// Con una más que esto ya se pliega: plegar una sola línea no ahorra nada.
  static const int folded = 6;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    final ordered = [
      ...widget.lines.where((line) => line.isCurrent),
      ...widget.lines.where((line) => !line.isCurrent),
    ];
    final hidden = _showAll || ordered.length <= _Lines.folded + 1
        ? 0
        : ordered.length - _Lines.folded;
    final visible = ordered.take(ordered.length - hidden).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _PreviewType.gutter,
            14,
            _PreviewType.gutter,
            6,
          ),
          child: Text(
            '${widget.title.toUpperCase()}   ${ordered.length}',
            style: type.eyebrow,
          ),
        ),
        for (var i = 0; i < visible.length; i++)
          _Line(
            line: visible[i],
            type: type,
            divider: i < visible.length - 1 &&
                !visible[i].isCurrent &&
                !visible[i + 1].isCurrent,
          ),
        if (hidden > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding:
                  const EdgeInsets.fromLTRB(_PreviewType.gutter - 8, 2, 8, 6),
              child: TextButton(
                key: StockMovementPreview.moreLinesKey,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: type.action,
                  foregroundColor: type.accent,
                ),
                onPressed: () => setState(() => _showAll = true),
                child: Text('$hidden más'),
              ),
            ),
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.line, required this.type, required this.divider});

  final StockMovementLine line;
  final _PreviewType type;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final price = line.unitPrice;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          _Photo(line: line, type: type),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  style: type.lineName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  price == null
                      ? _units(line.quantity)
                      : '${_units(line.quantity)} × ${_money(price)}',
                  style: type.lineMeta.copyWith(
                    color: line.isCurrent ? type.onSelection : null,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(_money(line.amount), style: type.amount),
        ],
      ),
    );
    if (line.isCurrent) {
      return Stack(
        children: [
          ColoredBox(
            color: type.selection,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _PreviewType.gutter,
              ),
              child: row,
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: type.accent),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _PreviewType.gutter),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border:
              divider ? Border(bottom: BorderSide(color: type.divider)) : null,
        ),
        child: row,
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.line, required this.type});

  final StockMovementLine line;
  final _PreviewType type;

  static const double size = 40;

  @override
  Widget build(BuildContext context) {
    final url = line.imageUrl;
    final icon = Center(
      child: Icon(
        line.isService ? Icons.build_outlined : Icons.inventory_2_outlined,
        size: 18,
        color: type.faintInk,
      ),
    );
    final hasPhoto = url != null && !line.isService;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          // Las fotos de catálogo vienen sobre blanco: el marco blanco las
          // deja leerse igual en claro y en oscuro.
          color: hasPhoto ? Colors.white : type.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: type.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: hasPhoto
            ? ImageService.buildCachedImage(
                imageUrl: url,
                width: size,
                height: size,
                fit: BoxFit.contain,
                placeholder: const SizedBox.shrink(),
                errorWidget: icon,
              )
            : icon,
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _Totals extends StatelessWidget {
  const _Totals({required this.document, required this.type});

  final StockMovementDocument document;
  final _PreviewType type;

  @override
  Widget build(BuildContext context) {
    return _Band(
      type: type,
      children: [
        if (document.discount >= 0.5)
          _MoneyRow(
            label: 'Descuento',
            value: '−${_money(document.discount)}',
            type: type,
          ),
        _MoneyRow(label: 'Neto', value: _money(document.net), type: type),
        _MoneyRow(label: 'IVA', value: _money(document.tax), type: type),
        _MoneyRow(
          label: 'Total',
          value: _money(document.total),
          type: type,
          strong: true,
        ),
      ],
    );
  }
}

class _Payments extends StatelessWidget {
  const _Payments({required this.document, required this.type});

  final StockMovementDocument document;
  final _PreviewType type;

  @override
  Widget build(BuildContext context) {
    final pending = document.balance >= 0.5 &&
        document.status != 'draft' &&
        document.status != 'cancelled';
    if (document.payments.isEmpty && !pending) return const SizedBox.shrink();
    return _Band(
      type: type,
      children: [
        for (final payment in document.payments)
          _MoneyRow(
            label: [
              payment.method ?? 'Pago',
              if (payment.date != null) _day(payment.date!),
            ].join(' · '),
            value: _money(payment.amount),
            type: type,
            strongValue: true,
          ),
        if (pending)
          _MoneyRow(
            label: document.kind == StockMovementDocumentKind.purchase
                ? 'Por pagar'
                : 'Por cobrar',
            value: _money(document.balance),
            type: type,
            strongValue: true,
            color: type.pending,
          ),
      ],
    );
  }
}

class _Band extends StatelessWidget {
  const _Band({required this.type, required this.children});

  final _PreviewType type;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: type.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _PreviewType.gutter,
            vertical: 10,
          ),
          child: Column(children: children),
        ),
      );
}

class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.label,
    required this.value,
    required this.type,
    this.strong = false,
    this.strongValue = false,
    this.color,
  });

  final String label;
  final String value;
  final _PreviewType type;
  final bool strong;
  final bool strongValue;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final labelStyle = strong ? type.total : type.meta;
    final valueStyle = strong
        ? type.total
        : strongValue
            ? type.amount
            : type.meta;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: labelStyle.copyWith(color: color)),
            ),
            const SizedBox(width: 12),
            Text(value, style: valueStyle.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.label,
    required this.type,
    required this.onOpen,
  });

  final String label;
  final _PreviewType type;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: type.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: StockMovementPreview.openKey,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: type.action,
                foregroundColor: type.accent,
              ),
              onPressed: onOpen,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label),
                  const SizedBox(width: 8),
                  const Icon(Icons.open_in_new_rounded, size: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _PreviewSkeleton extends StatelessWidget {
  const _PreviewSkeleton({required this.type});

  final _PreviewType type;

  @override
  Widget build(BuildContext context) {
    Widget figure() => const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VbSkeleton.bar(width: 48, height: VbSkeleton.labelHeight),
              SizedBox(height: 9),
              VbSkeleton.bar(width: 72, height: 15),
              SizedBox(height: 9),
              VbSkeleton.bar(width: 56, height: VbSkeleton.labelHeight),
            ],
          ),
        );
    Widget line() => const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              VbSkeleton.block(size: _Photo.size, radius: 8),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    VbSkeleton.bar(width: 190),
                    SizedBox(height: 8),
                    VbSkeleton.bar(width: 84, height: VbSkeleton.labelHeight),
                  ],
                ),
              ),
              SizedBox(width: 12),
              VbSkeleton.bar(width: 56),
            ],
          ),
        );
    return ExcludeSemantics(
      key: StockMovementPreview.skeletonKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: type.raised,
              border: Border(bottom: BorderSide(color: type.divider)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _PreviewType.gutter,
                vertical: 16,
              ),
              child: Row(children: [figure(), figure(), figure()]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              _PreviewType.gutter,
              14,
              _PreviewType.gutter,
              14,
            ),
            child: Column(children: [line(), line(), line()]),
          ),
        ],
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.type, required this.onRetry});

  final _PreviewType type;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(_PreviewType.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('No se pudo leer el movimiento', style: type.lead),
          const SizedBox(height: 12),
          AppButton(
            text: 'Reintentar',
            type: ButtonType.outline,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
