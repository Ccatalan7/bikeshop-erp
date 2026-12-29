import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/bikeshop_models.dart';
import '../models/job_parts_copy.dart' show jobPartShortDay;
import '../services/bike_framing.dart' show BikeShot;
import '../services/bike_identity_draft.dart';
import '../services/bike_intake_photos.dart';

/// La imagen de una bici al lado de las fotos con que se hizo.
///
/// La imagen sale limpia y como nueva: el estado en que llegó está sólo en la
/// foto. El dueño, 2026-12-28: «de esa forma puedo comparar si las
/// digitalizaciones están quedando lo suficientemente parecidas a la realidad».
class BikePhotosViewer extends StatefulWidget {
  const BikePhotosViewer({
    super.key,
    required this.title,
    this.image,
    this.bikeId,
    this.sets,
    this.gateway,
    this.now,
  });

  final String title;

  /// La que se ve en el ERP. Nula si todavía no la tiene.
  final ImageProvider? image;
  final String? bikeId;

  /// Las que ya se leyeron. Nulo: las busca el visor.
  final List<BikePhotoSet>? sets;

  @visibleForTesting
  final BikeIntakeGateway? gateway;
  @visibleForTesting
  final DateTime? now;

  static Future<void> show(
    BuildContext context, {
    required Bike bike,
    List<BikePhotoSet>? sets,
    BikeIntakeGateway? gateway,
  }) {
    final url = BikeIdentityDraft.photosOf(bike).firstOrNull;
    final viewer = BikePhotosViewer(
      title: bike.displayName,
      image: url == null ? null : NetworkImage(url),
      bikeId: bike.id,
      sets: sets,
      gateway: gateway,
    );
    return showDialog<void>(
      context: context,
      builder: (context) => MediaQuery.sizeOf(context).width < 700
          ? Dialog.fullscreen(child: SafeArea(child: viewer))
          : Dialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 40, vertical: 28),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: SizedBox.expand(child: viewer),
            ),
    );
  }

  @override
  State<BikePhotosViewer> createState() => _BikePhotosViewerState();
}

class _BikePhotosViewerState extends State<BikePhotosViewer> {
  late final BikeIntakeGateway _gateway =
      widget.gateway ?? BikeIntakeSession.defaultGateway;
  late List<BikePhotoSet> _sets = widget.sets ?? const [];
  int _set = 0;
  BikeShot _shot = BikeShot.full;

  /// Cada foto se baja una vez, también al volver a ella.
  final _photos = <String, Future<Uint8List>>{};

  @override
  void initState() {
    super.initState();
    if (widget.sets == null) unawaited(_find());
  }

  Future<void> _find() async {
    final id = widget.bikeId;
    if (id == null) return;
    try {
      final sets = await _gateway.photoSets(id);
      if (mounted) setState(() => _sets = sets);
    } on Object catch (error) {
      debugPrint('No se supo si la bici tiene fotos originales: $error');
    }
  }

  Future<Uint8List> _photo(BikePhotoSet set) =>
      _photos['${set.id}/${_shot.file}'] ??= _gateway.photo(set.id, _shot);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final set = _sets.elementAtOrNull(_set);
    final portrait = widget.image;
    final now = widget.now ?? DateTime.now().toUtc();
    final image = portrait == null
        ? null
        : _Pane(
            label: 'Imagen',
            semanticLabel: 'Imagen de ${widget.title}',
            child: Image(
              image: portrait,
              fit: BoxFit.contain,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : const _Waiting(),
              errorBuilder: (_, __, ___) => const _Missing(),
            ),
          );
    final original = set == null
        ? null
        : _Pane(
            key: ValueKey('${set.id}/${_shot.file}'),
            label: 'Foto original · ${jobPartShortDay(set.at, now: now)}',
            semanticLabel: 'Foto original, ${_shot.label.toLowerCase()}',
            shot: set.shots.length < 2
                ? null
                : _choices<BikeShot>(
                    name: 'Foto',
                    value: _shot,
                    options: {for (final shot in set.shots) shot: shot.short},
                    onChanged: (shot) => setState(() => _shot = shot),
                  ),
            day: _sets.length < 2
                ? null
                : _choices<int>(
                    name: 'Fecha',
                    value: _set,
                    options: {
                      for (final (index, set) in _sets.take(5).indexed)
                        index: jobPartShortDay(set.at, now: now),
                    },
                    onChanged: (index) => setState(() {
                      _set = index;
                      if (!_sets[index].shots.contains(_shot)) {
                        _shot = BikeShot.full;
                      }
                    }),
                  ),
            child: FutureBuilder<Uint8List>(
              future: _photo(set),
              builder: (context, answer) {
                if (answer.hasData) {
                  return Image.memory(answer.data!, fit: BoxFit.contain);
                }
                if (!answer.hasError) return const _Waiting();
                return _Missing(
                  onRetry: () => setState(() {
                    _photos.remove('${set.id}/${_shot.file}');
                  }),
                );
              },
            ),
          );
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('bike-photos-close'),
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, size: 22),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final beside = box.maxWidth > box.maxHeight;
              return Flex(
                direction: beside ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (image != null)
                    Expanded(flex: beside ? 1 : 2, child: image),
                  if (image != null && original != null)
                    SizedBox(
                      width: beside ? 1 : null,
                      height: beside ? null : 1,
                      child: ColoredBox(color: scheme.outlineVariant),
                    ),
                  if (original != null)
                    Expanded(flex: beside ? 1 : 3, child: original),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _choices<T>({
    required String name,
    required T value,
    required Map<T, String> options,
    required ValueChanged<T> onChanged,
  }) =>
      SizedBox(
        width: options.length * 74,
        child: VbSegmented<T>(
          groupLabel: name,
          density: MediaQuery.sizeOf(context).width < 700
              ? VbDensity.touch
              : VbDensity.comfortable,
          value: value,
          options: [
            for (final option in options.entries)
              VbSegmentedOption(value: option.key, label: option.value),
          ],
          onChanged: onChanged,
        ),
      );
}

/// Una de las dos, con su nombre. Se acerca y se mueve por su cuenta.
class _Pane extends StatelessWidget {
  const _Pane({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.child,
    this.shot,
    this.day,
  });

  final String label;
  final String semanticLabel;
  final Widget child;

  /// Cuál de sus fotos, y de qué vez.
  final Widget? shot;
  final Widget? day;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (shot case final shot?) shot,
              ],
            ),
          ),
        ),
        if (day case final day?)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
              child: day,
            ),
          ),
        Expanded(
          child: ClipRect(
            child: InteractiveViewer(
              maxScale: 8,
              child: Semantics(
                image: true,
                label: semanticLabel,
                child: SizedBox.expand(child: child),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => const Center(
        child: SizedBox.square(
          dimension: 26,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      );
}

class _Missing extends StatelessWidget {
  const _Missing({this.onRetry});
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No se pudo abrir',
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 10),
              VbButton(
                label: 'Reintentar',
                variant: VbButtonVariant.secondary,
                density: VbDensity.touch,
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      );
}
