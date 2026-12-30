import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../hr/models/staff_clock.dart';
import '../../hr/widgets/forgotten_exit_dialog.dart';
import '../../tasks/widgets/today_check_out_dialog.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import '../services/shop_computer_controller.dart';
import 'shop_clock_list.dart';

/// El reloj control en el computador del taller, con el cambio de cuenta prendido.
///
/// Marcar la entrada pide de una vez confirmarse en el teléfono, y marcar la salida
/// ofrece la cuenta a quien sigue. La marca queda siempre: lo demás viene después.
class ShopClockPanel extends StatefulWidget {
  const ShopClockPanel({super.key, required this.shop});

  final ShopComputerController shop;

  @override
  State<ShopClockPanel> createState() => _ShopClockPanelState();
}

class _ShopClockPanelState extends State<ShopClockPanel> {
  String? _marking;

  /// Lo que quedó marcado de quien no cambia nada en la pantalla, o lo que no se pudo.
  ({String text, bool failed})? _said;

  ShopComputerController get _shop => widget.shop;

  @override
  void initState() {
    super.initState();
    unawaited(_shop.look());
  }

  /// A quién le toca: quien está por llegar, o la cuenta abierta si hoy no ha marcado.
  String? _nextOf(ShopComputer computer, DateTime now) {
    for (final person in computer.crew) {
      final comes = person.comesAt;
      if (!person.isHere &&
          person.left == null &&
          comes != null &&
          comes.difference(now).abs() < const Duration(minutes: 90)) {
        return person.employeeId;
      }
    }
    final desk = computer.employee(computer.desk?.employeeId);
    return desk == null || desk.isHere || desk.left != null || desk.remote
        ? null
        : desk.employeeId;
  }

  Future<void> _mark(ShopPerson person) async {
    if (_marking != null) return;
    final leaving = person.isHere;
    // No marcó su salida otro día: se cierra con la entrada de hoy.
    DateTime? leftAt;
    if (person.forgot case final forgot?) {
      final answer = await askForgottenExit(context,
          name: person.firstName, forgot: forgot, clock: () => _shop.now);
      if (answer == null || !mounted) return;
      leftAt = answer.leftAt;
    }
    setState(() {
      _marking = person.employeeId;
      _said = null;
    });
    final ClockMark mark;
    try {
      mark = await _shop.clock(person.employeeId,
          leaving: leaving, leftAt: leftAt);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _marking = null;
        _said = (
          text: '${person.firstName}: no se registró la '
              '${leaving ? 'salida' : 'entrada'}',
          failed: true,
        );
      });
      return;
    }
    if (!mounted) return;
    setState(() => _marking = null);
    final at = mark.at;
    if (at == null) {
      setState(() => _said = (
            text: '${person.firstName} no tenía la entrada marcada',
            failed: false,
          ));
      return;
    }
    if (leaving) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => TodayCheckOutDialog(
          employeeId: person.employeeId,
          name: person.firstName,
          at: at.toLocal(),
        ),
      );
      return;
    }
    if (!person.canEnter) {
      setState(() => _said = (
            text: ShopCopy.entered(person, mark, _shop.now),
            failed: false,
          ));
    } else if (person.userId != _shop.computer.desk?.userId) {
      await _shop.enter(person, clocked: at);
    } else {
      // Ya está en su cuenta: parte por lo que hay que hacer.
      context.read<AgentTodayController?>()?.welcome(person.firstName);
      context
          .read<RightToolbarService?>()
          ?.openAssistant(tab: AssistantTab.today);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _shop,
        builder: (context, _) => _panel(context),
      );

  Widget _panel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final now = _shop.now;
    final said = _said;
    return ColoredBox(
      color: scheme.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: roles.hairline),
            ),
            child: ShopClockList(
              crew: _shop.computer.crew,
              now: now,
              marking: _marking,
              next: _nextOf(_shop.computer, now),
              onMark: (person) => unawaited(_mark(person)),
            ),
          ),
          if (said != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
              child: Semantics(
                liveRegion: true,
                child: Row(children: [
                  Icon(
                    said.failed
                        ? Icons.error_outline_rounded
                        : Icons.check_rounded,
                    size: 20,
                    color: said.failed
                        ? roles.danger.accent
                        : roles.success.accent,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      said.text,
                      key: const ValueKey('shop-clock-said'),
                      style: TextStyle(
                        fontSize: 15,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w600,
                        color: said.failed
                            ? roles.danger.accent
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
