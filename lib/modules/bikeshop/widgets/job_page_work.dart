import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../models/job_glance.dart';
import '../models/job_next_step.dart' show jobStepMoney;
import '../models/job_page_reading.dart';
import '../models/job_quote_works.dart';
import '../services/bike_pending_work.dart';
import '../services/job_lines_editor.dart';
import 'job_page_add.dart';
import 'job_page_line.dart';
import 'job_page_options.dart';
import 'job_page_text.dart';

/// Algo que se busca en «Agregar» porque lo pide el diagnóstico: con qué palabras
/// y cómo queda puesto.
typedef JobPageSeek = ({
  String text,
  JobPick Function(JobDiagnosisOption option) pick
});

/// Deja de pedir algo: «No hace falta», «Ya no corre».
typedef JobPageDismiss = void Function(BikePendingWork work,
    {JobFoundWork? found});

/// Lo que hay que hacerle a la bici y cuánto suma. Cada línea se abre y se cambia
/// donde se lee, y «Agregar» busca ahí mismo.
///
/// Mientras el cliente no dice que sí, va en grupos y cada línea lleva su
/// casilla: sin marcar, espera. Lo que pide el diagnóstico y nadie agregó va al
/// final de su grupo, y se agrega con un toque.
///
/// Hay una sola cosa abierta a la vez: una fila o el buscador.
class JobPageWork extends StatefulWidget {
  const JobPageWork({
    super.key,
    required this.reading,
    required this.lines,
    required this.inset,
    required this.wide,
    required this.onEdit,
    required this.loadOptions,
    required this.onDismiss,
    this.checkOf,
    this.busy = false,
    this.onAccepted,
    this.onCorrect,
  });

  final JobPageReading reading;
  final JobLinesEditor lines;
  final double inset;
  final bool wide;
  final bool busy;

  /// El formulario: lo que todavía no se cambia aquí.
  final VoidCallback onEdit;

  /// Con qué se puede hacer algo que hay que elegir.
  final Future<List<JobDiagnosisOption>> Function(BikePendingWork work)
      loadOptions;
  final JobPageDismiss onDismiss;

  /// El diagnóstico de una bici sin líneas, que es lo que toca hacer: va
  /// primero. Nulo si no le corresponde.
  final Widget? Function(JobGlanceBike bike)? checkOf;
  final ValueChanged<String>? onAccepted;

  /// La factura confirmada, donde se corrige lo que ya se cobró.
  final VoidCallback? onCorrect;

  @override
  State<JobPageWork> createState() => JobPageWorkState();
}

class JobPageWorkState extends State<JobPageWork> {
  /// La fila abierta, por su llave.
  String? _open;

  /// La que se abrió porque le falta el precio.
  String? _unpriced;

  /// En qué bici está abierto «Agregar», y qué se busca.
  String? _adding;
  JobPageSeek? _seek;

  /// Desde el segundo cuadro con las líneas, lo que aparece se abre paso; antes,
  /// ya estaba.
  bool _isSettled = false;

  JobPageReading get _job => widget.reading;
  JobLinesEditor get _lines => widget.lines;

  @override
  void initState() {
    super.initState();
    _settle();
  }

  @override
  void didUpdateWidget(JobPageWork oldWidget) {
    super.didUpdateWidget(oldWidget);
    _settle();
  }

  void _settle() {
    if (_isSettled || _job.areLinesComing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _isSettled = true);
  }

  /// Abre «Agregar» en una bici, o en la primera. Con [seek] parte buscando eso.
  void add({String? jobBikeId, JobPageSeek? seek}) {
    if (!_job.canEdit) return widget.onEdit();
    _show(adding: jobBikeId ?? _job.glance.bikes.first.id ?? '', seek: seek);
  }

  /// Abre una cosa y cierra la otra. Lo que se estaba escribiendo se guarda.
  void _show(
      {String? row, String? adding, JobPageSeek? seek, bool atPrice = false}) {
    _lines.commit();
    setState(() {
      _open = row;
      _unpriced = atPrice ? row : null;
      _adding = adding;
      _seek = seek;
    });
  }

  void _toggle(String row) => _show(row: _open == row ? null : row);

  /// Sin saber si está protegido no se cambia nada aquí: lo resuelve el
  /// formulario.
  VoidCallback? _tap(VoidCallback open) => widget.busy
      ? null
      : _job.plan == null
          ? widget.onEdit
          : open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = widget.inset;
    final rule =
        Divider(height: 1, color: VinabikeThemeRoles.of(context).hairline);
    if (_job.areLinesComing) {
      return _LinesPlace(count: _job.glance.lines.length, inset: inset);
    }
    final groups = _job.groups;
    final hasBoxes =
        groups.any((group) => group.lines.any((line) => line.isIn != null));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => _show(),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_job.accepted case final extra?) _accepted(context, extra),
          for (final (index, group, check) in [
            for (final (index, group) in groups.indexed)
              (index, group, widget.checkOf?.call(group.bike)),
          ]) ...[
            // Arriba ya hay una raya, o el aviso de lo que aceptó.
            if ((group.items.isNotEmpty || check != null) &&
                (index > 0 || (!widget.wide && _job.accepted == null)))
              rule,
            if (group.title != null)
              Padding(
                padding: EdgeInsets.fromLTRB(inset, 14, inset, 4),
                child: Text(group.title!,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ),
            if (check != null) ...[
              check,
              if (group.items.isNotEmpty) rule,
            ],
            for (final section in group.sections) ...[
              if (section.need case final need?)
                _title(context, need, bike: group.bike),
              for (final (at, item) in section.items.indexed) ...[
                if (at > 0)
                  Padding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      child: rule),
                switch (item) {
                  JobPageLine() => _line(item, hasBoxes: hasBoxes),
                  JobPageFound() => _found(item, place: group.bike.id ?? ''),
                },
              ],
            ],
            _addAll(group),
            // Lo que no es de ninguna bici no recibe más: cada cosa va en la
            // suya.
            if (groups.length == 1 || group.bike.id != null) ...[
              rule,
              _add(context, group, alone: groups.length == 1),
            ],
          ],
          if (_job.sum case final sum?) ...[rule, _sum(context, sum)],
        ],
      ),
    );
  }

  Widget _title(BuildContext context, JobNeed need,
          {required JobGlanceBike bike}) =>
      _Grown(
        key: ValueKey('job-page-group-${need.name}-${bike.id}'),
        isInstant: !_isSettled,
        child: Padding(
          padding: EdgeInsets.fromLTRB(widget.inset, 16, widget.inset, 2),
          child: Semantics(
            header: true,
            child: Text(need.label,
                style: jobPageQuiet(context)
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ),
      );

  // ── Las líneas ───────────────────────────────────────────────────────────

  Widget _line(JobPageLine line, {required bool hasBoxes}) {
    final key = _lines.keyOf(line.line.id);
    final isOpen = _open == key;
    return JobPageLineTile(
      key: ValueKey('job-page-line-$key'),
      line: line,
      inset: widget.inset,
      wide: widget.wide,
      lead: switch (line.isIn) {
        final isIn? => JobPageLead.box(
            isIn: isIn,
            onTap: _tap(() => _lines.tick(key, isIn: !isIn)),
          ),
        null => hasBoxes ? const JobPageLead.empty() : null,
      },
      onTap: _tap(() => _toggle(key)),
      open: !isOpen
          ? null
          : line.waiting != null
              ? _waits(key, line.waiting!)
              : _opened(key),
    );
  }

  Widget? _opened(String key) {
    if (_job.lock case final lock?) {
      return JobPageLocked(lock: lock, onCorrect: widget.onCorrect);
    }
    final item = _lines.lineOf(key);
    if (item == null || !_job.canEdit) return null;
    return AbsorbPointer(
      absorbing: widget.busy,
      child: JobPageLineFields(
        key: ValueKey('job-line-fields-$key'),
        lines: _lines,
        lineKey: key,
        item: item,
        startsAtPrice: _unpriced == key,
        onDecline: _job.canDecline(item.id!)
            ? () => unawaited(_lines.decline(key))
            : null,
        onConfigure: _lines.products.asks(item) ? widget.onEdit : null,
      ),
    );
  }

  /// Fuera del presupuesto no se cambia: vuelve como estaba, o ya no corre.
  Widget _waits(String key, JobWaitingLine waiting) {
    final work = waiting.work;
    return Wrap(children: [
      JobPageAct(
        'Agregar',
        key: const ValueKey('job-page-waiting-add'),
        color: Theme.of(context).colorScheme.primary,
        onPressed: _tap(() => _lines.tick(key, isIn: true)),
      ),
      JobPageAct(
        'Ya no corre',
        key: const ValueKey('job-page-dismiss'),
        // Recién salida, la base todavía no la anota.
        onPressed: work == null
            ? null
            : _tap(() {
                _show();
                widget.onDismiss(work);
              }),
      ),
    ]);
  }

  // ── Lo que falta ─────────────────────────────────────────────────────────

  void _put(Iterable<JobPick> picks) {
    _show();
    unawaited(_lines.put(picks));
  }

  Widget _found(JobPageFound one, {required String place}) {
    final isOpen = _open == one.key;
    final open = one.isPutting ? null : _tap(() => _toggle(one.key));
    final gap = one.found.gap;
    return JobPageOpened(
      key: ValueKey('job-page-need-${one.key}'),
      row: JobPageRow(
        inset: widget.inset,
        wide: widget.wide,
        name: one.name,
        detail: one.detail == null ? null : TextSpan(text: one.detail),
        amount: one.amount,
        isQuiet: true,
        isOpen: isOpen,
        lead: JobPageLead.add(
          isBusy: one.isPutting,
          onTap: one.isSure && !one.isPutting
              ? _tap(() => _put([one.pick()]))
              : open,
        ),
        onTap: open,
      ),
      child: !isOpen
          ? null
          : JobPageOptions(
              item: one.item,
              inset: widget.inset,
              wide: widget.wide,
              load: () => widget.loadOptions(one.item),
              onPick: widget.busy ? null : (option) => _put([one.pick(option)]),
              actions: [
                JobPageAct(
                  'Buscar otro',
                  key: const ValueKey('job-page-seek'),
                  color: Theme.of(context).colorScheme.primary,
                  onPressed: _tap(() => _show(
                        adding: place,
                        seek: (
                          text: gap.search ?? one.found.name.split(',').first,
                          pick: one.pick,
                        ),
                      )),
                ),
                JobPageAct(
                  'No hace falta',
                  key: const ValueKey('job-page-dismiss'),
                  onPressed: _tap(() {
                    _show();
                    widget.onDismiss(one.item, found: one.found);
                  }),
                ),
              ],
            ),
    );
  }

  /// Lo que ya se sabe con qué se hace, de una vez.
  Widget _addAll(JobPageGroup group) {
    final sure = [
      for (final one in group.found)
        if (one.isSure && !one.isPutting) one,
    ];
    if (sure.length < 2) return const SizedBox.shrink();
    final total = sure.fold(0.0, (sum, one) => sum + (one.found.amount ?? 0));
    final button = VbButton(
      key: const ValueKey('job-page-add-all'),
      label: 'Agregar las ${sure.length} · ${jobStepMoney(total)}',
      variant: VbButtonVariant.secondary,
      density: VbDensity.touch,
      prominent: true,
      expand: !widget.wide,
      onPressed: _tap(() => _put([for (final one in sure) one.pick()])),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.inset, 8, widget.inset, 12),
      child: widget.wide
          ? Align(alignment: Alignment.centerLeft, child: button)
          : button,
    );
  }

  Widget _add(BuildContext context, JobPageGroup group, {required bool alone}) {
    final scheme = Theme.of(context).colorScheme;
    final place = group.bike.id ?? '';
    final isHere = _adding == place;
    if (isHere && _job.canEdit && !widget.busy) {
      final seek = _seek;
      return JobPageAdd(
        key: ValueKey('job-page-adding-$place-${seek?.text ?? ''}'),
        inset: widget.inset,
        wide: widget.wide,
        seed: seek?.text ?? '',
        onlyParts: _job.takesOnlyParts,
        search: (text) => _lines.search(text, onlyParts: _job.takesOnlyParts),
        onProduct: (product) => seek == null
            ? _lines.add(product, jobBikeId: group.bike.id)
            : _put([
                seek.pick(JobDiagnosisOption(
                  productId: product.id,
                  name: product.name,
                  price: product.price,
                  service: product.isService,
                )),
              ]),
        onText: (text) => _show(
          row: _lines.addText(text, jobBikeId: group.bike.id),
          atPrice: true,
        ),
        onClose: _show,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: ValueKey(alone ? 'job-page-add' : 'job-page-add-$place'),
          onTap: _tap(() => _show(adding: isHere ? null : place)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.inset),
              child: Row(children: [
                const JobPagePlus(),
                const SizedBox(width: 10),
                Text('Agregar',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: scheme.primary, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
        if (_job.lock case final lock? when isHere)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.inset),
            child: JobPageLocked(lock: lock, onCorrect: widget.onCorrect),
          ),
      ],
    );
  }

  // ── Cuánto ───────────────────────────────────────────────────────────────

  Widget _sum(BuildContext context, JobPageSum sum) {
    Widget small(String label, String amount) => Row(children: [
          Expanded(child: Text(label, style: jobPageQuiet(context))),
          Text(amount,
              style: jobPageQuiet(context)
                  ?.copyWith(fontFeatures: jobPageFigures)),
        ]);
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.inset, 14, widget.inset, 16),
      child: Column(children: [
        for (final part in sum.before)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: small(part.label, part.amount),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(sum.label, style: jobPageQuiet(context))),
            Text(
              jobStepMoney(sum.amount),
              key: const ValueKey('job-page-sum'),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.3,
                    fontFeatures: jobPageFigures,
                  ),
            ),
          ],
        ),
        if (sum.later >= 1)
          Padding(
            key: const ValueKey('job-page-sum-later'),
            padding: const EdgeInsets.only(top: 4),
            child: small('Para después', jobStepMoney(sum.later)),
          ),
      ]),
    );
  }

  Widget _accepted(BuildContext context, JobPageAccepted extra) {
    final theme = Theme.of(context);
    final tone = VinabikeThemeRoles.of(context).warning;
    final add = widget.onAccepted;
    return Material(
      key: const ValueKey('job-page-accepted'),
      color: tone.container,
      child: Padding(
        padding: EdgeInsets.fromLTRB(widget.inset, 12, widget.inset, 12),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(extra.title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700, color: tone.onContainer)),
                Text(extra.detail,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: tone.onContainer)),
              ],
            ),
          ),
          if (add != null) ...[
            const SizedBox(width: 12),
            OutlinedButton(
              key: const ValueKey('job-page-accepted-add'),
              onPressed: widget.busy ? null : () => add(extra.id),
              style: OutlinedButton.styleFrom(
                foregroundColor: tone.onContainer,
                side: BorderSide(color: tone.onContainer),
                minimumSize: const Size(72, 48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Agregar'),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Un título que llega con la lista ya puesta se abre paso, no la empuja.
class _Grown extends StatelessWidget {
  const _Grown({super.key, required this.isInstant, required this.child});

  final bool isInstant;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: isInstant ? 1 : 0, end: 1),
        duration: jobPagePace(context),
        curve: Curves.easeOut,
        child: child,
        builder: (context, much, child) => ClipRect(
          child: Align(
            alignment: Alignment.bottomLeft,
            heightFactor: much,
            child: child,
          ),
        ),
      );
}

/// El lugar de las líneas mientras se sabe a qué grupo va cada una: del alto que
/// van a tener, con su título, «Agregar» y el total.
class _LinesPlace extends StatelessWidget {
  const _LinesPlace({required this.count, required this.inset});

  final int count;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width) => Container(
          width: width,
          height: 12,
          decoration: BoxDecoration(
              color: fill, borderRadius: BorderRadius.circular(6)),
        );
    return Semantics(
      key: const ValueKey('job-page-lines-place'),
      label: 'Cargando las líneas',
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, 38, inset, 124),
        child: Column(children: [
          for (var i = 0; i < count; i++)
            SizedBox(
              height: 56,
              child: Row(children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: bar(160),
                  ),
                ),
                bar(56),
              ]),
            ),
        ]),
      ),
    );
  }
}
