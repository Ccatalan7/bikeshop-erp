import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_ahead_copy.dart';
import '../models/cash_count_copy.dart';
import '../models/month_review.dart';
import '../models/month_review_copy.dart';
import 'cash_count_parts.dart';
import 'month_bars.dart';

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Un mes: cuánto quedó, de dónde sale y qué falta para creerle.
class MonthReviewView extends StatefulWidget {
  const MonthReviewView({
    super.key,
    required this.review,
    required this.selected,
    required this.onPick,
    required this.onRefresh,
    required this.onOpenRoute,
    required this.onAccept,
    this.error,
    this.header,
  });

  /// Nula mientras carga.
  final MonthReview? review;

  /// El mes que se pidió. La cifra y las barras responden al tiro; lo de
  /// adentro llega con la lectura.
  final DateTime? selected;
  final ValueChanged<DateTime> onPick;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onOpenRoute;

  /// «Dejar así». Devuelve si quedó.
  final Future<bool> Function(DateTime month) onAccept;
  final Object? error;
  final Widget? header;

  static const String title = 'Resultado del mes';
  static const double wideMin = 860;

  @override
  State<MonthReviewView> createState() => _MonthReviewViewState();
}

class _MonthReviewViewState extends State<MonthReviewView> {
  MonthPartKind? _part;
  MonthCheckKind? _check;
  bool _warehouse = false;
  bool _accepting = false;

  @override
  void didUpdateWidget(MonthReviewView old) {
    super.didUpdateWidget(old);
    // Lo abierto en un mes se queda abierto en el otro: así se comparan. Lo que
    // hay que revisar es de cada uno.
    if (old.selected != widget.selected) _check = null;
  }

  Future<void> _accept(DateTime month) async {
    if (_accepting) return;
    setState(() => _accepting = true);
    await widget.onAccept(month);
    if (mounted) setState(() => _accepting = false);
  }

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: review == null || review.months.isEmpty
          ? _waiting(context, empty: review != null)
          : LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= MonthReviewView.wideMin;
                return RefreshIndicator(
                  onRefresh: widget.onRefresh,
                  child: ListView(
                    key: const PageStorageKey('month-review'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: wide
                        ? const EdgeInsets.fromLTRB(24, 4, 24, 40)
                        : const EdgeInsets.fromLTRB(12, 12, 12, 28),
                    children: [
                      if (widget.header case final header?) header,
                      Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1180),
                          child: _body(review, wide: wide),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _body(MonthReview review, {required bool wide}) {
    final detail = review.detail;
    final open = widget.selected ?? detail?.month ?? review.months.last.month;
    final index = review.months.indexWhere((mark) => mark.month == open);
    final mark = index < 0 ? null : review.months[index];
    final ready = detail != null && detail.month == open;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mark != null) _top(review, index, wide: wide),
        if (detail != null)
          // Mientras llega el mes que se pidió, lo del anterior no se lee.
          IgnorePointer(
            ignoring: !ready,
            child: AnimatedOpacity(
              opacity: ready ? 1 : .25,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              child: ExcludeSemantics(
                excluding: !ready,
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: _parts(review, detail, touch: false),
                            ),
                          ),
                          const SizedBox(width: 28),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: _pending(review, detail, touch: false),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ..._parts(review, detail, touch: true),
                          ..._pending(review, detail, touch: true),
                        ],
                      ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _waiting(BuildContext context, {required bool empty}) {
    if (widget.error == null && !empty) {
      return const Center(child: BrandedLoading(size: 96));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            empty ? 'Sin ventas todavía' : 'No cargó',
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (!empty) ...[
            const SizedBox(height: 14),
            VbButton(
              label: 'Reintentar',
              variant: VbButtonVariant.secondary,
              onPressed: widget.onRefresh,
            ),
          ],
        ],
      ),
    );
  }

  // Cuánto quedó, y los demás meses ----------------------------------------------

  Widget _top(MonthReview review, int index, {required bool wide}) {
    final bars = MonthBars(
      months: review.months,
      today: review.today,
      selected: review.months[index].month,
      onPick: widget.onPick,
    );
    if (!wide) {
      return AISurface(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _figure(review, index, arrows: true),
            const SizedBox(height: 14),
            bars,
          ],
        ),
      );
    }
    return AISurface(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Row(
        children: [
          SizedBox(width: 252, child: _figure(review, index, arrows: false)),
          const SizedBox(width: 12),
          Expanded(child: bars),
        ],
      ),
    );
  }

  Widget _figure(MonthReview review, int index, {required bool arrows}) {
    final scheme = Theme.of(context).colorScheme;
    final mark = review.months[index];
    // El que va corriendo no se compara con uno entero.
    final before = index == 0 || mark.partial ? null : review.months[index - 1];
    final label = Text(
      monthFigureLabel(mark, today: review.today),
      style: TextStyle(
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: scheme.onSurfaceVariant,
      ),
    );
    return Semantics(
      container: true,
      liveRegion: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (arrows)
            Row(
              children: [
                Expanded(child: label),
                // Con el dedo las barras quedan angostas: se pasa de a uno.
                _step(review, index, -1),
                _step(review, index, 1),
              ],
            )
          else
            label,
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              cashMoney(mark.result.abs()),
              key: const ValueKey('month-figure'),
              style: TextStyle(
                fontSize: 44,
                height: 1.12,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.5,
                color: mark.result < 0 ? scheme.error : scheme.onSurface,
                fontFeatures: _figures,
              ),
            ),
          ),
          if (before != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                monthBeforeLabel(before, today: review.today),
                style: TextStyle(
                  fontSize: 13.8,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: _figures,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _step(MonthReview review, int index, int by) {
    final to = index + by;
    final exists = to >= 0 && to < review.months.length;
    return IconButton(
      key: ValueKey(by < 0 ? 'month-back' : 'month-next'),
      tooltip: exists
          ? _capital(aheadMonth(review.months[to].month, today: review.today))
          : null,
      onPressed: exists ? () => widget.onPick(review.months[to].month) : null,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      icon: Icon(by < 0 ? Icons.chevron_left : Icons.chevron_right, size: 24),
    );
  }

  static String _capital(String text) =>
      '${text[0].toUpperCase()}${text.substring(1)}';

  // De dónde sale ----------------------------------------------------------------

  List<Widget> _parts(
    MonthReview review,
    MonthDetail detail, {
    required bool touch,
  }) {
    final previous = detail.previous;
    final mark = MonthMark(
      month: detail.month,
      result: detail.result,
      partial: detail.partial,
    );
    return [
      AISurfaceTitle(
        title: 'Lo que entró y lo que salió',
        trailing: previous == null
            ? null
            : 'contra ${aheadMonth(previous, today: review.today)}',
      ),
      AISurface.rows(children: [
        for (final part in detail.parts) ...[
          CashAmountRow(
            key: ValueKey('month-part-${part.kind.code}'),
            icon: switch (part.kind) {
              MonthPartKind.sales => Icons.shopping_bag_outlined,
              MonthPartKind.goods => Icons.inventory_2_outlined,
              MonthPartKind.wages => Icons.person_outline,
              MonthPartKind.rent => Icons.home_outlined,
              MonthPartKind.other => Icons.receipt_long_outlined,
            },
            title: monthPartTitle(part.kind),
            facts: monthPartFacts(part, partial: detail.partial),
            quietFacts: true,
            amount: part.kind.adds ? part.value : -part.value,
            touch: touch,
            expanded: part.lines.isEmpty ? null : _part == part.kind,
            arrow: part.lines.isEmpty
                ? null
                : _part == part.kind
                    ? Icons.expand_less
                    : Icons.expand_more,
            onTap: part.lines.isEmpty
                ? null
                : () => setState(
                    () => _part = _part == part.kind ? null : part.kind),
          ),
          if (_part == part.kind && part.lines.isNotEmpty)
            MonthLines(
              key: ValueKey('month-lines-${part.kind.code}'),
              lines: part.lines,
              month: aheadMonth(detail.month, today: detail.month),
              previous: previous == null
                  ? null
                  : aheadMonth(previous, today: previous),
            ),
          const AISurfaceRule(),
        ],
        CashAmountRow(
          title: monthLeftTitle(mark),
          amount: detail.result.abs(),
          touch: touch,
          strong: true,
        ),
        if (detail.warehouse != 0) ...[
          const AISurfaceRule(),
          CashAmountRow(
            key: const ValueKey('month-warehouse'),
            icon: Icons.inventory_outlined,
            title: 'Ajustes de bodega, aparte',
            amount: detail.warehouse,
            touch: touch,
            expanded: detail.warehouseLines.isEmpty ? null : _warehouse,
            arrow: detail.warehouseLines.isEmpty
                ? null
                : _warehouse
                    ? Icons.expand_less
                    : Icons.expand_more,
            onTap: detail.warehouseLines.isEmpty
                ? null
                : () => setState(() => _warehouse = !_warehouse),
          ),
          if (_warehouse && detail.warehouseLines.isNotEmpty)
            MonthLines(
              key: const ValueKey('month-lines-warehouse'),
              lines: detail.warehouseLines,
              month: aheadMonth(detail.month, today: detail.month),
              previous: null,
            ),
        ],
      ]),
    ];
  }

  // Lo que falta para creerle, y lo que cambió después ---------------------------

  List<Widget> _pending(
    MonthReview review,
    MonthDetail detail, {
    required bool touch,
  }) {
    final checks = [
      for (final check in detail.checks)
        if (!check.waiting) check,
      for (final check in detail.checks)
        if (check.waiting) check,
    ];
    final open = checks.where((check) => !check.waiting).length;
    return [
      AISurfaceTitle(
        title: open > 0 || checks.isEmpty ? 'Por revisar' : 'Todavía falta',
        trailing: open > 1 ? '$open' : null,
      ),
      AISurface.rows(children: [
        if (checks.isEmpty)
          const _AllClear()
        else
          for (final (index, check) in checks.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            ..._checkRows(review, check, touch: touch),
          ],
      ]),
      if (detail.closedResult case final was?) ...[
        const AISurfaceTitle(title: 'Cambió después de cerrar'),
        AISurface.rows(children: [
          ..._lateRows(review, detail, touch: touch),
          CashAmountRow(
            title: '${was < 0 ? 'Faltaban' : 'Quedaban'} '
                '${cashMoney(was.abs())}',
            facts: [
              if (detail.closedAt case final at?)
                monthClosedLabel(at, today: review.today),
            ],
            touch: touch,
            reservesArrow: false,
            trailing: AIRowButton(
              key: const ValueKey('month-accept'),
              label: 'Dejar así',
              busy: _accepting,
              touch: touch,
              width: AIRowButton.columnWidth,
              semanticLabel: 'Dejar así el mes',
              onPressed: () => _accept(detail.month),
            ),
          ),
        ]),
      ],
    ];
  }

  List<Widget> _checkRows(
    MonthReview review,
    MonthCheck check, {
    required bool touch,
  }) {
    final text = monthCheckText(check, today: review.today);
    final route = monthCheckRoute(check);
    final open = _check == check.kind && route == null;
    return [
      CashAmountRow(
        key: ValueKey('month-check-${check.billKey ?? check.kind.code}'),
        icon: switch (check.kind) {
          MonthCheckKind.statement ||
          MonthCheckKind.bank =>
            Icons.account_balance_outlined,
          MonthCheckKind.cash => Icons.payments_outlined,
          MonthCheckKind.wages => Icons.person_outline,
          MonthCheckKind.rent => Icons.home_outlined,
          MonthCheckKind.bill => Icons.receipt_long_outlined,
          MonthCheckKind.owed => Icons.shopping_bag_outlined,
        },
        title: text.title,
        facts: text.facts,
        touch: touch,
        expanded: route == null ? open : null,
        arrow: route != null
            ? Icons.chevron_right
            : open
                ? Icons.expand_less
                : Icons.expand_more,
        onTap: () => route != null
            ? widget.onOpenRoute(route)
            : setState(() => _check = open ? null : check.kind),
      ),
      if (open)
        for (final line in check.lines) ...[
          const AISurfaceRule.inner(indent: 32),
          ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: CashAmountRow(
              indent: 32,
              title: line.title,
              facts: monthCheckLineFacts(line),
              amount: line.amount,
              touch: touch,
              arrow: Icons.chevron_right,
              onTap: () => widget.onOpenRoute(monthCheckLineRoute(check, line)),
            ),
          ),
        ],
    ];
  }

  List<Widget> _lateRows(
    MonthReview review,
    MonthDetail detail, {
    required bool touch,
  }) =>
      detail.late.isEmpty
          // Algo que se borró o se revirtió no deja qué abrir: se dice qué
          // parte cambió.
          ? [
              for (final change in detail.changes) ...[
                CashAmountRow(
                  icon: Icons.edit_outlined,
                  title: monthPartTitle(change.kind),
                  facts: ['antes ${cashMoney(change.was)}'],
                  amount: change.effect,
                  signed: true,
                  touch: touch,
                ),
                const AISurfaceRule(),
              ],
            ]
          : [
              for (final late in detail.late) ...[
                CashAmountRow(
                  key: ValueKey('month-late-${late.id}'),
                  icon: late.isExpense
                      ? Icons.receipt_long_outlined
                      : Icons.library_books_outlined,
                  title: late.title,
                  facts: [monthLateFact(late)],
                  amount: late.amount,
                  signed: true,
                  touch: touch,
                  arrow: Icons.chevron_right,
                  onTap: () => widget.onOpenRoute(late.isExpense
                      ? '/accounting/expenses/${late.id}'
                      : '/accounting/journal-entries'),
                ),
                const AISurfaceRule(),
              ],
            ];
}

/// Nada por mirar: todo lo de ese mes está explicado.
class _AllClear extends StatelessWidget {
  const _AllClear();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final ink = roles.brightness == Brightness.dark
        ? roles.success.accent
        : roles.success.onContainer;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AISurface.inset,
        vertical: 14,
      ),
      child: Row(
        children: [
          Icon(Icons.check, size: 19, color: ink),
          const SizedBox(width: 13),
          Expanded(
            child: Text(
              'Todo explicado',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una parte por dentro: sus líneas, con el mes anterior al lado.
class MonthLines extends StatelessWidget {
  const MonthLines({
    super.key,
    required this.lines,
    required this.month,
    required this.previous,
  });

  final List<MonthLine> lines;
  final String month;

  /// Nulo si no se compara.
  final String? previous;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(
      fontSize: 12.6,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: LayoutBuilder(
        builder: (context, box) {
          final column = MediaQuery.textScalerOf(context).scale(102);
          // Las mismas márgenes que la fila de arriba: los montos caen debajo
          // del suyo.
          final left = box.maxWidth < 420 ? AISurface.inset : 48.0;
          const right = 34.0;
          final room = box.maxWidth - left - right;
          // Con letra grande o en un teléfono angosto, el mes anterior baja.
          final both = previous != null && room - column * 2 >= 96;
          return Padding(
            padding: EdgeInsets.fromLTRB(left, 10, right, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (both)
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          const Spacer(),
                          _cell(previous!, column, small),
                          _cell(month, column, small),
                        ],
                      ),
                    ),
                  ),
                for (final line in lines)
                  _line(context, line, column: column, both: both),
              ],
            ),
          );
        },
      ),
    );
  }

  static Widget _cell(String text, double width, TextStyle style) => SizedBox(
        width: width,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(text, maxLines: 1, style: style),
        ),
      );

  static String _amount(int? value) => value == null || value == 0
      ? '—'
      : value < 0
          ? '−${cashMoney(-value)}'
          : cashMoney(value);

  Widget _line(
    BuildContext context,
    MonthLine line, {
    required double column,
    required bool both,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final before = line.before;
    final quiet = TextStyle(
      fontSize: 13.8,
      letterSpacing: -0.1,
      color: scheme.onSurfaceVariant,
      fontFeatures: _figures,
    );
    return Semantics(
      container: true,
      label: [
        line.label,
        '$month ${_amount(line.value)}',
        if (previous != null) '$previous ${_amount(before)}',
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.label,
                    style: TextStyle(
                      fontSize: 13.8,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (!both && previous != null)
                    Text('$previous ${_amount(before)}',
                        style: quiet.copyWith(fontSize: 12.8)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (both) _cell(_amount(before), column, quiet),
            _cell(
              _amount(line.value),
              column,
              TextStyle(
                fontSize: 13.8,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.1,
                color: scheme.onSurface,
                fontFeatures: _figures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
