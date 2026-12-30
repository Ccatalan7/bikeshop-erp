import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/person_face.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/models/today_claude.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../ai_assistant/services/today_claude_service.dart';
import '../models/today_handoff.dart';
import '../models/today_turn.dart';
import '../services/today_handoff_service.dart';
import 'today_claude_face.dart';
import 'today_handoff_parts.dart';
import 'today_handoff_to.dart';

// Quién tiene cada cosa de «Hoy», a la vista en su fila (dueño, 2026-12-29:
// «¿qué pasó con poder asignarlos como tareas a otros usuarios…?»). La cara de
// quien la tiene va donde iba el ícono; vacía, no la tiene nadie. Tocarla abre
// ahí mismo a quién pasársela, y elegir a la persona ya la deja.

/// Lo que ocupa la cara, con el aire que la separa del texto.
const double todayFaceIndent = 46;
const double _face = 34;

/// Dice a las filas de «Hoy» que a la izquierda van caras: los íconos quedan en
/// la misma columna.
class TodayFaceColumn extends InheritedWidget {
  const TodayFaceColumn({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TodayFaceColumn>() != null;

  @override
  bool updateShouldNotify(TodayFaceColumn oldWidget) => false;
}

/// ¿Es de [person]? Lo que sólo puede hacer quien manda y nadie tiene, es suyo.
bool todayBelongsTo(
  AgentTodayCard card, {
  required TodayPerson person,
  required TodayPerson? viewer,
  required bool viewerIsOwner,
}) {
  final holder = card.item.assignee;
  if (holder != null) return holder.employeeId == person.employeeId;
  return viewerIsOwner &&
      person.employeeId == viewer?.employeeId &&
      card.items.any((item) => item.forOwner);
}

/// El equipo en una línea, arriba de la lista: quién está, hasta cuándo y cuántas
/// tiene, todo al lado de su cara. Tocar a alguien deja sólo lo suyo.
///
/// Eran tarjetas de 85 de alto (dueño, 2026-12-29: «esos blocks gigantes de cada
/// usuario… se come todo el espacio posible para lo de la lista»).
class TodayTeamStrip extends StatelessWidget {
  const TodayTeamStrip({
    super.key,
    required this.team,
    required this.viewer,
    required this.counts,
    required this.now,
    required this.onSelect,
    this.selectedId,
    this.claude = const [],
  });

  final TodayTeam team;
  final TodayPerson? viewer;

  /// Lo que tiene Claude. Sin nada, no ocupa un lugar.
  final List<TodayClaudeWork> claude;
  final Map<String, int> counts;
  final DateTime now;
  final String? selectedId;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    // Quien está, primero; quien mira, al final.
    int rank(TodayPerson person) => person.employeeId == viewer?.employeeId
        ? 2
        : person.isHere
            ? 0
            : 1;
    final people = team.crew..sort((a, b) => rank(a) - rank(b));
    final chips = [for (final person in people) _person(person)];
    if (claude.isNotEmpty) {
      // Quien mira va al final, después de Claude. A distancia no sale.
      final mine =
          viewer != null && people.lastOrNull?.employeeId == viewer!.employeeId
              ? 1
              : 0;
      chips.insert(chips.length - mine, _claude());
    }
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 6.0;
      // Primero con todo; si no cabe, con lo justo, y al final sólo el nombre.
      List<Widget> at(int level) => [
            for (final (index, chip) in chips.indexed) ...[
              if (index > 0) const SizedBox(width: gap),
              chip.build(level),
            ],
          ];
      for (final level in const [0, 1, 2]) {
        final width = chips.fold(
            gap * (chips.length - 1),
            (sum, chip) =>
                sum +
                TodayPersonChip.widthOf(context,
                    name: chip.name,
                    count: chip.count,
                    detail: chip.details[level]));
        if (width <= constraints.maxWidth) return Row(children: at(level));
      }
      // Con el mouse no se corre de lado: el último, que es quien mira, quedaba
      // donde no se llega. Con el dedo sí.
      if (!todayTouch(context) || !DeviceIdentity.isPhone) {
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final chip in chips) chip.build(2)],
        );
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: at(2)),
      );
    });
  }

  _StripChip _person(TodayPerson person) {
    final selected = person.employeeId == selectedId;
    final day = person.isHere ? team.day : person.day;
    return _StripChip(
      id: person.employeeId,
      face: PersonFace(
        id: person.userId ?? person.employeeId,
        name: person.name,
        size: TodayPersonChip.faceSize,
        here: person.isHere,
      ),
      name: person.employeeId == viewer?.employeeId && person.isMe
          ? 'Yo'
          : person.name,
      count: counts[person.employeeId] ?? 0,
      details: day == null
          ? const ['sin turno', 'sin turno', null]
          : person.isUnmarked(team.day, now: now)
              ? const ['sin marcar', 'sin marcar', null]
              : [
                  todayPersonWhen(person, day: day, now: now, short: true),
                  todayPersonSoon(person, day: day, now: now),
                  null,
                ],
      selected: selected,
      onTap: () => onSelect(selected ? null : person.employeeId),
    );
  }

  _StripChip _claude() {
    final ready = claude.where((work) => work.isReady).length;
    final selected = selectedId == todayClaudeId;
    final detail = ready > 0 ? 'por aprobar' : 'armando';
    return _StripChip(
      id: todayClaudeId,
      face: ClaudeFace(
          size: TodayPersonChip.faceSize, isWorking: ready < claude.length),
      name: 'Claude',
      count: ready > 0 ? ready : claude.length,
      details: [detail, detail, null],
      selected: selected,
      onTap: () => onSelect(selected ? null : todayClaudeId),
    );
  }
}

/// Uno de la línea del equipo, con lo que dice según cuánto quepa.
class _StripChip {
  const _StripChip({
    required this.id,
    required this.face,
    required this.name,
    required this.count,
    required this.details,
    required this.selected,
    required this.onTap,
  });

  final String id;
  final Widget face;
  final String name;
  final int count;
  final List<String?> details;
  final bool selected;
  final VoidCallback onTap;

  Widget build(int level) => TodayPersonChip(
        key: ValueKey('today-team-$id'),
        face: face,
        name: name,
        count: count,
        detail: details[level],
        spoken: details.first,
        selected: selected,
        onTap: onTap,
      );
}

/// Alguien del taller en una línea: la cara y, al lado, su nombre y lo que hay que
/// saber de él. La misma pieza arriba de la lista y al elegir a quién pasarle algo.
class TodayPersonChip extends StatelessWidget {
  const TodayPersonChip({
    super.key,
    required this.face,
    required this.name,
    required this.onTap,
    this.count = 0,
    this.detail,
    this.spoken,
    this.selected = false,
    this.busy = false,
    this.dimmed = false,
  });

  static const double faceSize = 24;

  final Widget face;
  final String name;

  /// Cuántas cosas tiene. En cero no se dice.
  final int count;

  /// Cuándo está, o por qué no puede. Nulo si no cabe: lo dice [spoken].
  final String? detail;

  /// Lo mismo entero, para quien no lo ve y al dejar el mouse encima.
  final String? spoken;
  final bool selected;
  final bool busy;
  final bool dimmed;
  final VoidCallback? onTap;

  static const _name = TextStyle(fontSize: 13.4, fontWeight: FontWeight.w700);
  static const _small = TextStyle(
    fontSize: 12.4,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _badge = TextStyle(
    fontSize: 11.6,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Lo que mide de ancho, para saber cuánto cabe.
  static double widthOf(
    BuildContext context, {
    required String name,
    int count = 0,
    String? detail,
  }) {
    final base = DefaultTextStyle.of(context).style;
    double text(String value, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: base.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    final badge = text('$count', _badge) + 10;
    return 4 +
        faceSize +
        6 +
        text(name, _name) +
        (count == 0 ? 0 : 5 + (badge < 18 ? 18 : badge)) +
        (detail == null ? 0 : 6 + text(detail, _small)) +
        11 +
        // El borde, y lo que redondea cada texto.
        4;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = todayTouch(context);
    final full = spoken ?? detail;
    final radius = BorderRadius.circular(20);
    final chip = Ink(
      height: touch ? 38 : 32,
      padding: const EdgeInsets.only(left: 4, right: 11),
      decoration: BoxDecoration(
        color: selected ? scheme.surfaceContainerHigh : scheme.surface,
        borderRadius: radius,
        border: Border.all(
          color: selected ? scheme.onSurface : scheme.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(
          dimension: faceSize,
          child: busy
              ? const Padding(
                  padding: EdgeInsets.all(4),
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : face,
        ),
        const SizedBox(width: 6),
        Text(name, maxLines: 1, style: _name.copyWith(color: scheme.onSurface)),
        if (count > 0) ...[
          const SizedBox(width: 5),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 8),
                child: Text(
                  '$count',
                  textAlign: TextAlign.center,
                  style: _badge.copyWith(height: 1.2, color: scheme.onSurface),
                ),
              ),
            ),
          ),
        ],
        if (detail case final detail?) ...[
          const SizedBox(width: 6),
          Text(detail,
              maxLines: 1,
              style: _small.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ]),
    );
    final button = Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: [name, if (count > 0) '$count', if (full != null) full].join(', '),
      excludeSemantics: true,
      child: Opacity(
        opacity: dimmed ? .45 : 1,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            // Con el dedo se toca en 48 aunque se vea más bajo.
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: touch ? 5 : 0),
              child: chip,
            ),
          ),
        ),
      ),
    );
    return full == null || detail == full
        ? button
        : Tooltip(message: full, excludeFromSemantics: true, child: button);
  }
}

/// La cara de quien la tiene. Mientras no la tiene nadie, qué es, en un círculo
/// a rayas: hay lugar para alguien.
class TodayHolderButton extends StatelessWidget {
  const TodayHolderButton({
    super.key,
    required this.holder,
    required this.about,
    required this.open,
    required this.onTap,
    this.icon,
    this.claude,
    this.onDark,
  });

  final TodayHolder? holder;

  /// Lo que tiene Claude de ella: mientras es suya, va su estrella.
  final TodayClaudeWork? claude;

  /// Qué es, mientras no la tiene nadie.
  final IconData? icon;

  /// De qué cosa es, para quien no la ve.
  final String about;
  final bool open;
  final VoidCallback onTap;

  /// En la tarjeta oscura: el color del contorno vacío.
  final Color? onDark;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final holder = this.holder;
    final claude = this.claude;
    final isHis = claude?.isHis ?? false;
    final edge = onDark ?? roles.shell.mutedForeground;
    return Semantics(
      button: true,
      expanded: open,
      label: isHis
          ? 'La tiene Claude. Cambiar'
          : holder == null
              ? 'Nadie la tiene. Pasar «$about» a alguien'
              : 'La tiene ${holder.name}. Cambiar',
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('today-holder-$about'),
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: todayFaceIndent,
          height: 48,
          child: Align(
            alignment: Alignment.centerLeft,
            child: isHis
                ? ClaudeFace(
                    size: _face,
                    isWorking: claude!.isWorking,
                    onDark: onDark != null,
                  )
                : holder == null
                    ? TodayNobodyFace(
                        size: _face,
                        color: edge,
                        icon: icon ?? Icons.person_add_alt_outlined,
                      )
                    : PersonFace(
                        id: holder.userId ?? holder.employeeId ?? holder.name,
                        name: holder.name,
                        size: _face,
                      ),
          ),
        ),
      ),
    );
  }
}

/// Un círculo a rayas: lugar para alguien.
class TodayNobodyFace extends StatelessWidget {
  const TodayNobodyFace({
    super.key,
    required this.size,
    required this.color,
    this.icon,
  });

  final double size;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _Dashed(color),
        child: SizedBox.square(
          dimension: size,
          child: icon == null ? null : Icon(icon, size: 18, color: color),
        ),
      );
}

class _Dashed extends CustomPainter {
  const _Dashed(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final box = (Offset.zero & size).deflate(.8);
    const dashes = 14;
    const turn = 6.283185307179586 / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(box, i * turn, turn * .58, false, brush);
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color;
}

/// A quién pasarle [cards], ahí mismo: tocar a la persona ya las deja. Con una
/// sola, después se cambia el día o se le escribe una nota.
class TodayAssignPanel extends StatefulWidget {
  const TodayAssignPanel({
    super.key,
    required this.cards,
    this.header,
    this.onMore,
    this.onPassed,
    this.clock = DateTime.now,
  });

  final List<AgentTodayCard> cards;

  /// Qué se asigna. La nota se abre a su derecha: entre los nombres se caía
  /// sola a otra línea en el teléfono.
  final Widget? header;

  /// Su ficha, con lo demás que se puede hacer.
  final VoidCallback? onMore;

  /// Quedaron. Con varias, la elección termina ahí.
  final VoidCallback? onPassed;
  final DateTime Function() clock;

  @override
  State<TodayAssignPanel> createState() => _TodayAssignPanelState();
}

class _TodayAssignPanelState extends State<TodayAssignPanel> {
  late final DateTime _openedAt = widget.clock();
  late final _note = TextEditingController(
    text:
        widget.cards.length == 1 ? todayNoteOf(widget.cards.single.item) : null,
  );
  final _tries = TodayHandoffTries();
  String? _busyId;

  /// La nota se escribe pocas veces: hasta pedirla, es sólo su botón.
  late bool _showsNote = _note.text.isNotEmpty;

  bool get _isOne => widget.cards.length == 1;
  TodayHolder? get _holder => _isOne ? widget.cards.single.item.assignee : null;

  @override
  void initState() {
    super.initState();
    _note.addListener(_noteChanged);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _noteChanged() => setState(() {});

  Future<void> _pass(
    TodayPerson person,
    DateTime day, {
    required TodayPerson? giver,
  }) async {
    if (_busyId != null) return;
    final today = context.read<AgentTodayController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String text, {VoidCallback? undo}) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(text),
        action: undo == null
            ? null
            : SnackBarAction(label: 'Deshacer', onPressed: undo),
      ));
    final cards = [
      for (final card in widget.cards)
        if (TodayTurn.canTake(person, card)) card,
    ];
    setState(() => _busyId = person.employeeId);
    try {
      final note = _note.text.trim();
      final result = await _tries.assign(
        employeeId: person.employeeId,
        day: day,
        items: todayHandoffItems(
          // Lo que su cuenta no abre se queda donde estaba.
          cards,
          noteOf: (_) => note.isEmpty ? null : note,
        ),
        source: _isOne ? TodayHandoffSource.row : TodayHandoffSource.sheet,
        fromId: giver?.employeeId,
        openedAt: _openedAt,
      );
      final skipped = result.skipped.firstOrNull;
      if (result.left.isEmpty) {
        final why = skipped == null
            ? 'ya está hecha'
            : todaySkipText(skipped, to: person.name);
        say('No quedó: $why');
      } else {
        final count = cards.length;
        final name = person.isMe && person.employeeId == giver?.employeeId
            ? 'La tienes tú'
            : _isOne
                ? '${person.name} la tiene'
                : '$count para ${person.name}';
        say(
          skipped == null
              ? name
              : '$name · 1 no: ${todaySkipText(skipped, to: person.name)}',
          undo: () => unawaited(TodayHandoffService.shared
              .undo(result.handoffId)
              .then((_) => today.refresh(),
                  onError: (_) => say('No se pudo deshacer'))),
        );
        widget.onPassed?.call();
      }
      await today.refresh();
    } catch (_) {
      say('No se pudo pasar');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _release() async {
    if (_busyId != null) return;
    final today = context.read<AgentTodayController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busyId = '');
    try {
      final held = [
        for (final card in widget.cards)
          for (final item in card.items)
            if (item.assignee?.id case final id?) id,
      ];
      final his = [for (final work in todayClaudeHas(widget.cards)) work.id];
      if (his.isNotEmpty) await TodayClaudeService.shared.drop(his);
      if (held.isNotEmpty) await TodayHandoffService.shared.release(held);
      await today.refresh();
    } catch (_) {
      messenger?.showSnackBar(
          const SnackBar(content: Text('No se pudo dejar sin nadie')));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final team = context.watch<AgentTodayController>().today?.team;
    if (team == null) return const SizedBox.shrink();
    final now = widget.clock().toUtc();
    final giver = team.viewer(phone: DeviceIdentity.isPhone);
    final holder = _holder;
    final has = team.person(holder?.employeeId);
    final day = holder?.day ?? has?.day;
    final days = has == null || holder?.id == null
        ? const <DateTime>[]
        : TodayHandoffTo.daysOf(has, today: team.day);
    final note = _note.text.trim();
    final noteChanged =
        holder?.id != null && note != (holder!.note ?? '') && has != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.header case final header?)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: header),
            if (_isOne && !_showsNote) _noteButton(),
            if (widget.onMore case final more?)
              _iconButton(
                key: ValueKey('today-assign-more-${widget.cards.first.key}'),
                icon: Icons.more_horiz,
                label: 'Más opciones',
                onTap: more,
              ),
          ]),
        _faces(team, giver: giver, now: now),
        if (_isOne) ...[
          if (days.length > 1) ...[
            const SizedBox(height: 9),
            Wrap(spacing: 7, runSpacing: 7, children: [
              for (final one in days)
                TodayChoice(
                  key: ValueKey('today-assign-day-${one.day}'),
                  label: _capital(todayDayName(one, now: now)),
                  selected: one == day,
                  onTap: _busyId != null || one == day
                      ? null
                      : () => unawaited(_pass(has!, one, giver: giver)),
                ),
            ]),
          ],
          if (_showsNote) const SizedBox(height: 8),
          if (_showsNote)
            Row(children: [
              Expanded(
                child: TodayNoteField(
                  key: const ValueKey('today-assign-note'),
                  controller: _note,
                  about:
                      agentTodayLine(widget.cards.single.item, now: now).title,
                  onSubmitted: noteChanged
                      ? () =>
                          unawaited(_pass(has, day ?? team.day, giver: giver))
                      : null,
                ),
              ),
              if (noteChanged) ...[
                const SizedBox(width: 8),
                TextButton(
                  key: const ValueKey('today-assign-note-save'),
                  onPressed: _busyId != null
                      ? null
                      : () =>
                          unawaited(_pass(has, day ?? team.day, giver: giver)),
                  child: const Text('Guardar'),
                ),
              ],
            ]),
        ],
      ],
    );
  }

  Widget _faces(
    TodayTeam team, {
    required TodayPerson? giver,
    required DateTime now,
  }) {
    final viewerId = giver?.employeeId;
    final people = [
      // A quien le toca lo que deje va primero.
      ...team.crew.where((person) => person.employeeId == giver?.nextId),
      ...team.crew.where((person) =>
          person.employeeId != giver?.nextId && person.employeeId != viewerId),
    ];
    final today = context.read<AgentTodayController>().today;
    final hasClaude = TodayClaudeChoice.isOffered(today, widget.cards);
    final hasNobody =
        _holder?.id != null || todayClaudeHas(widget.cards).isNotEmpty;
    final hasNote = widget.header == null && _isOne && !_showsNote;
    // Quien mira va al final. A distancia no sale: manda y no recibe.
    final last = giver != null && !giver.isRemote ? giver : null;
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 6.0;
      // En una línea con sus datos; si no cabe, sólo los nombres.
      final width = [
        for (final person in [...people, if (last != null) last])
          TodayPersonChip.widthOf(context,
              name: _nameOf(person, giver: giver),
              detail: _detailOf(person, giver: giver, now: now)),
        if (hasClaude)
          TodayPersonChip.widthOf(context,
              name: 'Claude', detail: TodayClaudeChoice.detailOf(widget.cards)),
        if (hasNobody) TodayPersonChip.widthOf(context, name: 'Nadie'),
        if (hasNote) todayTouch(context) ? 48.0 : 32.0,
      ].fold(-gap, (sum, one) => sum + one + gap);
      final showsDetail = width <= constraints.maxWidth;
      return Wrap(
        spacing: gap,
        runSpacing: todayTouch(context) ? 0 : gap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final person in people)
            _cell(person, giver: giver, now: now, showsDetail: showsDetail),
          if (hasClaude)
            TodayClaudeChoice(
              key: const ValueKey('today-assign-$todayClaudeId'),
              cards: widget.cards,
              note: () => _note.text,
              enabled: _busyId == null,
              showsDetail: showsDetail,
              onPassed: widget.onPassed,
            ),
          if (last != null)
            _cell(last, giver: giver, now: now, showsDetail: showsDetail),
          if (hasNobody) _nobody(),
          if (hasNote) _noteButton(),
        ],
      );
    });
  }

  int _ableOf(TodayPerson person) =>
      widget.cards.where((card) => TodayTurn.canTake(person, card)).length;

  DateTime? _dayOf(TodayPerson person, {required TodayPerson? giver}) =>
      person.employeeId == giver?.nextId
          ? giver!.nextDay ?? person.day
          : person.day;

  String _nameOf(TodayPerson person, {required TodayPerson? giver}) =>
      person.employeeId == giver?.employeeId && person.isMe
          ? 'Yo'
          : person.name;

  /// Cuándo podría, o por qué no.
  String _detailOf(
    TodayPerson person, {
    required TodayPerson? giver,
    required DateTime now,
  }) {
    if (person.day == null) return 'sin turno';
    final able = _ableOf(person);
    return able == 0
        ? 'no puede abrirla'
        : able < widget.cards.length
            ? 'puede $able de ${widget.cards.length}'
            : todayPersonSoon(person,
                day: _dayOf(person, giver: giver)!, now: now);
  }

  Widget _cell(
    TodayPerson person, {
    required TodayPerson? giver,
    required DateTime now,
    required bool showsDetail,
  }) {
    final can = _ableOf(person) > 0 && person.day != null;
    final has = _holder?.id != null && _holder!.employeeId == person.employeeId;
    final day = _dayOf(person, giver: giver);
    final detail = _detailOf(person, giver: giver, now: now);
    return TodayPersonChip(
      key: ValueKey('today-assign-${person.employeeId}'),
      face: PersonFace(
        id: person.userId ?? person.employeeId,
        name: person.name,
        size: TodayPersonChip.faceSize,
        here: person.isHere,
      ),
      name: _nameOf(person, giver: giver),
      detail: showsDetail ? detail : null,
      spoken: detail,
      selected: has,
      busy: _busyId == person.employeeId,
      onTap: !can || has || _busyId != null
          ? null
          : () => unawaited(_pass(person, day!, giver: giver)),
      dimmed: !can,
    );
  }

  Widget _noteButton() => _iconButton(
        key: const ValueKey('today-assign-note-open'),
        icon: Icons.edit_note,
        label: 'Agregar nota',
        onTap: () => setState(() => _showsNote = true),
      );

  Widget _iconButton({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final size = todayTouch(context) ? 48.0 : 32.0;
    return IconButton(
      key: key,
      tooltip: label,
      onPressed: onTap,
      visualDensity: VisualDensity.standard,
      constraints: BoxConstraints.tightFor(width: size, height: size),
      padding: EdgeInsets.zero,
      icon: Icon(
        icon,
        size: 21,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _nobody() => Builder(builder: (context) {
        final edge = VinabikeThemeRoles.of(context).shell.mutedForeground;
        return TodayPersonChip(
          key: const ValueKey('today-assign-nobody'),
          face: TodayNobodyFace(size: TodayPersonChip.faceSize, color: edge),
          name: 'Nadie',
          spoken: 'para todos',
          busy: _busyId == '',
          onTap: _busyId != null ? null : () => unawaited(_release()),
        );
      });

  static String _capital(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
}
