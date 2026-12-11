import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_anchor.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';

import '../models/website_catalog_query.dart';
import '../models/website_destination.dart';
import '../providers/website_edit_mode_provider.dart';
import 'responsive_field_shell.dart' show ResponsiveFieldHelp;
import 'website_link_picker.dart';
import 'website_media_picker.dart';
import 'website_workspace_scope.dart';

export 'website_link_picker.dart'
    show
        WebsiteLinkCategoryLoader,
        WebsiteLinkCategoryOptionData,
        WebsiteLinkKind;

/// A link as a field of the editor: what it leads to, and the editor's links
/// ([showWebsiteLinkPicker]) when it is touched.
class WebsiteLinkValueEditor extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  final String? helpText;

  /// What it may lead to; anything, when not said.
  final Set<WebsiteLinkKind>? kinds;

  /// Whether it can be taken out.
  final bool removable;

  /// Whether it shows on every page (the menu's, the footer's), where a
  /// section needs its page.
  final bool sitewide;

  /// What an address leads to, said by whoever knows the names of what it
  /// names by its id; null for one it does not know.
  final String? Function(String href)? describe;

  @visibleForTesting
  final WebsiteLinkCategoryLoader? categoryLoader;

  const WebsiteLinkValueEditor({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.helpText,
    this.kinds,
    this.removable = false,
    this.sitewide = false,
    this.describe,
    this.categoryLoader,
    this.asyncBinding,
  });

  /// Canonical authority for the exact destination field that opened the
  /// configurator.
  final WebsiteAsyncFieldBinding? asyncBinding;

  /// Opens the editor's links ([showWebsiteLinkPicker]) and answers the href
  /// chosen, or null when none was: the one way to choose a link from any
  /// surface (the panel, the page itself, its toolbars).
  static Future<String?> pickLink({
    required BuildContext context,
    required String initialValue,
    bool removable = false,
    bool sitewide = false,
  }) async {
    final workspace = WebsiteWorkspaceScope.maybeOf(context);
    final choice = await showWebsiteLinkPicker(
      context: context,
      value: initialValue,
      removable: removable,
      sitewide: sitewide,
    );
    if (choice?.openPanel case final panel? when workspace != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        workspace.open(panel);
      });
    }
    return choice?.href;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty) ...[
          Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (helpText?.trim() case final help? when help.isNotEmpty)
                ResponsiveFieldHelp(help),
            ],
          ),
          const SizedBox(height: 6),
        ],
        _buildTrigger(context),
      ],
    );
  }

  Widget _buildTrigger(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.onSurface.withValues(alpha: .06),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => _openConfigDialog(context),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                _icon(value),
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  describe?.call(value) ?? summarize(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.onSurface),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openConfigDialog(BuildContext context) async {
    final initialValue = value;
    final openingCallback = onChanged;
    final openingBinding = asyncBinding;
    final arm = openingBinding?.capture();
    if (openingBinding != null && arm == null) return;
    final result = await showWebsiteLinkPicker(
      context: context,
      value: initialValue,
      kinds: kinds,
      removable: removable,
      sitewide: sitewide,
      categoryLoader: categoryLoader,
    );

    if (!context.mounted) return;
    final currentWidget = context.widget;
    if (currentWidget is! WebsiteLinkValueEditor) return;
    if (currentWidget.value != initialValue ||
        !setEquals(currentWidget.kinds, kinds)) {
      if (arm != null) {
        currentWidget.asyncBinding?.commit(
          arm,
          () => WebsiteInlineMutationResult.rejected,
        );
      }
      return;
    }
    if (result == null) {
      if (arm != null) {
        currentWidget.asyncBinding?.commit(
          arm,
          () => WebsiteInlineMutationResult.unchanged,
        );
      }
      return;
    }

    final newValue = result.href;
    var accepted = false;
    if (arm != null) {
      final liveBinding = currentWidget.asyncBinding;
      if (liveBinding == null) return;
      accepted = liveBinding.commit(arm, () {
        if (newValue == initialValue) {
          return WebsiteInlineMutationResult.unchanged;
        }
        currentWidget.onChanged(newValue);
        return WebsiteInlineMutationResult.committed;
      }).accepted;
    } else {
      if (!identical(currentWidget.onChanged, openingCallback)) return;
      if (newValue != initialValue) currentWidget.onChanged(newValue);
      accepted = true;
    }

    if (!accepted) return;
    final panel = result.openPanel;
    if (panel != null) {
      // The handoff is part of the same accepted intent. Resolve the workspace
      // live only after the field owner admitted the result.
      WebsiteWorkspaceScope.maybeOf(context)?.open(panel);
    }
  }

  /// What [href] leads to, in a few words («Categoría: Neumáticos»): how
  /// the editor names a destination wherever it shows one, the page's
  /// button card included.
  static String summarize(String href) {
    final destination = WebsiteDestination.parse(href);
    final uri = Uri.tryParse(destination.href);
    final filters = uri == null ? null : WebsiteCatalogQuery.tryParse(uri);
    final words = filters?.searchQuery ?? '';
    final own = _storePages[uri?.path ?? ''];
    switch (WebsiteLinkKind.of(href)) {
      case WebsiteLinkKind.address:
        final address = destination.href;
        return address
            .replaceFirst(RegExp(r'^(https?://(www\.)?|tel:|mailto:)'), '')
            .replaceFirst(RegExp(r'/$'), '');
      case WebsiteLinkKind.section:
        final name = uri?.fragment ?? destination.reference ?? destination.href;
        if (name == WebsiteSectionAnchor.top) return 'Inicio de la página';
        return own == null || uri!.path.isEmpty
            ? 'Una sección de la página'
            : 'Una sección de $own';
      case WebsiteLinkKind.search:
        final what = switch (filters?.productType) {
          WebsiteCatalogProductTypeFilter.service => 'Servicios',
          WebsiteCatalogProductTypeFilter.product => 'Productos',
          null => 'Catálogo',
        };
        return [
          what,
          if (destination.kind == WebsiteDestinationKind.category)
            _named('', destination.reference),
          if (words.isNotEmpty) '«$words»',
        ].where((part) => part.isNotEmpty).join(' · ');
      case WebsiteLinkKind.category:
        return [
          _named('Categoría', destination.reference),
          if (filters?.categoryScope == WebsiteCatalogCategoryScope.direct)
            'sin subcategorías',
        ].join(' · ');
      case WebsiteLinkKind.product:
        // «/productos/<nombre>/<SKU>» says its name before its SKU.
        final path = WebsiteDestination.pathSegments(uri?.path ?? '');
        return _named('Producto', path.length > 1 ? path[1] : null);
      case WebsiteLinkKind.page:
        if (destination.kind == WebsiteDestinationKind.none) {
          return 'Sin enlace';
        }
        if (own != null) return own;
        final path = uri?.path ?? destination.href;
        return _named(
          path.startsWith('$websiteGuidesIndexPath/') ? 'Guía' : 'Página',
          WebsiteDestination.pathSegments(path).lastOrNull,
        );
    }
  }

  static const Map<String, String> _storePages = <String, String>{
    ...WebsiteDestination.systemRoutes,
    websiteGuidesIndexPath: 'Guías',
  };

  static final RegExp _uuid = RegExp(
    r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// «[kind]: Mazas traseras», from the name it has in its address; only
  /// its kind for one that has no name there.
  static String _named(String kind, String? reference) {
    final name = (reference ?? '').trim();
    if (name.isEmpty || _uuid.hasMatch(name)) return kind;
    final words = name.replaceAll(RegExp('[-_]+'), ' ').trim();
    final said =
        words.isEmpty ? name : '${words[0].toUpperCase()}${words.substring(1)}';
    return kind.isEmpty ? said : '$kind: $said';
  }

  static IconData _icon(String href) =>
      WebsiteDestination.parse(href).kind == WebsiteDestinationKind.none
          ? Icons.link_off_rounded
          : WebsiteLinkKind.of(href).icon;
}
