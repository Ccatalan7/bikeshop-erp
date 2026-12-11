import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../services/website_service.dart';
import '../widgets/website_admin_ui.dart';
import '../widgets/website_editor_look.dart';
import 'website_management_page.dart'
    show WebsiteHubPublication, readWebsiteHubPublication;

/// «Dominio», in the editor's settings: the address of the store, since when
/// it is as it is now, and whether customers can come in.
class WebsiteDomainPage extends StatefulWidget {
  const WebsiteDomainPage({
    super.key,
    required this.onPublished,
    this.readPublication = readWebsiteHubPublication,
  });

  /// Opens the store to customers, or closes it (which is asked first).
  final Future<void> Function(bool published) onPublished;

  /// Reads the live `release.json` of the store; a seam for tests.
  final Future<WebsiteHubPublication> Function(String storeUrl) readPublication;

  @override
  State<WebsiteDomainPage> createState() => _WebsiteDomainPageState();
}

class _WebsiteDomainPageState extends State<WebsiteDomainPage> {
  WebsiteHubPublication? _publication;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_read()));
  }

  Future<void> _read() async {
    final service = context.read<WebsiteService>();
    final publication = await widget.readPublication(
      service.getSetting('store_url', ''),
    );
    if (mounted) setState(() => _publication = publication);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    final service = context.watch<WebsiteService>();
    final open = service.getSetting('site_published', 'true') == 'true';
    final address = service.getSetting('store_url', '').trim();
    final host = Uri.tryParse(address)?.host ?? '';
    final built = _publication?.builtAt;
    return WebsiteAdminShell(
      embedded: true,
      title: 'Dominio',
      column: WebsiteAdminBody.column,
      child: WebsiteAdminBody(
        maxWidth: WebsiteAdminBody.column,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WebsiteAdminSection(
              title: 'Dirección',
              first: true,
              child: Wrap(
                spacing: 18,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SelectableText(
                    host.isEmpty ? 'Sin definir' : host,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.2,
                    ),
                  ),
                  if (host.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: () => launchUrl(
                            Uri.parse(address),
                            mode: LaunchMode.externalApplication,
                          ),
                          child: const Text('Abrir'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () async {
                            final say = ScaffoldMessenger.maybeOf(context);
                            await Clipboard.setData(
                              ClipboardData(text: address),
                            );
                            say?.showSnackBar(
                              const SnackBar(
                                content: Text('Dirección copiada'),
                              ),
                            );
                          },
                          child: const Text('Copiar'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            WebsiteAdminSection(
              title: 'Estado',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: open
                              ? roles?.success.accent ?? colors.primary
                              : roles?.warning.accent ?? colors.tertiary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        open ? 'Abierta al público' : 'Cerrada al público',
                        style: WebsiteEditorLook.value(context)
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  if (built != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Última publicación  '
                      '${DateFormat('d MMM, HH:mm', 'es').format(shopTime(built))}',
                      style: WebsiteEditorLook.label(context),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (open)
                    OutlinedButton(
                      onPressed: () => unawaited(widget.onPublished(false)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.error,
                      ),
                      child: const Text('Cerrar la tienda'),
                    )
                  else
                    FilledButton(
                      onPressed: () => unawaited(widget.onPublished(true)),
                      child: const Text('Abrir la tienda'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
