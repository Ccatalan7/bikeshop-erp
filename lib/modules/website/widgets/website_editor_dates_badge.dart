import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import 'website_editor_host_theme.dart';

/// The editor's mark on something the site leaves out by its dates (R-42,
/// 2026-12-09): «No se ve · terminó mar 8 dic, 23:59» over a block or a
/// slide of the canvas, as the HTML view marks it. Editor chrome: it wears
/// the ERP's warning tone, never the site's brand.
class WebsiteEditorDatesBadge extends StatelessWidget {
  const WebsiteEditorDatesBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final host = WebsiteEditorHostTheme.maybeOf(context);
    final theme = host?.theme ?? Theme.of(context);
    final tone =
        (host?.roles ?? theme.extension<VinabikeThemeRoles>())?.warning;
    final background = tone?.accent ?? theme.colorScheme.tertiary;
    final ink = tone?.onAccent ?? theme.colorScheme.onTertiary;
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.schedule_rounded, size: 14, color: ink),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
