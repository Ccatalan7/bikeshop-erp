import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/bike_photo_analysis.dart';

/// Un dato de la bici en su línea: qué es, qué dice, un lápiz si se corrige aquí
/// y, a la derecha, sólo «Confirmar» cuando nadie lo ha mirado.
class BikeFactRow extends StatelessWidget {
  const BikeFactRow({
    super.key,
    required this.label,
    required this.value,
    this.onEdit,
    this.onConfirm,
    this.trailing,
    this.last = false,
  });

  final String label;
  final Widget value;
  final VoidCallback? onEdit;
  final VoidCallback? onConfirm;

  /// En vez de «Confirmar», donde no se puede.
  final Widget? trailing;
  final bool last;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) => _row(context, narrow: box.maxWidth < 420));

  /// Angosto, la etiqueta va arriba: al lado, el dato se partía en cuatro líneas.
  Widget _row(BuildContext context, {required bool narrow}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = Text(label,
        style: (narrow ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)
            ?.copyWith(color: scheme.onSurfaceVariant));
    final said = Row(children: [
      Flexible(child: value),
      if (onEdit != null)
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Icon(Icons.edit_outlined,
              size: 16, color: scheme.onSurfaceVariant),
        ),
    ]);
    Widget text = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [name, const SizedBox(height: 1), said])
          : Row(children: [
              SizedBox(width: 104, child: name),
              Expanded(child: said),
            ]),
    );
    if (onEdit != null) {
      text = Semantics(
        button: true,
        hint: 'Cambiar',
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48), child: text),
        ),
      );
    }
    return Container(
      constraints: BoxConstraints(minHeight: narrow ? 56 : 48),
      decoration: last
          ? null
          : BoxDecoration(
              border: Border(
                  bottom: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: .7)))),
      child: Row(children: [
        Expanded(child: text),
        if (onConfirm case final confirm?)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: ConfirmFact(label: label, onPressed: confirm),
          )
        else if (trailing case final trailing?)
          Padding(padding: const EdgeInsets.only(left: 8), child: trailing),
      ]),
    );
  }
}

/// «Está bien así»: el dato deja de estar por confirmar.
class ConfirmFact extends StatelessWidget {
  const ConfirmFact({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Confirmar $label',
        button: true,
        excludeSemantics: true,
        onTap: onPressed,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(118, 36),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.padded,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Confirmar'),
        ),
      );
}

/// Lo que se escribió de unas piezas, por campo; nulo si se cerró sin guardar.
/// Vacío es que la bici no la tiene o no se sabe.
Future<Map<PhotoField, String>?> editBikeParts(
    BuildContext context, List<PhotoField> fields, Map<String, String> now) {
  final phone = MediaQuery.sizeOf(context).width < 600;
  final editor = _PartEditor(fields: fields, now: now);
  if (phone) {
    return showModalBottomSheet<Map<PhotoField, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
            left: 20,
            right: 20,
            bottom: 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: editor,
      ),
    );
  }
  return showDialog<Map<PhotoField, String>>(
    context: context,
    builder: (context) => Dialog(
      child: SizedBox(
          width: 440,
          child: Padding(padding: const EdgeInsets.all(24), child: editor)),
    ),
  );
}

class _PartEditor extends StatefulWidget {
  const _PartEditor({required this.fields, required this.now});
  final List<PhotoField> fields;
  final Map<String, String> now;

  @override
  State<_PartEditor> createState() => _PartEditorState();
}

class _PartEditorState extends State<_PartEditor> {
  late final _texts = {
    for (final field in widget.fields)
      field: TextEditingController(
          text: field.inMillimeters
              ? widget.now[field.code]?.replaceAll('.', ',')
              : widget.now[field.code]),
  };

  @override
  void initState() {
    super.initState();
    final first = _texts.values.first;
    first.selection =
        TextSelection(baseOffset: 0, extentOffset: first.text.length);
  }

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  void _save() => Navigator.of(context).pop({
        for (final MapEntry(key: field, value: text) in _texts.entries)
          field: field.inMillimeters
              ? text.text.trim().replaceAll(',', '.')
              : text.text.trim(),
      });

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, MapEntry(key: field, value: text))
              in _texts.entries.indexed) ...[
            if (index > 0) const SizedBox(height: 14),
            TextField(
              key: ValueKey('bike-part-${field.code}'),
              controller: text,
              autofocus: index == 0,
              textInputAction: index == _texts.length - 1
                  ? TextInputAction.done
                  : TextInputAction.next,
              onSubmitted: index == _texts.length - 1 ? (_) => _save() : null,
              keyboardType: field.inMillimeters
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              textCapitalization: TextCapitalization.words,
              inputFormatters: [
                if (field.inMillimeters)
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                LengthLimitingTextInputFormatter(field.inMillimeters ? 6 : 100),
              ],
              decoration: InputDecoration(
                labelText: field.label,
                suffixText: field.inMillimeters ? 'mm' : null,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                key: const ValueKey('bike-part-save'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: _save,
                child: const Text('Guardar'),
              ),
            ),
          ]),
        ],
      );
}
