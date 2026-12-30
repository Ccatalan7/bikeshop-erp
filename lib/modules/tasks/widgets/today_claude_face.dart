import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/today_claude.dart';
import '../../ai_assistant/models/today_claude_copy.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../ai_assistant/services/today_claude_service.dart';
import 'today_faces.dart';

// Claude, uno más del equipo en «Hoy» (dueño, 2026-12-29). Lleva su estrella y
// no una cara: se sabe de una mirada qué hizo una persona y qué hizo él.

/// Su lugar en la franja del equipo, donde las personas llevan su id.
const String todayClaudeId = 'claude';

/// Su estrella, sobre el color del marco de la app. Mientras arma algo, el
/// contorno gira.
class ClaudeFace extends StatelessWidget {
  const ClaudeFace({
    super.key,
    this.size = 40,
    this.isWorking = false,
    this.onDark = false,
  });

  final double size;
  final bool isWorking;

  /// Sobre la tarjeta oscura de arriba: el círculo va claro.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final light = onDark || roles.brightness == Brightness.dark;
    final face = Container(
      width: size,
      height: size,
      margin: isWorking ? EdgeInsets.all(size * .1) : null,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: light ? roles.shell.foreground : roles.shell.canvas,
      ),
      child: Icon(
        Icons.auto_awesome,
        size: size * (isWorking ? .42 : .5),
        color: light ? roles.shell.canvas : roles.shell.foreground,
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: !isWorking
          ? face
          : Stack(fit: StackFit.expand, children: [
              CircularProgressIndicator(
                strokeWidth: 2,
                color: onDark
                    ? roles.shell.foreground
                    : Theme.of(context).colorScheme.onSurface,
              ),
              face,
            ]),
    );
  }
}

/// Lo que puede tomar de [cards], sin lo que ya tiene.
List<TodayClaudeAsk> todayClaudeAsks(List<AgentTodayCard> cards) => [
      for (final card in cards)
        if (!(card.item.claude?.isHis ?? false))
          if (todayClaudeAsk(card.item) case final ask?) ask,
    ];

/// Lo que ya tiene de [cards].
List<TodayClaudeWork> todayClaudeHas(Iterable<AgentTodayCard> cards) => [
      for (final card in cards)
        if (card.item.claude case final work? when work.isHis) work,
    ];

/// Claude entre las personas de «Pasar a…». Tocarlo ya se lo deja; lee la misma
/// nota que leería una persona.
class TodayClaudeChoice extends StatefulWidget {
  const TodayClaudeChoice({
    super.key,
    required this.cards,
    required this.note,
    this.enabled = true,
    this.showsDetail = true,
    this.onPassed,
  });

  /// Falso si no cabe en su línea: queda para quien no la ve y con el mouse.
  final bool showsDetail;
  final List<AgentTodayCard> cards;
  final String Function() note;

  /// Falso mientras se le está dejando a otra persona.
  final bool enabled;
  final VoidCallback? onPassed;

  /// Sólo en lo que de verdad puede armar, o ya tiene.
  static bool isOffered(AgentToday? today, List<AgentTodayCard> cards) =>
      (today?.hasClaude ?? false) &&
      (todayClaudeAsks(cards).isNotEmpty || todayClaudeHas(cards).isNotEmpty);

  /// Cómo lo deja, o en qué va.
  static String detailOf(List<AgentTodayCard> cards) {
    final asks = todayClaudeAsks(cards);
    final has = todayClaudeHas(cards);
    final his = cards.length == 1 ? has.firstOrNull : null;
    if (his != null) {
      return !his.isWorking
          ? 'por aprobar'
          : his.isQuote
              ? 'armándolo'
              : 'escribiéndola';
    }
    final able = asks.length + has.length;
    return able < cards.length
        ? 'puede $able de ${cards.length}'
        : cards.length > 1
            ? 'las deja listas'
            : asks.single.kind == TodayClaudeKind.quote
                ? 'lo deja armado'
                : 'la deja escrita';
  }

  @override
  State<TodayClaudeChoice> createState() => _TodayClaudeChoiceState();
}

class _TodayClaudeChoiceState extends State<TodayClaudeChoice> {
  bool _busy = false;

  /// Lo que la base sí le deja tomar si la nota dice qué hacer.
  static const _solvedByNote = {'falta revisarla', 'no dice qué pidió'};

  Future<void> _take(List<TodayClaudeAsk> asks) async {
    if (_busy) return;
    final today = context.read<AgentTodayController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String text, {VoidCallback? undo}) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        persist: false,
        action: undo == null
            ? null
            : SnackBarAction(label: 'Deshacer', onPressed: undo),
      ));
    setState(() => _busy = true);
    try {
      final note = widget.note().trim();
      final taken = await TodayClaudeService.shared
          .take(asks, note: note.isEmpty ? null : note);
      final works = taken.works;
      final why = taken.refused.firstOrNull;
      if (works.isEmpty) {
        say([
          'Claude no puede: ${why ?? 'no respondió'}',
          if (note.isEmpty && _solvedByNote.contains(why))
            'la nota puede decir qué cotizar',
        ].join(' · '));
      } else {
        final what = works.length > 1
            ? 'Claude tiene ${works.length}'
            : works.single.isQuote
                ? 'Claude lo está armando'
                : 'Claude la está escribiendo';
        say(
          why == null ? what : '$what · ${taken.refused.length} no: $why',
          undo: () => unawaited(TodayClaudeService.shared
              .drop([for (final work in works) work.id]).then(
                  (_) => today.refresh(),
                  onError: (_) => say('No se pudo deshacer'))),
        );
        widget.onPassed?.call();
      }
      await today.refresh();
    } catch (error) {
      debugPrint('[AgentToday] not passed to Claude: $error');
      say('No se pudo pasar');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asks = todayClaudeAsks(widget.cards);
    final his = widget.cards.length == 1
        ? todayClaudeHas(widget.cards).firstOrNull
        : null;
    final detail = TodayClaudeChoice.detailOf(widget.cards);
    return TodayPersonChip(
      face: ClaudeFace(
        size: TodayPersonChip.faceSize,
        isWorking: his?.isWorking ?? false,
        onDark: ThemeData.estimateBrightnessForColor(
                Theme.of(context).colorScheme.surface) ==
            Brightness.dark,
      ),
      name: 'Claude',
      detail: widget.showsDetail ? detail : null,
      spoken: detail,
      selected: his != null,
      busy: _busy,
      onTap: !widget.enabled || _busy || asks.isEmpty
          ? null
          : () => unawaited(_take(asks)),
    );
  }
}
