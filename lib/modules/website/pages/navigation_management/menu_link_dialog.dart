part of '../navigation_management_page.dart';

/// An entry of a menu: its name, where it leads and how it shows.
class _NavigationFormDialog extends StatefulWidget {
  final WebsiteNavigation? link;
  final MenuLocation location;
  final String? parentId;
  final WebsiteNavigation? parentLink; // The parent object, if adding a child
  final List<WebsiteNavigation> availableParents;

  /// Saves [link] and creates [subcategories] under it. With
  /// [subcategoriesOnly] (a new link left without a name) [link] itself is
  /// not created and the subcategories go where it would have gone.
  final Future<void> Function(
    WebsiteNavigation link, {
    List<cat_models.Category>? subcategories,
    required bool subcategoriesOnly,
  }) onSave;

  const _NavigationFormDialog({
    this.link,
    required this.location,
    required this.onSave,
    this.parentId,
    this.parentLink,
    this.availableParents = const [],
    this.brandSource,
    this.describe,
  });

  final BrandDirectorySource? brandSource;

  /// What an address leads to, for the ones whose name is read here.
  final String? Function(String href)? describe;

  @override
  State<_NavigationFormDialog> createState() => _NavigationFormDialogState();
}

/// What an entry is: a link like any other of the editor's, or a brand.
enum _EntryKind { link, brand }

class _NavigationFormDialogState extends State<_NavigationFormDialog> {
  late final TextEditingController _labelController =
      TextEditingController(text: widget.link?.label ?? '');
  late _EntryKind _kind = widget.link?.linkType == NavLinkType.brand
      ? _EntryKind.brand
      : _EntryKind.link;

  /// Where it leads; empty for one that only holds others.
  late String _href = widget.link?.linkType == NavLinkType.brand
      ? ''
      : widget.link?.linkValue?.trim() ?? '';
  late bool _onDesktop =
      (widget.link?.isVisible ?? true) && (widget.link?.showOnDesktop ?? true);
  late bool _onPhone =
      (widget.link?.isVisible ?? true) && (widget.link?.showOnMobile ?? true);
  late bool _isMegaMenu =
      widget.link?.cssClass?.toLowerCase().contains('megamenu') ?? false;
  late String? _icon = widget.link?.icon;
  late String? _selectedParentId = widget.link?.parentId ?? widget.parentId;

  /// «Marca»: the chosen brands in the order they were chosen (one when
  /// editing a link; a new link adds every one, each a link of its own).
  final List<String> _brandIds = [];
  final Map<String, String> _brandNames = {};

  /// Categories that can be added along with it, and the ones chosen.
  List<cat_models.Category> _subcategories = const <cat_models.Category>[];
  final Set<String> _chosenSubcategories = <String>{};

  /// What the categories offered belong to: the one it leads to, or the one
  /// of the entry it is added in.
  bool _ofItsParent = false;
  int _reading = 0;

  bool _isSaving = false;
  String? _error;

  bool get _editing => widget.link != null;

  bool get _canUseMegaMenu =>
      widget.location == MenuLocation.header &&
      _selectedParentId == null &&
      _kind == _EntryKind.link &&
      (_href.isEmpty ||
          switch (WebsiteDestination.navigationTypeForHref(_href)) {
            NavLinkType.category || NavLinkType.page => true,
            _ => false,
          });

  String? _resolvedCssClass() {
    final tokens = (widget.link?.cssClass ?? '')
        .split(RegExp(r'\s+'))
        .map((token) => token.trim())
        .where((token) => token.isNotEmpty)
        .where((token) => token.toLowerCase() != 'megamenu')
        .toList();
    if (_canUseMegaMenu && _isMegaMenu) {
      tokens.add('megamenu');
    }
    return tokens.isEmpty ? null : tokens.join(' ');
  }

  bool get _ready {
    if (_isSaving) return false;
    if (_kind == _EntryKind.brand) return _brandIds.isNotEmpty;
    // Only a new link that adds subcategories by themselves goes without a
    // name; a saved link always keeps one.
    return _labelController.text.trim().isNotEmpty ||
        (!_editing && _chosenSubcategories.isNotEmpty);
  }

  @override
  void initState() {
    super.initState();
    final link = widget.link;
    if (link != null && link.linkType == NavLinkType.brand) {
      final id = link.linkValue?.trim().toLowerCase() ?? '';
      if (id.isNotEmpty) {
        _brandIds.add(id);
        _brandNames[id] = link.label;
      }
    }
    if (link == null) {
      // Inside a category, what it holds is what is most likely wanted.
      final parent = widget.parentLink;
      final id = parent == null || parent.linkType != NavLinkType.category
          ? null
          : _categoryIdFromHref(parent.href ?? parent.linkValue ?? '');
      if (id != null) unawaited(_offerSubcategories(id, ofItsParent: true));
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  String? _categoryIdFromHref(String rawHref) {
    final uri = Uri.tryParse(WebsiteDestination.normalizeHref(rawHref));
    final queryCategory = uri?.queryParameters['category']?.trim();
    if (queryCategory != null && queryCategory.isNotEmpty) {
      return queryCategory;
    }

    final destination = WebsiteDestination.parse(rawHref);
    if (destination.kind != WebsiteDestinationKind.category) return null;
    final slug = destination.reference?.trim() ?? '';
    if (slug.isEmpty) return null;

    // Clean category routes carry a slug rather than an ID. Resolve that slug
    // through the same presentation registry used by public routing so the
    // navigation editor can reopen canonical and historical-alias links.
    return context
        .read<WebsiteService>()
        .catalogPresentationRegistry
        .resolveSlug(slug)
        ?.presentation
        .ownerId;
  }

  /// The categories inside [categoryId], to be added along with the link. A
  /// new link to a category comes with all of them; the ones of its parent
  /// and those of a link that is changed, with none: they may be there.
  Future<void> _offerSubcategories(
    String categoryId, {
    bool ofItsParent = false,
  }) async {
    final turn = ++_reading;
    try {
      final found =
          await context.read<CategoryService>().getSubcategories(categoryId);
      if (!mounted || turn != _reading) return;
      setState(() {
        _ofItsParent = ofItsParent;
        _subcategories = [
          for (final category in found)
            if (category.id != null && category.id != categoryId) category,
        ];
        _chosenSubcategories.clear();
        if (!_editing && !ofItsParent) {
          _chosenSubcategories.addAll([
            for (final category in _subcategories) category.id!,
          ]);
        }
      });
    } catch (e) {
      debugPrint('No se leyeron las subcategorías: $e');
    }
  }

  /// What was chosen for it to lead to.
  void _leadTo(String href) {
    final uri = Uri.tryParse(WebsiteDestination.normalizeHref(href));
    final query = uri == null ? null : WebsiteCatalogQuery.tryParse(uri);
    final scope = query?.categoryScope ?? WebsiteCatalogCategoryScope.subtree;
    final category =
        WebsiteDestination.parse(href).kind == WebsiteDestinationKind.category
            ? _categoryIdFromHref(href)
            : null;
    setState(() {
      _href = href;
      _error = null;
      _subcategories = const <cat_models.Category>[];
      _chosenSubcategories.clear();
    });
    _reading++;
    // «Sólo esta categoría» leaves out what is inside it.
    if (category != null && scope == WebsiteCatalogCategoryScope.subtree) {
      unawaited(_offerSubcategories(category));
    }
  }

  /// [_href] as the picker and the field read it: a page saved by its id has
  /// the address it has now.
  String get _shownHref {
    for (final page in context.read<WebsiteService>().pages) {
      if (page.id == _href) return page.fullPath;
    }
    return _href;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final header = widget.location == MenuLocation.header;
    final label = _labelController.text.trim();
    return WebsiteEditorDialog(
      title: _editing ? widget.link!.label : 'Nueva entrada',
      width: 480,
      closable: !_isSaving,
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey<String>('navigation-save'),
          onPressed: _ready ? () => unawaited(_save()) : null,
          child: Text(
            _editing
                ? (_isSaving ? 'Guardando' : 'Guardar')
                : (_isSaving ? 'Agregando' : 'Agregar'),
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header) ...[
            VbSegmented<_EntryKind>(
              groupLabel: 'Qué es',
              value: _kind,
              options: const [
                VbSegmentedOption(value: _EntryKind.link, label: 'Enlace'),
                VbSegmentedOption(value: _EntryKind.brand, label: 'Marca'),
              ],
              onChanged: (kind) => setState(() => _kind = kind),
            ),
            const SizedBox(height: 16),
          ],
          if (!(_kind == _EntryKind.brand && _brandIds.length > 1)) ...[
            Text('Nombre', style: WebsiteEditorLook.label(context)),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey<String>('navigation-label-field'),
              controller: _labelController,
              autofocus: !_editing,
              style: WebsiteEditorLook.value(context),
              textCapitalization: TextCapitalization.sentences,
              decoration: WebsiteEditorLook.input(context),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => unawaited(_save()),
            ),
            const SizedBox(height: 14),
          ],
          if (_kind == _EntryKind.link)
            WebsiteLinkValueEditor(
              key: const ValueKey<String>('navigation-link-field'),
              label: 'Lleva a',
              value: _shownHref,
              removable: true,
              sitewide: true,
              describe: widget.describe,
              onChanged: _leadTo,
            )
          else
            NavigationBrandPicker(
              source: widget.brandSource,
              selected: _brandIds,
              multiple: !_editing,
              onToggle: _chooseBrand,
            ),
          if (_kind == _EntryKind.link && _subcategories.isNotEmpty) ...[
            const SizedBox(height: 16),
            _subcategoryChoices(label),
          ],
          const SizedBox(height: 16),
          _parentField(),
          const SizedBox(height: 16),
          Text('Se ve en', style: WebsiteEditorLook.label(context)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              WebsiteEditorChip(
                label: 'Computador',
                selected: _onDesktop,
                onTap: () => setState(() => _onDesktop = !_onDesktop),
              ),
              WebsiteEditorChip(
                label: 'Teléfono',
                selected: _onPhone,
                onTap: () => setState(() => _onPhone = !_onPhone),
              ),
            ],
          ),
          if (_canUseMegaMenu) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              key: const ValueKey<String>('navigation-mega-menu'),
              title:
                  Text('Menú ancho', style: WebsiteEditorLook.value(context)),
              value: _isMegaMenu,
              onChanged: (v) => setState(() => _isMegaMenu = v),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ],
          if (header && _kind == _EntryKind.link) ...[
            const SizedBox(height: 14),
            _iconPicker(),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: 14),
            Text(
              error,
              style: WebsiteEditorLook.value(context)
                  .copyWith(color: colors.error),
            ),
          ],
        ],
      ),
    );
  }

  void _chooseBrand(BrandDirectoryEntry brand) => setState(() {
        final id = brand.id.trim().toLowerCase();
        _brandNames[id] = brand.name;
        if (_editing) {
          // The name follows the brand chosen, in sight, unless the person
          // wrote another one here.
          final before =
              _brandIds.isEmpty ? null : _brandNames[_brandIds.first];
          final typed = _labelController.text.trim();
          if (typed.isEmpty || typed == before) {
            _labelController.text = brand.name;
          }
          _brandIds
            ..clear()
            ..add(id);
        } else if (!_brandIds.remove(id)) {
          _brandIds.add(id);
        }
      });

  Widget _subcategoryChoices(String label) {
    final all = _chosenSubcategories.length == _subcategories.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.isEmpty || _ofItsParent
              ? 'Agregar también'
              : 'Agregar dentro de «$label»',
          style: WebsiteEditorLook.label(context),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            WebsiteEditorChip(
              label: all ? 'Ninguna' : 'Todas',
              selected: false,
              onTap: () => setState(() {
                _chosenSubcategories.clear();
                if (!all) {
                  _chosenSubcategories.addAll([
                    for (final category in _subcategories) category.id!,
                  ]);
                }
              }),
            ),
            for (final category in _subcategories)
              WebsiteEditorChip(
                key: ValueKey<String>(
                  'navigation-subcategory-${category.id}',
                ),
                label: category.name,
                selected: _chosenSubcategories.contains(category.id),
                onTap: () => setState(() {
                  if (!_chosenSubcategories.remove(category.id)) {
                    _chosenSubcategories.add(category.id!);
                  }
                }),
              ),
          ],
        ),
      ],
    );
  }

  /// «Dentro de»: the entry that holds it.
  Widget _parentField() {
    final colors = Theme.of(context).colorScheme;
    final chosen = _find(widget.availableParents, _selectedParentId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Dentro de', style: WebsiteEditorLook.label(context)),
        const SizedBox(height: 6),
        Material(
          color: WebsiteEditorLook.field(context),
          borderRadius: BorderRadius.circular(WebsiteEditorLook.radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey<String>('navigation-parent-field'),
            onTap: () => unawaited(_chooseParent()),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      chosen?.label ?? 'Primer nivel',
                      style: WebsiteEditorLook.value(context),
                    ),
                  ),
                  Icon(
                    Icons.unfold_more_rounded,
                    size: 17,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static WebsiteNavigation? _find(List<WebsiteNavigation> nodes, String? id) {
    if (id == null) return null;
    for (final node in nodes) {
      if (node.id == id) return node;
      final found = _find(node.children, id);
      if (found != null) return found;
    }
    return null;
  }

  Future<void> _chooseParent() async {
    const top = '';
    final levels = widget.location == MenuLocation.footer ? 2 : 4;
    final height = widget.link == null
        ? 0
        : _NavigationManagementPageState._heightOf(widget.link!);
    final options = <WebsiteEditorSearchItem>[
      const WebsiteEditorSearchItem(
        id: top,
        name: 'Primer nivel',
        icon: Icons.vertical_align_top_rounded,
      ),
    ];
    void add(List<WebsiteNavigation> nodes, int depth, String path) {
      if (depth + 1 + height >= levels) return;
      for (final node in nodes) {
        // Never inside itself, nor inside what it holds.
        if (node.id == widget.link?.id) continue;
        options.add(
          WebsiteEditorSearchItem(
            id: node.id,
            name: node.label,
            icon: Icons.subdirectory_arrow_right_rounded,
            detail: path.isEmpty ? null : path,
          ),
        );
        add(
          node.children,
          depth + 1,
          path.isEmpty ? node.label : '$path · ${node.label}',
        );
      }
    }

    add(widget.availableParents, 0, '');
    final chosen = await showWebsiteEditorDialog<String>(
      context,
      builder: (context) => WebsiteEditorDialog(
        title: 'Dentro de',
        width: 420,
        height: 560,
        child: WebsiteEditorSearchList<WebsiteEditorSearchItem>(
          hint: 'Buscar',
          items: options,
          isCurrent: (item) => item.id == (_selectedParentId ?? top),
          onChoose: (item) => Navigator.of(context).pop(item.id),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _selectedParentId = chosen == top ? null : chosen);
  }

  /// «Ícono»: the drawing beside the item in the wide menu's column and in
  /// the phone's menu (`WebsiteMenuIcons`), or none.
  Widget _iconPicker() {
    final scheme = Theme.of(context).colorScheme;
    Widget option(String? key, String label) {
      final selected = (_icon?.trim().isEmpty ?? true)
          ? key == null
          : WebsiteMenuIcons.of(_icon)?.key == key;
      final ink = selected ? scheme.onSurface : scheme.onSurfaceVariant;
      return Tooltip(
        message: label,
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          onTap: () => setState(() => _icon = key),
          child: Material(
            color: selected
                ? scheme.onSurface.withValues(alpha: .14)
                : WebsiteEditorLook.field(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(WebsiteEditorLook.radius),
              side: selected
                  ? BorderSide(color: websiteEditorAccent(context), width: 1.5)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey<String>('navigation-icon-${key ?? 'none'}'),
              onTap: () => setState(() => _icon = key),
              child: SizedBox.square(
                dimension: VbDensity.resolve(context).isTouch ? 48 : 38,
                child: Center(
                  child: key == null
                      ? Icon(Icons.block_outlined, size: 17, color: ink)
                      : WebsiteMenuIconView(key, size: 20, color: ink),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ícono', style: WebsiteEditorLook.label(context)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            option(null, 'Sin ícono'),
            for (final icon in WebsiteMenuIcons.all)
              option(icon.key, icon.label),
          ],
        ),
      ],
    );
  }

  WebsiteNavigation _entry({
    required String label,
    required NavLinkType type,
    required String value,
    required int order,
  }) {
    final link = widget.link;
    final seen = _onDesktop || _onPhone;
    return WebsiteNavigation(
      id: link?.id ?? '',
      tenantId: link?.tenantId ?? '',
      menuLocation: widget.location,
      label: label,
      icon: _icon,
      linkType: type,
      linkValue: value,
      openInNewTab: link?.openInNewTab ?? false,
      orderIndex: order,
      isVisible: seen,
      // Hidden everywhere, it keeps where it was seen for when it is shown.
      showOnDesktop: seen ? _onDesktop : link?.showOnDesktop ?? true,
      showOnMobile: seen ? _onPhone : link?.showOnMobile ?? true,
      parentId: _selectedParentId,
      cssClass: _resolvedCssClass(),
      highlight: link?.highlight ?? false,
      createdAt: link?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  /// «Marca»: the link to the one brand when editing; a new link adds one
  /// link per chosen brand after the ones already there, each named after
  /// its brand unless a single one was given a name.
  Future<void> _saveBrands(String label) async {
    final base = _ownOrder ?? _childCount(_selectedParentId);
    final ids = _editing ? _brandIds.take(1).toList() : _brandIds;
    for (final (index, id) in ids.indexed) {
      final name = ids.length == 1 && label.isNotEmpty
          ? label
          : (_brandNames[id] ?? label);
      await widget.onSave(
        _entry(
          label: name,
          type: NavLinkType.brand,
          value: id,
          order: base + index,
        ),
        subcategories: const [],
        subcategoriesOnly: false,
      );
    }
  }

  /// Its place, while it stays in the entry it is in.
  int? get _ownOrder {
    final link = widget.link;
    return link != null && link.parentId == _selectedParentId
        ? link.orderIndex
        : null;
  }

  /// How many links [parentId] already holds (the top level for null), so
  /// new ones go after them.
  int _childCount(String? parentId) => parentId == null
      ? widget.availableParents.length
      : _find(widget.availableParents, parentId)?.children.length ?? 0;

  Future<void> _save() async {
    if (!_ready) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final label = _labelController.text.trim();
      if (_kind == _EntryKind.brand) {
        await _saveBrands(label);
        if (mounted) Navigator.pop(context);
        return;
      }
      final chosen = [
        for (final category in _subcategories)
          if (_chosenSubcategories.contains(category.id)) category,
      ];

      // A link the person named is always created, with the chosen
      // subcategories under it. Only a new link left without a name adds
      // the chosen subcategories by themselves, where it would have gone:
      // the 2026-11-01 «Herramientas» link was dropped for its two
      // subcategories, which nobody had asked for.
      final subcategoriesOnly = !_editing && label.isEmpty && chosen.isNotEmpty;
      final link = widget.link;
      // Those of the entry it goes in stand beside it, not under it.
      final beside = !subcategoriesOnly && _ofItsParent;
      final entry = _entry(
        label: label,
        type: _href.isEmpty
            // A column of the footer is an entry that only holds others.
            ? (link?.linkType == NavLinkType.action
                ? NavLinkType.action
                : NavLinkType.page)
            : _href == link?.linkValue?.trim()
                ? link!.linkType
                : WebsiteDestination.navigationTypeForHref(_href),
        value: _href,
        order: _ownOrder ?? _childCount(_selectedParentId),
      );
      await widget.onSave(
        entry,
        subcategories: beside ? const [] : chosen,
        subcategoriesOnly: subcategoriesOnly,
      );
      if (beside && chosen.isNotEmpty) {
        await widget.onSave(
          entry.copyWith(orderIndex: entry.orderIndex + 1),
          subcategories: chosen,
          subcategoriesOnly: true,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('No se pudo guardar en el menú: $e');
      if (mounted) {
        setState(() {
          _isSaving = false;
          _error = 'No se pudo guardar';
        });
      }
    }
  }
}
