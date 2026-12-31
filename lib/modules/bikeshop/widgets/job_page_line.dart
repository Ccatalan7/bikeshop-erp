import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/bikeshop_models.dart';
import '../models/job_glance.dart';
import '../models/job_next_step.dart' show jobStepMoney;
import '../models/job_page_reading.dart';
import '../services/job_form_lines.dart';
import '../services/job_line_edits.dart';
import '../services/job_lines_editor.dart';
import 'job_page_text.dart';

/// Una línea del trabajo. Al tocarla se abre ahí mismo ([open]), sin tapar las
/// demás. Mientras se arma el presupuesto lleva su casilla: sin marcar, espera.
class JobPageLineTile extends StatelessWidget {
  const JobPageLineTile({
    super.key,
    required this.line,
    required this.inset,
    required this.wide,
    required this.onTap,
    this.lead,
    this.open,
  });

  final JobPageLine line;
  final double inset;
  final bool wide;
  final VoidCallback? onTap;

  /// Nulo si la lista no lleva casillas.
  final JobPageLead? lead;

  /// Lo que se ve debajo de la fila mientras está abierta.
  final Widget? open;

  @override
  Widget build(BuildContext context) {
    final detail = line.detail;
    final marks = line.marks;
    final row = JobPageRow(
      inset: inset,
      wide: wide,
      name: line.line.name,
      amount: jobStepMoney(line.line.amount),
      isQuiet: line.isIn == false,
      isOpen: open != null,
      lead: lead,
      onTap: onTap,
      detail: detail == null && marks.isEmpty
          ? null
          : TextSpan(children: [
              if (detail != null) TextSpan(text: detail),
              for (final (index, mark) in marks.indexed) ...[
                if (index > 0 || detail != null) const TextSpan(text: ' · '),
                TextSpan(
                  text: mark.text,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: mark.warns
                        ? jobPageWarnInk(context)
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ]),
    );
    return JobPageOpened(
      row: row,
      child: open == null
          ? null
          : Padding(
              padding: EdgeInsets.fromLTRB(inset, 2, inset, 6), child: open),
    );
  }
}

/// Por qué no se cambia aquí, y dónde sí.
class JobPageLocked extends StatelessWidget {
  const JobPageLocked({super.key, required this.lock, this.onCorrect});

  final JobPageLock lock;
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            Text(lock.text, style: jobPageQuiet(context)),
            if (lock.byInvoice && onCorrect != null)
              VbButton(
                key: const ValueKey('job-page-correct'),
                label: 'Corregir en la factura',
                variant: VbButtonVariant.secondary,
                density: VbDensity.touch,
                onPressed: onCorrect,
              ),
          ],
        ),
      );
}

/// Lo que se cambia de una línea, donde se lee: cuántas, a cuánto, de qué lado y
/// con qué indicación.
class JobPageLineFields extends StatelessWidget {
  const JobPageLineFields({
    super.key,
    required this.lines,
    required this.lineKey,
    required this.item,
    this.startsAtPrice = false,
    this.onDecline,
    this.onConfigure,
  });

  final JobLinesEditor lines;
  final String lineKey;
  final MechanicJobItem item;

  /// Algo recién escrito a mano: lo que falta es su precio.
  final bool startsAtPrice;

  /// Nulo si no es de un presupuesto, o si ya lo aprobó.
  final VoidCallback? onDecline;

  /// Las preguntas del servicio. Nulo si no tiene.
  final VoidCallback? onConfigure;

  @override
  Widget build(BuildContext context) {
    final sides = jobLineSides(item, lines.products);
    final many = item.quantity != 1;
    // Con la letra grande la palabra le quitaba el lugar a la cifra, que ya se
    // lee como plata.
    final isLarge = MediaQuery.textScalerOf(context).scale(1) > 1.15;
    final price = _Box(
      label: switch ((many, isLarge)) {
        (false, false) => 'Precio',
        (false, true) => null,
        (true, false) => 'Precio c/u',
        (true, true) => 'c/u',
      },
      child: JobPageField(
        key: const ValueKey('job-line-price'),
        name: many ? 'Precio de cada una' : 'Precio',
        text: item.unitPrice == 0 ? '' : _pesos.format(item.unitPrice),
        hint: r'$0',
        align: TextAlign.end,
        startsHere: startsAtPrice,
        keyboard: TextInputType.number,
        formatters: const [_pesos],
        onChanged: (text) {
          final pesos = double.tryParse(text.replaceAll(RegExp('[^0-9]'), ''));
          if (pesos == null) return;
          lines.edit(lineKey, (line) => jobLineWith(line, unitPrice: pesos));
        },
        onDone: lines.commit,
      ),
    );
    final side = sides.isEmpty
        ? null
        : VbSegmented<JobLineSide?>(
            key: const ValueKey('job-line-side'),
            groupLabel: 'Lado',
            density: VbDensity.touch,
            prominent: true,
            value: jobLineSide(item),
            options: [
              for (final side in sides)
                VbSegmentedOption(value: side, label: side.label),
            ],
            onChanged: (side) => lines.change(
              lineKey,
              (line) => jobLineOnSide(line, side!, lines.products),
            ),
          );
    final note = _Box(
      child: JobPageField(
        key: const ValueKey('job-line-note'),
        name: 'Indicaciones',
        text:
            jobLineWritten(item.notes, answers: item.serviceConfigurationData),
        hint: 'Indicaciones',
        maxLines: 8,
        onChanged: (text) =>
            lines.edit(lineKey, (line) => jobLineWithNote(line, text)),
        onDone: lines.commit,
      ),
    );
    const gap = SizedBox(width: 10, height: 10);
    return LayoutBuilder(builder: (context, box) {
      // Los tres datos caben en un renglón, y en una pantalla ancha también la
      // indicación.
      final inRow = box.maxWidth >= 620;
      final all = box.maxWidth >= 900;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _count(context),
            gap,
            if (inRow) ...[
              SizedBox(width: 190, child: price),
              if (side != null) ...[gap, SizedBox(width: 260, child: side)],
              if (all) ...[gap, Expanded(child: note)],
            ] else
              Expanded(child: price),
          ]),
          if (!inRow && side != null) ...[gap, side],
          if (!all) ...[gap, note],
          _acts(context),
        ],
      );
    });
  }

  Widget _acts(BuildContext context) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        children: [
          // Con la letra muy grande, una debajo de la otra.
          Wrap(children: [
            if (onDecline != null)
              JobPageAct(
                'El cliente no quiso',
                key: const ValueKey('job-line-decline'),
                onPressed: onDecline,
              ),
            JobPageAct(
              'Quitar',
              key: const ValueKey('job-line-remove'),
              onPressed: () => lines.remove(lineKey),
              color: VinabikeThemeRoles.of(context).danger.accent,
            ),
          ]),
          if (onConfigure != null)
            JobPageAct(
              'Configurar ›',
              key: const ValueKey('job-line-configure'),
              onPressed: onConfigure,
              color: Theme.of(context).colorScheme.onSurface,
              isLast: true,
            ),
        ],
      );

  Widget _count(BuildContext context) => _Box(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _step(Icons.remove, 'Una menos', -1),
          SizedBox(
            width: 46,
            child: JobPageField(
              key: const ValueKey('job-line-quantity'),
              name: 'Cantidad',
              text: formatJobLineQuantity(item.quantity),
              align: TextAlign.center,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              formatters: [
                FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                LengthLimitingTextInputFormatter(6),
              ],
              onChanged: (text) {
                final count = parseJobLineQuantity(text);
                if (count == null || count <= 0) return;
                lines.edit(
                    lineKey, (line) => jobLineWith(line, quantity: count));
              },
              onDone: lines.commit,
            ),
          ),
          _step(Icons.add, 'Una más', 1),
        ]),
      );

  Widget _step(IconData icon, String name, int by) => IconButton(
        key: ValueKey('job-line-${by > 0 ? 'more' : 'less'}'),
        tooltip: name,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          minimumSize: const Size(46, 46),
          shape: const RoundedRectangleBorder(),
        ),
        // Para sacarla está «Quitar».
        onPressed:
            item.quantity + by < 1 ? null : () => lines.step(lineKey, by),
      );

  static const _pesos = ClpAmountInputFormatter(sign: true);
}

/// El marco de un campo: se enciende cuando se escribe en él.
class _Box extends StatefulWidget {
  const _Box({required this.child, this.label});

  final Widget child;
  final String? label;

  @override
  State<_Box> createState() => _BoxState();
}

class _BoxState extends State<_Box> {
  bool _isLit = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (lit) {
        if (mounted) setState(() => _isLit = lit);
      },
      child: Material(
        color: scheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
              color: _isLit ? scheme.primary : scheme.outlineVariant,
              width: _isLit ? 1.6 : 1),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: widget.label == null
              ? widget.child
              : Row(children: [
                  const SizedBox(width: 12),
                  Text(widget.label!, style: jobPageQuiet(context)),
                  Expanded(child: widget.child),
                ]),
        ),
      ),
    );
  }
}

/// Un campo que se guarda al salir de él.
///
/// Lo que se escribe se ve al tiro en la fila y en el total. Al salir queda lo
/// que la línea tomó: un campo vacío vuelve a lo que decía.
class JobPageField extends StatefulWidget {
  const JobPageField({
    super.key,
    required this.name,
    required this.text,
    required this.onChanged,
    required this.onDone,
    this.hint,
    this.align = TextAlign.start,
    this.keyboard,
    this.formatters = const [],
    this.maxLines = 1,
    this.startsHere = false,
  });

  /// Cómo se llama, para un lector de pantalla.
  final String name;
  final String text;
  final ValueChanged<String> onChanged;
  final VoidCallback onDone;
  final String? hint;
  final TextAlign align;
  final TextInputType? keyboard;
  final List<TextInputFormatter> formatters;

  /// Más de uno: crece mientras se escribe, y «Enter» baja de renglón.
  final int maxLines;
  final bool startsHere;

  @override
  State<JobPageField> createState() => _JobPageFieldState();
}

class _JobPageFieldState extends State<JobPageField> {
  late final _text = TextEditingController(text: widget.text);
  late final _focus = FocusNode()..addListener(_onFocus);

  @override
  void didUpdateWidget(JobPageField old) {
    super.didUpdateWidget(old);
    // Lo deshizo alguien, o lo cambió otra persona.
    if (!_focus.hasFocus && _text.text != widget.text) {
      _text.text = widget.text;
    }
  }

  @override
  void dispose() {
    // Se cerró la línea o la página a medio escribir: se guarda igual, pero no
    // mientras el árbol se desarma.
    if (_focus.hasFocus) scheduleMicrotask(widget.onDone);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focus.hasFocus) {
      // Una cifra se reemplaza; una indicación se sigue escribiendo.
      if (widget.maxLines == 1) {
        _text.selection =
            TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      }
      return;
    }
    widget.onDone();
    _text.text = widget.text;
  }

  @override
  Widget build(BuildContext context) {
    final style = jobPageStrong(context)?.copyWith(
      // Con menos, el teléfono acerca la pantalla al tocar el campo.
      fontSize: 16,
      fontWeight: widget.maxLines == 1 ? FontWeight.w600 : FontWeight.w400,
      fontFeatures: jobPageFigures,
    );
    const none = InputBorder.none;
    return Semantics(
      label: widget.name,
      child: TextField(
        controller: _text,
        focusNode: _focus,
        autofocus: widget.startsHere,
        textAlign: widget.align,
        keyboardType: widget.keyboard,
        textCapitalization: widget.maxLines == 1
            ? TextCapitalization.none
            : TextCapitalization.sentences,
        inputFormatters: widget.formatters,
        minLines: 1,
        maxLines: widget.maxLines,
        style: style,
        onChanged: widget.onChanged,
        onSubmitted: (_) => _focus.unfocus(),
        onTapOutside: (_) => _focus.unfocus(),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          hintText: widget.hint,
          hintStyle: style?.copyWith(
              fontWeight: FontWeight.w400,
              color: Theme.of(context).colorScheme.onSurfaceVariant),
          border: none,
          enabledBorder: none,
          focusedBorder: none,
          disabledBorder: none,
        ),
      ),
    );
  }
}
