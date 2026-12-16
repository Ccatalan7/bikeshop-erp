import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_view_tabs.dart';
import '../services/chat_review_controller.dart';
import '../services/chat_review_service.dart';
import 'chat_after_hours_lane.dart';
import 'chat_review_note.dart' show chatReviewIcon, chatReviewIconColor;
import 'job_next_step_runner.dart' show runJobStepByCode;

/// Las dos partes de «Claude en los chats»: lo que registró o propone desde
/// los chats, y lo que responde con el taller cerrado.
enum ChatReviewSection {
  agreements('Acuerdos'),
  afterHours('Fuera de horario');

  const ChatReviewSection(this.label);

  final String label;
}

/// Qué parte de la lista se mira.
enum ChatReviewFilter {
  all('Todo', 'Sin registros'),
  review('Por revisar', 'Nada por revisar'),
  tasks('Tareas', 'Sin tareas'),
  reverted('Deshecho', 'Nada deshecho');

  const ChatReviewFilter(this.label, this.emptyLabel);

  final String label;
  final String emptyLabel;

  bool shows(ChatReviewItem item) => switch (this) {
        ChatReviewFilter.all => item.isApplied || item.needsReview,
        ChatReviewFilter.review => item.needsReview,
        ChatReviewFilter.tasks => item.kind == ChatReviewKind.task &&
            (item.isApplied || item.needsReview),
        ChatReviewFilter.reverted => item.wasReverted,
      };
}

/// Dónde estaba la persona en la lista. Quien desmonta la vista y la vuelve a
/// montar (la barra derecha, al abrir un chat y volver) le pasa el mismo.
class ChatReviewPlace {
  ChatReviewSection section = ChatReviewSection.agreements;
  ChatReviewFilter filter = ChatReviewFilter.all;
  double offset = 0;
  final ChatAfterHoursPlace afterHours = ChatAfterHoursPlace();
}

/// Claude en los chats (20261203010000): lo que Claude registró o propone
/// desde las conversaciones de WhatsApp —la aprobación escrita de un
/// presupuesto, la entrega acordada, lo que alguien quedó de hacer—, cada
/// cosa con el mensaje que la prueba y sus acciones; el modo en que trabaja
/// (actúa solo, sólo propone, apagado); lo gastado en el mes; y, si dejó de
/// revisar, por qué.
///
/// La pestaña «Fuera de horario» es [ChatAfterHoursLane]: lo que responde
/// Claude con el taller cerrado (20261211234457).
///
/// Es una sola vista para la pestaña del Asistente IA de la barra derecha y
/// para la página `/taller/claude`: se acomoda al ancho que le den.
class ChatReviewView extends StatefulWidget {
  const ChatReviewView({
    super.key,
    this.place,
    this.openRoute,
    this.showsMode = true,
    this.now,
  });

  final ChatReviewPlace? place;

  /// En la barra el modo se cambia en los ajustes del asistente, de donde se
  /// llega aquí: no va dos veces.
  final bool showsMode;

  /// Cómo se abre un trabajo, y cuándo se volvió de él. La página lo empuja
  /// en su navegador; la barra, que vive fuera de él, lo da.
  final Future<void> Function(String route)? openRoute;

  /// Costura de pruebas: el reloj con que se arman «hoy» y «ayer».
  final DateTime Function()? now;

  @override
  State<ChatReviewView> createState() => _ChatReviewViewState();
}

class _ChatReviewViewState extends State<ChatReviewView> {
  late final ChatReviewPlace _place = widget.place ?? ChatReviewPlace();
  late final ScrollController _scroll =
      ScrollController(initialScrollOffset: _place.offset);
  late final ChatReviewController _reviews =
      context.read<ChatReviewController>();

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _reviews.attach();
    _scroll.addListener(() {
      if (_scroll.hasClients) _place.offset = _scroll.offset;
    });
  }

  @override
  void dispose() {
    _reviews.detach();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _setMode(ChatReviewMode mode) async {
    final error = await _reviews.setMode(mode);
    if (error != null) _toast(error);
  }

  Future<void> _run(ChatReviewItem item, ChatReviewCommand command) async {
    final result = await _reviews.run(item, command);
    final updated = result.item;
    if (result.error != null) {
      _toast(result.error!);
    } else if (updated?.state == ChatReviewState.failed) {
      _toast(updated?.applyError ?? 'No se pudo aplicar.');
    } else if (updated != null && command == ChatReviewCommand.undo) {
      _toast(updated.undoMessage);
    } else if (updated != null &&
        command == ChatReviewCommand.apply &&
        updated.isNoOp) {
      // Alguien lo hizo en el ERP mientras estaba en la lista.
      _toast(updated.noOpMessage);
    }
  }

  Future<void> _openJob(ChatReviewItem item, {bool addLines = false}) async {
    final jobId = item.jobId;
    if (jobId == null) return;
    await _open(Uri(
      path: '/taller/pegas/$jobId',
      queryParameters: addLines ? {'tab': 'products', 'claude': item.id} : null,
    ).toString());
    // Al volver, lo que se guardó en el trabajo ya cambió la acción.
    unawaited(_reviews.refresh(quiet: true));
  }

  Future<Object?> _open(String route) async {
    final open = widget.openRoute;
    if (open == null) return context.push<Object?>(route);
    await open(route);
    return null;
  }

  /// El paso que falta en la tabla: el cuyo botón corre en este momento.
  String? _stepping;

  Future<void> _runStep(ChatReviewItem item, BuildContext anchor) async {
    final jobId = item.jobId;
    final step = item.step;
    if (jobId == null || step == null || _stepping != null) return;
    setState(() => _stepping = item.id);
    try {
      await runJobStepByCode(
        context,
        jobId: jobId,
        jobNumber: item.jobNumber,
        step: step,
        seenStatusCode: item.jobStatus,
        navigate: _open,
        anchorContext: anchor,
        conversationId: item.conversationId,
        onWithoutPlan: () => unawaited(_openJob(item)),
        onChanged: () => unawaited(_reviews.refresh(quiet: true)),
      );
    } finally {
      if (mounted) setState(() => _stepping = null);
    }
  }

  void _openChat(ChatReviewItem item) {
    final conversationId = item.conversationId;
    if (conversationId == null) return;
    context.read<RightToolbarService>().openChat(conversationId);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final gutter = wide ? 24.0 : 16.0;
        final section = _place.section;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionBar(
              section: section,
              wide: wide,
              gutter: gutter,
              onSection: (next) => setState(() => _place.section = next),
            ),
            Expanded(
              child: switch (section) {
                ChatReviewSection.agreements =>
                  _agreements(context, wide: wide, gutter: gutter),
                ChatReviewSection.afterHours => ChatAfterHoursLane(
                    place: _place.afterHours,
                    wide: wide,
                    gutter: gutter,
                    showsMode: widget.showsMode,
                    now: widget.now,
                  ),
              },
            ),
          ],
        );
      },
    );
  }

  Widget _agreements(
    BuildContext context, {
    required bool wide,
    required double gutter,
  }) {
    final reviews = context.watch<ChatReviewController>();
    final overview = reviews.overview;
    if (overview == null) {
      final error = reviews.loadError;
      return Center(
        child: error == null
            ? const BrandedLoading(size: 96)
            : _LoadError(error: error, onRetry: reviews.refresh),
      );
    }

    final items = overview.items.where(_place.filter.shows).toList()
      ..sort((a, b) => b.noticedAt.compareTo(a.noticedAt));
    final hairline = VinabikeThemeRoles.of(context).hairline;

    return Builder(
      builder: (context) {
        final rows = <Widget>[];
        DateTime? day;
        for (final item in items) {
          final at = item.noticedAt;
          final itemDay = DateTime(at.year, at.month, at.day);
          if (itemDay != day) {
            day = itemDay;
            rows.add(_DayHeading(day: itemDay, today: _now, gutter: gutter));
          }
          rows
            ..add(_ItemRow(
              key: ValueKey('chat-review-${item.id}'),
              item: item,
              wide: wide,
              gutter: gutter,
              running: reviews.running(item.id),
              onOpenJob: item.jobId == null ? null : () => _openJob(item),
              onOpenChat:
                  item.conversationId == null ? null : () => _openChat(item),
              onApply: () => _run(item, ChatReviewCommand.apply),
              onDismiss: () => _run(item, ChatReviewCommand.dismiss),
              onUndo: () => _run(item, ChatReviewCommand.undo),
              onAddLines: () => _openJob(item, addLines: true),
              stepping: _stepping == item.id,
              onRunStep: (anchor) => unawaited(_runStep(item, anchor)),
            ))
            ..add(Divider(height: 1, thickness: 1, color: hairline));
        }
        return RefreshIndicator(
          onRefresh: reviews.refresh,
          child: ListView(
            key: const PageStorageKey('chat-review-agreements'),
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _Header(
                overview: overview,
                mode: reviews.mode ?? overview.mode,
                filter: _place.filter,
                now: _now,
                wide: wide,
                gutter: gutter,
                showsMode: widget.showsMode,
                onMode: overview.canEdit ? _setMode : null,
                onFilter: (filter) => setState(() => _place.filter = filter),
              ),
              Divider(height: 1, thickness: 1, color: hairline),
              if (rows.isEmpty) _EmptyState(label: _place.filter.emptyLabel),
              ...rows,
            ],
          ),
        );
      },
    );
  }
}

/// El título, en la página ancha, y las dos pestañas. Quedan fijos: cada
/// pestaña tiene su propia lista.
class _SectionBar extends StatelessWidget {
  const _SectionBar({
    required this.section,
    required this.wide,
    required this.gutter,
    required this.onSection,
  });

  final ChatReviewSection section;
  final bool wide;
  final double gutter;
  final ValueChanged<ChatReviewSection> onSection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pending = context.select<ChatReviewController, int>(
      (reviews) => reviews.pendingCount,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: wide ? 22 : 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 6),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Claude en los chats',
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            // Dos pestañas caben en el teléfono más angosto: sin desplazar.
            Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: VbViewTabs<ChatReviewSection>(
                value: section,
                onChanged: onSection,
                tabs: [
                  for (final option in ChatReviewSection.values)
                    VbViewTab(
                      value: option,
                      label: option.label,
                      count: option == ChatReviewSection.agreements
                          ? pending
                          : null,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final detail = ChatReviewService.describeError(error);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VbNotice(
              title: 'No se pudo leer la lista',
              body: detail == ChatReviewService.genericError ? null : detail,
              tone: VbNoticeTone.danger,
            ),
            const SizedBox(height: 10),
            VbButton(
              label: 'Reintentar',
              variant: VbButtonVariant.secondary,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// El modo, el estado de la revisión y los filtros.
class _Header extends StatelessWidget {
  const _Header({
    required this.overview,
    required this.mode,
    required this.filter,
    required this.now,
    required this.wide,
    required this.gutter,
    required this.showsMode,
    required this.onMode,
    required this.onFilter,
  });

  final ChatReviewOverview overview;
  final ChatReviewMode mode;
  final ChatReviewFilter filter;
  final DateTime now;
  final bool wide;
  final double gutter;
  final bool showsMode;

  /// Nulo si la cuenta no puede cambiar el modo.
  final ValueChanged<ChatReviewMode>? onMode;
  final ValueChanged<ChatReviewFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final modes = VbSegmented<ChatReviewMode>(
      groupLabel: 'Modo de Claude',
      value: mode,
      onChanged: onMode,
      groupDisabledReason: onMode == null ? 'Lo cambia administración' : null,
      options: [
        for (final option in ChatReviewMode.values)
          VbSegmentedOption(value: option, label: option.label),
      ],
    );
    final status = overview.failure != null && mode != ChatReviewMode.off
        ? _FailureNotice(failure: overview.failure!, now: now, wide: wide)
        : _StatusLine(overview: overview, mode: mode, now: now);
    return Padding(
      padding: EdgeInsets.only(top: wide ? 18 : 14, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!showsMode)
                  status
                else if (wide)
                  Row(
                    children: [
                      Expanded(child: status),
                      const SizedBox(width: 24),
                      SizedBox(width: 380, child: modes),
                    ],
                  )
                else ...[
                  modes,
                  const SizedBox(height: 12),
                  status,
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // El texto queda en el margen; el fondo del elegido, por fuera.
            padding: EdgeInsets.symmetric(horizontal: gutter - 9),
            child: VbViewTabs<ChatReviewFilter>(
              style: VbViewTabsStyle.filter,
              value: filter,
              onChanged: onFilter,
              tabs: [
                for (final option in ChatReviewFilter.values)
                  VbViewTab(
                    value: option,
                    label: option.label,
                    count: overview.items.where(option.shows).length,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _moment(DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  return switch (today.difference(day).inDays) {
    0 => 'hoy ${chatReviewClock(at)}',
    1 => 'ayer ${chatReviewClock(at)}',
    _ => chatReviewStamp(at),
  };
}

const _monthNames = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];

/// Si Claude está revisando, cuándo fue la última vez y lo gastado en el mes.
class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.overview,
    required this.mode,
    required this.now,
  });

  final ChatReviewOverview overview;
  final ChatReviewMode mode;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final (label, tone) = mode == ChatReviewMode.off
        ? ('Apagado', scheme.onSurfaceVariant)
        : overview.enabled
            ? ('Revisando', roles.success.accent)
            : ('En pausa', roles.warning.accent);
    // El tope del espacio cuenta todo el ERP, no sólo los chats: se compara
    // eso, y lo de los chats va aparte (2026-12-05).
    final chats = overview.monthChatsCostUsd;
    final spend = [
      _monthNames[now.month - 1],
      if (chats != null) 'Chats ${chatReviewUsd(chats)}',
      '${chats == null ? '' : 'ERP '}${chatReviewUsd(overview.monthCostUsd)}'
          ' de ${chatReviewUsd(overview.monthCapUsd)}',
    ].join(' · ');
    final reviewed = overview.lastReviewAt;
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _State(label: label, dot: tone, color: scheme.onSurface),
        if (reviewed != null)
          Text('Última revisión ${_moment(reviewed, now)}', style: detail),
        Text(spend, style: detail),
      ],
    );
  }
}

/// Un punto del color del estado y su nombre.
class _State extends StatelessWidget {
  const _State({required this.label, required this.dot, required this.color});

  final String label;
  final Color dot;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
        ),
      ],
    );
  }
}

class _FailureNotice extends StatelessWidget {
  const _FailureNotice({
    required this.failure,
    required this.now,
    required this.wide,
  });

  final ChatReviewFailure failure;
  final DateTime now;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final url = failure.consoleUrl;
    final link = url == null
        ? null
        : VbButton(
            label: 'Abrir la Consola de Claude',
            variant: VbButtonVariant.text,
            icon: Icons.open_in_new,
            onPressed: () => unawaited(
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            ),
          );
    final notice = VbNotice(
      tone: VbNoticeTone.warning,
      title: '${failure.cause} · sin revisar desde '
          '${_moment(failure.since, now)}',
      body: failure.detail,
      // En una columna angosta la acción va debajo: al lado deja el texto a
      // una palabra por línea.
      action: wide ? link : null,
    );
    if (wide || link == null) return notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        notice,
        const SizedBox(height: 6),
        Align(alignment: Alignment.centerLeft, child: link),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Text(
        label,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _DayHeading extends StatelessWidget {
  const _DayHeading({
    required this.day,
    required this.today,
    required this.gutter,
  });

  final DateTime day;
  final DateTime today;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 4),
      child: Semantics(
        header: true,
        child: Text(
          chatReviewDayHeading(day, today: today),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.wide,
    required this.gutter,
    required this.running,
    required this.onOpenJob,
    required this.onOpenChat,
    required this.onApply,
    required this.onDismiss,
    required this.onUndo,
    required this.onAddLines,
    required this.onRunStep,
    this.stepping = false,
  });

  final ChatReviewItem item;
  final bool wide;
  final double gutter;

  /// El comando que va en camino: sus botones quedan quietos.
  final ChatReviewCommand? running;
  final VoidCallback? onOpenJob;
  final VoidCallback? onOpenChat;
  final VoidCallback onApply;
  final VoidCallback onDismiss;
  final VoidCallback onUndo;
  final VoidCallback onAddLines;
  final ValueChanged<BuildContext> onRunStep;

  /// Su paso se está marcando en la tabla.
  final bool stepping;

  Widget _action(
    BuildContext context,
    String label,
    VoidCallback onPressed, {
    ChatReviewCommand? command,
    VbButtonVariant variant = VbButtonVariant.primary,
  }) =>
      VbButton(
        label: label,
        variant: variant,
        density: VbDensity.resolve(context),
        busy: command != null && running == command,
        onPressed: running == null ? onPressed : null,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final dot = switch (item.state) {
      ChatReviewState.applied => item.kind == ChatReviewKind.task
          ? scheme.onSurfaceVariant
          : roles.success.accent,
      ChatReviewState.proposed => roles.warning.accent,
      ChatReviewState.failed => roles.danger.accent,
      _ => scheme.onSurfaceVariant,
    };

    // El título es un enlace: en pantalla táctil llega a los 48 de alto.
    final reach = VbDensity.resolve(context).isTouch ? 4.0 : 0.0;
    final heading = Padding(
      padding: EdgeInsets.symmetric(vertical: reach),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.headline,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            item.metaLine,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onOpenJob == null)
          heading
        else
          Semantics(
            link: true,
            hint: 'Abre el trabajo',
            child: InkWell(
              onTap: onOpenJob,
              borderRadius: BorderRadius.circular(6),
              child: heading,
            ),
          ),
        SizedBox(height: 9 - reach),
        _Quote(item: item, onTap: onOpenChat),
        _Why(item: item),
      ],
    );

    final state = _State(
      label: item.stateLabel,
      dot: dot,
      color: item.needsReview ? scheme.onSurface : scheme.onSurfaceVariant,
    );
    final dismiss = _action(context, 'Descartar', onDismiss,
        command: ChatReviewCommand.dismiss, variant: VbButtonVariant.text);
    final undo = _action(context, 'Deshacer', onUndo,
        command: ChatReviewCommand.undo, variant: VbButtonVariant.text);
    final addLines = _action(context, item.linesActionLabel, onAddLines);
    // Un adicional se acepta guardando sus líneas, y un paso, marcándolo en la
    // tabla: no hay un «Aplicar» aparte.
    final apply = item.canAddLines
        ? addLines
        : item.canRunStep
            ? Builder(
                builder: (anchor) => VbButton(
                  label: item.step!.label,
                  density: VbDensity.resolve(context),
                  busy: stepping,
                  onPressed: running == null && !stepping
                      ? () => onRunStep(anchor)
                      : null,
                ),
              )
            : _action(context, 'Aplicar', onApply,
                command: ChatReviewCommand.apply);
    final canUndo = item.isApplied && item.canUndo;
    final canAddLines = item.isApplied && item.canAddLines;

    final icon = Padding(
      padding: EdgeInsets.only(top: 1 + reach),
      child: Icon(
        chatReviewIcon(item),
        size: 18,
        color: chatReviewIconColor(context, item),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 12 - reach, gutter, 12 - reach),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          icon,
          const SizedBox(width: 12),
          Expanded(
            child: wide
                ? content
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      content,
                      const SizedBox(height: 6),
                      // El estado a la izquierda y lo que se puede hacer a la
                      // derecha; un adicional, con sus dos botones debajo.
                      if (item.needsReview)
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            state,
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [dismiss, apply],
                            ),
                          ],
                        )
                      else if (canAddLines) ...[
                        state,
                        const SizedBox(height: 6),
                        Wrap(children: [addLines, if (canUndo) undo]),
                      ] else
                        Row(
                          children: [
                            Expanded(child: state),
                            if (canUndo) undo,
                          ],
                        ),
                    ],
                  ),
          ),
          if (wide) ...[
            const SizedBox(width: 24),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  state,
                  if (item.needsReview) ...[dismiss, apply],
                  if (canUndo) undo,
                  if (canAddLines) addLines,
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// El mensaje que prueba la acción, como se ve en el chat; al tocarlo se abre
/// la conversación.
class _Quote extends StatelessWidget {
  const _Quote({required this.item, required this.onTap});

  final ChatReviewItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const shape = BorderRadius.only(
      topLeft: Radius.circular(12),
      topRight: Radius.circular(12),
      bottomRight: Radius.circular(12),
      bottomLeft: Radius.circular(4),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Material(
        color: theme.brightness == Brightness.dark
            ? scheme.surfaceContainerHighest
            : scheme.surfaceContainer,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (item.quote.isNotEmpty) ...[
                    Text(
                      item.quote,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurface, height: 1.4),
                    ),
                    const SizedBox(height: 4),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.messageMoment,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (onTap != null)
                        Text(
                          'Ver en el chat',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Por qué Claude lo propone y lo que comprobó en el ERP, mientras alguien
/// tenga que decidir o hacer algo. Entero se lee con un toque.
class _Why extends StatefulWidget {
  const _Why({required this.item});

  final ChatReviewItem item;

  @override
  State<_Why> createState() => _WhyState();
}

class _WhyState extends State<_Why> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final openTask =
        item.isApplied && item.kind == ChatReviewKind.task && item.taskIsOpen;
    final erp = item.needsReview || openTask ? item.erpCheck : null;
    final String? reason = !item.needsReview
        ? null
        : item.state == ChatReviewState.failed && item.applyError != null
            ? 'No se pudo aplicar: ${item.applyError}'
            : item.reason.isEmpty
                ? null
                : item.reason;
    if (reason == null && erp == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = TextSpan(
      style: theme.textTheme.bodySmall
          ?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
      children: [
        if (reason != null) TextSpan(text: '$reason${erp == null ? '' : '\n'}'),
        if (erp != null) ...[
          const TextSpan(
            text: 'En el ERP: ',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: erp),
        ],
      ],
    );
    final lines = item.needsReview ? 3 : 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: text,
          maxLines: lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth - 24);
        final folds = painter.didExceedMaxLines;
        painter.dispose();
        final touch = VbDensity.resolve(context).isTouch;
        final body = Container(
          constraints: BoxConstraints(minHeight: folds && touch ? 48 : 0),
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: lines == 1 && !_open
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text.rich(
                  text,
                  maxLines: folds && !_open ? lines : null,
                  overflow: folds && !_open ? TextOverflow.ellipsis : null,
                ),
              ),
              SizedBox(
                width: 24,
                child: folds
                    ? Icon(
                        _open ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      )
                    : null,
              ),
            ],
          ),
        );
        return Padding(
          padding: const EdgeInsets.only(top: 5),
          child: !folds
              ? body
              : Semantics(
                  button: true,
                  expanded: _open,
                  child: InkWell(
                    onTap: () => setState(() => _open = !_open),
                    borderRadius: BorderRadius.circular(6),
                    child: body,
                  ),
                ),
        );
      },
    );
  }
}
