part of '../website_editor_panel.dart';

/// Tab for adding new blocks - shows available block types in a grid
class _AddBlocksTab extends StatefulWidget {
  final WebsiteEditModeProvider editProvider;
  final VoidCallback onBlockAdded;

  const _AddBlocksTab({
    required this.editProvider,
    required this.onBlockAdded,
  });

  @override
  State<_AddBlocksTab> createState() => _AddBlocksTabState();
}

class _AddBlocksTabState extends State<_AddBlocksTab> {
  String _insertQuery = '';

  WebsiteEditModeProvider get editProvider => widget.editProvider;

  @override
  Widget build(BuildContext context) {
    final blocks = editProvider.blocks;
    // One catalog for every surface that adds a block: a family cannot be
    // present here and missing there.
    const categoryOrder = WebsiteBlockCatalog.categoryOrder;
    final blockOptionsByCategory = <String, List<_BlockOption>>{};
    for (final entry in WebsiteBlockCatalog.filtered(
      presentBlockTypes: <String>[
        for (final block in blocks)
          (block['block_type'] ?? block['type'] ?? '').toString(),
      ],
      query: _insertQuery,
    )) {
      if (!entry.isInsertable) continue;
      blockOptionsByCategory
          .putIfAbsent(entry.category, () => [])
          .add(_BlockOption.fromCatalog(entry));
    }

    // The page's layers used to be a second mode of this tab («Capas»). They
    // are the «Secciones» list now — the rail at the left of the canvas, or
    // the inspector with nothing selected — so this tab only inserts.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            style: _PanelLook.value(context),
            decoration: _PanelLook.search(context, hint: 'Buscar'),
            onChanged: (value) => setState(() => _insertQuery = value),
          ),
          const SizedBox(height: 20),
          // What goes inside the composition being worked on, first: without
          // one it would have nowhere to go.
          if (_composition case final title?)
            _buildSection(title, const [
              _BlockOption(
                'canvas_el:text',
                labelOverride: 'Texto',
                iconOverride: Icons.text_fields_rounded,
              ),
              _BlockOption(
                'canvas_el:button',
                labelOverride: 'Botón',
                iconOverride: Icons.smart_button_rounded,
              ),
              _BlockOption(
                'canvas_el:image',
                labelOverride: 'Imagen',
                iconOverride: Icons.image_outlined,
              ),
              _BlockOption(
                'canvas_el:shape',
                labelOverride: 'Forma',
                iconOverride: Icons.rectangle_outlined,
              ),
              _BlockOption(
                'canvas_el:product',
                labelOverride: 'Producto',
                iconOverride: Icons.inventory_2_outlined,
              ),
              _BlockOption(
                'canvas_el:productsGallery',
                labelOverride: 'Productos',
                iconOverride: Icons.grid_view_rounded,
              ),
            ]),
          for (final category in categoryOrder)
            if (blockOptionsByCategory[category]?.isNotEmpty == true)
              _buildSection(category, blockOptionsByCategory[category]!),
        ],
      ),
    );
  }

  /// The composition a layer would go in, as a title: the picked free
  /// design, or the shown slide of the picked carousel when it is one.
  String? get _composition {
    final id = editProvider.selectedBlockId;
    final block = id == null ? null : editProvider.getBlock(id);
    if (id == null || block == null || _insertQuery.trim().isNotEmpty) {
      return null;
    }
    final type = (block['block_type'] ?? block['type'] ?? '').toString();
    if (type == WebsiteBlockType.canvas.name) return 'En el diseño libre';
    if (type != WebsiteBlockType.carousel.name) return null;
    final data = block['block_data'];
    final slides = data is Map ? data['slides'] : null;
    if (slides is! List || slides.isEmpty) return null;
    final slide = editProvider.carouselSlideSelection(id, slides.length);
    return editProvider.canvasDocument(id, slideIndex: slide) == null
        ? null
        : 'En la diapositiva';
  }

  Widget _buildSection(String title, List<_BlockOption> options) {
    return _PanelGroup(
      title: title,
      children: [
        WebsiteEditorTiles(
          children: [
            for (final option in options) _buildBlockCard(option),
          ],
        ),
      ],
    );
  }

  Widget _buildBlockCard(_BlockOption option) {
    return Builder(
      builder: (context) => Draggable<WebsiteEditorDragPayload>(
        // It lands where the pointer is, not where its card's corner is.
        dragAnchorStrategy: pointerDragAnchorStrategy,
        data: option.type.startsWith('canvas_el:')
            ? CanvasElementDragPayload(
                option.type.replaceFirst('canvas_el:', ''),
              )
            : NewWebsiteBlockDragPayload(option.type),
        feedback: Material(
          color: Colors.transparent,
          child: Container(
            width: 92,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: WebsiteEditorInspectorTheme.raised,
              borderRadius: BorderRadius.circular(_PanelLook.radius),
              border: Border.all(color: websiteEditorAccent(context)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  option.icon,
                  color: Theme.of(context).colorScheme.onSurface,
                  size: 22,
                ),
                const SizedBox(height: 6),
                Text(
                  option.label,
                  style: _PanelLook.value(context).copyWith(fontSize: 11),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
        childWhenDragging: Opacity(
          opacity: 0.4,
          child: WebsiteEditorTile(icon: option.icon, label: option.label),
        ),
        onDragCompleted:
            option.type.startsWith('canvas_el:') ? null : widget.onBlockAdded,
        child: WebsiteEditorTile(
          icon: option.icon,
          label: option.label,
          onTap: () {
            if (option.type.startsWith('canvas_el:')) {
              final elementType = option.type.replaceFirst('canvas_el:', '');
              editProvider.addCanvasElementToSelectedCanvas(elementType);
              return;
            }
            widget.onBlockAdded();
            editProvider.addBlock(option.type);
          },
        ),
      ),
    );
  }
}

/// Something the editor does: its icon and its name.
class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.title,
    required this.icon,
    this.onTap,
    this.enabled = true,
  });

  final String title;
  final IconData icon;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final can = enabled && onTap != null;
    return Material(
      color: _PanelLook.field(context),
      borderRadius: BorderRadius.circular(_PanelLook.radius),
      child: InkWell(
        onTap: can ? onTap : null,
        borderRadius: BorderRadius.circular(_PanelLook.radius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: can ? colors.onSurface : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: _PanelLook.value(context).copyWith(
                    fontWeight: FontWeight.w600,
                    color: can ? null : colors.onSurfaceVariant,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockOption {
  final String type;
  final String? labelOverride;
  final IconData? iconOverride;

  const _BlockOption(
    this.type, {
    this.labelOverride,
    this.iconOverride,
  });

  /// The catalog entry as this tab's card model. Canvas elements keep the
  /// plain constructor: they are not page blocks and are not in the catalog.
  factory _BlockOption.fromCatalog(WebsiteBlockCatalogEntry entry) {
    return _BlockOption(
      entry.type.name,
      labelOverride: entry.title,
      iconOverride: entry.icon,
    );
  }

  WebsiteBlockType? get _blockType {
    if (type.startsWith('canvas_el:')) return null;

    final parsed = parseWebsiteBlockType(type, fallback: WebsiteBlockType.hero);
    if (parsed.name.toLowerCase() == type.toLowerCase()) return parsed;
    if (parsed == WebsiteBlockType.hero && type.toLowerCase() != 'hero') {
      return null;
    }
    return parsed;
  }

  String get label {
    if (labelOverride != null) return labelOverride!;
    final blockType = _blockType;
    if (blockType == null) return type;
    return WebsiteBlockRegistry.definitionFor(blockType).title;
  }

  IconData get icon {
    if (iconOverride != null) return iconOverride!;
    final blockType = _blockType;
    return blockType?.icon ?? Icons.widgets_rounded;
  }
}
