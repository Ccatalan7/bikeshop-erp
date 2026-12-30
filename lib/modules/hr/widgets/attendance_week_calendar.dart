import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark.dart';

class AttendanceWeekWorker {
  const AttendanceWeekWorker({
    required this.id,
    required this.fullName,
    required this.initials,
    required this.jobTitle,
    required this.color,
    this.photoUrl,
  });

  final String id;
  final String fullName;
  final String initials;
  final String jobTitle;
  final Color color;
  final String? photoUrl;
}

class AttendanceWeekEntry {
  const AttendanceWeekEntry({
    required this.id,
    required this.workerId,
    required this.checkIn,
    required this.status,
    this.checkOut,
  });

  final String id;
  final String workerId;
  final DateTime checkIn;
  final DateTime? checkOut;
  final String status;

  bool get isOngoing => status == 'ongoing' && checkOut == null;

  /// Otro día se fue sin marcar y falta su hora.
  bool get lacksExit => status == 'review' && checkOut == null;

  Duration get duration {
    if (checkOut != null) return checkOut!.difference(checkIn);
    if (isOngoing) return DateTime.now().difference(checkIn);
    return Duration.zero;
  }
}

/// La semana de cada trabajador. Los días ocupan todo el ancho que hay; si no
/// alcanza para leer una hora entera, la tabla se corre de lado. El domingo sale
/// cuando alguien lo trabajó: vacío, empujaba al sábado fuera de la pantalla.
class AttendanceWeekCalendar extends StatelessWidget {
  const AttendanceWeekCalendar({
    super.key,
    required this.weekStart,
    required this.workers,
    required this.entriesByWorkerId,
    required this.toDisplayTimeZone,
    this.onEntryTap,
    this.padding = const EdgeInsets.all(16),
    this.workerColumnWidth = 240,
    this.minDayColumnWidth = 152,
    this.headerHeight = 74,
    this.rowHeight = 96,
  });

  final DateTime weekStart;
  final List<AttendanceWeekWorker> workers;
  final Map<String, List<AttendanceWeekEntry>> entriesByWorkerId;
  final DateTime Function(DateTime dateTime) toDisplayTimeZone;
  final ValueChanged<AttendanceWeekEntry>? onEntryTap;
  final EdgeInsets padding;
  final double workerColumnWidth;

  /// Lo que ocupa «10:05 (10:45-20:50)» sin cortarse.
  final double minDayColumnWidth;
  final double headerHeight;
  final double rowHeight;

  bool _worked(DateTime day) => entriesByWorkerId.values.any(
        (entries) => entries.any(
          (entry) => DateUtils.isSameDay(toDisplayTimeZone(entry.checkIn), day),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final days = [
      for (var index = 0; index < 7; index++)
        if (DateUtils.addDaysToDate(weekStart, index) case final day)
          if (day.weekday != DateTime.sunday || _worked(day)) day,
    ];

    if (workers.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No hay trabajadores registrados',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(builder: (context, constraints) {
      final free =
          constraints.maxWidth - padding.horizontal - workerColumnWidth;
      final dayColumnWidth = free.isFinite
          ? math.max(minDayColumnWidth, free / days.length)
          : minDayColumnWidth;
      return SingleChildScrollView(
        scrollDirection: Axis.vertical,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _HeaderRow(
                  days: days,
                  workerColumnWidth: workerColumnWidth,
                  dayColumnWidth: dayColumnWidth,
                  headerHeight: headerHeight,
                ),
                ...workers.map(
                  (worker) => _WorkerAttendanceRow(
                    worker: worker,
                    days: days,
                    entries: entriesByWorkerId[worker.id] ??
                        const <AttendanceWeekEntry>[],
                    toDisplayTimeZone: toDisplayTimeZone,
                    onEntryTap: onEntryTap,
                    workerColumnWidth: workerColumnWidth,
                    dayColumnWidth: dayColumnWidth,
                    rowHeight: rowHeight,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.days,
    required this.workerColumnWidth,
    required this.dayColumnWidth,
    required this.headerHeight,
  });

  final List<DateTime> days;
  final double workerColumnWidth;
  final double dayColumnWidth;
  final double headerHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        _GridCell(
          width: workerColumnWidth,
          height: headerHeight,
          backgroundColor: scheme.surface,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Días',
              style: TextStyle(
                color: scheme.onSurface,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
        ...days.map(
          (day) => _DayHeaderCell(
            day: day,
            width: dayColumnWidth,
            height: headerHeight,
          ),
        ),
      ],
    );
  }
}

class _DayHeaderCell extends StatelessWidget {
  const _DayHeaderCell({
    required this.day,
    required this.width,
    required this.height,
  });

  final DateTime day;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final isToday = today.year == day.year &&
        today.month == day.month &&
        today.day == day.day;
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);

    return _GridCell(
      width: width,
      height: height,
      backgroundColor: isToday ? roles.selectionContainer : scheme.surface,
      borderColor: isToday ? scheme.primary : scheme.outlineVariant,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isToday ? scheme.primary : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              day.day.toString().padLeft(2, '0'),
              style: TextStyle(
                color: isToday ? scheme.onPrimary : scheme.onSurface,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _weekdayLabel(day),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        isToday ? roles.onSelectionContainer : scheme.onSurface,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
                Text(
                  DateFormat('dd/MM').format(day),
                  style: TextStyle(
                    color: isToday
                        ? roles.onSelectionContainer
                        : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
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

class _WorkerAttendanceRow extends StatelessWidget {
  const _WorkerAttendanceRow({
    required this.worker,
    required this.days,
    required this.entries,
    required this.toDisplayTimeZone,
    required this.workerColumnWidth,
    required this.dayColumnWidth,
    required this.rowHeight,
    this.onEntryTap,
  });

  final AttendanceWeekWorker worker;
  final List<DateTime> days;
  final List<AttendanceWeekEntry> entries;
  final DateTime Function(DateTime dateTime) toDisplayTimeZone;
  final ValueChanged<AttendanceWeekEntry>? onEntryTap;
  final double workerColumnWidth;
  final double dayColumnWidth;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final sortedEntries = [...entries]..sort(
        (a, b) => a.checkIn.compareTo(b.checkIn),
      );
    final total = sortedEntries.fold<Duration>(
      Duration.zero,
      (sum, entry) => sum + entry.duration,
    );
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Tooltip(
          message: 'Semana: ${_durationLabel(total)}',
          waitDuration: const Duration(milliseconds: 450),
          child: _GridCell(
            width: workerColumnWidth,
            height: rowHeight,
            backgroundColor: scheme.surfaceContainerLow,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: worker.color,
                  foregroundColor: Colors.white,
                  backgroundImage: worker.photoUrl == null
                      ? null
                      : NetworkImage(worker.photoUrl!),
                  child: worker.photoUrl == null
                      ? Text(
                          worker.initials,
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        worker.fullName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        worker.jobTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ...days.map(
          (day) => _AttendanceDayCell(
            day: day,
            entries: sortedEntries.where((entry) {
              final displayCheckIn = toDisplayTimeZone(entry.checkIn);
              return displayCheckIn.year == day.year &&
                  displayCheckIn.month == day.month &&
                  displayCheckIn.day == day.day;
            }).toList(),
            toDisplayTimeZone: toDisplayTimeZone,
            onEntryTap: onEntryTap,
            width: dayColumnWidth,
            height: rowHeight,
          ),
        ),
      ],
    );
  }
}

class _AttendanceDayCell extends StatelessWidget {
  const _AttendanceDayCell({
    required this.day,
    required this.entries,
    required this.toDisplayTimeZone,
    required this.width,
    required this.height,
    this.onEntryTap,
  });

  final DateTime day;
  final List<AttendanceWeekEntry> entries;
  final DateTime Function(DateTime dateTime) toDisplayTimeZone;
  final ValueChanged<AttendanceWeekEntry>? onEntryTap;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return _GridCell(
      width: width,
      height: height,
      backgroundColor: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.all(7),
      child: entries.isEmpty
          ? const SizedBox.shrink()
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: entries
                    .map(
                      (entry) => _AttendanceBlock(
                        entry: entry,
                        toDisplayTimeZone: toDisplayTimeZone,
                        onTap: onEntryTap == null
                            ? null
                            : () => onEntryTap?.call(entry),
                      ),
                    )
                    .toList(),
              ),
            ),
    );
  }
}

class _AttendanceBlock extends StatelessWidget {
  const _AttendanceBlock({
    required this.entry,
    required this.toDisplayTimeZone,
    this.onTap,
  });

  final AttendanceWeekEntry entry;
  final DateTime Function(DateTime dateTime) toDisplayTimeZone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final checkIn = _timeLabel(toDisplayTimeZone(entry.checkIn));
    final checkOut = entry.checkOut == null
        ? '...'
        : _timeLabel(toDisplayTimeZone(entry.checkOut!));
    final duration = _durationLabel(entry.duration);
    final tone = _toneOf(context, entry);
    final text = entry.lacksExit
        ? 'Sin salida ($checkIn)'
        : '$duration ($checkIn-$checkOut)';

    final block = Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: tone.border),
      ),
      child: Row(
        children: [
          Expanded(
            // Con la marca al lado, la hora se achica antes que cortarse.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                text,
                maxLines: 1,
                style: TextStyle(
                  color: tone.onContainer,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          // Quién puso la salida, si no se marcó en el momento.
          ChangeMark(
            recordId: entry.id,
            slot: 'check_out',
            showTime: false,
            color: tone.onContainer,
          ),
        ],
      ),
    );

    return Tooltip(
      waitDuration: const Duration(milliseconds: 450),
      message: entry.lacksExit
          ? 'Entrada: $checkIn\nSalida: sin marcar'
          : 'Duración: $duration\nEntrada: $checkIn\nSalida: $checkOut',
      child: onTap == null
          ? block
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(4),
              child: block,
            ),
    );
  }
}

class _GridCell extends StatelessWidget {
  const _GridCell({
    required this.width,
    required this.height,
    required this.child,
    required this.backgroundColor,
    this.borderColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  final double width;
  final double height;
  final Widget child;
  final Color backgroundColor;
  final Color? borderColor;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border.all(
          color: borderColor ?? Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: child,
    );
  }
}

VinabikeSemanticTone _toneOf(BuildContext context, AttendanceWeekEntry entry) {
  final roles = VinabikeThemeRoles.of(context);
  if (entry.isOngoing) return roles.success;
  return switch (entry.status) {
    'approved' => roles.success,
    'rejected' => roles.danger,
    'review' => roles.warning,
    _ => roles.neutral,
  };
}

String _durationLabel(Duration duration) {
  if (duration.inMinutes <= 0) return '--:--';
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  return '$hours:${minutes.toString().padLeft(2, '0')}';
}

String _timeLabel(DateTime value) => DateFormat('HH:mm').format(value);

String _weekdayLabel(DateTime day) {
  const labels = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
  return labels[day.weekday - 1];
}
