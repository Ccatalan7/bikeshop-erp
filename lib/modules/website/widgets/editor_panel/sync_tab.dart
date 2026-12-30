part of '../website_editor_panel.dart';

class _SyncTab extends StatefulWidget {
  const _SyncTab();

  @override
  State<_SyncTab> createState() => _SyncTabState();
}

class _SyncTabState extends State<_SyncTab> {
  bool _attemptedProviderTokenEnsure = false;
  bool _locationsInFlight = false;
  bool _reviewsInFlight = false;

  // The host revision closes the provider/service A -> B -> A hole. Equal
  // lease fields on the remounted A instance do not erase that B owned this
  // State in between.
  WebsiteEditModeProvider? _remoteWriteProviderIdentity;
  GoogleBusinessService? _remoteWriteGoogleServiceIdentity;
  WebsiteService? _remoteWriteWebsiteServiceIdentity;
  int _remoteWriteHostRevision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WebsiteEditModeProvider? provider;
    GoogleBusinessService? googleService;
    WebsiteService? websiteService;
    try {
      provider = context.read<WebsiteEditModeProvider>();
      googleService = context.read<GoogleBusinessService>();
      websiteService = context.read<WebsiteService>();
    } catch (_) {
      // Without the complete owner set this tab cannot issue a remote write.
    }

    if ((_remoteWriteProviderIdentity != null &&
            !identical(_remoteWriteProviderIdentity, provider)) ||
        (_remoteWriteGoogleServiceIdentity != null &&
            !identical(_remoteWriteGoogleServiceIdentity, googleService)) ||
        (_remoteWriteWebsiteServiceIdentity != null &&
            !identical(_remoteWriteWebsiteServiceIdentity, websiteService))) {
      _remoteWriteHostRevision++;
    }
    _remoteWriteProviderIdentity = provider;
    _remoteWriteGoogleServiceIdentity = googleService;
    _remoteWriteWebsiteServiceIdentity = websiteService;
  }

  ({
    WebsiteEditorRemoteWriteAuthority authority,
    WebsiteEditModeProvider provider,
    GoogleBusinessService googleService,
    WebsiteService websiteService,
  })? _captureRemoteWrite({
    required String operation,
    required Iterable<String> sourceKeys,
  }) {
    WebsiteEditModeProvider provider;
    GoogleBusinessService googleService;
    WebsiteService websiteService;
    try {
      provider = context.read<WebsiteEditModeProvider>();
      googleService = context.read<GoogleBusinessService>();
      websiteService = context.read<WebsiteService>();
    } catch (_) {
      return null;
    }

    final intent = provider.captureSitewideAsyncIntent(
      bucket: WebsiteSitewideDraftBucket.siteSettings,
      sourceKeys: sourceKeys,
    );
    final tenantId = provider.sessionOwnerTenantId?.trim() ?? '';
    final fingerprint = provider.sessionOwnerLeaseFingerprint;
    if (intent == null || tenantId.isEmpty || fingerprint == null) return null;

    final hostRevision = _remoteWriteHostRevision;
    final entryLeaseGeneration = provider.editorEntryLeaseGeneration;
    final entryLeaseIdentityRevision =
        provider.editorEntryLeaseIdentityRevision;
    bool isCurrent() {
      if (!mounted || _remoteWriteHostRevision != hostRevision) return false;
      try {
        final liveProvider = context.read<WebsiteEditModeProvider>();
        final liveGoogleService = context.read<GoogleBusinessService>();
        final liveWebsiteService = context.read<WebsiteService>();
        return identical(liveProvider, provider) &&
            identical(liveGoogleService, googleService) &&
            identical(liveWebsiteService, websiteService) &&
            liveProvider.editorEntryLeaseGeneration == entryLeaseGeneration &&
            liveProvider.editorEntryLeaseIdentityRevision ==
                entryLeaseIdentityRevision &&
            liveProvider.sessionOwnerTenantId == tenantId &&
            liveProvider.sessionOwnerLeaseFingerprint == fingerprint;
      } catch (_) {
        return false;
      }
    }

    return (
      authority: WebsiteEditorRemoteWriteAuthority(
        tenantId: tenantId,
        operation: operation,
        isCurrent: isCurrent,
        claimOwner: () =>
            provider.commitSitewideAsyncIntent(
              intent,
              () => WebsiteInlineMutationResult.unchanged,
            ) !=
            WebsiteInlineMutationResult.rejected,
      ),
      provider: provider,
      googleService: googleService,
      websiteService: websiteService,
    );
  }

  Future<void> _syncLocations() async {
    if (_locationsInFlight || _reviewsInFlight) return;
    final scope = _captureRemoteWrite(
      operation: 'sincronizar los datos de Google',
      sourceKeys: const <String>{
        'business_name',
        'business_google_location_id',
        'business_phone',
        'contact_phone',
        'seo_phone',
        'contact_address',
        'seo_address_street',
        'seo_address_city',
        'seo_address_region',
        'seo_address_postal',
        'seo_address_country',
        'google_business_regular_hours',
        'business_google_maps_url',
        'seo_google_maps_url',
        'business_google_review_url',
      },
    );
    if (scope == null) return;
    setState(() => _locationsInFlight = true);

    try {
      final hasAccess = await _ensureGoogleApiAccess(scope);
      scope.authority.ensureCurrent();
      if (!hasAccess) return;

      final locations = await scope.googleService.fetchLocations();
      scope.authority.ensureCurrent();
      if (locations.isEmpty) {
        _showMessage('No se encontraron ubicaciones');
        return;
      }

      final selected = await _showLocationSelectionDialog(locations);
      scope.authority.ensureCurrent();
      if (selected == null) return;

      final writeGuard = scope.authority.claimForWrite();
      await scope.websiteService.saveSettingsForTenant(
        scope.authority.tenantId,
        _settingsForLocation(selected),
        writeGuard: writeGuard,
      );
      scope.authority.ensureCurrent();
      _showMessage('Datos del local al día', succeeded: true);
    } on WebsiteEditorWriteSupersededException {
      _showMessage(
        'La sesión del editor cambió. No se guardaron los datos de Google.',
      );
    } catch (error) {
      _showMessage('No se pudo: ${errorWords(error)}',
          backgroundColor: Colors.red);
    } finally {
      if (mounted) setState(() => _locationsInFlight = false);
    }
  }

  Future<void> _syncReviews() async {
    if (_locationsInFlight || _reviewsInFlight) return;
    final scope = _captureRemoteWrite(
      operation: 'sincronizar las reseñas de Google',
      sourceKeys: const <String>{
        'business_google_location_id',
        'google_reviews_data',
      },
    );
    if (scope == null) return;
    setState(() => _reviewsInFlight = true);

    try {
      final hasAccess = await _ensureGoogleApiAccess(scope);
      scope.authority.ensureCurrent();
      if (!hasAccess) return;

      final locationName =
          scope.websiteService.getSetting('business_google_location_id').trim();
      if (locationName.isEmpty) {
        _showMessage('Primero se traen los datos del local');
        return;
      }

      final reviews = await scope.googleService.fetchReviews(locationName);
      scope.authority.ensureCurrent();
      if (reviews.isEmpty) {
        _showMessage('Sin reseñas en ese local');
        return;
      }

      final writeGuard = scope.authority.claimForWrite();
      await scope.websiteService.saveSettingsForTenant(
        scope.authority.tenantId,
        <String, String>{'google_reviews_data': jsonEncode(reviews)},
        writeGuard: writeGuard,
      );
      scope.authority.ensureCurrent();
      _showMessage('${reviews.length} reseñas al día', succeeded: true);
    } on WebsiteEditorWriteSupersededException {
      _showMessage(
        'La sesión del editor cambió. No se guardaron las reseñas.',
      );
    } catch (error) {
      _showMessage('No se pudo: ${errorWords(error)}',
          backgroundColor: Colors.red);
    } finally {
      if (mounted) setState(() => _reviewsInFlight = false);
    }
  }

  void _showMessage(
    String message, {
    Color? backgroundColor,
    bool succeeded = false,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            succeeded ? websiteEditorAccent(context) : backgroundColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Only verify context types, do not assume they are ready if generic
    final googleService = context.watch<GoogleBusinessService>();
    final websiteService = context.watch<WebsiteService>();
    final hasProviderToken = googleService.hasProviderToken;
    final hasSavedGoogleBusinessData =
        _hasSavedGoogleBusinessData(websiteService);

    if (!_attemptedProviderTokenEnsure &&
        googleService.isLinked &&
        !hasProviderToken) {
      _attemptedProviderTokenEnsure = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        googleService.ensureProviderToken(timeout: const Duration(seconds: 3));
      });
    }

    final colors = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    final busy =
        googleService.isLoading || _locationsInFlight || _reviewsInFlight;
    void connect() => googleService.connect(
          editorCapability:
              context.read<WebsiteEditModeProvider>().editorEntryLease,
        );
    // What joins the store to Google: allowed now, known from before (its
    // permission ran out), or never joined.
    final (icon, state, tone) = hasProviderToken
        ? (
            Icons.check_circle_rounded,
            'Conectado',
            websiteEditorAccent(context)
          )
        : hasSavedGoogleBusinessData || googleService.isLinked
            ? (
                Icons.error_outline_rounded,
                'Permiso vencido',
                roles?.warning.accent ?? colors.tertiary
              )
            : (Icons.link_off_rounded, 'Sin conectar', colors.onSurfaceVariant);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PanelGroup(
            title: 'Ficha de Google',
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: tone),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      state,
                      style: _PanelLook.value(context)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: googleService.isLoading ? null : connect,
                    child: Text(
                      googleService.isLoading
                          ? 'Conectando…'
                          : hasProviderToken
                              ? 'Reconectar'
                              : hasSavedGoogleBusinessData ||
                                      googleService.isLinked
                                  ? 'Renovar'
                                  : 'Conectar',
                    ),
                  ),
                ],
              ),
              if (googleService.error case final error?)
                Text(
                  error,
                  style: TextStyle(color: colors.error, fontSize: 12),
                ),
            ],
          ),
          _PanelGroup(
            title: 'Traer de Google',
            last: true,
            children: [
              _ActionCard(
                title: 'Datos del local',
                icon: Icons.storefront_outlined,
                enabled: !busy,
                onTap: _syncLocations,
              ),
              _ActionCard(
                title: 'Reseñas',
                icon: Icons.reviews_outlined,
                enabled: !busy,
                onTap: _syncReviews,
              ),
            ],
          ),
        ],
      ),
    );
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
      ({
        WebsiteEditorRemoteWriteAuthority authority,
        WebsiteEditModeProvider provider,
        GoogleBusinessService googleService,
        WebsiteService websiteService,
      }) scope) async {
    final googleService = scope.googleService;
    scope.authority.ensureCurrent();
    if (googleService.hasProviderToken) return true;
    if (googleService.isLoading) return false;

    if (googleService.isLinked) {
      final restored = await googleService.ensureProviderToken(
        timeout: const Duration(seconds: 3),
      );
      scope.authority.ensureCurrent();
      if (restored) return true;
    }

    scope.authority.ensureCurrent();
    await googleService.connect(
      editorCapability: scope.provider.editorEntryLease,
    );
    scope.authority.ensureCurrent();
    return false;
  }

  Future<GoogleLocation?> _showLocationSelectionDialog(
    List<GoogleLocation> locations,
  ) {
    return showWebsiteEditorDialog<GoogleLocation>(
      context,
      builder: (context) => WebsiteEditorDialog(
        title: 'Elegir el local',
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final location in locations)
              _PanelRow(
                title: location.title,
                detail: location.addressLine,
                onTap: () => Navigator.pop(context, location),
              ),
          ],
        ),
      ),
    );
  }

  Map<String, String> _settingsForLocation(GoogleLocation location) {
    final settings = <String, String>{
      'business_name': location.title,
      'business_google_location_id': location.name,
    };

    final phone = location.phone;
    if (phone != null) {
      settings['business_phone'] = phone;
      settings['contact_phone'] = phone;
      settings['seo_phone'] = phone;
    }
    if (location.addressLine != null) {
      settings['contact_address'] = location.addressLine!;
    }
    if (location.addressStreet != null) {
      settings['seo_address_street'] = location.addressStreet!;
    }
    if (location.addressCity != null) {
      settings['seo_address_city'] = location.addressCity!;
    }
    if (location.addressRegion != null) {
      settings['seo_address_region'] = location.addressRegion!;
    }
    if (location.addressPostalCode != null) {
      settings['seo_address_postal'] = location.addressPostalCode!;
    }
    if (location.addressCountry != null) {
      settings['seo_address_country'] = location.addressCountry!;
    }
    settings.addAll(location.placeSettings);
    if (location.hours != null && location.hours!.isNotEmpty) {
      settings['google_business_regular_hours'] = jsonEncode(location.hours);
    }

    final mapsUrl = location.mapsUri?.trim() ?? '';
    if (mapsUrl.isNotEmpty) {
      settings['business_google_maps_url'] = mapsUrl;
      settings['seo_google_maps_url'] = mapsUrl;
    }
    final reviewUrl = location.newReviewUri?.trim() ?? '';
    if (reviewUrl.isNotEmpty) {
      settings['business_google_review_url'] = reviewUrl;
    }
    return settings;
  }
}
