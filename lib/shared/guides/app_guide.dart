import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/tenant_service.dart';
import '../services/workspace_manager.dart';
import '../utils/responsive_viewport.dart';

/// Las guías del ERP: una página con las pantallas de verdad que explica cómo
/// se hace algo, y que se abre desde el lugar donde se hace.
///
/// Cada una tiene su carpeta en `docs/guides/`, con lo que dice, sus pantallas
/// y las pruebas que no la dejan quedar atrás cuando la app cambia: cómo se
/// agrega o se corrige está en `docs/guides/README.md`.
enum AppGuide {
  /// «Del mesón al celular»: cómo se recibe una bici.
  bikeIntake(
    code: 'bike_intake',
    folder: 'del-meson-al-celular',
    label: 'Guía de ingreso',
  );

  const AppGuide({
    required this.code,
    required this.folder,
    required this.label,
  });

  final String code;
  final String folder;
  final String label;

  /// Dónde está el enlace, en `company_settings`. Sin él no hay botón: una
  /// guía se abre, se cambia o se esconde sin publicar la app.
  String get settingKey => 'guide_$code';
}

/// Los enlaces de las guías del taller. Uno para toda la app.
class AppGuideService extends ChangeNotifier {
  AppGuideService._();

  static final AppGuideService shared = AppGuideService._();

  Map<AppGuide, Uri> _links = const {};
  String? _tenantId;
  Future<void>? _loading;

  Uri? link(AppGuide guide) =>
      _tenantId == TenantService().currentTenantId ? _links[guide] : null;

  static Map<AppGuide, Uri> linksFromRows(Iterable<Map<String, dynamic>> rows) {
    final values = {for (final row in rows) row['key']: row['value']};
    final links = <AppGuide, Uri>{};
    for (final guide in AppGuide.values) {
      final link = Uri.tryParse('${values[guide.settingKey] ?? ''}'.trim());
      if (link != null && link.isScheme('https') && link.host.isNotEmpty) {
        links[guide] = link;
      }
    }
    return links;
  }

  /// Una lectura por taller para todas. Sin red queda lo que ya se sabía.
  Future<void> load() => _loading ??= _read().whenComplete(() {
        _loading = null;
      });

  Future<void> _read() async {
    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null) return;
      final rows = await Supabase.instance.client
          .from('company_settings')
          .select('key,value')
          .eq('tenant_id', tenantId)
          .inFilter(
              'key', [for (final guide in AppGuide.values) guide.settingKey]);
      if (tenantId != TenantService().currentTenantId) return;
      final links = linksFromRows(rows);
      if (tenantId == _tenantId && mapEquals(links, _links)) return;
      _tenantId = tenantId;
      _links = links;
      notifyListeners();
    } catch (error) {
      debugPrint('guide links read failed: $error');
    }
  }

  @visibleForTesting
  void debugSet(Map<AppGuide, Uri> links) {
    _tenantId = TenantService().currentTenantId;
    _links = links;
    notifyListeners();
  }
}

/// Abre la guía dentro del ERP (dueño, 2026-12-23): en el computador, en una
/// pestaña al lado de lo que se está haciendo, o vuelve a la que ya estaba; en
/// el teléfono, que no tiene barra de pestañas, encima y con «Volver». Sólo el
/// ERP en la web, que no trae navegador propio, usa el del equipo.
void openAppGuide(BuildContext context, AppGuide guide) =>
    _guideOpener(context, guide)();

/// Lo que hace falta para abrirla se lee antes: quien la pide desde una hoja
/// la cierra primero, y con ella se va su contexto.
VoidCallback _guideOpener(BuildContext context, AppGuide guide) {
  final link = AppGuideService.shared.link(guide);
  if (link == null) return () {};
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String problem) =>
      messenger?.showSnackBar(SnackBar(content: Text(problem)));

  if (kIsWeb) {
    return () async {
      var opened = false;
      try {
        opened = await launchUrl(link, mode: LaunchMode.externalApplication);
      } catch (error) {
        debugPrint('guide did not open: $error');
      }
      if (!opened) say('No se pudo abrir «${guide.label}»');
    };
  }

  if (ResponsiveViewport.usesCompactShell(context)) {
    final router = GoRouter.of(context);
    return () => router
        .push(buildBrowserWorkspaceRoute(url: '$link', title: guide.label));
  }

  final tabs = context.read<WorkspaceManager>();
  return () {
    final already = tabs.workspaces.where((tab) {
      final page = tab.isBrowserWorkspace
          ? Uri.tryParse(tab.browserUrl ??
              Uri.parse(tab.initialRoute).queryParameters['url'] ??
              '')
          : null;
      return page?.host == link.host && page?.path == link.path;
    }).firstOrNull;
    if (already != null) {
      tabs.switchToWorkspaceById(already.id);
    } else if (tabs.openBrowserWorkspace('$link',
            title: guide.label, keepTitle: true) ==
        null) {
      say('Cierra una pestaña para abrir «${guide.label}»');
    }
  };
}

/// El acceso a una guía, callado y con su nombre a la vista, al lado de lo que
/// explica. Sin enlace no ocupa lugar.
class AppGuideButton extends StatefulWidget {
  const AppGuideButton(
    this.guide, {
    super.key,
    this.margin = EdgeInsets.zero,
    this.compact = false,
  });

  final AppGuide guide;
  final EdgeInsets margin;

  /// Sólo el ícono, donde el nombre no cabe.
  final bool compact;

  @override
  State<AppGuideButton> createState() => _AppGuideButtonState();
}

class _AppGuideButtonState extends State<AppGuideButton> {
  @override
  void initState() {
    super.initState();
    AppGuideService.shared.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppGuideService.shared,
        builder: (context, _) {
          if (AppGuideService.shared.link(widget.guide) == null) {
            return const SizedBox.shrink();
          }
          final scheme = Theme.of(context).colorScheme;
          if (widget.compact) {
            return Padding(
              padding: widget.margin,
              child: IconButton(
                key: ValueKey('guide-${widget.guide.code}'),
                tooltip: widget.guide.label,
                onPressed: () => openAppGuide(context, widget.guide),
                icon: const Icon(Icons.help_outline_rounded, size: 20),
              ),
            );
          }
          return Padding(
            padding: widget.margin,
            child: TextButton.icon(
              key: ValueKey('guide-${widget.guide.code}'),
              onPressed: () => openAppGuide(context, widget.guide),
              icon: const Icon(Icons.help_outline_rounded, size: 20),
              label: Text(widget.guide.label),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          );
        },
      );
}

/// La misma guía como una línea de una lista o de una hoja del teléfono.
/// [onOpen] cierra la hoja antes de pasar a la guía.
class AppGuideTile extends StatelessWidget {
  const AppGuideTile(this.guide, {super.key, this.onOpen});

  final AppGuide guide;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppGuideService.shared,
        builder: (context, _) => AppGuideService.shared.link(guide) == null
            ? const SizedBox.shrink()
            : ListTile(
                key: ValueKey('guide-tile-${guide.code}'),
                title: Text(guide.label),
                onTap: () {
                  final open = _guideOpener(context, guide);
                  onOpen?.call();
                  open();
                },
              ),
      );
}
