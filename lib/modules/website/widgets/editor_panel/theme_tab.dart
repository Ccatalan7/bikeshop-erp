part of '../website_editor_panel.dart';

final class _WebsiteSitewideFieldArm implements WebsiteAsyncFieldArm {
  const _WebsiteSitewideFieldArm({
    required this.provider,
    required this.bucket,
    required this.sourceKey,
    required this.intent,
  });

  final WebsiteEditModeProvider provider;
  final WebsiteSitewideDraftBucket bucket;
  final String sourceKey;
  final WebsiteSitewideAsyncIntent intent;
}

final class _WebsiteSiteEditArm implements WebsiteContinuousFieldArm {
  const _WebsiteSiteEditArm(this.provider, this.edit);

  final WebsiteEditModeProvider provider;
  final WebsiteSiteEdit edit;
}

WebsiteAsyncFieldBinding _sitewideAsyncFieldBinding({
  required WebsiteEditModeProvider provider,
  required WebsiteSitewideDraftBucket bucket,
  required String sourceKey,
}) {
  WebsiteAsyncFieldArm? capture() {
    final intent = provider.captureSitewideAsyncIntent(
      bucket: bucket,
      sourceKeys: <String>{sourceKey},
    );
    if (intent == null) return null;
    return _WebsiteSitewideFieldArm(
      provider: provider,
      bucket: bucket,
      sourceKey: sourceKey,
      intent: intent,
    );
  }

  WebsiteInlineMutationResult commit(
    WebsiteAsyncFieldArm arm,
    WebsiteAsyncFieldOperation operation,
  ) {
    if (arm is! _WebsiteSitewideFieldArm) {
      return WebsiteInlineMutationResult.rejected;
    }
    if (!identical(provider, arm.provider) ||
        bucket != arm.bucket ||
        sourceKey != arm.sourceKey) {
      // Commit through the live owner so the foreign one-shot arm is consumed
      // without invoking either the detached callback A or the live callback
      // B. An A -> B -> A rebuild cannot reuse the returned value later.
      return provider.commitSitewideAsyncIntent(
        arm.intent,
        () => WebsiteInlineMutationResult.rejected,
      );
    }
    return provider.commitSitewideAsyncIntent(arm.intent, operation);
  }

  WebsiteEditorRemoteWriteAuthority? remoteAuthority(
    WebsiteAsyncFieldArm arm,
    String operation,
    bool Function() isLiveBinding,
  ) {
    if (arm is! _WebsiteSitewideFieldArm) return null;
    if (!identical(provider, arm.provider) ||
        bucket != arm.bucket ||
        sourceKey != arm.sourceKey) {
      arm.provider.commitSitewideAsyncIntent(
        arm.intent,
        () => WebsiteInlineMutationResult.rejected,
      );
      return null;
    }

    final tenantId = provider.sessionOwnerTenantId?.trim() ?? '';
    final fingerprint = provider.sessionOwnerLeaseFingerprint;
    if (tenantId.isEmpty || fingerprint == null) {
      provider.commitSitewideAsyncIntent(
        arm.intent,
        () => WebsiteInlineMutationResult.rejected,
      );
      return null;
    }
    final entryGeneration = provider.editorEntryLeaseGeneration;
    final entryIdentityRevision = provider.editorEntryLeaseIdentityRevision;

    bool isCurrent() =>
        isLiveBinding() &&
        provider.editorEntryLeaseGeneration == entryGeneration &&
        provider.editorEntryLeaseIdentityRevision == entryIdentityRevision &&
        provider.sessionOwnerTenantId == tenantId &&
        provider.sessionOwnerLeaseFingerprint == fingerprint;

    return WebsiteEditorRemoteWriteAuthority(
      tenantId: tenantId,
      operation: operation,
      isCurrent: isCurrent,
      claimOwner: () =>
          provider.commitSitewideAsyncIntent(
            arm.intent,
            () => WebsiteInlineMutationResult.unchanged,
          ) !=
          WebsiteInlineMutationResult.rejected,
    );
  }

  // What is in hand is this control's: another one under the same gesture
  // (the panel was built again for another site) lets it go as it is.
  WebsiteSiteEdit? ours(WebsiteContinuousFieldArm arm) {
    if (arm is! _WebsiteSiteEditArm) return null;
    final edit = arm.edit;
    if (identical(provider, arm.provider) &&
        bucket == edit.bucket &&
        sourceKey == edit.key) {
      return edit;
    }
    arm.provider.finishSiteEdit(edit);
    return null;
  }

  return WebsiteAsyncFieldBinding(
    identity: (provider, bucket, sourceKey),
    capture: capture,
    commit: commit,
    beginContinuous: (baseline) {
      final edit = provider.beginSiteEdit(
        bucket: bucket,
        key: sourceKey,
        baseline: baseline,
      );
      return edit == null ? null : _WebsiteSiteEditArm(provider, edit);
    },
    updateContinuous: (arm, value, operation) {
      final edit = ours(arm);
      return edit == null
          ? WebsiteInlineMutationResult.rejected
          : provider.writeSiteEdit(edit, value, operation);
    },
    finishContinuous: (arm) {
      final edit = ours(arm);
      return edit == null
          ? WebsiteInlineMutationResult.rejected
          : provider.finishSiteEdit(edit);
    },
    cancelContinuous: (arm) {
      final edit = ours(arm);
      return edit == null
          ? WebsiteInlineMutationResult.rejected
          : provider.cancelSiteEdit(edit);
    },
    remoteAuthority: remoteAuthority,
  );
}

/// Theme tab for global site-wide settings (colors, typography, button styles)
/// Header and Footer are edited via the "Editar" tab when selected
/// «Tema»: what every page of the site takes: its colors, letters, buttons
/// and spaces. Each control reads what the draft holds and writes its own
/// setting.
class _ThemeTab extends StatefulWidget {
  const _ThemeTab({required this.provider});

  final WebsiteEditModeProvider provider;

  @override
  State<_ThemeTab> createState() => _ThemeTabState();
}

class _ThemeTabState extends State<_ThemeTab> {
  static const _fonts = WebsiteFontRegistry.supportedFamilies;

  @override
  void initState() {
    super.initState();
    // What is saved may have changed since the editor opened.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await context.read<WebsiteService>().loadSettings();
        if (mounted) setState(() {});
      } catch (error) {
        debugPrint('Error loading theme: $error');
      }
    });
  }

  WebsiteAsyncFieldBinding _themeAsyncBinding(String sourceKey) =>
      _sitewideAsyncFieldBinding(
        provider: widget.provider,
        bucket: WebsiteSitewideDraftBucket.theme,
        sourceKey: sourceKey,
      );

  void _set(String key, String value) =>
      widget.provider.updateThemeSetting(key, value);

  Widget _color(String key, String label, Color value) =>
      WebsiteColorPickerField(
        label: label,
        value: serializeWebsiteEditorColor(value),
        allowAlpha: false,
        showInlineOpacity: false,
        asyncBinding: _themeAsyncBinding(key),
        onChanged: (value) => _set(key, value),
      );

  Widget _font(String key, String label, String value) => _EditorDropdown(
        label: label,
        value: value,
        options: [
          for (final family in _fonts)
            (family, WebsiteFontRegistry.labelsByFamily[family] ?? family),
        ],
        onChanged: (value) => _set(key, value),
      );

  Widget _size(
    String key,
    String label,
    double value,
    double min,
    double max, {
    double step = 1,
  }) =>
      _NumberSlider(
        key: ValueKey<String>('website-theme-$key'),
        binding: _themeAsyncBinding(key),
        label: label,
        value: value,
        min: min,
        max: max,
        step: step,
        onChanged: (value) => _set(key, '${value.round()}'),
      );

  Widget _photo(String key, String label, String value, String operation) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _EditorFieldLabel(label: label),
          const SizedBox(height: 6),
          _LogoUploader(
            currentUrl: value,
            asyncBinding: _themeAsyncBinding(key),
            noun: 'foto',
            operation: operation,
            previewFit: BoxFit.cover,
            onChanged: (url) => _set(key, url),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final editProvider = widget.provider;
    final service = context.watch<WebsiteService>();
    return ListenableBuilder(
      listenable: editProvider,
      builder: (context, _) {
        final resolved = WebsiteResolvedTheme.resolve((key, fallback) {
          final saved = service.getSetting(key, fallback);
          return editProvider.isInEditorContext
              ? editProvider.getEffectiveThemeSetting(key, saved)
              : saved;
        });
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PanelGroup(
                title: 'Colores',
                children: [
                  _color('theme_primary_color', 'Principal',
                      resolved.primaryColor),
                  _color('theme_accent_color', 'Acento', resolved.accentColor),
                  _color('theme_text_color', 'Texto', resolved.textColor),
                  _color('theme_background_color', 'Fondo',
                      resolved.backgroundColor),
                ],
              ),
              _PanelGroup(
                title: 'Títulos',
                children: [
                  _font('theme_heading_font', 'Letra', resolved.headingFont),
                  _size('theme_heading_size', 'Tamaño', resolved.headingSize,
                      24, 72),
                ],
              ),
              _PanelGroup(
                title: 'Párrafos',
                children: [
                  _font('theme_body_font', 'Letra', resolved.bodyFont),
                  _size('theme_body_size', 'Tamaño', resolved.bodySize, 12, 24),
                ],
              ),
              _PanelGroup(
                title: 'Botones',
                children: [
                  _SiteOptions(
                    label: 'Forma',
                    value: resolved.buttonStyle,
                    options: const [
                      ('sharp', 'Recta'),
                      ('rounded', 'Redonda'),
                      ('pill', 'Píldora'),
                    ],
                    onChanged: (value) => _set('button_style', value),
                  ),
                  const SizedBox(height: 4),
                  _SiteOptions(
                    label: 'Tamaño',
                    value: resolved.buttonSize,
                    options: const [
                      ('small', 'Chico'),
                      ('medium', 'Medio'),
                      ('large', 'Grande'),
                    ],
                    onChanged: (value) => _set('button_size', value),
                  ),
                ],
              ),
              _PanelGroup(
                title: 'Espacios',
                children: [
                  _size(
                    'theme_section_spacing',
                    'Entre secciones',
                    resolved.sectionSpacing,
                    WebsitePageComposition.minimumSpacing,
                    WebsitePageComposition.maximumSpacing,
                    step: 4,
                  ),
                  _size(
                    'theme_container_padding',
                    'A los lados',
                    resolved.containerPadding,
                    WebsiteResolvedTheme.minContainerPadding,
                    WebsiteResolvedTheme.maxContainerPadding,
                    step: 4,
                  ),
                ],
              ),
              _PanelGroup(
                title: 'Ficha de producto',
                children: [
                  _color('theme_product_detail_accent_color',
                      'Precio y botones', resolved.commerceAccentColor),
                  _color('theme_product_detail_text_color', 'Textos',
                      resolved.commerceTextColor),
                  _color('theme_product_detail_line_color', 'Líneas',
                      resolved.commerceLineColor),
                ],
              ),
              _PanelGroup(
                title: 'Cuenta del cliente',
                last: true,
                children: [
                  _photo(
                    WebsiteResolvedTheme.customerPortalImageKey,
                    'Foto de arriba',
                    resolved.customerPortalImage,
                    'subir la foto del portal de clientes',
                  ),
                  _photo(
                    WebsiteResolvedTheme.customerPortalWorkshopImageKey,
                    'Foto del taller',
                    resolved.customerPortalWorkshopImage,
                    'subir la foto del taller del portal de clientes',
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Image uploader with preview: the site logo and, with its own words, the
/// customer portal photos.
class _LogoUploader extends StatefulWidget {
  final String? currentUrl;
  final Function(String) onChanged;
  final WebsiteAsyncFieldBinding? asyncBinding;
  final String noun;
  final String operation;
  final BoxFit previewFit;

  /// What the site draws while none is chosen: an address, or an asset.
  final String drawn;

  /// What it is seen on: the field's own color when the image covers it.
  final Color? ground;

  const _LogoUploader({
    this.currentUrl,
    required this.onChanged,
    this.asyncBinding,
    this.noun = 'logo',
    this.operation = 'subir el logo del sitio web',
    this.previewFit = BoxFit.contain,
    this.drawn = '',
    this.ground,
  });

  @override
  State<_LogoUploader> createState() => _LogoUploaderState();
}

class _LogoUploaderState extends State<_LogoUploader> {
  bool _isUploading = false;

  Future<void> _pickAndUploadLogo() async {
    final openingBinding = widget.asyncBinding;
    final arm = openingBinding?.capture();
    if (openingBinding != null && arm == null) return;
    final initialUrl = widget.currentUrl;
    final openingCallback = widget.onChanged;
    final remoteArm = openingBinding?.capture();
    if (openingBinding != null && remoteArm == null) return;
    final remoteAuthority = websiteRemoteAuthorityResolver(
      openingBinding: openingBinding,
      remoteArm: remoteArm,
      liveBinding: () => widget.asyncBinding,
      isMounted: () => mounted,
      operation: widget.operation,
    );
    try {
      final asset = await showWebsiteMediaPicker(
        context: context,
        currentUrl: initialUrl,
        remoteWriteAuthority: remoteAuthority,
      );
      if (asset == null) return;
      if (!mounted) return;

      final liveBinding = widget.asyncBinding;
      if (openingBinding != null) {
        if (arm == null || liveBinding == null) return;
        liveBinding.commit(arm, () {
          if (widget.currentUrl != initialUrl) {
            return WebsiteInlineMutationResult.rejected;
          }
          final liveUrl = widget.currentUrl ?? '';
          if (liveUrl == asset.publicUrl) {
            return WebsiteInlineMutationResult.unchanged;
          }
          widget.onChanged(asset.publicUrl);
          return WebsiteInlineMutationResult.committed;
        });
      } else {
        if (!identical(widget.onChanged, openingCallback) ||
            widget.currentUrl != initialUrl) {
          return;
        }
        openingCallback(asset.publicUrl);
      }
    } catch (e) {
      debugPrint('Error uploading logo: $e');
      if (mounted) {
        setState(() => _isUploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo subir: ${errorWords(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      } else {
        _isUploading = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.currentUrl ?? '';
    final shown = url.isEmpty ? widget.drawn : url;
    final colors = Theme.of(context).colorScheme;
    Widget broken(BuildContext _, Object __, StackTrace? ___) =>
        Icon(Icons.broken_image_outlined, color: colors.onSurfaceVariant);
    return Row(
      children: [
        // What it is now; a touch, another.
        Material(
          color: shown.isEmpty
              ? _PanelLook.field(context)
              : widget.ground ?? _PanelLook.field(context),
          borderRadius: BorderRadius.circular(_PanelLook.radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _isUploading ? null : _pickAndUploadLogo,
            child: SizedBox(
              width: 112,
              height: 64,
              child: _isUploading
                  ? const Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : shown.isEmpty
                      ? Icon(
                          Icons.image_outlined,
                          color: colors.onSurfaceVariant,
                          size: 22,
                        )
                      : Padding(
                          padding: widget.previewFit == BoxFit.cover
                              ? EdgeInsets.zero
                              : const EdgeInsets.all(10),
                          child: shown.startsWith('http')
                              ? Image.network(
                                  shown,
                                  fit: widget.previewFit,
                                  errorBuilder: broken,
                                )
                              : Image.asset(
                                  shown,
                                  fit: widget.previewFit,
                                  errorBuilder: broken,
                                ),
                        ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton(
                onPressed: _isUploading ? null : _pickAndUploadLogo,
                child: Text(
                  shown.isEmpty
                      ? 'Elegir ${widget.noun}'
                      : 'Cambiar ${widget.noun}',
                ),
              ),
              if (url.isNotEmpty)
                TextButton(
                  onPressed: () => widget.onChanged(''),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurfaceVariant,
                  ),
                  child: const Text('Quitar'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
