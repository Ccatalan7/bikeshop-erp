import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/voice_dictation.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/person_face.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../models/today_handoff.dart';
import '../models/today_turn.dart';
import '../services/task_service.dart';
import '../services/today_handoff_service.dart';
import '../services/today_say_service.dart';
import 'today_faces.dart';
import 'today_handoff_parts.dart';
import 'today_handoff_to.dart';

/// Decir en una frase qué hay que hacer y quién: «que Beto llame mañana a Ana, y
/// que alguien pida la cadena». Se escribe o se dicta, y antes de guardar se ve
/// cómo quedaría cada cosa (dueño, 2026-12-29).
///
/// Lo que ya está en la lista se pasa (`agent_today_assign_v1`); lo demás es una
/// tarea nueva, con la ficha que se nombró. Una pregunta sigue en el asistente.
class TodaySayBox extends StatefulWidget {
  const TodaySayBox({
    super.key,
    required this.today,
    required this.room,
    this.clock = DateTime.now,
  });

  final AgentToday today;
  final DateTime Function() clock;

  /// El alto que hay para la lista y para esto: con el teclado abierto es menos
  /// que la pantalla.
  final double room;

  @override
  State<TodaySayBox> createState() => _TodaySayBoxState();
}

class _TodaySayBoxState extends State<TodaySayBox>
    with AutomaticKeepAliveClientMixin {
  final _text = TextEditingController();
  final _focus = FocusNode();
  late final _voice = VoiceDictation(
    controller: _text,
    focus: _focus,
    onDone: () => unawaited(_read()),
    onProblem: _say,
  );

  /// Lo que se entendió. Nulo mientras no se haya dicho nada.
  List<TodaySaid>? _items;

  /// La que se está cambiando.
  int? _open;
  bool _reading = false;
  bool _saving = false;

  /// Cuál lectura vale: borrar o volver a decir deja la anterior sin efecto.
  int _turn = 0;

  /// Con qué se manda cada una. Mientras no cambie es la misma: si se guardó y la
  /// respuesta se perdió, reintentar no la repite.
  final _keys = Map<TodaySaid, String>.identity();
  String _keyOf(TodaySaid item) =>
      _keys.putIfAbsent(item, () => const Uuid().v4());

  /// Es una fila de la lista: al bajar a mirarla se soltaba, y con ella lo dicho.
  @override
  bool get wantKeepAlive =>
      _items != null ||
      _reading ||
      _saving ||
      _voice.listening ||
      _text.text.isNotEmpty;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    updateKeepAlive();
  }

  @override
  void initState() {
    super.initState();
    _voice.addListener(_changed);
    _text.addListener(_changed);
  }

  @override
  void dispose() {
    _voice.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _say(String text, {VoidCallback? undo}) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(text),
        action: undo == null
            ? null
            : SnackBarAction(label: 'Deshacer', onPressed: undo),
      ));
  }

  TodayPerson? get _speaker =>
      widget.today.team?.viewer(phone: DeviceIdentity.isPhone);

  AgentTodayCard? _cardOf(TodaySaid item) => item.key == null
      ? null
      : widget.today.cards.where((card) => card.key == item.key).firstOrNull;

  Future<void> _read() async {
    final text = _text.text.trim();
    final team = widget.today.team;
    if (text.length < 3 || team == null || _reading || _saving) return;
    _voice.drop();
    _focus.unfocus();
    final turn = ++_turn;
    setState(() {
      _reading = true;
      _items = null;
      _open = null;
    });
    try {
      final reading = await TodaySayService.shared.read(
        text,
        today: widget.today,
        team: team,
        now: widget.clock(),
        meId: _speaker?.employeeId,
      );
      if (!mounted || turn != _turn) return;
      if (reading.isQuestion) {
        context.read<RightToolbarService>().openAssistant(draft: text);
        _clear();
        return;
      }
      if (reading.items.isEmpty) return _say('No se entendió qué hacer');
      setState(() {
        _items = reading.items;
        _open = _firstWithoutPerson();
      });
    } catch (_) {
      if (mounted && turn == _turn) _say('No se pudo leer. Intenta de nuevo');
    } finally {
      if (mounted && turn == _turn) setState(() => _reading = false);
    }
  }

  /// El día que se dijo o se eligió; si no, el próximo en que viene quien la
  /// hace. Sin día y sin persona, queda sin fecha.
  static DateTime? _dayOf(TodaySaid item, TodayPerson? person) =>
      item.day ?? person?.day;

  /// Lo que ya está en la lista necesita a quién: sin eso no cambia nada.
  int? _firstWithoutPerson() {
    final index =
        _items!.indexWhere((item) => !item.isNew && item.personId == null);
    return index < 0 ? null : index;
  }

  void _clear() {
    _turn++;
    _voice.drop();
    _text.clear();
    setState(() {
      _items = null;
      _open = null;
      _reading = false;
    });
  }

  void _replace(int index, TodaySaid item) => setState(() {
        _items = [..._items!]..[index] = item;
      });

  void _remove(int index) => setState(() {
        final left = [..._items!]..removeAt(index);
        _open = null;
        _items = left.isEmpty ? null : left;
      });

  Future<void> _save() async {
    final items = _items, team = widget.today.team;
    if (items == null || team == null || _saving) return;
    final tasks = context.read<TaskService>();
    final controller = context.read<AgentTodayController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final speaker = _speaker;
    setState(() => _saving = true);
    final handoffs = <String>[];
    final created = <String>[];
    var kept = 0;
    final left = <TodaySaid>[];
    for (final item in items) {
      try {
        final card = _cardOf(item);
        final person = team.person(item.personId);
        if (card != null) {
          final result = await TodayHandoffService.shared.assign(
            handoffId: _keyOf(item),
            employeeId: person!.employeeId,
            day: _dayOf(item, person) ?? team.day,
            items: todayHandoffItems(
              [card],
              noteOf: (_) => [
                if (item.minutes case final minutes?) _clock(minutes),
                if (item.note case final note?) note,
              ].join(' · ').nullIfEmpty,
            ),
            source: TodayHandoffSource.said,
            fromId: speaker?.employeeId,
          );
          if (result.left.isEmpty) {
            _keys.remove(item);
            left.add(item);
            continue;
          }
          handoffs.add(result.handoffId);
        } else {
          final task = await tasks.createTrayTask(
            title: item.title,
            description: item.note,
            dueDate: _dueOf(item, _dayOf(item, person)),
            // Sólo la persona: su cuenta la pone la base.
            assignedEmployeeId: person?.employeeId,
            linkedJobId: item.link?.isJob ?? false ? item.link!.id : null,
            linkedCustomerId: item.link?.isJob ?? true ? null : item.link!.id,
            idempotencyKey: _keyOf(item),
          );
          if (task.id case final id?) created.add(id);
        }
        kept++;
      } on PostgrestException {
        // La base contestó que no: lo que se mande después es otra cosa.
        _keys.remove(item);
        left.add(item);
      } catch (_) {
        left.add(item);
      }
    }
    if (!mounted) return;
    if (kept > 0) {
      final message = kept == 1 ? 'Quedó 1 cosa' : 'Quedaron $kept cosas';
      _say(
        left.isEmpty ? message : '$message · ${left.length} no',
        undo: () =>
            unawaited(_undo(messenger, controller, tasks, handoffs, created)),
      );
    } else {
      _say('No se pudo guardar');
    }
    setState(() {
      _saving = false;
      _open = null;
      _items = left.isEmpty ? null : left;
    });
    if (left.isEmpty) _text.clear();
    await controller.refresh();
  }

  /// Lo que no se pudo deshacer sigue puesto, y se dice.
  static Future<void> _undo(
    ScaffoldMessengerState? messenger,
    AgentTodayController controller,
    TaskService tasks,
    List<String> handoffs,
    List<String> created,
  ) async {
    var failed = 0;
    Future<void> each(Future<void> Function() undo) async {
      try {
        await undo();
      } catch (_) {
        failed++;
      }
    }

    await Future.wait([
      for (final id in handoffs)
        each(() => TodayHandoffService.shared.undo(id)),
      for (final id in created) each(() => tasks.cancelTask(id)),
    ]);
    if (failed > 0) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(failed == handoffs.length + created.length
              ? 'No se pudo deshacer'
              : '$failed sin deshacer'),
        ));
    }
    await controller.refresh();
  }

  /// Sin hora, al cierre de ese día: la tarea es de ese día, no de un minuto.
  static DateTime? _dueOf(TodaySaid item, DateTime? day) {
    if (day == null) return null;
    final minutes = item.minutes ?? 19 * 60;
    return shopClockToUtc(
        day.year, day.month, day.day, minutes ~/ 60, minutes % 60);
  }

  static String _clock(int minutes) => '${minutes ~/ 60}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = _items;
    final scheme = Theme.of(context).colorScheme;
    // Se escribe abajo, como en el chat: arriba le quitaba lugar a la lista
    // (dueño, 2026-12-29). Lo que entendió sale encima de la caja.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (items != null) ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: widget.room * .5),
                child: SingleChildScrollView(
                  reverse: true,
                  child: _understood(context, items),
                ),
              ),
              const SizedBox(height: 10),
            ],
            _box(context),
          ],
        ),
      ),
    );
  }

  Widget _understood(BuildContext context, List<TodaySaid> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AISurfaceTitle(title: 'Quedaría así'),
        AISurface.rows(children: [
          for (final (index, item) in items.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            _row(context, index, item),
          ],
        ]),
        const SizedBox(height: 10),
        TodayBigButton(
          key: const ValueKey('today-say-save'),
          label: _buttonLabel(items),
          busy: _saving,
          onPressed:
              _firstWithoutPerson() == null ? () => unawaited(_save()) : null,
        ),
      ],
    );
  }

  static String _buttonLabel(List<TodaySaid> items) {
    final verb = items.any((item) => item.isNew) ? 'Agregar' : 'Asignar';
    return items.length == 1 ? verb : '$verb las ${items.length}';
  }

  Widget _box(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = todayTouch(context);
    final hasText = _text.text.trim().isNotEmpty;
    final listening = _voice.listening;
    // Sus botones son parte del campo: en la web, tocar fuera cierra el teclado.
    return TextFieldTapRegion(
        child: Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: listening ? scheme.error : scheme.outlineVariant,
          width: listening ? 1.5 : 1,
        ),
      ),
      padding: const EdgeInsets.only(left: 14, right: 3),
      child: Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey('today-say-text'),
            controller: _text,
            focusNode: _focus,
            readOnly: _reading || _saving,
            minLines: 1,
            maxLines: 4,
            maxLength: 700,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => unawaited(_read()),
            style: const TextStyle(fontSize: 15, height: 1.3),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: touch ? 14 : 11),
              hintText: listening
                  ? 'Escuchando…'
                  : _voice.onKeyboard
                      ? VoiceDictation.keyboardHint
                      : 'Agrega o asigna algo',
              hintStyle:
                  TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        if (_reading)
          SizedBox.square(
            dimension: touch ? 48 : 40,
            child: const Padding(
              padding: EdgeInsets.all(13),
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          )
        else ...[
          if (hasText && !listening)
            _icon(
              key: const ValueKey('today-say-clear'),
              icon: Icons.close,
              label: 'Borrar',
              color: scheme.onSurfaceVariant,
              onTap: _saving ? null : _clear,
            ),
          if (hasText && !listening && _items == null)
            _icon(
              key: const ValueKey('today-say-send'),
              icon: Icons.arrow_upward,
              label: 'Ver cómo quedaría',
              color: scheme.onSurface,
              onTap: () => unawaited(_read()),
            )
          else if (!hasText || listening)
            _icon(
              key: const ValueKey('today-say-voice'),
              icon: listening
                  ? Icons.stop_circle_outlined
                  : Icons.mic_none_rounded,
              label: listening ? 'Terminar' : 'Dictar',
              color: listening ? scheme.error : scheme.onSurfaceVariant,
              onTap: () => unawaited(_voice.toggle()),
            ),
        ],
      ]),
    ));
  }

  Widget _icon({
    required Key key,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    final size = todayTouch(context) ? 48.0 : 40.0;
    return IconButton(
      key: key,
      tooltip: label,
      onPressed: onTap,
      constraints: BoxConstraints.tightFor(width: size, height: size),
      padding: EdgeInsets.zero,
      icon: Icon(icon, size: 21, color: color),
    );
  }

  Widget _row(BuildContext context, int index, TodaySaid item) {
    final scheme = Theme.of(context).colorScheme;
    final team = widget.today.team!;
    final now = widget.clock();
    final person = team.person(item.personId);
    final open = _open == index;
    // Lo que ya está en la lista se nombra como en la lista: qué es y qué pide.
    final line = switch (_cardOf(item)) {
      final card? => agentTodayLine(card.item, now: now),
      null => null,
    };
    final facts = _facts(item, person, now, asks: line?.label);
    final away = _isAway(item, person, team);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            key: ValueKey('today-say-row-$index'),
            onTap: _saving
                ? null
                : () => setState(() => _open = open ? null : index),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AISurface.inset, 9, 3, 9),
              child: Row(children: [
                SizedBox(
                  width: todayFaceIndent,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: person == null
                        ? TodayNobodyFace(
                            size: 34,
                            color: VinabikeThemeRoles.of(context)
                                .shell
                                .mutedForeground,
                            icon: Icons.person_add_alt_outlined,
                          )
                        : PersonFace(
                            id: person.userId ?? person.employeeId,
                            name: person.name,
                            size: 34,
                          ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line?.heading ?? line?.title ?? item.title,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        facts,
                        style: TextStyle(
                          fontSize: 13.2,
                          height: 1.3,
                          color: away || (person == null && !item.isNew)
                              ? VinabikeThemeRoles.of(context).warning.accent
                              : scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                _icon(
                  key: ValueKey('today-say-remove-$index'),
                  icon: Icons.close,
                  label: 'Sacar',
                  color: scheme.onSurfaceVariant,
                  onTap: _saving ? null : () => _remove(index),
                ),
              ]),
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 0, AISurface.inset, 13),
            child: _choices(index, item, team, now),
          ),
      ],
    );
  }

  /// Dijo un día en que esa persona no viene.
  static bool _isAway(TodaySaid item, TodayPerson? person, TodayTeam team) {
    final day = item.day;
    if (day == null || person == null || person.isRemote) return false;
    final days = TodayHandoffTo.daysOf(person, today: team.day);
    // Más allá de los turnos que se conocen no se sabe.
    return days.isNotEmpty &&
        !day.isAfter(days.last) &&
        !days.any((one) => _sameDay(one, day));
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _facts(
    TodaySaid item,
    TodayPerson? person,
    DateTime now, {
    String? asks,
  }) =>
      [
        if (person != null)
          person.name
        else if (!item.isNew)
          'Falta a quién'
        else
          'Para todos',
        if (_dayOf(item, person) case final day?)
          _isAway(item, person, widget.today.team!)
              ? '${todayDayName(day, now: now)} no viene'
              : todayDayName(day, now: now),
        if (item.minutes case final minutes?) _clock(minutes),
        if (asks != null && asks.isNotEmpty) asks,
        if (item.link case final link?) link.label,
        if (item.note case final note?) note,
      ].join(' · ');

  Widget _choices(int index, TodaySaid item, TodayTeam team, DateTime now) {
    final card = _cardOf(item);
    final person = team.person(item.personId);
    final days = [
      ...(person == null
          ? [team.day, team.day.add(const Duration(days: 1))]
          : TodayHandoffTo.daysOf(person, today: team.day)),
    ];
    final chosen = _dayOf(item, person);
    // El día que se dijo sigue ahí aunque no sea de los de siempre.
    if (item.day case final day? when !days.any((one) => _sameDay(one, day))) {
      days
        ..add(day)
        ..sort();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: todayTouch(context) ? 0 : 6,
          children: [
            for (final one in team.crew)
              TodayPersonChip(
                key: ValueKey('today-say-person-${one.employeeId}'),
                face: PersonFace(
                  id: one.userId ?? one.employeeId,
                  name: one.name,
                  size: TodayPersonChip.faceSize,
                  here: one.isHere,
                ),
                name: one.name,
                detail: card != null && !TodayTurn.canTake(one, card)
                    ? 'no puede abrirla'
                    : one.day == null
                        ? 'sin turno'
                        : todayPersonSoon(one, day: one.day!, now: now),
                selected: one.employeeId == item.personId,
                dimmed: card != null && !TodayTurn.canTake(one, card),
                onTap: card != null && !TodayTurn.canTake(one, card)
                    ? null
                    : () => _replace(
                          index,
                          item.copyWith(personId: one.employeeId),
                        ),
              ),
            if (item.isNew)
              TodayPersonChip(
                key: const ValueKey('today-say-nobody'),
                face: TodayNobodyFace(
                  size: TodayPersonChip.faceSize,
                  color: VinabikeThemeRoles.of(context).shell.mutedForeground,
                ),
                name: 'Nadie',
                spoken: 'para todos',
                selected: item.personId == null,
                onTap: () => _replace(index, item.copyWith(nobody: true)),
              ),
          ],
        ),
        if (days.length > 1) ...[
          const SizedBox(height: 9),
          Wrap(spacing: 7, runSpacing: 7, children: [
            for (final day in days)
              TodayChoice(
                key: ValueKey('today-say-day-${day.day}'),
                label: _capital(todayDayName(day, now: now)),
                selected: chosen != null && _sameDay(chosen, day),
                onTap: () => _replace(index, item.copyWith(day: day)),
              ),
          ]),
        ],
      ],
    );
  }

  static String _capital(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
