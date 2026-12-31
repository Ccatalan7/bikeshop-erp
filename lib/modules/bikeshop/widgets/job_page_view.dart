import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/record_sheet.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_more_menu.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../models/job_glance.dart';
import '../models/job_next_step.dart';
import '../models/job_page_reading.dart';
import 'bike_photo_thumbnail.dart';

/// En qué estado está, con su color.
typedef JobPageStatus = ({String name, Color color});

/// Un trabajo para mirarlo y moverlo (dueño, 2026-12-21: «la ficha completa
/// necesita un rediseño de UI, de UX, de lógica, de todo»).
///
/// Lo primero es lo que hay que hacerle a la bici: el encargo y las líneas,
/// cada una con lo que la espera. Después cuánto, y lo demás en filas que se
/// abren. Un botón, el paso que sigue; el resto, en «⋯».
///
/// Hasta hoy la primera línea del trabajo salía a 1.100 px, después de los
/// datos del cliente, la bici, los plazos y el diagnóstico.
///
/// Sólo dibuja: los comandos son de `JobPage`.
class JobPageView extends StatefulWidget {
  const JobPageView({
    super.key,
    required this.reading,
    required this.onStatus,
    required this.onStep,
    required this.onEdit,
    this.status,
    this.photos = const {},
    this.busy = false,
    this.chat,
    this.history,
    this.onAccepted,
    this.onCustomer,
    this.onInvoice,
    this.onReview,
    this.onBike,
    this.onPhotos,
    this.onAccountCode,
  });

  /// Desde aquí van dos columnas.
  static const double wideMin = 860;

  final JobPageReading reading;
  final JobPageStatus? status;

  /// Cuántas fotos tiene cada bici, por su id.
  final Map<String, int> photos;

  /// Un paso corriendo: nada se aprieta dos veces.
  final bool busy;

  /// El chat del cliente. Nulo si no dejó un celular.
  final Widget? chat;

  /// Lo que pasó y cuándo. Se arma al abrir su fila.
  final WidgetBuilder? history;

  final ValueChanged<BuildContext> onStatus;
  final void Function(JobStepOption option, BuildContext anchor) onStep;

  /// Las líneas del trabajo, donde se cambian.
  final VoidCallback onEdit;
  final ValueChanged<String>? onAccepted;
  final VoidCallback? onCustomer;
  final VoidCallback? onInvoice;
  final VoidCallback? onReview;
  final ValueChanged<JobGlanceBike>? onBike;
  final ValueChanged<JobGlanceBike>? onPhotos;
  final VoidCallback? onAccountCode;

  @override
  State<JobPageView> createState() => _JobPageViewState();
}

class _JobPageViewState extends State<JobPageView> {
  /// Las filas abiertas. Nulo: las que trae abiertas el ancho.
  Set<String>? _open;

  JobPageReading get _job => widget.reading;

  void _toggle(String name, Set<String> shown) => setState(() {
        _open = {...shown};
        _open!.remove(name) ? null : _open!.add(name);
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= JobPageView.wideMin;
      final edge = box.maxWidth >= 600 ? 24.0 : 16.0;
      // En el computador la cuenta cabe a la vista, si queda algo por pagar.
      final owes = (_job.plan?.balance ?? 0) >= 1;
      final open = _open ?? (wide && owes ? {'account'} : const <String>{});
      final work = _Work(view: widget, inset: edge, wide: wide);
      final facts = _Facts(
        view: widget,
        inset: wide ? 16 : edge,
        open: open,
        onToggle: (name) => _toggle(name, open),
      );
      Widget card(Widget child) => Material(
            color: scheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: child,
          );
      final head = _Head(view: widget, inset: edge, wide: wide);
      if (wide) {
        return Material(
          color: Colors.transparent,
          child: Column(children: [
            Material(color: scheme.surface, child: head),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: SingleChildScrollView(
                key: PageStorageKey('job-page-${_job.glance.jobId}'),
                padding: EdgeInsets.fromLTRB(edge, 20, edge, 32),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: card(Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Request(reading: _job, inset: 16),
                          facts,
                        ],
                      )),
                    ),
                    const SizedBox(width: 20),
                    Expanded(flex: 4, child: card(work)),
                  ],
                ),
              ),
            ),
          ]),
        );
      }
      return Material(
        color: scheme.surface,
        child: Column(children: [
          Expanded(
            child: SingleChildScrollView(
              key: PageStorageKey('job-page-${_job.glance.jobId}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  _Request(
                    reading: _job,
                    inset: edge,
                    isShort: _job.glance.lines.isNotEmpty,
                  ),
                  work,
                  Container(height: 12, color: scheme.surfaceContainerHighest),
                  facts,
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          _Foot(view: widget, inset: edge),
        ]),
      );
    });
  }
}

Color _warnInk(BuildContext context) =>
    VinabikeThemeRoles.of(context).warning.onContainer;

TextStyle? _quiet(BuildContext context) => Theme.of(context)
    .textTheme
    .bodyMedium
    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

/// Lo que se lee primero en una fila. La letra del tema viene espaciada, y con
/// nombres de catálogo cada línea pedía otro renglón.
TextStyle? _strong(BuildContext context) => Theme.of(context)
    .textTheme
    .bodyLarge
    ?.copyWith(fontSize: 15.5, letterSpacing: 0, fontWeight: FontWeight.w600);

const _figures = [FontFeature.tabularFigures()];

// ───────────── Qué bici es, de quién y qué sigue ─────────────

class _Head extends StatelessWidget {
  const _Head({required this.view, required this.inset, required this.wide});

  final JobPageView view;
  final double inset;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final job = view.reading;
    final glance = job.glance;
    final bikes = job.bikes.toList();
    final name = switch (bikes) {
      [final bike] => bike.name,
      [] => null,
      _ => '${bikes.length} bicicletas',
    };
    final customer = glance.customer;
    final title = Semantics(
      header: true,
      child: Text(
        name ?? customer?.name ?? glance.number ?? 'Trabajo',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.3),
      ),
    );
    final under = Text(
      [
        glance.number,
        if (name != null) customer?.name,
        job.age,
      ].nonNulls.join(' · '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: _quiet(context),
    );
    final who = InkWell(
      key: const ValueKey('job-page-customer'),
      borderRadius: BorderRadius.circular(8),
      onTap: view.onCustomer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [title, under],
      ),
    );
    final photo = _photo(context, bikes);
    final status = view.status == null
        ? null
        : _Status(
            status: view.status!,
            jobId: glance.jobId,
            bordered: wide,
            onTap: view.busy ? null : view.onStatus,
          );
    final more = _more(context);
    if (!wide) {
      return Padding(
        padding: EdgeInsets.only(left: inset, top: 14, right: 4),
        child: Column(children: [
          Padding(
            padding: EdgeInsets.only(right: inset - 4),
            child: Row(children: [
              if (photo != null) ...[photo, const SizedBox(width: 12)],
              Expanded(child: who),
            ]),
          ),
          Row(children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: status,
              ),
            ),
            more,
          ]),
        ]),
      );
    }
    final missing = job.missing;
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 12, 12, 12),
      child: Row(children: [
        if (photo != null) ...[photo, const SizedBox(width: 16)],
        Expanded(child: who),
        if (missing.isNotEmpty) ...[
          const SizedBox(width: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              missing.join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700, color: _warnInk(context)),
            ),
          ),
        ],
        if (status != null) ...[const SizedBox(width: 12), status],
        if (view.chat case final chat?) ...[
          const SizedBox(width: 8),
          _Boxed(padding: 10, child: chat),
        ],
        if (_mainStep(view) case final step?) ...[
          const SizedBox(width: 12),
          _MainButton(view: view, step: step, expand: false),
        ],
        const SizedBox(width: 4),
        more,
      ]),
    );
  }

  /// La de la bici si es una sola; con varias, cada una lleva la suya.
  Widget? _photo(BuildContext context, List<JobGlanceBike> bikes) {
    final url = bikes.length == 1 ? bikes.single.photo : null;
    if (url == null) return null;
    final picture = BikePhotoThumbnail(url: url, width: 90, height: 60);
    final open = view.onPhotos;
    return open == null
        ? picture
        : Semantics(
            button: true,
            label: 'Ver las fotos',
            child: InkWell(
              key: const ValueKey('job-page-photo'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => open(bikes.single),
              child: picture,
            ),
          );
  }

  Widget _more(BuildContext context) {
    final plan = view.reading.plan;
    return Builder(
      builder: (anchor) => VbMoreMenu(
        enabled: !view.busy,
        actions: [
          if (plan != null)
            for (final step in plan.steps.skip(1))
              VbMoreAction(
                plan.spelledOut(step.step) ?? step.step.label,
                () => view.onStep(step, anchor),
                icon: jobPageStepIcon(step.step),
                counts: 'trabajo:${step.step.code}',
              ),
          VbMoreAction(
            'Editar el trabajo',
            view.onEdit,
            icon: Icons.edit_outlined,
            startsGroup: (plan?.steps.length ?? 0) > 1,
            counts: 'trabajo:editar',
          ),
          if (view.onAccountCode case final open?)
            VbMoreAction(
              'QR de la cuenta',
              open,
              icon: Icons.qr_code_2_rounded,
              counts: 'trabajo:qr',
            ),
        ],
      ),
    );
  }
}

/// Los pasos que van en «⋯» se reconocen por lo que hacen.
IconData jobPageStepIcon(JobStepCode step) => switch (step) {
      JobStepCode.pause => Icons.pause_rounded,
      JobStepCode.missingPart => Icons.inventory_2_outlined,
      JobStepCode.decline || JobStepCode.closeQuote => Icons.close_rounded,
      JobStepCode.backToWorkshop || JobStepCode.undoApproval => Icons.undo,
      JobStepCode.collect => Icons.payments_outlined,
      _ when step.messagesCustomer => Icons.send_outlined,
      _ when step.effect == JobStepEffect.approves =>
        Icons.thumb_up_alt_outlined,
      _ when step.effect == JobStepEffect.opens => Icons.open_in_new_rounded,
      _ => Icons.arrow_forward_rounded,
    };

JobStepOption? _mainStep(JobPageView view) => view.reading.plan?.primary;

class _MainButton extends StatelessWidget {
  const _MainButton(
      {required this.view, required this.step, required this.expand});

  final JobPageView view;
  final JobStepOption step;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final plan = view.reading.plan!;
    final label = plan.spelledOut(step.step) ?? step.step.label;
    return Builder(
      builder: (anchor) => VbButton(
        key: ValueKey('job-page-step-${step.step.code}'),
        label: step.step == JobStepCode.collect && plan.balance >= 1
            ? '$label ${jobStepMoney(plan.balance)}'
            : label,
        density: VbDensity.touch,
        prominent: true,
        expand: expand,
        busy: view.busy,
        onPressed: () => view.onStep(step, anchor),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({
    required this.status,
    required this.jobId,
    required this.bordered,
    required this.onTap,
  });

  final JobPageStatus status;
  final String jobId;
  final bool bordered;
  final ValueChanged<BuildContext>? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(bordered ? 12 : 8),
      side:
          bordered ? BorderSide(color: scheme.outlineVariant) : BorderSide.none,
    );
    return Material(
      color: Colors.transparent,
      shape: shape,
      child: Builder(
        builder: (anchor) => InkWell(
          key: const ValueKey('job-page-status'),
          customBorder: shape,
          onTap: onTap == null ? null : () => onTap!(anchor),
          child: Semantics(
            button: true,
            label: 'Estado: ${status.name}',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: bordered ? 14 : 0),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                        color: status.color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      status.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ChangeMark(recordId: jobId, slot: 'status', showTime: false),
                  Icon(Icons.keyboard_arrow_down,
                      size: 20, color: scheme.onSurfaceVariant),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El chat al lado del botón, del mismo alto.
class _Boxed extends StatelessWidget {
  const _Boxed({required this.child, this.padding = 0});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          border:
              Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      );
}

/// Lo de abajo en el teléfono: lo que falta, el chat y el paso que sigue.
class _Foot extends StatelessWidget {
  const _Foot({required this.view, required this.inset});

  final JobPageView view;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final step = _mainStep(view);
    final missing = view.reading.missing;
    if (step == null && view.chat == null && missing.isEmpty) {
      return const SizedBox.shrink();
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(inset, 10, inset, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (missing.isNotEmpty) ...[
                Text(
                  missing.join(' · '),
                  key: const ValueKey('job-page-missing'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700, color: _warnInk(context)),
                ),
                const SizedBox(height: 8),
              ],
              Row(children: [
                if (view.chat case final chat?) ...[
                  _Boxed(child: chat),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: step == null
                      ? const SizedBox.shrink()
                      : _MainButton(view: view, step: step, expand: true),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────── Lo que pidió ─────────────

class _Request extends StatelessWidget {
  const _Request({
    required this.reading,
    required this.inset,
    this.isShort = false,
  });

  final JobPageReading reading;
  final double inset;

  /// En el teléfono, con las líneas ya puestas: cuatro renglones, y el resto si
  /// se toca. Las líneas son el trabajo.
  final bool isShort;

  @override
  Widget build(BuildContext context) {
    final said = [
      for (final bike in reading.glance.bikes)
        if (bike.request.isNotEmpty || bike.notes.isNotEmpty) bike,
    ];
    if (said.isEmpty) return const SizedBox.shrink();
    final hair = VinabikeThemeRoles.of(context).hairline;
    // Lo que se escribió una sola vez vale para todas.
    final many = said.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: hair),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 12, inset, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, bike) in said.indexed) ...[
                if (index > 0) const SizedBox(height: 12),
                if (bike.request.isNotEmpty)
                  _Said(
                    label: many && bike.name != null
                        ? 'Pidió · ${bike.name}'
                        : 'Pidió',
                    lines: bike.request,
                    isShort: isShort,
                  ),
                if (bike.notes.isNotEmpty) ...[
                  if (bike.request.isNotEmpty) const SizedBox(height: 10),
                  _Said(
                    label: 'Nota del taller',
                    lines: bike.notes,
                    isShort: isShort,
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Said extends StatefulWidget {
  const _Said(
      {required this.label, required this.lines, required this.isShort});

  final String label;
  final List<String> lines;
  final bool isShort;

  @override
  State<_Said> createState() => _SaidState();
}

class _SaidState extends State<_Said> {
  static const _shown = 4;
  bool _whole = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge
        ?.copyWith(fontSize: 15.5, letterSpacing: 0, height: 1.4);
    final text = widget.lines.join('\n');
    final label = Text(widget.label,
        style: _quiet(context)?.copyWith(fontWeight: FontWeight.w600));
    if (!widget.isShort) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [label, const SizedBox(height: 2), Text(text, style: style)],
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        maxLines: _shown,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final hides = painter.didExceedMaxLines;
      painter.dispose();
      return InkWell(
        onTap: hides ? () => setState(() => _whole = !_whole) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: label),
              if (hides)
                Text(_whole ? 'Ver menos' : 'Ver todo',
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 2),
            Text(
              text,
              maxLines: _whole ? null : _shown,
              overflow: _whole ? null : TextOverflow.ellipsis,
              style: style,
            ),
          ],
        ),
      );
    });
  }
}

// ───────────── Lo que hay que hacerle y cuánto ─────────────

class _Work extends StatelessWidget {
  const _Work({required this.view, required this.inset, required this.wide});

  final JobPageView view;
  final double inset;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final job = view.reading;
    final sum = job.sum;
    final rule = Divider(height: 1, color: hair);
    final canEdit = !view.busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (job.accepted case final extra?) _accepted(context, extra),
        for (final (index, group) in job.groups.indexed) ...[
          // Arriba ya hay una raya, o el aviso de lo que aceptó.
          if (group.lines.isNotEmpty &&
              (index > 0 || (!wide && job.accepted == null)))
            rule,
          if (group.title != null)
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 14, inset, 4),
              child: Text(group.title!,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
          for (final (at, line) in group.lines.indexed) ...[
            if (at > 0) Padding(padding: _hairInset, child: rule),
            _Line(
              key: ValueKey('job-page-line-${line.line.id}'),
              line: line,
              inset: inset,
              wide: wide,
              onTap: canEdit ? view.onEdit : null,
            ),
          ],
        ],
        rule,
        InkWell(
          key: const ValueKey('job-page-add'),
          onTap: canEdit ? view.onEdit : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Row(children: [
                Icon(Icons.add, size: 20, color: scheme.primary),
                const SizedBox(width: 10),
                Text('Agregar',
                    style: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.primary, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
        if (sum != null) ...[
          rule,
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 14, inset, 16),
            child: Column(children: [
              for (final part in sum.before)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    Expanded(child: Text(part.label, style: _quiet(context))),
                    Text(part.amount,
                        style:
                            _quiet(context)?.copyWith(fontFeatures: _figures)),
                  ]),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: Text(sum.label, style: _quiet(context))),
                  Text(
                    jobStepMoney(sum.amount),
                    key: const ValueKey('job-page-sum'),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.3,
                      fontFeatures: _figures,
                    ),
                  ),
                ],
              ),
            ]),
          ),
        ],
      ],
    );
  }

  EdgeInsets get _hairInset => EdgeInsets.symmetric(horizontal: inset);

  Widget _accepted(BuildContext context, JobPageAccepted extra) {
    final theme = Theme.of(context);
    final tone = VinabikeThemeRoles.of(context).warning;
    final add = view.onAccepted;
    return Material(
      key: const ValueKey('job-page-accepted'),
      color: tone.container,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, 12, inset, 12),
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
              onPressed: view.busy ? null : () => add(extra.id),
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

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.line,
    required this.inset,
    required this.wide,
    required this.onTap,
  });

  final JobPageLine line;
  final double inset;

  /// El detalle va en su columna; en el teléfono, debajo.
  final bool wide;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = Text(line.line.name, style: _strong(context));
    final detail = line.detail;
    final marks = line.marks;
    final under = detail == null && marks.isEmpty
        ? null
        : Text.rich(
            TextSpan(children: [
              if (detail != null) TextSpan(text: detail),
              for (final (index, mark) in marks.indexed) ...[
                if (index > 0 || detail != null) const TextSpan(text: ' · '),
                TextSpan(
                  text: mark.text,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: mark.warns
                        ? _warnInk(context)
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ]),
            style: _quiet(context),
          );
    final amount = ConstrainedBox(
      // El mismo ancho en todas: el detalle queda en una sola línea hacia abajo.
      constraints: BoxConstraints(minWidth: wide ? 104 : 0),
      child: Text(
        jobStepMoney(line.line.amount),
        textAlign: TextAlign.end,
        style: _strong(context)?.copyWith(fontFeatures: _figures),
      ),
    );
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 10),
          child: wide
              ? Row(children: [
                  Expanded(flex: 5, child: name),
                  const SizedBox(width: 16),
                  Expanded(flex: 4, child: under ?? const SizedBox.shrink()),
                  const SizedBox(width: 16),
                  amount,
                ])
              : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, if (under != null) under],
                    ),
                  ),
                  const SizedBox(width: 16),
                  amount,
                ]),
        ),
      ),
    );
  }
}

// ───────────── Lo demás, en filas que se abren ─────────────

class _Facts extends StatelessWidget {
  const _Facts({
    required this.view,
    required this.inset,
    required this.open,
    required this.onToggle,
  });

  final JobPageView view;
  final double inset;
  final Set<String> open;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final job = view.reading;
    final many = job.bikes.length > 1;
    return RecordFacts(inset: inset, children: [
      if (job.account case final account?)
        _Fold(
          inset: inset,
          name: 'account',
          label: 'Cuenta',
          value: account.value,
          warns: account.warns,
          isOpen: open.contains('account'),
          onToggle: onToggle,
          children: [
            JobPageFacts(account.facts),
            if (view.onInvoice != null)
              _go(context, 'Ver la factura', view.onInvoice!),
          ],
        ),
      if (job.diagnosis case final diagnosis?)
        _Row(
          key: const ValueKey('job-page-review'),
          inset: inset,
          label: 'Diagnóstico',
          value: diagnosis.value,
          warns: diagnosis.warns,
          onTap: view.onReview,
        ),
      for (final bike in job.bikes) ...[
        if (JobPageReading.bikeFacts(bike) case final facts
            when many || facts.isNotEmpty)
          _Row(
            key: ValueKey('job-page-bike-${bike.id}'),
            inset: inset,
            label: 'La bici',
            value: many ? [bike.name, facts].nonNulls.join(' · ') : facts,
            onTap: view.onBike == null ? null : () => view.onBike!(bike),
          ),
        if (view.photos[bike.bike?.id] case final count? when count > 0)
          _Row(
            key: ValueKey('job-page-photos-${bike.id}'),
            inset: inset,
            label: 'Fotos',
            value: '$count',
            onTap: view.onPhotos == null ? null : () => view.onPhotos!(bike),
          ),
      ],
      if (view.status != null && view.history != null)
        _Fold(
          inset: inset,
          name: 'history',
          label: 'Historia',
          value: switch (job.glance.movedAt) {
            final at? => 'Desde ${jobPageMoment(at, now: job.now)}',
            null => view.status!.name,
          },
          isOpen: open.contains('history'),
          onToggle: onToggle,
          children: [
            if (open.contains('history')) view.history!(context),
          ],
        ),
    ]);
  }

  Widget _go(BuildContext context, String label, VoidCallback open) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey('job-page-invoice'),
          onPressed: open,
          style: TextButton.styleFrom(
              padding: EdgeInsets.zero, minimumSize: const Size(48, 48)),
          child: Text('$label ›'),
        ),
      );
}

/// El detalle de una fila abierta: qué y cuánto, o qué y cuándo.
class JobPageFacts extends StatelessWidget {
  const JobPageFacts(this.facts, {super.key});

  final List<JobPageFact> facts;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final fact in facts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Text(fact.label, style: _quiet(context))),
              const SizedBox(width: 12),
              Text(fact.value,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600, fontFeatures: _figures)),
            ]),
          ),
      ]);
}

/// Un dato que lleva a otra parte.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.inset,
    required this.label,
    required this.value,
    this.warns = false,
    this.onTap,
    this.trailing,
  });

  final double inset;
  final String label;
  final String value;
  final bool warns;
  final VoidCallback? onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 8),
          child: Row(children: [
            SizedBox(width: 92, child: Text(label, style: _quiet(context))),
            Expanded(
              child: Text(
                value,
                style: _strong(context)
                    ?.copyWith(color: warns ? _warnInk(context) : null),
              ),
            ),
            if (onTap != null)
              Icon(trailing ?? Icons.chevron_right,
                  size: 20, color: theme.colorScheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// Un dato que se abre ahí mismo.
class _Fold extends StatelessWidget {
  const _Fold({
    required this.inset,
    required this.name,
    required this.label,
    required this.value,
    required this.isOpen,
    required this.onToggle,
    required this.children,
    this.warns = false,
  });

  final double inset;
  final String name;
  final String label;
  final String value;
  final bool warns;
  final bool isOpen;
  final ValueChanged<String> onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: isOpen,
            child: _Row(
              key: ValueKey('job-page-$name'),
              inset: inset,
              label: label,
              value: value,
              warns: warns,
              trailing:
                  isOpen ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
              onTap: () => onToggle(name),
            ),
          ),
          if (isOpen)
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
        ],
      );
}
