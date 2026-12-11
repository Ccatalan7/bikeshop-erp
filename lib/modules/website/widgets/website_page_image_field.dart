import 'package:flutter/material.dart';

import 'website_editor_look.dart';

/// A page's own photo (`website_pages.og_image_url`). A shared link shows it
/// and, on a guide, so do its rows in /guias and in «Sigue leyendo» (the HTML
/// store, 2026-11-17). The page window picks it with the site's image picker,
/// as every image of the editor is chosen, and removes it with «Quitar».
class WebsitePageImageField extends StatelessWidget {
  const WebsitePageImageField({
    super.key,
    required this.url,
    required this.isGuide,
    required this.onPick,
    required this.onClear,
  });

  final String url;
  final bool isGuide;

  /// Null while the page saves.
  final VoidCallback? onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasImage = url.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isGuide ? 'Foto · Guías y enlaces' : 'Foto · Enlaces compartidos',
          style: WebsiteEditorLook.label(context),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Container(
              key: const ValueKey('website_page_image_preview'),
              width: 112,
              height: 64,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasImage
                  ? Image.network(
                      url,
                      fit: BoxFit.cover,
                      semanticLabel: 'Foto de la página',
                      errorBuilder: (_, __, ___) => Icon(
                        Icons.broken_image_outlined,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextButtonTheme(
                data: TextButtonThemeData(
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onSurface,
                  ),
                ),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      key: const ValueKey('website_page_image_pick'),
                      onPressed: onPick,
                      child: Text(hasImage ? 'Cambiar' : 'Elegir foto'),
                    ),
                    if (hasImage)
                      TextButton(
                        key: const ValueKey('website_page_image_clear'),
                        onPressed: onClear,
                        child: const Text('Quitar'),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
