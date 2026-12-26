import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../themes/vinabike_theme_roles.dart';
import '../../utils/shop_time.dart';
import '../../widgets/vb_status_badge.dart';
import '../home_range.dart';
import '../worker_weeks.dart';
import 'home_ui.dart';

/// Lo primero que ve un trabajador (dueño, 2026-12-26): sus horas de la semana
/// y lo que va a cobrar, y al lado sus últimas semanas.
class WorkerWeeksView extends StatelessWidget {
  const WorkerWeeksView({super.key, required this.controller});

  final WorkerWeeksController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.absent) return const SizedBox.shrink();
        final weeks = controller.weeks;
        if (weeks == null) {
          return HomeCard(
            child: SizedBox(
              height: 168,
              child: Center(
                child: controller.failed
                    ? TextButton.icon(
                        onPressed: controller.load,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('No cargó · Reintentar'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                      )
                    : const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
              ),
            ),
          );
        }
        return LayoutBuilder(builder: (context, constraints) {
          final beside = constraints.maxWidth >= 860;
          final week = _WeekCard(weeks: weeks, stretch: beside);
          final history = _WeeksCard(
            weeks: weeks,
            phone: constraints.maxWidth < 600,
          );
          if (!beside) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [week, const SizedBox(height: 14), history],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 10, child: week),
                const SizedBox(width: 18),
                Expanded(flex: 17, child: history),
              ],
            ),
          );
        });
      },
    );
  }
}

/// «13,7 h», «8 h».
String workerHours(double hours) => '${_plainHours(hours)} h';

String _plainHours(double hours) =>
    homeDecimal(hours).replaceFirst(RegExp(r',0$'), '');

String _clock(DateTime moment) {
  final shop = shopTime(moment);
  return '${shop.hour}:${shop.minute.toString().padLeft(2, '0')}';
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.weeks, required this.stretch});

  final WorkerWeeks weeks;

  /// Al lado de las semanas: los días toman el alto que sobra.
  final bool stretch;

  static const _names = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final current = weeks.current;
    final usual = weeks.usualHours;
    final since = weeks.openSince;
    final share = usual == null || usual <= 0 ? null : current.hours / usual;
    final longest =
        weeks.days.fold<double>(9, (top, day) => math.max(top, day.hours));
    final small = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      color: scheme.onSurfaceVariant,
      fontFeatures: homeTabular,
    );

    Widget figure(String value, String label, {bool accent = false}) =>
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 1,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 34,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1.2,
                  color: accent ? scheme.primary : null,
                  fontFeatures: homeTabular,
                ),
              ),
              const SizedBox(height: 2),
              Text(label, style: small?.copyWith(fontSize: 13)),
            ],
          ),
        );

    final days = Row(
      crossAxisAlignment:
          stretch ? CrossAxisAlignment.stretch : CrossAxisAlignment.end,
      children: [
        for (final (index, day) in weeks.days.indexed) ...[
          if (index > 0) const SizedBox(width: 6),
          Expanded(
            child: _DayBar(
              day: day,
              name: day.day == weeks.today ? 'Hoy' : _names[index],
              today: day.day == weeks.today,
              fraction: day.hours / longest,
              running: since != null && day.day == weeks.today,
              stretch: stretch,
            ),
          ),
        ],
      ],
    );

    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeCardHead(
            title: 'Mi semana',
            subtitle: homeDateSpan(current.monday, current.sunday),
            trailing: since == null
                ? null
                : VbStatusBadge(
                    label: 'En turno desde las ${_clock(since)}',
                    tone: VbStatusTone.success,
                    large: true,
                  ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 22,
            runSpacing: 8,
            children: [
              if (weeks.hasPay)
                figure(homeMoney(current.amount), 'Pago esperado',
                    accent: true),
              figure(workerHours(current.hours), 'Trabajadas'),
            ],
          ),
          if (share != null) ...[
            const SizedBox(height: 14),
            HomeTrack(
              fraction: share.clamp(0.0, 1.0),
              color: roles.chart.sales,
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${homePercent(share, decimals: 0)} de una semana habitual',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  [
                    workerHours(usual!),
                    if (weeks.rate > 0) homeMoney(usual * weeks.rate),
                  ].join(' · '),
                  style: small,
                ),
              ],
            ),
          ],
          if (weeks.advance > 0 && identical(weeks.nextPaid, current)) ...[
            const SizedBox(height: 8),
            _Advance(amount: weeks.advance),
          ],
          const SizedBox(height: 16),
          if (stretch) Expanded(child: days) else days,
        ],
      ),
    );
  }
}

/// Lo que ya se adelantó, cuando se descuenta de esta misma semana.
class _Advance extends StatelessWidget {
  const _Advance({required this.amount});

  final double amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: homeTabular,
    );
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Anticipo por descontar',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            homeMoney(-amount),
            style: style?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar({
    required this.day,
    required this.name,
    required this.today,
    required this.fraction,
    required this.running,
    required this.stretch,
  });

  final WorkerDay day;
  final String name;
  final bool today;
  final double fraction;
  final bool running;
  final bool stretch;

  static const _height = 70.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final start = day.start;
    final end = day.end;
    final column = DecoratedBox(
      decoration: BoxDecoration(
        color: today ? roles.selectionContainer : roles.hairline,
        borderRadius: BorderRadius.circular(9),
        border: today ? Border.all(color: roles.accentBorder) : null,
      ),
      child: SizedBox(
        width: double.infinity,
        child: day.hours <= 0
            ? null
            : FractionallySizedBox(
                alignment: Alignment.bottomCenter,
                heightFactor: fraction.clamp(0.06, 1.0),
                child: HomeBar(
                  top: roles.chart.sales,
                  deep: roles.chart.salesDeep,
                  running: running,
                  radius: BorderRadius.circular(9),
                ),
              ),
      ),
    );
    return Semantics(
      label: [
        homeDayShort(day.day),
        workerHours(day.hours),
        if (start != null)
          'de ${_clock(start)}${end == null ? '' : ' a ${_clock(end)}'}',
      ].join(', '),
      excludeSemantics: true,
      // La entrada y la salida: con un toque, o con el mouse encima.
      child: Tooltip(
        triggerMode: TooltipTriggerMode.tap,
        message: start == null
            ? ''
            : '${_clock(start)} – ${end == null ? 'ahora' : _clock(end)}',
        child: Column(
          children: [
            SizedBox(
              height: 18,
              child: day.hours <= 0
                  ? null
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _plainHours(day.hours),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: homeTabular,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 4),
            if (stretch)
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _height),
                  child: column,
                ),
              )
            else
              SizedBox(height: _height, child: column),
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                fontWeight: today ? FontWeight.w700 : FontWeight.w500,
                color: today ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeksCard extends StatefulWidget {
  const _WeeksCard({required this.weeks, required this.phone});

  final WorkerWeeks weeks;
  final bool phone;

  /// Una barra por dedo en el teléfono; en ancho, las trece.
  int get shown => phone ? 8 : 13;

  @override
  State<_WeeksCard> createState() => _WeeksCardState();
}

class _WeeksCardState extends State<_WeeksCard> {
  bool _pay = false;
  DateTime? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final all = widget.weeks.weeks;
    final weeks = all.sublist(math.max(0, all.length - widget.shown));
    final selected = weeks.firstWhere(
      (week) => week.monday == _selected,
      orElse: () => weeks.last,
    );
    final pay = _pay && widget.weeks.hasPay;
    double value(WorkerWeek week) => pay ? week.amount : week.hours;
    final top = weeks.fold<double>(1, (max, w) => math.max(max, value(w)));

    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeCardHead(
            title: 'Mis semanas',
            subtitle:
                weeks.length == 1 ? 'La primera' : 'Últimas ${weeks.length}',
            trailing: !widget.weeks.hasPay
                ? null
                : HomeSegmented<bool>(
                    touch: widget.phone,
                    options: const {false: 'Horas', true: 'Pago'},
                    selected: pay,
                    onSelect: (value) => setState(() => _pay = value),
                  ),
          ),
          const SizedBox(height: 12),
          _SelectedWeek(
            week: selected,
            current: selected.monday == widget.weeks.current.monday,
            hasPay: widget.weeks.hasPay,
            phone: widget.phone,
            advance: selected.monday == widget.weeks.nextPaid.monday &&
                    selected.monday != widget.weeks.current.monday
                ? widget.weeks.advance
                : 0,
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 196,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final week in weeks)
                  Expanded(
                    child: _WeekBar(
                      week: week,
                      caption: value(week) <= 0
                          ? ''
                          : pay
                              ? '${(week.amount / 1000).round()}k'
                              : _plainHours(week.hours),
                      fraction: value(week) / top,
                      selected: week.monday == selected.monday,
                      sales: roles.chart.sales,
                      deep: roles.chart.salesDeep,
                      onTap: () => setState(() => _selected = week.monday),
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: Row(
              children: [
                for (final week in weeks)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Text(
                          homeDayShort(week.monday),
                          maxLines: 1,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            letterSpacing: -0.2,
                            color: week.monday == selected.monday
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                            fontWeight: week.monday == selected.monday
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La semana elegida, con lo que se trabajó, lo que vale y en qué va su pago.
class _SelectedWeek extends StatelessWidget {
  const _SelectedWeek({
    required this.week,
    required this.current,
    required this.hasPay,
    required this.phone,
    required this.advance,
  });

  final WorkerWeek week;
  final bool current;
  final bool hasPay;
  final bool phone;

  /// El anticipo que se le descuenta a esta semana, o cero.
  final double advance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final strong = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
      fontFeatures: homeTabular,
    );
    final paidOn = week.paidOn;
    final (state, tone) = switch (week.state) {
      WorkerWeekState.running => ('En curso', VbStatusTone.info),
      WorkerWeekState.due => ('Por pagar', VbStatusTone.warning),
      WorkerWeekState.paid => (
          paidOn == null ? 'Pagado' : 'Pagado ${homeDayShort(paidOn)}',
          VbStatusTone.success,
        ),
      WorkerWeekState.none => ('Sin horas', VbStatusTone.neutral),
    };
    final title = Text(
      current ? 'Esta semana' : homeDateSpan(week.monday, week.sunday),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: strong,
    );
    final badge = VbStatusBadge(label: state, tone: tone, large: true);
    final figures = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(workerHours(week.hours), style: strong),
        if (hasPay) ...[
          const SizedBox(width: 12),
          Text(
            homeMoney(week.amount),
            style: strong?.copyWith(color: scheme.primary),
          ),
        ],
      ],
    );
    final discount = advance <= 0
        ? null
        : Text(
            'Anticipo ${homeMoney(-advance)}',
            maxLines: 1,
            style: strong?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          );
    Widget fit(Widget child, Alignment side) => Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: side,
            child: child,
          ),
        );
    // El mismo alto para todas: tocar otra semana no mueve el gráfico.
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          child: phone
              ? Column(
                  children: [
                    Row(children: [
                      Expanded(child: title),
                      const SizedBox(width: 10),
                      badge,
                    ]),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        fit(figures, Alignment.centerLeft),
                        if (discount != null) ...[
                          const SizedBox(width: 12),
                          fit(discount, Alignment.centerRight),
                        ],
                      ],
                    ),
                  ],
                )
              : Row(children: [
                  Expanded(child: title),
                  if (discount != null) ...[
                    discount,
                    const SizedBox(width: 16),
                  ],
                  figures,
                  const SizedBox(width: 12),
                  badge,
                ]),
        ),
      ),
    );
  }
}

class _WeekBar extends StatelessWidget {
  const _WeekBar({
    required this.week,
    required this.caption,
    required this.fraction,
    required this.selected,
    required this.sales,
    required this.deep,
    required this.onTap,
  });

  final WorkerWeek week;
  final String caption;
  final double fraction;
  final bool selected;
  final Color sales;
  final Color deep;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: [
        homeDateSpan(week.monday, week.sunday),
        workerHours(week.hours),
        if (week.amount > 0) homeMoney(week.amount),
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? roles.selectionContainer : Colors.transparent,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(builder: (context, constraints) {
            final room = constraints.maxHeight - 28;
            return Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(
                      caption,
                      maxLines: 1,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w600,
                        color: selected
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                        fontFeatures: homeTabular,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                FractionallySizedBox(
                  widthFactor: 0.72,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 46),
                      child: AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        width: double.infinity,
                        height:
                            fraction <= 0 ? 0 : math.max(3, room * fraction),
                        // Las que no se miran bajan un poco el tono.
                        child: Opacity(
                          opacity: selected ? 1 : 0.42,
                          child: HomeBar(
                            top: sales,
                            deep: deep,
                            running: week.state == WorkerWeekState.running,
                            radius: const BorderRadius.vertical(
                              top: Radius.circular(7),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}
