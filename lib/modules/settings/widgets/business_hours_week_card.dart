import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../services/business_hours_service.dart';

const businessDayNames = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];

String businessHoursTime(int minutes) =>
    '${'${minutes ~/ 60}'.padLeft(2, '0')}:${'${minutes % 60}'.padLeft(2, '0')}';

/// «8,5 h», con coma y sin ceros de más.
String businessHoursLength(int minutes) {
  final hours = (minutes / 60).toStringAsFixed(2).replaceFirst('.', ',');
  return '${hours.replaceFirst(RegExp(r',?0+$'), '')} h';
}

/// La semana del horario de atención: se abre o cierra un día, se cambian sus
/// horas y se ve su largo contra los demás.
class BusinessHoursWeekCard extends StatelessWidget {
  const BusinessHoursWeekCard({
    super.key,
    required this.week,
    required this.canEdit,
    required this.onChanged,
  });

  final BusinessHoursWeek week;
  final bool canEdit;
  final ValueChanged<BusinessHoursWeek> onChanged;

  static const _usual = [BusinessHoursSpan(10 * 60 + 30, 19 * 60)];

  int _minutesOf(int day) =>
      week[day]!.fold(0, (sum, span) => sum + math.max(0, span.minutes));

  void _set(int day, List<BusinessHoursSpan> spans) =>
      onChanged({...week, day: spans});

  /// Un día que se abre parte con las horas del anterior que abre.
  void _toggle(int day, bool open) {
    if (!open) return _set(day, const []);
    final near = [
      for (var back = 1; back < 7; back++) week[(day - back - 1) % 7 + 1]!,
    ].where((spans) => spans.isNotEmpty).firstOrNull;
    _set(day, near ?? _usual);
  }

  Future<void> _pick(
      BuildContext context, int day, int index, bool opening) async {
    final span = week[day]![index];
    final current = opening ? span.opens : span.closes;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      initialEntryMode: MediaQuery.sizeOf(context).width >= 900
          ? TimePickerEntryMode.input
          : TimePickerEntryMode.dial,
      helpText: '${businessDayNames[day - 1]} · ${opening ? 'Abre' : 'Cierra'}',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    final minutes = picked.hour * 60 + picked.minute;
    final spans = [...week[day]!];
    spans[index] = opening
        ? BusinessHoursSpan(minutes, span.closes)
        : BusinessHoursSpan(span.opens, minutes);
    _set(day, spans);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final total = [for (var day = 1; day <= 7; day++) _minutesOf(day)]
        .fold(0, (sum, minutes) => sum + minutes);
    final alike = [
      for (var day = 2; day <= 5; day++)
        businessHoursSame(week[1]!, week[day]!),
    ].every((same) => same);
    final spans = week.values.expand((spans) => spans);
    final from = spans.fold(8 * 60, (low, span) => math.min(low, span.opens));
    final to = spans.fold(21 * 60, (high, span) => math.max(high, span.closes));

    return BusinessHoursCard(
      title: 'Semana',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canEdit && !alike)
            VbButton(
              label: 'Igualar lunes a viernes',
              variant: VbButtonVariant.text,
              onPressed: () => onChanged({
                ...week,
                for (var day = 2; day <= 5; day++) day: week[1]!,
              }),
            ),
          const SizedBox(width: 8),
          Text(
            businessHoursLength(total),
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ],
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 560;
        return Column(
          children: [
            if (wide) _Scale(from: from, to: to, color: muted),
            for (var day = 1; day <= 7; day++)
              _DayRow(
                name: businessDayNames[day - 1],
                spans: week[day]!,
                minutes: _minutesOf(day),
                wide: wide,
                first: day == 1,
                from: from,
                to: to,
                onToggle: canEdit ? (open) => _toggle(day, open) : null,
                onPick: canEdit
                    ? (index, opening) => _pick(context, day, index, opening)
                    : null,
              ),
          ],
        );
      }),
    );
  }
}

bool businessHoursSame(List<BusinessHoursSpan> a, List<BusinessHoursSpan> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

/// La tarjeta plana de la pantalla: título de 16 y su dato o control arriba a
/// la derecha.
class BusinessHoursCard extends StatelessWidget {
  const BusinessHoursCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// El ancho que ocupan el interruptor, el día y las horas antes de la barra, y
/// el del largo después.
const double _leadWidth = 340;
const double _lengthWidth = 52;

class _Scale extends StatelessWidget {
  const _Scale({required this.from, required this.to, required this.color});

  final int from;
  final int to;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: color);
    final hours = [
      for (var hour = (from / 120).ceil() * 2; hour * 60 <= to; hour += 2) hour,
    ];
    return ExcludeSemantics(
      child: SizedBox(
        height: 20,
        child: Row(
          children: [
            const SizedBox(width: _leadWidth),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final hour in hours)
                      Positioned(
                        left: constraints.maxWidth *
                                (hour * 60 - from) /
                                (to - from) -
                            12,
                        width: 24,
                        child: Text(
                          '$hour',
                          textAlign: TextAlign.center,
                          style: style,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: _lengthWidth),
          ],
        ),
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.name,
    required this.spans,
    required this.minutes,
    required this.wide,
    required this.first,
    required this.from,
    required this.to,
    required this.onToggle,
    required this.onPick,
  });

  final String name;
  final List<BusinessHoursSpan> spans;
  final int minutes;
  final bool wide;
  final bool first;
  final int from;
  final int to;
  final ValueChanged<bool>? onToggle;
  final void Function(int index, bool opening)? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final muted =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final open = spans.isNotEmpty;

    final hours = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          wide ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        if (!open) Text('Cerrado', style: muted),
        for (var index = 0; index < spans.length; index++) ...[
          if (index > 0) const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _TimeField(
                time: businessHoursTime(spans[index].opens),
                semanticLabel: '$name, abre',
                onTap: onPick == null ? null : () => onPick!(index, true),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text('a', style: muted),
              ),
              _TimeField(
                time: businessHoursTime(spans[index].closes),
                semanticLabel: '$name, cierra',
                wrong: !spans[index].valid,
                onTap: onPick == null ? null : () => onPick!(index, false),
              ),
            ],
          ),
          if (!spans[index].valid)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Cierra antes de abrir',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: roles.danger.onContainer),
              ),
            ),
        ],
      ],
    );
    final toggle = SizedBox(
      width: 64,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          label: '$name abierto',
          child: Switch(value: open, onChanged: onToggle),
        ),
      ),
    );
    final day = Text(
      name,
      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
    );

    return Container(
      constraints: BoxConstraints(minHeight: wide ? 54 : 60),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: wide
          ? Row(
              children: [
                SizedBox(
                  width: _leadWidth,
                  child: Row(children: [
                    toggle,
                    SizedBox(width: 92, child: day),
                    Flexible(child: _Fitted(right: false, child: hours)),
                  ]),
                ),
                Expanded(
                  child: _DayBar(spans: spans, from: from, to: to),
                ),
                SizedBox(
                  width: _lengthWidth,
                  child: _Fitted(
                    right: true,
                    child: Text(
                      open ? businessHoursLength(minutes) : '—',
                      style: muted?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            )
          : Row(children: [
              toggle,
              day,
              const SizedBox(width: 8),
              Expanded(child: _Fitted(right: true, child: hours)),
            ]),
    );
  }
}

/// Con la letra grande del sistema las horas se achican antes que cortarse.
class _Fitted extends StatelessWidget {
  const _Fitted({required this.right, required this.child});

  final bool right;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final alignment = right ? Alignment.centerRight : Alignment.centerLeft;
    return Align(
      alignment: alignment,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: child,
      ),
    );
  }
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.time,
    required this.semanticLabel,
    required this.onTap,
    this.wrong = false,
  });

  final String time;
  final String semanticLabel;
  final VoidCallback? onTap;
  final bool wrong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      value: time,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: BoxConstraints(minHeight: touch ? 48 : 36),
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: wrong ? roles.danger.accent : scheme.outlineVariant,
              ),
            ),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                time,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: onTap == null
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El largo del día sobre la misma escala que los demás.
class _DayBar extends StatelessWidget {
  const _DayBar({required this.spans, required this.from, required this.to});

  final List<BusinessHoursSpan> spans;
  final int from;
  final int to;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        height: 10,
        child: LayoutBuilder(builder: (context, constraints) {
          final scale = constraints.maxWidth / (to - from);
          return Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
              for (final span in spans)
                if (span.valid)
                  Positioned(
                    left: (span.opens - from) * scale,
                    width: span.minutes * scale,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
            ],
          );
        }),
      ),
    );
  }
}
