part of '../public_store_layout.dart';

/// One line of the «Ajustes del sitio» index: a page of the hub, or an action
/// (the brand lives in the canvas's «Tema»; the versions are a dialog).
class _SiteSettingsEntry {
  const _SiteSettingsEntry.page(_EditorConfigHubTab this.tab, this.icon)
      : action = null,
        _label = null;

  const _SiteSettingsEntry.action(
    _SiteSettingsAction this.action,
    String label,
    this.icon,
  )   : tab = null,
        _label = label;

  final String? _label;
  final IconData icon;
  final _EditorConfigHubTab? tab;
  final _SiteSettingsAction? action;

  /// A page has here the name it has on it.
  String get label => _label ?? tab!.title;
}

enum _SiteSettingsAction { brand, versions }

class _SiteSettingsGroup {
  const _SiteSettingsGroup(this.label, this.entries);

  final String label;
  final List<_SiteSettingsEntry> entries;
}

/// What is the whole site's, grouped by what it is of.
const List<_SiteSettingsGroup> _siteSettingsIndex = [
  _SiteSettingsGroup('Tienda', [
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.siteSettings,
      Icons.storefront_outlined,
    ),
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.payments,
      Icons.payments_outlined,
    ),
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.domain,
      Icons.language_rounded,
    ),
  ]),
  _SiteSettingsGroup('Estructura', [
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.sitePages,
      Icons.article_outlined,
    ),
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.siteNavigation,
      Icons.menu_rounded,
    ),
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.siteDestinations,
      Icons.link_rounded,
    ),
  ]),
  _SiteSettingsGroup('Google', [
    _SiteSettingsEntry.page(_EditorConfigHubTab.seo, Icons.search_rounded),
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.integrations,
      Icons.extension_outlined,
    ),
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.reports,
      Icons.insights_rounded,
    ),
  ]),
  _SiteSettingsGroup('Ventas', [
    _SiteSettingsEntry.page(
      _EditorConfigHubTab.ecomOrders,
      Icons.shopping_bag_outlined,
    ),
  ]),
  _SiteSettingsGroup('Diseño', [
    _SiteSettingsEntry.action(
      _SiteSettingsAction.brand,
      'Colores y letras',
      Icons.palette_outlined,
    ),
    _SiteSettingsEntry.action(
      _SiteSettingsAction.versions,
      'Versiones guardadas',
      Icons.history_rounded,
    ),
  ]),
];

bool _isSiteSettingsTab(_EditorConfigHubTab tab) =>
    tab != _EditorConfigHubTab.ecomCatalog;

/// The index at the side of «Ajustes del sitio» (a strip on top when narrow).
class _SiteSettingsIndexView extends StatelessWidget {
  const _SiteSettingsIndexView({
    required this.selected,
    required this.onSelect,
    required this.vertical,
    required this.brandOnCanvas,
  });

  final _EditorConfigHubTab selected;
  final ValueChanged<_SiteSettingsEntry> onSelect;
  final bool vertical;

  /// Whether the canvas has the pane whose «Tema» edits the brand. A compact
  /// host has none, so the entry would lead nowhere and is left out.
  final bool brandOnCanvas;

  static const double _width = 232;

  Iterable<_SiteSettingsEntry> _entries(_SiteSettingsGroup group) =>
      group.entries.where(
        (entry) => brandOnCanvas || entry.action != _SiteSettingsAction.brand,
      );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (!vertical) {
      return Container(
        height: 56,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: ListView(
          key: const ValueKey('site-settings-index'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          children: [
            for (final group in _siteSettingsIndex)
              for (final entry in _entries(group))
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Center(
                    child: WebsiteEditorChip(
                      key: ValueKey('site-settings-${entry.label}'),
                      label: entry.label,
                      selected: entry.tab == selected,
                      onTap: () => onSelect(entry),
                    ),
                  ),
                ),
          ],
        ),
      );
    }
    return Container(
      width: _width,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: colors.outlineVariant)),
      ),
      child: ListView(
        key: const ValueKey('site-settings-index'),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
        children: [
          for (final group in _siteSettingsIndex) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
              child: Text(
                group.label,
                style: WebsiteEditorLook.label(context).copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final entry in _entries(group))
              WebsiteEditorRow(
                key: ValueKey('site-settings-${entry.label}'),
                title: entry.label,
                selected: entry.tab == selected,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    entry.icon,
                    size: 17,
                    color: entry.tab == selected
                        ? colors.onSurface
                        : colors.onSurfaceVariant,
                  ),
                ),
                mark: entry.tab == null
                    ? Icon(
                        Icons.north_east_rounded,
                        size: 13,
                        color: colors.onSurfaceVariant,
                      )
                    : null,
                onTap: () => onSelect(entry),
              ),
          ],
        ],
      ),
    );
  }
}
