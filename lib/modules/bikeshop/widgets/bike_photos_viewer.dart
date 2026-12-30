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

  Future<Uint8List> _photo(BikePhotoSet set, BikeShot shot) =>
      _photos['${set.id}/${shot.file}'] ??= _gateway.photo(set.id, shot);

  /// Las que no se pudieron bajar: «Reintentar» las pide todas de nuevo.
  final _failed = <String>{};

  /// En grande dice qué pasó; en chico basta con la seña.
  Widget _drawn(BikePhotoSet set, BikeShot shot, {bool small = false}) =>
      FutureBuilder<Uint8List>(
        future: _photo(set, shot),
        builder: (context, answer) {
          if (answer.hasData) {
            return Image.memory(answer.data!,
                fit: small ? BoxFit.cover : BoxFit.contain);
          }
          if (!answer.hasError) return const _Waiting();
          _failed.add('${set.id}/${shot.file}');
          if (small) {
            return Icon(Icons.image_not_supported_outlined,
                color: Theme.of(context).colorScheme.onSurfaceVariant);
          }
          return _Missing(
            onRetry: () => setState(() {
              _photos.removeWhere((key, _) => _failed.contains(key));
              _failed.clear();
            }),
          );
        },
      );

  /// Las otras fotos de esa vez, todas a la vista: tocar una la deja en grande
  /// (dueño, 2026-12-29: «que en la parte derecha aparezcan las 3 fotos»).
  Widget _others(BikePhotoSet set) => Row(children: [
        for (final (index, shot) in set.shots.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _Thumb(
              key: ValueKey('bike-photo-${shot.file}'),
              label: shot.short,
              name: shot.label,
              selected: shot == _shot,
              onTap: () => setState(() => _shot = shot),
              child: _drawn(set, shot, small: true),
            ),
          ),
        ],
      ]);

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
            // Una sola: se dice, porque el cambio y la manilla se leen de cerca.
            count: set.shots.length < 2
                ? '${set.shots.length} de ${BikeShot.values.length} fotos'
                : null,
            others: set.shots.length < 2 ? null : _others(set),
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
            child: _drawn(set, _shot),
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
    this.count,
    this.others,
    this.day,
  });

  final String label;
  final String semanticLabel;
  final Widget child;

  /// Cuántas se sacaron, las demás y de qué vez.
  final String? count;
  final Widget? others;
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
                if (count case final count?)
                  Text(
                    count,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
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
        if (others case final others?)
          LayoutBuilder(
            builder: (context, box) => SizedBox(
              // Lo justo para reconocerlas, sin quitarle el lugar a la grande.
              height: (box.maxWidth * .24).clamp(92.0, 190.0),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: others,
              ),
            ),
          ),
      ],
    );
  }
}

/// Una foto chica con su nombre encima.
class _Thumb extends StatelessWidget {
  const _Thumb({
    super.key,
    required this.label,
    required this.name,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final String name;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(fit: StackFit.expand, children: [
            IgnorePointer(child: child),
            Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                margin: const EdgeInsets.all(6),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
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
