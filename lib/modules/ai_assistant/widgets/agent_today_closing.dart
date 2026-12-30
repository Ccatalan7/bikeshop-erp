import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import 'agent_today_card.dart';
import 'agent_today_runner.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

/// Una conversación por cliente pendiente. Al desplegar se conservan las
/// acciones de cada trabajo, incluso si hay varias bicis en el mismo chat.
class AgentTodayClosingBlock extends StatefulWidget {
  const AgentTodayClosingBlock({
    super.key,
    required this.closing,
    required this.day,
    required this.handlers,
  });

  final AgentTodayClosing closing;
  final DateTime day;
  final AgentTodayHandlers handlers;

  @override
  State<AgentTodayClosingBlock> createState() => _AgentTodayClosingBlockState();
}

class _AgentTodayClosingBlockState extends State<AgentTodayClosingBlock> {
  bool _showRows = false;

  void _toggle() => setState(() => _showRows = !_showRows);

  @override
  Widget build(BuildContext context) {
    final closing = widget.closing;
    final chats = closing.conversations;
    final others = AgentToday.cardsFor(closing.other);
    final handlers = widget.handlers;
    final left = closing.closesAt.difference(handlers.now).inSeconds;
    final time = left > 0
        ? '${(left / 60).ceil()} min'
        : agentTodayClock(closing.closesAt);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chats.isNotEmpty) ...[
          _waiting(context, chats, time),
          if (_showRows) ...[
            const SizedBox(height: 8),
            _rows(AgentToday.cardsFor(closing.waiting)),
          ],
        ],
        if (others.isNotEmpty) ...[
          AISurfaceTitle(
            title: chats.isEmpty ? 'Antes de cerrar' : 'También antes de irse',
            trailing: chats.isEmpty ? time : '${others.length}',
          ),
          _rows(others),
        ],
      ],
    );
  }

  Widget _rows(List<AgentTodayCard> cards) => AISurface.rows(
        children: [
          for (final (index, card) in cards.indexed) ...[
            if (index > 0) const AgentTodayRule(),
            AgentTodayCardRows(
                card: card, handlers: widget.handlers, closing: true),
          ],
        ],
      );

  Widget _waiting(
      BuildContext context, List<AgentTodayItem> chats, String time) {
    final handlers = widget.handlers;
    final roles = VinabikeThemeRoles.of(context);
    final shell = roles.shell;
    final surface =
        roles.brightness == Brightness.dark ? shell.raised : shell.canvas;
    final muted = Color.lerp(shell.mutedForeground, shell.foreground, 0.48)!;
    final line = Color.lerp(surface, muted, 0.18)!;
    final count = chats.length;
    final busy =
        widget.closing.waiting.any((item) => handlers.isBusy(item.key));
    final height = handlers.touch ? 48.0 : 40.0;
    final style =
        TextStyle(color: muted, fontWeight: FontWeight.w600, fontSize: 12.5);
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(11));
    void respond(AgentTodayItem item) => handlers.onRun(
          item,
          AgentTodayButton(
            'Responder',
            agentTodayAnswersHere(item)
                ? AgentTodayAction.openHere
                : AgentTodayAction.reply,
          ),
          context,
        );

    return Material(
      key: const ValueKey('agent-today-closing'),
      color: surface,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(AISurface.inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Text('Antes de cerrar', style: style)),
              Text(time, style: style),
            ]),
            const SizedBox(height: 7),
            Text(
              count == 1
                  ? '1 cliente espera respuesta'
                  : '$count clientes esperan respuesta',
              style: TextStyle(
                fontSize: 18.5,
                height: 1.25,
                letterSpacing: -0.3,
                color: shell.foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!_showRows) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: line),
              for (final item in chats.take(5)) ...[
                _Chat(
                  key: ValueKey('agent-today-waiting-${item.key}'),
                  item: item,
                  now: handlers.now,
                  muted: muted,
                  touch: handlers.touch,
                  onPressed: busy ? null : () => respond(item),
                ),
                Divider(height: 1, color: line),
              ],
              if (count > 5)
                InkWell(
                  onTap: _toggle,
                  child: Container(
                    constraints: BoxConstraints(minHeight: height),
                    alignment: Alignment.centerLeft,
                    child: Text('y ${count - 5} más', style: style),
                  ),
                ),
            ],
            const SizedBox(height: 13),
            Row(
              children: [
                Expanded(
                  child: Wrap(spacing: 9, runSpacing: 8, children: [
                    FilledButton(
                      key: const ValueKey('agent-today-closing-reply'),
                      onPressed: busy ? null : () => respond(chats.first),
                      style: FilledButton.styleFrom(
                        backgroundColor: shell.foreground,
                        foregroundColor: surface,
                        minimumSize: Size(0, height),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: shape,
                        textStyle: aiButtonText(context, 14, FontWeight.w700),
                      ),
                      child: const Text('Responder'),
                    ),
                    OutlinedButton(
                      key: const ValueKey('agent-today-closing-later'),
                      onPressed: busy
                          ? null
                          : () => unawaited(deferAgentTodayReplies(
                              context, widget.closing,
                              inPlace: handlers.isShort)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: shell.foreground,
                        minimumSize: Size(0, height),
                        side:
                            BorderSide(color: Color.lerp(surface, muted, 0.5)!),
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: shape,
                        textStyle: aiButtonText(context, 14, FontWeight.w600),
                      ),
                      child: Text(agentTodayDeferLabel(
                          widget.day, widget.closing.nextDay)),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: _showRows
                      ? 'Volver al resumen'
                      : 'Ver todas las acciones',
                  color: muted,
                  onPressed: _toggle,
                  visualDensity: VisualDensity.standard,
                  constraints:
                      BoxConstraints(minHeight: height, minWidth: height),
                  icon: Icon(_showRows ? Icons.expand_less : Icons.more_horiz),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Chat extends StatelessWidget {
  const _Chat({
    super.key,
    required this.item,
    required this.now,
    required this.muted,
    required this.touch,
    required this.onPressed,
  });

  final AgentTodayItem item;
  final DateTime now;
  final Color muted;
  final bool touch;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final at = item.chat?.at ?? item.since;
    final since = at == null
        ? ''
        : agentTodayWhen(at, now: now, clock: false).replaceFirst('el ', '');
    final chat = item.chat;
    final text = item.job?.bike ?? chat?.text;
    final detail = switch (chat?.channel) {
      'instagram' => 'por Instagram',
      'facebook_messenger' => 'por Messenger',
      'website_portal' => 'por la web',
      _ when text != null && text.length <= 26 => text,
      'whatsapp' => 'por WhatsApp',
      _ => '',
    };

    return InkWell(
      onTap: onPressed,
      child: Container(
        constraints: BoxConstraints(minHeight: touch ? 48 : 38),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Wrap(spacing: 12, runSpacing: 2, children: [
                Text(item.customerFirstName ?? 'Cliente',
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: shell.foreground)),
                if (detail.isNotEmpty)
                  Text(detail, style: TextStyle(fontSize: 13.5, color: muted)),
              ]),
            ),
            const SizedBox(width: 8),
            Text(since,
                style: TextStyle(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w700,
                    color: shell.dirty)),
          ],
        ),
      ),
    );
  }
}
