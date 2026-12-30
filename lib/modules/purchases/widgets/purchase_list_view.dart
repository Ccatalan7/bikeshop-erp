import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/guides/app_guide.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_more_menu.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../accounting/models/cash_count_copy.dart' show cashSinceDay;
import '../../accounting/models/expense_page.dart' show ExpenseMonth;
import '../../accounting/widgets/expense_rows.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../sales/models/sales_invoice_reading.dart' show invoiceDay;
import '../models/purchase_invoice.dart';
import '../models/purchase_reading.dart';
import '../models/supplier_box.dart';
import '../models/supplier_box_copy.dart';
import 'supplier_avatar.dart';

final NumberFormat _count = NumberFormat.decimalPattern('es_CL');

/// Lo que se lee en una fila, y lo que traía, también se busca.
const purchaseSearchHint = 'Proveedor, producto o número';

/// Las compras, por mes (2026-12-29): a quién, qué traía y cuánto. Sólo se marca la
/// que pide algo —sin recibir, por pagar, un borrador—; pagada y recibida es lo
/// normal y no lleva marca.
///
/// Arriba de todo, lo que ya llegó al taller sin ingresar y lo que falta por llegar,
/// pedido o ya comprado. Buscar un producto muestra cada vez que se compró, cuántas y
/// a cuánto salió cada una: ese costo va en el lugar del total.
///
/// Mide el lugar que tiene y no la ventana: al lado de una compra abierta, o en el
/// teléfono, la fila es de tres renglones.
class PurchaseListView extends StatelessWidget {
  const PurchaseListView({
    super.key,
    required this.list,
    required this.boxes,
    required this.now,
    required this.search,
    required this.filter,
    required this.sort,
    required this.logoOf,
    required this.onFilter,
    required this.onSort,
    required this.onClear,
    required this.onOpen,
    required this.onOpenBox,
    required this.onNew,
    required this.onRefresh,
    this.controller,
    this.selectedId,
    this.failed = false,
    this.beside = false,
    this.shellHeader = false,
  });

  /// Nula mientras se lee.
  final PurchaseList? list;
  final SupplierBoxes boxes;
  final DateTime now;
  final TextEditingController search;
  final PurchaseFilter? filter;
  final PurchaseSort sort;

  /// El logo de un proveedor, por su nombre.
  final String? Function(String supplier) logoOf;
  final ValueChanged<PurchaseFilter?> onFilter;
  final ValueChanged<PurchaseSort> onSort;
  final VoidCallback onClear;
  final ValueChanged<PurchaseInvoice> onOpen;

  /// La caja de un pedido.
  final ValueChanged<String> onOpenBox;
  final VoidCallback onNew;
  final Future<void> Function() onRefresh;
  final ScrollController? controller;
  final String? selectedId;
  final bool failed;

  /// Al lado de una compra abierta: sin título ni botón, que ya están en la otra
  /// mitad.
  final bool beside;

  /// El título, el buscador y «⋯» ya van en la cabecera del teléfono.
  final bool shellHeader;

  bool get _isSearching => search.text.trim().isNotEmpty;
  bool get _narrowed => filter != null || _isSearching;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final room = ExpenseRoom.of(box.maxWidth);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!shellHeader)
            beside ? _asideHeader() : _header(context, box.maxWidth),
          if (shellHeader && _pending != null && !_isSearching)
            Padding(
              padding: EdgeInsets.fromLTRB(room.side - 8, 6, room.side, 0),
              child: Align(
                  alignment: Alignment.centerLeft, child: _pendingButton()),
            ),
          if (failed) _Failed(room: room, onRetry: onRefresh),
          if (_narrowed && list != null) _found(context, room),
          Expanded(child: _rows(context, room)),
        ],
      );
    });
  }

  // ───────────── Arriba ─────────────

  Widget _header(BuildContext context, double width) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text('Facturas de compra',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800)),
        ),
        Text(purchaseListSaid(list, failed: failed),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    final create = VbButton(
      key: const ValueKey('purchases-new'),
      label: 'Nueva compra',
      icon: Icons.add,
      density: VbDensity.comfortable,
      onPressed: onNew,
    );
    final pending = _pending == null ? null : _pendingButton();
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
      ),
      child: width < 860
          ? Column(children: [
              Row(children: [
                Expanded(child: name),
                const SizedBox(width: 12),
                create,
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _searchField()),
                if (pending != null) ...[const SizedBox(width: 6), pending],
                const AppGuideButton(AppGuide.purchases, compact: true),
                _more(),
              ]),
            ])
          : Row(children: [
              name,
              const SizedBox(width: 28),
              Expanded(child: _searchField()),
              if (pending != null) ...[const SizedBox(width: 6), pending],
              const SizedBox(width: 4),
              const AppGuideButton(AppGuide.purchases, compact: true),
              _more(),
              const SizedBox(width: 8),
              create,
            ]),
    );
  }

  Widget _asideHeader() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [Expanded(child: _searchField()), _more()]),
            if (_pending != null && !_isSearching) ...[
              const SizedBox(height: 6),
              _pendingButton(),
            ],
          ],
        ),
      );

  Widget _searchField() => VbSearchField(
        fieldKey: const ValueKey('purchases-search'),
        controller: search,
        hint: purchaseSearchHint,
        semanticLabel: 'Buscar compras',
        height: 42,
      );

  /// Lo que pide algo, si hay. Puesto otro filtro, ése se dice abajo y éste sobra.
  ({String text, PurchaseFilter filter})? get _pending {
    final pending = list?.pending;
    return pending == null || (filter != null && filter != pending.filter)
        ? null
        : pending;
  }

  Widget _pendingButton() {
    final pending = _pending!;
    final isOn = filter == pending.filter;
    return VbButton(
      key: const ValueKey('purchases-pending'),
      label: pending.text,
      variant: isOn ? VbButtonVariant.secondary : VbButtonVariant.text,
      onPressed: () => onFilter(isOn ? null : pending.filter),
    );
  }

  Widget _more() => PurchaseListMenu(
        list: list,
        filter: filter,
        sort: sort,
        onFilter: onFilter,
        onSort: onSort,
        onRefresh: onRefresh,
        onNew: beside ? onNew : null,
      );

  /// Cuántas calzan, y cómo se vuelve a verlas todas.
  Widget _found(BuildContext context, ExpenseRoom room) {
    final theme = Theme.of(context);
    final many = list!.rows.length;
    final said = many == 1 ? '1 compra' : '${_count.format(many)} compras';
    final words = PurchaseSearch(search.text);
    final byProduct = list!.rows.any((one) => words.found(one).isNotEmpty);
    return Padding(
      padding: EdgeInsets.fromLTRB(room.side, 6, room.side - 8, 0),
      child: Row(children: [
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: filter == null ? said : '${filter!.label}: $said',
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
              // Se dice una vez y no en cada fila.
              if (byProduct)
                TextSpan(
                    text: ' · costo sin IVA',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        VbButton(
          key: const ValueKey('purchases-clear'),
          label: 'Limpiar',
          variant: VbButtonVariant.text,
          onPressed: onClear,
        ),
      ]),
    );
  }

  // ───────────── Las filas ─────────────

  Widget _rows(BuildContext context, ExpenseRoom room) {
    final list = this.list;
    if (list == null) {
      return failed
          ? const SizedBox.shrink()
          : const Center(child: BrandedLoading());
    }
    final words = PurchaseSearch(search.text);
    final here = [
      for (final box in boxes.here)
        if (filter == null && words.matchesOrder(box.supplier, box.ref)) box,
    ];
    final coming = [
      for (final box in boxes.coming)
        if (filter == null && words.matchesOrder(box.supplier, box.ref)) box,
    ];
    // Buscando, una ya comprada sale entre las compras.
    final bought = _narrowed ? const <PurchaseInvoice>[] : list.coming;
    final waiting = [
      if (here.isNotEmpty) ...[
        _GroupTitle('En el taller, sin ingresar', room: room),
        for (final box in here) _arrived(box, room),
      ],
      if (coming.isNotEmpty || bought.isNotEmpty) ...[
        _GroupTitle('En camino', room: room, isFirst: here.isEmpty),
        for (final box in coming) _coming(box, room),
        for (final purchase in bought) _awaited(purchase, room),
      ],
    ];
    final rows = ListView.builder(
      key: PageStorageKey(('purchases', filter, sort)),
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: shellHeader ? 96 : 32),
      itemCount: waiting.length +
          (list.rows.isNotEmpty ? list.rows.length : (waiting.isEmpty ? 1 : 0)),
      itemBuilder: (context, index) {
        if (index < waiting.length) return waiting[index];
        if (list.rows.isEmpty) return _empty(context);
        return _row(context, index - waiting.length,
            room: room, words: words, isFirst: waiting.isEmpty);
      },
    );
    return RefreshIndicator(onRefresh: onRefresh, child: rows);
  }

  Widget _row(BuildContext context, int index,
      {required ExpenseRoom room,
      required PurchaseSearch words,
      required bool isFirst}) {
    final list = this.list!;
    final purchase = list.rows[index];
    final aside = const {
      PurchaseInvoiceStatus.draft,
      PurchaseInvoiceStatus.sent,
      PurchaseInvoiceStatus.cancelled,
    }.contains(purchase.status);
    final supplier = purchaseSupplier(purchase);
    final contents = purchaseContents(purchase, found: words.found(purchase));
    final row = _PurchaseRow(
      key: ValueKey('purchase-row-${purchase.id}'),
      room: room,
      day: list.byMonth
          ? expenseDay(shopTime(purchase.date))
          : invoiceDay(purchase.date, now: now),
      dayIsLong: !list.byMonth,
      supplier: supplier,
      logo: logoOf(supplier),
      marks: purchaseMarks(purchase, now: now),
      what: contents.text,
      more: contents.more,
      cost: contents.cost,
      number: purchase.invoiceNumber,
      transport: purchaseTransport(purchase),
      amount: jobStepMoney(purchase.total),
      isAside: aside,
      isVoid: purchase.status == PurchaseInvoiceStatus.cancelled,
      isSelected: purchase.id != null && purchase.id == selectedId,
      onTap: () => onOpen(purchase),
    );
    if (!list.byMonth) return row;
    final month = PurchaseList.monthOf(purchase.date);
    if (index > 0 && PurchaseList.monthOf(list.rows[index - 1].date) == month) {
      return row;
    }
    final today = shopTime(now);
    final sums = list.months[month];
    final isNow = month.year == today.year && month.month == today.month;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpenseMonthHeader(
          month: month,
          today: today,
          room: room,
          figures: sums == null
              ? null
              : ExpenseMonth(
                  month: month, count: sums.count, total: sums.total),
          // Un mes a medias contra uno entero no dice nada: contra lo que iba el
          // anterior a esta altura.
          previous: isNow && list.before != null
              ? ExpenseMonth(
                  month: DateTime(month.year, month.month - 1),
                  count: 0,
                  byNow: list.before)
              : null,
          isFirst: isFirst && index == 0,
        ),
        row,
      ],
    );
  }

  Widget _arrived(SupplierBoxArrived box, ExpenseRoom room) => _PurchaseRow(
        key: ValueKey('box-here-${box.id}'),
        room: room,
        // Fuera de un mes, el día lleva el suyo.
        day: switch (box.arrivedAt) {
          final at? => invoiceDay(at, now: now),
          null => '',
        },
        supplier: box.supplier,
        logo: logoOf(box.supplier),
        what: [
          if (box.lines > 0) _products(box.lines),
          if (box.total case final total? when total > 0)
            jobStepMoney(total.toDouble()),
        ].join(' · '),
        number: box.ref ?? '',
        action: 'Ingresar',
        actionKey: ValueKey('box-enter-${box.id}'),
        onTap: () => onOpenBox(box.id),
      );

  Widget _coming(SupplierBoxComing box, ExpenseRoom room) {
    final arrives =
        supplierBoxArrives(on: box.arrivesOn, lateDays: box.lateDays, now: now);
    return _PurchaseRow(
      key: ValueKey('box-coming-${box.id}'),
      room: room,
      day: '',
      supplier: box.supplier,
      logo: logoOf(box.supplier),
      marks: [
        if (box.lateDays > 0 && arrives != null)
          (text: arrives, tone: PurchaseTone.pending),
      ],
      what: [
        if (box.lateDays == 0 && arrives != null) arrives,
        if (box.lines > 0) _products(box.lines),
        'pedido ${cashSinceDay(box.orderedAt, now: now)}',
      ].join(' · '),
      number: box.ref ?? '',
      amount: switch (box.total) {
        final total? when total > 0 => jobStepMoney(total.toDouble()),
        _ => '',
      },
      onTap: () => onOpenBox(box.id),
    );
  }

  /// Ya está comprada y falta su caja: el mismo lugar que un pedido.
  Widget _awaited(PurchaseInvoice purchase, ExpenseRoom room) {
    final supplier = purchaseSupplier(purchase);
    final missing = purchaseGoods(purchase) == PurchaseGoods.partial
        ? purchaseArrivals(purchase)?.remainingQuantity ?? 0
        : 0;
    return _PurchaseRow(
      key: ValueKey('purchase-coming-${purchase.id}'),
      room: room,
      day: '',
      supplier: supplier,
      logo: logoOf(supplier),
      what: [
        if (missing > 0)
          '${missing == 1 ? 'Falta' : 'Faltan'} ${purchaseUnits(missing)}'
        else if (purchase.items.isNotEmpty)
          _products(purchase.items.length),
        'comprada ${cashSinceDay(purchase.date, now: now)}',
      ].join(' · '),
      number: purchase.invoiceNumber,
      transport: purchaseTransport(purchase),
      amount: jobStepMoney(purchase.total),
      isSelected: purchase.id != null && purchase.id == selectedId,
      onTap: () => onOpen(purchase),
    );
  }

  static String _products(int count) =>
      count == 1 ? '1 producto' : '$count productos';

  Widget _empty(BuildContext context) {
    final typed = search.text.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
      child: Text(
        typed.isNotEmpty
            ? 'Nada con «$typed»'
            : filter != null
                ? 'Ninguna'
                : 'Todavía no hay compras',
        textAlign: TextAlign.center,
        style: Theme.of(context)
            .textTheme
            .bodyLarge
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// «102 anotadas», o por qué no se sabe.
String purchaseListSaid(PurchaseList? list, {bool failed = false}) =>
    list == null
        ? (failed ? 'Sin leer' : 'Cargando…')
        : list.all == 1
            ? '1 anotada'
            : '${_count.format(list.all)} anotadas';

/// Lo que se usa de vez en cuando: ver sólo unas, con cuántas hay, y el orden.
class PurchaseListMenu extends StatelessWidget {
  const PurchaseListMenu({
    super.key,
    required this.list,
    required this.filter,
    required this.sort,
    required this.onFilter,
    required this.onSort,
    required this.onRefresh,
    this.onNew,
  });

  final PurchaseList? list;
  final PurchaseFilter? filter;
  final PurchaseSort sort;
  final ValueChanged<PurchaseFilter?> onFilter;
  final ValueChanged<PurchaseSort> onSort;
  final Future<void> Function() onRefresh;

  /// Sólo donde su botón no está a la vista.
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) {
    final counts = list?.counts ?? const <PurchaseFilter, int>{};
    final filters = [
      for (final one in PurchaseFilter.values)
        if (one != PurchaseFilter.pending && (counts[one] ?? 0) > 0) one,
    ];
    return VbMoreMenu(
      key: const ValueKey('purchases-more'),
      actions: [
        if (onNew != null)
          VbMoreAction('Nueva compra', onNew!, icon: Icons.add),
        for (final (index, one) in filters.indexed)
          VbMoreAction(
            '${one.label} · ${_count.format(counts[one])}',
            () => onFilter(filter == one ? null : one),
            isOn: filter == one,
            startsGroup: index == 0 && onNew != null,
            counts: 'compras:${one.name}',
          ),
        for (final one in PurchaseSort.values)
          VbMoreAction(
            one.label,
            () => onSort(one),
            isOn: sort == one,
            startsGroup: one == PurchaseSort.values.first &&
                (filters.isNotEmpty || onNew != null),
            counts: 'compras:orden-${one.name}',
          ),
        VbMoreAction('Actualizar', () => onRefresh(),
            icon: Icons.refresh, startsGroup: true),
      ],
    );
  }
}

/// Lo que todavía no es una compra: llegó sin ingresar, o viene.
class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text, {required this.room, this.isFirst = true});

  final String text;
  final ExpenseRoom room;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(room.side, isFirst ? 16 : 30, room.side, 8),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
      ),
      child: Semantics(
        header: true,
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700)),
      ),
    );
  }
}

const _dayWidth = 72.0;
const _longDayWidth = 96.0;
const _numberWidth = 104.0;
const _amountWidth = 112.0;

class _PurchaseRow extends StatelessWidget {
  const _PurchaseRow({
    super.key,
    required this.room,
    required this.day,
    required this.supplier,
    required this.what,
    required this.onTap,
    this.dayIsLong = false,
    this.logo,
    this.more = '',
    this.cost,
    this.marks = const [],
    this.number = '',
    this.transport = '',
    this.amount = '',
    this.action,
    this.actionKey,
    this.isAside = false,
    this.isVoid = false,
    this.isSelected = false,
  });

  final ExpenseRoom room;
  final String day;
  final bool dayIsLong;
  final String supplier;
  final String? logo;
  final List<({String text, PurchaseTone tone})> marks;
  final String what;

  /// «y 3 más»: se lee aunque el nombre no quepa.
  final String more;

  /// A cuánto salió cada una de lo que se buscó. Es la respuesta: va en el lugar del
  /// total, y el nombre se lee entero, porque la medida suele ir al final.
  final String? cost;
  final String number;
  final String transport;
  final String amount;

  /// Lo que hay que hacer con ella: va a la derecha en vez del monto.
  final String? action;
  final Key? actionKey;

  /// No es una compra todavía, o dejó de serlo: no suma en su mes.
  final bool isAside;
  final bool isVoid;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    const figures = [FontFeature.tabularFigures()];
    final quiet = theme.textTheme.bodyMedium
        ?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: figures);
    final ink = theme.textTheme.bodyLarge?.copyWith(
      fontWeight: FontWeight.w600,
      color: isAside ? scheme.onSurfaceVariant : scheme.onSurface,
    );
    Widget line(String text, TextStyle? style) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    final contents = cost == null
        ? Row(children: [
            Flexible(child: line(what, quiet)),
            if (more.isNotEmpty) Text(' $more', style: quiet),
          ])
        : Text([what, if (more.isNotEmpty) more].join(' '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: isAside ? quiet : quiet?.copyWith(color: scheme.onSurface));
    final right = action == null
        ? Text.rich(
            TextSpan(children: [
              TextSpan(
                text: cost ?? amount,
                style: ink?.copyWith(
                  fontWeight: isAside ? FontWeight.w400 : FontWeight.w600,
                  decoration: isVoid ? TextDecoration.lineThrough : null,
                  fontFeatures: figures,
                ),
              ),
              if (cost != null) TextSpan(text: ' c/u', style: quiet),
            ]),
            textAlign: TextAlign.right,
            maxLines: 1,
          )
        : VbButton(
            key: actionKey,
            label: action!,
            variant: VbButtonVariant.secondary,
            semanticLabel: '$action la caja de $supplier',
            onPressed: onTap,
          );
    final chips = [
      for (final mark in marks) ExpenseMark(mark.text, _tone(roles, mark.tone)),
    ];

    final Widget content;
    if (room == ExpenseRoom.narrow) {
      final below = [
        if (day.isNotEmpty) day,
        if (number.isNotEmpty) number,
        if (transport.isNotEmpty) transport,
      ].join(' · ');
      content = Padding(
        padding: EdgeInsets.symmetric(horizontal: room.side, vertical: 11),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: SupplierAvatar(name: supplier, size: 40, imageUrl: logo),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: line(supplier, ink)),
                  if (action == null && (cost ?? amount).isNotEmpty) ...[
                    const SizedBox(width: 12),
                    right,
                  ],
                ]),
                if (what.isNotEmpty) contents,
                if (below.isNotEmpty) line(below, quiet),
                if (chips.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(spacing: 6, runSpacing: 4, children: chips),
                  ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 12), right],
        ]),
      );
    } else {
      content = Padding(
        padding: EdgeInsets.symmetric(horizontal: room.side, vertical: 5),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(children: [
            SizedBox(
                width: dayIsLong ? _longDayWidth : _dayWidth,
                child: line(day, quiet)),
            SupplierAvatar(name: supplier, size: 32, imageUrl: logo),
            const SizedBox(width: 12),
            Expanded(flex: 8, child: line(supplier, ink)),
            const SizedBox(width: 16),
            Expanded(
              flex: 15,
              child: Row(children: [
                for (final chip in chips) ...[chip, const SizedBox(width: 8)],
                Expanded(child: contents),
              ]),
            ),
            if (room == ExpenseRoom.wide) ...[
              const SizedBox(width: 16),
              Expanded(flex: 6, child: line(transport, quiet)),
              SizedBox(width: _numberWidth, child: line(number, quiet)),
            ],
            const SizedBox(width: 12),
            SizedBox(
              width: _amountWidth,
              child: Align(alignment: Alignment.centerRight, child: right),
            ),
          ]),
        ),
      );
    }
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          color: isSelected ? roles.selectionContainer : Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: roles.hairline)),
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  static VinabikeSemanticTone _tone(
          VinabikeThemeRoles roles, PurchaseTone tone) =>
      switch (tone) {
        PurchaseTone.pending => roles.warning,
        PurchaseTone.late || PurchaseTone.gone => roles.danger,
        PurchaseTone.plain || PurchaseTone.quiet => roles.neutral,
      };
}

class _Failed extends StatelessWidget {
  const _Failed({required this.room, required this.onRetry});

  final ExpenseRoom room;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).warning;
    return Semantics(
      liveRegion: true,
      child: Container(
        color: tone.container,
        padding: EdgeInsets.fromLTRB(room.side, 4, room.side - 8, 4),
        child: Row(children: [
          Expanded(
            child: Text(
              'No se pudieron leer las compras',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: tone.onContainer),
            ),
          ),
          VbButton(
            label: 'Reintentar',
            variant: VbButtonVariant.text,
            onPressed: () => onRetry(),
          ),
        ]),
      ),
    );
  }
}
