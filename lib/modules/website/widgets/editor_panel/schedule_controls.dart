part of '../website_editor_panel.dart';

/// «Cuándo se muestra» (R-42, 2026-12-09): the dates a block or a slide is
/// on the site.
///
/// «En bici a Lo Vásquez» opened the home until the morning after the ride:
/// nothing in the editor said until when, so it stayed until a person
/// remembered. With «Hasta» it leaves on its own at that time of Chile, and
/// the editor keeps it, marked, to be used again by changing its dates.
///
/// Either date may stay empty: without «Desde» it shows from now, without
/// «Hasta» it never ends. A day picked before touching the time starts at
/// 00:00 or ends at 23:59. The times are the shop's clock whatever zone the
/// device is set to. The calendar opens in place, under its field.
class _ScheduleControl extends StatefulWidget {
  const _ScheduleControl({
    super.key,
    required this.schedule,
    required this.onChanged,
    required this.keyPrefix,
  });

  final WebsiteSchedule schedule;
  final ValueChanged<WebsiteSchedule> onChanged;

  /// Names this control's parts for tests and for the app's own tools
  /// (`<prefix>-from`, `<prefix>-until`, `<prefix>-day-2026-12-08`…).
  final String keyPrefix;

  @override
  State<_ScheduleControl> createState() => _ScheduleControlState();
}

enum _ScheduleEnd { from, until }

class _ScheduleControlState extends State<_ScheduleControl> {
  late bool _withDates = !widget.schedule.isEmpty;
  _ScheduleEnd? _picking;

  /// The month the calendar shows: its year and month on the shop's clock.
  ({int year, int month})? _month;

  @override
  void didUpdateWidget(covariant _ScheduleControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.schedule.isEmpty) {
      _withDates = true;
    } else if (!oldWidget.schedule.isEmpty) {
      // The dates went away (undo, the last one cleared): «Siempre» is
      // what the block or slide does now.
      _withDates = false;
      _picking = null;
    }
  }

  DateTime? _valueOf(_ScheduleEnd end) => end == _ScheduleEnd.from
      ? widget.schedule.from
      : widget.schedule.until;

  WebsiteSchedule _with(_ScheduleEnd end, DateTime? instant) =>
      end == _ScheduleEnd.from
          ? WebsiteSchedule(from: instant, until: widget.schedule.until)
          : WebsiteSchedule(from: widget.schedule.from, until: instant);

  void _setMode(bool withDates) {
    setState(() {
      _withDates = withDates;
      _picking = null;
    });
    if (!withDates && !widget.schedule.isEmpty) {
      widget.onChanged(WebsiteSchedule.none);
    }
  }

  void _togglePicker(_ScheduleEnd end) {
    final shown = websiteScheduleShopTime(_valueOf(end) ?? DateTime.now());
    setState(() {
      _picking = _picking == end ? null : end;
      _month = (year: shown.year, month: shown.month);
    });
  }

  void _pickDay(int year, int month, int day) {
    final end = _picking;
    if (end == null) return;
    final current = _valueOf(end);
    final clock = current == null ? null : websiteScheduleShopTime(current);
    final from = end == _ScheduleEnd.from;
    final instant = websiteScheduleShopInstant(
      year,
      month,
      day,
      clock?.hour ?? (from ? 0 : 23),
      clock?.minute ?? (from ? 0 : 59),
    );
    setState(() => _picking = null);
    widget.onChanged(_with(end, instant));
  }

  void _clear(_ScheduleEnd end) {
    setState(() {
      if (_picking == end) _picking = null;
    });
    widget.onChanged(_with(end, null));
  }

  /// [text] as «hh:mm» on the day already chosen; `false` when it is not a
  /// time, so the field keeps what was written and says so.
  bool _setTime(_ScheduleEnd end, String text) {
    final match = RegExp(r'^(\d{1,2})\s*[:.h]?\s*(\d{2})$').firstMatch(
      text.trim(),
    );
    final current = _valueOf(end);
    if (match == null || current == null) return false;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return false;
    final day = websiteScheduleShopTime(current);
    widget.onChanged(
      _with(
        end,
        websiteScheduleShopInstant(day.year, day.month, day.day, hour, minute),
      ),
    );
    return true;
  }

  void _moveMonth(int by) {
    final shown = _month;
    if (shown == null) return;
    final next = DateTime(shown.year, shown.month + by);
    setState(() => _month = (year: next.year, month: next.month));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    final attention = roles?.warning.accent ?? scheme.tertiary;
    // `F-06`: a touch host gets 48 px targets, as the rest of the panel.
    final touch =
        WebsiteEditorControlDensityScope.maybeOf(context)?.isTouch ?? false;
    final schedule = widget.schedule;

    Widget row(_ScheduleEnd end) {
      final from = end == _ScheduleEnd.from;
      final value = _valueOf(end);
      final name = from ? 'Desde' : 'Hasta';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _ScheduleDayField(
                  key: ValueKey('${widget.keyPrefix}-${end.name}'),
                  label: name,
                  value: value == null
                      ? null
                      : websiteScheduleDay(value, now: DateTime.now()),
                  placeholder: from ? 'Sin inicio' : 'Sin término',
                  open: _picking == end,
                  touch: touch,
                  onTap: () => _togglePicker(end),
                  onClear: value == null ? null : () => _clear(end),
                  clearKey: ValueKey('${widget.keyPrefix}-clear-${end.name}'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 78,
                child: _ScheduleTimeField(
                  key: ValueKey('${widget.keyPrefix}-${end.name}-time'),
                  label: 'Hora de «$name»',
                  value: value == null ? null : websiteScheduleClock(value),
                  touch: touch,
                  onSubmitted: (text) => _setTime(end, text),
                ),
              ),
            ],
          ),
          if (_picking == end && _month != null) ...[
            const SizedBox(height: 8),
            _ScheduleCalendar(
              keyPrefix: widget.keyPrefix,
              year: _month!.year,
              month: _month!.month,
              selected: value == null ? null : websiteScheduleShopTime(value),
              today: websiteScheduleShopTime(DateTime.now()),
              touch: touch,
              onPick: _pickDay,
              onMonth: _moveMonth,
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VbSegmented<bool>(
          key: ValueKey('${widget.keyPrefix}-mode'),
          groupLabel: 'Cuándo se muestra',
          options: const [
            VbSegmentedOption(value: false, label: 'Siempre'),
            VbSegmentedOption(value: true, label: 'Con fechas'),
          ],
          value: _withDates,
          onChanged: _setMode,
        ),
        if (_withDates) ...[
          const SizedBox(height: 12),
          row(_ScheduleEnd.from),
          const SizedBox(height: 12),
          row(_ScheduleEnd.until),
          const SizedBox(height: 10),
          if (schedule.neverShows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, size: 15, color: attention),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '«Hasta» va antes de «Desde»: no se muestra',
                      style: TextStyle(
                        color: attention,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            'Hora de Chile',
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

/// The day of one end: «mar 8 dic» or its placeholder, with the control that
/// takes the date away.
class _ScheduleDayField extends StatelessWidget {
  const _ScheduleDayField({
    super.key,
    required this.label,
    required this.value,
    required this.placeholder,
    required this.open,
    required this.touch,
    required this.onTap,
    required this.onClear,
    required this.clearKey,
  });

  final String label;
  final String? value;
  final String placeholder;
  final bool open;
  final bool touch;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final Key clearKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = websiteEditorAccent(context);
    // On touch the field is 52 so the target inside its 2 px border is 48.
    final height = touch ? 52.0 : 40.0;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: open ? accent : scheme.outlineVariant,
          width: 2,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              expanded: open,
              label: '$label: ${value ?? placeholder}',
              excludeSemantics: true,
              onTap: onTap,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_today_rounded,
                        size: 15,
                        color: value == null ? scheme.onSurfaceVariant : accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          value ?? placeholder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: value == null
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                            fontSize: 13,
                            fontWeight: value == null
                                ? FontWeight.w400
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onClear != null)
            IconButton(
              key: clearKey,
              tooltip: 'Quitar fecha',
              iconSize: 16,
              constraints: BoxConstraints.tightFor(
                width: touch ? 48 : 34,
                height: height - 4,
              ),
              style: ButtonStyle(
                tapTargetSize: touch
                    ? MaterialTapTargetSize.padded
                    : MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onClear,
              icon: Icon(Icons.close_rounded, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// «23:59». What is written stays when it is not a time: the field says so
/// instead of erasing it.
class _ScheduleTimeField extends StatefulWidget {
  const _ScheduleTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.touch,
    required this.onSubmitted,
  });

  final String label;
  final String? value;
  final bool touch;

  /// `false` when [String] is not a time on the chosen day.
  final bool Function(String) onSubmitted;

  @override
  State<_ScheduleTimeField> createState() => _ScheduleTimeFieldState();
}

class _ScheduleTimeFieldState extends State<_ScheduleTimeField> {
  late final _controller = TextEditingController(text: widget.value ?? '');
  final _focus = FocusNode();
  var _invalid = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _submit();
    });
  }

  @override
  void didUpdateWidget(covariant _ScheduleTimeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && !_invalid && widget.value != oldWidget.value) {
      _controller.text = widget.value ?? '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (widget.value == null) {
      setState(() => _invalid = false);
      return;
    }
    if (text == widget.value) {
      if (_invalid) setState(() => _invalid = false);
      return;
    }
    final ok = widget.onSubmitted(text);
    setState(() => _invalid = !ok);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.value != null;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    final wrong = border.copyWith(
      borderSide: BorderSide(color: scheme.error, width: 2),
    );
    return Semantics(
      label: _invalid ? '${widget.label}, no es una hora (hh:mm)' : widget.label,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        enabled: enabled,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.datetime,
        textInputAction: TextInputAction.done,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9:.h ]')),
          LengthLimitingTextInputFormatter(5),
        ],
        onSubmitted: (_) => _submit(),
        autocorrect: false,
        enableSuggestions: false,
        style: TextStyle(
          color: scheme.onSurface,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        decoration: InputDecoration(
          isDense: true,
          hintText: '--:--',
          hintStyle: TextStyle(color: scheme.onSurfaceVariant),
          filled: true,
          fillColor: scheme.surfaceContainerHighest,
          // The day's field is 40 (52 on touch): the same box, from its
          // padding, so the two read as one row.
          contentPadding: EdgeInsets.symmetric(
            horizontal: 6,
            vertical: widget.touch ? 17 : 11,
          ),
          border: border,
          enabledBorder: _invalid ? wrong : border,
          disabledBorder: border,
          focusedBorder: _invalid
              ? wrong
              : border.copyWith(
                  borderSide: BorderSide(
                    color: websiteEditorAccent(context),
                    width: 2,
                  ),
                ),
        ),
      ),
    );
  }
}

/// A month on the shop's clock, Monday first, opened in place under the
/// field it fills.
class _ScheduleCalendar extends StatelessWidget {
  const _ScheduleCalendar({
    required this.keyPrefix,
    required this.year,
    required this.month,
    required this.selected,
    required this.today,
    required this.touch,
    required this.onPick,
    required this.onMonth,
  });

  final String keyPrefix;
  final int year;
  final int month;
  final DateTime? selected;
  final DateTime today;
  final bool touch;
  final void Function(int year, int month, int day) onPick;
  final ValueChanged<int> onMonth;

  static const _monthNames = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = websiteEditorAccent(context);
    final first = DateTime(year, month);
    final days = DateUtils.getDaysInMonth(year, month);
    final lead = first.weekday - 1;
    final cell = touch ? 48.0 : 34.0;
    bool same(DateTime? a, int day) =>
        a != null && a.year == year && a.month == month && a.day == day;

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                key: ValueKey('$keyPrefix-month-prev'),
                tooltip: 'Mes anterior',
                iconSize: 18,
                onPressed: () => onMonth(-1),
                icon: Icon(Icons.chevron_left_rounded,
                    color: scheme.onSurfaceVariant),
              ),
              Expanded(
                child: Text(
                  '${_monthNames[month - 1]} $year',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('$keyPrefix-month-next'),
                tooltip: 'Mes siguiente',
                iconSize: 18,
                onPressed: () => onMonth(1),
                icon: Icon(Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          Row(
            children: [
              for (final initial in const ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      initial,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (var week = 0; week * 7 < lead + days; week++)
            Row(
              children: [
                for (var slot = 0; slot < 7; slot++)
                  Expanded(
                    child: () {
                      final day = week * 7 + slot - lead + 1;
                      if (day < 1 || day > days) return SizedBox(height: cell);
                      final picked = same(selected, day);
                      final isToday = same(today, day);
                      final key =
                          '$keyPrefix-day-$year-${month.toString().padLeft(2, '0')}-'
                          '${day.toString().padLeft(2, '0')}';
                      return Padding(
                        padding: const EdgeInsets.all(1),
                        child: Semantics(
                          button: true,
                          selected: picked,
                          label: '$day de ${_monthNames[month - 1]} de $year'
                              '${isToday ? ', hoy' : ''}',
                          excludeSemantics: true,
                          onTap: () => onPick(year, month, day),
                          child: Material(
                            color: picked ? accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              key: ValueKey(key),
                              onTap: () => onPick(year, month, day),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                height: cell,
                                alignment: Alignment.center,
                                decoration: isToday && !picked
                                    ? BoxDecoration(
                                        borderRadius: BorderRadius.circular(8),
                                        border:
                                            Border.all(color: accent, width: 1.5),
                                      )
                                    : null,
                                child: Text(
                                  '$day',
                                  style: TextStyle(
                                    color: picked
                                        ? scheme.onPrimary
                                        : scheme.onSurface,
                                    fontSize: 12.5,
                                    fontWeight: picked || isToday
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The tone a date's state takes in the editor: what ended or cannot show
/// draws attention, what is waiting its start is the accent, a running end
/// is plain.
Color _scheduleTone(BuildContext context, WebsiteSchedule schedule) {
  final scheme = Theme.of(context).colorScheme;
  final attention =
      VinabikeThemeRoles.maybeOf(context)?.warning.accent ?? scheme.tertiary;
  if (schedule.neverShows) return attention;
  return switch (schedule.stateAt(DateTime.now())) {
    WebsiteScheduleState.ended => attention,
    WebsiteScheduleState.upcoming => websiteEditorAccent(context),
    WebsiteScheduleState.live ||
    WebsiteScheduleState.always =>
      scheme.onSurfaceVariant,
  };
}

/// «Cuándo se muestra» of a whole block, in «Diseño» next to its visibility
/// by device: the clock by the block's eye opens it.
class _BlockScheduleControl extends StatelessWidget {
  const _BlockScheduleControl({
    required this.data,
    required this.blockId,
    required this.provider,
  });

  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;

  static const Key sectionKey = Key('website-block-schedule');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final schedule = WebsiteSchedule.of(data);
    final label = websiteScheduleLabel(schedule, DateTime.now());
    return Container(
      key: sectionKey,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: .035),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.onSurface.withValues(alpha: .08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                color: websiteEditorAccent(context),
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Cuándo se muestra',
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (label != null) ...[
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: _scheduleTone(context, schedule),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 12),
          _ScheduleControl(
            key: ValueKey('website-block-schedule-$blockId'),
            keyPrefix: 'website-block-schedule',
            schedule: schedule,
            onChanged: (next) =>
                provider.updateBlockData(blockId, websiteScheduleKey, next.toJson()),
          ),
        ],
      ),
    );
  }
}
