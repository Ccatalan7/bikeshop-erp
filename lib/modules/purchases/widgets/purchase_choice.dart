import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/error_words.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_more_menu.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../models/purchase_card.dart';
import '../models/stock_cart_row.dart';
import '../models/stock_need_copy.dart';
import 'stock_cart_detail.dart' show StockCartCheaper;
import 'stock_cart_table.dart';
import 'stock_controls.dart';

/// Lo que se puede hacer con las opciones de una cosa.
@immutable
class PurchaseChoices {
  const PurchaseChoices({
    required this.load,
    required this.say,
    required this.retire,
    required this.open,
  });

  final Future<PurchaseCard> Function() load;
  final Future<PurchaseCard> Function(PurchaseOption option, PurchaseSay say)
      say;
  final Future<PurchaseCard> Function(String lessonId) retire;
  final void Function(Uri url) open;
}

/// Cómo se elige una cosa del carro: la que se compra y por qué, qué más calza, qué
/// tiene que cumplir y lo que se ha aprendido comprándola.
class PurchaseChoice extends StatefulWidget {
  const PurchaseChoice({
    super.key,
    required this.row,
    required this.choices,
    required this.onOpen,
    required this.onElsewhere,
    required this.onRemove,
  });

  final StockCartRow row;
  final PurchaseChoices choices;
  final VoidCallback? onOpen, onElsewhere, onRemove;

  @override
  State<PurchaseChoice> createState() => _PurchaseChoiceState();
}

class _PurchaseChoiceState extends State<PurchaseChoice> {
  static const _few = 4;

  PurchaseCard? _card;
  String? _failure;
  bool _all = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _act(widget.choices.load);
  }

  /// Lee o cambia la ficha. Falso si no se pudo.
  Future<bool> _act(Future<PurchaseCard> Function() ask) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final card = await ask();
      if (!mounted) return true;
      setState(() {
        _card = card;
        _failure = null;
      });
      return true;
    } catch (error) {
      if (mounted) setState(() => _failure = errorSentence(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _leave(VoidCallback? run) {
    Navigator.of(context).pop();
    run?.call();
  }

  Future<void> _use(PurchaseOption option) async {
    final done = await _act(() => widget.choices.say(option, PurchaseSay.use));
    if (done && mounted) Navigator.of(context).pop();
  }

  PurchaseOption? get _bought {
    final bought = widget.row.bought;
    return _card?.options
        .where((option) =>
            option.itemId == bought?.itemId && option.skuId == bought?.skuId)
        .firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final row = widget.row, card = _card;
    final alert = row.blocked ?? row.unclear;
    return LayoutBuilder(builder: (context, room) {
      final wide = room.maxWidth >= 820;
      final side = card == null || card.isEmpty && card.lessons.isEmpty
          ? null
          : _Learned(
              card: card,
              bought: _bought,
              onRetire:
                  _busy ? null : (id) => _act(() => widget.choices.retire(id)));
      final main = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Chosen(row: row, option: _bought, touch: !wide),
          if (row.other != null && widget.onElsewhere != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: StockCartCheaper(row,
                  onTap: () => _leave(widget.onElsewhere)),
            ),
          if (_failure case final failure?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(failure,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.error)),
            ),
          if (card == null && _busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                  child: SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4))),
            )
          else if (card != null)
            ..._others(context, card, wide: wide),
          if (!wide && side != null) ...[const SizedBox(height: 22), side],
        ],
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration:
                BoxDecoration(border: Border(bottom: BorderSide(color: hair))),
            padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 14, 8, 13),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(row.title,
                          style: TextStyle(
                              fontSize: 17.5,
                              height: 1.25,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.25,
                              color: scheme.onSurface)),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(children: [
                        if (alert != null)
                          TextSpan(
                              text: alert,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: stockUrgentInk(context))),
                        if (row.left case final left?)
                          TextSpan(text: alert == null ? left : ' · $left'),
                        if (row.reach case final reach?)
                          TextSpan(text: ' · alcanza $reach'),
                      ]),
                      style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                  tooltip: 'Cerrar',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop()),
            ]),
          ),
          Flexible(
            child: wide && side != null
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 18, 20, 16),
                              child: main),
                        ),
                        Container(
                          width: 276,
                          decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              border: Border(left: BorderSide(color: hair))),
                          child: SingleChildScrollView(
                              padding:
                                  const EdgeInsets.fromLTRB(18, 18, 18, 16),
                              child: side),
                        ),
                      ],
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: main),
          ),
          Container(
            decoration:
                BoxDecoration(border: Border(top: BorderSide(color: hair))),
            padding: const EdgeInsets.fromLTRB(12, 11, 20, 13),
            child: Row(children: [
              if (widget.onRemove != null)
                StockLink(
                    label: 'Sacar del carro',
                    touch: !wide,
                    onPressed: () => _leave(widget.onRemove)),
              const Spacer(),
              if (widget.onOpen != null)
                VbButton(
                    label: 'Ver en AliExpress',
                    variant: VbButtonVariant.secondary,
                    onPressed: () => _leave(widget.onOpen)),
            ]),
          ),
        ],
      );
    });
  }

  List<Widget> _others(BuildContext context, PurchaseCard card,
      {required bool wide}) {
    final others = card.others(except: widget.row.bought?.itemId);
    if (others.isEmpty) return const [];
    final scheme = Theme.of(context).colorScheme;
    final shown = _all ? others : others.take(_few).toList();
    final more = others.length - shown.length;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 2),
        child: Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'También calzan'),
            TextSpan(
                text: '  ${others.length}',
                style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant)),
          ]),
          style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface),
        ),
      ),
      if (wide) const _Head(),
      for (final option in shown)
        _OptionTile(
          key: ValueKey('option-${option.itemId}'),
          option: option,
          wide: wide,
          onUse: _busy ? null : () => _use(option),
          actions: [
            VbMoreAction('Ver en AliExpress',
                () => _leave(() => widget.choices.open(option.url)),
                icon: Icons.open_in_new),
            VbMoreAction(
                'No calza',
                () => _act(
                    () => widget.choices.say(option, PurchaseSay.doesNotFit)),
                icon: Icons.block,
                startsGroup: true),
            VbMoreAction(
                'No comprar ${option.brand ?? 'sin marca'}',
                () => _act(
                    () => widget.choices.say(option, PurchaseSay.notThisBrand)),
                icon: Icons.label_off_outlined),
            VbMoreAction(
                'No comprar en ${option.store ?? 'esa tienda'}',
                () => _act(
                    () => widget.choices.say(option, PurchaseSay.notThisStore)),
                icon: Icons.store_outlined),
          ],
        ),
      if (more > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: Transform.translate(
            offset: const Offset(-8, 0),
            child: StockLink(
                label: more == 1 ? 'Ver la otra ›' : 'Ver las otras $more ›',
                touch: !wide,
                onPressed: () => setState(() => _all = true)),
          ),
        ),
    ];
  }
}

String _reviews(int value) => '${aliThousands(value)} '
    '${value == 1 ? 'reseña' : 'reseñas'}';
String _stars(double value) => '${stockNumber(value)} ★';
String _units(int value) => '$value ${value == 1 ? 'unidad' : 'unidades'}';

/// La que se compra: marca, con qué antecedentes y cuánto sale.
class _Chosen extends StatelessWidget {
  const _Chosen({required this.row, required this.option, required this.touch});

  final StockCartRow row;
  final PurchaseOption? option;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
        fontSize: 13,
        height: 1.4,
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    final offer = row.offer, option = this.option, bought = row.bought;
    final brand = option?.brand ?? bought?.brand;
    final rating = option?.rating ?? bought?.rating;
    final store = bought?.store, paid = row.paid, each = row.each;
    final variant = bought?.variant == null ? '' : aliOption(bought!.variant!);
    final days = stockDays(row.arrivesFrom, row.arrivesTo);
    final what = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
            row.isSkipped
                ? 'No va esta vez'
                : row.isOut
                    ? 'Hoy no se puede comprar'
                    : 'Se compra',
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: row.isOut ? stockUrgentInk(context) : scheme.primary)),
        const SizedBox(height: 2),
        Text(
            [
              brand ?? row.productName ?? row.title,
              if (option?.material case final material?) material,
            ].join(' · '),
            style: TextStyle(
                fontSize: 15.5,
                height: 1.25,
                fontWeight: FontWeight.w800,
                color: scheme.onSurface)),
        const SizedBox(height: 2),
        if (rating != null)
          Text(
              [
                _stars(rating),
                if ((option?.reviews ?? 0) > 0) _reviews(option!.reviews),
                if ((option?.sold ?? 0) > 0)
                  '${aliThousands(option!.sold)}${option.sold < 500 ? '' : '+'} '
                      'vendidas',
              ].join(' · '),
              style: muted),
        if (store != null || days != null)
          Text(
              [
                if (store != null) store,
                if (days != null) 'llega $days',
              ].join(' · '),
              style: muted),
        if (variant.isNotEmpty) Text(variant, style: muted),
      ],
    );
    final money = paid == null || row.isOut
        ? null
        : Column(
            crossAxisAlignment:
                touch ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            children: [
              Text(stockCartMoney(paid),
                  style: TextStyle(
                      fontSize: 22,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 2),
              Text(
                  [
                    _units(row.units),
                    if (each != null && row.units > 1)
                      '${stockCartMoney(each)} cada una',
                  ].join(' · '),
                  style: muted),
              if (row.packs case final packs?) Text(packs, style: muted),
            ],
          );
    final usual = offer?.usual;
    // Lo que costaba otra marca no dice si ésta subió.
    final before = row.isChosen ? null : row.before;
    final under = [
      if (usual != null)
        [
          'En vez de ${usual.brand ?? 'la de siempre'}',
          if (usual.unitCost case final cost?)
            'a ${stockCartMoney(cost * row.withoutCoupon)} cada una',
        ].join(', ')
      else if (before != null)
        'Antes ${before.value} cada una'
            '${before.note == null ? '' : ', ${before.note}'}',
      if (row.instead?.why ?? offer?.why case final why?) why,
      if (row.priceNote case final note?) note,
      if (row.instead?.freeOver ?? offer?.freeOver case final over?)
        'envío gratis desde ${stockCartMoney(over)}'
      else if (row.instead?.shippingCost ?? offer?.shippingCost
          case final cost?)
        cost > 0 ? 'envío ${stockCartMoney(cost)}' : 'envío incluido',
      if (stockCartTouched(row.line)) stockCartBy(row.line),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
              color: row.isOut
                  ? scheme.surfaceContainerLow
                  : VinabikeThemeRoles.of(context).selectionContainer,
              borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                StockCartPhoto(
                    url: bought?.photoUrl ?? option?.photoUrl ?? row.photoUrl,
                    size: 64),
                const SizedBox(width: 14),
                Expanded(child: what),
                if (money != null && !touch) ...[
                  const SizedBox(width: 14),
                  money,
                ],
              ]),
              if (money != null && touch)
                Padding(padding: const EdgeInsets.only(top: 10), child: money),
            ],
          ),
        ),
        if (under.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 9, 4, 0),
            child: Text(under.join(' · '), style: muted),
          ),
      ],
    );
  }
}

/// Anchos de la tabla de opciones.
const _brings = 104.0, _each = 84.0, _record = 104.0, _grade = 62.0;

class _Head extends StatelessWidget {
  const _Head();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.onSurfaceVariant);
    Widget cell(double width, String text) => SizedBox(
        width: width,
        child: Text(text, textAlign: TextAlign.right, style: style));
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Row(children: [
        Expanded(child: Text('Marca', style: style)),
        cell(_brings, 'Trae'),
        cell(_each, 'Cada una'),
        cell(_record, 'Opiniones'),
        cell(_grade, 'Calidad'),
        const SizedBox(width: 126),
      ]),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    super.key,
    required this.option,
    required this.wide,
    required this.onUse,
    required this.actions,
  });

  final PurchaseOption option;
  final bool wide;
  final VoidCallback? onUse;
  final List<VbMoreAction> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
        fontSize: 12.5,
        height: 1.35,
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    final strong = TextStyle(
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()]);
    // «Sin marca» ya lo dice todo; «Marca nueva» es la que el taller no ha vendido.
    final tag = option.doubt != null
        ? 'En duda'
        : option.isTrusted || option.brand == null
            ? null
            : 'Marca nueva';
    final grade = option.grade == null ? '–' : stockNumber(option.grade!);
    final name = Text.rich(
      TextSpan(children: [
        TextSpan(text: option.brand ?? 'Sin marca'),
        if (tag != null)
          TextSpan(
              text: '  $tag',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: stockUrgentInk(context))),
      ]),
      style: strong,
    );
    final use = VbButton(
        label: 'Usar',
        variant: VbButtonVariant.secondary,
        density: wide ? VbDensity.compact : null,
        semanticLabel: 'Usar ${option.brand ?? 'sin marca'}',
        onPressed: onUse);
    final more = VbMoreMenu(
        tooltip: 'Más de ${option.brand ?? 'esta opción'}', actions: actions);
    Widget cell(double width, String top, [String? under]) => SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(top, style: strong),
              if (under != null) Text(under, style: muted),
            ],
          ),
        );
    return Container(
      decoration: BoxDecoration(
          border: Border(
              top: BorderSide(color: VinabikeThemeRoles.of(context).hairline))),
      padding: EdgeInsets.symmetric(vertical: wide ? 9 : 11),
      child: wide
          ? Row(children: [
              StockCartPhoto(url: option.photoUrl, size: 42),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    name,
                    if (option.doubt ?? option.material case final said?)
                      Text(said,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: muted),
                  ],
                ),
              ),
              cell(_brings, _units(option.brings),
                  option.brings == 1 ? null : stockCartMoney(option.total)),
              cell(_each, stockCartMoney(option.each),
                  option.shipping > 0 ? 'con envío' : null),
              cell(
                  _record,
                  option.rating == null ? '–' : _stars(option.rating!),
                  option.reviews > 0 ? _reviews(option.reviews) : null),
              cell(_grade, grade),
              SizedBox(
                width: 126,
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [use, more]),
              ),
            ])
          : Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                StockCartPhoto(url: option.photoUrl, size: 48),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      name,
                      Text(
                          [
                            if (option.doubt ?? option.material case final x?)
                              x,
                            _units(option.brings),
                            'calidad $grade',
                          ].join(' · '),
                          style: muted),
                      if (option.rating case final rating?)
                        Text(
                            [
                              _stars(rating),
                              if (option.reviews > 0) _reviews(option.reviews),
                            ].join(' · '),
                            style: muted),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(stockCartMoney(option.each), style: strong),
                    Text(option.shipping > 0 ? 'c/u con envío' : 'cada una',
                        style: muted),
                  ],
                ),
              ]),
              Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [more, use]),
            ]),
    );
  }
}

/// Qué tiene que cumplir, qué se evita y lo que ya se sabe de comprarla.
class _Learned extends StatelessWidget {
  const _Learned(
      {required this.card, required this.bought, required this.onRetire});

  final PurchaseCard card;
  final PurchaseOption? bought;
  final ValueChanged<String>? onRetire;

  /// Lo que dicen las cuentas: no se quita, cambia solo.
  List<({String title, String detail})> get _known {
    final total = card.sold.fold<int>(0, (sum, entry) => sum + entry.units);
    final many = card.paid.where((entry) => entry.packs >= 3).firstOrNull;
    return [
      if (card.sold.length > 1)
        (
          title: '${card.sold.first.brand} se vende más',
          detail: '${card.sold.first.units} de $total en el año'
        ),
      if (bought case final bought? when bought.arrived > 0)
        (
          title: '${bought.store ?? 'La tienda'} cumple',
          detail: bought.arrived == 1
              ? '1 pedido, llegó'
              : '${bought.arrived} pedidos, llegaron'
        ),
      if (many != null && many.off >= 0.03)
        (
          title: 'De a 3 o más baja otro ${(many.off * 100).round()} %',
          detail: 'Aparte del cupón, en ${many.lines} cosas ya pagadas'
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = TextStyle(
        fontSize: 14.5, fontWeight: FontWeight.w800, color: scheme.onSurface);
    final muted = TextStyle(
        fontSize: 12.5,
        height: 1.35,
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    Widget points(String label, List<String> entries, IconData icon,
            {required Color mark, required Color ink}) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: title),
          const SizedBox(height: 6),
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3.5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(icon, size: 16, color: mark)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(entry,
                          style: TextStyle(
                              fontSize: 13.5, height: 1.35, color: ink))),
                ],
              ),
            ),
        ]);
    final known = _known;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (card.must.isNotEmpty)
          points('Tiene que cumplir', card.must, Icons.check,
              mark: stockGoodInk(context), ink: scheme.onSurface),
        if (card.avoid.isNotEmpty) ...[
          const SizedBox(height: 18),
          points('Se evita', card.avoid, Icons.close,
              mark: scheme.onSurfaceVariant, ink: scheme.onSurfaceVariant),
        ],
        if (known.isNotEmpty || card.lessons.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Lo aprendido', style: title),
          for (final lesson in card.lessons)
            Row(children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(lesson.says,
                          style: TextStyle(
                              fontSize: 13.5,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface)),
                      if (lesson.isClaude || lesson.by != null)
                        Text(lesson.isClaude ? 'Claude' : lesson.by!,
                            style: muted),
                      if (lesson.against case final against?)
                        Text(against,
                            style: muted.copyWith(
                                fontWeight: FontWeight.w600,
                                color: stockUrgentInk(context))),
                    ],
                  ),
                ),
              ),
              IconButton(
                  tooltip: 'Olvidar',
                  icon: Icon(Icons.close,
                      size: 17, color: scheme.onSurfaceVariant),
                  onPressed:
                      onRetire == null ? null : () => onRetire!(lesson.id)),
            ]),
          for (final entry in known)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.title,
                      style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface)),
                  Text(entry.detail, style: muted),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
