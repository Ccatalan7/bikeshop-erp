import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import 'shop_buttons.dart';
import 'shop_face.dart';

/// El reloj control del computador del taller: todos, con cuenta o sin ella, y el mismo
/// botón en la misma columna.
class ShopClockList extends StatelessWidget {
  const ShopClockList({
    super.key,
    required this.crew,
    required this.now,
    required this.onMark,
    this.marking,
    this.next,
    this.roomy = false,
  });

  final List<ShopPerson> crew;
  final DateTime now;
  final void Function(ShopPerson person) onMark;

  /// La marca de esta persona va en camino.
  final String? marking;

  /// A quién le toca marcar: su botón es el principal.
  final String? next;

  /// En la pantalla de entrada, que se lee de pie.
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, person) in crew.indexed)
          Container(
            key: ValueKey('shop-clock-${person.employeeId}'),
            padding: EdgeInsets.symmetric(
                horizontal: roomy ? 6 : 13, vertical: roomy ? 14 : 12),
            decoration: BoxDecoration(
              border: index == 0
                  ? null
                  : Border(
                      top: BorderSide(
                          color: VinabikeThemeRoles.of(context).hairline)),
            ),
            child: Row(children: [
              ShopFace(
                id: person.userId ?? person.employeeId,
                name: person.firstName,
                photo: person.photo,
                size: roomy ? 48 : 38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.firstName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: roomy ? 19 : 15.5,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      ShopCopy.underName(person, now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: roomy ? 14.5 : 13,
                        letterSpacing: 0,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ShopQuietButton(
                width: 132,
                label: person.isHere ? 'Marcar salida' : 'Marcar entrada',
                main: person.employeeId == next,
                busy: marking == person.employeeId,
                onPressed: marking == null ? () => onMark(person) : null,
              ),
            ]),
          ),
      ],
    );
  }
}
