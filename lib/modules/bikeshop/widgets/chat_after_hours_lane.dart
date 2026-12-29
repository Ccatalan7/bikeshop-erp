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
import 'chat_review_parts.dart';

/// Qué parte de «Respuestas» se mira.
enum ChatAfterHoursFilter {
  /// Lo que le llegó al cliente.
  sent('Enviados', 'Nada enviado'),

  /// Lo que habría mandado: no salió.
  proposed('Propuestos', 'Nada propuesto'),
  all('Todo', 'Sin chats que responder');

  const ChatAfterHoursFilter(this.label, this.emptyLabel);

  final String label;
  final String emptyLabel;

  bool shows(ChatAfterHoursReply item) => switch (this) {
        ChatAfterHoursFilter.all => true,
        ChatAfterHoursFilter.sent => item.sent,
        ChatAfterHoursFilter.proposed => item.proposed,
      };

  /// En cuál se abre: lo enviado, o lo primero que tenga algo.
  static ChatAfterHoursFilter opening(List<ChatAfterHoursReply> items) =>
      values.firstWhere(
        (filter) => items.any(filter.shows),
        orElse: () => ChatAfterHoursFilter.sent,
      );
}

/// Dónde estaba la persona en «Respuestas».
class ChatAfterHoursPlace {
  /// Nulo mientras nadie elige.
  ChatAfterHoursFilter? filter;

  /// Cuándo responde, abierto o cerrado.
  bool open = false;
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
    final filter = place.filter ?? ChatAfterHoursFilter.opening(overview.items);
    final items = overview.items.where(filter.shows).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final rows = <Widget>[];
    DateTime? day;
    for (final item in items) {
      final at = item.at;
      final itemDay = DateTime(at.year, at.month, at.day);
      if (itemDay != day) {
        day = itemDay;
        rows.add(ChatReviewGroup(
          label: chatReviewDayHeading(itemDay, today: _now),
          gutter: gutter,
        ));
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
            filter: filter,
            now: _now,
            wide: wide,
            gutter: gutter,
            open: place.open,
            onToggle: widget.showsMode
                ? () => setState(() => place.open = !place.open)
                : null,
            onMode: overview.canEdit && !replies.savingMode
                ? (mode) => _set(_replies.setMode(mode))
                : null,
            onCoverMode: overview.canEdit && !replies.savingMode
                ? (mode) => _set(_replies.setCoverMode(mode))
                : null,
            onFilter: (filter) => setState(() => place.filter = filter),
          ),
          Divider(height: 1, thickness: 1, color: hairline),
          if (rows.isEmpty) _EmptyState(label: filter.emptyLabel),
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

/// La línea que abre los dos modos.
const chatAfterHoursToggleKey = ValueKey<String>('after-hours-toggle');

/// Los filtros y, en la misma línea, cuándo responde Claude: se cambia rara
/// vez, así que los dos modos, el horario y el gasto están un toque más
/// adentro. Lo que le impide responder se dice siempre.
class _Header extends StatelessWidget {
  const _Header({
    required this.overview,
    required this.mode,
    required this.coverMode,
    required this.filter,
    required this.now,
    required this.wide,
    required this.gutter,
    required this.open,
    required this.onToggle,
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
  final bool open;

  /// Nulo en la barra: se cambia en los ajustes, de donde se llega aquí.
  final VoidCallback? onToggle;

  /// Nulo si la cuenta no puede cambiar el modo, o mientras se guarda.
  final ValueChanged<ChatAfterHoursMode>? onMode;
  final ValueChanged<ChatAfterHoursMode>? onCoverMode;
  final ValueChanged<ChatAfterHoursFilter> onFilter;

  /// Qué hace con el taller cerrado y con el taller abierto, o por qué no
  /// puede.
  (String, Color) _state(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    if (!overview.hasHours) {
      return ('Sin horario en el ERP', roles.danger.accent);
    }
    const off = ChatAfterHoursMode.off;
    if (mode == off && coverMode == off) {
      return (off.label, roles.faintForeground);
    }
    if (!overview.enabled) return ('En pausa', roles.warning.accent);
    return (
      'Cerrado: ${mode.label.toLowerCase()} · '
          'Abierto: ${coverMode.label.toLowerCase()}',
      roles.success.accent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final filters = SingleChildScrollView(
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
    );
    final (label, dot) = _state(context);
    final stopped = !overview.hasHours ||
        (!overview.enabled && label != ChatAfterHoursMode.off.label);
    final line = onToggle == null && !stopped
        ? null
        : ChatReviewToggle(
            toggleKey: chatAfterHoursToggleKey,
            label: label,
            dot: dot,
            open: open,
            onToggle: onToggle,
            gutter: wide ? 10 : gutter,
            expand: !wide,
          );
    return Padding(
      padding: EdgeInsets.only(top: wide ? 10 : 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          if (open && onToggle != null)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, wide ? 8 : 0, gutter, 12),
              child: _Modes(
                overview: overview,
                mode: mode,
                coverMode: coverMode,
                now: now,
                wide: wide,
                onMode: onMode,
                onCoverMode: onCoverMode,
              ),
            ),
          if (!wide) filters,
        ],
      ),
    );
  }
}

/// Cuándo responde Claude: con el taller cerrado y con el taller abierto, cada
/// uno con su modo; y cuánto lleva gastado.
class _Modes extends StatelessWidget {
  const _Modes({
    required this.overview,
    required this.mode,
    required this.coverMode,
    required this.now,
    required this.wide,
    required this.onMode,
    required this.onCoverMode,
  });

  final ChatAfterHoursOverview overview;
  final ChatAfterHoursMode mode;
  final ChatAfterHoursMode coverMode;
  final DateTime now;
  final bool wide;
  final ValueChanged<ChatAfterHoursMode>? onMode;
  final ValueChanged<ChatAfterHoursMode>? onCoverMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final opensAt = overview.opensAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(
          context,
          title: 'Taller cerrado',
          detail: 'A los ${overview.quietMinutes} min',
          value: mode,
          onChanged: onMode,
        ),
        _row(
          context,
          title: 'Taller abierto, nadie contesta',
          detail: 'Instagram ${overview.waitInstagramMinutes} min · '
              'WhatsApp ${overview.waitWhatsappMinutes} min',
          value: coverMode,
          onChanged: onCoverMode,
        ),
        const SizedBox(height: 6),
        Text(
          [
            if (overview.openNow)
              'Abierto'
            else if (overview.hasHours)
              opensAt == null
                  ? 'Cerrado'
                  : 'Cerrado · abre '
                      '${chatAfterHoursOpening(opensAt, now: now)}',
            '${_monthNames[now.month - 1]} '
                '${chatReviewUsd(overview.monthCostUsd)}',
          ].join('   '),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required String title,
    required String detail,
    required ChatAfterHoursMode value,
    required ValueChanged<ChatAfterHoursMode>? onChanged,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w500,
            color: scheme.onSurface,
          ),
        ),
        Text(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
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
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: wide
          ? Row(
              children: [
                SizedBox(width: 250, child: name),
                SizedBox(width: 360, child: modes),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [name, const SizedBox(height: 6), modes],
            ),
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

/// Un chat que nadie había contestado: quién escribió y qué, lo que dijo Claude
/// y en qué quedó. Lo que escribió el cliente abre su chat.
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
    final roles = VinabikeThemeRoles.of(context);
    final contact = item.contact ?? item.channel.label;
    final reply = item.shownReply;
    // Contestar es lo normal: el color queda para lo que salió mal.
    final wrong = item.blocked
        ? roles.warning.accent
        : item.state == ChatAfterHoursState.failed
            ? roles.danger.accent
            : null;
    // Si contestó, lo dice el título de su respuesta: no va dos veces.
    final state = item.answered
        ? null
        : Text(
            item.stateLabel,
            textAlign: wide ? TextAlign.end : TextAlign.start,
            style: theme.textTheme.bodySmall?.copyWith(
              color: wrong ?? scheme.onSurfaceVariant,
              fontWeight: wrong == null ? null : FontWeight.w600,
            ),
          );
    final heading = Padding(
      padding: const EdgeInsets.only(top: chatReviewFirstLine, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            contact,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
              height: 1.3,
            ),
          ),
          if (!wide && state != null) state,
        ],
      ),
    );
    final chat = SizedBox.square(
      dimension: chatReviewAsideSide(context),
      child: IconButton(
        key: ValueKey('after-hours-chat-${item.id}'),
        tooltip: 'Abrir el chat',
        padding: EdgeInsets.zero,
        onPressed: onOpenChat,
        icon: Icon(
          Icons.chat_bubble_outline,
          size: chatReviewAsideIcon - 2,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    final asked = _Asked(item: item, onTap: onOpenChat);
    final said = [
      if (reply != null) _Answer(item: item, text: reply),
      ChatReviewWhy(
        lead: item.answered && item.owes ? 'Queda en Hoy' : null,
        parts: [
          if (item.answered && item.kindLabel != null) '${item.kindLabel}.',
          item.reason ?? '',
        ],
        lines: wide ? 1 : 2,
      ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        5,
        gutter - chatReviewAsideOverhang(context),
        10,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: chatReviewFirstLine),
            child: Icon(
              ConversationChannelPresentation.platformIconForChannel(
                item.channel.code,
              ),
              size: 18,
              color: scheme.onSurfaceVariant,
              semanticLabel: item.channel.label,
            ),
          ),
          const SizedBox(width: 12),
          if (wide) ...[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [heading, asked, ...said],
              ),
            ),
            const SizedBox(width: 24),
            if (state != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Padding(
                  padding: const EdgeInsets.only(top: chatReviewFirstLine + 1),
                  child: state,
                ),
              ),
            const SizedBox(width: 2),
            chat,
          ] else
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [heading, asked],
                        ),
                      ),
                      chat,
                    ],
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      right: chatReviewAsideOverhang(context),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: said,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Lo que escribió el cliente, seguido, como se lee en el chat. Si Claude
/// contestó, va más suave: lo que se viene a leer es lo que dijo Claude.
class _Asked extends StatelessWidget {
  const _Asked({required this.item, required this.onTap});

  final ChatAfterHoursReply item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final touch = VbDensity.resolve(context).isTouch;
    final messages = item.customerMessages;
    if (messages.isEmpty) return const SizedBox.shrink();
    final at = messages.last.at;
    return Semantics(
      button: true,
      hint: 'Abre el chat',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          constraints: BoxConstraints(minHeight: touch ? 48 : 0),
          padding: const EdgeInsets.symmetric(vertical: 5),
          alignment: touch ? AlignmentDirectional.centerStart : null,
          child: Text.rich(
            TextSpan(
              style: theme.textTheme.bodyMedium?.copyWith(
                color: item.shownReply == null
                    ? scheme.onSurface
                    : scheme.onSurfaceVariant,
                height: 1.4,
              ),
              children: [
                for (final message in messages)
                  TextSpan(
                    text: message.isMedia
                        ? '${message.display}  '
                        : '«${message.display}»  ',
                    style: message.isMedia
                        ? TextStyle(color: scheme.onSurfaceVariant)
                        : null,
                  ),
                if (at != null)
                  TextSpan(
                    text: chatReviewClock(at),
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
      ),
    );
  }
}

/// Lo que dijo Claude, o lo que habría dicho, con los productos que nombró.
class _Answer extends StatelessWidget {
  const _Answer({required this.item, required this.text});

  final ChatAfterHoursReply item;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      height: 1.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: item.replyCaption,
              style: const TextStyle(fontWeight: FontWeight.w600),
              children: [
                TextSpan(
                  text: [
                    '',
                    item.clock,
                    if (item.waitedLabel case final waited?) waited,
                  ].join(' · '),
                  style: const TextStyle(fontWeight: FontWeight.w400),
                ),
              ],
            ),
            style: small,
          ),
          SelectableText(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface,
              height: 1.45,
            ),
          ),
          for (final product in item.products)
            Text(
              [
                product.name,
                if (product.price case final price?) chatReviewMoney(price),
                if (product.inStock case final stock?)
                  stock ? 'Con stock' : 'Sin stock',
              ].join(' · '),
              style: small,
            ),
        ],
      ),
    );
  }
}
