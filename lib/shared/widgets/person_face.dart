import 'package:flutter/material.dart';

import '../themes/vinabike_theme_roles.dart';

/// La cara de alguien del taller, en cualquier pantalla: su foto, o su inicial
/// con un color que es siempre el mismo. [here] pone el punto de quien está;
/// [hollow], sólo el contorno.
class PersonFace extends StatelessWidget {
  const PersonFace({
    super.key,
    required this.id,
    required this.name,
    this.photo,
    this.size = 40,
    this.here = false,
    this.hollow = false,
    this.ring,
  });

  /// De qué sale su color: el id de su cuenta, o el de su ficha.
  final String id;
  final String name;
  final String? photo;
  final double size;
  final bool here;
  final bool hollow;

  /// El color del borde del punto: el del fondo donde va.
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final fills = [
      (roles.avatarB, roles.onAvatarB),
      (roles.avatarC, roles.onAvatarC),
      (roles.avatarA, roles.onAvatarA),
      (roles.avatarD, roles.onAvatarD),
    ];
    final (fill, ink) = fills[
        id.codeUnits.fold(0, (sum, unit) => (sum * 31 + unit) & 0x7fffffff) %
            fills.length];
    final trimmed = name.trim();
    final initial = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: hollow ? null : fill,
        border: hollow
            ? Border.all(color: roles.shell.mutedForeground, width: 1.5)
            : null,
      ),
      child: Text(
        trimmed.isEmpty ? '·' : trimmed.characters.first.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: size * .43,
          height: 1,
          letterSpacing: 0,
          fontWeight: FontWeight.w700,
          color: hollow ? roles.shell.foreground : ink,
        ),
      ),
    );
    final picture = photo;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(clipBehavior: Clip.none, children: [
          if (picture == null || hollow)
            initial
          else
            ClipOval(
              child: Image.network(
                picture,
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth:
                    (size * MediaQuery.devicePixelRatioOf(context)).round(),
                errorBuilder: (_, __, ___) => initial,
              ),
            ),
          if (here)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: size * .3,
                height: size * .3,
                decoration: BoxDecoration(
                  color: roles.success.accent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ring ?? Theme.of(context).colorScheme.surface,
                    width: 2,
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
