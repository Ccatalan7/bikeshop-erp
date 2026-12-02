part of '../website_editor_panel.dart';

/// The gallery's panel: its schema fields and, for a collage (2026-12-01)
/// or a ribbon (2026-12-02),
/// the two controls the schema cannot express: «De borde a borde» (the
/// page's own margins, `fullBleed`, as the products and canvas blocks) and
/// «Fotos de Instagram» (`instagramItems`: hide a photo, move its framing,
/// give it a link). Every key the collage reads has its control here.
class _GalleryBlockControls extends StatelessWidget {
  const _GalleryBlockControls({
    required this.data,
    required this.blockId,
    required this.provider,
  });

  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _GenericBlockControls(
          data: data,
          blockId: blockId,
          provider: provider,
          blockType: WebsiteBlockType.gallery,
          rawBlockType: 'gallery',
        ),
        if (websiteGalleryIsInstagramWall(data)) ...[
          const SizedBox(height: 18),
          _GalleryCollageControls(
            key: ValueKey<String>('gallery-collage-controls-$blockId'),
            data: data,
            blockId: blockId,
            provider: provider,
          ),
        ],
      ],
    );
  }
}

class _GalleryCollageControls extends StatefulWidget {
  const _GalleryCollageControls({
    super.key,
    required this.data,
    required this.blockId,
    required this.provider,
  });

  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;

  static const fullBleedKey = Key('gallery-collage-full-bleed-toggle');
  static ValueKey<String> itemKey(String id) =>
      ValueKey<String>('gallery-instagram-item-$id');

  @override
  State<_GalleryCollageControls> createState() =>
      _GalleryCollageControlsState();
}

class _GalleryCollageControlsState extends State<_GalleryCollageControls> {
  WebsiteInlineManipulationProperty _sharedProperty(String key) =>
      WebsiteInlineManipulationProperty(
        canonicalKey: key,
        policy: WebsiteResponsivePropertyPolicy.sharedOnly,
      );

  WebsiteInlineManipulationTarget _target(
    Iterable<WebsiteInlineManipulationProperty> properties,
  ) {
    return WebsiteInlineManipulationTarget(
      blockId: widget.blockId,
      owner: const WebsiteInlineBlockOwner(),
      viewport: WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: widget.provider.previewViewport,
      ),
      properties: properties,
      requiresSelection: true,
    );
  }

  WebsiteInlineMutationResult Function(Map<String, Object?>) _binding(
    String key,
  ) {
    final properties = <WebsiteInlineManipulationProperty>[
      _sharedProperty(key),
    ];
    var lease = widget.provider.captureInlineMutationLease(_target(properties));
    return (values) {
      final current = lease;
      if (current == null) return WebsiteInlineMutationResult.rejected;
      final result = widget.provider.commitInlineMutation(current, values);
      // Each photo row writes again later: rearm after an accepted write.
      lease = result.accepted
          ? widget.provider.captureInlineMutationLease(_target(properties))
          : null;
      return result;
    };
  }

  List<WebsiteInstagramMediaItem> _items(BuildContext context) {
    try {
      final service = Provider.of<WebsiteService>(context, listen: false);
      return WebsiteInstagramMediaItem.fromSetting(
        service.getSetting(websiteInstagramMediaSettingKey, ''),
      );
    } on ProviderNotFoundException {
      return const [];
    }
  }

  /// The block's `instagramItems` with [id]'s entry replaced, keeping only
  /// what differs from the default and only photos Instagram still has.
  Map<String, Object?> _nextItems(
    String id,
    WebsiteInstagramItemOverride next,
    Set<String> known,
  ) {
    final raw = widget.data[websiteInstagramItemsKey];
    final items = <String, Object?>{
      if (raw is Map)
        for (final entry in raw.entries)
          if (known.contains('${entry.key}')) '${entry.key}': entry.value,
    };
    final entry = <String, Object?>{
      if (next.hidden) 'hidden': true,
      if (next.featured) 'featured': true,
      if (next.graphic) 'graphic': true,
      if (next.focalX != null) 'focalPointX': next.focalX,
      if (next.focalY != null) 'focalPointY': next.focalY,
      if (next.link.isNotEmpty) 'link': next.link,
    };
    if (entry.isEmpty) {
      items.remove(id);
    } else {
      items[id] = entry;
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final writeFullBleed = _binding('fullBleed');
    final writeItems = _binding(websiteInstagramItemsKey);
    final instagram = websiteGalleryUsesInstagram(widget.data);
    final overrides = WebsiteInstagramItemOverride.fromData(widget.data);
    // In the collage's order (publications, stories, graphics), so each
    // row's «Lugar» is where the photo is.
    final items = instagram
        ? websiteCollageInstagramOrder(_items(context), overrides)
        : const <WebsiteInstagramMediaItem>[];
    final known = {for (final item in items) item.id};
    final places = WebsiteCollageComposition.desktop.slots.length;
    var visible = 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _EditorToggle(
          key: _GalleryCollageControls.fullBleedKey,
          label: 'De borde a borde (sin márgenes)',
          value: widget.data['fullBleed'] == true,
          onChanged: (value) => writeFullBleed(<String, Object?>{
            'fullBleed': value,
          }),
        ),
        if (instagram) ...[
          const SizedBox(height: 18),
          const Text(
            'Fotos de Instagram',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Primero van las destacadas, después las publicaciones del '
            'perfil (fotos y reels) y las historias, cada grupo de la más '
            'nueva a la más antigua; las marcadas como gráfica (una '
            'promoción, un aviso) van al final. El collage muestra hasta '
            '$places en el computador. '
            'Oculta la que no quede bien, mueve su encuadre o dale un enlace.',
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const Text(
              'Todavía no hay fotos: el sistema copia las de la cuenta de la '
              'tienda cada 15 minutos.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            )
          else
            for (final item in items.take(30))
              _InstagramItemRow(
                key: _GalleryCollageControls.itemKey(item.id),
                item: item,
                choice:
                    overrides[item.id] ?? const WebsiteInstagramItemOverride(),
                place: (overrides[item.id]?.hidden ?? false)
                    ? null
                    : ++visible <= places
                        ? visible
                        : 0,
                onChanged: (next) => writeItems(<String, Object?>{
                  websiteInstagramItemsKey: _nextItems(item.id, next, known),
                }),
              ),
        ],
      ],
    );
  }
}

/// One Instagram photo of the collage: what it is, where it goes, and its
/// three settings.
class _InstagramItemRow extends StatefulWidget {
  const _InstagramItemRow({
    super.key,
    required this.item,
    required this.choice,
    required this.place,
    required this.onChanged,
  });

  final WebsiteInstagramMediaItem item;
  final WebsiteInstagramItemOverride choice;

  /// Its place in the desktop collage, 0 past the last one, null hidden.
  final int? place;
  final ValueChanged<WebsiteInstagramItemOverride> onChanged;

  @override
  State<_InstagramItemRow> createState() => _InstagramItemRowState();
}

class _InstagramItemRowState extends State<_InstagramItemRow> {
  late final TextEditingController _link = TextEditingController(
    text: widget.choice.link,
  );
  final _linkFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _linkFocus.addListener(() {
      if (!_linkFocus.hasFocus) _commitLink();
    });
  }

  @override
  void didUpdateWidget(_InstagramItemRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_linkFocus.hasFocus && widget.choice.link != _link.text) {
      _link.text = widget.choice.link;
    }
  }

  @override
  void dispose() {
    _link.dispose();
    _linkFocus.dispose();
    super.dispose();
  }

  void _commitLink() {
    final link = websiteCollageSafeLink(_link.text);
    if (link == widget.choice.link) return;
    widget.onChanged(widget.choice.copyWith(link: link));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final choice = widget.choice;
    final kind =
        item.kind == WebsiteInstagramKind.story ? 'Historia' : 'Publicación';
    final when = websiteCollageWhen(item.takenAt, DateTime.now());
    final where = widget.place == null
        ? 'Oculta'
        : widget.place == 0
            ? 'No cabe'
            : 'Lugar ${widget.place}';
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            width: 36,
            height: 52,
            child: Opacity(
              opacity: choice.hidden ? 0.35 : 1,
              child: Image.network(
                item.image,
                fit: BoxFit.cover,
                alignment: Alignment(
                  (choice.focalX ?? 0.5) * 2 - 1,
                  (choice.focalY ?? 0.5) * 2 - 1,
                ),
                errorBuilder: (_, __, ___) =>
                    const ColoredBox(color: Colors.white10),
              ),
            ),
          ),
        ),
        title: Text(
          '$kind · $when',
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
        subtitle: Text(
          [
            where,
            if (choice.featured) 'destacada',
            if (choice.graphic) 'gráfica',
            if (choice.link.isNotEmpty) 'con enlace',
          ].join(' · '),
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        trailing: Switch(
          value: !choice.hidden,
          onChanged: (show) => widget.onChanged(choice.copyWith(hidden: !show)),
          activeThumbColor: Colors.white,
          activeTrackColor: websiteEditorAccent(context),
          inactiveThumbColor: Colors.grey.shade400,
          inactiveTrackColor: Colors.grey.shade700,
        ),
        children: [
          _EditorToggle(
            key: ValueKey<String>('gallery-instagram-featured-${item.id}'),
            label: 'Destacada: va al lugar principal',
            value: choice.featured,
            onChanged: (featured) =>
                widget.onChanged(choice.copyWith(featured: featured)),
          ),
          const SizedBox(height: 6),
          _EditorToggle(
            key: ValueKey<String>('gallery-instagram-graphic-${item.id}'),
            label: 'Es una gráfica: va después de las fotos reales',
            value: choice.graphic,
            onChanged: (graphic) =>
                widget.onChanged(choice.copyWith(graphic: graphic)),
          ),
          const SizedBox(height: 10),
          FocalPointPicker(
            imageUrl: item.image,
            focalX: choice.focalX ?? 0.5,
            focalY: choice.focalY ?? 0.5,
            label: 'Encuadre',
            onChanged: (x, y) =>
                widget.onChanged(choice.copyWith(focalX: x, focalY: y)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _link,
            focusNode: _linkFocus,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Enlace',
              hintText: 'Vacío: abre Instagram',
              helperText: 'Una página del sitio (/guias/…) o https://…',
              isDense: true,
            ),
            onSubmitted: (_) => _commitLink(),
          ),
        ],
      ),
    );
  }
}
