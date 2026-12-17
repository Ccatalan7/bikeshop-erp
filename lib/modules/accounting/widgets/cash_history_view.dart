import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_count.dart';
import '../models/cash_count_copy.dart';
import 'cash_count_parts.dart';

/// La caja: cuánto hay, qué faltó o sobró cada vez que se contó, y qué se
/// anotó. Una barra se toca y abre su conteo, y de ahí se llega al documento.
class CashHistoryView extends StatefulWidget {
  const CashHistoryView({
    super.key,
    required this.history,
    required this.onCount,
    required this.onOpenRoute,
    required this.onRefresh,
    required this.onRecordFreight,
    this.recording,
    this.error,
    this.header,
    this.clock = DateTime.now,
  });

  /// Nula mientras carga.
  final CashHistory? history;
  final Object? error;
  final VoidCallback onCount;
  final ValueChanged<String> onOpenRoute;
  final Future<void> Function() onRefresh;
  final ValueChanged<CashHint> onRecordFreight;

  /// El flete que se está anotando.
  final String? recording;
  final Widget? header;
  final DateTime Function() clock;

  static const String title = 'Caja';
  static const double wideMin = 860;

  @override
  State<CashHistoryView> createState() => _CashHistoryViewState();
}

class _CashHistoryViewState extends State<CashHistoryView> {
  String? _openId;
  bool _showsAll = false;

  static const int _firstCounts = 10;

  DateTime get _now => widget.clock().toUtc();

  void _toggle(String id) =>
      setState(() => _openId = _openId == id ? null : id);

  /// Desde el gráfico: se abre su conteo, y si estaba más abajo se muestra.
  void _pick(CashCount count, List<CashCount> counts) => setState(() {
        _openId = count.id;
        if (counts.indexOf(count) >= _firstCounts) _showsAll = true;
      });

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: history == null
          ? _waiting(context)
          : LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= CashHistoryView.wideMin;
                return RefreshIndicator(
                  onRefresh: widget.onRefresh,
                  child: ListView(
                    key: const PageStorageKey('cash-history'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: wide
                        ? const EdgeInsets.fromLTRB(24, 4, 24, 40)
                        : const EdgeInsets.fromLTRB(12, 12, 12, 28),
                    children: [
                      if (widget.header case final header?) header,
                      if (wide)
                        Align(
                          alignment: Alignment.topLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1180),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: _summary(history, touch: false),
                                  ),
                                ),
                                const SizedBox(width: 28),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: _counts(
                                      history,
                                      touch: false,
                                      first: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else ...[
                        ..._summary(history, touch: true),
                        ..._counts(history, touch: true),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _waiting(BuildContext context) {
    if (widget.error == null) {
      return const Center(child: BrandedLoading(size: 96));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'No cargó',
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          VbButton(
            label: 'Reintentar',
            variant: VbButtonVariant.secondary,
            onPressed: widget.onRefresh,
          ),
        ],
      ),
    );
  }

  List<Widget> _summary(CashHistory history, {required bool touch}) {
    final scheme = Theme.of(context).colorScheme;
    final last = history.last;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hay',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      cashMoney(history.expected),
                      style: TextStyle(
                        fontSize: 44,
                        height: 1.12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.5,
                        color: scheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: VbButton(
                key: const ValueKey('cash-count-open'),
                label: 'Contar',
                onPressed: widget.onCount,
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 3, 4, 0),
        child: Text(
          last == null
              ? 'Sin contar todavía'
              : [
                  cashCountedLabel(last, now: _now),
                  if (history.moved != 0)
                    'desde entonces ${cashSigned(history.moved)}',
                ].join(' · '),
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      if (history.freights.isNotEmpty) ...[
        // Cuánto de lo que «hay» ya no está.
        AISurfaceTitle(
          title: 'Sin anotar',
          trailing: cashSigned(
              history.freights.fold(0, (sum, freight) => sum + freight.amount)),
        ),
        AISurface.rows(children: [
          for (final (index, freight) in history.freights.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            _freight(freight, touch: touch),
          ],
        ]),
      ],
      if (history.handed > 0) ...[
        const AISurfaceTitle(title: 'Por depositar'),
        AISurface.rows(children: [
          CashRow(
            icon: Icons.account_balance_outlined,
            touch: touch,
            line: (
              title: 'Salió de la caja para el banco',
              facts: [
                cashMoney(history.handed),
                if (history.handedSince case final since?)
                  'desde ${cashSincePlainDay(since, now: _now)}',
              ],
            ),
          ),
        ]),
      ],
      if (history.counts.length > 1) ...[
        const AISurfaceTitle(title: 'Lo que faltó o sobró'),
        AISurface(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: CashBars(
            counts: history.counts,
            selectedId: _openId,
            touch: touch,
            now: _now,
            onPick: (count) => _pick(count, history.counts),
          ),
        ),
      ],
    ];
  }

  Widget _freight(CashHint freight, {required bool touch}) {
    final line = cashHintLine(freight, now: _now);
    return CashRow(
      icon: Icons.inventory_2_outlined,
      line: line,
      touch: touch,
      trailing: AIRowButton(
        key: ValueKey('cash-record-${freight.key}'),
        label: cashHintAction(freight),
        busy: widget.recording == freight.key,
        touch: touch,
        width: AIRowButton.columnWidth,
        semanticLabel: 'Anotar: ${line.title}',
        onPressed: () => widget.onRecordFreight(freight),
      ),
    );
  }

  List<Widget> _counts(
    CashHistory history, {
    required bool touch,
    bool first = false,
  }) {
    final counts = history.counts;
    if (counts.isEmpty) return const [];
    final shown = _showsAll ? counts : counts.take(_firstCounts).toList();
    return [
      // Arriba de su columna no lleva el aire de una parte más.
      first
          ? Transform.translate(
              offset: const Offset(0, -8),
              child: AISurfaceTitle(
                title: 'Conteos',
                trailing: '${math.max(history.total, counts.length)}',
              ),
            )
          : AISurfaceTitle(
              title: 'Conteos',
              trailing: '${math.max(history.total, counts.length)}',
            ),
      AISurface.rows(children: [
        for (final (index, count) in shown.indexed) ...[
          if (index > 0) const AISurfaceRule(),
          _CountRow(
            key: ValueKey('cash-count-${count.id}'),
            count: count,
            open: _openId == count.id,
            touch: touch,
            now: _now,
            onToggle: () => _toggle(count.id),
            onOpenRoute: widget.onOpenRoute,
          ),
        ],
        if (shown.length < counts.length) ...[
          const AISurfaceRule(),
          TextButton(
            onPressed: () => setState(() => _showsAll = true),
            style: TextButton.styleFrom(
              minimumSize: Size(0, touch ? 48 : 42),
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              textStyle: aiButtonText(context, 13.5, FontWeight.w600),
            ),
            child: Text('Ver ${counts.length - shown.length} más'),
          ),
        ],
      ]),
    ];
  }
}

/// La tinta de lo que falta y de lo que sobra, sobre la superficie.
Color cashInk(BuildContext context, CashState state) {
  final roles = VinabikeThemeRoles.of(context);
  return switch (state) {
    CashState.short => roles.chart.customerInk,
    CashState.over => roles.chart.workshopInk,
    CashState.even => roles.brightness == Brightness.dark
        ? roles.success.accent
        : roles.success.onContainer,
  };
}

/// Una barra por conteo, del más antiguo al más nuevo: hacia abajo lo que
/// faltó, hacia arriba lo que sobró. La que cuadra es una raya en la línea.
class CashBars extends StatelessWidget {
  const CashBars({
    super.key,
    required this.counts,
    required this.selectedId,
    required this.touch,
    required this.now,
    required this.onPick,
  });

  /// Del más nuevo al más antiguo.
  final List<CashCount> counts;
  final String? selectedId;
  final bool touch;
  final DateTime now;
  final ValueChanged<CashCount> onPick;

  static const double _height = 150;
  static const double _slot = 20;
  static const double _bar = 13;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final fits = math.max(4, (box.maxWidth / _slot).floor());
        final shown = counts.take(fits).toList().reversed.toList();
        final up = shown.fold(0, (top, c) => math.max(top, c.difference));
        final down = shown.fold(0, (low, c) => math.max(low, -c.difference));
        final span = math.max(up + down, 1);
        // Un lado sin barras igual deja aire: la línea no toca el borde.
        const pad = 10.0;
        final scale = (_height - pad * 2) / span;
        final line = pad + up * scale;
        final selected =
            shown.where((count) => count.id == selectedId).firstOrNull ??
                shown.last;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Lo elegido, en palabras: la barra sola no dice cuánto.
            Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  cashOutcome(selected),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: cashInk(context, selected.state),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '${cashDay(selected.at, now: now)} · '
                  'contado ${cashMoney(selected.counted)}',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: _height,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: line - 0.5,
                    height: 1,
                    child: ColoredBox(color: scheme.outlineVariant),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final count in shown)
                        Expanded(
                          child: _bar1(
                            context,
                            count,
                            line: line,
                            scale: scale,
                            selected: count.id == selected.id,
                            roles: roles,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final count in [shown.first, shown.last])
                  Text(
                    cashShortDay(count.at, now: now),
                    style: TextStyle(
                      fontSize: 12.3,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _bar1(
    BuildContext context,
    CashCount count, {
    required double line,
    required double scale,
    required bool selected,
    required VinabikeThemeRoles roles,
  }) {
    final state = count.state;
    final height = state == CashState.even
        ? 3.0
        : math.max(4.0, count.difference.abs() * scale);
    final top = switch (state) {
      CashState.even => line - 1.5,
      CashState.short => line,
      CashState.over => line - height,
    };
    const round = Radius.circular(3.5);
    final label = '${cashShortDay(count.at, now: now)}: ${cashOutcome(count)}';
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      onTap: () => onPick(count),
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          key: ValueKey('cash-bar-${count.id}'),
          onTap: () => onPick(count),
          borderRadius: BorderRadius.circular(7),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected
                  ? Theme.of(context).colorScheme.surfaceContainerHigh
                  : null,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: top,
                  width: _bar,
                  height: height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: switch (state) {
                        CashState.short => roles.chart.customer,
                        CashState.over => roles.chart.workshop,
                        CashState.even => roles.chart.shared,
                      },
                      borderRadius: switch (state) {
                        CashState.short =>
                          const BorderRadius.vertical(bottom: round),
                        CashState.over =>
                          const BorderRadius.vertical(top: round),
                        CashState.even => BorderRadius.circular(1.5),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow({
    super.key,
    required this.count,
    required this.open,
    required this.touch,
    required this.now,
    required this.onToggle,
    required this.onOpenRoute,
  });

  final CashCount count;
  final bool open;
  final bool touch;
  final DateTime now;
  final VoidCallback onToggle;
  final ValueChanged<String> onOpenRoute;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const figures = [FontFeature.tabularFigures()];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AISurface.inset,
                vertical: touch ? 14 : 12,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(78),
                    child: Text(
                      cashShortDay(count.at, now: now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: figures,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(78),
                    child: Text(
                      cashMoney(count.counted),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                        fontFeatures: figures,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      cashOutcome(count),
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: cashInk(context, count.state),
                        fontFeatures: figures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) _detail(context),
      ],
    );
  }

  Widget _detail(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pieces = [
      for (final piece in cashPieces)
        if (count.pieces[piece] case final int many when many > 0)
          '$many × ${cashMoney(piece)}',
    ];
    final muted = TextStyle(
      fontSize: 13,
      height: 1.45,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 10, AISurface.inset, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(cashCountedLabel(count, now: now), style: muted),
                Text('Debería haber ${cashMoney(count.expected)}',
                    style: muted),
                if (pieces.isNotEmpty) Text(pieces.join(' · '), style: muted),
                if (count.note case final note?)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      note,
                      style: muted.copyWith(color: scheme.onSurface),
                    ),
                  ),
              ],
            ),
          ),
          for (final item in count.items) ...[
            const AISurfaceRule.inner(),
            CashRow(
              icon: switch (item.kind) {
                CashItemKind.freight => Icons.inventory_2_outlined,
                CashItemKind.saleMethod => Icons.sell_outlined,
                CashItemKind.purchase => Icons.shopping_bag_outlined,
                CashItemKind.wage => Icons.person_outline,
                CashItemKind.deposit => Icons.account_balance_outlined,
                null => Icons.notes,
              },
              line: cashRecordedLine(item),
              touch: touch,
              onTap: switch (item) {
                CashRecorded(:final expenseId?) => () =>
                    onOpenRoute('/accounting/expenses/$expenseId'),
                CashRecorded(:final invoiceId?) => () =>
                    onOpenRoute('/sales/invoices/$invoiceId'),
                _ => null,
              },
            ),
          ],
        ],
      ),
    );
  }
}
