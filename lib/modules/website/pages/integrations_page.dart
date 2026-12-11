import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/config/supabase_config.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../providers/website_edit_mode_provider.dart';
import '../services/google_business_service.dart';
import '../services/website_service.dart';
import '../widgets/website_admin_ui.dart';
import '../widgets/website_editor_dialog.dart';
import '../widgets/website_editor_look.dart';

/// «Integraciones»: what the site is connected to, and how each one is.
class IntegrationsPage extends StatefulWidget {
  final bool embedded;

  const IntegrationsPage({super.key, this.embedded = false});

  @override
  State<IntegrationsPage> createState() => _IntegrationsPageState();
}

class _IntegrationsPageState extends State<IntegrationsPage> {
  bool _attemptedProviderTokenEnsure = false;

  // Google Business Profile
  late final WebsiteService _websiteService;

  @override
  void initState() {
    super.initState();
    _websiteService = WebsiteService();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _websiteService.loadSettings();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _websiteService.dispose();
    super.dispose();
  }

  String _setting(String key) => _websiteService.getSetting(key, '').trim();

  /// Where Merchant reads the products of this store.
  String? get _feedUrl {
    final host = Uri.tryParse(_setting('store_url'))?.host ?? '';
    return host.isEmpty
        ? null
        : '${SupabaseConfig.url}/functions/v1/google-merchant-feed'
            '?domain=$host';
  }

  @override
  Widget build(BuildContext context) {
    final googleBusinessService = context.watch<GoogleBusinessService>();

    // After returning from OAuth, some browsers will have the new session
    // persisted but not yet surfaced to the running app state. A one-time
    // refresh here avoids the need for a manual hard refresh.
    if (!_attemptedProviderTokenEnsure &&
        googleBusinessService.isLinked &&
        !googleBusinessService.hasProviderToken) {
      _attemptedProviderTokenEnsure = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        googleBusinessService.ensureProviderToken(
            timeout: const Duration(seconds: 3));
      });
    }

    return WebsiteAdminShell(
      embedded: widget.embedded,
      title: 'Integraciones',
      column: WebsiteAdminBody.column,
      child: WebsiteAdminBody(
        maxWidth: WebsiteAdminBody.column,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WebsiteAdminSection(
              title: 'Ficha de Google',
              first: true,
              child: _business(googleBusinessService),
            ),
            WebsiteAdminSection(title: 'Google Merchant', child: _merchant()),
            WebsiteAdminSection(title: 'Visitas', child: _audience()),
          ],
        ),
      ),
    );
  }

  Widget _business(GoogleBusinessService service) {
    final colors = Theme.of(context).colorScheme;
    final saved = _hasSavedGoogleBusinessData(_websiteService);
    final live = service.hasProviderToken;
    final connected = live || saved;
    final rating = _setting('google_reviews_rating').replaceAll('.', ',');
    final total = _setting('google_reviews_total');
    final synced = DateTime.tryParse(_setting('google_reviews_last_synced_at'));
    final wrong = _setting('google_reviews_auto_sync_status') == 'error';
    void connect() => service.connect(
          editorCapability:
              context.read<WebsiteEditModeProvider>().editorEntryLease,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fact('Estado', connected ? 'Conectada' : 'Sin conectar',
            good: connected),
        if (rating.isNotEmpty && total.isNotEmpty)
          _fact('Reseñas', '$rating de 5 · $total'),
        if (synced != null)
          _fact(
            'Reseñas al día',
            DateFormat('d MMM, HH:mm', 'es').format(shopTime(synced)),
            good: wrong ? false : null,
          ),
        if (service.error case final error?) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  error,
                  style: WebsiteEditorLook.value(context)
                      .copyWith(color: colors.error),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 17),
                tooltip: 'Cerrar',
                onPressed: service.clearError,
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!connected)
              FilledButton(
                onPressed: service.isLoading ? null : connect,
                child: Text(service.isLoading ? 'Conectando' : 'Conectar'),
              )
            else ...[
              OutlinedButton(
                onPressed: service.isLoading ? null : _syncBusinessData,
                child: const Text('Actualizar datos'),
              ),
              OutlinedButton(
                onPressed: service.isLoading ? null : _syncReviews,
                child: const Text('Actualizar reseñas'),
              ),
              TextButton(
                onPressed: service.isLoading ? null : connect,
                child: Text(live ? 'Volver a conectar' : 'Renovar acceso'),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _merchant() {
    final feed = _feedUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Lista de productos', style: WebsiteEditorLook.label(context)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.only(left: 12),
          constraints: const BoxConstraints(minHeight: 42),
          decoration: BoxDecoration(
            color: WebsiteEditorLook.field(context),
            borderRadius: BorderRadius.circular(WebsiteEditorLook.radius),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  feed ?? 'Falta la dirección de la tienda',
                  maxLines: 1,
                  style: WebsiteEditorLook.value(context),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, size: 17),
                tooltip: 'Copiar la dirección',
                onPressed: feed == null
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: feed));
                        _say('Dirección copiada');
                      },
              ),
              IconButton(
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                tooltip: 'Abrir la lista',
                onPressed:
                    feed == null ? null : () => launchUrl(Uri.parse(feed)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => launchUrl(
            Uri.parse('https://merchants.google.com'),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('Abrir Merchant'),
        ),
      ],
    );
  }

  Widget _audience() {
    final analytics = _setting('seo_ga_id');
    final pixel = _setting('seo_fb_pixel_id');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fact(
          'Google Analytics',
          analytics.isEmpty ? 'Sin definir' : analytics,
          good: analytics.isNotEmpty,
        ),
        _fact('Meta Pixel', pixel.isEmpty ? 'Sin definir' : pixel),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => launchUrl(
            Uri.parse('https://analytics.google.com'),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('Abrir Google Analytics'),
        ),
      ],
    );
  }

  /// One thing that is known of it; [good] says how it is, when it matters.
  Widget _fact(String name, String value, {bool? good}) {
    final colors = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              name,
              style: WebsiteEditorLook.label(context).copyWith(height: 1.5),
            ),
          ),
          const SizedBox(width: 12),
          if (good != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: good
                      ? roles?.success.accent ?? colors.primary
                      : roles?.warning.accent ?? colors.tertiary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
          Expanded(
            child: Text(
              value,
              style: WebsiteEditorLook.value(context)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  void _say(String words) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(words)));
  }

  Future<void> _syncBusinessData() async {
    try {
      final googleService = context.read<GoogleBusinessService>();
      final hasAccess = await _ensureGoogleApiAccess(googleService);
      if (!hasAccess) return;

      final locations = await googleService.fetchLocations();
      if (!mounted) return;

      if (locations.isEmpty) {
        _say('Google no tiene un local con esta cuenta');
        return;
      }

      final selected = locations.length == 1
          ? locations.single
          : await showWebsiteEditorDialog<GoogleLocation>(
              context,
              builder: (context) => WebsiteEditorDialog(
                title: 'Local',
                width: 420,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final local in locations)
                      WebsiteEditorRow(
                        title: local.title,
                        detail: local.addressLine,
                        onTap: () => Navigator.pop(context, local),
                      ),
                  ],
                ),
              ),
            );

      if (selected != null && mounted) {
        final settings = <String, String>{
          'business_name': selected.title,
          'business_google_location_id': selected.name,
        };
        if (selected.phone != null) {
          settings['business_phone'] = selected.phone!;
          settings['contact_phone'] = selected.phone!;
          settings['seo_phone'] = selected.phone!;
        }
        if (selected.addressLine != null) {
          settings['contact_address'] = selected.addressLine!;
        }
        if (selected.addressStreet != null) {
          settings['seo_address_street'] = selected.addressStreet!;
        }
        if (selected.addressCity != null) {
          settings['seo_address_city'] = selected.addressCity!;
        }
        if (selected.addressRegion != null) {
          settings['seo_address_region'] = selected.addressRegion!;
        }
        if (selected.addressPostalCode != null) {
          settings['seo_address_postal'] = selected.addressPostalCode!;
        }
        if (selected.addressCountry != null) {
          settings['seo_address_country'] = selected.addressCountry!;
        }
        settings.addAll(selected.placeSettings);
        if (selected.hours != null && selected.hours!.isNotEmpty) {
          settings['google_business_regular_hours'] =
              jsonEncode(selected.hours);
        }
        final mapsUrl = selected.mapsUri;
        if (mapsUrl != null && mapsUrl.trim().isNotEmpty) {
          settings['business_google_maps_url'] = mapsUrl.trim();
          settings['seo_google_maps_url'] = mapsUrl.trim();
        }
        final reviewUrl = selected.newReviewUri;
        if (reviewUrl != null && reviewUrl.trim().isNotEmpty) {
          settings['business_google_review_url'] = reviewUrl.trim();
        }

        await _websiteService.saveSettings(settings);
        if (mounted) setState(() {});
        _say('Datos al día');
      }
    } catch (e) {
      debugPrint('No se trajeron los datos de Google: $e');
      _say('No se pudieron traer los datos de Google');
    }
  }

  Future<void> _syncReviews() async {
    try {
      final googleService = context.read<GoogleBusinessService>();
      final hasAccess = await _ensureGoogleApiAccess(googleService);
      if (!hasAccess) return;
      if (!mounted) return;

      final locationName =
          _websiteService.getSetting('business_google_location_id');
      if (locationName.isEmpty) {
        _say('Falta traer los datos del local');
        return;
      }

      final reviews = await googleService.fetchReviews(locationName);
      if (!mounted) return;

      if (reviews.isNotEmpty) {
        await _websiteService.saveSetting(
            'google_reviews_data', jsonEncode(reviews));
        if (mounted) setState(() {});
        _say('${reviews.length} reseñas al día');
      } else {
        _say('Google no tiene reseñas de este local');
      }
    } catch (e) {
      debugPrint('No se trajeron las reseñas de Google: $e');
      _say('No se pudieron traer las reseñas de Google');
    }
  }

  bool _hasSavedGoogleBusinessData(WebsiteService websiteService) {
    const keys = [
      'business_google_location_id',
      'google_maps_place_id',
      'google_business_regular_hours',
      'business_hours_json',
      'business_google_maps_url',
      'seo_google_maps_url',
      'business_google_review_url',
      'google_reviews_data',
    ];

    return keys.any((key) => websiteService.getSetting(key).trim().isNotEmpty);
  }

  Future<bool> _ensureGoogleApiAccess(
    GoogleBusinessService googleService,
  ) async {
    if (googleService.hasProviderToken) return true;
    if (googleService.isLoading) return false;

    if (googleService.isLinked) {
      final restored = await googleService.ensureProviderToken(
        timeout: const Duration(seconds: 3),
      );
      if (restored) return true;
    }

    if (!mounted) return false;
    await googleService.connect(
      editorCapability:
          context.read<WebsiteEditModeProvider>().editorEntryLease,
    );
    return false;
  }
}
