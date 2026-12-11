import 'package:flutter/material.dart';

import '../../../shared/themes/app_theme.dart';
import '../../../shared/themes/appearance_preset.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../theme/website_resolved_theme.dart';

/// The ERP's own appearance, carried across the storefront theme boundary.
///
/// **The boundary this exists to hold.** Inside the editor the tree crosses one
/// deliberate line: everything below `Theme(data: websiteTheme)` renders the
/// tenant's *authored* site, and must, because that is what the operator is
/// judging. But the operator's own chrome — selection rings, badges, docks,
/// sheets, toolbars — is not part of the site. Reading `Theme.of` below that
/// line dressed the editor's tools in the customer's brand, made them change
/// when the tenant changed their palette, and could put a light selection ring
/// on a light site in a dark ERP.
///
/// The shell publishes the host appearance above the storefront and any chrome
/// mounted underneath restores it explicitly. It is not a copy of the theme:
/// it is the one the app already resolved, passed through.
class WebsiteEditorHostTheme extends InheritedWidget {
  const WebsiteEditorHostTheme({
    super.key,
    required this.theme,
    required this.roles,
    required super.child,
  });

  /// The ERP `ThemeData` in force above the storefront.
  final ThemeData theme;

  /// The ERP semantic roles in force above the storefront, when it publishes
  /// them. Null only for a build that ships no role extension at all.
  final VinabikeThemeRoles? roles;

  static WebsiteEditorHostTheme? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WebsiteEditorHostTheme>();

  /// Publishes whatever appearance is in force at [context].
  ///
  /// Called ABOVE the storefront's own `Theme`, so what it captures is the ERP.
  static Widget capture({
    required BuildContext context,
    required Widget child,
  }) {
    final theme = Theme.of(context);
    return WebsiteEditorHostTheme(
      theme: theme,
      roles: theme.extension<VinabikeThemeRoles>(),
      child: child,
    );
  }

  @override
  bool updateShouldNotify(WebsiteEditorHostTheme oldWidget) =>
      theme != oldWidget.theme || roles != oldWidget.roles;
}

/// The editor's own accent: selection rings, handles, active switches, tabs.
///
/// It is the ERP preset's primary where the control sits. Below the
/// storefront `Theme` (the one carrying [WebsiteResolvedTheme]) that is the
/// published host theme, so a tool never wears the tenant's brand; anywhere
/// else — the graphite inspector, dialogs, pickers — it is the ambient theme,
/// which already resolved the preset for that surface's brightness.
///
/// Never a literal. The first editor hardcoded Odoo's teal (`0xFF00A09D`) in
/// 159 places and it kept surfacing in every tool; the owner called it «color
/// moco» (2026-09-26). `test/unit/banned_site_colors_test.dart` keeps it out.
Color websiteEditorAccent(BuildContext context) {
  final theme = Theme.of(context);
  final belowStorefront = theme.extension<WebsiteResolvedTheme>() != null;
  final host = belowStorefront ? WebsiteEditorHostTheme.maybeOf(context) : null;
  return (host?.theme ?? theme).colorScheme.primary;
}

/// The editor's own appearance: its bar, its rail and its inspector, one
/// instrument around the page being edited.
///
/// The editor is an authoring tool, not the storefront it shows and not
/// ordinary ERP chrome, so the whole of it crosses this boundary together:
/// title, tabs, controls and footer. It wears the ERP's visual language
/// ([AppearancePresets.language]) in its dark surfaces on every host
/// brightness and palette: the page is the bright thing on the screen.
abstract final class WebsiteEditorInspectorTheme {
  /// The panels themselves.
  static const Color canvas = Color(0xFF14171C);

  /// The fields, tiles and tracks on them.
  static const Color raised = Color(0xFF1C2027);

  /// What is chosen.
  static const Color selection = Color(0xFF262B33);

  static final ThemeData _theme = _resolve();

  /// The editor's theme, whatever the ERP's current brightness and palette.
  static ThemeData resolveFrom(BuildContext context) => _theme;

  static ThemeData _resolve() {
    final dark = AppTheme.resolve(
      preset: AppearancePresets.language,
      brightness: Brightness.dark,
    );
    final roles = dark.extension<VinabikeThemeRoles>();
    final extensions = List<ThemeExtension<dynamic>>.of(
      dark.extensions.values,
    )..removeWhere((extension) => extension is VinabikeThemeRoles);
    if (roles != null) {
      extensions.add(
        roles.copyWith(
          selectionContainer: selection,
          onSelectionContainer: dark.colorScheme.onSurface,
        ),
      );
    }
    return dark.copyWith(
      extensions: extensions,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      cardColor: raised,
    );
  }
}
