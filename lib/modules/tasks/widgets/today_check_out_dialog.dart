import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/unsaved_work.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../shop_computer/models/shop_computer.dart';
import '../../shop_computer/models/shop_computer_copy.dart';
import '../../shop_computer/services/shop_computer_controller.dart';
import '../../shop_computer/widgets/shop_face.dart';
import '../models/today_turn.dart';
import '../services/today_handoff_service.dart';
import 'today_handoff_page.dart';
import 'today_handoff_parts.dart';

/// Al marcar la salida: primero queda la hora, y debajo lo de hoy con a quién
/// pasárselo. Es el momento seguro: la salida se marca siempre, y de cada 10
/// salidas la línea de «Hoy» no alcanza a verse en una o dos.
///
/// La salida ya está guardada cuando esto se abre. Si no hay a quién, o ya se
/// pasó todo, sólo confirma la hora.
///
/// En el computador del taller, cuando la cuenta abierta es de quien se va, el mismo
/// botón cambia a la de quien sigue; si no queda nadie, lo cierra
/// ([ShopComputerController.afterLeaving]).
class TodayCheckOutDialog extends StatefulWidget {
  const TodayCheckOutDialog({
    super.key,
    required this.employeeId,
    required this.name,
    this.at,
    this.clock = DateTime.now,
  });

  final String employeeId;
  final String name;

  /// La hora que quedó marcada.
  final DateTime? at;
  final DateTime Function() clock;

  /// ¿Hay algo que ofrecerle a [employeeId]? Apagado, o si no tiene cuenta, no.
  static bool isOffered(BuildContext context, String? employeeId) =>
      context.read<AgentTodayController?>()?.today?.team?.person(employeeId) !=
      null;

  @override
  State<TodayCheckOutDialog> createState() => _TodayCheckOutDialogState();
}

class _TodayCheckOutDialogState extends State<TodayCheckOutDialog> {
  late final DateTime _at = widget.at ?? widget.clock();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Vuelve a leer con la salida ya marcada. Una lectura que venía de antes
  /// todavía la cuenta adentro: se pide otra, y nunca se la deja esperando.
  Future<void> _load() async {
    final today = context.read<AgentTodayController>();
    try {
      await () async {
        for (var turn = 0; turn < 2; turn++) {
          await today.refresh(quiet: true);
          final person = today.today?.team?.person(widget.employeeId);
          if (person == null || !person.isHere) return;
        }
      }()
          .timeout(const Duration(seconds: 6));
    } on TimeoutException {
      // Con lo que ya se sabía.
    }
    if (mounted) setState(() => _loading = false);
  }

  bool _offers(AgentTodayController controller) {
    final today = controller.today;
    final giver = today?.team?.person(widget.employeeId);
    final next = today?.team?.person(giver?.nextId);
    if (today == null || next == null) return false;
    return TodayTurn.suggested(today, giver: giver)
        .any((card) => TodayTurn.canTake(next, card));
  }

  /// Se decide una vez: al pasarlo todo ya no queda qué ofrecer, y lo que se
  /// pasó tiene que seguir a la vista con su «Deshacer».
  bool? _shows;

  void _close() => Navigator.of(context).pop();

  /// Lo que hace el botón grande en el computador del taller. Nulo: no cambia nada.
  TodayHandoffNext? _next(
          ShopComputerController shop, ShopAfterLeaving? after) =>
      switch (after) {
        ShopNextPerson(:final person) => (
            does: 'cambiar a ${person.firstName}',
            label: 'Cambiar a ${person.firstName}',
            employeeId: person.employeeId,
            go: () {
              _close();
              unawaited(shop.enter(person));
            },
          ),
        ShopNobodyLeft() => (
            does: 'cerrar el computador',
            label: 'Cerrar el computador',
            employeeId: null,
            go: () {
              _close();
              unawaited(shop.close());
            },
          ),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final shop = context.watch<ShopComputerController?>();
    final after = shop?.afterLeaving(widget.employeeId);
    final next = shop == null ? null : _next(shop, after);
    if (!_loading) _shows ??= _offers(controller);
    final shows = _shows ?? false;
    final screen = MediaQuery.sizeOf(context);
    final narrow = screen.width < 600;
    // Todavía lo ocupa: no se cierra solo a los dos minutos.
    void leaveOpen() {
      shop?.leaveOpen();
      _close();
    }

    return Dialog(
      key: const ValueKey('today-check-out'),
      clipBehavior: Clip.antiAlias,
      insetPadding: narrow
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 16)
          : const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Clocked(
              name: widget.name,
              at: agentTodayClock(_at),
              leaveLabel: next == null ? 'Salir' : 'Dejarlo abierto',
              onClose: !shows
                  ? null
                  : next == null
                      ? _close
                      : leaveOpen,
            ),
            if (next != null) _Kept(shop: shop!, employeeId: widget.employeeId),
            if (after is ShopNobodyLeft)
              const _Fact(child: Text('No queda nadie en el taller')),
            if (after case ShopNextWithoutAccount(:final people))
              for (final person in people) _WithoutAccount(person: person),
            if (_loading)
              const LinearProgressIndicator(minHeight: 2)
            else if (shows)
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.min(620, screen.height * 0.72),
                  ),
                  child: TodayHandoffPage(
                    shrinks: true,
                    giverId: widget.employeeId,
                    source: TodayHandoffSource.clock,
                    clock: widget.clock,
                    onClose: _close,
                    closeLabel: 'Salir',
                    next: next,
                  ),
                ),
              ),
            // Si el computador no cambia de persona, «OK» está desde el principio.
            if (!_loading || after == null)
              ..._below(shop, after, next, shows, leaveOpen),
          ],
        ),
      ),
    );
  }

  /// Los botones de más abajo: el que resuelve, si la lista de pendientes no trae el
  /// suyo, y lo otro que se puede hacer.
  List<Widget> _below(
    ShopComputerController? shop,
    ShopAfterLeaving? after,
    TodayHandoffNext? next,
    bool shows,
    VoidCallback leaveOpen,
  ) {
    final (String, VoidCallback)? main = shows
        ? null
        : next != null
            ? (next.label, next.go)
            : after is ShopNextWithoutAccount
                ? ('Dejarlo abierto', leaveOpen)
                : ('OK', _close);
    final (String, VoidCallback)? other = switch (after) {
      ShopNextPerson() when shows => ('Sólo cambiar', next!.go),
      ShopNobodyLeft() when shows => ('Sólo cerrar', next!.go),
      ShopNextPerson() || ShopNobodyLeft() => ('Dejarlo abierto', leaveOpen),
      ShopNextWithoutAccount() => (
          'Cerrar el computador',
          () {
            _close();
            unawaited(shop!.close());
          },
        ),
      null => null,
    };
    return [
      if (main case (final label, final onPressed)?)
        Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, other == null ? 20 : 6),
          child: TodayBigButton(
            key: const ValueKey('today-check-out-close'),
            label: label,
            onPressed: onPressed,
          ),
        ),
      if (other case (final label, final onPressed)?)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Center(
            child: AILink(
              key: const ValueKey('today-check-out-other'),
              label: label,
              touch: true,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              onPressed: onPressed,
            ),
          ),
        ),
    ];
  }
}

/// Un hecho sobre fondo gris, entre la hora y los botones.
class _Fact extends StatelessWidget {
  const _Fact({required this.child, this.leading, this.trailing});

  final Widget child;
  final Widget? leading;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(children: [
        if (leading case final leading?) ...[
          leading,
          const SizedBox(width: 11),
        ],
        Expanded(
          child: DefaultTextStyle.merge(
            style: TextStyle(
              fontSize: 15,
              letterSpacing: 0,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
            child: child,
          ),
        ),
        if (trailing case final trailing?)
          Text(
            trailing,
            style: TextStyle(
              fontSize: 14,
              letterSpacing: 0,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ]),
    );
  }
}

/// Lo de quien se va, que lo espera para cuando vuelva.
class _Kept extends StatelessWidget {
  const _Kept({required this.shop, required this.employeeId});

  final ShopComputerController shop;
  final String employeeId;

  @override
  Widget build(BuildContext context) {
    final desk = shop.computer.desk;
    final tabs = context.watch<WorkspaceManager?>()?.workspaces.length ?? 0;
    final drafts = UnsavedWork.kept;
    if (desk?.employeeId != employeeId || tabs < 2 && drafts == 0) {
      return const SizedBox.shrink();
    }
    return _Fact(
      leading: Icon(
        Icons.bookmark_added_outlined,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      trailing: [
        if (tabs > 0) ShopCopy.count(tabs, 'pestaña', 'pestañas'),
        if (drafts > 0) ShopCopy.count(drafts, 'borrador', 'borradores'),
      ].join(' · '),
      child: Text('Guardado para ${desk!.name}'),
    );
  }
}

/// Quien queda en el taller y no puede tomar la cuenta: por eso no se ofrece el cambio.
class _WithoutAccount extends StatelessWidget {
  const _WithoutAccount({required this.person});

  final ShopPerson person;

  @override
  Widget build(BuildContext context) => _Fact(
        leading: ShopFace(
          id: person.employeeId,
          name: person.firstName,
          photo: person.photo,
          size: 28,
        ),
        trailing: 'Sin cuenta',
        child: Text('Queda ${person.firstName}'),
      );
}

/// Quién salió y a qué hora.
class _Clocked extends StatelessWidget {
  const _Clocked({
    required this.name,
    required this.at,
    required this.leaveLabel,
    this.onClose,
  });

  final String name;
  final String at;
  final String leaveLabel;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = VinabikeThemeRoles.of(context).success;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 16),
      child: Row(
        children: [
          DecoratedBox(
            decoration:
                BoxDecoration(shape: BoxShape.circle, color: tone.container),
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Icon(Icons.check, size: 25, color: tone.accent),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Salida registrada',
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.35,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$name · $at',
                    style: TextStyle(
                      fontSize: 14.3,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onClose != null)
            AILink(
              key: const ValueKey('today-check-out-leave'),
              label: leaveLabel,
              touch: true,
              color: scheme.onSurface,
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}
