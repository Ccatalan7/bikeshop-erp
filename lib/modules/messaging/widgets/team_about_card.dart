import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/models/ai_assistant_reference.dart';
import '../../ai_assistant/services/ai_assistant_reference_picker.dart';
import '../../bikeshop/widgets/bike_photo_thumbnail.dart';
import '../services/team_cards.dart';

/// De qué habla un mensaje, con su cara: la bici del trabajo, un producto, un
/// cliente. Se toca y se abre; en la caja de escribir se quita con la ✕.
class TeamAboutCard extends StatelessWidget {
  const TeamAboutCard({
    super.key,
    required this.about,
    this.onOpen,
    this.onRemove,
    this.sunken = false,
  });

  final AIAssistantReference about;
  final VoidCallback? onOpen;
  final VoidCallback? onRemove;

  /// Sobre algo del mismo color que la página: en lo que escribe el otro.
  final bool sunken;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remove = onRemove;
    return _WithCard(
      about: about,
      builder: (context, title, sub, photo) => Semantics(
        container: true,
        button: onOpen != null,
        label: [title, sub].where((part) => part.isNotEmpty).join(', '),
        excludeSemantics: remove == null,
        onTap: remove == null ? onOpen : null,
        child: Material(
          color: remove == null && !sunken
              ? scheme.surface
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(13),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpen,
            child: Padding(
              padding: EdgeInsets.fromLTRB(7, 7, remove == null ? 13 : 2, 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                TeamAboutFace(about: about, photo: photo),
                const SizedBox(width: 11),
                Flexible(
                  fit: remove == null ? FlexFit.loose : FlexFit.tight,
                  child: _Words(title: title, sub: sub),
                ),
                if (remove != null)
                  IconButton(
                    key: const ValueKey('team-about-remove'),
                    tooltip: 'Quitar',
                    onPressed: remove,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que se puede citar, pegado a la caja: una fila por cosa, con su cara.
class TeamAboutList extends StatelessWidget {
  const TeamAboutList({
    super.key,
    required this.picker,
    required this.touch,
    required this.onPick,
  });

  final AIAssistantReferencePicker picker;
  final bool touch;
  final ValueChanged<AIAssistantReferenceOption> onPick;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: picker,
        builder: (context, _) {
          if (!picker.isVisible) return const SizedBox.shrink();
          final scheme = Theme.of(context).colorScheme;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            // Tocar la lista no le quita el teclado a la caja.
            child: TextFieldTapRegion(
              child: Material(
                key: const ValueKey('team-about-list'),
                color: scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                      color: VinabikeThemeRoles.maybeOf(context)?.hairline ??
                          scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 268),
                  child: TeamAboutRows(
                    picker: picker,
                    touch: touch,
                    onPick: onPick,
                  ),
                ),
              ),
            ),
          );
        },
      );
}

/// Las filas de [picker]: también las usa «Por pedir» para decir de cuál trabajo.
class TeamAboutRows extends StatelessWidget {
  const TeamAboutRows({
    super.key,
    required this.picker,
    required this.touch,
    required this.onPick,
  });

  final AIAssistantReferencePicker picker;
  final bool touch;
  final ValueChanged<AIAssistantReferenceOption> onPick;

  @override
  Widget build(BuildContext context) {
    final options = picker.options;
    if (options.isEmpty) {
      final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
      return SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 6),
          child: Row(children: [
            if (picker.loading)
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Expanded(
                child: Text(
                  picker.failed ? 'Sin conexión' : 'Sin resultados',
                  style: TextStyle(fontSize: 14, color: quiet),
                ),
              ),
            if (picker.failed)
              TextButton(
                onPressed: picker.retry,
                child: const Text('Reintentar'),
              ),
          ]),
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: options.length,
      itemBuilder: (context, index) => _AboutRow(
        key: ValueKey('team-about-${options[index].reference.id}'),
        option: options[index],
        // La marca es del teclado: con el dedo no hay una elegida de antes.
        marked: !touch && index == picker.highlight,
        onHover: () => picker.highlightAt(index),
        onTap: picker.loading ? null : () => onPick(options[index]),
      ),
    );
  }
}

class _AboutRow extends StatefulWidget {
  const _AboutRow({
    super.key,
    required this.option,
    required this.marked,
    required this.onHover,
    required this.onTap,
  });

  final AIAssistantReferenceOption option;
  final bool marked;
  final VoidCallback onHover;
  final VoidCallback? onTap;

  @override
  State<_AboutRow> createState() => _AboutRowState();
}

class _AboutRowState extends State<_AboutRow> {
  @override
  void didUpdateWidget(_AboutRow old) {
    super.didUpdateWidget(old);
    if (!widget.marked || old.marked) return;
    // Las flechas la traen a la vista.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Scrollable.ensureVisible(context,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
        Scrollable.ensureVisible(context,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final option = widget.option;
    return _WithCard(
      about: option.reference,
      sub: [option.subtitle, option.status]
          .whereType<String>()
          .where((part) => part.trim().isNotEmpty)
          .join(' · '),
      builder: (context, title, sub, photo) => Semantics(
        container: true,
        button: true,
        selected: widget.marked,
        label: [title, sub].where((part) => part.isNotEmpty).join(', '),
        excludeSemantics: true,
        onTap: widget.onTap,
        child: MouseRegion(
          onHover: (_) => widget.onHover(),
          child: InkWell(
            canRequestFocus: false,
            hoverColor: Colors.transparent,
            onTap: widget.onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 60),
              margin: const EdgeInsets.symmetric(horizontal: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: widget.marked
                    ? scheme.primary.withValues(
                        alpha: scheme.brightness == Brightness.dark ? .18 : .1)
                    : null,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Row(children: [
                TeamAboutFace(about: option.reference, photo: photo),
                const SizedBox(width: 12),
                Expanded(child: _Words(title: title, sub: sub)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// La foto, o el dibujo de lo que es.
class TeamAboutFace extends StatelessWidget {
  const TeamAboutFace({super.key, required this.about, this.photo});

  final AIAssistantReference about;
  final String? photo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (photo case final photo? when photo.isNotEmpty) {
      return BikePhotoThumbnail(url: photo, width: 66, height: 48);
    }
    return Container(
      width: 66,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        about.kind == AIAssistantReferenceKind.workshopJob
            ? Icons.pedal_bike_outlined
            : about.kind.icon,
        size: 23,
        color: scheme.onPrimaryContainer,
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({required this.title, required this.sub});

  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            height: 1.25,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        if (sub.isNotEmpty)
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.3,
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// Lo que se sabe de [about]: su tarjeta o, mientras llega, su nombre y [sub].
class _WithCard extends StatelessWidget {
  const _WithCard({required this.about, required this.builder, this.sub = ''});

  final AIAssistantReference about;
  final String sub;
  final Widget Function(
      BuildContext context, String title, String sub, String? photo) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TeamCards.shared,
        builder: (context, _) {
          final card = TeamCards.shared.of(about);
          return builder(
            context,
            card?.title ?? about.label,
            card?.sub ?? sub,
            card?.photo,
          );
        },
      );
}
