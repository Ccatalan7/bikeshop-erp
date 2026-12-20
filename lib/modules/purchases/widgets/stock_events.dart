import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_overlay_surfaces.dart';
import '../models/stock_forecast.dart';
import '../models/stock_need_copy.dart';
import '../services/stock_needs_controller.dart';

class StockEventsButton extends StatelessWidget {
  const StockEventsButton(
      {super.key, required this.controller, required this.now});
  final StockNeedsController controller;
  final DateTime now;

  @override
  Widget build(BuildContext context) => VbButton(
        icon: Icons.event_outlined,
        label: 'Eventos',
        variant: VbButtonVariant.text,
        onPressed: () => showVbSurface<void>(
          anchorContext: context,
          title: 'Eventos',
          builder: (_) => _Calendar(controller: controller, now: now),
        ),
      );
}

class _Calendar extends StatefulWidget {
  const _Calendar({required this.controller, required this.now});
  final StockNeedsController controller;
  final DateTime now;
  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  late Future<StockEvents> _read = widget.controller.events();
  StockEvent? _editing;
  DateTime get _today => DateUtils.dateOnly(shopTime(widget.now));

  void _add([StockCandidate? candidate]) {
    final from = candidate?.from ?? _today;
    final day = candidate == null ? from : DateUtils.addDaysToDate(from, 6);
    setState(() => _editing = StockEvent(
          name: '',
          day: day,
          startsOn: from,
          endsOn: day,
          annual: false,
          source: '',
        ));
  }

  Widget _entry(String title, String subtitle, VoidCallback open) => ListTile(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: 8,
        minTileHeight: 48,
        title: Text(title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle,
            style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: open,
      );

  Widget _list(StockEvents calendar) {
    final upcoming = calendar.events.where((e) => !e.endsOn.isBefore(_today));
    final past = calendar.events.where((e) => e.endsOn.isBefore(_today));
    Widget heading(String title) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Semantics(
            header: true,
            child: Text(title,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5))));
    String date(DateTime day) => stockDay(day, now: widget.now);
    Widget event(StockEvent e) => _entry(
        e.name,
        [
          date(e.day),
          if (e.annual) 'Anual',
          if (e.startsOn != e.endsOn)
            'Ventas ${date(e.startsOn)} – ${date(e.endsOn)}',
        ].join(' · '),
        () => setState(() => _editing = e));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
          alignment: Alignment.centerLeft,
          child: VbButton(
              label: 'Anotar evento', icon: Icons.add, onPressed: _add)),
      heading(upcoming.isEmpty ? 'Sin próximos eventos' : 'Próximos'),
      for (final e in upcoming) event(e),
      if (calendar.candidates.isNotEmpty) heading('Semanas sin explicar'),
      for (final c in calendar.candidates)
        _entry(
            c.label,
            '${date(c.from)} · ${stockNumber(c.units)} unidades · ${c.receipts} boletas',
            () => _add(c)),
      if (past.isNotEmpty) heading('Recientes'),
      for (final e in past) event(e),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final event = _editing;
    return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: event != null
            ? _EventForm(
                event: event,
                controller: widget.controller,
                now: widget.now,
                onCancel: () => setState(() => _editing = null),
              )
            : FutureBuilder<StockEvents>(
                future: _read,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return VbButton(
                        label: 'Reintentar',
                        onPressed: () =>
                            setState(() => _read = widget.controller.events()));
                  }
                  final data = snapshot.data;
                  return data == null
                      ? const LinearProgressIndicator(minHeight: 2)
                      : _list(data);
                },
              ));
  }
}

class _EventForm extends StatefulWidget {
  const _EventForm(
      {required this.event,
      required this.controller,
      required this.now,
      required this.onCancel});
  final StockEvent event;
  final StockNeedsController controller;
  final DateTime now;
  final VoidCallback onCancel;
  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  late String _name = widget.event.name;
  late String _source = widget.event.source;
  late DateTime _day = widget.event.original?.day ?? widget.event.day;
  late DateTime _start =
      widget.event.original?.startsOn ?? widget.event.startsOn;
  late DateTime _end = widget.event.original?.endsOn ?? widget.event.endsOn;
  late bool _annual = widget.event.annual;
  bool _confirm = false;
  bool _busy = false;
  bool _failed = false;

  // Días civiles, incluso si cambia la hora en Chile.
  int _days(DateTime start, DateTime end) =>
      DateTime.utc(end.year, end.month, end.day)
          .difference(DateTime.utc(start.year, start.month, start.day))
          .inDays;

  String? get _error {
    if (_start.year < 2000 || _end.year > 2100) return 'Años 2000 a 2100';
    if (_start.isAfter(_end)) return 'Fechas de venta invertidas';
    final first = _start.isBefore(_day) ? _start : _day;
    final last = _end.isAfter(_day) ? _end : _day;
    if (_days(first, last) >= 90) return 'Máximo 90 días';
    return null;
  }

  Future<void> _save({bool dismiss = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (dismiss) {
        await widget.controller.dismissEvent(widget.event.id!);
      } else {
        await widget.controller.saveEvent(StockEvent(
          id: widget.event.id,
          name: _name,
          source: _source,
          annual: _annual,
          day: _day,
          startsOn: _start,
          endsOn: _end,
        ));
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  Widget _picker(String label, DateTime date, ValueChanged<DateTime> update) {
    final first = DateTime(2000);
    final last = DateTime(2100, 12, 31);
    return InkWell(
      onTap: _busy
          ? null
          : () async {
              final picked = await showDatePicker(
                context: context,
                helpText: label,
                initialDate: date.isBefore(first)
                    ? first
                    : date.isAfter(last)
                        ? last
                        : date,
                firstDate: first,
                lastDate: last,
                currentDate: shopTime(widget.now),
              );
              if (mounted && picked != null) setState(() => update(picked));
            },
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            Text(stockDay(date, now: widget.now),
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            const Icon(Icons.calendar_today_outlined, size: 16),
          ])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_confirm)
        Text(
            '¿Descartar ${widget.event.name}${widget.event.annual ? " de todos los años" : ""}?')
      else ...[
        TextFormField(
            initialValue: _name,
            enabled: !_busy,
            inputFormatters: [LengthLimitingTextInputFormatter(80)],
            onChanged: (value) => setState(() => _name = value),
            decoration: const InputDecoration(labelText: 'Nombre')),
        _picker('Día del evento', _day, (picked) {
          final delta = _days(_day, picked);
          _day = picked;
          _start = DateUtils.addDaysToDate(_start, delta);
          _end = DateUtils.addDaysToDate(_end, delta);
        }),
        _picker('Ventas desde', _start, (picked) => _start = picked),
        _picker('Ventas hasta', _end, (picked) => _end = picked),
        CheckboxListTile(
            value: _annual,
            enabled: !_busy,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Cada año', style: TextStyle(fontSize: 14)),
            onChanged: (v) => setState(() => _annual = v == true)),
        TextFormField(
            initialValue: _source,
            enabled: !_busy,
            inputFormatters: [LengthLimitingTextInputFormatter(200)],
            onChanged: (value) => _source = value,
            decoration:
                const InputDecoration(labelText: 'Fuente', hintText: 'Equipo')),
      ],
      if (_failed || (error != null && !_confirm))
        Text(_failed ? 'No se guardó' : error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      const SizedBox(height: 12),
      Wrap(spacing: 6, runSpacing: 4, children: [
        if (_confirm)
          VbButton(
              label: 'Sí, descartar',
              variant: VbButtonVariant.destructive,
              busy: _busy,
              onPressed: () => _save(dismiss: true))
        else
          VbButton(
              label: 'Guardar',
              busy: _busy,
              onPressed: error != null || _name.trim().isEmpty ? null : _save),
        VbButton(
            label: 'Volver',
            variant: VbButtonVariant.text,
            onPressed: _busy
                ? null
                : _confirm
                    ? () => setState(() => _confirm = false)
                    : widget.onCancel),
        if (widget.event.id != null && !_confirm)
          VbButton(
              label: 'Descartar',
              variant: VbButtonVariant.text,
              onPressed: _busy ? null : () => setState(() => _confirm = true)),
      ]),
    ]);
  }
}

/// Plazos de la ficha que usa el cálculo, aunque en el pedido se marque otra.
class StockCycleForm extends StatefulWidget {
  const StockCycleForm(
      {super.key,
      required this.supplier,
      required this.every,
      required this.lead,
      required this.onSave});
  final String? supplier;
  final int every;
  final int lead;
  final Future<void> Function(int every, int lead) onSave;
  @override
  State<StockCycleForm> createState() => _StockCycleFormState();
}

class _StockCycleFormState extends State<StockCycleForm> {
  late int? _every = widget.every;
  late int? _lead = widget.lead;
  bool _failed = false;
  bool _busy = false;
  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.onSave(_every!, _lead!);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget days(String label, int value, ValueChanged<int?> update) =>
        TextFormField(
          enabled: !_busy,
          keyboardType: TextInputType.number,
          initialValue: value.toString(),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3)
          ],
          onChanged: (text) => setState(() => update(int.tryParse(text))),
          decoration: InputDecoration(labelText: label, suffixText: 'días'),
        );
    final valid = (_every ?? 0) > 0 &&
        _every! <= 365 &&
        (_lead ?? -1) >= 0 &&
        _lead! <= 365;
    return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.supplier != null) Text(widget.supplier!),
          const SizedBox(height: 12),
          days('Pedido cada', widget.every, (v) => _every = v),
          const SizedBox(height: 12),
          days('Demora', widget.lead, (v) => _lead = v),
          if (_failed || !valid)
            Text(_failed ? 'No se guardó' : 'Cada 1–365 · demora 0–365',
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 14),
          VbButton(
              label: 'Guardar', onPressed: valid ? _save : null, busy: _busy),
        ]));
  }
}
