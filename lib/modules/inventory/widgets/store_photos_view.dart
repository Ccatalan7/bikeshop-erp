import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/phone_frame.dart' show ScanCode;
import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/store_photos.dart';
import '../services/store_photos_controller.dart';
import '../services/store_photos_service.dart';
import 'store_photo_review.dart';

/// Las fotos que le faltan a la tienda: cada producto con su cuadro, que abre la
/// cámara. En el computador, un código para sacarlas con el celular.
class StorePhotosView extends StatelessWidget {
  const StorePhotosView({
    super.key,
    required this.controller,
    required this.route,
    this.header,
  });

  final StorePhotosController controller;

  /// La de esta página, para el código.
  final String route;

  /// En el escritorio, el título con su flecha.
  final Widget? header;

  static const String title = 'Fotos para la tienda';
  static const double wideMin = 760;

  static String waitingLabel(int waiting) =>
      waiting == 0 ? 'Todo tiene foto' : '$waiting sin foto';

  Future<void> _take(BuildContext context, StorePhotoItem item) async {
    // En un navegador la cámara se abre sólo como respuesta a un toque: nada va
    // antes que esto.
    final photo = await StorePhotosService.pick();
    if (photo == null || !context.mounted) return;
    final chosen = await showStorePhotoReview(context,
        item: item, photo: photo, again: StorePhotosService.pick);
    if (chosen != null) unawaited(controller.use(item, chosen));
  }

  Future<void> _takeShop(BuildContext context, ShopPhoto photo) async {
    final bytes = await StorePhotosService.pick(saved: true);
    if (bytes != null) unawaited(controller.useShop(photo, bytes));
  }

  Future<void> _mark(BuildContext context, StorePhotoItem item,
      {required bool missing}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (await controller.markMissing(item, missing: missing)) return;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('No se guardó')));
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= wideMin;
            final side = wide ? 24.0 : 12.0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (header case final header?)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: header,
                  ),
                Expanded(child: _body(context, wide: wide, side: side)),
              ],
            );
          }),
        ),
      );

  Widget _body(BuildContext context,
      {required bool wide, required double side}) {
    if (!controller.isReady) {
      return controller.error == null
          ? const Center(child: BrandedLoading(size: 96))
          : _Failed(onRetry: () => unawaited(controller.load()));
    }
    final list = RefreshIndicator(
      onRefresh: controller.load,
      child: ListView(
        key: const ValueKey('store-photos-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(side, header == null ? 6 : 0, side, 32),
        children: [
          ..._today(context, wide: wide),
          if (controller.offersShop) ..._shop(context, wide: wide),
        ],
      ),
    );
    // Un teléfono ya tiene la cámara; el computador le pasa la página.
    if (!wide || DeviceIdentity.isPhone) return list;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(child: list), _WithThePhone(route: route)],
    );
  }

  List<Widget> _today(BuildContext context, {required bool wide}) {
    final items = controller.items;
    final touch = !wide;
    if (items.isEmpty) return const [_Nothing()];
    final taken = items.length - controller.left;
    final tiles = [
      for (final item in items)
        _Product(
          key: ValueKey('store-photo-${item.id}'),
          item: item,
          sending: controller.sendingOf(item),
          marking: controller.isMarking(item),
          tall: wide,
          touch: touch,
          onTake: () => unawaited(_take(context, item)),
          onRetry: () => unawaited(controller.retry(item)),
          onMissing: () => unawaited(_mark(context, item, missing: true)),
          onFound: () => unawaited(_mark(context, item, missing: false)),
        ),
    ];
    return [
      AISurfaceTitle(
        title: 'Sobre una hoja blanca',
        trailing: '$taken de ${items.length}',
      ),
      if (wide)
        _Columns(children: tiles)
      else
        AISurface.rows(children: [
          for (final (index, tile) in tiles.indexed) ...[
            if (index > 0) const AISurfaceRule.inner(),
            tile,
          ],
        ]),
      if (controller.left == 0) _done(context, touch: touch),
    ];
  }

  Widget _done(BuildContext context, {required bool touch}) {
    final scheme = Theme.of(context).colorScheme;
    final others = controller.others;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
      child: Row(children: [
        Icon(Icons.check_circle_outline,
            size: 20, color: VinabikeThemeRoles.of(context).success.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            others == 0 ? 'Todo tiene foto' : 'Listo por hoy',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (others > 0)
          VbButton(
            key: const ValueKey('store-photos-more'),
            label: others == 1 ? 'Sacar la otra' : 'Sacar otras',
            variant: VbButtonVariant.secondary,
            busy: controller.isLoadingMore,
            onPressed: () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              if (await controller.more()) return;
              messenger
                ?..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('No cargó')));
            },
          ),
      ]),
    );
  }

  List<Widget> _shop(BuildContext context, {required bool wide}) {
    final slots = [
      for (final photo in ShopPhoto.values)
        _ShopSlot(
          key: ValueKey('store-photo-${photo.fileStem}'),
          photo: photo,
          url: controller.shopPhotoOf(photo),
          taken: controller.shopTakenOf(photo),
          sending: controller.shopSendingOf(photo),
          onTake: () => unawaited(_takeShop(context, photo)),
        ),
    ];
    return [
      const AISurfaceTitle(title: 'El local', trailing: 'Medios del sitio'),
      if (wide)
        _Columns(children: [
          for (final slot in slots)
            AISurface(padding: const EdgeInsets.all(12), child: slot),
        ])
      else
        AISurface(
          padding: const EdgeInsets.all(AISurface.inset),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (index, slot) in slots.indexed) ...[
              if (index > 0) const SizedBox(width: 12),
              Expanded(child: slot),
            ],
          ]),
        ),
    ];
  }
}

/// La que se sacó aquí, o la que está en el servidor.
ImageProvider? _imageOf(Uint8List? here, String? url) {
  if (here != null) return MemoryImage(here);
  return url == null ? null : NetworkImage(url);
}

/// De dos a cinco por fila, todas del mismo ancho.
class _Columns extends StatelessWidget {
  const _Columns({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 16.0;
        final columns = (box.maxWidth / 250).floor().clamp(2, 5);
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      });
}

/// Un producto: su cuadro a la izquierda y qué pasa con él. En el escritorio, el
/// cuadro arriba, como en la tienda.
class _Product extends StatelessWidget {
  const _Product({
    super.key,
    required this.item,
    required this.sending,
    required this.marking,
    required this.tall,
    required this.touch,
    required this.onTake,
    required this.onRetry,
    required this.onMissing,
    required this.onFound,
  });

  final StorePhotoItem item;
  final StorePhotoSending? sending;
  final bool marking, tall, touch;
  final VoidCallback onTake, onRetry, onMissing, onFound;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final outcome = item.outcome;
    final failed = sending?.failed ?? false;
    final uploading = sending != null && !failed;
    final slot = PhotoSlot(
      label: 'Foto',
      semanticLabel: 'Foto de ${item.name}',
      image: _imageOf(sending?.jpeg ?? outcome?.taken, outcome?.imageUrl),
      busy: uploading,
      failed: failed,
      missing: outcome?.missing ?? false,
      // La que quedó puesta se cambia con «Repetir», no por tocarla.
      onTap: uploading || marking
          ? null
          : failed
              ? onRetry
              : outcome == null
                  ? onTake
                  : null,
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.name,
          style: TextStyle(
            fontSize: 15,
            height: 1.3,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        _status(context, failed: failed, uploading: uploading),
        _link(context, failed: failed, uploading: uploading),
      ],
    );
    if (tall) {
      return AISurface(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(aspectRatio: 1, child: slot),
            const SizedBox(height: 12),
            words,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AISurface.inset, 14, AISurface.inset - AILink.padding, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox.square(dimension: 108, child: slot),
        const SizedBox(width: 14),
        Expanded(child: words),
      ]),
    );
  }

  Widget _status(BuildContext context,
      {required bool failed, required bool uploading}) {
    final scheme = Theme.of(context).colorScheme;
    final outcome = item.outcome;
    final done = VinabikeThemeRoles.of(context).success.accent;
    final (String text, Color color, IconData? icon) = failed
        ? ('No se subió', scheme.error, null)
        : uploading
            ? ('Subiendo', scheme.onSurfaceVariant, null)
            : switch (outcome) {
                null => (
                    [
                      if (item.stock case final stock?) '$stock en bodega',
                      if (item.sku case final sku?) sku,
                    ].join(' · '),
                    scheme.onSurfaceVariant,
                    null
                  ),
                StorePhotoOutcome(missing: true) => (
                    'No está',
                    scheme.onSurfaceVariant,
                    null
                  ),
                StorePhotoOutcome(hadPhoto: true) => (
                    'Ya tenía foto',
                    scheme.onSurfaceVariant,
                    null
                  ),
                StorePhotoOutcome(onSale: true) => (
                    'En la tienda',
                    done,
                    Icons.check
                  ),
                _ => ('Puesta', done, Icons.check),
              };
    return Semantics(
      liveRegion: sending != null || outcome != null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (icon != null) ...[
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.3,
              fontWeight: outcome == null && !failed
                  ? FontWeight.w500
                  : FontWeight.w600,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ]),
    );
  }

  /// Siempre en el mismo lugar: lo otro que se puede hacer con ella.
  Widget _link(BuildContext context,
      {required bool failed, required bool uploading}) {
    final outcome = item.outcome;
    final (String key, String label, VoidCallback action)? link = failed
        ? ('retry', 'Reintentar', onRetry)
        : uploading
            ? null
            : switch (outcome) {
                null => ('missing', 'No está', onMissing),
                StorePhotoOutcome(missing: true) => (
                    'found',
                    'Deshacer',
                    onFound
                  ),
                StorePhotoOutcome(hadPhoto: true) => null,
                _ => ('again', 'Repetir', onTake),
              };
    if (link == null) return SizedBox(height: touch ? 48 : 32);
    return Transform.translate(
      // Su texto queda en la línea del nombre.
      offset: const Offset(-AILink.padding, 0),
      child: AILink(
        key: ValueKey('store-photo-${link.$1}-${item.id}'),
        label: link.$2,
        touch: touch,
        onPressed: marking ? null : link.$3,
      ),
    );
  }
}

/// Una foto del local, para la tienda y para Google.
class _ShopSlot extends StatelessWidget {
  const _ShopSlot({
    super.key,
    required this.photo,
    required this.url,
    required this.taken,
    required this.sending,
    required this.onTake,
  });

  final ShopPhoto photo;
  final String? url;
  final Uint8List? taken;
  final StorePhotoSending? sending;
  final VoidCallback onTake;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = sending?.failed ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: PhotoSlot(
            label: 'Foto',
            semanticLabel: photo.label,
            image: _imageOf(sending?.jpeg ?? taken, url),
            covers: true,
            busy: sending != null && !failed,
            failed: failed,
            onTap: sending != null && !failed ? null : onTake,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          photo.label,
          style: TextStyle(
            fontSize: 14,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        if (failed)
          Text(
            'No se subió',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: scheme.error,
            ),
          ),
      ],
    );
  }
}

/// El cuadro de una foto: vacío es el botón de la cámara.
class PhotoSlot extends StatelessWidget {
  const PhotoSlot({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.image,
    this.covers = false,
    this.busy = false,
    this.failed = false,
    this.missing = false,
  });

  final String label, semanticLabel;
  final VoidCallback? onTap;
  final ImageProvider? image;

  /// La foto llena el cuadro. Un producto se ve entero, sobre el gris de la tienda.
  final bool covers;
  final bool busy, failed, missing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final phone = DeviceIdentity.isPhone;
    final shape = BorderRadius.circular(14);
    final Widget inside;
    if (image case final image?) {
      inside = Stack(fit: StackFit.expand, children: [
        if (covers)
          ClipRRect(
            borderRadius: shape,
            child: Image(
              image: image,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => ColoredBox(
                color: scheme.surfaceContainerHigh,
                child: Icon(Icons.image_outlined,
                    size: 28, color: scheme.onSurfaceVariant),
              ),
            ),
          )
        else
          StorePhotoStage(image: image, radius: 14, padding: 4),
        if (busy || failed)
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .66),
              borderRadius: shape,
            ),
            child: Center(
              child: busy
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.6),
                    )
                  // Sobre un velo blanco, en los dos temas.
                  : const Icon(Icons.refresh,
                      size: 30, color: Color(0xFFB42318)),
            ),
          ),
      ]);
    } else {
      inside = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          color: missing
              ? scheme.surfaceContainerHigh
              : scheme.primary.withValues(alpha: .08),
          border: missing
              ? null
              : Border.all(
                  color: scheme.primary.withValues(alpha: .42), width: 1.4),
        ),
        child: Center(
          child: missing
              ? Icon(Icons.search_off, size: 28, color: scheme.onSurfaceVariant)
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(
                    phone
                        ? Icons.photo_camera_outlined
                        : Icons.add_photo_alternate_outlined,
                    size: 28,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ]),
        ),
      );
    }
    return Semantics(
      button: onTap != null,
      image: image != null,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: Stack(fit: StackFit.expand, children: [
        inside,
        Material(
          type: MaterialType.transparency,
          child: InkWell(borderRadius: shape, onTap: onTap),
        ),
      ]),
    );
  }
}

/// En el computador: el código que abre esta página en un celular.
class _WithThePhone extends StatelessWidget {
  const _WithThePhone({required this.route});

  final String route;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 360,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(4, 0, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AISurfaceTitle(title: 'Con el celular'),
              AISurface(
                padding: const EdgeInsets.all(16),
                child: Center(child: ScanCode(route: route)),
              ),
            ],
          ),
        ),
      );
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56),
      child: Column(children: [
        Icon(Icons.done_all, size: 32, color: scheme.onSurfaceVariant),
        const SizedBox(height: 10),
        Text(
          'Todo tiene foto',
          style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.cloud_off_outlined,
            size: 30, color: scheme.onSurfaceVariant),
        const SizedBox(height: 10),
        Text(
          'No cargó',
          style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        VbButton(
          label: 'Reintentar',
          variant: VbButtonVariant.secondary,
          onPressed: onRetry,
        ),
      ]),
    );
  }
}
