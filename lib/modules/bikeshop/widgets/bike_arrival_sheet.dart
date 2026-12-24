import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/job_reception_service.dart';

/// Lo que más se anota al recibir; lo demás se escribe.
const kArrivalMarks = [
  'Rayones',
  'Golpes',
  'Óxido',
  'Pintura saltada',
  'Asiento roto',
  'Falta una pieza',
];
const kArrivalStays = [
  'Luces',
  'Caramayola',
  'Candado',
  'Bombín',
  'Velocímetro',
  'Canasto',
  'Bolso',
  'Casco',
];

/// Cómo llegó la bici y qué queda con ella: lo dice su documento de recepción.
/// Nulo si se cerró sin guardar. En el teléfono sube desde abajo.
Future<BikeArrival?> showBikeArrivalSheet(
    BuildContext context, BikeArrival arrival) {
  final surface = Theme.of(context).colorScheme.surface;
  if (MediaQuery.sizeOf(context).width >= 700) {
    return showDialog<BikeArrival>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: SizedBox(width: 520, child: _ArrivalForm(arrival)),
      ),
    );
  }
  return showModalBottomSheet<BikeArrival>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: surface,
    builder: (context) => _ArrivalForm(arrival),
  );
}

class _ArrivalForm extends StatefulWidget {
  const _ArrivalForm(this.arrival);

  final BikeArrival arrival;

  @override
  State<_ArrivalForm> createState() => _ArrivalFormState();
}

class _ArrivalFormState extends State<_ArrivalForm> {
  late final _marks = _Said(kArrivalMarks, widget.arrival.marks);
  late final _stays = _Said(kArrivalStays, widget.arrival.stays);

  @override
  void dispose() {
    _marks.other.dispose();
    _stays.other.dispose();
    super.dispose();
  }

  void _save() {
    _marks.take();
    _stays.take();
    Navigator.of(context).pop(
        widget.arrival.copyWith(marks: _marks.chosen, stays: _stays.chosen));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = widget.arrival.name?.trim() ?? '';
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 8, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (name.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 14),
              child: Text(name,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
            ),
          _group('Estado al ingresar', _marks, 'arrival-mark'),
          const SizedBox(height: 20),
          _group('Accesorios que quedan', _stays, 'arrival-stay'),
          const SizedBox(height: 22),
          FilledButton(
            key: const ValueKey('arrival-save'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 54),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700, fontSize: 17),
            ),
            onPressed: _save,
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  Widget _group(String title, _Said said, String key) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    void add() => setState(said.take);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title,
          style: theme.textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (index, option) in said.options.indexed)
          if (said.chosen.contains(option) case final chosen)
            FilterChip(
              key: ValueKey('$key-$index'),
              label: Text(option),
              labelStyle: theme.textTheme.bodyLarge?.copyWith(
                color: chosen ? scheme.onPrimary : scheme.onSurface,
                fontWeight: chosen ? FontWeight.w600 : FontWeight.w400,
              ),
              selected: chosen,
              showCheckmark: true,
              selectedColor: scheme.primary,
              checkmarkColor: scheme.onPrimary,
              onSelected: (on) => setState(() => said.set(option, on)),
              materialTapTargetSize: MaterialTapTargetSize.padded,
            ),
      ]),
      const SizedBox(height: 10),
      TextField(
        key: ValueKey('$key-other'),
        controller: said.other,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        inputFormatters: [LengthLimitingTextInputFormatter(60)],
        onSubmitted: (_) => add(),
        decoration: InputDecoration(
          labelText: 'Otro',
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            onPressed: add,
            tooltip: 'Agregar',
            icon: const Icon(Icons.add),
          ),
        ),
      ),
    ]);
  }
}

/// Lo elegido de una lista más lo que se escribió.
class _Said {
  _Said(List<String> offered, List<String> before)
      : options = [
          ...offered,
          for (final one in before)
            if (!offered.contains(one)) one,
        ],
        chosen = [...before];

  final List<String> options;
  final List<String> chosen;
  final other = TextEditingController();

  void set(String option, bool on) {
    chosen.remove(option);
    if (on) chosen.add(option);
  }

  void take() {
    final text = other.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    other.clear();
    if (text.isEmpty) return;
    final said = text[0].toUpperCase() + text.substring(1);
    final known = options.firstWhere(
        (option) => option.toLowerCase() == said.toLowerCase(),
        orElse: () => said);
    if (!options.contains(known)) options.add(known);
    if (!chosen.contains(known)) chosen.add(known);
  }
}
