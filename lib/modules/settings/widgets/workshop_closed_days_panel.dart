import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_status_badge.dart';
import '../services/workshop_calendar_service.dart';

/// «Días cerrados» de Ajustes › Horario de atención (R-48): el calendario del
/// taller de los próximos 12 meses. Los feriados nacionales entran solos; aquí
/// se abre o se cierra uno y se anota un cierre propio. Lo leen los
/// recordatorios y las horas abiertas de las métricas.
class WorkshopClosedDaysPanel extends StatefulWidget {
  const WorkshopClosedDaysPanel({super.key, WorkshopCalendarService? service})
      : _service = service;

  final WorkshopCalendarService? _service;

  @override
  State<WorkshopClosedDaysPanel> createState() =>
      _WorkshopClosedDaysPanelState();
}

class _WorkshopClosedDaysPanelState extends State<WorkshopClosedDaysPanel> {
  late final WorkshopCalendarService _service =
      widget._service ?? WorkshopCalendarService();
  List<WorkshopCalendarDay> _days = const [];
  bool _loading = true;
  String? _loadError;

  /// El día que se está guardando: su control queda quieto hasta la respuesta,
  /// así un toque doble no manda dos comandos.
  DateTime? _saving;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final days = await _service.load();
      if (!mounted) return;
      setState(() {
        _days = days;
        _loading = false;
        _loadError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'No se pudo leer el calendario';
      });
    }
  }

  Future<void> _set(DateTime day, {required bool closed, String? name}) async {
    if (_saving != null) return;
    setState(() => _saving = day);
    try {
      await _service.setDay(day, closed: closed, name: name);
      await _load();
    } on WorkshopCalendarException catch (error) {
      _snack(error.label);
    } catch (_) {
      _snack('No se guardó el día');
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  Future<void> _addClosure() async {
    final result = await showDialog<({DateTime day, String name})>(
      context: context,
      builder: (context) => const _AddClosureDialog(),
    );
    if (result == null || !mounted) return;
    await _set(result.day, closed: true, name: result.name);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final shut = [
      for (final day in _days)
        if (day.closed && !day.weekClosed) day,
    ];
    final lostHours = shut.fold<double>(0, (sum, day) => sum + day.weekHours);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 640;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                wide: wide,
                // Sin el calendario leído no hay cifras: un «0 días» mientras
                // carga, o cuando la lectura falla, parece un dato.
                known: !_loading && _loadError == null,
                count: shut.length,
                lostHours: lostHours,
                next: shut.isEmpty ? null : shut.first,
                onAdd: _saving == null ? _addClosure : null,
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: LinearProgressIndicator(),
                )
              else if (_loadError != null)
                _Message(
                  text: _loadError!,
                  action: VbButton(
                    label: 'Reintentar',
                    variant: VbButtonVariant.text,
                    onPressed: () {
                      setState(() => _loading = true);
                      _load();
                    },
                  ),
                )
              else if (_days.isEmpty)
                const _Message(text: 'Sin días cerrados en 12 meses')
              else
                for (var index = 0; index < _days.length; index++)
                  _DayRow(
                    day: _days[index],
                    wide: wide,
                    first: index == 0,
                    saving: _saving == _days[index].day,
                    locked: _saving != null,
                    onSet: (closed) => _set(_days[index].day, closed: closed),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.wide,
    required this.known,
    required this.count,
    required this.lostHours,
    required this.next,
    required this.onAdd,
  });

  final bool wide;
  final bool known;
  final int count;
  final double lostHours;
  final WorkshopCalendarDay? next;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Días cerrados',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          'Próximos 12 meses',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final figures = !known
        ? null
        : Wrap(
            spacing: 20,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              _Figure(value: '$count', label: count == 1 ? 'día' : 'días'),
              _Figure(value: '${formatHours(lostHours)} h', label: 'sin abrir'),
              if (next != null)
                _Figure(value: shortDate(next!.day), label: 'próximo'),
            ],
          );
    final add = VbButton(
      label: 'Agregar cierre',
      icon: Icons.add,
      onPressed: onAdd,
      expand: !wide,
    );

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          title,
          const Spacer(),
          if (figures != null) ...[figures, const SizedBox(width: 20)],
          add,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        if (figures != null) ...[const SizedBox(height: 10), figures],
        const SizedBox(height: 12),
        add,
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$value ',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(
            text: label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.wide,
    required this.first,
    required this.saving,
    required this.locked,
    required this.onSet,
  });

  final WorkshopCalendarDay day;
  final bool wide;
  final bool first;
  final bool saving;
  final bool locked;
  final ValueChanged<bool> onSet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final muted = day.weekClosed;
    final ink = muted ? colorScheme.onSurfaceVariant : colorScheme.onSurface;

    final Widget state;
    if (saving) {
      state = const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (day.weekClosed) {
      state = Text(
        day.isSunday ? 'Domingo' : 'Sin turno',
        style: theme.textTheme.bodyMedium?.copyWith(color: ink),
      );
    } else if (day.irrenunciable) {
      state = _IrrenunciableState(compact: !wide);
    } else if (day.isHoliday) {
      state = SizedBox(
        width: wide ? 190 : 150,
        child: VbSegmented<bool>(
          options: const [
            VbSegmentedOption(value: true, label: 'Cierra'),
            VbSegmentedOption(value: false, label: 'Abre'),
          ],
          value: day.closed,
          onChanged: locked ? (_) {} : onSet,
          groupLabel: day.name,
        ),
      );
    } else {
      state = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Cerrado',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          VbButton(
            label: 'Quitar',
            variant: VbButtonVariant.text,
            onPressed: locked ? null : () => onSet(false),
            disabledReason: locked ? 'Guardando' : null,
          ),
        ],
      );
    }

    final origin = VbStatusBadge(
      label: day.isHoliday ? 'Feriado' : 'Del taller',
      tone: day.isHoliday ? VbStatusTone.info : VbStatusTone.neutral,
      dense: true,
    );

    final border =
        first ? null : Border(top: BorderSide(color: roles.hairline));

    if (wide) {
      return Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(border: border),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 136,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    shortDate(day.day),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                  Text(
                    '${day.day.year}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Text(
                day.name,
                style: theme.textTheme.bodyMedium?.copyWith(color: ink),
              ),
            ),
            SizedBox(
                width: 120,
                child: Align(alignment: Alignment.centerLeft, child: origin)),
            SizedBox(
              width: 280,
              child: Align(alignment: Alignment.centerLeft, child: state),
            ),
          ],
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      decoration: BoxDecoration(border: border),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Column(
              children: [
                Text(
                  '${day.day.day}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: ink,
                    height: 1,
                  ),
                ),
                Text(
                  monthNames[day.day.month - 1].toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  day.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                Text(
                  [
                    longWeekdayNames[day.day.weekday - 1],
                    if (day.irrenunciable) 'irrenunciable',
                    if (!day.isHoliday) 'del taller',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          state,
        ],
      ),
    );
  }
}

class _IrrenunciableState extends StatelessWidget {
  const _IrrenunciableState({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const badge = VbStatusBadge(
      label: 'Irrenunciable',
      tone: VbStatusTone.warning,
      icon: Icons.lock_outline,
      semanticLabel: 'Cerrado, irrenunciable',
    );
    if (compact) return badge;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        badge,
        const SizedBox(width: 10),
        Flexible(
          child: ExcludeSemantics(
            child: Text(
              'Cerrado',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class _AddClosureDialog extends StatefulWidget {
  const _AddClosureDialog();

  @override
  State<_AddClosureDialog> createState() => _AddClosureDialogState();
}

class _AddClosureDialogState extends State<_AddClosureDialog> {
  final _name = TextEditingController();
  DateTime? _day;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? today,
      firstDate: today.subtract(const Duration(days: 366)),
      lastDate: today.add(const Duration(days: 731)),
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  @override
  Widget build(BuildContext context) {
    final day = _day;
    return AlertDialog(
      title: const Text('Agregar cierre'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VbButton(
              label: day == null ? 'Fecha' : '${shortDate(day)} ${day.year}',
              icon: Icons.event_outlined,
              variant: VbButtonVariant.secondary,
              onPressed: _pick,
              expand: true,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nombre',
                hintText: 'Vacaciones, inventario…',
              ),
            ),
          ],
        ),
      ),
      actions: [
        VbButton(
          label: 'Cancelar',
          variant: VbButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VbButton(
          label: 'Guardar',
          disabledReason: day == null ? 'Falta la fecha' : null,
          onPressed: day == null
              ? null
              : () => Navigator.of(context).pop((
                    day: day,
                    name: _name.text.trim().isEmpty
                        ? 'Cerrado'
                        : _name.text.trim(),
                  )),
        ),
      ],
    );
  }
}

const weekdayNames = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const longWeekdayNames = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];
const monthNames = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// «vie 25 dic».
String shortDate(DateTime day) =>
    '${weekdayNames[day.weekday - 1]} ${day.day} ${monthNames[day.month - 1]}';

/// 103.5 → «103,5»; 22.0 → «22».
String formatHours(double hours) {
  final rounded = (hours * 10).round() / 10;
  if (rounded == rounded.roundToDouble()) return rounded.toStringAsFixed(0);
  return rounded.toStringAsFixed(1).replaceAll('.', ',');
}
