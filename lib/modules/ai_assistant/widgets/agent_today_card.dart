import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/row_search.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../messaging/widgets/today_ask.dart';
import '../../tasks/models/today_turn.dart';
import '../../tasks/widgets/today_faces.dart';
import '../../tasks/widgets/today_handoff_parts.dart'
    show TodayCheck, TodayNote;
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../models/agent_today_sheet_copy.dart'
    show
        agentTodayAsksIfStands,
        agentTodayDoingText,
        agentTodayStillText,
        agentTodayTapOpensSheet;
import 'agent_today_pending.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

// Las piezas de «Hoy»: la tarjeta de lo que toca ahora y las filas del resto.
//
// Cada fila lleva una sola cosa a la derecha, el botón de lo que sigue, y todos
// miden lo mismo y terminan en la misma línea (dueño, 2026-12-16: «el tema de
// los botones está super desordenado»). La plata va primero en el segundo
// renglón, y lo demás está en su ficha: se abre tocando la fila. Si la ficha no
// diría nada más, tocarla hace lo de su botón ([agentTodayTapOpensSheet]); lo que
// se hace a veces queda en apretarla largo, o en el botón derecho del mouse.

/// Lo que se puede hacer con una fila o una tarjeta: correr su botón o abrir su
/// ficha.
class AgentTodayHandlers {
  const AgentTodayHandlers({
    required this.now,
    required this.touch,
    required this.isBusy,
    required this.onOpen,
    required this.onMore,
    required this.onRun,
    this.lastKey,
    this.viewerId,
    this.doingOf,
    this.isShort = false,
    this.isQuiet = false,
    this.passingKey,
    this.onFace,
    this.chosen = const {},
    this.onChoose,
  });

  final DateTime now;

  /// Quién mira: lo suyo no dice de quién es.
  final String? viewerId;

  /// Quién más tiene abierta la fila en este momento.
  final AgentTodayDoing? Function(AgentTodayItem item)? doingOf;

  /// Lo que se lee antes que sus datos: si todavía va, y quién la tiene.
  List<AgentTodayFact> whoseFacts(AgentTodayItem item) => [
        if (item.returned case final returned?)
          if (agentTodayReturnedText(returned, now: now) case final text?)
            AgentTodayFact(text,
                step: true, good: returned.came == AgentTodayCame.reply),
        if (agentTodayAsksIfStands(item))
          AgentTodayFact(agentTodayStillText(item.doubt?.days), urgent: true),
        if (doingOf?.call(item) case final doing?)
          AgentTodayFact(agentTodayDoingText(doing, now: now)),
        ...todayHolderFacts(item, viewerId: viewerId, now: now),
      ];

  /// La lista corta: cinco a la vista. Lo que sólo se mira lleva una flecha en
  /// vez de un botón, y la tarjeta de arriba, uno solo.
  final bool isShort;

  /// Nada que apurar: sin íconos ni botones, la fila entera lleva a lo suyo.
  final bool isQuiet;

  /// La que tiene abierto a quién pasársela.
  final String? passingKey;

  /// Tocar la cara de quien la tiene. Nulo: no se dice quién tiene cada una.
  final ValueChanged<AgentTodayCard>? onFace;

  /// Las elegidas para pasarlas juntas, y elegir o soltar una.
  final Set<String> chosen;
  final ValueChanged<AgentTodayCard>? onChoose;
  bool get isChoosing => chosen.isNotEmpty;

  /// Se usa con el dedo: botones de 48.
  final bool touch;

  /// Todos los botones de la lista miden lo mismo.
  double get buttonWidth => agentTodayButtonWidth(touch: touch);

  /// La última que se abrió: queda marcada al volver a la lista.
  final String? lastKey;
  final bool Function(String key) isBusy;
  final ValueChanged<AgentTodayItem> onOpen;

  /// Su ficha con «Después», «Pasar a alguien» y «No corresponde» a la vista.
  final ValueChanged<AgentTodayItem> onMore;
  final void Function(
    AgentTodayItem item,
    AgentTodayButton button,
    BuildContext anchor,
  ) onRun;

  /// Lo que hace tocar la fila entera. Nulo mientras su botón corre.
  VoidCallback? tapOf(
          AgentTodayItem item, AgentTodayLine line, BuildContext anchor) =>
      agentTodayTapOpensSheet(item, line)
          ? () => onOpen(item)
          : isBusy(item.key)
              ? null
              : () => onRun(item, line.primary!, anchor);
}

/// Lo que tiene ficha: todo, menos la fuente que no contestó, lo que sólo viene
/// en camino y el banco, que se contesta en su propia tarjeta.
bool agentTodayHasSheet(AgentTodayItem item) =>
    item.kind != AgentTodayKind.sourceDown &&
    item.group != AgentTodayGroup.coming &&
    !item.kind.isBank;

/// El ancho de la columna de botones de «Hoy».
double agentTodayButtonWidth({required bool touch}) =>
    touch ? AIRowButton.columnWidth : AIRowButton.mouseColumnWidth;

/// Dónde parte el texto de una fila, contado desde el margen: después del
/// ícono.
const double agentTodayTextIndent = 32;

/// Lo mismo cuando a la izquierda van caras, que son más anchas que un ícono.
double agentTodayIndentOf(BuildContext context) =>
    TodayFaceColumn.of(context) ? todayFaceIndent : agentTodayTextIndent;

/// La raya entre dos filas de lo mismo: parte donde parte su texto.
class AgentTodayRule extends StatelessWidget {
  const AgentTodayRule({super.key});

  @override
  Widget build(BuildContext context) =>
      AISurfaceRule.inner(indent: agentTodayIndentOf(context));
}

/// El ícono que encabeza una línea, en la columna de los íconos o de las caras.
class AgentTodayLineIcon extends StatelessWidget {
  const AgentTodayLineIcon(this.icon, {super.key, this.color});

  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: agentTodayIndentOf(context),
        child: icon == null
            ? null
            : Padding(
                // Con caras, los íconos van al centro de su columna.
                padding: EdgeInsets.only(
                    left: TodayFaceColumn.of(context) ? 7.5 : 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(icon,
                      size: 19,
                      color: color ??
                          Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
      );
}

/// Las filas de una tarjeta. Las de un mismo trabajo van juntas: el ícono y de
/// quién es, una sola vez.
class AgentTodayCardRows extends StatelessWidget {
  const AgentTodayCardRows({
    super.key,
    required this.card,
    required this.handlers,
    this.closing = false,
    this.leadSurface,
    this.buttonOf,
  });

  final AgentTodayCard card;
  final AgentTodayHandlers handlers;
  final bool closing;

  /// Es la que toca ahora: va sobre este color, con su botón en claro.
  final Color? leadSurface;

  /// Otro botón en vez del suyo. Nulo, o que devuelve nulo: el de siempre.
  final Widget? Function(AgentTodayItem item)? buttonOf;

  @override
  Widget build(BuildContext context) {
    final hasFace = handlers.onFace != null && TodayTurn.canHand(card);
    final indent = agentTodayIndentOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in card.items.indexed) ...[
          if (index > 0) const AgentTodayRule(),
          _Row(
            key: ValueKey('agent-today-${item.key}'),
            card: card,
            hasFace: hasFace,
            item: item,
            line: agentTodayLine(item,
                now: handlers.now, inCard: index > 0, closing: closing),
            showAllText: closing ||
                item.kind == AgentTodayKind.notDelivered ||
                item.kind.isPendingTransfer ||
                // El mensaje que lo dice es lo que se confirma.
                item.part?.heard != null,
            handlers: handlers,
            first: index == 0,
            leadSurface: leadSurface,
            isMain: item.key == card.item.key,
            button: buttonOf?.call(item),
          ),
          // Lo que dejó dicho quien la tenía.
          if (todayNoteOf(item) case final note?)
            Padding(
              padding: EdgeInsets.fromLTRB(
                AISurface.inset + indent,
                0,
                AISurface.inset,
                12,
              ),
              child: TodayNote(note),
            ),
        ],
        TodayAskInList(
            item: card.item,
            now: handlers.now,
            touch: handlers.touch,
            last: handlers.lastKey == card.item.key),
      ],
    );
  }
}

/// El mismo renglón para una acción de Hoy y para la hoja de una bici.
/// La columna de botones baja en bloque cuando el texto necesita más ancho; una
/// flecha ([isArrow]) no estorba y se queda a la derecha.
Widget agentTodayRow(
  BuildContext context, {
  required IconData? icon,
  required String title,
  required List<AgentTodayFact> facts,
  required bool touch,
  required Widget? button,
  bool showAllText = true,
  Color? iconColor,
  int factLines = 2,
  bool isArrow = false,
  Widget? leading,
}) {
  final scheme = Theme.of(context).colorScheme;
  final indent = agentTodayIndentOf(context);
  // Con letra grande caben los mismos datos, en más renglones.
  final isLarge = MediaQuery.textScalerOf(context).scale(100) > 115;
  final label = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: showAllText ? null : 5,
        overflow: showAllText ? TextOverflow.visible : TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: touch ? 15 : 14.5,
          height: 1.25,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: scheme.onSurface,
        ),
      ),
      if (facts.isNotEmpty) ...[
        const SizedBox(height: 2),
        AgentTodayFacts(
          facts: facts,
          urgentFirst: showAllText,
          maxLines: showAllText
              ? null
              : (facts.any((fact) => fact.step) ? 3 : factLines) +
                  (isLarge ? 1 : 0),
        ),
      ],
    ],
  );
  Widget row({bool stack = false}) => Row(
        children: [
          if (leading != null)
            SizedBox(width: indent, child: leading)
          else
            AgentTodayLineIcon(icon, color: iconColor),
          Expanded(child: label),
          if (button != null && !stack) ...[
            const SizedBox(width: 12),
            button,
          ],
        ],
      );
  return Padding(
    padding: EdgeInsets.symmetric(
      horizontal: AISurface.inset,
      vertical: touch ? 8 : 11,
    ),
    child: button == null || isArrow
        ? row()
        : LayoutBuilder(
            builder: (context, constraints) {
              // Con letra grande, o con la barra al mínimo, el botón baja antes
              // de que el texto quede de a una palabra por renglón.
              final text = showAllText || isLarge ? 148 : 110;
              final minimum = indent +
                  12 +
                  MediaQuery.textScalerOf(context)
                      .scale(agentTodayButtonWidth(touch: touch) + text);
              if (constraints.maxWidth >= minimum) return row();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  row(stack: true),
                  const SizedBox(height: 6),
                  button,
                ],
              );
            },
          ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.card,
    required this.hasFace,
    required this.item,
    required this.line,
    required this.handlers,
    required this.first,
    required this.showAllText,
    required this.isMain,
    this.leadSurface,
    this.button,
  });

  final AgentTodayCard card;
  final Widget? button;

  /// La que toca ahora va sobre este color. [isMain]: de sus pasos, el primero.
  final Color? leadSurface;
  final bool isMain;

  /// A la izquierda va quién la tiene.
  final bool hasFace;
  final AgentTodayItem item;
  final AgentTodayLine line;
  final AgentTodayHandlers handlers;
  final bool first;
  final bool showAllText;

  @override
  Widget build(BuildContext context) {
    final touch = handlers.touch;
    final primary = line.primary;
    final isLead = leadSurface != null && isMain;
    // «Sin respuesta desde hoy 11:00» ya dice «hoy 11:00».
    bool isWhy(AgentTodayFact fact) =>
        isLead && RowSearch(fact.text).matches([line.label]);
    final why = line.facts.where(isWhy).firstOrNull;
    final facts = [
      ...handlers.whoseFacts(item),
      // La primera parte diciendo por qué es la primera.
      if (isLead)
        AgentTodayFact(
          line.label,
          step: true,
          urgent: why?.urgent ?? false,
          good: why?.good ?? false,
        ),
      for (final fact in line.facts)
        if (!isWhy(fact)) fact,
    ];
    final isArrow = button == null &&
        !isLead &&
        agentTodayHasSheet(item) &&
        (handlers.isQuiet || handlers.isShort && (primary?.looks ?? false));
    if (first && hasFace && handlers.passingKey == card.key) {
      return _passing(context);
    }
    final content = agentTodayRow(
      context,
      icon: first && !handlers.isQuiet ? line.icon : null,
      title: isLead ? line.heading ?? line.title : line.title,
      facts: facts,
      touch: touch,
      showAllText: showAllText,
      // Con cinco a la vista, cada una puede decir todo lo suyo.
      factLines: handlers.isShort ? 3 : 2,
      isArrow: isArrow,
      leading: !first || !hasFace
          ? null
          : handlers.isChoosing
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 5),
                    child: TodayCheck(on: handlers.chosen.contains(card.key)),
                  ),
                )
              : TodayHolderButton(
                  holder: item.assignee,
                  claude: item.claude,
                  icon: line.icon,
                  about: line.title,
                  open: false,
                  onDark: leadSurface == null
                      ? null
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  onTap: () => handlers.onFace!(card),
                ),
      button: primary == null || handlers.isChoosing
          ? null
          : isArrow
              ? const _Arrow()
              : button ??
                  Builder(
                    builder: (anchor) => AIRowButton(
                      key: ValueKey('agent-today-run-${item.key}'),
                      label: primary.label,
                      // Mientras Claude lo arma, nadie lo hace dos veces; la
                      // fila se abre igual.
                      busy: handlers.isBusy(item.key) ||
                          (item.claude?.isWorking ?? false),
                      touch: touch,
                      width: handlers.buttonWidth,
                      background: isLead
                          ? Theme.of(context).colorScheme.onSurface
                          : null,
                      foreground: isLead ? leadSurface : null,
                      semanticLabel: '${primary.label}: ${line.title}',
                      onPressed: () => handlers.onRun(item, primary, anchor),
                    ),
                  ),
    );
    if (!agentTodayHasSheet(item)) return content;
    final last = handlers.lastKey == item.key;
    final choose = hasFace ? handlers.onChoose : null;
    return Ink(
      color: last ? Theme.of(context).colorScheme.surfaceContainerLow : null,
      child: Semantics(
        button: true,
        onLongPressHint: choose == null ? 'Más opciones' : 'Elegir varias',
        checked:
            handlers.isChoosing ? handlers.chosen.contains(card.key) : null,
        child: InkWell(
          onTap: handlers.isChoosing
              ? choose == null
                  ? null
                  : () => choose(card)
              : handlers.tapOf(item, line, context),
          onLongPress: () =>
              choose == null ? handlers.onMore(item) : choose(card),
          onSecondaryTap: () => handlers.onMore(item),
          child: content,
        ),
      ),
    );
  }

  /// Mientras se elige a quién: las personas van en la misma fila, donde estaban
  /// sus datos y su botón. Abrir otro bloque debajo repetía los nombres y corría
  /// la lista (dueño, 2026-12-29). Tocarla de nuevo la deja como estaba.
  Widget _passing(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = handlers.touch;
    return InkWell(
      onTap: () => handlers.onFace!(card),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            AISurface.inset, touch ? 8 : 11, AISurface.inset, touch ? 6 : 11),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: agentTodayIndentOf(context),
            child: TodayHolderButton(
              holder: item.assignee,
              claude: item.claude,
              icon: line.icon,
              about: line.title,
              open: true,
              onDark: leadSurface == null ? null : scheme.onSurfaceVariant,
              onTap: () => handlers.onFace!(card),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TodayAssignPanel(
                  key: ValueKey('today-assign-${card.key}'),
                  cards: [card],
                  clock: () => handlers.now,
                  // Con el equipo, mantenerla apretada elige varias. En una que
                  // se abre directo no quedaba cómo llegar a «Después» ni a «No
                  // corresponde».
                  onMore: () {
                    handlers.onFace!(card);
                    handlers.onMore(item);
                  },
                  header: Padding(
                    padding: EdgeInsets.only(bottom: touch ? 1 : 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          line.title,
                          style: TextStyle(
                            fontSize: touch ? 15 : 14.5,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.1,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Asignar a',
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.4,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                TodayAskBox(
                  item: card.item,
                  now: handlers.now,
                  place: TodayAskPlace.holder,
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Los colores de una fila puesta sobre el color del marco de la app.
ThemeData _onShell(BuildContext context, Color surface) {
  final theme = Theme.of(context);
  final roles = VinabikeThemeRoles.of(context);
  final shell = roles.shell;
  Color over(double amount) =>
      Color.lerp(surface, shell.mutedForeground, amount)!;
  VinabikeSemanticTone light(VinabikeSemanticTone tone) => VinabikeSemanticTone(
        accent: Color.lerp(tone.accent, shell.foreground, .5)!,
        onAccent: tone.onAccent,
        container: tone.container,
        onContainer: tone.onContainer,
        border: tone.border,
      );
  return theme.copyWith(
    colorScheme: theme.colorScheme.copyWith(
      brightness: Brightness.dark,
      surface: over(.1),
      onSurface: shell.foreground,
      onSurfaceVariant: shell.mutedForeground,
      outlineVariant: over(.34),
      surfaceContainerLow: over(.12),
      surfaceContainerHigh: over(.24),
      surfaceContainerHighest: over(.32),
    ),
    extensions: [
      for (final extension in theme.extensions.values)
        if (extension is! VinabikeThemeRoles) extension,
      roles.copyWith(
        warning: light(roles.warning),
        success: light(roles.success),
      ),
    ],
  );
}

/// La fila entera se toca: a la derecha termina donde los botones.
class _Arrow extends StatelessWidget {
  const _Arrow();

  @override
  Widget build(BuildContext context) => Icon(
        Icons.chevron_right,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
}

/// Lo que hace que convenga ahora: un cupón, y hasta cuándo sirve.
class _GoodChip extends StatelessWidget {
  const _GoodChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 9),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: shell.positiveContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.confirmation_number_outlined,
              size: 16, color: shell.positive),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: shell.positive,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// El segundo renglón conserva el paso que falta, la plata y lo que apura.
class AgentTodayFacts extends StatelessWidget {
  const AgentTodayFacts({
    super.key,
    required this.facts,
    required this.maxLines,
    this.urgentFirst = false,
  });

  final List<AgentTodayFact> facts;
  final int? maxLines;
  final bool urgentFirst;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final urgent = VinabikeThemeRoles.of(context).warning;
    final ink = Theme.of(context).brightness == Brightness.dark
        ? urgent.accent
        : urgent.onContainer;
    final ordered = [
      for (final fact in facts)
        if (fact.step) fact,
      if (urgentFirst)
        for (final fact in facts)
          if (fact.urgent && !fact.money && !fact.step) fact,
      for (final fact in facts)
        if (fact.money) fact,
      if (!urgentFirst)
        for (final fact in facts)
          if (fact.urgent && !fact.money && !fact.step) fact,
      for (final fact in facts)
        if (!fact.urgent && !fact.money && !fact.step) fact,
    ];
    return AgentTodayWhole(
      maxLines: maxLines,
      style: TextStyle(
        fontSize: 12.8,
        height: 1.4,
        color: scheme.onSurfaceVariant,
      ),
      spans: [
        for (final (index, fact) in ordered.indexed)
          TextSpan(
            text: index == 0 ? agentTodaySentence(fact.text) : fact.text,
            style: fact.money
                ? TextStyle(
                    color: scheme.onSurface,
                    // Pesa lo que cambia; en cuánto queda se lee al lado.
                    fontWeight: index == 0 ? FontWeight.w700 : FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )
                : fact.urgent
                    ? TextStyle(color: ink, fontWeight: FontWeight.w600)
                    : fact.good
                        ? TextStyle(
                            color:
                                VinabikeThemeRoles.of(context).success.accent,
                            fontWeight: FontWeight.w600)
                        : null,
          ),
      ],
    );
  }
}

/// Varios datos en [maxLines] renglones, sin cortar ninguno: el que no cabe se
/// va entero. En su ficha están todos, y un «lista d…» no dice nada.
class AgentTodayWhole extends StatelessWidget {
  const AgentTodayWhole({
    super.key,
    required this.spans,
    required this.style,
    required this.maxLines,
  });

  final List<TextSpan> spans;
  final TextStyle style;

  /// Nulo: todos los que haga falta.
  final int? maxLines;

  TextSpan _first(int count) => TextSpan(children: [
        for (final (index, span) in spans.take(count).indexed) ...[
          if (index > 0) const TextSpan(text: ' · '),
          span,
        ],
      ]);

  Widget _text(int count) => Text.rich(
        _first(count),
        maxLines: maxLines,
        overflow:
            maxLines == null ? TextOverflow.visible : TextOverflow.ellipsis,
        style: style,
        // Quien escucha la pantalla los oye todos.
        semanticsLabel:
            count == spans.length ? null : _first(spans.length).toPlainText(),
      );

  @override
  Widget build(BuildContext context) {
    final lines = maxLines;
    if (lines == null || spans.length < 2) return _text(spans.length);
    final base = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: lines,
      );
      var count = spans.length;
      for (; count > 1; count--) {
        painter
          ..text = TextSpan(style: base, children: [_first(count)])
          ..layout(maxWidth: box.maxWidth);
        if (!painter.didExceedMaxLines) break;
      }
      painter.dispose();
      return _text(count);
    });
  }
}

/// Lo que se dijo en el chat, con sus palabras: quién, cuándo y qué.
class AgentTodayMessages extends StatelessWidget {
  const AgentTodayMessages({
    super.key,
    required this.item,
    required this.messages,
    required this.now,
    required this.background,
    required this.foreground,
    required this.muted,
    required this.rule,
    this.padding = const EdgeInsets.fromLTRB(13, 10, 13, 11),
  });

  final AgentTodayItem item;
  final List<AgentTodayMessage> messages;
  final DateTime now;

  /// Con el margen de la superficie cuando la ocupa entera.
  final EdgeInsets padding;
  final Color background;
  final Color foreground;
  final Color muted;
  final Color rule;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, message) in messages.indexed) ...[
            if (index > 0)
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(vertical: 8),
                color: rule,
              ),
            Text(
              agentTodayMessageLabel(message, item, now: now),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              message.text,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.3, height: 1.4, color: foreground),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo que toca ahora, sobre el color del marco de la app.
class AgentTodayLeadCard extends StatelessWidget {
  const AgentTodayLeadCard({
    super.key,
    required this.card,
    required this.handlers,
  });

  final AgentTodayCard card;
  final AgentTodayHandlers handlers;

  @override
  Widget build(BuildContext context) {
    final item = card.item;
    final line = agentTodayLine(item, now: handlers.now);
    final roles = VinabikeThemeRoles.of(context);
    final shell = roles.shell;
    final dark = roles.brightness == Brightness.dark;
    final surface = dark ? shell.raised : shell.canvas;
    final box = dark ? shell.canvas : shell.raised;
    final muted = shell.mutedForeground;
    final change = line.change;
    final money = line.money == null || change != null
        ? null
        : [jobStepMoney(line.money!), line.moneyNote].nonNulls.join(' ');
    final corner = money ?? item.job?.number;
    final note = todayNoteOf(item);
    final facts = [
      for (final fact in handlers.whoseFacts(item)) fact.text,
      for (final fact in line.facts)
        // El motivo, el monto y lo que se abre ya tienen su lugar.
        if (!fact.money &&
            !fact.inBody &&
            !fact.good &&
            fact.text.toLowerCase() != line.label.toLowerCase())
          fact.text,
    ].join(' · ');
    final messages = agentTodayMessages(item);
    final lack = agentTodayLack(item);
    if (handlers.isShort) {
      // Una fila más, destacada: lo suyo entero está en su ficha, a un toque.
      return Material(
        color: surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: dark ? BorderSide(color: shell.edge) : BorderSide.none,
        ),
        child: Theme(
          data: _onShell(context, surface),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AgentTodayCardRows(
                card: card,
                handlers: handlers,
                leadSurface: surface,
              ),
              // Quien la retira está en el mesón: es ahora o no se le ofrece.
              if (lack != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AISurface.inset, 0, AISurface.inset, 12),
                  child: AgentTodayPendingBox(
                    lack: lack,
                    limit: 4,
                    background: box,
                    foreground: shell.foreground,
                    muted: muted,
                    linkColor: shell.foreground,
                    touch: handlers.touch,
                    onAdd: handlers.isBusy(item.key)
                        ? null
                        : (button) => handlers.onRun(item, button, context),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Material(
      color: surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: dark ? BorderSide(color: shell.edge) : BorderSide.none,
      ),
      child: InkWell(
        onTap: agentTodayHasSheet(item)
            ? handlers.tapOf(item, line, context)
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset,
            vertical: 14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      line.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: muted,
                      ),
                    ),
                  ),
                  if (corner != null)
                    Text(
                      corner,
                      style: TextStyle(
                        fontSize: money == null ? 12.5 : 16,
                        fontWeight:
                            money == null ? FontWeight.w600 : FontWeight.w700,
                        color: money == null ? muted : shell.foreground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                line.heading ?? line.title,
                style: TextStyle(
                  fontSize: 19,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.35,
                  color: shell.foreground,
                ),
              ),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  agentTodaySentence(facts),
                  style: TextStyle(fontSize: 13, height: 1.4, color: muted),
                ),
              ],
              for (final fact in line.facts)
                if (fact.good &&
                    fact.text.toLowerCase() != line.label.toLowerCase())
                  _GoodChip(text: agentTodaySentence(fact.text)),
              if (note != null) ...[
                const SizedBox(height: 10),
                TodayNote(note, foreground: shell.foreground),
              ],
              if (change != null) ...[
                const SizedBox(height: 12),
                _ChangeBox(
                  change: change,
                  background: box,
                  foreground: shell.foreground,
                  muted: muted,
                ),
              ],
              if (messages.isNotEmpty) ...[
                const SizedBox(height: 10),
                AgentTodayMessages(
                  item: item,
                  messages: messages,
                  now: handlers.now,
                  background: box,
                  foreground: shell.foreground,
                  muted: muted,
                  rule: Color.lerp(box, muted, 0.22)!,
                ),
              ],
              if (lack != null) ...[
                const SizedBox(height: 10),
                AgentTodayPendingBox(
                  lack: lack,
                  limit: 4,
                  background: box,
                  foreground: shell.foreground,
                  muted: muted,
                  linkColor: shell.foreground,
                  touch: handlers.touch,
                  onAdd: handlers.isBusy(item.key)
                      ? null
                      : (button) => handlers.onRun(item, button, context),
                ),
              ],
              for (final step in card.before) _step(context, step, surface),
              const SizedBox(height: 13),
              _buttons(context, line, surface: surface, muted: muted),
              for (final step in card.after) _step(context, step, surface),
            ],
          ),
        ),
      ),
    );
  }

  /// Otra cosa de este mismo trabajo, con su propio botón. No detiene a la de
  /// la tarjeta.
  Widget _step(BuildContext context, AgentTodayItem item, Color surface) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final line = agentTodayLine(item, now: handlers.now, inCard: true);
    final primary = line.primary;
    final facts = [for (final fact in line.facts) fact.text].join(' · ');
    final edge = Color.lerp(surface, shell.mutedForeground, 0.28)!;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.only(top: 11),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: edge))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.title,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: shell.foreground,
                  ),
                ),
                if (facts.isNotEmpty)
                  Text(
                    agentTodaySentence(facts),
                    style: TextStyle(
                      fontSize: 12.8,
                      height: 1.4,
                      color: shell.mutedForeground,
                    ),
                  ),
              ],
            ),
          ),
          if (primary != null) ...[
            const SizedBox(width: 12),
            Builder(
              builder: (anchor) => AIRowButton(
                key: ValueKey('agent-today-run-${item.key}'),
                label: primary.label,
                busy: handlers.isBusy(item.key),
                touch: handlers.touch,
                width: handlers.buttonWidth,
                background: Color.lerp(surface, shell.mutedForeground, 0.2),
                foreground: shell.foreground,
                semanticLabel: '${primary.label}: ${line.title}',
                onPressed: () => handlers.onRun(item, primary, anchor),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buttons(
    BuildContext context,
    AgentTodayLine line, {
    required Color surface,
    required Color muted,
  }) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final item = card.item;
    final touch = handlers.touch;
    final busy = handlers.isBusy(item.key) || (item.claude?.isWorking ?? false);
    final height = touch ? 48.0 : 36.0;
    final text = aiButtonText(context, touch ? 15 : 14, FontWeight.w700);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(11),
    );
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 9,
            runSpacing: 8,
            children: [
              if (line.primary case final primary?)
                Builder(
                  builder: (anchor) => FilledButton(
                    key: ValueKey('agent-today-run-${item.key}'),
                    onPressed: busy
                        ? null
                        : () => handlers.onRun(item, primary, anchor),
                    style: FilledButton.styleFrom(
                      backgroundColor: shell.foreground,
                      foregroundColor: surface,
                      disabledBackgroundColor: muted,
                      disabledForegroundColor: surface,
                      visualDensity: VisualDensity.standard,
                      minimumSize: Size(AIRowButton.columnWidth, height),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: shape,
                      textStyle: text,
                    ),
                    child: AIButtonBody(
                      label: primary.label,
                      busy: busy,
                      color: surface,
                    ),
                  ),
                ),
              // Lo otro está en su ficha, a un toque.
              if (line.secondary case final secondary? when !handlers.isShort)
                Builder(
                  builder: (anchor) => OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => handlers.onRun(item, secondary, anchor),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: shell.foreground,
                      side: BorderSide(color: Color.lerp(surface, muted, 0.5)!),
                      visualDensity: VisualDensity.standard,
                      minimumSize: Size(AIRowButton.columnWidth, height),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      shape: shape,
                      textStyle: text?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    child: Text(secondary.label),
                  ),
                ),
            ],
          ),
        ),
        if (handlers.onFace case final onFace? when TodayTurn.canHand(card))
          TodayHolderButton(
            holder: item.assignee,
            claude: item.claude,
            about: line.title,
            open: handlers.passingKey == card.key,
            onDark: muted,
            onTap: () => onFace(card),
          ),
        // Todo lo suyo, con «Después» y «No corresponde». Si no hay nada más que
        // leer, sólo eso.
        if (agentTodayHasSheet(item))
          if (agentTodayTapOpensSheet(item, line))
            IconButton(
              key: ValueKey('agent-today-open-${item.key}'),
              tooltip: 'Abrir',
              padding: EdgeInsets.zero,
              // En la misma línea que las flechas y los botones de abajo.
              alignment: Alignment.centerRight,
              onPressed: () => handlers.onOpen(item),
              icon: Icon(Icons.chevron_right, color: muted),
            )
          else
            IconButton(
              key: ValueKey('agent-today-more-${item.key}'),
              tooltip: 'Más opciones',
              padding: EdgeInsets.zero,
              alignment: Alignment.centerRight,
              onPressed: () => handlers.onMore(item),
              icon: Icon(Icons.more_horiz, color: muted),
            ),
      ],
    );
  }
}

/// Lo que cambia de plata, antes de apretar: qué, cuánto más y en cuánto queda.
class _ChangeBox extends StatelessWidget {
  const _ChangeBox({
    required this.change,
    required this.background,
    required this.foreground,
    required this.muted,
  });

  final AgentTodayChange change;
  final Color background;
  final Color foreground;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    const figures = [FontFeature.tabularFigures()];
    final strong = TextStyle(
      fontWeight: FontWeight.w700,
      color: foreground,
    );
    final price = change.from != null && change.to != null
        ? '${jobStepMoney(change.from!)} → ${jobStepMoney(change.to!)}'
        : null;
    final after = change.totalAfter;
    final before = change.totalBefore;
    final amount = change.amount;
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  price == null ? change.name : '${change.name}  $price',
                  style: TextStyle(
                    fontSize: 13.3,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                    fontFeatures: figures,
                  ),
                ),
                if (after != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: before == null
                              ? 'Queda en '
                              : 'Total ${jobStepMoney(before)} → ',
                        ),
                        TextSpan(text: jobStepMoney(after), style: strong),
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: muted,
                      fontFeatures: figures,
                    ),
                  ),
              ],
            ),
          ),
          if (amount != null) ...[
            const SizedBox(width: 12),
            Text(
              '${amount < 0 ? '−' : '+'}${jobStepMoney(amount.abs())}',
              style: strong.copyWith(
                fontSize: 17,
                letterSpacing: -0.2,
                fontFeatures: figures,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
