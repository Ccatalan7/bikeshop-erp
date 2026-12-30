import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import '../services/shop_computer_controller.dart';
import 'shop_buttons.dart';
import 'shop_face.dart';

/// Quién está en el computador del taller, arriba a la derecha. Los demás que están
/// adentro van al lado, sólo con su inicial: un toque y es su cuenta.
///
/// En otro equipo, o con el cambio de cuenta apagado, no ocupa nada.
class ShopPeoplePill extends StatelessWidget {
  const ShopPeoplePill({super.key});

  static const double height = 34;
  static const double _face = 26;

  /// Más que esto no cabe sin robarle sitio a las pestañas: el resto está en el menú.
  static const int _others = 3;

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopComputerController?>();
    final desk = shop?.computer.desk;
    if (shop == null || !shop.works || desk == null) {
      return const SizedBox.shrink();
    }
    final shell = VinabikeThemeRoles.of(context).shell;
    final person = shop.person;
    final others = shop.computer.whoCanTakeOver(besides: desk.userId);
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Material(
        color: shell.raised,
        shape: StadiumBorder(side: BorderSide(color: shell.edge)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: height,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Builder(
              builder: (pill) => Tooltip(
                message: 'Cuenta de ${desk.name}',
                excludeFromSemantics: true,
                child: Semantics(
                  button: true,
                  label: 'Cuenta de ${desk.name}',
                  onTap: () => unawaited(_menu(pill, shop)),
                  excludeSemantics: true,
                  child: InkWell(
                    key: const ValueKey('shop-people'),
                    onTap: () => unawaited(_menu(pill, shop)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(3, 0, 11, 0),
                      child: Row(children: [
                        ShopFace(
                          id: desk.userId,
                          name: desk.name,
                          photo: person?.photo,
                          size: _face,
                        ),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: Text(
                            desk.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.2,
                              letterSpacing: 0,
                              fontWeight: FontWeight.w700,
                              color: shell.foreground,
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
            for (final other in others.take(_others))
              _Other(
                person: other,
                onPressed: () => unawaited(shop.enter(other)),
              ),
            if (others.isNotEmpty) const SizedBox(width: 3),
          ]),
        ),
      ),
    );
  }

  static Future<void> _menu(
      BuildContext pill, ShopComputerController shop) async {
    unawaited(shop.look());
    final choice = await showVbAnchoredPopover<_Choice>(
      anchorContext: pill,
      minWidth: 318,
      gap: 8,
      barrierLabel: 'Cerrar',
      builder: (_) => _ShopPeopleMenu(shop: shop),
    );
    switch (choice) {
      case _ChangeTo(:final person):
        await shop.enter(person);
      case _Leave():
        await shop.close();
      case null:
        break;
    }
  }
}

class _Other extends StatelessWidget {
  const _Other({required this.person, required this.onPressed});

  final ShopPerson person;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = 'Cambiar a ${person.firstName}';
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: InkResponse(
          key: ValueKey('shop-switch-${person.userId}'),
          onTap: onPressed,
          radius: 17,
          child: SizedBox(
            width: 32,
            height: ShopPeoplePill.height,
            child: Center(
              child: ShopFace(
                id: person.userId ?? person.employeeId,
                name: person.firstName,
                size: ShopPeoplePill._face,
                hollow: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

sealed class _Choice {
  const _Choice();
}

class _ChangeTo extends _Choice {
  const _ChangeTo(this.person);
  final ShopPerson person;
}

class _Leave extends _Choice {
  const _Leave();
}

/// Quién está, los demás con «Cambiar», y cerrar.
class _ShopPeopleMenu extends StatefulWidget {
  const _ShopPeopleMenu({required this.shop});

  final ShopComputerController shop;

  @override
  State<_ShopPeopleMenu> createState() => _ShopPeopleMenuState();
}

class _ShopPeopleMenuState extends State<_ShopPeopleMenu> {
  bool _everyone = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.shop,
        builder: (context, _) => _panel(context),
      );

  Widget _panel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shop = widget.shop;
    final desk = shop.computer.desk;
    final now = shop.now;
    final here = shop.computer.whoCanTakeOver(besides: desk?.userId);
    final away = [
      for (final person in shop.computer.crew)
        if (person.canEnter &&
            person.userId != desk?.userId &&
            !here.contains(person))
          person,
    ];
    final others = [...here, if (_everyone) ...away];
    return Material(
      color: scheme.surfaceContainerLowest,
      elevation: 8,
      shadowColor: VinabikeThemeRoles.of(context).shadow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: SizedBox(
        width: 318,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (desk != null)
              _MenuRow(
                first: true,
                leading: ShopFace(
                  id: desk.userId,
                  name: desk.name,
                  photo: shop.person?.photo,
                  size: 34,
                ),
                title: desk.name,
                line: desk.left != null
                    ? 'Salió ${ShopCopy.clock(desk.left!)}'
                    : desk.since == null
                        ? null
                        : 'Desde ${ShopCopy.clock(desk.since!)}',
                trailing:
                    Icon(Icons.check_rounded, size: 21, color: scheme.primary),
              ),
            for (final person in others)
              _MenuRow(
                leading: ShopFace(
                  id: person.userId ?? person.employeeId,
                  name: person.firstName,
                  photo: person.photo,
                  size: 34,
                ),
                title: person.firstName,
                line: ShopCopy.underName(person, now),
                trailing: ShopQuietButton(
                  key: ValueKey('shop-change-${person.userId}'),
                  label: 'Cambiar',
                  onPressed: () => Navigator.pop(context, _ChangeTo(person)),
                ),
              ),
            if (away.isNotEmpty && !_everyone)
              _MenuRow(
                key: const ValueKey('shop-other-person'),
                leading: Icon(Icons.group_outlined,
                    size: 21, color: scheme.onSurfaceVariant),
                title: 'Otra persona',
                onTap: () => setState(() => _everyone = true),
              ),
            _MenuRow(
              key: const ValueKey('shop-close'),
              leading: Icon(Icons.lock_outline_rounded,
                  size: 21, color: scheme.onSurfaceVariant),
              title: 'Cerrar el computador',
              onTap: () => Navigator.pop(context, const _Leave()),
            ),
          ]),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.leading,
    required this.title,
    this.line,
    this.trailing,
    this.first = false,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String? line;
  final Widget? trailing;
  final bool first;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          border: first
              ? null
              : Border(
                  top: BorderSide(
                      color: VinabikeThemeRoles.of(context).hairline),
                ),
        ),
        child: Row(children: [
          SizedBox(width: 34, child: Center(child: leading)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.25,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if (line case final line?)
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.3,
                      letterSpacing: 0,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 10),
            trailing,
          ],
        ]),
      ),
    );
  }
}

/// La cuenta de la pantalla es de alguien que ya se fue, y hay otra persona: lo que se
/// haga queda a nombre de quien no está. No frena nada; ofrece el cambio.
class ShopAccountBand extends StatelessWidget {
  const ShopAccountBand({super.key});

  static const double height = 56;

  /// Cuánto baja lo de más abajo.
  static double heightOf(BuildContext context) =>
      context.select<ShopComputerController?, bool>(
              (shop) => shop?.wrongAccount ?? false)
          ? height
          : 0;

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopComputerController?>();
    final desk = shop?.computer.desk;
    if (shop == null || desk == null || !shop.wrongAccount) {
      return const SizedBox.shrink();
    }
    final tone = VinabikeThemeRoles.of(context).warning;
    final here = [
      for (final person in shop.computer.crew)
        if (person.isHere && person.userId != desk.userId) person,
    ];
    // Quien puede tomar la cuenta. Alguien que no tiene cuenta propia no puede.
    final next = shop.computer.whoCanTakeOver(besides: desk.userId).firstOrNull;
    final left = desk.left ?? shop.person?.left;
    final who = here.map((person) => person.firstName).join(' y ');
    return Semantics(
      container: true,
      child: Container(
        height: height,
        color: tone.container,
        padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
        child: Row(children: [
          Icon(Icons.desktop_mac_outlined, size: 22, color: tone.onContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: 'Cuenta de ${desk.name}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text: [
                    '',
                    if (left != null) 'salió ${ShopCopy.clock(left)}',
                    if (who.isNotEmpty)
                      '${here.length == 1 ? 'está' : 'están'} $who',
                  ].join(' · '),
                ),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                letterSpacing: 0,
                color: tone.onContainer,
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (next != null)
            FilledButton(
              key: const ValueKey('shop-band-change'),
              onPressed: () => unawaited(shop.enter(next)),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 42),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                backgroundColor: tone.accent,
                foregroundColor: tone.onAccent,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11)),
                textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: 15,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w700),
              ),
              child: Text('Cambiar a ${next.firstName}'),
            ),
        ]),
      ),
    );
  }
}
