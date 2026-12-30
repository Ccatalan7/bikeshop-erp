import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/whatsapp_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../../../shared/widgets/person_face.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/widgets/agent_today_card.dart'
    show agentTodayHasSheet, agentTodayIndentOf;
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/message_reply.dart';
import '../providers/chat_provider.dart';
import '../services/team_chats.dart';
import '../services/team_desk.dart';
import '../services/team_people.dart';
import '../services/today_asks.dart';
import '../utils/team_asks.dart';

// Preguntar sin llamar (dueño, 2026-12-29): desde una fila de «Hoy» se le
// pregunta a quien la tiene, le suena en su teléfono y la respuesta queda en la
// fila, para quien la abra después. Es el mismo chat de los dos.

/// Lo que se le puede preguntar a alguien: lo que tiene ficha y dice qué cosa es.
bool todayCanAsk(AgentTodayItem item) =>
    TodayAsks.shared.on && item.thing != null && agentTodayHasSheet(item);

/// El computador del taller tiene abierta la cuenta de quien ya salió, o todavía
/// no se sabe quién está: lo que le escribieron no se muestra ahí.
bool get _isCovered => TeamDesk.shared.away || !TeamDesk.shared.known;

/// Lee las preguntas mientras está a la vista y se dibuja de nuevo si cambian.
mixin WatchesTodayAsks<T extends StatefulWidget> on State<T> {
  VoidCallback? _stop;

  @override
  void initState() {
    super.initState();
    _stop = TodayAsks.shared.watch();
    TodayAsks.shared.addListener(_changed);
    TeamPeople.shared.addListener(_changed);
    TeamDesk.shared.addListener(_changed);
    _askWhoIsHere();
  }

  void _askWhoIsHere() {
    if (TodayAsks.shared.on) unawaited(TeamDesk.shared.refresh());
  }

  @override
  void dispose() {
    _stop?.call();
    TodayAsks.shared.removeListener(_changed);
    TeamPeople.shared.removeListener(_changed);
    TeamDesk.shared.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    _askWhoIsHere();
    if (mounted) setState(() {});
  }

  /// Las filas con una respuesta por leer.
  Set<String> get todayAnswered =>
      _isCovered ? const {} : TodayAsks.shared.answered;
}

/// Bajo su fila en la lista: lo que pregunté y me contestaron, hasta que diga
/// «Entendido». Lo de los demás se ve al abrir la fila.
class TodayAskInList extends StatefulWidget {
  const TodayAskInList({
    super.key,
    required this.item,
    required this.now,
    required this.touch,
    this.boxed = false,
    this.last = false,
  });

  final AgentTodayItem item;
  final DateTime now;
  final bool touch;

  /// En su propia tarjeta: la que va bajo la oscura.
  final bool boxed;

  /// La última que se abrió lleva otro fondo, también en esta parte.
  final bool last;

  @override
  State<TodayAskInList> createState() => _TodayAskInListState();
}

class _TodayAskInListState extends State<TodayAskInList> with WatchesTodayAsks {
  bool _busy = false;

  Future<void> _read(TodayAsk ask) async {
    setState(() => _busy = true);
    final done = await TodayAsks.shared.read(ask.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!done) _say(context, 'No se guardó');
  }

  @override
  Widget build(BuildContext context) {
    final asks = _isCovered
        ? const <TodayAsk>[]
        : [
            for (final ask in TodayAsks.shared.of(widget.item.thing?.subject))
              if (ask.mine && ask.readAt == null) ask
          ];
    if (asks.isEmpty) return const SizedBox.shrink();
    final ask = asks.first;
    final talk = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TodayAskTalk(ask: ask, now: widget.now),
        // «Lo reviso» o «¿cuál?» todavía no la contestan.
        if (ask.answered) ...[
          const SizedBox(height: 8),
          _buttons(ask),
        ],
      ],
    );
    return widget.boxed
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: AISurface(padding: const EdgeInsets.all(12), child: talk),
          )
        : Ink(
            color: widget.last
                ? Theme.of(context).colorScheme.surfaceContainerLow
                : null,
            padding: EdgeInsets.fromLTRB(
              AISurface.inset + agentTodayIndentOf(context),
              0,
              AISurface.inset,
              13,
            ),
            child: talk,
          );
  }

  /// Juntos si caben enteros; con letra grande, uno sobre otro.
  Widget _buttons(TodayAsk ask) {
    const tellLabel = 'Avisarle al cliente', readLabel = 'Entendido';
    final customer = ask.answer == null ? null : todayAskCustomer(widget.item);
    final read = AIRowButton(
      key: const ValueKey('today-ask-read'),
      label: readLabel,
      busy: _busy,
      touch: widget.touch,
      semanticLabel: '$readLabel: ${ask.words}',
      onPressed: () => unawaited(_read(ask)),
    );
    if (customer == null) return Row(children: [Expanded(child: read)]);
    final tell = AIRowButton(
      key: const ValueKey('today-ask-tell'),
      label: tellLabel,
      busy: false,
      touch: widget.touch,
      background: Theme.of(context).colorScheme.onSurface,
      foreground: Theme.of(context).colorScheme.surface,
      semanticLabel: 'Avisarle a $customer',
      onPressed: () =>
          unawaited(tellTodayAskCustomer(context, widget.item, ask)),
    );
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 8.0;
      final part = (constraints.maxWidth - gap) / 5;
      bool fits(String label, int parts) =>
          AIRowButton.widthOf(context, label, touch: widget.touch) <=
          part * parts;
      if (!fits(tellLabel, 3) || !fits(readLabel, 2)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [tell, if (!widget.touch) const SizedBox(height: 6), read],
        );
      }
      return Row(children: [
        Expanded(flex: 3, child: tell),
        const SizedBox(width: gap),
        Expanded(flex: 2, child: read),
      ]);
    });
  }
}

/// Dónde va en la ficha de una fila.
enum TodayAskPlace {
  /// Arriba: sólo si ya se habló de esto.
  talk,

  /// Al final: la caja para preguntar, si todavía no.
  ask,

  /// En el panel de quien la tiene: la caja, para esa persona.
  holder,
}

/// En la ficha: lo que se ha preguntado de esto, y la caja para preguntar.
class TodayAskBox extends StatefulWidget {
  const TodayAskBox({
    super.key,
    required this.item,
    required this.now,
    required this.place,
    this.canWrite = true,
  });

  final AgentTodayItem item;
  final DateTime now;
  final TodayAskPlace place;

  /// En la ficha de un chat ya hay una caja, y es la del cliente: aquí no va
  /// otra.
  final bool canWrite;

  @override
  State<TodayAskBox> createState() => _TodayAskBoxState();
}

class _TodayAskBoxState extends State<TodayAskBox> with WatchesTodayAsks {
  final _text = TextEditingController();

  /// En el panel ya hay una caja, la de la nota: ésta se abre con su botón.
  bool _writing = false;

  /// La persona que se eligió; si no, a quien le toca.
  String? _chosen;
  bool _choosing = false;
  bool _sending = false;
  bool _failed = false;

  /// El mismo texto que no salió se manda con el mismo número.
  ({String text, String id})? _attempt;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<TeamPerson> get _people => [
        for (final one in TeamPeople.shared.people)
          if (!one.me) one
      ];

  TeamPerson? get _to {
    final people = _people;
    TeamPerson? of(String? id) {
      for (final one in people) {
        if (one.userId == id) return one;
      }
      return null;
    }

    final holder = of(widget.item.assignee?.userId);
    if (widget.place == TodayAskPlace.holder) return holder;
    return of(_chosen) ??
        holder ??
        people.where((one) => one.here).firstOrNull ??
        people.firstOrNull;
  }

  /// La que me toca contestar, si hay una.
  TodayAsk? get _toAnswer => TodayAsks.shared
      .of(widget.item.thing?.subject)
      .where((ask) => ask.waitsForMe)
      .lastOrNull;

  /// Qué hace la caja, y a quién. Nulo si no hay a quién.
  String? get _label => _toAnswer != null
      ? 'Contestarle a ${_toAnswer!.byName}'
      : _to != null
          ? 'Preguntarle a ${_to!.name}'
          : null;

  Future<void> _send() async {
    final text = _text.text.trim();
    final answering = _toAnswer;
    final to = _to;
    if (text.isEmpty || _sending || (answering == null && to == null)) return;
    setState(() {
      _sending = true;
      _failed = false;
    });
    try {
      if (answering != null) {
        await context.read<ChatProvider>().sendMessage(
          text,
          conversationId: answering.chatId,
          metadata: {
            'awaits_reply': teamAsks(text),
            'reply_to': MessageReply(
              conversationId: answering.chatId,
              messageId: answering.id,
              content: answering.words,
              senderName: answering.byName,
            ).toJson(),
          },
        );
        TeamChats.shared.changed(answering.chatId);
        await TodayAsks.shared.look();
        if (!mounted) return;
      } else {
        final attempt = _attempt?.text == text
            ? _attempt!
            : _attempt = (text: text, id: const Uuid().v4());
        await TodayAsks.shared.ask(
          id: attempt.id,
          key: widget.item.key,
          to: to!.userId,
          text: text,
        );
        if (!mounted) return;
        _attempt = null;
      }
      _text.clear();
      _writing = false;
      FocusScope.of(context).unfocus();
    } catch (error) {
      debugPrint('⚠️ Today ask not sent: ${error.runtimeType}');
      _failed = true;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!todayCanAsk(widget.item) || _isCovered) {
      return const SizedBox.shrink();
    }
    final asks = TodayAsks.shared.of(widget.item.thing?.subject);
    final place = widget.place;
    if (place == TodayAskPlace.talk && asks.isEmpty ||
        place == TodayAskPlace.ask && asks.isNotEmpty) {
      return const SizedBox.shrink();
    }
    final field = widget.canWrite ? _field(context) : null;
    if (place == TodayAskPlace.holder) {
      final label = _label;
      return field == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 9),
              child: _writing
                  ? field
                  : AIRowButton(
                      key: const ValueKey('today-ask-open'),
                      label: label!,
                      semanticLabel: label,
                      busy: false,
                      touch: MediaQuery.sizeOf(context).width < 900,
                      onPressed: () => setState(() => _writing = true),
                    ),
            );
    }
    if (field == null && asks.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AISurface(
        key: ValueKey('today-ask-${place.name}'),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Lo último abajo, junto a la caja, como en un chat.
            for (final ask in asks.take(3).toList().reversed) ...[
              TodayAskTalk(ask: ask, now: widget.now),
              const SizedBox(height: 10),
            ],
            if (field != null) field,
          ],
        ),
      ),
    );
  }

  Widget? _field(BuildContext context) {
    final answering = _toAnswer;
    final to = _to;
    if (answering == null && to == null) return null;
    final scheme = Theme.of(context).colorScheme;
    final danger = VinabikeThemeRoles.of(context).danger;
    final canChoose = answering == null &&
        widget.place != TodayAskPlace.holder &&
        _people.length > 1;
    final face =
        answering != null ? TeamPeople.shared.of(TeamPeople.shared.me) : to;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canChoose && _choosing) ...[
          Wrap(spacing: 7, runSpacing: 7, children: [
            for (final one in _people)
              _Who(
                person: one,
                selected: one.userId == to?.userId,
                onTap: () => setState(() {
                  _chosen = one.userId;
                  _choosing = false;
                }),
              ),
          ]),
          const SizedBox(height: 9),
        ],
        Row(children: [
          if (face != null)
            Semantics(
              button: canChoose,
              expanded: canChoose ? _choosing : null,
              label: canChoose ? 'A ${face.name}. Cambiar' : face.name,
              excludeSemantics: true,
              child: InkResponse(
                key: const ValueKey('today-ask-who'),
                radius: 24,
                onTap: canChoose
                    ? () => setState(() => _choosing = !_choosing)
                    : null,
                child: SizedBox(
                  width: 44,
                  height: 48,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PersonFace(
                      id: face.userId,
                      name: face.name,
                      photo: face.photo,
                      size: 34,
                      here: face.here,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: TextField(
              key: const ValueKey('today-ask-field'),
              controller: _text,
              autofocus: _writing,
              enabled: !_sending,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              keyboardType: TextInputType.text,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(fontSize: 15, color: scheme.onSurface),
              onChanged: (_) => setState(() => _failed = false),
              onSubmitted: (_) => unawaited(_send()),
              decoration: InputDecoration(
                hintText: _label,
                hintMaxLines: 1,
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerHigh,
                contentPadding: const EdgeInsets.fromLTRB(16, 13, 4, 13),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: scheme.primary, width: 1.5),
                ),
                suffixIconConstraints:
                    const BoxConstraints(minWidth: 48, minHeight: 48),
                suffixIcon: _sending
                    ? const Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                      )
                    : IconButton(
                        key: const ValueKey('today-ask-send'),
                        tooltip: answering != null ? 'Contestar' : 'Preguntar',
                        onPressed: _text.text.trim().isEmpty
                            ? null
                            : () => unawaited(_send()),
                        color: scheme.primary,
                        icon: const Icon(Icons.send_rounded, size: 20),
                      ),
              ),
            ),
          ),
        ]),
        if (_failed || answering == null && to!.rings != TeamRings.now)
          Padding(
            padding: const EdgeInsets.only(left: 44, top: 6),
            child: Semantics(
              liveRegion: _failed,
              child: Text(
                // Que no le va a sonar se sabe antes de preguntar.
                _failed
                    ? 'No salió'
                    : to!.ringWords(now: widget.now, short: true),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: _failed ? FontWeight.w600 : FontWeight.w400,
                  color: _failed ? danger.accent : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Who extends StatelessWidget {
  const _Who({
    required this.person,
    required this.selected,
    required this.onTap,
  });

  final TeamPerson person;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      label: person.name,
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.surfaceContainerHigh : scheme.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('today-ask-who-${person.userId}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 15, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              PersonFace(
                id: person.userId,
                name: person.name,
                photo: person.photo,
                size: 34,
                here: person.here,
              ),
              const SizedBox(width: 9),
              Text(
                person.name,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Una pregunta y lo que le contestaron. Se toca y abre el chat, si es mío.
class TodayAskTalk extends StatelessWidget {
  const TodayAskTalk({super.key, required this.ask, required this.now});

  final TodayAsk ask;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final good = VinabikeThemeRoles.of(context).success;
    final isMine = ask.mine || ask.forMe;
    final open = isMine
        ? () =>
            context.read<RightToolbarService>().openChat(ask.chatId, team: true)
        : null;
    final answer = ask.answer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Said(
          words: ask.words,
          foot: [
            ask.mine
                ? 'Tú'
                : ask.forMe
                    ? ask.byName
                    : '${ask.byName} a ${ask.toName}',
            changeWhen(ask.at, now: now),
            if (ask.mine && answer == null) ..._told(),
          ].join(' · '),
          fill: scheme.primaryContainer,
          ink: scheme.onPrimaryContainer,
          onTap: open,
        ),
        if (answer != null) ...[
          const SizedBox(height: 7),
          _Said(
            words: answer,
            foot: [
              ask.forMe ? 'Tú' : ask.toName,
              if (ask.answerAt case final at?) changeWhen(at, now: now),
            ].join(' · '),
            fill: good.container,
            ink: good.onContainer,
            onTap: open,
          ),
        ],
      ],
    );
  }

  /// Si se le avisó y si la vio, con las mismas palabras del chat.
  List<String> _told() {
    if (ask.seenAt case final at?) return ['visto ${changeWhen(at, now: now)}'];
    if (ask.rangAt != null) return ['aviso enviado'];
    final person = TeamPeople.shared.of(ask.to);
    if (person == null) return const [];
    return person.rings == TeamRings.no || ask.waits
        ? [person.ringWords(now: now, short: true)]
        : const [];
  }
}

class _Said extends StatelessWidget {
  const _Said({
    required this.words,
    required this.foot,
    required this.fill,
    required this.ink,
    required this.onTap,
  });

  final String words;
  final String foot;
  final Color fill;
  final Color ink;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: onTap != null,
        label: '$words, $foot',
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: fill,
          borderRadius: BorderRadius.circular(13),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 9, 13, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    words,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.8,
                      height: 1.32,
                      fontWeight: FontWeight.w500,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    foot,
                    style: TextStyle(
                      fontSize: 12.4,
                      height: 1.35,
                      color: ink.withValues(alpha: .8),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// A quién se le puede avisar: el cliente de un trabajo.
String? todayAskCustomer(AgentTodayItem item) =>
    item.job == null || item.customerId == null ? null : item.customerFirstName;

/// Deja escrito en el chat del cliente lo que contestó el taller. Lo revisa y lo
/// manda una persona.
Future<void> tellTodayAskCustomer(
  BuildContext context,
  AgentTodayItem item,
  TodayAsk ask,
) async {
  final chats = context.read<ChatProvider>();
  final toolbar = context.read<RightToolbarService>();
  try {
    final contact =
        await WhatsAppService().customerContactForAssistant(item.customerId!);
    if (contact == null) {
      if (context.mounted) _say(context, 'No tiene un celular para WhatsApp');
      return;
    }
    final chatId = await chats.openWhatsAppConversationForHandoff(
      phoneNumber: contact.phone,
      contactName: contact.name,
      customerId: item.customerId,
      contextType: 'job',
      contextId: item.job!.id,
    );
    chats.addConversationDraft(
      chatId,
      todayAskCustomerMessage(item, ask),
      title: 'Aviso al cliente',
    );
    toolbar.openChat(chatId);
  } catch (error) {
    debugPrint('⚠️ Customer chat not opened: ${error.runtimeType}');
    if (context.mounted) _say(context, 'No se abrió el chat');
  }
}

/// «Hola Elena. De tu Crown verde: la cadena llega mañana.»
String todayAskCustomerMessage(AgentTodayItem item, TodayAsk ask) {
  final name = item.customerFirstName;
  final bike = item.job?.bike?.trim() ?? '';
  final said = ask.answer?.trim() ?? '';
  final words = said.isEmpty ? '' : said[0].toLowerCase() + said.substring(1);
  return '${name == null ? 'Hola' : 'Hola $name'}. '
      '${bike.isEmpty ? 'De tu bici' : 'De tu $bike'}: $words';
}

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
