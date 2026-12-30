import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../hr/widgets/forgotten_exit_dialog.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import '../services/shop_computer_controller.dart';
import 'shop_buttons.dart';

/// Arriba de «Hoy», en el computador del taller: quien tiene la cuenta abierta y no ha
/// marcado su entrada la marca ahí mismo. Entrar al computador no marca nada por sí solo.
class ShopMarkEntry extends StatefulWidget {
  const ShopMarkEntry({super.key});

  @override
  State<ShopMarkEntry> createState() => _ShopMarkEntryState();
}

class _ShopMarkEntryState extends State<ShopMarkEntry> {
  bool _marking = false, _failed = false;

  Future<void> _mark(ShopComputerController shop, ShopPerson me) async {
    // No marcó su salida otro día: se cierra con la entrada de hoy.
    DateTime? leftAt;
    if (me.forgot case final forgot?) {
      final answer = await askForgottenExit(context,
          name: me.firstName, forgot: forgot, clock: () => shop.now);
      if (answer == null || !mounted) return;
      leftAt = answer.leftAt;
    }
    setState(() {
      _marking = true;
      _failed = false;
    });
    try {
      await shop.clock(me.employeeId, leaving: false, leftAt: leftAt);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopComputerController?>();
    final me = shop?.person;
    if (shop == null || !shop.works || me == null || me.isHere || me.remote) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final left = me.left;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Icon(Icons.schedule_rounded, size: 20, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              _failed
                  ? 'No se registró'
                  : left == null
                      ? 'Sin entrada hoy'
                      : 'Salió ${ShopCopy.clock(left)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                letterSpacing: 0,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        ShopQuietButton(
          key: const ValueKey('shop-mark-entry'),
          label: 'Marcar ${ShopCopy.clock(shop.now)}',
          main: true,
          busy: _marking,
          onPressed: () => unawaited(_mark(shop, me)),
        ),
      ]),
    );
  }
}
