import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/bikeshop_models.dart';
import '../services/bike_identity_draft.dart';

/// La foto de una bici en una lista: chica, entera y siempre del mismo tamaño.
///
/// La imagen de catálogo que deja el ingreso por fotos es apaisada (3 a 2) y
/// en fondo blanco, así que el cuadro lleva esa forma y la bici se ve
/// completa. Mientras carga, o si no llega, queda el ícono de siempre en el
/// mismo espacio: la tarjeta nunca salta.
class BikePhotoThumbnail extends StatelessWidget {
  const BikePhotoThumbnail({
    super.key,
    required this.url,
    this.width = 84,
    this.height = 56,
  });

  final String url;
  final double width;
  final double height;

  /// La foto que representa a un trabajo: la de su primera bici que tenga una.
  static String? urlOf(Iterable<Bike> bikes) {
    for (final bike in bikes) {
      final photo = BikeIdentityDraft.photosOf(bike).firstOrNull;
      if (photo != null) return photo;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final empty = Center(
      child: Icon(
        Icons.pedal_bike_outlined,
        size: 20,
        color: colors.onSurfaceVariant,
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        child: CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          // Sólo el ancho: con ancho y alto la foto se deforma a esa medida.
          memCacheWidth:
              (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          placeholder: (_, __) => empty,
          errorWidget: (_, __, ___) => empty,
        ),
      ),
    );
  }
}
