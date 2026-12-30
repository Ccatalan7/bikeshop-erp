import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../hr/widgets/forgotten_exit_dialog.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import '../services/shop_computer_controller.dart';
import 'shop_buttons.dart';
import 'shop_clock_list.dart';
import 'shop_entering_view.dart';
import 'shop_face.dart';

/// La pantalla de entrada del computador del taller: la hora, y a la derecha quién
/// trabaja aquí. Se toca el nombre y se entra con el teléfono.
class ShopLockScreen extends StatefulWidget {
  const ShopLockScreen({super.key, required this.controller});

  final ShopComputerController controller;

  @override
  State<ShopLockScreen> createState() => _ShopLockScreenState();
}

enum _Side { people, everyone, password, clock }

class _ShopLockScreenState extends State<ShopLockScreen> {
  _Side _side = _Side.people;
  Timer? _minute;
  String? _marking, _said;

  ShopComputerController get _shop => widget.controller;

  @override
  void initState() {
    super.initState();
    _shop.addListener(_changed);
    _nextMinute();
  }

  @override
  void dispose() {
    _minute?.cancel();
    _shop.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _nextMinute() {
    final now = _shop.now;
    _minute = Timer(
      Duration(seconds: 60 - now.second, milliseconds: 50),
      () {
        if (!mounted) return;
        setState(() {});
        _nextMinute();
      },
    );
  }

  /// Los que entran desde aquí. Quien no trabaja en el local va en «Otra persona».
  List<ShopPerson> get _people {
    final all = [
      for (final person in _shop.computer.crew)
        if (person.canEnter) person,
    ];
    if (_side == _Side.everyone) return all;
    final here = [
      for (final person in all)
        if (!person.remote || person.isHere) person,
    ];
    return here.isEmpty ? all : here;
  }

  bool get _hidesSomeone =>
      _side != _Side.everyone &&
      _people.length <
          _shop.computer.crew.where((person) => person.canEnter).length;

  void _pick(ShopPerson person) {
    if (_side == _Side.password) {
      _shop.usePassword(person);
    } else {
      unawaited(_shop.enter(person));
    }
    if (_side != _Side.people) setState(() => _side = _Side.people);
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
    String said;
    try {
      final mark = await _shop.clock(person.employeeId,
          leaving: leaving, leftAt: leftAt);
      final at = mark.at;
      said = at == null
          ? '${person.firstName} no tenía la entrada marcada'
          : leaving
              ? 'Salida de ${person.firstName} · ${ShopCopy.clock(at)}'
              : ShopCopy.entered(person, mark, _shop.now);
    } catch (_) {
      said = leaving ? 'No se registró la salida' : 'No se registró la entrada';
    }
    if (mounted) {
      setState(() {
        _marking = null;
        _said = said;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      key: const ValueKey('shop-lock'),
      backgroundColor: scheme.surface,
      body: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 820;
        final band = _Band(
          computer: _shop.computer,
          now: _shop.now,
          tall: wide,
        );
        final side = Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
                horizontal: wide ? 56 : 24, vertical: wide ? 40 : 24),
            child: _right(context),
          ),
        );
        return wide
            ? Row(children: [
                SizedBox(
                  width: (box.maxWidth * .416).clamp(340.0, 620.0),
                  child: band,
                ),
                Expanded(child: side),
              ])
            : Column(children: [band, Expanded(child: side)]);
      }),
    );
  }

  Widget _right(BuildContext context) {
    final entering = _shop.entering;
    if (entering != null) {
      return ShopEnteringView(
        controller: _shop,
        entering: entering,
        big: true,
      );
    }
    final now = _shop.now;
    if (_side == _Side.clock) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Heading('Reloj control'),
          ShopClockList(
            crew: _shop.computer.crew,
            now: now,
            marking: _marking,
            onMark: _mark,
            roomy: true,
          ),
          if (_said case final said?) _Said(said),
          _Links([
            ('Volver', () => setState(() => _side = _Side.people)),
          ]),
        ],
      );
    }
    final people = _people;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_side == _Side.password) const _Heading('Con contraseña'),
        if (people.isEmpty)
          _Offline(onRetry: _shop.look)
        else
          for (final (index, person) in people.indexed)
            _PersonRow(
              person: person,
              now: now,
              first: index == 0,
              onTap: () => _pick(person),
            ),
        if (people.isNotEmpty)
          _Links([
            _side == _Side.password
                ? (
                    'Con el teléfono',
                    () => setState(() => _side = _Side.people)
                  )
                : (
                    'Usar contraseña',
                    () => setState(() => _side = _Side.password)
                  ),
            if (_hidesSomeone)
              ('Otra persona', () => setState(() => _side = _Side.everyone)),
            (
              'Reloj control',
              () => setState(() {
                    _side = _Side.clock;
                    _said = null;
                  })
            ),
          ]),
      ],
    );
  }
}

/// El lado oscuro: de quién es, qué hora es y hasta cuándo se atiende.
class _Band extends StatelessWidget {
  const _Band({required this.computer, required this.now, required this.tall});

  final ShopComputer computer;
  final DateTime now;
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final hour = Text(
      ShopCopy.clock(now),
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontSize: tall ? 124 : 64,
        height: .92,
        letterSpacing: tall ? -5 : -2.5,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: shell.foreground,
      ),
    );
    final brand = Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: shell.foreground,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(Icons.pedal_bike_rounded, size: 24, color: shell.canvas),
      ),
      const SizedBox(width: 11),
      Flexible(
        child: Text(
          computer.shopName ?? 'Viñabike',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            letterSpacing: 0,
            fontWeight: FontWeight.w700,
            color: shell.foreground,
          ),
        ),
      ),
    ]);
    final day = Text(
      ShopCopy.day(now),
      style: TextStyle(
        fontSize: tall ? 21 : 17,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
        color: shell.foreground,
      ),
    );
    final note = Text(
      computer.works ? ShopCopy.underDay(computer, now) : 'Sin conexión',
      style: TextStyle(
        fontSize: tall ? 16 : 14.5,
        letterSpacing: 0,
        color: shell.mutedForeground,
      ),
    );
    return ColoredBox(
      color: shell.canvas,
      child: tall
          ? Padding(
              // Arriba van los botones de la ventana.
              padding: const EdgeInsets.fromLTRB(48, 58, 32, 46),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  brand,
                  const Spacer(),
                  FittedBox(fit: BoxFit.scaleDown, child: hour),
                  const SizedBox(height: 18),
                  day,
                  const SizedBox(height: 6),
                  note,
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(24, 44, 24, 20),
              child: Row(children: [
                hour,
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [day, const SizedBox(height: 2), note],
                  ),
                ),
              ]),
            ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.person,
    required this.now,
    required this.first,
    required this.onTap,
  });

  final ShopPerson person;
  final DateTime now;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(
                top:
                    BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
      ),
      child: InkWell(
        key: ValueKey('shop-person-${person.employeeId}'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 20),
          child: Row(children: [
            ShopFace(
              id: person.userId ?? person.employeeId,
              name: person.firstName,
              photo: person.photo,
              size: 58,
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.firstName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 24,
                      height: 1.2,
                      letterSpacing: -.3,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ShopCopy.underName(person, now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      letterSpacing: 0,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                size: 28, color: scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 22,
            letterSpacing: -.2,
            fontWeight: FontWeight.w800,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      );
}

class _Said extends StatelessWidget {
  const _Said(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
        child: Semantics(
          liveRegion: true,
          child: Text(
            text,
            key: const ValueKey('shop-lock-said'),
            style: TextStyle(
              fontSize: 15.5,
              letterSpacing: 0,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      );
}

class _Links extends StatelessWidget {
  const _Links(this.links);
  final List<(String, VoidCallback)> links;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 26),
        padding: const EdgeInsets.only(top: 10),
        decoration: BoxDecoration(
          border: Border(
              top: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant)),
        ),
        child: Wrap(
          alignment: links.length == 1
              ? WrapAlignment.start
              : WrapAlignment.spaceBetween,
          children: [
            for (final (label, onPressed) in links)
              ShopLink(
                key: ValueKey('shop-lock-$label'),
                label: label,
                onPressed: onPressed,
              ),
          ],
        ),
      );
}

/// No se alcanzó a saber quién trabaja aquí.
class _Offline extends StatelessWidget {
  const _Offline({required this.onRetry});
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Heading('Sin conexión'),
          const SizedBox(height: 8),
          ShopButton(
            key: const ValueKey('shop-lock-retry'),
            label: 'Reintentar',
            onPressed: () => unawaited(onRetry()),
          ),
        ],
      );
}
