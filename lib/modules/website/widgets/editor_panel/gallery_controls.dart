part of '../website_editor_panel.dart';

/// The gallery's panel: its schema fields and, for a collage (2026-12-01)
/// or a ribbon (2026-12-02),
/// the two controls the schema cannot express: «De borde a borde» (the
/// page's own margins, `fullBleed`, as the products and canvas blocks), in
/// «Diseño», and «Fotos de Instagram» (`instagramItems`: hide a photo, move
/// its framing, give it a link). Every key the collage reads has its control
/// here.
class _GalleryBlockControls extends StatelessWidget {
  const _GalleryBlockControls({
    required this.data,
    required this.blockId,
    required this.provider,
    this.part = _SchemaPart.content,
  });

  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;
  final _SchemaPart part;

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
          part: part,
          // The wall shows the shop's Instagram: its own photos, none.
          hides: websiteGalleryIsInstagramWall(data) &&
                  websiteGalleryUsesInstagram(data)
              ? const {'images'}
              : const {},
        ),
        if (websiteGalleryIsInstagramWall(data)) ...[
          if (part == _SchemaPart.content) const SizedBox(height: 18),
          _GalleryCollageControls(
            key: ValueKey<String>(
              'gallery-collage-controls-$blockId-${part.name}',
            ),
            data: data,
            blockId: blockId,
            provider: provider,
            part: part,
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
    required this.part,
  });

  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;
  final _SchemaPart part;

  static const fullBleedKey = Key('gallery-collage-full-bleed-toggle');
  static ValueKey<String> itemKey(String id) =>
      ValueKey<String>('gallery-instagram-item-$id');

  @override
  State<_GalleryCollageControls> createState() =>
      _GalleryCollageControlsState();
}

class _GalleryCollageControlsState extends State<_GalleryCollageControls> {
  /// The photo in hand.
  String? _open;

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

    if (widget.part == _SchemaPart.design) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: _EditorToggle(
          key: _GalleryCollageControls.fullBleedKey,
          label: 'De borde a borde',
          value: widget.data['fullBleed'] == true,
          onChanged: (value) => writeFullBleed(<String, Object?>{
            'fullBleed': value,
          }),
        ),
      );
    }
    if (!instagram) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PanelListHead(
          title: 'Fotos de Instagram',
          count: items.length,
          help: 'Primero las destacadas, después las publicaciones, las '
              'historias y al final las gráficas. El collage muestra '
              '$places en el computador.',
        ),
        const SizedBox(height: 4),
        if (items.isEmpty)
          Text('Se copian cada 15 minutos', style: _PanelLook.label(context))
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
              open: _open == item.id,
              onOpen: () => setState(
                () => _open = _open == item.id ? null : item.id,
              ),
              onChanged: (next) => writeItems(<String, Object?>{
                websiteInstagramItemsKey: _nextItems(item.id, next, known),
              }),
            ),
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
    required this.open,
    required this.onOpen,
    required this.onChanged,
  });

  final WebsiteInstagramMediaItem item;
  final WebsiteInstagramItemOverride choice;

  /// Whether it is the one in hand, and what takes it or lets it go.
  final bool open;
  final VoidCallback onOpen;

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
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PanelRow(
          title: '$kind · $when',
          detail: [
            where,
            if (choice.featured) 'destacada',
            if (choice.graphic) 'gráfica',
            if (choice.link.isNotEmpty) 'con enlace',
          ].join(' · '),
          leading: Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox.square(
                dimension: 40,
                child: Image.network(
                  item.image,
                  cacheWidth: 120,
                  fit: BoxFit.cover,
                  alignment: Alignment(
                    (choice.focalX ?? 0.5) * 2 - 1,
                    (choice.focalY ?? 0.5) * 2 - 1,
                  ),
                  errorBuilder: (_, __, ___) =>
                      ColoredBox(color: _PanelLook.field(context)),
                ),
              ),
            ),
          ),
          mark: choice.hidden
              ? Icon(
                  Icons.visibility_off_outlined,
                  size: 14,
                  color: colors.onSurfaceVariant,
                  semanticLabel: 'Oculta',
                )
              : choice.featured
                  ? Icon(
                      Icons.star_rounded,
                      size: 15,
                      color: websiteEditorAccent(context),
                      semanticLabel: 'Destacada',
                    )
                  : null,
          selected: widget.open,
          faded: choice.hidden,
          onTap: widget.onOpen,
          actions: [
            _PanelRowAction(
              icon: choice.featured
                  ? Icons.star_rounded
                  : Icons.star_outline_rounded,
              tooltip: choice.featured ? 'Quitar de destacada' : 'Destacar',
              onPressed: () =>
                  widget.onChanged(choice.copyWith(featured: !choice.featured)),
            ),
            _PanelRowAction(
              key: ValueKey<String>('gallery-instagram-visible-${item.id}'),
              icon: choice.hidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              tooltip: choice.hidden ? 'Mostrar' : 'Ocultar',
              onPressed: () =>
                  widget.onChanged(choice.copyWith(hidden: !choice.hidden)),
            ),
          ],
        ),
        if (widget.open)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FieldNote(
                  help: 'Va en el lugar principal.',
                  child: _EditorToggle(
                    key: ValueKey<String>(
                      'gallery-instagram-featured-${item.id}',
                    ),
                    label: 'Destacada',
                    value: choice.featured,
                    onChanged: (featured) =>
                        widget.onChanged(choice.copyWith(featured: featured)),
                  ),
                ),
                _FieldNote(
                  help: 'Una promoción o un aviso: va después de las fotos '
                      'reales.',
                  child: _EditorToggle(
                    key: ValueKey<String>(
                      'gallery-instagram-graphic-${item.id}',
                    ),
                    label: 'Es una gráfica',
                    value: choice.graphic,
                    onChanged: (graphic) =>
                        widget.onChanged(choice.copyWith(graphic: graphic)),
                  ),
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
                Text('Enlace', style: _PanelLook.label(context)),
                const SizedBox(height: 6),
                TextField(
                  controller: _link,
                  focusNode: _linkFocus,
                  style: _PanelLook.value(context),
                  decoration: _PanelLook.input(context, hint: 'Abre Instagram'),
                  onSubmitted: (_) => _commitLink(),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
