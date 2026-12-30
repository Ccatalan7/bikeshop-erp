import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:provider/provider.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../ai_assistant/widgets/agent_today_card.dart' show AgentTodayFacts;
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../models/today_handoff.dart';
import '../models/today_turn.dart';
import '../services/today_handoff_service.dart';
import 'today_handoff_parts.dart';
import 'today_handoff_to.dart';

/// Lo que hace el mismo botón después de pasarlas, cuando quien se va usa el computador
/// del taller: cambiar a la cuenta de quien sigue, o cerrarlo.
typedef TodayHandoffNext = ({
  /// En el botón, después de «y»: «cambiar a Benito».
  String does,

  /// Sin nada marcado: «Cambiar a Benito».
  String label,

  /// Quién sigue en el computador. Nulo si se cierra.
  String? employeeId,
  VoidCallback go,
});

/// «Pasar pendientes»: lo de este turno ya marcado, a quién, y un botón.
///
/// Arriba va lo que está a medias, con la nota abierta: es lo que quien se va
/// sabe y el otro no. El orden no cambia mientras se elige, aunque la lista se
/// lea de nuevo; lo que llega nuevo aparece sin marcar. Cada cosa se revisa en la
/// base: lo que otro ya hizo o tomó no se pisa, y se dice.
class TodayHandoffPage extends StatefulWidget {
  const TodayHandoffPage({
    super.key,
    this.giverId,
    this.source = TodayHandoffSource.sheet,
    this.clock = DateTime.now,
    this.onClose,
    this.closeLabel = 'Volver a «Hoy»',
    this.shrinks = false,
    this.next,
  });

  /// Quien las pasa, si no es quien mira: la persona que marcó su salida.
  final String? giverId;
  final TodayHandoffSource source;
  final DateTime Function() clock;

  /// Nulo dentro del panel: vuelve a la lista.
  final VoidCallback? onClose;
  final String closeLabel;

  /// Mide lo que trae, y el botón va justo debajo: en una ventana.
  final bool shrinks;
  final TodayHandoffNext? next;

  @override
  State<TodayHandoffPage> createState() => _TodayHandoffPageState();
}

typedef _Sent = ({
  TodayHandoffResult result,
  TodayPerson person,
  DateTime day,
  List<String> cardKeys,
  Map<String, String> titles,
});

class _TodayHandoffPageState extends State<TodayHandoffPage> {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late final DateTime _openedAt = widget.clock();
  final _notes = <String, ({TextEditingController text, FocusNode focus})>{};
  final _openNotes = <String>{};
  final _picked = <String>{};

  /// El orden en que se vieron. Lo nuevo va al final de su parte.
  final _order = <String>[];
  final _sent = <_Sent>[];
  final _tries = TodayHandoffTries();
  TodayHandoffTo? _to;
  bool _started = false;

  /// Lo que casi nunca se pasa va plegado, cada parte en una línea.
  bool _showsCalm = false;
  bool _showsOthers = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _today.attach();
  }

  @override
  void dispose() {
    _today.detach();
    for (final (:text, :focus) in _notes.values) {
      text.dispose();
      focus.dispose();
    }
    super.dispose();
  }

  void _close() {
    if (widget.onClose case final close?) return close();
    context.read<RightToolbarService>().closeAssistantPage();
  }

  TodayPerson? _giver(TodayTeam team) =>
      team.person(widget.giverId) ?? team.viewer(phone: DeviceIdentity.isPhone);

  /// Al abrir, lo de este turno queda marcado y elegido quien sigue. Después
  /// sólo se suma lo nuevo, sin marcar.
  void _sync(AgentToday today, TodayTeam team) {
    final giver = _giver(team);
    final cards = [
      for (final card in today.cards)
        if (TodayTurn.canHand(card)) card,
    ];
    if (!_started) {
      _started = true;
      _to = TodayHandoffTo.first(team, giver: giver);
      _picked.addAll([
        for (final card in TodayTurn.suggested(today, giver: giver)) card.key,
      ]);
    }
    for (final card in cards) {
      if (_order.contains(card.key)) continue;
      _order.add(card.key);
      if (card.item.thing!.isStarted &&
          !TodayTurn.isAnothers(card, giver: giver)) {
        _openNotes.add(card.key);
      }
    }
  }

  ({TextEditingController text, FocusNode focus}) _noteOf(
    AgentTodayCard card,
  ) =>
      _notes.putIfAbsent(
        card.key,
        () => (
          text: TextEditingController(text: todayNoteOf(card.item)),
          focus: FocusNode(),
        ),
      );

  /// Abre su nota, lista para escribir.
  void _write(AgentTodayCard card) {
    setState(() {
      _picked.add(card.key);
      _openNotes.add(card.key);
    });
    _noteOf(card).focus.requestFocus();
  }

  /// A todos sólo se devuelve lo que tiene alguien.
  bool _can(AgentTodayCard card) => switch (_to) {
        null => true,
        TodayHandoffTo(:final person?) => TodayTurn.canTake(person, card),
        _ => card.items.any((item) => item.assignee?.id != null),
      };

  /// Los devuelve a la lista de todos.
  Future<void> _release(List<AgentTodayCard> cards) async {
    if (cards.isEmpty || _busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await TodayHandoffService.shared.release([
        for (final card in cards)
          for (final item in card.items)
            if (item.assignee?.id case final id?) id,
      ]);
      await _today.refresh();
      if (!mounted) return;
      setState(() {
        _picked.clear();
        _to = null;
      });
    } catch (_) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No se pudo devolver')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send(List<AgentTodayCard> cards, TodayPerson? giver) async {
    final person = _to?.person;
    final day = _to?.day;
    if (person == null || day == null || cards.isEmpty || _busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final now = widget.clock().toUtc();
    setState(() => _busy = true);
    try {
      final result = await _tries.assign(
        employeeId: person.employeeId,
        day: day,
        items: todayHandoffItems(cards, noteOf: (card) {
          final text = _notes[card.key]?.text.text.trim() ?? '';
          return text.isEmpty ? null : text;
        }),
        source: widget.source,
        fromId: giver?.employeeId,
        openedAt: _openedAt,
      );
      if (!mounted) return;
      final left = result.left.toSet();
      setState(() {
        _sent.add((
          result: result,
          person: person,
          day: day,
          cardKeys: [
            for (final card in cards)
              if (card.items.any((item) => left.contains(item.key))) card.key,
          ],
          titles: {
            for (final card in cards)
              for (final item in card.items)
                item.key: agentTodayLine(item, now: now).title,
          },
        ));
        _picked.clear();
      });
      unawaited(_today.refresh());
      // Lo que no se pasó se queda a la vista antes de seguir.
      if (result.skipped.isEmpty) widget.next?.go();
    } catch (_) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No se pudo pasar')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(_Sent sent) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await TodayHandoffService.shared.undo(sent.result.handoffId);
      if (!mounted) return;
      setState(() {
        _sent.remove(sent);
        _picked.addAll(sent.cardKeys);
      });
      unawaited(_today.refresh());
    } catch (_) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No se pudo deshacer')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final today = controller.today;
    final team = today?.team;
    if (today == null || team == null) {
      return controller.loadError == null && today == null
          ? const Center(child: BrandedLoading(size: 96))
          : Padding(
              padding: const EdgeInsets.all(12),
              child: TodayBigButton(
                label: widget.closeLabel,
                quiet: true,
                onPressed: _close,
              ),
            );
    }
    _sync(today, team);
    final giver = _giver(team);
    final now = widget.clock().toUtc();
    final sentKeys = {for (final sent in _sent) ...sent.cardKeys};
    final byKey = {
      for (final card in today.cards)
        if (TodayTurn.canHand(card)) card.key: card,
    };
    final cards = [
      for (final key in _order)
        if (byKey[key] case final card? when !sentKeys.contains(key)) card,
    ];
    final others = [
      for (final card in cards)
        if (TodayTurn.isAnothers(card, giver: giver) &&
            !(card.item.assignee?.isAlways ?? false))
          card,
    ];
    final free = [
      for (final card in cards)
        if (!others.contains(card)) card,
    ];
    final started = [
      for (final card in free)
        if (card.item.thing!.isStarted) card,
    ];
    final shift = [
      for (final card in free)
        if (!card.item.thing!.isStarted && card.item.thing!.isForThisShift)
          card,
    ];
    final calm = [
      for (final card in free)
        if (!card.item.thing!.isStarted && !card.item.thing!.isForThisShift)
          card,
    ];
    final picked = [
      for (final card in cards)
        if (_picked.contains(card.key) && _can(card)) card,
    ];

    // Sin nada de este turno por pasar, lo que tiene otro va a la vista.
    final showsOthers = _showsOthers || (started.isEmpty && shift.isEmpty);
    final folded = <(String, int, VoidCallback)>[
      if (others.isNotEmpty && !showsOthers)
        ('Las tiene otro', others.length, () => _showsOthers = true),
      if (calm.isNotEmpty && !_showsCalm)
        ('Con calma', calm.length, () => _showsCalm = true),
    ];

    Widget rows(List<AgentTodayCard> cards) => AISurface.rows(
          children: [
            for (final (index, card) in cards.indexed) ...[
              if (index > 0) const AISurfaceRule(),
              _row(card, giver: giver, now: now),
            ],
          ],
        );

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: widget.shrinks ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Flexible(
            fit: widget.shrinks ? FlexFit.loose : FlexFit.tight,
            child: ListView(
              key: const PageStorageKey('today-handoff'),
              shrinkWrap: widget.shrinks,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              children: [
                for (final sent in _sent)
                  TodayReceipt(
                    key: ValueKey('today-handoff-${sent.result.handoffId}'),
                    title: sent.cardKeys.isEmpty
                        ? 'No se pasó ninguna'
                        : '${sent.cardKeys.length} a ${sent.person.name}',
                    detail:
                        todayPersonWhen(sent.person, day: sent.day, now: now),
                    problems: [
                      for (final skipped in sent.result.skipped)
                        '${sent.titles[skipped.key] ?? 'Otra'}: '
                            '${todaySkipText(skipped, to: sent.person.name)}',
                    ],
                    busy: _busy,
                    onUndo: sent.cardKeys.isEmpty
                        ? null
                        : () => unawaited(_undo(sent)),
                  ),
                if (started.isNotEmpty) ...[
                  AISurfaceTitle(
                      title: 'A medias', trailing: '${started.length}'),
                  rows(started),
                ],
                if (shift.isNotEmpty) ...[
                  AISurfaceTitle(title: 'De hoy', trailing: '${shift.length}'),
                  rows(shift),
                ],
                if (others.isNotEmpty && showsOthers) ...[
                  AISurfaceTitle(
                      title: 'Las tiene otro', trailing: '${others.length}'),
                  rows(others),
                ],
                if (calm.isNotEmpty && _showsCalm) ...[
                  AISurfaceTitle(
                      title: 'Con calma', trailing: '${calm.length}'),
                  rows(calm),
                ],
                if (folded.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  AISurface.rows(children: [
                    for (final (index, (title, count, open))
                        in folded.indexed) ...[
                      if (index > 0) const AISurfaceRule(),
                      _FoldedRow(
                        title: title,
                        count: count,
                        onTap: () => setState(open),
                      ),
                    ],
                  ]),
                ],
                if (cards.isEmpty && _sent.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Text(
                      'Nada por pasar',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          _bar(team, giver: giver, picked: picked, cards: cards, now: now),
        ],
      ),
    );
  }

  Widget _bar(
    TodayTeam team, {
    required TodayPerson? giver,
    required List<AgentTodayCard> picked,
    required List<AgentTodayCard> cards,
    required DateTime now,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final to = _to;
    final person = to?.person;
    // Nada más por marcar, o ya se pasaron y no queda nada marcado.
    final leaves = cards.isEmpty || (_sent.isNotEmpty && picked.isEmpty);
    final everyone = to?.isEveryone ?? false;
    final next = widget.next;
    final button = leaves
        ? TodayBigButton(
            key: const ValueKey('today-handoff-close'),
            label: next?.label ?? widget.closeLabel,
            quiet: next == null,
            onPressed: next?.go ?? _close,
          )
        : TodayBigButton(
            key: const ValueKey('today-handoff-send'),
            label: to == null || picked.isEmpty
                ? 'Nada marcado'
                : everyone
                    ? 'Devolver ${picked.length} a la lista'
                    : person!.employeeId == giver?.employeeId && person.isMe
                        ? 'Dejarme ${picked.length}'
                        : next == null
                            ? 'Pasar ${picked.length} a ${person.name}'
                            // Al que sigue en el computador se lo nombra una vez.
                            : next.employeeId == person.employeeId
                                ? 'Pasar ${picked.length} y ${next.does}'
                                : 'Pasar ${picked.length} a ${person.name} '
                                    'y ${next.does}',
            busy: _busy,
            onPressed: to == null || picked.isEmpty
                ? null
                : () => unawaited(
                    everyone ? _release(picked) : _send(picked, giver)),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: leaves
              ? button
              : TodayHandoffFooter(
                  team: team,
                  giver: giver,
                  to: to,
                  now: now,
                  offersEveryone: everyone ||
                      cards.any((card) =>
                          _picked.contains(card.key) &&
                          card.item.assignee?.id != null),
                  onChanged: (to) => setState(() => _to = to),
                  button: button,
                ),
        ),
      ),
    );
  }

  Widget _row(
    AgentTodayCard card, {
    required TodayPerson? giver,
    required DateTime now,
  }) {
    final can = _can(card);
    final on = can && _picked.contains(card.key);
    final line = agentTodayLine(card.item, now: now);
    final person = _to?.person;
    return _HandoffRow(
      key: ValueKey('today-handoff-row-${card.key}'),
      title: line.title,
      facts: [
        if (!can)
          AgentTodayFact(person == null
              ? 'no la tiene nadie'
              : '${person.name} no puede abrirla')
        else ...[
          ...todayHolderFacts(card.item, viewerId: giver?.employeeId, now: now),
          ...todayHandFacts(card.item, line: line),
        ],
      ],
      // Van con ella: también se hacen.
      along: [
        for (final item in card.items)
          if (item.key != card.item.key)
            agentTodayLine(item, now: now, inCard: true).title,
      ],
      on: on,
      enabled: can && !_busy,
      onToggle: () =>
          setState(() => on ? _picked.remove(card.key) : _picked.add(card.key)),
      onNote: _to?.isEveryone ?? false ? null : () => _write(card),
      note: on && _openNotes.contains(card.key)
          ? TodayNoteField(
              key: ValueKey('today-handoff-note-${card.key}'),
              controller: _noteOf(card).text,
              focusNode: _noteOf(card).focus,
              about: line.title,
            )
          : null,
    );
  }
}

/// Una fila que se marca. La casilla marca y desmarca; tocar el texto de una
/// marcada abre su nota, y el de una sin marcar la marca. Bajo el mouse o el
/// foco, un lápiz lo dice.
class _HandoffRow extends StatefulWidget {
  const _HandoffRow({
    super.key,
    required this.title,
    required this.facts,
    required this.along,
    required this.on,
    required this.enabled,
    required this.onToggle,
    required this.onNote,
    required this.note,
  });

  final String title;
  final List<AgentTodayFact> facts;

  /// Lo que se pasa junto con ella, por su nombre.
  final List<String> along;
  final bool on;
  final bool enabled;
  final VoidCallback onToggle;

  /// Nulo si no lleva nota: al devolverla a la lista de todos.
  final VoidCallback? onNote;
  final Widget? note;

  @override
  State<_HandoffRow> createState() => _HandoffRowState();
}

class _HandoffRowState extends State<_HandoffRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: _body(context),
        ),
      );

  Widget _body(BuildContext context) {
    final _HandoffRow(
      :title,
      :facts,
      :along,
      :on,
      :enabled,
      :onToggle,
      :onNote,
      :note
    ) = widget;
    final scheme = Theme.of(context).colorScheme;
    final muted = VinabikeThemeRoles.of(context).disabledForeground;
    final touch = todayTouch(context);
    final height = touch ? 58.0 : 50.0;
    const more = TextStyle(fontSize: 12.8, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          checked: on,
          enabled: enabled,
          label: [
            title,
            for (final fact in facts) fact.text,
            for (final name in along) 'con $name',
          ].join(', '),
          onTap: enabled ? onToggle : null,
          customSemanticsActions: {
            if (enabled && onNote != null)
              const CustomSemanticsAction(label: 'Agregar nota'): onNote,
          },
          excludeSemantics: true,
          child: Row(
            children: [
              InkWell(
                onTap: enabled ? onToggle : null,
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding:
                        const EdgeInsets.only(left: AISurface.inset, right: 13),
                    child: Center(child: TodayCheck(on: on, enabled: enabled)),
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: !enabled
                      ? null
                      : on
                          ? onNote ?? onToggle
                          : onToggle,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: height),
                    child: Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Opacity(
                              opacity: enabled ? 1 : 0.75,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: touch ? 15 : 14.5,
                                      height: 1.25,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.1,
                                      color: enabled ? scheme.onSurface : muted,
                                    ),
                                  ),
                                  if (facts.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    AgentTodayFacts(facts: facts, maxLines: 1),
                                  ],
                                  for (final name in along)
                                    Text(
                                      '+ $name',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: more.copyWith(
                                          color: scheme.onSurfaceVariant),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: enabled &&
                                  on &&
                                  onNote != null &&
                                  note == null &&
                                  (_hovered || _focused)
                              ? Tooltip(
                                  message: 'Agregar nota',
                                  child: Icon(Icons.edit_note,
                                      size: 23, color: scheme.onSurfaceVariant),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (note case final note?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset + 35, 0, AISurface.inset, 12),
            child: note,
          ),
      ],
    );
  }
}

/// Una parte plegada: su nombre y cuántas.
class _FoldedRow extends StatelessWidget {
  const _FoldedRow({
    required this.title,
    required this.count,
    required this.onTap,
  });

  final String title;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      expanded: false,
      label: '$title, $count',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: todayTouch(context) ? 48 : 42),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AISurface.inset),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.expand_more,
                    size: 20, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
