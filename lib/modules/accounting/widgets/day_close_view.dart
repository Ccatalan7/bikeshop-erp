import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/cash_count_copy.dart';
import '../models/day_close.dart';

class DayCloseView extends StatelessWidget {
  const DayCloseView({
    super.key,
    required this.close,
    required this.onOpen,
    required this.onCash,
  });

  final DayClose close;
  final ValueChanged<CloseItem> onOpen;
  final VoidCallback onCash;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final left = [
      if (close.waiting.isNotEmpty) _conversations(context, close.waiting),
      for (final item in close.other) _item(item),
      if (close.cashPending)
        _Entry(
          icon: Icons.payments_outlined,
          title: close.cashLabel,
          alert: close.counted ? '' : close.lastCountLabel,
          onTap: onCash,
        ),
    ];
    final pending = Column(children: [
      _Section(
        title: 'Quedó abierto',
        value: close.incomplete ? 'Parcial' : '${left.length}',
        rows: left,
      ),
      if (close.incomplete)
        const Text('Faltan datos de Hoy')
      else if (left.isEmpty)
        const Text('Nada pendiente'),
      if (close.cashUsed && !close.cashPending)
        _Entry(
            icon: Icons.payments_outlined,
            title: close.cashLabel,
            onTap: onCash),
    ]);
    final next =
        close.nextDay == null && close.later.isEmpty && close.upcoming.isEmpty
            ? const SizedBox.shrink()
            : _Section(
                title: close.nextLabel,
                value: close.nextTime ?? '',
                rows: [
                  if (close.later.isNotEmpty)
                    _conversations(context, close.later, later: true),
                  for (final item in close.upcoming)
                    _item(item, upcoming: true),
                ],
              );
    return LayoutBuilder(builder: (context, limits) {
      final wide = limits.maxWidth >= 760;
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Material(
            color: scheme.surface,
            child: _Pair(
              wide: wide,
              alignment: CrossAxisAlignment.center,
              first: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Cobrado',
                          style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(cashMoney(close.collected),
                            style: const TextStyle(
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.3,
                                height: 1.1)),
                      ),
                      const SizedBox(height: 5),
                      Text(close.paymentLabel,
                          style: TextStyle(
                              color: scheme.onSurfaceVariant, fontSize: 13.6)),
                    ]),
              ),
              second: Column(children: [
                if (!wide) const Divider(height: 1),
                _Counts(close: close),
              ]),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: EdgeInsets.fromLTRB(wide ? 20 : 12, 0, wide ? 20 : 12, 0),
            child: _Pair(wide: wide, first: pending, second: next),
          ),
        ],
      );
    });
  }

  _Entry _item(CloseItem item, {bool upcoming = false}) {
    final visit = item.isVisit;
    final due = item.since;
    final balance = item.balance;
    return _Entry(
      icon: item.taskId != null
          ? Icons.check_box_outlined
          : visit
              ? Icons.pedal_bike
              : item.opensChat
                  ? Icons.chat_bubble_outline_rounded
                  : Icons.description_outlined,
      title: item.title.isEmpty ? item.label : item.title,
      alert: !upcoming &&
              due != null &&
              !visit &&
              item.kind.startsWith('job_') &&
              !item.opensChat
          ? 'Prometido para ${close.when(due)}'
          : '',
      detail: [
        if (item.detail.isNotEmpty) item.detail,
        if (balance != null && balance > 0)
          '${cashMoney(balance)}${upcoming ? '' : ' por cobrar'}',
      ].join(' · '),
      onTap: item.canOpen ? () => onOpen(item) : null,
    );
  }

  _Entry _conversations(BuildContext context, List<CloseItem> items,
      {bool later = false}) {
    final dates = items.map((i) => i.since).whereType<DateTime>();
    final oldest =
        dates.isEmpty ? null : dates.reduce((a, b) => a.isBefore(b) ? a : b);
    final names =
        items.take(2).map((i) => cashFirstName(i.customer) ?? i.label);
    final title = later ? close.laterLabel : close.waitingLabel;
    return _Entry(
      icon: later ? Icons.schedule : Icons.chat_bubble_outline_rounded,
      title: title,
      alert: later || oldest == null ? '' : 'Desde ${close.when(oldest)}',
      detail: items.length <= 2
          ? names.join(' y ')
          : '${names.join(', ')} y ${items.length - 2} más',
      onTap: () async {
        if (items.length == 1) {
          onOpen(items.single);
          return;
        }
        // Ningún chat queda detrás de «y N más».
        final chosen = await showModalBottomSheet<CloseItem>(
          context: context,
          useSafeArea: true,
          builder: (context) => ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child:
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
            ),
            for (final item in items)
              _Entry(
                icon: Icons.chat_bubble_outline_rounded,
                title: item.label,
                detail: item.detail,
                onTap: item.canOpen ? () => Navigator.pop(context, item) : null,
              ),
          ]),
        );
        if (context.mounted && chosen != null) onOpen(chosen);
      },
    );
  }
}

/// Las mismas dos áreas a todo el ancho del escritorio o una sobre otra.
class _Pair extends StatelessWidget {
  const _Pair(
      {required this.wide,
      required this.first,
      required this.second,
      this.alignment = CrossAxisAlignment.start});
  final CrossAxisAlignment alignment;
  final bool wide;
  final Widget first, second;

  @override
  Widget build(BuildContext context) => wide
      ? Row(crossAxisAlignment: alignment, children: [
          Expanded(child: first),
          const SizedBox(width: 20),
          Expanded(child: second),
        ])
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, second]);
}

class _Counts extends StatelessWidget {
  const _Counts({required this.close});
  final DayClose close;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget figure(String label, int value, {bool first = false}) => Expanded(
          child: Container(
            decoration: first
                ? null
                : BoxDecoration(
                    border:
                        Border(left: BorderSide(color: scheme.outlineVariant))),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$value',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 21,
                      letterSpacing: -0.4)),
              Text(label,
                  style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12.6,
                      fontWeight: FontWeight.w600)),
            ]),
          ),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      figure('Entregadas', close.delivered, first: true),
      figure('Terminadas', close.finished),
      figure('Recibidas', close.received),
    ]);
  }
}

class _Section extends StatelessWidget {
  const _Section(
      {required this.title, required this.value, required this.rows});
  final String title, value;
  final List<_Entry> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 9),
        child: Row(children: [
          Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700))),
          Text(value,
              style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600)),
        ]),
      ),
      if (rows.isNotEmpty)
        Material(
          color: scheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: scheme.outlineVariant)),
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i != 0) const Divider(height: 1, indent: 43, endIndent: 12),
              rows[i],
            ],
          ]),
        ),
    ]);
  }
}

class _Entry extends StatelessWidget {
  const _Entry(
      {required this.icon,
      required this.title,
      this.detail = '',
      this.alert = '',
      required this.onTap});
  final IconData icon;
  final String title, detail, alert;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warning =
        VinabikeThemeRoles.maybeOf(context)?.warning.accent ?? scheme.tertiary;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.fromLTRB(13, 9, 12, 9),
        child: Row(children: [
          Icon(icon, size: 19, color: scheme.onSurfaceVariant),
          const SizedBox(width: 11),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 14.6,
                        fontWeight: FontWeight.w600,
                        height: 1.3)),
                if (detail.isNotEmpty || alert.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text.rich(
                      TextSpan(children: [
                        if (alert.isNotEmpty)
                          TextSpan(
                              text: alert,
                              style: TextStyle(
                                  color: warning, fontWeight: FontWeight.w600)),
                        if (alert.isNotEmpty && detail.isNotEmpty)
                          const TextSpan(text: ' · '),
                        TextSpan(text: detail),
                      ]),
                      style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                          height: 1.35)),
                ],
              ])),
          if (onTap != null)
            Icon(Icons.chevron_right_rounded,
                size: 18, color: scheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}
