import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/store_photos.dart';
import '../services/store_photo_studio.dart';

/// La foto recién sacada, como la va a mostrar la tienda. Devuelve la que se
/// eligió, o nada.
Future<Uint8List?> showStorePhotoReview(
  BuildContext context, {
  required StorePhotoItem item,
  required Uint8List photo,
  required Future<Uint8List?> Function() again,
}) {
  final touch = ResponsiveViewport.usesCompactShell(context);
  Widget review(BuildContext host) => _Review(
        item: item,
        photo: photo,
        again: again,
        touch: touch,
        onClose: (chosen) => Navigator.of(host).pop(chosen),
      );
  if (touch) {
    return showModalBottomSheet<Uint8List>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      builder: (host) => SizedBox(
        height: MediaQuery.sizeOf(host).height,
        child: SafeArea(top: false, child: review(host)),
      ),
    );
  }
  return showDialog<Uint8List>(
    context: context,
    builder: (host) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: Theme.of(host).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: math.min(820, MediaQuery.sizeOf(host).height - 48),
        ),
        child: review(host),
      ),
    ),
  );
}

/// El gris plano de la tienda. La foto se multiplica en él: su blanco desaparece y
/// queda sólo el producto.
class StorePhotoStage extends StatelessWidget {
  const StorePhotoStage({
    super.key,
    required this.image,
    this.radius = 12,
    this.padding = 0,
  });

  /// El de la ficha pública con el tema del sitio: el texto al 6 % sobre blanco.
  /// No sigue al tema del ERP: la tienda es siempre clara.
  static const Color color = Color(0xFFF2F2F3);

  final ImageProvider image;
  final double radius, padding;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: color,
          child: Padding(
            padding: EdgeInsets.all(padding),
            child: SizedBox.expand(
              child: Image(
                image: image,
                fit: BoxFit.contain,
                color: color,
                colorBlendMode: BlendMode.multiply,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const Center(
                  child: Icon(Icons.image_not_supported_outlined,
                      color: Color(0xFF6B7280)),
                ),
              ),
            ),
          ),
        ),
      );
}

class _Review extends StatefulWidget {
  const _Review({
    required this.item,
    required this.photo,
    required this.again,
    required this.touch,
    required this.onClose,
  });

  final StorePhotoItem item;
  final Uint8List photo;
  final Future<Uint8List?> Function() again;
  final bool touch;
  final ValueChanged<Uint8List?> onClose;

  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  DevelopedPhoto? _photo;
  bool _onWhite = true;
  bool _unreadable = false;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_develop(widget.photo));
  }

  Future<void> _develop(Uint8List photo) async {
    final turn = ++_turn;
    setState(() {
      _photo = null;
      _unreadable = false;
      _onWhite = true;
    });
    // En el navegador el trabajo se hace en la misma pantalla: que alcance a
    // decir que está en eso.
    await WidgetsBinding.instance.endOfFrame;
    DevelopedPhoto? developed;
    try {
      developed = await StorePhotoStudio.develop(photo);
    } catch (error) {
      debugPrint('[StorePhotoReview] $error');
    }
    if (!mounted || turn != _turn) return;
    setState(() {
      _photo = developed;
      _unreadable = developed == null;
    });
  }

  Future<void> _again() async {
    final photo = await widget.again();
    if (photo != null && mounted) await _develop(photo);
  }

  Uint8List? get _shown => switch (_photo) {
        final photo? => _onWhite ? photo.clean ?? photo.plain : photo.plain,
        null => null,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = widget.touch ? 16.0 : 24.0;
    final shown = _shown;
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.35,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: widget.touch ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, widget.touch ? 10 : 16, 8, 6),
          child: Row(children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Así queda en la tienda',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Cerrar',
              onPressed: () => widget.onClose(null),
              icon: const Icon(Icons.close, size: 21),
            ),
          ]),
        ),
        Flexible(
          fit: widget.touch ? FlexFit.tight : FlexFit.loose,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(side, 4, side, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: shown == null
                      ? _Preparing(failed: _unreadable)
                      : Semantics(
                          image: true,
                          label: 'Foto de ${widget.item.name}',
                          child: StorePhotoStage(
                            key: const ValueKey('store-photo-stage'),
                            image: MemoryImage(shown),
                          ),
                        ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.item.name,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                if (widget.item.price > 0) ...[
                  const SizedBox(height: 3),
                  Text(
                    ChileanUtils.formatCurrency(widget.item.price.toDouble()),
                    style: TextStyle(
                      fontSize: 15,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
                if (_photo case final photo?) ...[
                  const SizedBox(height: 16),
                  if (photo.clean != null)
                    VbSegmented<bool>(
                      key: const ValueKey('store-photo-background'),
                      groupLabel: 'Fondo',
                      value: _onWhite,
                      onChanged: (value) => setState(() => _onWhite = value),
                      options: const [
                        VbSegmentedOption(value: true, label: 'Fondo blanco'),
                        VbSegmentedOption(value: false, label: 'Como salió'),
                      ],
                    )
                  else
                    Text('Con una hoja blanca debajo, el fondo queda blanco',
                        style: quiet),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(side, 10, side, 14),
          child: Row(children: [
            Expanded(
              child: VbButton(
                key: const ValueKey('store-photo-again'),
                label: 'Repetir',
                variant: VbButtonVariant.secondary,
                prominent: widget.touch,
                expand: true,
                onPressed: () => unawaited(_again()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: VbButton(
                key: const ValueKey('store-photo-use'),
                label: 'Usar',
                prominent: widget.touch,
                expand: true,
                onPressed: shown == null ? null : () => widget.onClose(shown),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}

class _Preparing extends StatelessWidget {
  const _Preparing({required this.failed});

  final bool failed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Semantics(
          liveRegion: true,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (failed)
              Icon(Icons.broken_image_outlined, size: 30, color: scheme.error)
            else
              const SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(strokeWidth: 2.6),
              ),
            const SizedBox(height: 12),
            Text(
              failed ? 'No se pudo abrir la foto' : 'Preparando',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: failed ? scheme.error : scheme.onSurfaceVariant,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
