import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_menu_brands.dart';
import 'package:vinabike_public_core/modules/website/models/website_menu_icons.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_models.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_texts.dart';
import 'package:vinabike_public_core/public_store/models/header_menu_help.dart';

import 'material_icons.dart';
import 'mega_menu_view.dart';
import 'shared_files.dart';
import 'storefront_shell.dart';

/// The phone's menu: a drawer from the right (`.menu-sheet`), the search
/// first, then the menu projected for phones (`StorefrontShell.menuFor`). An
/// item with children opens its own level over it, with «‹ …» back: every
/// level is a pane of the drawer, never inside the list that scrolls (Chrome
/// paints a fixed panel inside a scroller under it).
///
/// The drawer's first pane is the page's: it marks the row of the page
/// being shown. The levels are the same on every page of the site and
/// travel in a file of their own ([levelsFile]), which the store's script
/// asks for once the page has loaded where the drawer can open, and the
/// browser keeps a year. Until 2026-12-06 every page carried them: 56 KB
/// (6 KB compressed) on vinabike.cl, after the wide menu that has the same
/// links, for a drawer most visits never open.
class PhoneMenu {
  PhoneMenu(this.shell, {required String storeUrl, this.path}) {
    for (final item in shell.menuFor(
      MenuLocation.header,
      mobile: true,
      storeUrl: storeUrl,
    )) {
      final row = _item(
        item,
        backLabel: 'Menú',
        backId: 'pm-root',
        top: true,
        iconSlot: false,
      );
      if (row != null) rows.add(row);
    }
  }

  final StorefrontShell shell;

  /// The path of the page being drawn, whose row of the first pane is
  /// marked; `null` for the levels' file, which serves every page.
  final String? path;

  /// The first pane's rows.
  final rows = <Component>[];

  /// The panes the rows open, a level always before the levels it opens so
  /// it paints under them.
  final levels = <Component>[];

  /// The drawer. [levels] goes in a file of its own when given
  /// ([levelsFile]), linked as `data-levels`; without it the panes are
  /// written after the first, as the editor's draft has them.
  Component sheet({required HeaderMenuHelp help, SharedFile? levelsFile}) =>
      div(
        classes: 'menu-sheet',
        attributes: {
          'aria-label': 'Menú',
          if (levelsFile != null) 'data-levels': levelsFile.path,
        },
        [
          div(classes: 'pm-pane', id: 'pm-root', [
            div(classes: 'pm-top', [
              span(classes: 'pm-title', [.text('Menú')]),
              _close(),
            ]),
            div(classes: 'pm-scroll', [
              a(
                classes: 'pm-search',
                href: '/productos#buscar',
                attributes: {'data-search-open': '', 'aria-haspopup': 'dialog'},
                [
                  RawText(materialIcon(mdSearch, size: 20)),
                  span([.text('Buscar: cámara 29, pastillas, cassette…')]),
                ],
              ),
              nav(attributes: {'aria-label': 'Menú del teléfono'}, rows),
              div(classes: 'pm-foot', [
                a(classes: 'pm-btn sheet-login', href: '/cuenta/login', [
                  RawText(materialIcon(mdPersonOutline, size: 20)),
                  span([
                    .text(
                      shell.setting(
                        'header_login_label',
                        websiteSiteTexts['header_login_label']!,
                      ),
                    ),
                  ]),
                ]),
                a(
                  classes: 'pm-btn sheet-account',
                  href: '/cuenta',
                  attributes: {'hidden': ''},
                  [
                    RawText(materialIcon(mdPersonRounded, size: 20)),
                    span([.text('Mi cuenta')]),
                  ],
                ),
                button(
                  classes: 'sheet-out sheet-account',
                  attributes: {
                    'type': 'button',
                    'data-act': 'sign-out',
                    'hidden': '',
                  },
                  [
                    RawText(materialIcon(mdLogoutRounded, size: 20)),
                    span([.text('Cerrar sesión')]),
                  ],
                ),
                if (help.show)
                  a(
                    classes: 'pm-help',
                    href: help.href,
                    attributes: {
                      if (help.external) 'rel': 'noopener',
                      if (help.external) 'target': '_blank',
                    },
                    [
                      RawText(materialIcon(mdChatBubbleOutline, size: 22)),
                      span([
                        .text('${help.title} '),
                        strong([.text(help.action)]),
                      ]),
                    ],
                  ),
              ]),
            ]),
          ]),
          if (levelsFile == null) ...levels,
        ],
      );

  /// [levels] as the file every page of the site links: named after its
  /// content like the site's stylesheets, so the same menu is the same file
  /// on every page and every server, and an edited menu is a new name.
  Future<SharedFile> levelsFile() async {
    final rendered = await renderComponent(
      Component.fragment(levels),
      standalone: true,
    );
    return phoneMenuLevelsFile(utf8.decode(rendered.body));
  }

  /// The drawer's close, a label of the checkbox that opens it.
  static Component _close() => Component.element(
    tag: 'label',
    classes: 'pm-x',
    attributes: {'for': 'menu-toggle', 'title': 'Cerrar el menú'},
    children: [RawText(materialIcon(mdClose, size: 24))],
  );

  /// One row over the projected menu: a leaf links; an item with children
  /// opens its level (added to [levels]), with «Ver todo …» first when it
  /// leads somewhere. The first level is written in the heading font, in
  /// capitals; the rows below carry their icon («Navegación»), and every row
  /// of a level keeps the icon's place when any of them has one.
  Component? _item(
    WebsiteNavigation item, {
    required String backLabel,
    required String backId,
    required bool top,
    required bool iconSlot,
  }) {
    final href = shell.hrefFor(item);
    final icon = WebsiteMenuIcons.of(item.icon);
    final lead = [
      if (iconSlot)
        span(classes: 'ic', [if (icon != null) RawText(icon.svg(size: 22))]),
    ];
    final classes = top ? 'pm-row top' : 'pm-row';
    if (item.children.isEmpty) {
      if (href == null) return null;
      return a(
        classes: classes,
        href: href,
        // Only the first pane is the page's own; the script marks a
        // level's row when the levels arrive.
        attributes: {if (top && _current(href)) 'aria-current': 'page'},
        [
          ...lead,
          span([.text(item.label)]),
        ],
      );
    }
    final id = 'pm-${item.id.isEmpty ? item.label.hashCode.abs() : item.id}';
    final children = item.children;
    final childIcons = children.any(
      (child) => WebsiteMenuIcons.of(child.icon) != null,
    );
    // Reserve the level's place before its children add theirs, so a level
    // comes before the levels it opens and paints under them.
    final slot = levels.length;
    levels.add(const Component.fragment([]));
    // A level of brands shows their logos in a grid (2026-11-21), as the
    // desktop's wide menu does.
    final brands = websiteMenuShowsBrands(children);
    final rows = [
      if (brands)
        div(classes: 'pm-brands', [
          for (final child in children)
            if (shell.hrefFor(child) case final childHref?)
              _brand(child, childHref),
        ])
      else
        for (final child in children)
          ?_item(
            child,
            backLabel: item.label,
            backId: id,
            top: false,
            iconSlot: childIcons,
          ),
    ];
    levels[slot] = div(classes: 'pm-pane pm-level', id: id, [
      div(classes: 'pm-top', [
        a(
          classes: 'pm-back',
          href: '#$backId',
          attributes: {'data-pm-back': ''},
          [
            RawText(materialIcon(mdChevronLeft, size: 22)),
            span([.text(backLabel)]),
          ],
        ),
        _close(),
      ]),
      div(classes: 'pm-scroll', [
        p(classes: 'pm-h', [.text(item.label)]),
        if (href != null)
          a(classes: 'pm-row sheet-all', href: href, [
            span([.text('Ver todo ${item.label}')]),
          ]),
        ...rows,
      ]),
    ]);
    return a(
      classes: classes,
      // The script opens the level. Without it there are no levels, and a
      // first-level row leads to its own page when it has one.
      href: top && href != null ? href : '#$id',
      attributes: {'data-pm-open': id, 'aria-haspopup': 'true'},
      [
        ...lead,
        span([.text(item.label)]),
        RawText(materialIcon(mdChevronRight, size: 20, classes: 'go')),
      ],
    );
  }

  /// A brand of a level: its badge (`menuBrandBadge`, the wide menu's)
  /// beside its name.
  Component _brand(WebsiteNavigation item, String href) {
    final logo = shell.menuBrands[websiteMenuBrandId(item) ?? '']?.logoUrl;
    return a(classes: 'pm-brand', href: href, [
      menuBrandBadge('pm-brand', item.label, logo),
      span(classes: 'pm-brand-name', [.text(item.label)]),
    ]);
  }

  /// Flutter marks an item only on its own page (`matchedLocation == href`),
  /// never a parent of it: `/productos` is not current on a category.
  bool _current(String href) => Uri.parse(href).path == path;
}
