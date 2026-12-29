import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_view_tabs.dart';
import '../services/chat_review_controller.dart';
import '../services/chat_review_service.dart';
import 'chat_after_hours_lane.dart';
import 'chat_review_parts.dart';
import 'chat_review_row.dart';
import 'claude_acts_section.dart';
import 'job_next_step_runner.dart' show runJobStepByCode;

/// Las dos partes de «Claude en los chats»: lo que registró o propone desde
/// los chats, y lo que responde cuando nadie contestó.
enum ChatReviewSection {
  agreements('Acuerdos'),
  afterHours('Respuestas');

  const ChatReviewSection(this.label);

  final String label;
}

/// Qué parte de la lista se mira.
enum ChatReviewFilter {
  all('Todo', 'Sin registros'),
  review('Por revisar', 'Nada por revisar'),
  alone('Hecho solo', 'Nada hecho solo');

  const ChatReviewFilter(this.label, this.emptyLabel);

  final String label;
  final String emptyLabel;

  bool shows(ChatReviewItem item) => switch (this) {
        ChatReviewFilter.all =>
          item.isApplied || item.needsReview || item.wasReverted,
        ChatReviewFilter.review => item.needsReview,
        ChatReviewFilter.alone => item.isApplied && item.appliedAuto,
      };
}

/// Dónde estaba la persona en la lista. Quien desmonta la vista y la vuelve a
/// montar (la barra derecha, al abrir un chat y volver) le pasa el mismo.
class ChatReviewPlace {
  ChatReviewSection section = ChatReviewSection.agreements;
  ChatReviewFilter filter = ChatReviewFilter.all;

  /// El modo y lo que hace solo, abiertos o cerrados. Nulo hasta que alguien
  /// lo toca: parten cerrados, y si algo volvió a proponer hace poco se ve
  /// sólo eso.
  bool? acts;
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
/// La pestaña «Respuestas» es [ChatAfterHoursLane]: lo que responde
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

  Future<void> _setAct(ClaudeAct act, bool on) async {
    final error = await _reviews.setAct(act.type, on: on);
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

    // Lo que alguien tiene que decidir va primero; lo demás, por día.
    final items = overview.items.where(_place.filter.shows).toList()
      ..sort((a, b) => a.needsReview == b.needsReview
          ? b.noticedAt.compareTo(a.noticedAt)
          : a.needsReview
              ? -1
              : 1);
    final hairline = VinabikeThemeRoles.of(context).hairline;
    final mode = reviews.mode ?? overview.mode;
    final open = _place.acts ?? false;

    return Builder(
      builder: (context) {
        final rows = <Widget>[];
        String? group;
        for (final item in items) {
          final itemGroup = item.needsReview
              ? ChatReviewFilter.review.label
              : chatReviewDayHeading(item.noticedAt, today: _now);
          if (itemGroup != group) {
            group = itemGroup;
            // En su propio filtro, el título lo repetiría.
            if (_place.filter != ChatReviewFilter.review) {
              rows.add(ChatReviewGroup(label: itemGroup, gutter: gutter));
            }
          }
          rows
            ..add(ChatReviewRow(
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
                mode: mode,
                filter: _place.filter,
                now: _now,
                wide: wide,
                gutter: gutter,
                onFilter: (filter) => setState(() => _place.filter = filter),
                isOn: reviews.actOn,
                open: open,
                news: mode != ChatReviewMode.act || _place.acts != null
                    ? const []
                    : claudeActsNews(overview.acts, reviews.actOn, _now),
                onToggle: widget.showsMode
                    ? () => setState(() => _place.acts = !open)
                    : null,
                onMode: overview.canEdit ? _setMode : null,
                onAct: overview.canEdit ? _setAct : null,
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
                      // Ahí mismo ya lo dice su filtro.
                      count: option == ChatReviewSection.agreements &&
                              section != option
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

/// Los filtros y, en la misma línea, cómo trabaja Claude: se cambia rara vez,
/// así que el modo, lo que hace solo y el gasto están un toque más adentro. Si
/// dejó de revisar, eso va primero.
class _Header extends StatelessWidget {
  const _Header({
    required this.overview,
    required this.mode,
    required this.filter,
    required this.now,
    required this.wide,
    required this.gutter,
    required this.onFilter,
    required this.isOn,
    required this.open,
    required this.news,
    required this.onToggle,
    required this.onMode,
    required this.onAct,
  });

  final ChatReviewOverview overview;
  final ChatReviewMode mode;
  final ChatReviewFilter filter;
  final DateTime now;
  final bool wide;
  final double gutter;
  final ValueChanged<ChatReviewFilter> onFilter;
  final bool Function(ClaudeAct act) isOn;
  final bool open;

  /// Lo que volvió a proponer hace poco, mientras nadie abra o cierre el
  /// resto.
  final List<ClaudeAct> news;

  /// Nulo en la barra: se cambia en los ajustes, de donde se llega aquí.
  final VoidCallback? onToggle;

  /// Nulos si la cuenta no puede cambiarlos.
  final ValueChanged<ChatReviewMode>? onMode;
  final void Function(ClaudeAct act, bool on)? onAct;

  bool get _failing => overview.failure != null && mode != ChatReviewMode.off;

  /// Cómo está, en dos palabras, y el color de su punto.
  (String, String?, Color) _state(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    if (mode == ChatReviewMode.off) {
      return (mode.label, null, roles.faintForeground);
    }
    if (!overview.enabled) return ('En pausa', null, roles.warning.accent);
    final look =
        _failing || claudeActsNews(overview.acts, isOn, now).isNotEmpty;
    final tone = look ? roles.warning.accent : roles.success.accent;
    return mode == ChatReviewMode.act && overview.acts.isNotEmpty
        ? ('Hace solo', claudeActsCount(overview.acts, isOn), tone)
        : (mode.label, null, tone);
  }

  @override
  Widget build(BuildContext context) {
    final filters = SingleChildScrollView(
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
    );
    final toggle = onToggle;
    final Widget? line;
    if (toggle == null) {
      line = null;
    } else {
      final (label, detail, dot) = _state(context);
      line = ChatReviewToggle(
        toggleKey: claudeActsToggleKey,
        label: label,
        detail: detail,
        dot: dot,
        open: open,
        onToggle: toggle,
        gutter: wide ? 10 : gutter,
        expand: !wide,
      );
    }
    final panel = line == null
        ? null
        : open
            ? _panel(context)
            : news.isEmpty
                ? null
                : _acts(news);
    return Padding(
      padding: EdgeInsets.only(top: wide ? 10 : 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_failing)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 8),
              child: _FailureNotice(
                failure: overview.failure!,
                now: now,
                wide: wide,
              ),
            ),
          if (wide)
            Row(
              children: [
                Expanded(child: filters),
                if (line != null) line,
                SizedBox(width: gutter - 10),
              ],
            )
          else if (line != null)
            line,
          if (panel != null) panel,
          if (!wide) filters,
        ],
      ),
    );
  }

  Widget _acts(List<ClaudeAct> acts) => ClaudeActsList(
        acts: acts,
        isOn: isOn,
        onChanged: onAct,
        gutter: gutter,
      );

  /// El modo, lo que hace solo y cuánto lleva gastado.
  Widget _panel(BuildContext context) {
    final modes = VbSegmented<ChatReviewMode>(
      groupLabel: 'Modo de Claude',
      value: mode,
      onChanged: onMode,
      groupDisabledReason: onMode == null ? 'Lo cambia administración' : null,
      // De menos a más, como en los ajustes del asistente.
      options: [
        for (final option in ChatReviewMode.values.reversed)
          VbSegmentedOption(value: option, label: option.label),
      ],
    );
    final status = _StatusLine(overview: overview, now: now);
    // Quién dejó así el modo, si no fue quien mira.
    final mark = ChangeMarksScope(
      kind: ChangeKind.setting,
      ids: const ['chat_review_mode'],
      version: overview.mode,
      child: ChangeMark(
        recordId: 'chat_review_mode',
        slot: 'value',
        fieldLabel: 'Modo de Claude',
        valueLabel: (_, value) => ChatReviewMode.fromCode(value).label,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: wide ? 8 : 0, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 8),
            child: wide
                ? Row(
                    children: [
                      SizedBox(width: 380, child: modes),
                      const SizedBox(width: 12),
                      mark,
                      const SizedBox(width: 12),
                      Expanded(child: status),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      modes,
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: status),
                          const SizedBox(width: 12),
                          mark,
                        ],
                      ),
                    ],
                  ),
          ),
          if (mode == ChatReviewMode.act) _acts(overview.acts),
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

/// Cuándo revisó por última vez y lo gastado en el mes.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.overview, required this.now});

  final ChatReviewOverview overview;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // El tope del espacio cuenta todo el ERP, no sólo los chats: se compara
    // eso, y lo de los chats va aparte (2026-12-05).
    final chats = overview.monthChatsCostUsd;
    final reviewed = overview.lastReviewAt;
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        if (reviewed != null)
          Text('Última revisión ${_moment(reviewed, now)}', style: detail),
        Text(
          [
            _monthNames[now.month - 1],
            if (chats != null) 'Chats ${chatReviewUsd(chats)}',
            '${chats == null ? '' : 'ERP '}'
                '${chatReviewUsd(overview.monthCostUsd)}'
                ' de ${chatReviewUsd(overview.monthCapUsd)}',
          ].join(' · '),
          style: detail,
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
