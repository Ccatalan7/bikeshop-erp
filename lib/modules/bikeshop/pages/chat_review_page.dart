import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_view_tabs.dart';
import '../services/chat_review_service.dart';
import '../widgets/chat_review_note.dart';

/// Taller › Claude en los chats (20261203010000): lo que Claude registró o
/// propone desde las conversaciones de WhatsApp —el sí escrito a un
/// presupuesto, la entrega acordada, lo que alguien quedó de hacer—, cada
/// cosa con el mensaje que la prueba y su deshacer; el modo en que trabaja
/// (actúa solo, sólo propone, apagado); lo gastado en el mes; y, si dejó de
/// revisar, por qué.
class ChatReviewPage extends StatelessWidget {
  const ChatReviewPage({super.key, this.service});

  /// Costura de pruebas; en la app es el servicio real.
  final ChatReviewService? service;

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      title: 'Claude en los chats',
      child: ChatReviewView(service: service),
    );
  }
}

enum _ReviewTab { all, review, tasks, reverted }

class ChatReviewView extends StatefulWidget {
  const ChatReviewView({super.key, this.service, this.now});

  final ChatReviewService? service;

  /// Costura de pruebas: el reloj con que se arman «hoy» y «ayer».
  final DateTime Function()? now;

  @override
  State<ChatReviewView> createState() => _ChatReviewViewState();
}

class _ChatReviewViewState extends State<ChatReviewView> {
  late final ChatReviewService _service = widget.service ?? ChatReviewService();

  ChatReviewOverview? _overview;
  Object? _loadError;
  bool _savingMode = false;
  final Set<String> _busy = {};
  _ReviewTab _tab = _ReviewTab.all;
  Timer? _refreshTimer;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
    // Claude revisa en segundo plano: la lista se pone al día sola.
    _refreshTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => _load(quiet: true),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => _loadError = null);
    try {
      final overview = await _service.load();
      if (mounted) setState(() => _overview = overview);
    } catch (error) {
      if (mounted && !quiet) setState(() => _loadError = error);
    }
  }

  Future<void> _setMode(ChatReviewMode mode) async {
    final previous = _overview;
    if (previous == null || previous.mode == mode || _savingMode) return;
    setState(() => _savingMode = true);
    try {
      final overview = await _service.setMode(mode);
      if (!mounted) return;
      setState(() => _overview = overview);
      _toast(switch (mode) {
        ChatReviewMode.act =>
          'Claude actúa solo desde la próxima revisión. Todo se puede deshacer.',
        ChatReviewMode.shadow =>
          'Claude sólo propone: nada cambia hasta que alguien lo aplique.',
        ChatReviewMode.off => 'Claude dejó de leer los chats.',
      });
    } catch (error) {
      _toast(ChatReviewService.describeError(error));
    } finally {
      if (mounted) setState(() => _savingMode = false);
    }
  }

  Future<void> _run(ChatReviewItem item, ChatReviewCommand command) async {
    if (_busy.contains(item.id)) return;
    setState(() => _busy.add(item.id));
    try {
      final updated = await _service.command(item.id, command);
      if (!mounted) return;
      setState(() => _overview = _overview?.withItem(updated));
      if (updated.state == ChatReviewState.failed) {
        _toast(updated.applyError ?? 'No se pudo aplicar.');
      } else if (command == ChatReviewCommand.undo) {
        _toast(updated.undoMessage);
      } else if (command == ChatReviewCommand.apply && updated.isNoOp) {
        // Alguien lo hizo en el ERP mientras estaba en la lista.
        _toast(updated.noOpMessage);
      }
    } catch (error) {
      _toast(ChatReviewService.describeError(error));
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  Future<void> _openJob(ChatReviewItem item, {bool addLines = false}) async {
    final jobId = item.jobId;
    if (jobId == null) return;
    await context.push(
      Uri(
        path: '/taller/pegas/$jobId',
        queryParameters:
            addLines ? {'tab': 'products', 'claude': item.id} : null,
      ).toString(),
    );
    // Al volver, lo que se guardó en el trabajo ya cambió la acción.
    if (mounted) unawaited(_load(quiet: true));
  }

  void _openChat(ChatReviewItem item) {
    final conversationId = item.conversationId;
    if (conversationId == null) return;
    context.push(
      Uri(path: '/chat', queryParameters: {'conversation': conversationId})
          .toString(),
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<ChatReviewItem> _itemsFor(_ReviewTab tab, ChatReviewOverview overview) {
    final items = overview.items.where((item) => switch (tab) {
          _ReviewTab.all => item.isApplied || item.needsReview,
          _ReviewTab.review => item.needsReview,
          _ReviewTab.tasks => item.kind == ChatReviewKind.task &&
              (item.isApplied || item.needsReview),
          _ReviewTab.reverted => item.wasReverted,
        });
    return items.toList()..sort((a, b) => b.noticedAt.compareTo(a.noticedAt));
  }

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    if (overview == null) {
      if (_loadError != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: VbNotice(
                title: 'No se pudo leer lo que hizo Claude',
                body: ChatReviewService.describeError(_loadError!),
                tone: VbNoticeTone.danger,
                action: VbButton(
                  label: 'Reintentar',
                  variant: VbButtonVariant.secondary,
                  onPressed: _load,
                ),
              ),
            ),
          ),
        );
      }
      return const Center(child: BrandedLoading());
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final items = _itemsFor(_tab, overview);
    final groups = <DateTime, List<ChatReviewItem>>{};
    for (final item in items) {
      final at = item.noticedAt;
      groups
          .putIfAbsent(DateTime(at.year, at.month, at.day), () => [])
          .add(item);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = constraints.maxWidth >= 700 ? 24.0 : 16.0;
        final wide = constraints.maxWidth >= 760;
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  border: Border(bottom: BorderSide(color: roles.hairline)),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Heading(
                        overview: overview,
                        // En el teléfono el nombre ya está en la barra.
                        showTitle: wide,
                        saving: _savingMode,
                        onModeChanged: overview.canEdit ? _setMode : null,
                      ),
                      const SizedBox(height: 12),
                      if (overview.failure != null &&
                          overview.mode != ChatReviewMode.off)
                        _FailureNotice(
                          failure: overview.failure!,
                          now: _now,
                          wide: wide,
                        )
                      else
                        _StatusLine(overview: overview, now: _now),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: VbViewTabs<_ReviewTab>(
                          value: _tab,
                          onChanged: (tab) => setState(() => _tab = tab),
                          tabs: [
                            VbViewTab(
                              value: _ReviewTab.all,
                              label: 'Todo',
                              count: _itemsFor(_ReviewTab.all, overview).length,
                            ),
                            VbViewTab(
                              value: _ReviewTab.review,
                              label: 'Por revisar',
                              count:
                                  _itemsFor(_ReviewTab.review, overview).length,
                            ),
                            VbViewTab(
                              value: _ReviewTab.tasks,
                              label: 'Tareas',
                              count:
                                  _itemsFor(_ReviewTab.tasks, overview).length,
                            ),
                            VbViewTab(
                              value: _ReviewTab.reverted,
                              label: 'Deshecho',
                              count: _itemsFor(_ReviewTab.reverted, overview)
                                  .length,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 32),
                child: items.isEmpty
                    ? _EmptyState(tab: _tab, mode: overview.mode)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final day in days) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                chatReviewDayHeading(day, today: _now),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: roles.faintForeground,
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: roles.hairline),
                              ),
                              child: Column(
                                children: [
                                  for (final (index, item)
                                      in groups[day]!.indexed) ...[
                                    if (index > 0)
                                      Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: roles.hairline,
                                      ),
                                    _ItemRow(
                                      key: ValueKey('chat-review-${item.id}'),
                                      item: item,
                                      wide: wide,
                                      busy: _busy.contains(item.id),
                                      onOpenJob: item.jobId == null
                                          ? null
                                          : () => _openJob(item),
                                      onOpenChat: item.conversationId == null
                                          ? null
                                          : () => _openChat(item),
                                      onApply: () =>
                                          _run(item, ChatReviewCommand.apply),
                                      onDismiss: () =>
                                          _run(item, ChatReviewCommand.dismiss),
                                      onUndo: () =>
                                          _run(item, ChatReviewCommand.undo),
                                      onAddLines: () =>
                                          _openJob(item, addLines: true),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.overview,
    required this.showTitle,
    required this.saving,
    required this.onModeChanged,
  });

  final ChatReviewOverview overview;
  final bool showTitle;
  final bool saving;
  final ValueChanged<ChatReviewMode>? onModeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showTitle) ...[
                Text(
                  'Claude en los chats',
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                'Lee cada chat de WhatsApp de un cliente cuando se calma, lo '
                'compara con lo que el ERP ya tiene y registra sólo lo que '
                'falta: el sí a un presupuesto, la entrega prometida y lo que '
                'alguien quedó de hacer. Cada cosa lleva el mensaje que la '
                'prueba y se puede deshacer.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: roles.faintForeground, height: 1.5),
              ),
            ],
          ),
        ),
        // Sin ancho propio el control se estira a toda la fila.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: VbSegmented<ChatReviewMode>(
            groupLabel: 'Modo de Claude',
            value: overview.mode,
            onChanged: saving ? null : onModeChanged,
            groupDisabledReason: onModeChanged == null
                ? 'Sólo administración cambia el modo'
                : null,
            options: [
              for (final mode in ChatReviewMode.values)
                VbSegmentedOption(value: mode, label: mode.label),
            ],
          ),
        ),
      ],
    );
  }
}

String _relativeMoment(DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final clock = chatReviewClock(at);
  return switch (today.difference(day).inDays) {
    0 => 'hoy a las $clock',
    1 => 'ayer a las $clock',
    _ => 'el ${at.day.toString().padLeft(2, '0')}-'
        '${at.month.toString().padLeft(2, '0')} a las $clock',
  };
}

const _monthNames = [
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

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.overview, required this.now});

  final ChatReviewOverview overview;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final off = overview.mode == ChatReviewMode.off;
    final paused = !off && !overview.enabled;
    final tone = off
        ? scheme.onSurfaceVariant
        : paused
            ? roles.warning.accent
            : roles.success.accent;
    final label = off
        ? 'Apagado'
        : paused
            ? 'En pausa'
            : 'Revisando';
    // El tope del espacio cuenta todo el ERP, no sólo los chats: se compara
    // eso, y lo de los chats va aparte (2026-12-05).
    final chats = overview.monthChatsCostUsd;
    final spend = chats == null
        ? '${_monthNames[now.month - 1]}: '
            '${chatReviewUsd(overview.monthCostUsd)} de '
            '${chatReviewUsd(overview.monthCapUsd)}'
        : '${_monthNames[now.month - 1]}, todo el ERP: '
            '${chatReviewUsd(overview.monthCostUsd)} de '
            '${chatReviewUsd(overview.monthCapUsd)} (chats: '
            '${chatReviewUsd(chats)})';
    final detail = off
        ? 'Claude no está leyendo los chats. Lo que ya registró sigue aquí.'
        : paused
            ? 'La revisión está detenida en el servidor.'
            : [
                'cada 5 minutos, de 9:00 a 21:00',
                if (overview.lastReviewAt != null)
                  'última revisión ${_relativeMoment(overview.lastReviewAt!, now)}',
                spend,
              ].join(' · ');
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w700, color: tone),
            ),
          ],
        ),
        Text(
          detail,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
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
    final since = _relativeMoment(failure.since, now)
        .replaceFirst('hoy a las', 'las')
        .replaceFirst('ayer a las', 'ayer a las');
    final notice = VbNotice(
      tone: VbNoticeTone.warning,
      title: 'Claude no revisa los chats desde $since: ${failure.cause}',
      body: failure.detail,
      // En una columna angosta la acción va debajo: al lado deja el texto a
      // una palabra por línea.
      action: wide ? link : null,
    );
    if (wide || link == null) return notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [notice, const SizedBox(height: 6), link],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.tab, required this.mode});

  final _ReviewTab tab;
  final ChatReviewMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final (title, body) = switch (tab) {
      _ReviewTab.all => (
          'Todavía no hay nada',
          mode == ChatReviewMode.off
              ? 'Claude está apagado. Al encenderlo, lo que quede acordado en un chat aparece aquí.'
              : 'Cuando un cliente apruebe por escrito, acuerden una entrega o alguien prometa algo en un chat, aparece aquí.',
        ),
      _ReviewTab.review => (
          'Nada por revisar',
          'Lo que Claude no puede decidir solo queda aquí, con «Aplicar» y «Descartar».',
        ),
      _ReviewTab.tasks => (
          'Sin tareas del chat',
          'Las promesas del taller y los adicionales acordados por chat quedan aquí y en la bandeja de tareas.',
        ),
      _ReviewTab.reverted => (
          'Nada deshecho',
          'Lo que alguien deshaga o descarte queda aquí, y Claude no lo vuelve a proponer.',
        ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                body,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: roles.faintForeground, height: 1.5),
                textAlign: TextAlign.center,
              ),
            ],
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
    required this.busy,
    required this.onOpenJob,
    required this.onOpenChat,
    required this.onApply,
    required this.onDismiss,
    required this.onUndo,
    required this.onAddLines,
  });

  final ChatReviewItem item;
  final bool wide;
  final bool busy;
  final VoidCallback? onOpenJob;
  final VoidCallback? onOpenChat;
  final VoidCallback onApply;
  final VoidCallback onDismiss;
  final VoidCallback onUndo;
  final VoidCallback onAddLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final density = wide ? VbDensity.compact : VbDensity.touch;
    final stateColor = switch (item.state) {
      ChatReviewState.applied => item.kind == ChatReviewKind.task
          ? scheme.onSurfaceVariant
          : roles.success.accent,
      ChatReviewState.proposed => roles.warning.accent,
      ChatReviewState.failed => roles.danger.accent,
      _ => scheme.onSurfaceVariant,
    };

    final title = Text(
      item.headline,
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onOpenJob == null)
          title
        else
          Semantics(
            link: true,
            hint: 'Abre el trabajo',
            child: InkWell(
              onTap: onOpenJob,
              borderRadius: BorderRadius.circular(4),
              child: title,
            ),
          ),
        const SizedBox(height: 4),
        Text(
          item.metaLine,
          style:
              theme.textTheme.bodySmall?.copyWith(color: roles.faintForeground),
        ),
        if (item.needsReview && item.reason.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            item.state == ChatReviewState.failed && item.applyError != null
                ? 'No se pudo aplicar: ${item.applyError}'
                : item.reason,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurface, height: 1.45),
          ),
        ],
        // Lo que Claude comprobó en el ERP antes de proponerlo: mientras
        // alguien tenga que decidir o hacer algo con esto.
        if (item.erpCheck != null &&
            (item.needsReview ||
                (item.isApplied &&
                    item.kind == ChatReviewKind.task &&
                    item.taskIsOpen))) ...[
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text: 'En el ERP: ',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: item.erpCheck),
              ],
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ],
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '«${item.quote}»',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontStyle: FontStyle.italic,
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            if (onOpenChat != null)
              Semantics(
                link: true,
                child: InkWell(
                  onTap: onOpenChat,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: wide ? 2 : 12,
                      horizontal: 2,
                    ),
                    child: Text(
                      'Ver en el chat',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );

    final actions = <Widget>[
      if (item.needsReview) ...[
        VbButton(
          label: 'Aplicar',
          density: density,
          busy: busy,
          onPressed: onApply,
        ),
        VbButton(
          label: 'Descartar',
          variant: VbButtonVariant.text,
          density: density,
          onPressed: busy ? null : onDismiss,
        ),
      ] else if (item.isApplied) ...[
        if (item.canAddLines)
          VbButton(
            label: 'Agregar al trabajo',
            density: density,
            onPressed: busy ? null : onAddLines,
          ),
        if (item.canUndo)
          VbButton(
            label: 'Deshacer',
            variant: VbButtonVariant.text,
            density: density,
            busy: busy,
            onPressed: onUndo,
          ),
      ],
    ];
    final trailing = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          item.stateLabel,
          style: theme.textTheme.bodySmall
              ?.copyWith(fontWeight: FontWeight.w700, color: stateColor),
        ),
        ...actions,
      ],
    );
    final icon = SizedBox(
      width: 28,
      height: 28,
      child: Icon(
        chatReviewIcon(item),
        size: 18,
        color: chatReviewIconColor(context, item),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                icon,
                const SizedBox(width: 14),
                Expanded(child: content),
                const SizedBox(width: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: trailing,
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                icon,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      content,
                      const SizedBox(height: 8),
                      trailing,
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
