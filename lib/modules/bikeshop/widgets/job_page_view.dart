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
import '../models/job_stage.dart';
import '../services/bike_pending_work.dart';
import '../services/job_lines_editor.dart';
import '../services/quick_review_controller.dart';
import 'bike_photo_thumbnail.dart';
import 'job_page_add.dart' show JobPageNotice;
import 'job_page_later.dart';
import 'job_page_review.dart';
import 'job_page_text.dart';
import 'job_page_work.dart';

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
/// Las líneas se cambian donde se leen (`JobPageWork`) y se guardan solas; lo que
/// acaba de pasar se dice abajo, con «Deshacer».
///
/// El diagnóstico se contesta aquí (`JobPageReview`). Es una fila más, salvo en
/// una bici que nadie ha mirado y no lleva nada: ahí va primero y abierto.
///
/// Sólo dibuja: los comandos son de `JobPage`, `JobLinesEditor` y
/// `QuickReviewController`.
class JobPageView extends StatefulWidget {
  const JobPageView({
    super.key,
    required this.reading,
    required this.lines,
    required this.onStatus,
    required this.onStep,
    required this.onEdit,
    required this.loadOptions,
    required this.onDismiss,
    this.reviewOf,
    this.status,
    this.photos = const {},
    this.busy = false,
    this.chat,
    this.history,
    this.onAccepted,
    this.onCustomer,
    this.onInvoice,
    this.onCorrect,
    this.onSheet,
    this.onOpenJob,
    this.onBike,
    this.onPhotos,
    this.onAccountCode,
  });

  /// Desde aquí van dos columnas.
  static const double wideMin = 860;

  final JobPageReading reading;

  /// Las líneas mientras se cambian.
  final JobLinesEditor lines;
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

  /// El formulario, para lo que todavía no se cambia aquí.
  final VoidCallback onEdit;
  final ValueChanged<String>? onAccepted;
  final VoidCallback? onCustomer;
  final VoidCallback? onInvoice;

  /// La factura confirmada, para corregir lo que ya se cobró.
  final VoidCallback? onCorrect;

  /// Con qué se puede hacer algo que hay que elegir.
  final Future<List<JobDiagnosisOption>> Function(BikePendingWork work)
      loadOptions;
  final JobPageDismiss onDismiss;

  /// El diagnóstico de una bici, para contestarlo aquí.
  final QuickReviewController? Function(String jobBikeId)? reviewOf;

  /// El diagnóstico completo, por sistemas.
  final VoidCallback? onSheet;

  /// Otro trabajo de la misma bici.
  final ValueChanged<String>? onOpenJob;
  final ValueChanged<JobGlanceBike>? onBike;
  final ValueChanged<JobGlanceBike>? onPhotos;
  final VoidCallback? onAccountCode;

  @override
  State<JobPageView> createState() => JobPageViewState();
}

class JobPageViewState extends State<JobPageView> {
  /// Las filas que alguien abrió o cerró. Las demás van como parten.
  final Map<String, bool> _moved = {};

  /// Las bicis que se empezaron a mirar aquí: su diagnóstico queda en su lugar
  /// aunque ya tengan líneas.
  final Set<String> _first = {};

  /// Lo que está abierto sigue abierto al girar la tableta.
  final _workKey = GlobalKey<JobPageWorkState>();
  final Map<String, GlobalKey> _reviews = {};

  JobPageReading get _job => widget.reading;

  static String _nameOf(JobGlanceBike bike) => 'review-${bike.id}';

  bool _isOpen(String name, {required bool wide}) =>
      _moved[name] ??
      switch (name) {
        // En el computador la cuenta cabe a la vista, si queda algo por pagar.
        'account' => wide && (_job.plan?.balance ?? 0) >= 1,
        // Es cuando se le dice al cliente.
        'later' =>
          JobStage.fromCode(_job.plan?.stage) == JobStage.readyForPickup,
        _ => _first.any((id) => name == 'review-$id'),
      };

  /// Abre el diagnóstico de la primera bici a la que le falta algo y lo deja a la
  /// vista. Falso si no hay ninguna.
  bool showReview() {
    final bike = _job.bikes
        .where((bike) => bike.id != null && _job.checkOf(bike).missing > 0)
        .firstOrNull;
    if (bike == null) return false;
    setState(() => _moved[_nameOf(bike)] = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final place = _reviews[bike.id]?.currentContext;
      if (place == null || !place.mounted) return;
      Scrollable.ensureVisible(place, duration: jobPagePace(place));
    });
    return true;
  }

  /// «Armar presupuesto»: lo que falta mirar o, si no falta, «Agregar».
  void startQuote() {
    if (!showReview()) _workKey.currentState?.add();
  }

  /// El diagnóstico de una bici, donde le toque.
  Widget _review(JobGlanceBike bike,
          {required double inset, required bool wide, required bool desktop}) =>
      KeyedSubtree(
        key: _reviews[bike.id!] ??= GlobalKey(),
        child: _Fold(
          inset: inset,
          name: _nameOf(bike),
          label: 'Diagnóstico',
          value: _said(bike),
          warns: _job.diagnosisOf(bike).warns,
          isOpen: _isOpen(_nameOf(bike), wide: wide),
          onToggle: (name) => _toggle(name, wide: wide),
          isFlush: true,
          children: [
            JobPageReview(
              key: ValueKey('job-page-review-parts-${bike.id}'),
              read: () => widget.reviewOf?.call(bike.id!),
              inset: inset,
              desktop: desktop,
              onSheet: widget.onSheet,
            ),
          ],
        ),
      );

  /// Con varias, de cuál es; donde ya va bajo su nombre no se repite.
  String _said(JobGlanceBike bike) => [
        if (_job.bikes.length > 1 && !_first.contains(bike.id)) bike.name,
        _job.diagnosisOf(bike).value,
      ].nonNulls.join(' · ');

  void _toggle(String name, {required bool wide}) =>
      setState(() => _moved[name] = !_isOpen(name, wide: wide));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    for (final bike in _job.bikes) {
      if (bike.id case final id? when _job.startsWithCheck(bike)) {
        _first.add(id);
      }
    }
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= JobPageView.wideMin;
      final edge = box.maxWidth >= 600 ? 24.0 : 16.0;
      final work = JobPageWork(
        key: _workKey,
        reading: _job,
        lines: widget.lines,
        inset: edge,
        wide: wide,
        busy: widget.busy,
        onEdit: widget.onEdit,
        loadOptions: widget.loadOptions,
        onDismiss: widget.onDismiss,
        checkOf: (bike) => _first.contains(bike.id)
            ? _review(bike, inset: edge, wide: wide, desktop: wide)
            : null,
        onAccepted: widget.onAccepted,
        onCorrect: widget.onCorrect,
      );
      final notice = switch (widget.lines.notice) {
        final notice? => JobPageNotice(notice),
        null => null,
      };
      final facts = _Facts(
        view: widget,
        inset: wide ? 16 : edge,
        isOpen: (name) => _isOpen(name, wide: wide),
        onToggle: (name) => _toggle(name, wide: wide),
        // La que va con el trabajo no se repite aquí.
        reviewOf: (bike) => bike.id == null || _first.contains(bike.id)
            ? null
            : _review(bike,
                inset: wide ? 16 : edge, wide: wide, desktop: false),
        onSeek: (jobBikeId, seek) =>
            _workKey.currentState?.add(jobBikeId: jobBikeId, seek: seek),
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
              child: Stack(children: [
                Positioned.fill(
                  child: SingleChildScrollView(
                    key: PageStorageKey('job-page-${_job.glance.jobId}'),
                    padding: EdgeInsets.fromLTRB(
                        edge, 20, edge, notice == null ? 32 : 92),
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
                if (notice != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: 420,
                      margin: const EdgeInsets.all(20),
                      child: notice,
                    ),
                  ),
              ]),
            ),
          ]),
        );
      }
      // Con el teclado arriba, el botón le quitaba el lugar a lo que se escribe.
      final isTyping = View.of(context).viewInsets.bottom > 0;
      return Material(
        color: scheme.surface,
        child: Column(children: [
          Expanded(
            child: Stack(children: [
              Positioned.fill(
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
                      Container(
                          height: 12, color: scheme.surfaceContainerHighest),
                      facts,
                      SizedBox(height: notice == null ? 24 : 84),
                    ],
                  ),
                ),
              ),
              if (notice != null)
                Positioned(left: 12, right: 12, bottom: 12, child: notice),
            ]),
          ),
          if (!isTyping) _Foot(view: widget, inset: edge),
        ]),
      );
    });
  }
}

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
      style: jobPageQuiet(context),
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
                  fontWeight: FontWeight.w700, color: jobPageWarnInk(context)),
            ),
          ),
        ],
        if (status != null) ...[const SizedBox(width: 12), status],
        if (view.chat case final chat?) ...[
          const SizedBox(width: 8),
          _Boxed(padding: 10, child: chat),
        ],
        if (_nextStep(view) case final next?) ...[
          const SizedBox(width: 12),
          // Del mismo ancho diga lo que diga: lo de al lado no se corre.
          SizedBox(
            width: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.6)
                .scale(192),
            child: next,
          ),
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
          if (view.onSheet case final open? when view.reading.bikes.isNotEmpty)
            VbMoreAction(
              'Diagnóstico completo',
              open,
              icon: Icons.fact_check_outlined,
              startsGroup: (plan?.steps.length ?? 0) > 1,
              counts: 'trabajo:diagnostico',
            ),
          VbMoreAction(
            'Editar el trabajo',
            view.onEdit,
            icon: Icons.edit_outlined,
            startsGroup: (plan?.steps.length ?? 0) > 1 &&
                (view.onSheet == null || view.reading.bikes.isEmpty),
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

/// El paso que sigue o, mientras llega, su lugar. Nulo si no sigue nada.
Widget? _nextStep(JobPageView view) => switch (view.reading.plan?.primary) {
      final step? => _MainButton(view: view, step: step),
      null when view.reading.isStepComing => const _StepPlace(),
      null => null,
    };

class _StepPlace extends StatelessWidget {
  const _StepPlace();

  @override
  Widget build(BuildContext context) => SizedBox(
        height: VbDensity.touch.controlHeight,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(VbButton.radius),
          ),
        ),
      );
}

class _MainButton extends StatelessWidget {
  const _MainButton({required this.view, required this.step});

  final JobPageView view;
  final JobStepOption step;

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
        expand: true,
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
    final next = _nextStep(view);
    final missing = view.reading.missing;
    if (next == null && view.chat == null && missing.isEmpty) {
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
                      fontWeight: FontWeight.w700,
                      color: jobPageWarnInk(context)),
                ),
                const SizedBox(height: 8),
              ],
              Row(children: [
                if (view.chat case final chat?) ...[
                  _Boxed(child: chat),
                  const SizedBox(width: 10),
                ],
                Expanded(child: next ?? const SizedBox.shrink()),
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
        style: jobPageQuiet(context)?.copyWith(fontWeight: FontWeight.w600));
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

// ───────────── Lo demás, en filas que se abren ─────────────

class _Facts extends StatelessWidget {
  const _Facts({
    required this.view,
    required this.inset,
    required this.isOpen,
    required this.onToggle,
    required this.reviewOf,
    required this.onSeek,
  });

  final JobPageView view;
  final double inset;
  final bool Function(String name) isOpen;
  final ValueChanged<String> onToggle;

  /// Nulo si su diagnóstico va con el trabajo.
  final Widget? Function(JobGlanceBike bike) reviewOf;
  final void Function(String? jobBikeId, JobPageSeek seek) onSeek;

  @override
  Widget build(BuildContext context) {
    final job = view.reading;
    final many = job.bikes.length > 1;
    final later = job.later;
    return RecordFacts(inset: inset, children: [
      if (job.account case final account?)
        _Fold(
          inset: inset,
          name: 'account',
          label: 'Cuenta',
          value: account.value,
          warns: account.warns,
          isOpen: isOpen('account'),
          onToggle: onToggle,
          children: [
            JobPageFacts(account.facts),
            if (view.onInvoice != null)
              _go(context, 'Ver la factura', view.onInvoice!),
          ],
        ),
      if (later.isNotEmpty)
        _Fold(
          inset: inset,
          name: 'later',
          label: JobPageReading.laterName(later),
          value: JobPageReading.laterSum(later),
          isOpen: isOpen('later'),
          onToggle: onToggle,
          isFlush: true,
          children: [
            JobPageLaterList(
              later: later,
              lines: view.lines,
              inset: inset,
              canAdd: job.canEdit,
              busy: view.busy,
              loadOptions: view.loadOptions,
              onDismiss: view.onDismiss,
              onSeek: onSeek,
              onOpenJob: view.onOpenJob,
            ),
          ],
        ),
      for (final bike in job.bikes) ...[
        if (reviewOf(bike) case final review?) review,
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
          isOpen: isOpen('history'),
          onToggle: onToggle,
          children: [
            if (isOpen('history')) view.history!(context),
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
              Expanded(child: Text(fact.label, style: jobPageQuiet(context))),
              const SizedBox(width: 12),
              Text(fact.value,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: jobPageFigures)),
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
            // Crece con la letra: el nombre no toca el valor.
            SizedBox(
              width: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: 1.6)
                  .scale(100),
              child: Text(label, style: jobPageQuiet(context)),
            ),
            Expanded(
              child: Text(
                value,
                style: jobPageStrong(context)
                    ?.copyWith(color: warns ? jobPageWarnInk(context) : null),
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
    this.isFlush = false,
  });

  final double inset;
  final String name;
  final String label;
  final String value;
  final bool warns;
  final bool isOpen;
  final ValueChanged<String> onToggle;
  final List<Widget> children;

  /// Lo de adentro pone su propio margen: son filas de borde a borde.
  final bool isFlush;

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
              padding: isFlush
                  ? const EdgeInsets.only(bottom: 6)
                  : EdgeInsets.fromLTRB(inset, 0, inset, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
        ],
      );
}
