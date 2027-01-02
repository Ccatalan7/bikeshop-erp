import 'package:flutter/material.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/figures.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/ali_offer.dart';
import '../models/stock_cart.dart';
import '../models/stock_cart_row.dart';
import '../models/stock_need_copy.dart';
import 'stock_controls.dart';
import 'stock_photo.dart';

// La tabla del carro (dueño, 2027-01-01: «tiene que verse ordenado, tiene que
// entenderse… profesional, elegante»). Una cosa es una fila, todas del mismo alto
// y con las mismas cuatro columnas: qué es y cuánto queda, cuántas se llevan y
// para cuánto alcanzan, cuánto sale cada una y el total. Lo demás se abre al
// tocarla.

String stockCartMoney(double amount) => jobStepMoney(amount.roundToDouble());

/// Los anchos de la tabla. Todo lo que va en ella calza en los mismos.
@immutable
class StockCartColumns {
  const StockCartColumns._(this.quantity, this.each, this.total);

  /// Sin lugar para todas, lo de cada una va bajo el total.
  factory StockCartColumns.of(double width) => width >= 540
      ? const StockCartColumns._(122, 88, 124)
      : const StockCartColumns._(112, 0, 108);

  final double quantity, each, total;
  static const double gap = 12;
}

/// Las cifras de una columna, a la derecha y con su segunda línea.
class StockCartFigure extends StatelessWidget {
  const StockCartFigure(
    this.value, {
    super.key,
    this.note,
    this.noteColor,
    this.strong = false,
    this.semanticsLabel,
    this.below,
  });

  final String value;
  final String? note;
  final Color? noteColor;
  final bool strong;
  final String? semanticsLabel;

  /// En vez de la nota, algo que se toca.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          value,
          textAlign: TextAlign.end,
          semanticsLabel: semanticsLabel,
          style: TextStyle(
            fontSize: strong ? 15 : 14,
            height: 1.25,
            fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
            color: scheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (note case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              note,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.25,
                color: noteColor ?? scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        if (below case final below?) below,
      ],
    );
  }
}

/// Los títulos de las columnas, una vez arriba.
class StockCartHead extends StatelessWidget {
  const StockCartHead({super.key, required this.columns});

  final StockCartColumns columns;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget title(String text, double width, TextAlign align) => Padding(
          padding: const EdgeInsets.only(left: StockCartColumns.gap),
          child: SizedBox(
            width: width,
            child: Text(text, textAlign: align, style: style),
          ),
        );
    return ExcludeSemantics(
      child: Row(children: [
        Expanded(child: Text('Producto', style: style)),
        title('Cantidad', columns.quantity, TextAlign.center),
        if (columns.each > 0) title('Cada una', columns.each, TextAlign.end),
        title('Total', columns.total, TextAlign.end),
      ]),
    );
  }
}

/// Un grupo de la tabla: qué lo junta, cuántas son y qué se hace con todas.
class StockCartGroup extends StatelessWidget {
  const StockCartGroup({
    super.key,
    required this.title,
    required this.count,
    required this.touch,
    this.action,
    this.onAction,
  });

  final String title;
  final int count;
  final bool touch;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
        ),
      ),
      child: Row(children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: title),
                TextSpan(
                  text: '  $count',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ]),
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.15,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
        if (action case final action?)
          StockCartFlush(
              child:
                  StockLink(label: action, touch: touch, onPressed: onAction)),
      ]),
    );
  }
}

/// Un enlace con su texto al ras de la columna: lo que trae a los lados para
/// tocarlo queda afuera.
class StockCartFlush extends StatelessWidget {
  const StockCartFlush({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Transform.translate(offset: const Offset(8, 0), child: child);
}

/// La foto de lo que se compra.
class StockCartPhoto extends StatelessWidget {
  const StockCartPhoto({
    super.key,
    required this.url,
    this.size = 48,
    this.isListing = false,
  });

  final String? url;
  final double size;
  final bool isListing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = this.url;
    final empty = Icon(
        isListing ? Icons.shopping_bag_outlined : Icons.inventory_2_outlined,
        size: size * 0.44,
        color: scheme.onSurfaceVariant);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(size * 0.21),
          border: Border.all(color: VinabikeThemeRoles.of(context).hairline),
        ),
        child: url == null || url.isEmpty
            ? empty
            : StockPhoto(key: ValueKey(url), url: url, fallback: empty),
      ),
    );
  }
}

/// Lo que se hace con una fila en vez de leer su total.
typedef StockCartAction = ({
  String label,
  void Function(BuildContext anchor) run,
});

/// Una cosa del carro. Se toca para ver el resto de sus datos.
class StockCartTile extends StatelessWidget {
  const StockCartTile({
    super.key,
    required this.row,
    required this.phone,
    required this.columns,
    required this.onOpen,
    this.onChanged,
    this.onToggle,
    this.onElsewhere,
    this.action,
  });

  final StockCartRow row;
  final bool phone;
  final StockCartColumns columns;
  final VoidCallback onOpen;

  /// Cambia cuántas se llevan. Lo de un trabajo no se cambia: va o no va.
  final ValueChanged<int>? onChanged;
  final VoidCallback? onToggle;

  /// Abre la otra publicación: donde conviene, o donde se compra.
  final VoidCallback? onElsewhere;

  /// Lo que hoy no se puede comprar no tiene total: tiene qué hacer.
  final StockCartAction? action;

  bool get _off => row.job?.included == false;

  @override
  Widget build(BuildContext context) => phone ? _card(context) : _line(context);

  Widget _line(BuildContext context) {
    final hair = VinabikeThemeRoles.of(context).hairline;
    Widget cell(double width, Widget child) => Padding(
          padding: const EdgeInsets.only(left: StockCartColumns.gap),
          child: SizedBox(width: width, child: child),
        );
    return DecoratedBox(
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: hair))),
      child: InkWell(
        onTap: onOpen,
        excludeFromSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              Expanded(
                child: Row(children: [
                  StockCartPhoto(
                      url: row.photoUrl, isListing: row.line.isListing),
                  const SizedBox(width: 12),
                  Expanded(child: _what(context)),
                ]),
              ),
              cell(
                columns.quantity,
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _quantity(),
                    if (_reach(context) case final reach?)
                      Padding(
                          padding: const EdgeInsets.only(top: 4), child: reach),
                  ],
                ),
              ),
              if (columns.each > 0) cell(columns.each, _each(context)),
              cell(columns.total, _total(context)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(
                    color: VinabikeThemeRoles.of(context).hairline))),
        child: InkWell(
          onTap: onOpen,
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                StockCartPhoto(
                    url: row.photoUrl, size: 54, isListing: row.line.isListing),
                const SizedBox(width: 12),
                Expanded(child: _what(context)),
              ]),
              const SizedBox(height: 9),
              Row(children: [
                _quantity(),
                const SizedBox(width: 10),
                Expanded(
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: _reach(context) ?? const SizedBox.shrink())),
                const SizedBox(width: 8),
                _total(context),
              ]),
            ]),
          ),
        ),
      );

  Widget _what(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: phone ? 13 : 12.5,
      height: 1.3,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // Lo primero es lo que falta resolver; después, lo que queda.
    final alert = row.blocked ?? row.unclear;
    final parts = [
      if (alert != null)
        TextSpan(
          text: alert,
          style: TextStyle(
              fontWeight: FontWeight.w600, color: stockUrgentInk(context)),
        ),
      if (row.left case final left?)
        TextSpan(text: '${alert == null ? '' : ' · '}$left'),
    ];
    return Semantics(
      button: true,
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // El nombre no se corta: es lo único que dice cuál es.
          Text(
            row.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: phone ? 15 : 14.5,
              height: 1.27,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
              color: _off ? scheme.onSurfaceVariant : scheme.onSurface,
            ),
          ),
          if (parts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text.rich(TextSpan(children: parts),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
            ),
          // Abre lo mismo que la fila: dice qué hay adentro que valga la pena.
          if (row.hint case final hint? when !_off)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('$hint ›',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: muted.copyWith(
                      fontWeight: FontWeight.w600, color: scheme.primary)),
            ),
        ],
      ),
    );
  }

  Widget _quantity() => onChanged == null
      ? StockOrderPill(
          quantity: row.line.quantity,
          selected: !_off,
          label: row.title,
          touch: phone,
          onPressed: onToggle ?? onOpen)
      : StockStepper(
          value: row.units,
          label: row.title,
          stepSize: row.line.packSize ?? row.buys?.step ?? 1,
          limit: row.line.isListing ? 100000 : 500,
          touch: phone,
          valueWidth: phone ? null : 40,
          removes: true,
          onChanged: onChanged);

  /// Para cuánto alcanza, con la inicial de quien cambió la cantidad.
  Widget? _reach(BuildContext context) {
    // Un trabajo necesita tres y el paquete trae cuatro.
    final reach = row.reach ??
        (row.job != null && !_off && row.units > row.line.quantity
            ? 'llegan ${row.units}'
            : null);
    final touched = stockCartTouched(row.line);
    if (reach == null && !touched) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (touched) ...[
          StockCartAuthor(row.line),
          if (reach != null) const SizedBox(width: 5),
        ],
        if (reach != null)
          Flexible(
            child: Text(
              reach,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: phone ? 13 : 12.5,
                height: 1.25,
                fontWeight: row.over ? FontWeight.w700 : FontWeight.w400,
                color: row.over
                    ? stockUrgentInk(context)
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Color? _moveInk(BuildContext context) => switch (row.change) {
        null => null,
        < 0 => stockGoodInk(context),
        _ when row.roseALot => stockUrgentInk(context),
        _ => null,
      };

  Widget _each(BuildContext context) {
    final each = row.each;
    if (each == null || action != null) {
      return Text('—',
          textAlign: TextAlign.end,
          style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant));
    }
    final text = '${row.unsure ? '≈ ' : ''}${stockCartMoney(each)}';
    return StockCartFigure(
      text,
      note: row.moved,
      noteColor: _moveInk(context),
      semanticsLabel: '$text cada una',
    );
  }

  Widget _total(BuildContext context) {
    if (action case final action?) {
      return Builder(
        builder: (anchor) => Align(
          alignment: Alignment.centerRight,
          widthFactor: phone ? 1 : null,
          child: StockCartFlush(
            child: StockLink(
              label: '${action.label} ›',
              semanticLabel: '${action.label}: ${row.title}',
              touch: phone,
              onPressed: () => action.run(anchor),
            ),
          ),
        ),
      );
    }
    final line = row.line, paid = row.paid;
    final text = _off
        ? '—'
        : paid != null
            ? '${row.unsure ? '≈ ' : ''}${stockCartMoney(paid)}'
            : line.listedTotal != null
                ? '${line.currency} ${figure(line.listedTotal!, decimals: 2)}'
                : 'Sin precio';
    final other = row.other;
    final elsewhere = other != null
        ? (
            text: 'en otra ${stockCartMoney(row.otherTotal(other))} ›',
            good: true
          )
        : row.found == null && row.instead != null && !row.isChosen
            ? (text: 'en otra tienda ›', good: false)
            : null;
    // En el teléfono y en una tabla angosta, lo de cada una va aquí.
    final each = columns.each > 0 && !phone || _off ? null : row.each;
    return StockCartFigure(
      text,
      strong: true,
      semanticsLabel: row.unsure ? '$text, por confirmar' : null,
      note: elsewhere == null && each != null && row.units > 1
          ? '${stockCartMoney(each)} c/u'
          : elsewhere == null && each != null
              ? row.moved
              : null,
      noteColor: _moveInk(context),
      below: elsewhere == null
          ? null
          : _Elsewhere(
              key: ValueKey('cart-other-${line.key}'),
              text: elsewhere.text,
              label: other == null
                  ? 'Ver la publicación'
                  : _saves(other, paid ?? 0),
              good: elsewhere.good,
              touch: phone,
              onTap: onElsewhere),
    );
  }

  String _saves(AliOtherListing other, double paid) =>
      '${stockCartMoney(paid - row.otherTotal(other))} menos en otra '
      'publicación, a ${stockCartMoney(row.otherTotal(other))}';
}

class _Elsewhere extends StatelessWidget {
  const _Elsewhere({
    super.key,
    required this.text,
    required this.label,
    required this.good,
    required this.touch,
    required this.onTap,
  });

  final String text, label;
  final bool good, touch;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: touch ? 48 : 22),
            child: Align(
              alignment: Alignment.centerRight,
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                text,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: touch ? 13 : 12.5,
                  fontWeight: FontWeight.w600,
                  color: good
                      ? stockGoodInk(context)
                      : Theme.of(context).colorScheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      );
}

/// Si la puso o la cambió una persona. Lo que sigue como lo propuso el programa
/// no lleva marca: en todas las líneas no diría nada.
bool stockCartTouched(StockCartLine line) =>
    line.revision > 0 && line.actor.isNotEmpty;

/// `Vale · 30 dic`, o `Sugerido` si nadie la tocó.
String stockCartBy(StockCartLine line) {
  if (line.revision == 0) return 'Sugerido';
  return [
    line.actor,
    if (line.updatedAt case final at?) stockDay(at, now: shopNow())
  ].join(' · ');
}

/// La marca de quien la cambió, con la fecha al pasar por encima.
class StockCartAuthor extends StatelessWidget {
  const StockCartAuthor(this.line, {super.key, this.size = 16});

  final StockCartLine line;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
      message: stockCartBy(line),
      child: ChangeSign(
          ChangeActor(kind: ChangeActorKind.person, name: line.actor),
          size: size));
}
