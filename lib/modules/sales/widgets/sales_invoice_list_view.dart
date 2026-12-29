import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/invoice_list_block.dart';
import '../models/sales_invoice_reading.dart';
import '../models/sales_models.dart';

final NumberFormat _count = NumberFormat.decimalPattern('es_CL');

/// Lo que se lee en una fila, y lo que se vendió, también se busca
/// (`20261231018000`).
const invoiceSearchHint = 'Cliente, producto, trabajo o folio';

/// Los órdenes que se ofrecen, cada uno con su nombre.
const invoiceSorts = [
  (column: 'date', ascending: false, label: 'Más nuevas primero'),
  (column: 'date', ascending: true, label: 'Más antiguas primero'),
  (column: 'total', ascending: false, label: 'Mayor monto primero'),
  (column: 'balance', ascending: false, label: 'Mayor deuda primero'),
  (column: 'customer', ascending: true, label: 'Por cliente'),
  (column: 'invoice_number', ascending: false, label: 'Por folio'),
];

const _statusNames = {
  InvoiceStatus.paid: 'Pagadas',
  InvoiceStatus.confirmed: 'Confirmadas',
  InvoiceStatus.overdue: 'Vencidas',
  InvoiceStatus.sent: 'Enviadas',
  InvoiceStatus.draft: 'Borradores',
  InvoiceStatus.cancelled: 'Anuladas',
};

/// Las facturas, por día (2026-12-29). Cada fila dice qué fue —el trabajo con su
/// bici, o lo que se vendió—, cómo se pagó y cuánto; sólo se marca la que debe.
///
/// Arriba, una línea: cuántas, buscar y las que deben. En «⋯», crear una —casi
/// ninguna se escribe a mano—, el estado, con cuántas hay de cada uno, y el orden.
///
/// Mide el lugar que tiene y no la ventana: al lado de una factura abierta, o en
/// el teléfono, la fila es de dos renglones.
class SalesInvoiceListView extends StatelessWidget {
  const SalesInvoiceListView({
    super.key,
    required this.page,
    required this.rowAt,
    required this.detailOf,
    required this.dayOf,
    required this.visit,
    required this.now,
    required this.search,
    required this.status,
    required this.owing,
    required this.sort,
    required this.ascending,
    required this.onStatus,
    required this.onOwing,
    required this.onSort,
    required this.onOpen,
    required this.onNew,
    required this.onRefresh,
    this.storageKey,
    this.selectedId,
    this.failed = false,
    this.loading = false,
    this.shellHeader = false,
  });

  /// Bajo esto, dos renglones por fila.
  static const double wideMin = 760;

  final InvoiceListBlock? page;
  final Invoice? Function(int index) rowAt;
  final InvoiceRowDetail? Function(String id) detailOf;
  final InvoiceDayTotal? Function(String day) dayOf;
  final ValueChanged<int> visit;
  final DateTime now;
  final TextEditingController search;
  final InvoiceStatus? status;
  final bool owing;
  final String sort;
  final bool ascending;
  final ValueChanged<InvoiceStatus?> onStatus;
  final ValueChanged<bool> onOwing;
  final void Function(String column, bool ascending) onSort;
  final ValueChanged<Invoice> onOpen;
  final VoidCallback onNew;
  final Future<void> Function() onRefresh;
  final Object? storageKey;
  final String? selectedId;
  final bool failed;
  final bool loading;

  /// El título, el buscador y «⋯» ya van en la barra del teléfono.
  final bool shellHeader;

  bool get _byDay => sort == 'date';

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= wideMin;
      final scheme = Theme.of(context).colorScheme;
      final list = _list(context, wide: wide);
      final framed = wide
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(1),
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(15), child: list),
              ),
            )
          : ColoredBox(color: scheme.surface, child: list);
      return Padding(
        padding:
            wide ? const EdgeInsets.fromLTRB(24, 16, 24, 20) : EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            wide ? _wideHeader(context) : _narrowHeader(context),
            if (failed) _Failed(onRetry: onRefresh),
            Expanded(child: framed),
          ],
        ),
      );
    });
  }

  // ───────────── Arriba ─────────────

  Widget _wideHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(children: [
        Semantics(
          header: true,
          child: Text('Facturas',
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 10),
        Text(page == null ? '' : _count.format(page!.total),
            style: theme.textTheme.titleMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(width: 24),
        Expanded(child: _searchField()),
        const SizedBox(width: 16),
        if (_filter case final filter?) ...[filter, const SizedBox(width: 8)],
        _more(),
      ]),
    );
  }

  Widget _narrowHeader(BuildContext context) {
    final filter = _filter;
    if (shellHeader && filter == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, shellHeader ? 16 : 4, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!shellHeader)
          Row(children: [
            Expanded(child: _searchField()),
            _more(),
          ]),
        if (!shellHeader && filter != null) const SizedBox(height: 10),
        if (filter != null) filter,
      ]),
    );
  }

  Widget _searchField() => VbSearchField(
        controller: search,
        fieldKey: const ValueKey('invoice-list-search'),
        hint: invoiceSearchHint,
        semanticLabel: 'Buscar facturas',
      );

  /// Las que deben, con cuánto; tocarla las deja solas. Con un estado elegido en
  /// «⋯», ese estado. Tocarla de nuevo la quita.
  Widget? get _filter {
    if (status case final status?) {
      return _FilterPill(
        key: const ValueKey('invoice-list-status'),
        label: _statusNames[status]!,
        on: true,
        onTap: () => onStatus(null),
      );
    }
    final many = page?.receivableCount ?? 0;
    if (many == 0 && !owing) return null;
    return _FilterPill(
      key: const ValueKey('invoice-list-owing'),
      label: many == 0 ? 'Por cobrar' : '${_count.format(many)} por cobrar',
      detail: many == 0 ? null : jobStepMoney(page?.receivable ?? 0),
      on: owing,
      onTap: () => onOwing(!owing),
    );
  }

  Widget _more() => SalesInvoiceListMenu(
        states: page?.states ?? const {},
        status: status,
        sort: sort,
        ascending: ascending,
        onStatus: onStatus,
        onSort: onSort,
        onRefresh: onRefresh,
        onNew: onNew,
      );

  // ───────────── Las filas ─────────────

  Widget _list(BuildContext context, {required bool wide}) {
    final page = this.page;
    if (page == null) {
      return loading
          ? const Center(child: BrandedLoading())
          : const SizedBox.shrink();
    }
    if (page.total == 0) return _Empty(owing: owing, searched: search.text);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        key: storageKey == null ? null : PageStorageKey(storageKey!),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: page.total,
        itemBuilder: (context, index) {
          visit(index);
          final invoice = rowAt(index);
          if (invoice == null) return SizedBox(height: wide ? 52 : 68);
          final day = invoiceDayKey(invoice.date);
          final before = index == 0 ? null : rowAt(index - 1);
          final opens = _byDay &&
              (index == 0 ||
                  before != null && invoiceDayKey(before.date) != day);
          final row = _InvoiceRow(
            invoice: invoice,
            detail: detailOf(invoice.id ?? ''),
            now: now,
            wide: wide,
            byDay: _byDay,
            selected: invoice.id == selectedId,
            onTap: () => onOpen(invoice),
          );
          if (!opens) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DayRow(
                  date: invoice.date,
                  now: now,
                  total: dayOf(day),
                  wide: wide,
                  first: index == 0),
              row,
            ],
          );
        },
      ),
    );
  }
}

/// El estado y el orden: lo que se usa de vez en cuando, con cuántas hay.
class SalesInvoiceListMenu extends StatelessWidget {
  const SalesInvoiceListMenu({
    super.key,
    required this.states,
    required this.status,
    required this.sort,
    required this.ascending,
    required this.onStatus,
    required this.onSort,
    required this.onRefresh,
    required this.onNew,
  });

  final Map<InvoiceStatus, int> states;
  final InvoiceStatus? status;
  final String sort;
  final bool ascending;
  final ValueChanged<InvoiceStatus?> onStatus;
  final void Function(String column, bool ascending) onSort;
  final Future<void> Function() onRefresh;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VoidCallback>(
      key: const ValueKey('invoice-list-more'),
      tooltip: 'Más opciones',
      icon: const Icon(Icons.more_horiz),
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
      onSelected: (run) => run(),
      itemBuilder: (context) {
        final scheme = Theme.of(context).colorScheme;
        PopupMenuItem<VoidCallback> item(String label, VoidCallback run,
                {bool chosen = false, String? many}) =>
            PopupMenuItem(
              value: run,
              height: 44,
              child: Row(children: [
                SizedBox(
                  width: 28,
                  child: chosen
                      ? Icon(Icons.check, size: 18, color: scheme.primary)
                      : null,
                ),
                Expanded(child: Text(label)),
                if (many != null)
                  Text(many, style: TextStyle(color: scheme.onSurfaceVariant)),
              ]),
            );
        return [
          item('Nueva factura', onNew),
          const PopupMenuDivider(),
          for (final MapEntry(key: state, value: name) in _statusNames.entries)
            if (states.isEmpty || (states[state] ?? 0) > 0)
              item(name, () => onStatus(status == state ? null : state),
                  chosen: status == state,
                  many: states[state] == null
                      ? null
                      : _count.format(states[state])),
          const PopupMenuDivider(),
          for (final order in invoiceSorts)
            item(order.label, () => onSort(order.column, order.ascending),
                chosen: sort == order.column && ascending == order.ascending),
          const PopupMenuDivider(),
          item('Actualizar', () => onRefresh()),
        ];
      },
    );
  }
}

/// Un filtro que se prende y se apaga en el mismo lugar.
class _FilterPill extends StatelessWidget {
  const _FilterPill({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.detail,
  });

  final String label;
  final String? detail;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final ink = on ? roles.onSelectionContainer : scheme.onSurface;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? roles.selectionContainer : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(color: on ? scheme.primary : scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!on) ...[
                  Icon(Icons.filter_list,
                      size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                ],
                Text.rich(
                    TextSpan(children: [
                      TextSpan(text: label),
                      if (detail != null)
                        TextSpan(
                            text: '  $detail',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()])),
                    ]),
                    style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
                if (on) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.close, size: 16, color: ink),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// «Hoy», «Lunes 28 de diciembre», con lo que se vendió ese día.
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.date,
    required this.now,
    required this.total,
    required this.wide,
    required this.first,
  });

  final DateTime date;
  final DateTime now;
  final InvoiceDayTotal? total;
  final bool wide;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final near = invoiceDay(date, now: now);
    final name = switch (near) {
      'hoy' => 'Hoy',
      'ayer' => 'Ayer',
      _ => invoiceLongDate(date, now: now, clock: false),
    };
    final total = this.total;
    return Semantics(
      header: true,
      child: Container(
        padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 10, wide ? 20 : 16, 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          border: first
              ? null
              : Border(
                  top: BorderSide(
                      color: VinabikeThemeRoles.of(context).hairline)),
        ),
        child: Row(children: [
          Expanded(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (total != null && total.count > 0)
            // Vendido, no cobrado: lo que alguien debe también está adentro.
            Text(
              'Vendido ${jobStepMoney(total.total)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()]),
            ),
        ]),
      ),
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({
    required this.invoice,
    required this.detail,
    required this.now,
    required this.wide,
    required this.byDay,
    required this.selected,
    required this.onTap,
  });

  final Invoice invoice;
  final InvoiceRowDetail? detail;
  final DateTime now;
  final bool wide;
  final bool byDay;
  final bool selected;
  final VoidCallback onTap;

  /// El trabajo con su bici, o lo primero que se vendió y cuántas cosas más. Si
  /// se buscó por algo que se vendió, eso.
  String get _what {
    final detail = this.detail;
    if (detail == null) return '';
    if (detail.found case final found?) {
      return [if (detail.jobNumber != null) detail.jobNumber!, found]
          .join(' · ');
    }
    if (detail.jobNumber != null) {
      return [detail.jobNumber!, if (detail.bike != null) detail.bike!]
          .join(' · ');
    }
    final first = detail.firstItem;
    if (first == null) return '';
    final more = detail.lines - 1;
    return more > 0 ? '$first +$more' : first;
  }

  /// En qué está: con qué se pagó, o lo que pide algo.
  ({String text, InvoiceTone tone}) get _state {
    final owes = invoice.balance >= 1 &&
        const {
          InvoiceStatus.confirmed,
          InvoiceStatus.overdue,
          InvoiceStatus.paid
        }.contains(invoice.status);
    if (owes) {
      final late = invoice.dueDate?.isBefore(now) ?? false;
      return (
        text: '${late ? 'Vencida' : 'Debe'} ${jobStepMoney(invoice.balance)}',
        tone: late ? InvoiceTone.late : InvoiceTone.owing
      );
    }
    return switch (invoice.status) {
      InvoiceStatus.cancelled => (text: 'Anulada', tone: InvoiceTone.quiet),
      InvoiceStatus.draft => (text: 'Borrador', tone: InvoiceTone.quiet),
      InvoiceStatus.sent => (text: 'Enviada', tone: InvoiceTone.quiet),
      _ => (
          text:
              (detail?.paidWith ?? const []).map(invoiceMethodName).join(' + '),
          tone: InvoiceTone.quiet
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final gone = invoice.status == InvoiceStatus.cancelled;
    // Todavía no es una venta: no suma en su día.
    final aside = gone ||
        invoice.status == InvoiceStatus.draft ||
        invoice.status == InvoiceStatus.sent;
    final customer = invoiceCustomer(invoice);
    final state = _state;
    final when = byDay
        ? invoiceClock(invoice.date) ?? ''
        : invoiceDay(invoice.date, now: now);
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final name = Text(
      customer.isEmpty ? 'Mostrador' : customer,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontWeight: customer.isEmpty ? FontWeight.w400 : FontWeight.w600,
        color: customer.isEmpty || gone ? scheme.onSurfaceVariant : null,
      ),
    );
    final amount = Text(
      jobStepMoney(invoice.total),
      style: theme.textTheme.bodyLarge?.copyWith(
        fontWeight: aside ? FontWeight.w400 : FontWeight.w600,
        color: aside ? scheme.onSurfaceVariant : null,
        decoration: gone ? TextDecoration.lineThrough : null,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final how = Text(
      state.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: switch (state.tone) {
        InvoiceTone.owing => quiet?.copyWith(
            color: roles.warning.onContainer, fontWeight: FontWeight.w700),
        InvoiceTone.late =>
          quiet?.copyWith(color: scheme.error, fontWeight: FontWeight.w700),
        _ => quiet,
      },
    );
    Widget what(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet);
    return Material(
      color: selected ? roles.selectionContainer : Colors.transparent,
      child: InkWell(
        key: ValueKey('invoice-row-${invoice.id}'),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: wide ? 52 : 68),
          padding:
              EdgeInsets.symmetric(horizontal: wide ? 20 : 16, vertical: 8),
          decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline))),
          child: wide
              ? Row(children: [
                  SizedBox(
                      width: byDay ? 56 : 88,
                      child: Text(when,
                          style: quiet?.copyWith(fontFeatures: const [
                            FontFeature.tabularFigures()
                          ]))),
                  SizedBox(
                      width: 104,
                      child: Text(invoice.invoiceNumber,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: quiet?.copyWith(fontFeatures: const [
                            FontFeature.tabularFigures()
                          ]))),
                  Expanded(flex: 3, child: name),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: what(_what)),
                  const SizedBox(width: 16),
                  SizedBox(width: 148, child: how),
                  SizedBox(
                      width: 108,
                      child: Align(
                          alignment: Alignment.centerRight, child: amount)),
                ])
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(child: name),
                      const SizedBox(width: 12),
                      amount,
                    ]),
                    const SizedBox(height: 2),
                    Row(children: [
                      Expanded(
                          child: what([
                        if (!byDay) when,
                        invoice.invoiceNumber,
                        _what,
                      ].where((text) => text.isNotEmpty).join(' · '))),
                      const SizedBox(width: 12),
                      how,
                    ]),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).warning;
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(0, 0, 0, 12),
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tone.border),
        ),
        child: Row(children: [
          Icon(Icons.cloud_off_outlined, size: 18, color: tone.onContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Sin actualizar',
                style: TextStyle(color: tone.onContainer)),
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

class _Empty extends StatelessWidget {
  const _Empty({required this.owing, required this.searched});

  final bool owing;
  final String searched;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          searched.trim().isNotEmpty
              ? 'Nada con «${searched.trim()}»'
              : owing
                  ? 'Nadie debe'
                  : 'Sin facturas',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
