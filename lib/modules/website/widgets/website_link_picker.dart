import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_anchor.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/website_block_outline.dart';
import '../models/website_catalog_presentation.dart';
import '../models/website_catalog_query.dart';
import '../models/website_destination.dart';
import '../providers/website_edit_mode_provider.dart';
import '../services/website_destination_audit_service.dart';
import '../services/website_editor_catalog.dart';
import 'website_editor_dialog.dart';
import 'website_editor_look.dart';
import 'website_editor_search_list.dart';
import 'website_product_picker.dart';
import 'website_workspace_scope.dart';

typedef WebsiteLinkCategoryLoader = Future<List<WebsiteLinkCategoryOptionData>>
    Function();

@immutable
class WebsiteLinkCategoryOptionData {
  const WebsiteLinkCategoryOptionData({
    required this.id,
    required this.name,
    required this.fullPath,
    required this.showOnWebsite,
    required this.markedWebProductCount,
    required this.subtreeMarkedWebProductCount,
    this.publicSlug,
  });

  final String id;
  final String name;
  final String fullPath;
  final bool showOnWebsite;

  /// Its products on the site: its own, and with those of the categories
  /// inside it.
  final int markedWebProductCount;
  final int subtreeMarkedWebProductCount;
  final String? publicSlug;

  int countFor(WebsiteCatalogCategoryScope scope) => switch (scope) {
        WebsiteCatalogCategoryScope.direct => markedWebProductCount,
        WebsiteCatalogCategoryScope.subtree => subtreeMarkedWebProductCount,
      };
}

/// What a link can lead to.
enum WebsiteLinkKind {
  page('Página', Icons.article_outlined),
  product('Producto', Icons.inventory_2_outlined),
  category('Categoría', Icons.category_outlined),
  search('Búsqueda', Icons.search_rounded),
  section('Sección', Icons.view_agenda_outlined),
  address('Dirección', Icons.link_rounded);

  const WebsiteLinkKind(this.label, this.icon);

  final String label;
  final IconData icon;

  /// What [href] leads to; a page for none.
  static WebsiteLinkKind of(String href) {
    final destination = WebsiteDestination.parse(href);
    final uri = Uri.tryParse(destination.href);
    final filters = uri?.queryParameters ?? const <String, String>{};
    final catalog = uri != null &&
        (uri.path.startsWith('/productos') ||
            uri.path.startsWith('/servicios'));
    if (catalog && const ['q', 'search', 'type'].any(filters.containsKey)) {
      return search;
    }
    return switch (destination.kind) {
      WebsiteDestinationKind.none ||
      WebsiteDestinationKind.page ||
      WebsiteDestinationKind.system =>
        (uri?.hasFragment ?? false) ? section : page,
      WebsiteDestinationKind.category => category,
      WebsiteDestinationKind.product => product,
      WebsiteDestinationKind.anchor => section,
      WebsiteDestinationKind.external ||
      WebsiteDestinationKind.custom =>
        address,
    };
  }
}

/// The link the operator chose, and the workspace to open after it when they
/// asked for it.
class WebsiteLinkChoice {
  const WebsiteLinkChoice(this.href, {this.openPanel});

  final String href;
  final WebsiteWorkspacePanel? openPanel;
}

/// A section of a page a link can lead to.
class WebsiteLinkSection {
  const WebsiteLinkSection({
    required this.href,
    required this.name,
    this.words,
  });

  final String href;
  final String name;
  final String? words;

  /// The sections of the page being edited above [context]. Those of a link
  /// that shows on every page ([sitewide]: the menu's, the footer's) name
  /// their page too.
  static List<WebsiteLinkSection> of(
    BuildContext context, {
    bool sitewide = false,
  }) {
    final provider =
        Provider.of<WebsiteEditModeProvider?>(context, listen: false);
    if (provider == null ||
        !provider.isInEditorContext ||
        !provider.hasBlockCanvas) {
      return const <WebsiteLinkSection>[];
    }
    final slug = provider.currentPageSlug ?? '';
    final page = !sitewide
        ? ''
        : WebsiteDestination.routeForPage(
            slug: slug,
            isHome: provider.isEditingHomePage,
          );
    return <WebsiteLinkSection>[
      if (!sitewide)
        const WebsiteLinkSection(
          href: '#${WebsiteSectionAnchor.top}',
          name: 'Inicio de la página',
        ),
      for (final block in provider.blocks)
        if (WebsiteSectionAnchor.of(block['id']) case final anchor?)
          () {
            final label =
                WebsiteBlockOutline.label(WebsiteBlockOutline.typeOf(block));
            return WebsiteLinkSection(
              href: '$page#$anchor',
              name: label,
              words: WebsiteBlockOutline.words(block, label: label),
            );
          }(),
    ];
  }
}

/// Opens the editor's links: everything a link can lead to, one list for
/// each kind, and what is touched is the link. Answers null when nothing was
/// chosen, and an empty one when it was taken out ([removable]).
Future<WebsiteLinkChoice?> showWebsiteLinkPicker({
  required BuildContext context,
  required String value,
  Set<WebsiteLinkKind>? kinds,
  bool removable = false,
  bool sitewide = false,
  WebsiteLinkCategoryLoader? categoryLoader,
}) {
  final sections = WebsiteLinkSection.of(context, sitewide: sitewide);
  final offered = <WebsiteLinkKind>[
    for (final kind in WebsiteLinkKind.values)
      if ((kinds == null || kinds.contains(kind)) &&
          (kind != WebsiteLinkKind.section || sections.isNotEmpty))
        kind,
  ];
  final managing = WebsiteWorkspaceScope.maybeOf(context) != null;
  return showWebsiteEditorDialog<WebsiteLinkChoice>(
    context,
    builder: (context) => WebsiteLinkPickerDialog(
      value: value,
      kinds: offered,
      sections: sections,
      removable: removable && value.trim().isNotEmpty,
      managing: managing,
      categoryLoader: categoryLoader,
    ),
  );
}

/// One thing a link can lead to.
class _Destination extends WebsiteEditorSearchItem {
  const _Destination({
    required String href,
    required super.name,
    required super.icon,
    super.detail,
    super.state,
    this.owner,
    this.ownerName,
  }) : super(id: href);

  String get href => id;

  /// Where what a customer cannot see yet ([state]) is put in order.
  final WebsiteWorkspacePanel? owner;
  final String? ownerName;
}

class WebsiteLinkPickerDialog extends StatefulWidget {
  const WebsiteLinkPickerDialog({
    super.key,
    required this.value,
    required this.kinds,
    this.sections = const <WebsiteLinkSection>[],
    this.removable = false,
    this.managing = false,
    this.categoryLoader,
  });

  final String value;
  final List<WebsiteLinkKind> kinds;
  final List<WebsiteLinkSection> sections;
  final bool removable;

  /// Whether the site's workspaces (its pages, its catalog) can be opened
  /// from here.
  final bool managing;
  final WebsiteLinkCategoryLoader? categoryLoader;

  @override
  State<WebsiteLinkPickerDialog> createState() =>
      _WebsiteLinkPickerDialogState();
}

class _WebsiteLinkPickerDialogState extends State<WebsiteLinkPickerDialog> {
  late final WebsiteDestination _current =
      WebsiteDestination.parse(widget.value);
  late WebsiteLinkKind _kind = _opening();

  /// What was chosen and a customer could not see yet: said before it is
  /// linked, never refused.
  _Destination? _unseen;

  List<_Destination>? _pages;
  Object? _pagesError;
  List<WebsiteLinkCategoryOptionData>? _categories;
  Object? _categoriesError;
  WebsiteEditorCatalog? _catalog;
  Map<String, dynamic>? _product;

  late WebsiteCatalogCategoryScope _scope =
      _currentQuery?.categoryScope ?? WebsiteCatalogCategoryScope.subtree;
  late final TextEditingController _words =
      TextEditingController(text: _currentQuery?.searchQuery ?? '');
  late WebsiteCatalogProductTypeFilter? _type = _currentQuery?.productType;
  late String? _searchCategory =
      _current.kind == WebsiteDestinationKind.category
          ? _current.reference
          : null;
  late final TextEditingController _address = TextEditingController(
    text: WebsiteLinkKind.of(widget.value) == WebsiteLinkKind.address
        ? _current.href
        : '',
  );
  String? _addressError;

  WebsiteCatalogQuery? get _currentQuery {
    final uri = Uri.tryParse(_current.href);
    return uri == null ? null : WebsiteCatalogQuery.tryParse(uri);
  }

  WebsiteLinkKind _opening() {
    final kind = WebsiteLinkKind.of(widget.value);
    return widget.kinds.contains(kind) ? kind : widget.kinds.first;
  }

  @override
  void initState() {
    super.initState();
    _open(_kind);
  }

  @override
  void dispose() {
    _words.dispose();
    _address.dispose();
    super.dispose();
  }

  void _open(WebsiteLinkKind kind) {
    _kind = kind;
    _unseen = null;
    switch (kind) {
      case WebsiteLinkKind.page:
        _readPages();
      case WebsiteLinkKind.category || WebsiteLinkKind.search:
        _readCategories();
      case WebsiteLinkKind.product:
        _readProduct();
      case WebsiteLinkKind.section || WebsiteLinkKind.address:
        break;
    }
  }

  Future<String> _tenant() async {
    final tenantId = await TenantService().getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No se pudo determinar la tienda activa.');
    }
    return tenantId;
  }

  void _redraw(VoidCallback change) {
    if (mounted) setState(change);
  }

  // Pages ---------------------------------------------------------------

  /// The store's own pages, which are always there.
  static const List<(String, String)> _storePages = <(String, String)>[
    ('/', 'Inicio'),
    ('/productos', 'Catálogo'),
    ('/servicios', 'Servicios'),
    ('/contacto', 'Contacto'),
    ('/nosotros', 'Sobre nosotros'),
    ('/envios', 'Envíos'),
    ('/devoluciones', 'Devoluciones'),
    ('/terminos', 'Términos y condiciones'),
    ('/privacidad', 'Privacidad'),
    ('/carrito', 'Carrito'),
    ('/cuenta', 'Mi cuenta'),
    ('/cuenta/pedidos', 'Mis pedidos'),
  ];

  static _Destination _storePage((String, String) page, {String? state}) =>
      _Destination(
        href: page.$1,
        name: page.$2,
        icon: page.$1 == '/' ? Icons.home_outlined : Icons.article_outlined,
        detail: page.$1,
        state: state,
        owner: WebsiteWorkspacePanel.pages,
        ownerName: 'Páginas',
      );

  Future<void> _readPages() async {
    if (_pages != null) return;
    _redraw(() => _pagesError = null);
    try {
      final rows = await Supabase.instance.client
          .from('website_pages')
          .select('slug,title,is_home,is_published,template')
          .eq('tenant_id', await _tenant())
          .order('title', ascending: true);
      final own = <String, _Destination>{};
      for (final row in List<Map<String, dynamic>>.from(rows)) {
        final slug = (row['slug'] ?? '').toString();
        final isHome = row['is_home'] == true;
        if (slug.isEmpty && !isHome) continue;
        final href = WebsiteDestination.routeForPage(
          slug: slug,
          isHome: isHome,
          template: row['template']?.toString(),
        );
        final title = (row['title'] ?? '').toString().trim();
        own[href] = _Destination(
          href: href,
          name: title.isEmpty ? slug : title,
          icon: row['template'] == 'blog'
              ? Icons.menu_book_outlined
              : Icons.article_outlined,
          detail: href,
          state: row['is_published'] == true ? null : 'Borrador',
          owner: WebsiteWorkspacePanel.pages,
          ownerName: 'Páginas',
        );
      }
      _redraw(() {
        _pages = <_Destination>[
          for (final page in _storePages)
            _storePage(page, state: own.remove(page.$1)?.state),
          ...own.values,
        ];
      });
    } catch (error) {
      debugPrint('No se pudieron leer las páginas: $error');
      _redraw(() => _pagesError = error);
    }
  }

  // Categories ----------------------------------------------------------

  Future<void> _readCategories() async {
    if (_categories != null) return;
    _redraw(() => _categoriesError = null);
    try {
      final found = await (widget.categoryLoader ?? _loadCategories)();
      _redraw(() {
        _categories = List<WebsiteLinkCategoryOptionData>.of(found)
          ..sort((a, b) => a.fullPath.compareTo(b.fullPath));
        // An address may name its category by its public name.
        final reference = _searchCategory;
        if (reference != null) {
          _searchCategory = _categories!
                  .where((category) => _isCategory(category, reference))
                  .firstOrNull
                  ?.id ??
              reference;
        }
      });
    } catch (error) {
      debugPrint('No se pudieron leer las categorías: $error');
      _redraw(() => _categoriesError = error);
    }
  }

  Future<List<WebsiteLinkCategoryOptionData>> _loadCategories() async {
    final tenantId = await _tenant();
    final client = Supabase.instance.client;
    final rows = List<Map<String, dynamic>>.from(
      await client
          .from('product_categories')
          .select('id,name,full_path,parent_id,is_active,show_on_website')
          .eq('tenant_id', tenantId)
          .order('name', ascending: true),
    );
    final products = List<Map<String, dynamic>>.from(
      await client
          .from('products')
          .select('category_id')
          .eq('tenant_id', tenantId)
          .eq('is_active', true)
          .eq('is_published', true)
          .eq('show_on_website', true),
    );
    final presentationRow = await client
        .from('website_settings')
        .select('value')
        .eq('tenant_id', tenantId)
        .eq('key', websiteCatalogPresentationsSettingKey)
        .maybeSingle();
    final presentations = WebsiteCatalogPresentationRegistry.decode(
      presentationRow?['value']?.toString(),
    );
    final counts = WebsiteCategoryProductCounts.fromRows(
      categories: rows,
      markedProducts: products,
    );
    return <WebsiteLinkCategoryOptionData>[
      for (final row in rows)
        if (row['is_active'] == true)
          if ((
            row['id']?.toString() ?? '',
            row['name']?.toString() ?? '',
          )
              case (final id, final name) when id.isNotEmpty && name.isNotEmpty)
            WebsiteLinkCategoryOptionData(
              id: id,
              name: name,
              fullPath: row['full_path']?.toString() ?? name,
              showOnWebsite: row['show_on_website'] == true,
              markedWebProductCount: counts.directByCategoryId[id] ?? 0,
              subtreeMarkedWebProductCount: counts.subtreeByCategoryId[id] ?? 0,
              publicSlug: presentations.forCategory(id)?.slug,
            ),
    ];
  }

  static bool _isCategory(
    WebsiteLinkCategoryOptionData category,
    String reference,
  ) =>
      category.id == reference ||
      (category.publicSlug ?? '') == reference ||
      category.publicSlug == websiteCategorySlug(reference);

  _Destination _categoryDestination(WebsiteLinkCategoryOptionData category) {
    final count = category.countFor(_scope);
    final at = category.fullPath.lastIndexOf('/');
    return _Destination(
      href: WebsiteDestination.routeForCatalog(
        categoryId: category.id,
        categorySlug: category.publicSlug,
        catalogQuery: WebsiteCatalogQuery(categoryScope: _scope),
      ),
      name: category.name,
      icon: Icons.category_outlined,
      detail: [
        count == 1 ? '1 producto' : '$count productos',
        if (at > 0) category.fullPath.substring(0, at).trim(),
      ].join(' · '),
      state: category.showOnWebsite ? null : 'Oculta',
      owner: WebsiteWorkspacePanel.catalogCategories,
      ownerName: 'Categorías',
    );
  }

  // Products ------------------------------------------------------------

  Future<void> _readProduct() async {
    if (_catalog != null) return;
    try {
      final catalog = WebsiteEditorCatalog(tenantId: await _tenant());
      _redraw(() => _catalog = catalog);
      final reference = _current.reference;
      if (_current.kind != WebsiteDestinationKind.product ||
          reference == null) {
        return;
      }
      final row = await catalog.byReference(reference);
      _redraw(() => _product = row);
    } catch (error) {
      debugPrint('No se pudo leer el producto enlazado: $error');
    }
  }

  // The choice ----------------------------------------------------------

  void _choose(_Destination destination) {
    if (destination.state != null) {
      setState(() => _unseen = destination);
      return;
    }
    Navigator.pop(context, WebsiteLinkChoice(destination.href));
  }

  void _chooseProduct(Map<String, dynamic> product) {
    final seen = product['is_active'] == true &&
        product['is_published'] == true &&
        product['show_on_website'] == true;
    _choose(
      _Destination(
        href: '/productos/${product['id']}',
        name: product['name']?.toString() ?? '',
        icon: Icons.inventory_2_outlined,
        state: seen ? null : 'No publicado',
        owner: WebsiteWorkspacePanel.catalogProducts,
        ownerName: 'Productos',
      ),
    );
  }

  void _chooseSearch() {
    final category = _searchCategory ?? '';
    Navigator.pop(
      context,
      WebsiteLinkChoice(
        WebsiteDestination.routeForCatalog(
          categoryId: category.isEmpty ? null : category,
          categorySlug: _categories
              ?.where((item) => item.id == category)
              .firstOrNull
              ?.publicSlug,
          catalogQuery: WebsiteCatalogQuery(
            searchQuery: _words.text.trim(),
            productType: _type,
            categoryScope:
                category.isEmpty ? WebsiteCatalogCategoryScope.subtree : _scope,
          ),
        ),
      ),
    );
  }

  void _chooseAddress() {
    final href = websiteLinkAddress(_address.text);
    if (href == null) {
      setState(() => _addressError = 'No es una dirección');
      return;
    }
    Navigator.pop(context, WebsiteLinkChoice(href));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final pane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _pane(context)),
        if (_unseen case final unseen?) _unseenStrip(context, unseen),
      ],
    );
    return WebsiteEditorDialog(
      title: 'Enlace',
      width: wide ? 680 : 520,
      height: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: colors.outlineVariant),
          Expanded(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 168, child: _kinds(context)),
                      VerticalDivider(width: 1, color: colors.outlineVariant),
                      Expanded(child: pane),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _narrowKinds(context),
                      Expanded(child: pane),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _kinds(BuildContext context) => ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final kind in widget.kinds)
            WebsiteEditorRow(
              key: ValueKey<String>('website-link-kind-${kind.name}'),
              title: kind.label,
              leading: _sign(context, kind.icon),
              selected: kind == _kind,
              onTap: () => setState(() => _open(kind)),
            ),
          if (widget.removable)
            WebsiteEditorRow(
              key: const ValueKey<String>('website-link-remove'),
              title: 'Sin enlace',
              leading: _sign(context, Icons.link_off_rounded),
              onTap: () => Navigator.pop(context, const WebsiteLinkChoice('')),
            ),
        ],
      );

  Widget _narrowKinds(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
        child: Row(
          children: [
            for (final kind in widget.kinds) ...[
              WebsiteEditorChip(
                key: ValueKey<String>('website-link-kind-${kind.name}'),
                label: kind.label,
                selected: kind == _kind,
                onTap: () => setState(() => _open(kind)),
              ),
              const SizedBox(width: 6),
            ],
            if (widget.removable)
              WebsiteEditorChip(
                key: const ValueKey<String>('website-link-remove'),
                label: 'Sin enlace',
                selected: false,
                onTap: () =>
                    Navigator.pop(context, const WebsiteLinkChoice('')),
              ),
          ],
        ),
      );

  Widget _sign(BuildContext context, IconData icon) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Icon(
          icon,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );

  Widget _pane(BuildContext context) => switch (_kind) {
        WebsiteLinkKind.page => WebsiteEditorSearchList<_Destination>(
            key: const ValueKey<String>('pages'),
            hint: 'Buscar página',
            // The store's are known before the rest is read.
            items:
                _pages ?? _storePages.map(_storePage).toList(growable: false),
            reading: _pages == null && _pagesError == null,
            error: _pagesError,
            onRetry: _readPages,
            isCurrent: (page) => page.href == _current.href,
            onChoose: _choose,
          ),
        WebsiteLinkKind.category => WebsiteEditorSearchList<_Destination>(
            key: const ValueKey<String>('categories'),
            hint: 'Buscar categoría',
            items: [
              for (final category
                  in _categories ?? const <WebsiteLinkCategoryOptionData>[])
                _categoryDestination(category),
            ],
            reading: _categories == null && _categoriesError == null,
            error: _categoriesError,
            onRetry: _readCategories,
            isCurrent: _isCurrentCategory,
            onChoose: _choose,
            tool: _scopeChip(),
          ),
        WebsiteLinkKind.product => _productsPane(context),
        WebsiteLinkKind.search => _searchPane(context),
        WebsiteLinkKind.section => WebsiteEditorSearchList<_Destination>(
            key: const ValueKey<String>('sections'),
            hint: 'Buscar sección',
            items: [
              for (final section in widget.sections)
                _Destination(
                  href: section.href,
                  name: section.name,
                  icon: Icons.view_agenda_outlined,
                  detail: section.words,
                ),
            ],
            isCurrent: (section) => section.href == _current.href,
            onChoose: _choose,
          ),
        WebsiteLinkKind.address => _addressPane(context),
      };

  Widget _scopeChip() {
    final whole = _scope == WebsiteCatalogCategoryScope.subtree;
    return WebsiteEditorChip(
      key: const ValueKey<String>('website-catalog-category-scope'),
      label: 'Con subcategorías',
      selected: whole,
      onTap: () => setState(() {
        _scope = whole
            ? WebsiteCatalogCategoryScope.direct
            : WebsiteCatalogCategoryScope.subtree;
        _unseen = null;
      }),
    );
  }

  bool _isCurrentCategory(_Destination destination) {
    if (_current.kind != WebsiteDestinationKind.category) return false;
    final own = WebsiteDestination.parse(destination.href).reference;
    return own == _current.reference ||
        (_categories ?? const <WebsiteLinkCategoryOptionData>[]).any(
          (category) =>
              _isCategory(category, own ?? '') &&
              _isCategory(category, _current.reference ?? ''),
        );
  }

  Widget _productsPane(BuildContext context) {
    final catalog = _catalog;
    if (catalog == null) return const SizedBox.shrink();
    final product = _product;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: WebsiteProductSearchList(
        key: const ValueKey<String>('products'),
        search: ({required query, required inStock, required offset}) =>
            catalog.search(query: query, inStock: inStock, offset: offset),
        selectedIds: {if (product != null) product['id'].toString()},
        selected: [if (product != null) product],
        single: true,
        onTouch: _chooseProduct,
      ),
    );
  }

  Widget _searchPane(BuildContext context) {
    final categories = _categories ?? const <WebsiteLinkCategoryOptionData>[];
    final chosen = categories.any((item) => item.id == _searchCategory)
        ? _searchCategory
        : null;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text('Palabras', style: WebsiteEditorLook.label(context)),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey<String>('website-link-search-words'),
          controller: _words,
          style: WebsiteEditorLook.value(context),
          decoration: WebsiteEditorLook.search(context, hint: 'Shimano'),
          onSubmitted: (_) => _chooseSearch(),
        ),
        const SizedBox(height: 16),
        Text('Tipo', style: WebsiteEditorLook.label(context)),
        const SizedBox(height: 6),
        VbSegmented<WebsiteCatalogProductTypeFilter?>(
          groupLabel: 'Tipo',
          value: _type,
          options: const [
            VbSegmentedOption(value: null, label: 'Todo'),
            VbSegmentedOption(
              value: WebsiteCatalogProductTypeFilter.product,
              label: 'Productos',
            ),
            VbSegmentedOption(
              value: WebsiteCatalogProductTypeFilter.service,
              label: 'Servicios',
            ),
          ],
          onChanged: (type) => setState(() => _type = type),
        ),
        const SizedBox(height: 16),
        Text('Categoría', style: WebsiteEditorLook.label(context)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          key: ValueKey<String>('website-link-search-category-$chosen'),
          initialValue: chosen,
          isExpanded: true,
          isDense: true,
          style: WebsiteEditorLook.value(context),
          decoration: WebsiteEditorLook.input(context),
          items: [
            DropdownMenuItem<String?>(
              child: Text(
                _categories == null && _categoriesError == null
                    ? 'Cargando…'
                    : 'Todas',
              ),
            ),
            for (final category in categories)
              DropdownMenuItem<String?>(
                value: category.id,
                child: Text(
                  category.fullPath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (id) => setState(() => _searchCategory = id),
        ),
        if (chosen != null) ...[
          const SizedBox(height: 8),
          Row(children: [_scopeChip()]),
        ],
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: _chooseSearch,
            child: const Text('Aplicar'),
          ),
        ),
      ],
    );
  }

  Widget _addressPane(BuildContext context) => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text('Dirección', style: WebsiteEditorLook.label(context)),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey<String>('website-link-external-url'),
            controller: _address,
            autofocus: !VbDensity.resolve(context).isTouch,
            keyboardType: TextInputType.url,
            autocorrect: false,
            style: WebsiteEditorLook.value(context),
            decoration: WebsiteEditorLook.input(
              context,
              hint: 'instagram.com/vina.bike',
            ).copyWith(errorText: _addressError),
            onChanged: (_) => setState(() => _addressError = null),
            onSubmitted: (_) => _chooseAddress(),
          ),
          const SizedBox(height: 8),
          Text(
            switch (websiteLinkAddress(_address.text)) {
              null => 'Página web, teléfono o correo',
              final href when href.startsWith('tel:') => 'Teléfono',
              final href when href.startsWith('mailto:') => 'Correo',
              final href when href.startsWith('/') || href.startsWith('#') =>
                'De este sitio',
              _ => 'Página web',
            },
            style: WebsiteEditorLook.label(context),
          ),
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _address.text.trim().isEmpty ? null : _chooseAddress,
              child: const Text('Aplicar'),
            ),
          ),
        ],
      );

  /// What was chosen and a customer cannot see yet, with the way to put it
  /// in order and the way to link it all the same.
  Widget _unseenStrip(BuildContext context, _Destination unseen) {
    final colors = Theme.of(context).colorScheme;
    final warning = VinabikeThemeRoles.maybeOf(context)?.warning.accent ??
        colors.onSurfaceVariant;
    return Material(
      color: colors.onSurface.withValues(alpha: .05),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        child: OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 8,
          overflowSpacing: 8,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: unseen.state,
                    style: TextStyle(
                      color: warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(text: ' · ${unseen.name}'),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WebsiteEditorLook.value(context),
            ),
            if (widget.managing && unseen.owner != null)
              TextButton(
                onPressed: () => Navigator.pop(
                  context,
                  WebsiteLinkChoice(unseen.href, openPanel: unseen.owner),
                ),
                child: Text('Enlazar y abrir ${unseen.ownerName}'),
              ),
            FilledButton(
              key: const ValueKey<String>('website-link-unseen-apply'),
              onPressed: () =>
                  Navigator.pop(context, WebsiteLinkChoice(unseen.href)),
              child: const Text('Enlazar igual'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The link [text] is, written by hand: a page of the web, a phone, an
/// e-mail or an address of this site. `null` when it is none of them.
String? websiteLinkAddress(String text) {
  final written = text.trim();
  if (written.isEmpty) return null;
  if (written.startsWith('#')) return written.length > 1 ? written : null;
  if (written.startsWith('/')) return written;
  final uri = Uri.tryParse(written);
  if (uri != null && (uri.isScheme('mailto') || uri.isScheme('tel'))) {
    return uri.path.isEmpty ? null : written;
  }
  if (RegExp(r'^[\w.+-]+@[\w-]+(\.[\w-]+)+$').hasMatch(written)) {
    return 'mailto:$written';
  }
  final digits = written.replaceAll(RegExp(r'[\s().-]'), '');
  if (RegExp(r'^\+?\d{8,15}$').hasMatch(digits)) return 'tel:$digits';
  final web = RegExp(r'^https?://', caseSensitive: false).hasMatch(written)
      ? written
      : 'https://$written';
  final address = Uri.tryParse(web);
  return address != null &&
          address.hasAuthority &&
          RegExp(r'^[\w-]+(\.[\w-]+)+$', unicode: true).hasMatch(address.host)
      ? web
      : null;
}
