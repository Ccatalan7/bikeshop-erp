import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_public_core/modules/website/models/website_menu_icons.dart';
import '../../../public_store/widgets/website_menu_icon_view.dart';
import '../models/website_editor_capability.dart';
import '../services/website_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/website_catalog_query.dart';
import '../models/website_page_models.dart';
import '../models/website_destination.dart';
import '../../inventory/models/brand_directory.dart';
import '../../inventory/services/brand_directory_service.dart';
import '../widgets/navigation_brand_picker.dart';
import '../widgets/website_editor_dialog.dart';
import '../widgets/website_editor_host_theme.dart';
import '../widgets/website_editor_look.dart';
import '../widgets/website_editor_search_list.dart';
import '../widgets/website_link_value_editor.dart';
import '../../inventory/services/category_service.dart';
import '../../inventory/models/category_models.dart' as cat_models;
import '../widgets/website_admin_ui.dart';

part 'navigation_management/menu_list.dart';
part 'navigation_management/menu_link_dialog.dart';

/// «Menús»: what the header and the footer of the store lead to. An entry is
/// dragged to its place — under another one to put it inside — and opened to
/// change it.
class NavigationManagementPage extends StatefulWidget {
  const NavigationManagementPage({
    super.key,
    this.embedded = false,
    this.brandSource,
  });

  final bool embedded;

  /// Where «Marca» reads the shop's brands; the brand directory by default.
  final BrandDirectorySource? brandSource;

  @override
  State<NavigationManagementPage> createState() =>
      _NavigationManagementPageState();
}

class _NavigationManagementPageState extends State<NavigationManagementPage> {
  bool _isLoading = true;
  bool _failed = false;
  MenuLocation _location = MenuLocation.header;
  List<WebsiteNavigation> _headerLinks = [];
  List<WebsiteNavigation> _footerLinks = [];

  /// The names of what the links lead to.
  Map<String, String> _categories = const <String, String>{};

  /// Items checked in the tree, for «Mover a…», in the order checked; null
  /// while nothing is being checked.
  Set<String>? _checked;
  bool _moving = false;

  List<WebsiteNavigation> get _links =>
      _location == MenuLocation.footer ? _footerLinks : _headerLinks;

  @override
  void initState() {
    super.initState();
    unawaited(_loadNavigation());
    unawaited(_loadNames());
  }

  Future<void> _loadNavigation() async {
    final service = context.read<WebsiteService>();
    var failed = false;
    try {
      await service.loadNavigation();
    } catch (e) {
      debugPrint('No se pudo leer el menú: $e');
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _headerLinks = service.headerNavigation;
      _footerLinks = service.footerNavigation;
      _failed = failed && _headerLinks.isEmpty && _footerLinks.isEmpty;
      _isLoading = false;
    });
  }

  Future<void> _loadNames() async {
    final service = context.read<WebsiteService>();
    final categories = Provider.of<CategoryService?>(context, listen: false);
    try {
      if (service.pages.isEmpty) await service.loadPages();
      final all = await categories?.getCategories(activeOnly: false) ??
          const <cat_models.Category>[];
      if (!mounted) return;
      setState(() {
        _categories = {
          for (final category in all)
            if (category.id case final id?) id: category.name,
        };
      });
    } catch (e) {
      // Without them an entry says its kind, which is still right.
      debugPrint('No se leyeron los nombres de los destinos: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return WebsiteAdminShell(
      embedded: widget.embedded,
      title: 'Menús',
      column: WebsiteAdminBody.column,
      actions: [
        SizedBox(
          width: 230,
          child: VbSegmented<MenuLocation>(
            groupLabel: 'Menú',
            value: _location,
            options: const [
              VbSegmentedOption(
                value: MenuLocation.header,
                label: 'Encabezado',
              ),
              VbSegmentedOption(
                value: MenuLocation.footer,
                label: 'Pie de página',
              ),
            ],
            onChanged: (location) => setState(() {
              _location = location;
              _checked = null;
            }),
          ),
        ),
        FilledButton.icon(
          key: const ValueKey<String>('navigation-add'),
          onPressed: () => _showAddLinkDialog(_location),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Agregar'),
        ),
      ],
      child: _isLoading
          ? const Center(child: BrandedLoading())
          : _failed
              ? Center(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() => _isLoading = true);
                      unawaited(_loadNavigation());
                    },
                    child: const Text('Reintentar'),
                  ),
                )
              : Column(
                  children: [
                    if (_checked case final checked?) _checkedBar(checked),
                    Expanded(
                      child: _MenuList(
                        // Each menu keeps what it has open and its scroll.
                        key: ValueKey<MenuLocation>(_location),
                        width: WebsiteAdminBody.column,
                        links: _links,
                        levels: _location == MenuLocation.footer ? 2 : 4,
                        busy: _moving,
                        destinationOf: _destinationOf,
                        checked: _checked,
                        onCheck: (link, on) => setState(() {
                          if (on) {
                            _checked?.add(link.id);
                          } else {
                            _checked?.remove(link.id);
                          }
                        }),
                        onMove: _place,
                        onOpen: _showEditLinkDialog,
                        onAddInside: (link) =>
                            _showAddLinkDialog(_location, parentId: link.id),
                        onToggleVisibility: _toggleLinkVisibility,
                        onDelete: _confirmDeleteLink,
                        onStartChecking: (link) =>
                            setState(() => _checked = {link.id}),
                        onMoveTo: (link) => _moveTo([link]),
                      ),
                    ),
                  ],
                ),
    );
  }

  /// What is done with the checked ones.
  Widget _checkedBar(Set<String> checked) {
    final items = _selectedIn(_links);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: WebsiteAdminBody.gutterOf(context),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: WebsiteAdminBody.column),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  items.length == 1
                      ? '1 seleccionado'
                      : '${items.length} seleccionados',
                  style: WebsiteEditorLook.value(context)
                      .copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed:
                    _moving ? null : () => setState(() => _checked = null),
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey<String>('navigation-move-selected'),
                onPressed:
                    _moving || items.isEmpty ? null : () => _moveTo(items),
                child: Text(_moving ? 'Moviendo' : 'Mover a…'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Where [link] leads, in words.
  String _destinationOf(WebsiteNavigation link) {
    final service = context.read<WebsiteService>();
    final value = link.linkValue?.trim() ?? '';
    final inside = link.children.length;
    if (value.isEmpty) return inside == 0 ? 'Sólo agrupa' : 'Agrupa $inside';
    switch (link.linkType) {
      case NavLinkType.brand:
        return 'Marca · ${link.label}';
      case NavLinkType.external:
        return value.replaceFirst(RegExp(r'^https?://(www\.)?'), '');
      case NavLinkType.anchor:
        return value.startsWith('#') ? value : '#$value';
      case NavLinkType.action:
        return 'Sin destino';
      case NavLinkType.page:
      case NavLinkType.category:
        break;
    }
    for (final page in service.pages) {
      if (page.id == value) return 'Página · ${page.title}';
    }
    return _whereTo(link.href ?? value);
  }

  /// A category by its name: its address names it by its id.
  String? _categoryIn(String href) =>
      WebsiteLinkKind.of(href) == WebsiteLinkKind.category
          ? _whereTo(href)
          : null;

  /// Where [href], an address of the site, leads, in words.
  String _whereTo(String href) {
    final service = context.read<WebsiteService>();
    final destination = WebsiteDestination.parse(href);
    final reference = destination.reference ?? '';
    switch (destination.kind) {
      case WebsiteDestinationKind.category:
        final id = service.catalogPresentationRegistry
                .resolveSlug(reference)
                ?.presentation
                .ownerId ??
            reference;
        final name = _categories[id];
        return name == null ? 'Categoría' : 'Categoría · $name';
      case WebsiteDestinationKind.product:
        return 'Producto';
      case WebsiteDestinationKind.page:
      case WebsiteDestinationKind.system:
        for (final page in service.pages) {
          if (page.fullPath == destination.href || page.slug == reference) {
            return 'Página · ${page.title}';
          }
        }
        final own = WebsiteDestination.systemRoutes[destination.href];
        return own == null ? destination.href : 'Página · $own';
      case WebsiteDestinationKind.none:
      case WebsiteDestinationKind.anchor:
      case WebsiteDestinationKind.external:
      case WebsiteDestinationKind.custom:
        return destination.href;
    }
  }

  /// The checked items of [links], in the order they were checked: that is
  /// the order «Mover a…» gives them.
  List<WebsiteNavigation> _selectedIn(List<WebsiteNavigation> links) {
    final byId = {for (final node in _flatten(links)) node.id: node};
    return [
      for (final id in _checked ?? const <String>{})
        if (byId[id] case final node?) node,
    ];
  }

  static Iterable<WebsiteNavigation> _flatten(
    Iterable<WebsiteNavigation> nodes,
  ) sync* {
    for (final node in nodes) {
      yield node;
      yield* _flatten(node.children);
    }
  }

  /// Puts [items] under [parentId] (null: the top level), from [index] of
  /// what that one holds without them.
  Future<void> _place(
    List<WebsiteNavigation> items, {
    required String? parentId,
    required int index,
  }) async {
    if (_moving || items.isEmpty) return;
    final service = context.read<WebsiteService>();
    setState(() => _moving = true);
    try {
      await service.moveNavigation(
        [for (final item in items) item.id],
        parentId: parentId,
        index: index,
      );
      _checked = null;
    } catch (e) {
      debugPrint('No se pudo mover en el menú: $e');
      _say('No se pudo mover');
    } finally {
      if (mounted) {
        setState(() {
          _moving = false;
          _headerLinks = service.headerNavigation;
          _footerLinks = service.footerNavigation;
        });
      }
    }
  }

  void _say(String words) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(words)));
  }

  /// «Mover a…»: [moving] go under the chosen item (or to the top level),
  /// after its own, in their order. An item never goes under itself or under
  /// one of its own.
  Future<void> _moveTo(List<WebsiteNavigation> moving) async {
    if (moving.isEmpty) return;
    final links = _links;
    final excluded = {
      for (final item in moving) ...[
        item.id,
        for (final descendant in _flatten(item.children)) descendant.id,
      ],
    };
    const topLevel = '';
    // As deep as the menu can hold them, with what they hold.
    final deepest = (_location == MenuLocation.footer ? 2 : 4) -
        1 -
        moving.map(_heightOf).fold(0, (a, b) => a > b ? a : b);
    final target = await showWebsiteEditorDialog<String>(
      context,
      builder: (context) {
        var filter = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final theme = Theme.of(context);
            final needle = _fold(filter);
            final rows = <Widget>[
              if (needle.isEmpty)
                WebsiteEditorRow(
                  key: const ValueKey<String>('navigation-move-target-top'),
                  title: 'Primer nivel',
                  onTap: () => Navigator.pop(context, topLevel),
                ),
            ];
            void add(Iterable<WebsiteNavigation> nodes, int depth) {
              if (depth + 1 > deepest) return;
              for (final node in nodes) {
                if (excluded.contains(node.id)) continue;
                if (needle.isEmpty || _fold(node.label).contains(needle)) {
                  rows.add(
                    WebsiteEditorRow(
                      key: ValueKey<String>(
                        'navigation-move-target-${node.id}',
                      ),
                      title: node.label,
                      leading: SizedBox(
                        width: 10 + (needle.isEmpty ? (depth + 1) * 18 : 0),
                      ),
                      onTap: () => Navigator.pop(context, node.id),
                    ),
                  );
                }
                add(node.children, depth + 1);
              }
            }

            add(links, 0);
            return WebsiteEditorDialog(
              title: moving.length == 1
                  ? 'Mover «${moving.single.label}»'
                  : 'Mover ${moving.length}',
              width: 420,
              height: 560,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                    child: TextField(
                      key: const ValueKey<String>('navigation-move-filter'),
                      autofocus: true,
                      style: WebsiteEditorLook.value(context),
                      decoration: WebsiteEditorLook.search(
                        context,
                        hint: 'Dentro de',
                      ),
                      onChanged: (value) =>
                          setDialogState(() => filter = value),
                    ),
                  ),
                  Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  Expanded(
                    child: rows.isEmpty
                        ? Center(
                            child: Text(
                              'Sin resultados',
                              style: WebsiteEditorLook.label(context),
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.all(8),
                            children: rows,
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (target == null || !mounted) return;
    final parentId = target == topLevel ? null : target;
    final siblings = parentId == null
        ? links
        : _flatten(links).firstWhere((node) => node.id == parentId).children;
    await _place(
      moving,
      parentId: parentId,
      index: siblings.where((node) => !excluded.contains(node.id)).length,
    );
  }

  /// How many levels [node] holds.
  static int _heightOf(WebsiteNavigation node) => node.children.isEmpty
      ? 0
      : 1 + node.children.map(_heightOf).reduce((a, b) => a > b ? a : b);

  /// Lower case without accents, for the move dialog's search.
  static String _fold(String value) => value
      .toLowerCase()
      .replaceAll(RegExp('[áà]'), 'a')
      .replaceAll(RegExp('[éè]'), 'e')
      .replaceAll(RegExp('[íì]'), 'i')
      .replaceAll(RegExp('[óò]'), 'o')
      .replaceAll(RegExp('[úùü]'), 'u')
      .trim();

  Future<void> _toggleLinkVisibility(WebsiteNavigation link) async {
    try {
      final service = context.read<WebsiteService>();
      final updated = link.copyWith(isVisible: !link.isVisible);
      await service.updateNavigation(updated);
      await _loadNavigation();
    } catch (e) {
      debugPrint('No se pudo cambiar el menú: $e');
      _say('No se pudo cambiar «${link.label}»');
    }
  }

  Future<void> _confirmDeleteLink(WebsiteNavigation link) async {
    final service = context.read<WebsiteService>();
    // Owner + identity context captured BEFORE the dialog/RPC: the target
    // tenant is the LINK's owner (never re-resolved after the dialog, where
    // a B/idA switch could turn already_absent into a false success while
    // A's link stays published), and the guard requires the same identity
    // epoch/user and active tenant pre AND post request.
    TenantService tenantService;
    try {
      tenantService = context.read<TenantService>();
    } catch (_) {
      tenantService = TenantService();
    }
    final ownerTenantId = link.tenantId;
    final requestEpoch = service.identityEpoch;
    final requestIdentity = service.editorCapabilityRequestIdentity;
    void writeGuard() {
      if (service.identityEpoch != requestEpoch ||
          service.editorCapabilityRequestIdentity != requestIdentity ||
          (tenantService.currentTenantId != null &&
              tenantService.currentTenantId != ownerTenantId)) {
        throw const WebsiteEditorWriteSupersededException(
          'La sesión cambió durante la eliminación.',
        );
      }
    }

    final inside = _flatten(link.children).length;
    final confirmed = await confirmInWebsiteEditor(
      context,
      title: '¿Eliminar «${link.label}»?',
      detail: switch (inside) {
        0 => null,
        1 => 'Con lo que tiene dentro.',
        _ => 'Con los $inside que tiene dentro.',
      },
      action: 'Eliminar',
    );

    if (confirmed) {
      try {
        // Authority-bound delete against the OWNER tenant captured before
        // the dialog: a stale grant raises 42501 (typed server rejection)
        // instead of silently deleting zero rows, and the guard supersedes
        // the command on any identity change during confirmation or the
        // request. Local state refreshes only after a VALID outcome.
        writeGuard();
        await service.deleteNavigationForTenant(
          link.id,
          ownerTenantId,
          writeGuard: writeGuard,
        );
        await _loadNavigation();
      } on WebsiteEditorWriteSupersededException {
        _say('La sesión cambió; el enlace no se modificó.');
      } catch (e) {
        debugPrint('No se pudo eliminar del menú: $e');
        _say('No se pudo eliminar «${link.label}»');
      }
    }
  }

  void _showAddLinkDialog(MenuLocation location, {String? parentId}) {
    // Find parent link object if parentId is provided
    WebsiteNavigation? parentLink;
    if (parentId != null) {
      final allLinks =
          location == MenuLocation.header ? _headerLinks : _footerLinks;
      WebsiteNavigation? findRecursive(List<WebsiteNavigation> nodes) {
        for (final node in nodes) {
          if (node.id == parentId) return node;
          final found = findRecursive(node.children);
          if (found != null) return found;
        }
        return null;
      }

      parentLink = findRecursive(allLinks);
    }

    showWebsiteEditorDialog<void>(
      context,
      builder: (ctx) => _NavigationFormDialog(
        brandSource: widget.brandSource,
        describe: _categoryIn,
        location: location,
        parentId: parentId,
        parentLink: parentLink,
        availableParents:
            location == MenuLocation.header ? _headerLinks : _footerLinks,
        onSave: (
          link, {
          List<cat_models.Category>? subcategories,
          required bool subcategoriesOnly,
        }) async {
          final service = context.read<WebsiteService>();

          // Several at once: the checked subcategories as sibling links, and
          // no link of their own (the person left the name empty).
          if (subcategoriesOnly &&
              subcategories != null &&
              subcategories.isNotEmpty) {
            final catService = context.read<CategoryService>();
            int orderIndex = link.orderIndex;

            for (final sub in subcategories) {
              // 1. Create the Link for this Category (e.g. Transmisión)
              final childLink = WebsiteNavigation(
                id: '',
                tenantId: link.tenantId,
                menuLocation: link.menuLocation,
                label: sub.name,
                linkType: NavLinkType.category,
                linkValue: WebsiteDestination.routeForCatalog(
                  categoryId: sub.id,
                  categorySlug: service.catalogPresentationRegistry
                      .forCategory(sub.id)
                      ?.slug,
                ),
                orderIndex: orderIndex++,
                isVisible: true,
                parentId: link.parentId,
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              );
              final createdChild = await service.createNavigation(childLink);

              // 2. INTELLIGENT DEEP IMPORT
              // Check if this category has children in the DB. If so, create them too.
              try {
                final grandChildren =
                    await catService.getSubcategories(sub.id!);
                if (grandChildren.isNotEmpty) {
                  int gcOrder = 0;
                  for (final gc in grandChildren) {
                    final gcLink = WebsiteNavigation(
                      id: '',
                      tenantId: link.tenantId,
                      menuLocation: link.menuLocation,
                      label: gc.name,
                      linkType: NavLinkType.category,
                      linkValue: WebsiteDestination.routeForCatalog(
                        categoryId: gc.id,
                        categorySlug: service.catalogPresentationRegistry
                            .forCategory(gc.id)
                            ?.slug,
                      ),
                      orderIndex: gcOrder++,
                      isVisible: true,
                      parentId:
                          createdChild.id, // Parent is the one we just created
                      createdAt: DateTime.now(),
                      updatedAt: DateTime.now(),
                    );
                    await service.createNavigation(gcLink);
                  }
                }
              } catch (e) {
                debugPrint('Error auto-importing grandchildren: $e');
              }
            }
            _loadNavigation();
            return;
          }

          // The named link first, then the checked subcategories under it.
          final createdParent = await service.createNavigation(link);

          if (subcategories != null && subcategories.isNotEmpty) {
            int orderIndex = 0;
            for (final sub in subcategories) {
              final childLink = WebsiteNavigation(
                id: '',
                tenantId: link.tenantId,
                menuLocation: link.menuLocation,
                label: sub.name,
                linkType: NavLinkType.category,
                linkValue: WebsiteDestination.routeForCatalog(
                  categoryId: sub.id,
                  categorySlug: service.catalogPresentationRegistry
                      .forCategory(sub.id)
                      ?.slug,
                ),
                orderIndex: orderIndex++,
                isVisible: true,
                parentId: createdParent.id,
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              );
              await service.createNavigation(childLink);
            }
          }
          _loadNavigation();
        },
      ),
    );
  }

  void _showEditLinkDialog(WebsiteNavigation link) {
    showWebsiteEditorDialog<void>(
      context,
      builder: (ctx) => _NavigationFormDialog(
        brandSource: widget.brandSource,
        describe: _categoryIn,
        link: link,
        location: link.menuLocation,
        availableParents: link.menuLocation == MenuLocation.header
            ? _headerLinks
            : _footerLinks,
        onSave: (
          updatedLink, {
          List<cat_models.Category>? subcategories,
          required bool subcategoriesOnly,
        }) async {
          final service = context.read<WebsiteService>();
          await service.updateNavigation(updatedLink);

          if (subcategories != null && subcategories.isNotEmpty) {
            // After the ones it has.
            int orderIndex = link.children.length;
            for (final sub in subcategories) {
              final childLink = WebsiteNavigation(
                id: '',
                tenantId: updatedLink.tenantId,
                menuLocation: updatedLink.menuLocation,
                label: sub.name,
                linkType: NavLinkType.category,
                linkValue: WebsiteDestination.routeForCatalog(
                  categoryId: sub.id,
                  categorySlug: service.catalogPresentationRegistry
                      .forCategory(sub.id)
                      ?.slug,
                ),
                orderIndex: orderIndex++,
                isVisible: true,
                parentId: updatedLink.id,
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
                // Keep default showOnDesktop/Mobile as true
              );
              await service.createNavigation(childLink);
            }
          }

          _loadNavigation();
        },
      ),
    );
  }
}
