import 'package:flutter/material.dart';

import '../../../shared/widgets/person_face.dart';

/// La cara de alguien en el computador del taller: su foto, o su inicial con un color
/// que es siempre el mismo. Con [hollow], sólo el contorno: está a un toque, no en la
/// pantalla.
class ShopFace extends StatelessWidget {
  const ShopFace({
    super.key,
    required this.id,
    required this.name,
    this.photo,
    this.size = 40,
    this.hollow = false,
  });

  final String id, name;
  final String? photo;
  final double size;
  final bool hollow;

  @override
  Widget build(BuildContext context) =>
      PersonFace(id: id, name: name, photo: photo, size: size, hollow: hollow);
}
