import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../utils/shop_time.dart';
import '../models/record_change.dart';
import '../services/change_history_service.dart';
import '../services/right_toolbar_service.dart';
import '../themes/vinabike_theme_roles.dart';
import 'change_mark_copy.dart';
import 'vb_anchored_popover.dart';
import 'vb_button.dart';
import 'vb_segmented.dart' show VbDensity;

/// Quién hizo un cambio, en un signo (`docs/architecture/quien-hizo-cada-cambio.md`).
///
/// **Letras: se sabe quién del taller, persona o IA. Dibujos: lo demás.** Una
/// persona, su inicial en un círculo; Claude, `IA`; la cuenta de alguien que no
/// estaba, un computador: no se sabe quién fue, y una letra acusaría; el
/// cliente, su silueta; el proveedor, un camión; lo que se movió solo, un rayo.
/// Todos en el gris de la página. Sin firma no hay signo.
class ChangeSign extends StatelessWidget {
  const ChangeSign(this.actor, {super.key, this.size = 14, this.color});

  final ChangeActor? actor;
  final double size;

  /// La tinta de la superficie, si no es la de la página.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final actor = this.actor;
    if (actor == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final ink = color ?? scheme.onSurfaceVariant;
    Widget icon(IconData data, [double scale = 1.08]) => SizedBox.square(
          dimension: size,
          child: OverflowBox(
            maxWidth: size * scale,
            maxHeight: size * scale,
            child: Icon(data, size: size * scale, color: ink),
          ),
        );
    return switch (actor.kind) {
      ChangeActorKind.claude => ConstrainedBox(
          constraints: BoxConstraints(minWidth: size),
          child: Text(
            'IA',
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: size * .84,
              height: 1,
              fontWeight: FontWeight.w700,
              letterSpacing: .1,
              color: ink,
            ),
          ),
        ),
      ChangeActorKind.customer => icon(Icons.person_outline_rounded, 1.16),
      ChangeActorKind.supplier => icon(Icons.local_shipping_outlined),
      ChangeActorKind.system => icon(Icons.bolt_rounded, 1.16),
      ChangeActorKind.person => switch (actor.firstName) {
          null => icon(Icons.person_outline_rounded, 1.16),
          _ when actor.uncertain => icon(Icons.desktop_windows_outlined, 1),
          final name => Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ink, width: size < 16 ? 1.1 : 1.4),
              ),
              child: Text(
                _initial(name),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: size * .6,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
        },
    };
  }

  static String _initial(String name) => name.characters.first.toUpperCase();
}

/// Lee lo último de cada dato de las cosas de una pantalla o de una lista, en
/// una consulta, y lo reparte a los [ChangeMark] que tiene dentro. Una lista
/// que muestra un solo dato pide sólo ése en [slots].
///
/// Si la lectura no llega, no hay marcas y la pantalla sigue igual.
class ChangeMarksScope extends StatefulWidget {
  const ChangeMarksScope({
    super.key,
    required this.kind,
    required this.ids,
    this.slots,
    this.version,
    this.service,
    this.onUndone,
    this.clock = shopNow,
    required this.child,
  });

  final ChangeKind kind;
  final Iterable<String> ids;
  final List<String>? slots;

  /// Cambia cuando la cosa cambió: se vuelve a leer.
  final Object? version;
  final ChangeHistoryService? service;

  /// Se deshizo un cambio de esta cosa: la pantalla vuelve a leerla.
  final ValueChanged<String>? onUndone;
  final DateTime Function() clock;
  final Widget child;

  static ChangeMarksData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ChangeMarksInherited>()?.data;

  /// Lo último de un dato, si nadie del taller lo hizo con su mano. Es lo único
  /// que se marca en una lista larga: con la firma de cada persona, todas las
  /// filas tendrían una y ninguna diría nada (dueño, 2026-12-31).
  static RecordChange? alone(
    BuildContext context,
    String? recordId,
    String slot,
  ) =>
      _alone(maybeOf(context), recordId, slot);

  /// Lo mismo al tocar algo: no deja a [context] pendiente de las marcas.
  static RecordChange? readAlone(
    BuildContext context,
    String? recordId,
    String slot,
  ) =>
      _alone(
        context.getInheritedWidgetOfExactType<_ChangeMarksInherited>()?.data,
        recordId,
        slot,
      );

  static RecordChange? _alone(
    ChangeMarksData? data,
    String? recordId,
    String slot,
  ) {
    if (data == null || recordId == null) return null;
    final change = data.of(recordId)[slot];
    return change != null && change.alone ? change : null;
  }

  @override
  State<ChangeMarksScope> createState() => _ChangeMarksScopeState();
}

/// Lo que ve un [ChangeMark].
class ChangeMarksData {
  const ChangeMarksData({
    required this.kind,
    required this.service,
    required this.clock,
    required this.marks,
    required this.undone,
  });

  final ChangeKind kind;
  final ChangeHistoryService service;
  final DateTime Function() clock;
  final Map<String, RecordMarks> marks;
  final ValueChanged<String> undone;

  RecordMarks of(String id) => marks[id] ?? RecordMarks.empty;
}

class _ChangeMarksScopeState extends State<ChangeMarksScope> {
  Map<String, RecordMarks> _marks = const {};
  int _ask = 0;

  ChangeHistoryService get _service =>
      widget.service ?? ChangeHistoryService.shared;

  Set<String> _idsOf(ChangeMarksScope scope) => {
        for (final id in scope.ids)
          if (id.isNotEmpty) id
      };

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(ChangeMarksScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = _idsOf(oldWidget), now = _idsOf(widget);
    if (oldWidget.kind != widget.kind ||
        oldWidget.version != widget.version ||
        before.length != now.length ||
        !before.containsAll(now)) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final ask = ++_ask;
    final ids = _idsOf(widget);
    if (ids.isEmpty) {
      if (_marks.isNotEmpty) setState(() => _marks = const {});
      return;
    }
    try {
      final marks = await _service.marks(widget.kind, ids, slots: widget.slots);
      if (!mounted || ask != _ask) return;
      setState(() => _marks = marks);
    } catch (error) {
      // Quién lo hizo es un dato al lado: sin él la pantalla sirve igual.
      debugPrint('change_marks_v1: $error');
    }
  }

  void _undone(String id) {
    unawaited(_load());
    widget.onUndone?.call(id);
  }

  @override
  Widget build(BuildContext context) => _ChangeMarksInherited(
        data: ChangeMarksData(
          kind: widget.kind,
          service: _service,
          clock: widget.clock,
          marks: _marks,
          undone: _undone,
        ),
        child: ChangeMarkReach(child: widget.child),
      );
}

class _ChangeMarksInherited extends InheritedWidget {
  const _ChangeMarksInherited({required this.data, required super.child});

  final ChangeMarksData data;

  @override
  bool updateShouldNotify(_ChangeMarksInherited oldWidget) =>
      !identical(oldWidget.data.marks, data.marks) ||
      oldWidget.data.kind != data.kind;
}

/// La marca de un dato: el signo y la hora. Se toca y se abre: qué era, qué
/// quedó, por dónde, lo anterior y la historia.
///
/// [slot] es el dato (`status`, `deadline`, `payment`…) o `last`, lo último de
/// todo. Sale sólo donde el autor importa: Claude, el cliente, algo que se
/// movió solo u otra persona. Si lo cambió quien mira, si no se sabe quién o si
/// no cambió nunca, queda [fallback], o nada.
class ChangeMark extends StatelessWidget {
  const ChangeMark({
    super.key,
    required this.recordId,
    required this.slot,
    this.showWhat = false,
    this.showTime = true,
    this.size = 14,
    this.fontSize = 12,
    this.color,
    this.fallback,
    this.valueLabel,
    this.fieldLabel,
  });

  final String recordId;
  final String slot;

  /// Al lado de una fecha o de un estado, la hora del cambio se lee como la
  /// del dato: ahí va sólo el signo, y la hora al tocarlo.
  final bool showTime;

  /// En una lista: además qué cambió, y la hora corta (`IA 16:42 · Plazo`).
  final bool showWhat;
  final double size;
  final double fontSize;

  /// La tinta de la superficie, si no es la de la página.
  final Color? color;
  final Widget? fallback;
  final ChangeValueLabel? valueLabel;

  /// Cómo se llama el dato en esta pantalla, si no es el de siempre.
  final String? fieldLabel;

  @override
  Widget build(BuildContext context) {
    final data = ChangeMarksScope.maybeOf(context);
    final change = data?.of(recordId)[slot];
    if (data == null || change == null || !change.byAnother) {
      return fallback ?? const SizedBox.shrink();
    }
    return ChangeMarkButton(
      change: change,
      kind: data.kind,
      recordId: recordId,
      service: data.service,
      clock: data.clock,
      onUndone: () => data.undone(recordId),
      showWhat: showWhat,
      showTime: showTime,
      size: size,
      fontSize: fontSize,
      color: color,
      valueLabel: valueLabel,
      fieldLabel: fieldLabel,
    );
  }
}

/// La marca donde sólo importa lo que nadie del taller hizo con su mano: una
/// lista, la franja de un chat ([ChangeMarksScope.alone]). Lo demás no ocupa
/// lugar.
class AloneMark extends StatelessWidget {
  const AloneMark({
    super.key,
    required this.recordId,
    required this.slot,
    this.size = 14,
    this.padding = EdgeInsets.zero,
  });

  final String recordId;
  final String slot;
  final double size;

  /// Lo que la separa del dato; sin marca no hay hueco.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) =>
      ChangeMarksScope.alone(context, recordId, slot) == null
          ? const SizedBox.shrink()
          : Padding(
              padding: padding,
              child: ChangeMark(
                recordId: recordId,
                slot: slot,
                showTime: false,
                size: size,
              ),
            );
}

/// La marca de un cambio que ya se tiene: una fila de actividad, por ejemplo.
class ChangeMarkButton extends StatelessWidget {
  const ChangeMarkButton({
    super.key,
    required this.change,
    required this.kind,
    this.recordId,
    this.service,
    this.clock = shopNow,
    this.onUndone,
    this.showWhat = false,
    this.showTime = true,
    this.size = 14,
    this.fontSize = 12,
    this.color,
    this.valueLabel,
    this.fieldLabel,
  });

  final RecordChange change;
  final ChangeKind kind;

  /// Sin él la ficha muestra sólo este cambio.
  final String? recordId;
  final ChangeHistoryService? service;
  final DateTime Function() clock;
  final VoidCallback? onUndone;
  final bool showWhat;
  final bool showTime;
  final double size;
  final double fontSize;
  final Color? color;
  final ChangeValueLabel? valueLabel;
  final String? fieldLabel;

  @override
  Widget build(BuildContext context) {
    final now = clock();
    final ink = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final text = [
      if (showTime) changeWhen(change.at, now: now, short: showWhat),
      if (showWhat) fieldLabel ?? changeShort(change, kind: kind),
    ].join(' · ');
    return _MarkTarget(
      child: Builder(
        builder: (anchor) {
          void open() => unawaited(showChangeCard(
                anchor: anchor,
                change: change,
                kind: kind,
                recordId: recordId,
                service: service,
                clock: clock,
                onUndone: onUndone,
                valueLabel: valueLabel,
                fieldLabel: fieldLabel,
              ));
          return Semantics(
            // Un control propio: dentro de una tarjeta no se funde con ella.
            container: true,
            button: true,
            label: changeSpoken(
              change,
              now: now,
              kind: kind,
              field: fieldLabel,
            ),
            excludeSemantics: true,
            onTap: open,
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ChangeSign(change.actor, size: size, color: color),
                    if (text.isNotEmpty) ...[
                      if (change.actor != null) const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          text,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: fontSize,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            color: ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Cuántas veces pasó algo, y al tocarlo cada una con su autor: `2 pagos ›`.
/// Una marca le atribuiría el total a quien hizo el último.
class ChangeTally extends StatelessWidget {
  const ChangeTally({
    super.key,
    required this.recordId,
    required this.slot,
    required this.label,
  });

  final String recordId;
  final String slot;
  final String Function(int times) label;

  @override
  Widget build(BuildContext context) {
    final data = ChangeMarksScope.maybeOf(context);
    final change = data?.of(recordId)[slot];
    if (data == null || change == null || change.times < 1) {
      return const SizedBox.shrink();
    }
    final ink = Theme.of(context).colorScheme.onSurfaceVariant;
    return _MarkTarget(
      child: Builder(
        builder: (anchor) => InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => unawaited(showChangeCard(
            anchor: anchor,
            change: change,
            kind: data.kind,
            recordId: recordId,
            service: data.service,
            clock: data.clock,
            onUndone: () => data.undone(recordId),
          )),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label(change.times),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: ink,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 16, color: ink),
            ],
          ),
        ),
      ),
    );
  }
}

/// La historia entera de una cosa, en su encabezado: ahí se busca, haya marcas
/// o no.
class ChangeHistoryButton extends StatelessWidget {
  const ChangeHistoryButton({
    super.key,
    required this.kind,
    required this.recordId,
    this.title,
    this.service,
    this.clock = shopNow,
  });

  final ChangeKind kind;
  final String recordId;

  /// Qué cosa es: `PG-00101`.
  final String? title;
  final ChangeHistoryService? service;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) => Builder(
        builder: (anchor) => IconButton(
          icon: const Icon(Icons.history_rounded),
          tooltip: 'Historia',
          onPressed: () => unawaited(_present(
            anchor,
            (context) => _ChangeCard(
              kind: kind,
              recordId: recordId,
              title: title,
              service: service ?? ChangeHistoryService.shared,
              clock: clock,
            ),
          )),
        ),
      );
}

/// Abre la ficha de un cambio: pegada a la marca en el computador, desde abajo
/// en el teléfono.
Future<void> showChangeCard({
  required BuildContext anchor,
  required RecordChange change,
  required ChangeKind kind,
  String? recordId,
  ChangeHistoryService? service,
  DateTime Function() clock = shopNow,
  VoidCallback? onUndone,
  ChangeValueLabel? valueLabel,
  String? fieldLabel,
}) =>
    _present(
      anchor,
      (context) => _ChangeCard(
        change: change,
        kind: kind,
        recordId: recordId,
        service: service ?? ChangeHistoryService.shared,
        clock: clock,
        onUndone: onUndone,
        valueLabel: valueLabel,
        fieldLabel: fieldLabel,
      ),
    );

Future<void> _present(BuildContext anchor, WidgetBuilder builder) {
  if (MediaQuery.sizeOf(anchor).width < 600) {
    final scheme = Theme.of(anchor).colorScheme;
    return showModalBottomSheet<void>(
      context: anchor,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: scheme.surface,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: SizedBox(width: double.infinity, child: builder(context)),
        ),
      ),
    );
  }
  return showVbAnchoredPopover<void>(
    anchorContext: anchor,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 520),
        child: Material(
          color: scheme.surface,
          elevation: 8,
          shadowColor: VinabikeThemeRoles.of(context).shadow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: SizedBox(width: 348, child: builder(context)),
          ),
        ),
      );
    },
  );
}

/// La ficha: un cambio con lo anterior de ese dato, y la historia entera.
class _ChangeCard extends StatefulWidget {
  const _ChangeCard({
    this.change,
    required this.kind,
    required this.recordId,
    this.title,
    required this.service,
    required this.clock,
    this.onUndone,
    this.valueLabel,
    this.fieldLabel,
  });

  /// Sin él se abre en la historia.
  final RecordChange? change;
  final ChangeKind kind;
  final String? recordId;
  final String? title;
  final ChangeHistoryService service;
  final DateTime Function() clock;
  final VoidCallback? onUndone;
  final ChangeValueLabel? valueLabel;
  final String? fieldLabel;

  @override
  State<_ChangeCard> createState() => _ChangeCardState();
}

class _ChangeCardState extends State<_ChangeCard> {
  late bool _whole = widget.change == null;
  List<RecordChange>? _changes;
  bool _more = false;
  bool _reading = false;
  bool _failed = false;
  bool _undoing = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (widget.recordId != null) unawaited(_read());
  }

  Future<void> _read() async {
    if (_reading) return;
    setState(() {
      _reading = true;
      _failed = false;
    });
    try {
      final page = await widget.service.history(
        widget.kind,
        widget.recordId!,
        before: _changes?.lastOrNull?.at,
      );
      if (!mounted) return;
      // Dos cosas de un mismo guardado tienen la misma hora: la página que
      // sigue parte en la última que ya se tiene.
      final seen = {for (final change in _changes ?? const []) change.id};
      final next = [
        for (final change in page.changes)
          if (seen.add(change.id)) change,
      ];
      setState(() {
        _changes = [...?_changes, ...next];
        _more = page.more && next.isNotEmpty;
        _reading = false;
      });
    } catch (error) {
      debugPrint('change_history_v1: $error');
      if (!mounted) return;
      setState(() {
        _failed = true;
        _reading = false;
      });
    }
  }

  Future<void> _undo(String undoId) async {
    setState(() {
      _undoing = true;
      _problem = null;
    });
    try {
      final end = await widget.service.undo(undoId);
      if (!mounted) return;
      if (end == ChangeUndo.changedLater) {
        setState(() {
          _undoing = false;
          _problem = 'Alguien lo cambió después';
        });
        return;
      }
      widget.onUndone?.call();
      Navigator.of(context).pop();
    } catch (error) {
      debugPrint('undo_change_v1: $error');
      if (!mounted) return;
      setState(() {
        _undoing = false;
        _problem = 'No se pudo deshacer';
      });
    }
  }

  void _openChat(String chatId) {
    // El rail vive en la pantalla de abajo: se pide antes de cerrar la ficha.
    final toolbar = context.read<RightToolbarService?>();
    Navigator.of(context).pop();
    toolbar?.openChat(chatId);
  }

  @override
  Widget build(BuildContext context) {
    final change = widget.change;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: _whole || change == null
          ? _history(context)
          : _single(context, change),
    );
  }

  Widget _single(BuildContext context, RecordChange change) {
    final scheme = Theme.of(context).colorScheme;
    final now = widget.clock();
    final sides = changeSides(change, now: now, label: widget.valueLabel);
    final how = changeHow(change);
    final canChat =
        change.chatId != null && context.read<RightToolbarService?>() != null;
    // Un pago se entiende con los demás; de otro dato, lo de antes está en la
    // historia.
    final before = change.aspect != 'payment'
        ? const <RecordChange>[]
        : [
            for (final other in _changes ?? const <RecordChange>[])
              if (other.id != change.id && other.aspect == change.aspect) other,
          ];
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: scheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (change.actor != null) ...[
              ChangeSign(change.actor, size: 18),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Text(
                changeActorName(change.actor),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              changeWhen(change.at, now: now, withDay: true),
              style: quiet.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        for (final line in [how, changeAlsoThere(change.actor)].nonNulls)
          Padding(
            padding: const EdgeInsets.only(left: 27),
            child: Text(line, style: quiet),
          ),
        const SizedBox(height: 12),
        Text(
          widget.fieldLabel ?? changeField(change, kind: widget.kind),
          style: quiet.copyWith(fontSize: 12.5),
        ),
        if (sides.after != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _Sides(before: sides.before, after: sides.after!),
          ),
        if (change.quote case final quote?) ...[
          const SizedBox(height: 8),
          Text('«$quote»', style: quiet.copyWith(fontSize: 13.5)),
        ],
        if (_problem case final problem?) ...[
          const SizedBox(height: 10),
          Text(problem, style: quiet.copyWith(color: scheme.error)),
        ],
        if (change.undoId != null || canChat) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (change.undoId case final undoId?)
                VbButton(
                  label: 'Deshacer',
                  variant: VbButtonVariant.secondary,
                  busy: _undoing,
                  onPressed: () => unawaited(_undo(undoId)),
                ),
              if (canChat)
                VbButton(
                  label: 'Ver chat',
                  variant: VbButtonVariant.secondary,
                  onPressed: () => _openChat(change.chatId!),
                ),
            ],
          ),
        ],
        if (before.isNotEmpty) ...[
          const SizedBox(height: 14),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: 4),
          for (final (index, other) in before.indexed) ...[
            if (index > 0) _hairline(context),
            _HistoryRow(
              change: other,
              kind: widget.kind,
              now: now,
              withDay: true,
              valueLabel: widget.valueLabel,
            ),
          ],
        ],
        if (widget.recordId != null) ...[
          SizedBox(height: before.isEmpty ? 14 : 4),
          Divider(height: 1, color: scheme.outlineVariant),
          _AllOfIt(
            count: _more ? null : _changes?.length,
            onTap: () => setState(() => _whole = true),
          ),
        ] else
          const SizedBox(height: 12),
      ],
    );
  }

  Widget _history(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = widget.clock();
    final changes = _changes;
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: scheme.onSurfaceVariant,
    );
    final rows = <Widget>[];
    String? day;
    // Lo último que se dijo de cada uno: quién estaba en el taller cambia con
    // el día; por dónde avisa un proveedor, no.
    final said = <ChangeActorKind, String>{};
    for (final change in changes ?? const <RecordChange>[]) {
      final heading = changeDay(change.at, now: now);
      if (heading != day) {
        said.remove(ChangeActorKind.person);
        rows.add(Padding(
          padding: EdgeInsets.only(top: day == null ? 10 : 14, bottom: 2),
          child: Text(
            heading,
            style: quiet.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ));
        day = heading;
      } else {
        rows.add(_hairline(context));
      }
      final origin = changeOrigin(change);
      rows.add(_HistoryRow(
        change: change,
        kind: widget.kind,
        now: now,
        valueLabel: widget.valueLabel,
        origin: origin != null && said[change.actor!.kind] != origin,
      ));
      if (origin != null) said[change.actor!.kind] = origin;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                'Historia',
                style: TextStyle(
                  fontSize: 17,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (widget.title case final title?) Text(title, style: quiet),
          ],
        ),
        ...rows,
        if (_reading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_failed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(child: Text('No se pudo leer', style: quiet)),
                VbButton(
                  label: 'Reintentar',
                  variant: VbButtonVariant.text,
                  onPressed: () => unawaited(_read()),
                ),
              ],
            ),
          )
        else if (changes?.isEmpty ?? true)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text('Sin cambios anotados', style: quiet),
          )
        else if (_more)
          Align(
            alignment: Alignment.centerLeft,
            child: VbButton(
              label: 'Anteriores',
              variant: VbButtonVariant.text,
              density: VbDensity.touch,
              onPressed: () => unawaited(_read()),
            ),
          )
        else
          const SizedBox(height: 12),
      ],
    );
  }

  Widget _hairline(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 25),
        child: Divider(
          height: 1,
          color: VinabikeThemeRoles.of(context).hairline,
        ),
      );
}

/// La letra del ERP no trae «→»: la del sistema se ve de otra familia, y en la
/// web sale un cuadrado hasta que baja. Se dibuja.
List<InlineSpan> _drawnArrow(String text, Color color, double size) => [
      for (final (index, part) in text.split('→').indexed) ...[
        if (index > 0)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: size,
                color: color,
                semanticLabel: 'a',
              ),
            ),
          ),
        TextSpan(text: part),
      ],
    ];

/// De qué a qué. Un texto largo va entero, y debajo lo que decía antes: lo nuevo
/// ya está en la pantalla, y lo de antes no está en ninguna otra parte.
class _Sides extends StatelessWidget {
  const _Sides({required this.before, required this.after});

  final String? before;
  final String after;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (after.length > 60 || (before?.length ?? 0) > 60) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            after,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: scheme.onSurface,
            ),
          ),
          if (before case final before?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Antes: $before',
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      );
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 17,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        children: [
          if (before case final before?)
            TextSpan(
              children: _drawnArrow('$before → ', scheme.onSurfaceVariant, 17),
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          TextSpan(text: after),
        ],
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.change,
    required this.kind,
    required this.now,
    this.withDay = false,
    this.valueLabel,
    this.origin = true,
  });

  final RecordChange change;
  final ChangeKind kind;
  final DateTime now;
  final bool withDay;
  final ChangeValueLabel? valueLabel;

  /// Dice de quién es la cuenta y quién estaba; falso si ya lo dijo la fila de
  /// arriba. En voz alta va siempre: las filas se leen de a una.
  final bool origin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    ({String title, String? detail}) say(bool origin) => changeLine(change,
        now: now, kind: kind, label: valueLabel, origin: origin);
    final line = say(origin);
    final time = shopClock(change.at);
    return Semantics(
      container: true,
      label: [
        changeActorName(change.actor),
        line.title.replaceAll('→', 'a'),
        if (say(true).detail case final detail?) detail,
        changeWhen(change.at, now: now, withDay: true),
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 25,
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ChangeSign(change.actor, size: 15),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children:
                          _drawnArrow(line.title, scheme.onSurfaceVariant, 14),
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (line.detail case final detail?)
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              withDay ? changeWhen(change.at, now: now, withDay: true) : time,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Toda la historia», con cuántos cambios son.
class _AllOfIt extends StatelessWidget {
  const _AllOfIt({required this.count, required this.onTap});

  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Toda la historia',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (count case final count?)
              Text(
                '$count',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// La marca mide lo que mide su texto. En una pantalla táctil, un toque a menos
/// de 24 de su centro cae en ella si ahí no hay otro control: se toca en
/// 48 × 48 sin abrir la fila que la contiene. Con mouse no cambia nada.
///
/// [ChangeMarksScope] ya lo trae; se pone aparte sólo donde se usa
/// [ChangeMarkButton] sin él.
class ChangeMarkReach extends SingleChildRenderObjectWidget {
  const ChangeMarkReach({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMarkReach();
}

class _RenderMarkReach extends RenderProxyBox {
  static const double _reach = kMinInteractiveDimension / 2;

  static bool get _touch => switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => true,
        _ => false,
      };

  final Set<_RenderMarkTarget> marks = {};

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      super.hitTest(result, position: _markNear(position) ?? position);

  /// El centro de la marca más cercana, si el toque es para ella.
  Offset? _markNear(Offset position) {
    if (!_touch || marks.isEmpty || !size.contains(position)) return null;
    _RenderMarkTarget? nearest;
    Offset? center;
    for (final mark in marks) {
      if (!mark.hasSize) continue;
      final at = MatrixUtils.transformPoint(
        mark.getTransformTo(this),
        mark.size.center(Offset.zero),
      );
      final away = position - at;
      if (away.dx.abs() <= math.max(_reach, mark.size.width / 2) &&
          away.dy.abs() <= math.max(_reach, mark.size.height / 2) &&
          (center == null ||
              away.distanceSquared < (position - center).distanceSquared)) {
        nearest = mark;
        center = at;
      }
    }
    if (nearest == null || center == null) return null;
    // Tapada, o fuera de lo que se ve de la lista: no se toca.
    final there = BoxHitTestResult();
    super.hitTest(there, position: center);
    if (!there.path.any((entry) => identical(entry.target, nearest))) {
      return null;
    }
    // Ahí hay otro control, que no es la fila que la contiene: manda ése.
    final holders = <Object?>{};
    for (RenderObject? up = nearest; up != null; up = up.parent) {
      holders.add(up);
    }
    final here = BoxHitTestResult();
    super.hitTest(here, position: position);
    return here.path.any((entry) =>
            entry.target is RenderPointerListener &&
            !holders.contains(entry.target))
        ? null
        : center;
  }
}

/// Dónde está cada marca, para el [ChangeMarkReach] que la contiene.
class _MarkTarget extends SingleChildRenderObjectWidget {
  const _MarkTarget({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMarkTarget();
}

class _RenderMarkTarget extends RenderProxyBox {
  _RenderMarkReach? _holder;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    RenderObject? up = parent;
    while (up != null && up is! _RenderMarkReach) {
      up = up.parent;
    }
    _holder = (up as _RenderMarkReach?)?..marks.add(this);
  }

  @override
  void detach() {
    _holder?.marks.remove(this);
    _holder = null;
    super.detach();
  }
}
