import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_view_tabs.dart';
import '../../messaging/utils/conversation_channel_presentation.dart';
import '../services/chat_after_hours_controller.dart';
import '../services/chat_after_hours_service.dart';
import '../services/chat_review_service.dart'
    show
        ChatReviewService,
        chatReviewClock,
        chatReviewDayHeading,
        chatReviewMoney,
        chatReviewUsd;

/// Qué parte de «Respuestas» se mira.
enum ChatAfterHoursFilter {
  answered('Contestados', 'Nada contestado'),
  unanswered('Sin contestar', 'Nada sin contestar'),
  all('Todo', 'Sin chats que responder');

  const ChatAfterHoursFilter(this.label, this.emptyLabel);

  final String label;
  final String emptyLabel;

  bool shows(ChatAfterHoursReply item) => switch (this) {
        ChatAfterHoursFilter.all => true,
        ChatAfterHoursFilter.answered => item.answered,
        ChatAfterHoursFilter.unanswered => item.unanswered,
      };
}

/// Dónde estaba la persona en «Respuestas».
class ChatAfterHoursPlace {
  /// Parte en lo que contestó: de día, dos de cada tres no necesitaban nada.
  ChatAfterHoursFilter filter = ChatAfterHoursFilter.answered;
  double offset = 0;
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

/// Claude en los chats › Respuestas (20261211234457, 20261223280000): lo que
/// Claude respondió —o habría respondido— a los chats de WhatsApp e Instagram
/// que nadie contestó, con el taller cerrado o abierto; el mensaje del
/// cliente, por qué respondió así y lo que costó; un modo para cada caso y si
/// el taller está abierto ahora.
class ChatAfterHoursLane extends StatefulWidget {
  const ChatAfterHoursLane({
    super.key,
    required this.place,
    required this.wide,
    required this.gutter,
    this.showsMode = true,
    this.now,
  });

  final ChatAfterHoursPlace place;
  final bool wide;
  final double gutter;

  /// Si se cambia aquí cómo responde, o ya se hace en los ajustes.
  final bool showsMode;

  /// Costura de pruebas: el reloj con que se arman «hoy» y «mañana».
  final DateTime Function()? now;

  @override
  State<ChatAfterHoursLane> createState() => _ChatAfterHoursLaneState();
}

class _ChatAfterHoursLaneState extends State<ChatAfterHoursLane> {
  late final ChatAfterHoursController _replies =
      context.read<ChatAfterHoursController>();
  late final ScrollController _scroll =
      ScrollController(initialScrollOffset: widget.place.offset);

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _replies.attach();
    _scroll.addListener(() {
      if (_scroll.hasClients) widget.place.offset = _scroll.offset;
    });
  }

  @override
  void dispose() {
    _replies.detach();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _set(Future<String?> change) async {
    final error = await change;
    if (error != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  void _openChat(ChatAfterHoursReply item) =>
      context.read<RightToolbarService>().openChat(item.conversationId);

  @override
  Widget build(BuildContext context) {
    final replies = context.watch<ChatAfterHoursController>();
    final overview = replies.overview;
    if (overview == null) {
      final error = replies.loadError;
      return Center(
        child: error == null
            ? const BrandedLoading(size: 96)
            : _LoadError(error: error, onRetry: replies.refresh),
      );
    }

    final place = widget.place;
    final wide = widget.wide;
    final gutter = widget.gutter;
    final hairline = VinabikeThemeRoles.of(context).hairline;
    final items = overview.items.where(place.filter.shows).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final rows = <Widget>[];
    DateTime? day;
    for (final item in items) {
      final at = item.at;
      final itemDay = DateTime(at.year, at.month, at.day);
      if (itemDay != day) {
        day = itemDay;
        rows.add(_DayHeading(day: itemDay, today: _now, gutter: gutter));
      }
      rows
        ..add(_ReplyRow(
          key: ValueKey('after-hours-${item.id}'),
          item: item,
          wide: wide,
          gutter: gutter,
          onOpenChat: () => _openChat(item),
        ))
        ..add(Divider(height: 1, thickness: 1, color: hairline));
    }

    return RefreshIndicator(
      onRefresh: replies.refresh,
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _Header(
            overview: overview,
            mode: replies.mode ?? overview.mode,
            coverMode: replies.coverMode ?? overview.coverMode,
            filter: place.filter,
            now: _now,
            wide: wide,
            gutter: gutter,
            showsMode: widget.showsMode,
            onMode: overview.canEdit && !replies.savingMode
                ? (mode) => _set(_replies.setMode(mode))
                : null,
            onCoverMode: overview.canEdit && !replies.savingMode
                ? (mode) => _set(_replies.setCoverMode(mode))
                : null,
            onFilter: (filter) => setState(() => place.filter = filter),
          ),
          Divider(height: 1, thickness: 1, color: hairline),
          if (rows.isEmpty) _EmptyState(label: place.filter.emptyLabel),
          ...rows,
        ],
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
    final detail = ChatAfterHoursService.describeError(error);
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

/// Si el taller está abierto, lo gastado en el mes, los dos modos y los
/// filtros.
class _Header extends StatelessWidget {
  const _Header({
    required this.overview,
    required this.mode,
    required this.coverMode,
    required this.filter,
    required this.now,
    required this.wide,
    required this.gutter,
    required this.showsMode,
    required this.onMode,
    required this.onCoverMode,
    required this.onFilter,
  });

  final ChatAfterHoursOverview overview;
  final ChatAfterHoursMode mode;
  final ChatAfterHoursMode coverMode;
  final ChatAfterHoursFilter filter;
  final DateTime now;
  final bool wide;
  final double gutter;
  final bool showsMode;

  /// Nulo si la cuenta no puede cambiar el modo, o mientras se guarda.
  final ValueChanged<ChatAfterHoursMode>? onMode;
  final ValueChanged<ChatAfterHoursMode>? onCoverMode;
  final ValueChanged<ChatAfterHoursFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final status = _StatusLine(
      overview: overview,
      on: mode != ChatAfterHoursMode.off || coverMode != ChatAfterHoursMode.off,
      now: now,
    );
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
                status,
                if (showsMode) ...[
                  const SizedBox(height: 12),
                  _Modes(
                    overview: overview,
                    mode: mode,
                    coverMode: coverMode,
                    wide: wide,
                    onMode: onMode,
                    onCoverMode: onCoverMode,
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: showsMode ? 14 : 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // El texto queda en el margen; el fondo del elegido, por fuera.
            padding: EdgeInsets.symmetric(horizontal: gutter - 9),
            child: VbViewTabs<ChatAfterHoursFilter>(
              style: VbViewTabsStyle.filter,
              value: filter,
              onChanged: onFilter,
              tabs: [
                for (final option in ChatAfterHoursFilter.values)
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

/// Cuándo responde Claude: con el taller cerrado y con el taller abierto, cada
/// uno con su modo.
class _Modes extends StatelessWidget {
  const _Modes({
    required this.overview,
    required this.mode,
    required this.coverMode,
    required this.wide,
    required this.onMode,
    required this.onCoverMode,
  });

  final ChatAfterHoursOverview overview;
  final ChatAfterHoursMode mode;
  final ChatAfterHoursMode coverMode;
  final bool wide;
  final ValueChanged<ChatAfterHoursMode>? onMode;
  final ValueChanged<ChatAfterHoursMode>? onCoverMode;

  @override
  Widget build(BuildContext context) {
    final hairline = VinabikeThemeRoles.of(context).hairline;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: hairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          _row(
            context,
            icon: Icons.nightlight_outlined,
            title: 'Taller cerrado',
            detail: 'A los ${overview.quietMinutes} min',
            value: mode,
            onChanged: onMode,
          ),
          Divider(height: 1, thickness: 1, color: hairline),
          _row(
            context,
            icon: Icons.storefront_outlined,
            title: 'Taller abierto, nadie contesta',
            detail: 'Instagram ${overview.waitInstagramMinutes} min · '
                'WhatsApp ${overview.waitWhatsappMinutes} min',
            value: coverMode,
            onChanged: onCoverMode,
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String detail,
    required ChatAfterHoursMode value,
    required ValueChanged<ChatAfterHoursMode>? onChanged,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = Row(
      children: [
        Icon(icon, size: 19, color: scheme.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final modes = VbSegmented<ChatAfterHoursMode>(
      groupLabel: 'Respuestas · $title',
      value: value,
      onChanged: onChanged,
      groupDisabledReason: overview.canEdit ? null : 'Lo cambia administración',
      options: [
        for (final option in ChatAfterHoursMode.values)
          VbSegmentedOption(value: option, label: option.label),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 11, 11),
      child: wide
          ? Row(
              children: [
                Expanded(child: name),
                const SizedBox(width: 24),
                SizedBox(width: 360, child: modes),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [name, const SizedBox(height: 10), modes],
            ),
    );
  }
}

/// Si el taller está cerrado y cuándo abre, y lo gastado en el mes.
class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.overview,
    required this.on,
    required this.now,
  });

  final ChatAfterHoursOverview overview;

  /// Alguno de los dos modos está prendido.
  final bool on;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final opensAt = overview.opensAt;
    final (label, tone) = !overview.hasHours
        ? ('Sin horario en el ERP', roles.danger.accent)
        : on && !overview.enabled
            ? ('En pausa', roles.warning.accent)
            : overview.openNow
                ? ('Abierto', roles.success.accent)
                : opensAt == null
                    ? ('Cerrado', roles.warning.accent)
                    : (
                        'Cerrado · abre ${chatAfterHoursOpening(opensAt, now: now)}',
                        roles.warning.accent,
                      );
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _Dot(label: label, dot: tone, color: scheme.onSurface),
        Text(
          '${_monthNames[now.month - 1]} ${chatReviewUsd(overview.monthCostUsd)}',
          style: detail,
        ),
      ],
    );
  }
}

/// Un punto del color del estado y su nombre.
class _Dot extends StatelessWidget {
  const _Dot({required this.label, required this.dot, required this.color});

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

/// El canal de la conversación, como en la bandeja.
class _ChannelBadge extends StatelessWidget {
  const _ChannelBadge({required this.channel});

  final ChatAfterHoursChannel channel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: channel.label,
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: ExcludeSemantics(
          child: Icon(
            ConversationChannelPresentation.platformIconForChannel(
              channel.code,
            ),
            size: 17,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// En qué quedó: un punto del color del estado y su nombre, en una pastilla.
class _StatePill extends StatelessWidget {
  const _StatePill({required this.item});

  final ChatAfterHoursReply item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final dot = switch (item.state) {
      ChatAfterHoursState.drafted ||
      ChatAfterHoursState.sent =>
        roles.success.accent,
      ChatAfterHoursState.failed => roles.danger.accent,
      ChatAfterHoursState.skipped when item.blocked => roles.warning.accent,
      _ => scheme.onSurfaceVariant,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? scheme.surfaceContainerHighest
            : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              item.stateLabel,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyRow extends StatelessWidget {
  const _ReplyRow({
    super.key,
    required this.item,
    required this.wide,
    required this.gutter,
    required this.onOpenChat,
  });

  final ChatAfterHoursReply item;
  final bool wide;
  final double gutter;
  final VoidCallback onOpenChat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final contact = item.contact ?? item.channel.label;
    final name = Text(
      contact,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w800,
        color: scheme.onSurface,
      ),
    );
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final cost = item.costUsd;
    final costText = cost == null || cost <= 0
        ? null
        : Text(chatAfterHoursReplyUsd(cost), style: detail);
    final waited = item.waitedLabel;
    final owes =
        item.answered && item.owes ? Text('Queda en Hoy', style: detail) : null;
    final open = VbButton(
      label: 'Abrir chat',
      icon: Icons.chat_bubble_outline,
      variant: VbButtonVariant.text,
      density: VbDensity.resolve(context),
      semanticLabel: 'Abrir el chat de $contact',
      onPressed: onOpenChat,
    );
    final conversation = _Conversation(item: item, wide: wide);

    if (wide) {
      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 210,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ChannelBadge(channel: item.channel),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        name,
                        const SizedBox(height: 2),
                        Text(item.channel.label, style: detail),
                        const SizedBox(height: 6),
                        Text(
                          item.clock,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (waited != null) ...[
                          const SizedBox(height: 2),
                          Text(waited, style: detail),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(child: conversation),
            const SizedBox(width: 24),
            SizedBox(
              width: 210,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _StatePill(item: item),
                  if (owes != null) ...[const SizedBox(height: 8), owes],
                  if (costText != null) ...[
                    const SizedBox(height: 8),
                    costText,
                  ],
                  const SizedBox(height: 4),
                  open,
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ChannelBadge(channel: item.channel),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    name,
                    const SizedBox(height: 2),
                    Text('${item.channel.label} · ${item.clock}',
                        style: detail),
                    if (waited != null) Text(waited, style: detail),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(child: _StatePill(item: item)),
            ],
          ),
          const SizedBox(height: 10),
          conversation,
          const SizedBox(height: 4),
          Row(
            children: [
              if (costText != null) costText,
              if (costText != null && owes != null) const SizedBox(width: 12),
              if (owes != null) owes,
              const Spacer(),
              open,
            ],
          ),
        ],
      ),
    );
  }
}

/// Lo que escribió el cliente, lo que respondió Claude y por qué.
class _Conversation extends StatelessWidget {
  const _Conversation({required this.item, required this.wide});

  final ChatAfterHoursReply item;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final reply = item.shownReply;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final message in item.customerMessages) ...[
          _CustomerBubble(message: message),
          const SizedBox(height: 6),
        ],
        if (reply != null) ...[
          Padding(
            padding: EdgeInsets.only(left: wide ? 56 : 40, top: 2),
            child: _ClaudeBubble(item: item, text: reply),
          ),
          const SizedBox(height: 8),
        ],
        _Why(item: item),
      ],
    );
  }
}

class _CustomerBubble extends StatelessWidget {
  const _CustomerBubble({required this.message});

  final ChatAfterHoursMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final at = message.at;
    final body = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      height: 1.4,
      fontStyle: message.isMedia ? FontStyle.italic : null,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: theme.brightness == Brightness.dark
              ? scheme.surfaceContainerHighest
              : scheme.surfaceContainer,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(12),
            topRight: Radius.circular(12),
            bottomRight: Radius.circular(12),
            bottomLeft: Radius.circular(4),
          ),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              if (message.isMedia)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      message.kind == 'foto'
                          ? Icons.image_outlined
                          : message.kind == 'audio'
                              ? Icons.mic_none
                              : Icons.attach_file,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              TextSpan(text: message.display, style: body),
              if (at != null)
                TextSpan(
                  text: '   ${chatReviewClock(at)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// La respuesta de Claude, del color de lo que sale del taller.
class _ClaudeBubble extends StatelessWidget {
  const _ClaudeBubble({required this.item, required this.text});

  final ChatAfterHoursReply item;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final tone = item.blocked ? roles.warning : roles.success;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(
          color: tone.container,
          border: Border.all(color: tone.border),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(12),
            topRight: Radius.circular(12),
            bottomLeft: Radius.circular(12),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 13, color: tone.onContainer),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    item.replyCaption.toUpperCase(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: tone.onContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            SelectableText(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (item.products.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final product in item.products)
                _ProductLine(product: product, tone: tone),
            ],
          ],
        ),
      ),
    );
  }
}

/// Un producto del catálogo que nombró la respuesta, con su precio y stock tal
/// como los leyó Claude.
class _ProductLine extends StatelessWidget {
  const _ProductLine({required this.product, required this.tone});

  final ChatAfterHoursProduct product;
  final VinabikeSemanticTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall;
    final price = product.price;
    final stock = product.inStock;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tone.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: small?.copyWith(color: scheme.onSurface),
            ),
          ),
          if (price != null) ...[
            const SizedBox(width: 12),
            Text(
              chatReviewMoney(price),
              style: small?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (stock != null) ...[
            const SizedBox(width: 10),
            Text(
              stock ? 'Con stock' : 'Sin stock',
              style: small?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo que preguntaban y por qué Claude respondió así, o por qué no.
class _Why extends StatelessWidget {
  const _Why({required this.item});

  final ChatAfterHoursReply item;

  @override
  Widget build(BuildContext context) {
    final reason = item.reason;
    final tag = item.answered ? item.kindLabel : null;
    if (reason == null && tag == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tag != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: roles.hairline),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              tag.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
        if (reason != null)
          Expanded(
            child: Text(
              reason,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
      ],
    );
  }
}
