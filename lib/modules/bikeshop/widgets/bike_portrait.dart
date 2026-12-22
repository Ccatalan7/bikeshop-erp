import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/bikeshop_models.dart';
import '../services/bike_identity_draft.dart';
import '../services/bike_model_images.dart';
import '../services/bike_type_review.dart';
import 'bike_silhouette.dart';

/// One projection per surface, never a catalog request per result. A missing
/// connection or an old database must not block the workshop.
class BikeImageScope extends StatefulWidget {
  const BikeImageScope(
      {super.key,
      required this.tenantId,
      this.modelId,
      this.refresh = 0,
      required this.child});
  final String? tenantId;
  final String? modelId;
  final int refresh;
  final Widget child;

  @override
  State<BikeImageScope> createState() => _BikeImageScopeState();
}

class _BikeImageScopeState extends State<BikeImageScope> {
  BikeModelImages? _images;
  int _revision = 0;
  @override
  void initState() {
    super.initState();
    BikeModelImages.changes.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(BikeImageScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tenantId != widget.tenantId ||
        oldWidget.modelId != widget.modelId) {
      _images = null;
      _load();
    } else if (widget.refresh != oldWidget.refresh) {
      _load();
    }
  }

  Future<void> _load() async {
    final rev = ++_revision;
    final tenant = widget.tenantId;
    if (tenant == null || tenant.isEmpty) return;
    try {
      final index = await BikeModelImages.load(tenant, modelId: widget.modelId);
      if (mounted && rev == _revision) setState(() => _images = index);
    } catch (_) {
      debugPrint('Imágenes de modelos no disponibles');
    }
  }

  @override
  void dispose() {
    BikeModelImages.changes.removeListener(_load);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Provider<BikeModelImages?>.value(value: _images, child: widget.child);
}

/// Own photo (also the pending edit), exact catalog reference, or local
/// silhouette. Nothing on this path is ever added to the bike's photo list.
class BikePortrait extends StatelessWidget {
  const BikePortrait(
      {super.key, required this.bike, this.draft, this.markers = const []});
  final Bike bike;
  final BikeIdentityDraft? draft;
  final List<BikeSilhouetteMarker> markers;

  @override
  Widget build(BuildContext context) {
    final index = context.watch<BikeModelImages?>();
    final edit = draft;
    final photo =
        (edit?.photos ?? BikeIdentityDraft.photosOf(bike)).firstOrNull;
    final Uint8List? pending = edit?.newPhotos.firstOrNull?.bytes;
    final match = edit == null
        ? bike
        : Bike(
            tenantId: bike.tenantId,
            customerId: bike.customerId,
            brandId: edit.brand?.id,
            brand: edit.brand?.name,
            modelId: edit.model?.id,
            model: edit.model?.name,
            color: edit.text(BikeIdentityField.color),
          );
    final path = index?.resolve(match);
    final colors = Theme.of(context).colorScheme;
    final type = edit == null
        ? bike.bikeType
        : BikeType.fromDbValue(edit.text(BikeIdentityField.bikeType));
    final object = bikeObjectOf(match);
    final silhouette = BikeSilhouette(
        bikeType: type,
        wheelSize: edit == null
            ? bike.wheelSize
            : edit.text(BikeIdentityField.wheelSize),
        object: object,
        colorText: match.color,
        semanticLabel: 'Silueta · ${switch (object) {
          BikeObject.wheel => 'Rueda',
          BikeObject.wheelchair => 'Silla de ruedas',
          BikeObject.scooter => 'Scooter',
          null => type?.displayName ?? 'Bicicleta',
        }}');
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ColoredBox(
        color: colors.surfaceContainerHigh,
        child: LayoutBuilder(builder: (context, box) {
          final pixels = (box.maxWidth * MediaQuery.devicePixelRatioOf(context))
              .ceil()
              .clamp(1, 1536);
          Widget reference() {
            if (path == null) return silhouette;
            return Stack(fit: StackFit.expand, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Image.network(BikeModelImages.url(path),
                    fit: BoxFit.contain,
                    cacheWidth: pixels,
                    excludeFromSemantics: true,
                    errorBuilder: (_, __, ___) => silhouette),
              ),
              Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(3, 0, 3, 2),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Imagen referencial',
                            style: TextStyle(
                                fontSize: 11,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurfaceVariant))),
                  )),
            ]);
          }

          final picture = photo != null
              ? Image.network(photo,
                  semanticLabel: 'Foto de ${bike.displayName}',
                  fit: BoxFit.contain,
                  cacheWidth: pixels,
                  errorBuilder: (_, __, ___) => silhouette)
              : pending != null
                  ? Image.memory(pending,
                      fit: BoxFit.contain,
                      semanticLabel: 'Foto nueva',
                      cacheWidth: pixels,
                      errorBuilder: (_, __, ___) => silhouette)
                  : reference();
          return BikeSystemMarkers(markers: markers, child: picture);
        }),
      ),
    );
  }
}
