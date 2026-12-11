part of '../website_editor_panel.dart';

/// A part of the whole site (its header, its footer) in the panel: its name
/// over what it holds.
class _SitePartPanel extends StatelessWidget {
  const _SitePartPanel({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _PanelLook.field(context),
                  borderRadius: BorderRadius.circular(_PanelLook.radius),
                ),
                child: Icon(icon, color: colors.onSurface, size: 18),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }
}

/// «Medidas» of the header or the footer: the sizes their handles drag on
/// the page, those of the screen in hand (a phone's and a tablet's are
/// their own).
class _SiteMeasuresControl extends StatelessWidget {
  const _SiteMeasuresControl({required this.provider, required this.part});

  final WebsiteEditModeProvider provider;
  final WebsiteSitePart part;

  @override
  Widget build(BuildContext context) {
    final narrow = WebsiteEditorAuthoringViewportScope.effectiveOf(
          context,
          fallback: provider.previewViewport,
        ) !=
        WebsiteViewport.desktop;
    return _PanelGroup(
      title: narrow ? 'Medidas · teléfono y tablet' : 'Medidas',
      children: [
        for (final field in websiteSiteMeasures(part, narrow: narrow))
          _SiteMeasure(provider: provider, part: part, field: field),
      ],
    );
  }
}

class _SiteMeasure extends StatelessWidget {
  const _SiteMeasure({
    required this.provider,
    required this.part,
    required this.field,
  });

  final WebsiteEditModeProvider provider;
  final WebsiteSitePart part;
  final WebsiteBlockFieldSchema field;

  void _write(double? value) =>
      WebsiteSiteMeasureBinding.write(provider, part, field, value);

  @override
  Widget build(BuildContext context) {
    final own = WebsiteSiteMeasureBinding.read(provider, part, field);
    return _NumberSlider(
      key: ValueKey<String>('website-site-measure-${field.key}'),
      binding: _sitewideAsyncFieldBinding(
        provider: provider,
        bucket: switch (part) {
          WebsiteSitePart.header => WebsiteSitewideDraftBucket.header,
          WebsiteSitePart.footer => WebsiteSitewideDraftBucket.footer,
        },
        sourceKey: field.key,
      ),
      label: field.label,
      value: own ?? (field.defaultValue! as num).toDouble(),
      min: field.min!.toDouble(),
      max: field.max!.toDouble(),
      step: field.step!.toDouble(),
      figure: (value) => '${value.round()} ${field.measure!.shownUnit}',
      set: own != null,
      onChanged: _write,
      reset: own == null ? null : () => _write(null),
      resetKey: ValueKey<String>('website-site-measure-${field.key}-reset'),
    );
  }
}

/// A few options of a setting of the site, all in sight, under their name.
class _SiteOptions extends StatelessWidget {
  const _SiteOptions({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<(String, String)> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EditorFieldLabel(label: label),
          const SizedBox(height: 6),
          VbSegmented<String>(
            key: ValueKey<String>('website-site-option-$label'),
            value: value,
            options: [
              for (final (option, name) in options)
                VbSegmentedOption(value: option, label: name),
            ],
            onChanged: onChanged,
          ),
        ],
      );
}

/// The letters of the texts of the header or of the footer that share a
/// name («los enlaces»).
class _SiteLetters extends StatelessWidget {
  const _SiteLetters({
    required this.site,
    required this.text,
    required this.label,
  });

  final WebsiteSitePartEditing site;
  final WebsitePartText text;
  final String label;

  @override
  Widget build(BuildContext context) => _PartTextField(
        texts: site,
        text: text,
        field: _EditorFieldLabel(label: label),
      );
}

/// Opens what keeps something of the site outside this panel.
class _SiteLink extends StatelessWidget {
  const _SiteLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(_PanelLook.radius),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: colors.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: _PanelLook.value(context))),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// «Encabezado»: the site's header. Each control reads what the draft holds
/// and writes its own setting; what it shows is what the page draws.
class _HeaderBlockControls extends StatelessWidget {
  const _HeaderBlockControls({super.key, required this.provider});

  final WebsiteEditModeProvider provider;

  String _value(BuildContext context, String key, [String fallback = '']) =>
      provider.getEffectiveHeaderSetting(
        key,
        context.read<WebsiteService>().getSetting(key, fallback),
      );

  bool _on(BuildContext context, String key, {required bool unset}) =>
      _value(context, key, '$unset') == 'true';

  void _set(String key, String value) =>
      provider.updateHeaderSettings({key: value});

  /// The logo the header draws while none is chosen here.
  String _drawnLogo(BuildContext context) {
    final tenant = context.read<PublicStoreTenantProvider?>();
    final source = storefrontFirstLogoSource(
      configuredUrl: '',
      tenantLogoUrl: tenant?.logoUrl,
      tenantId: tenant?.tenantId ?? provider.sessionOwnerTenantId,
    );
    return source.startsWith('assets/assets/') ? source.substring(7) : source;
  }

  WebsiteAsyncFieldBinding _binding(String key) => _sitewideAsyncFieldBinding(
        provider: provider,
        bucket: WebsiteSitewideDraftBucket.header,
        sourceKey: key,
      );

  Widget _text(
    BuildContext context,
    String key,
    String label, {
    String fallback = '',
    String? hint,
    int maxLines = 1,
  }) =>
      _EditorTextField(
        key: ValueKey<String>('website-header-$key'),
        label: label,
        value: _value(context, key, fallback),
        hint: hint,
        maxLines: maxLines,
        onChanged: (value) => _set(key, value),
      );

  Widget _color(
    BuildContext context,
    String key,
    String label, {
    String fallback = '',
    bool allowAlpha = false,
  }) {
    final value = _value(context, key, fallback);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: WebsiteColorPickerField(
            label: label,
            value: value,
            unsetLabel: 'Del tema',
            allowAlpha: allowAlpha,
            showInlineOpacity: false,
            asyncBinding: _binding(key),
            onChanged: (value) => _set(key, value),
          ),
        ),
        if (value.isNotEmpty && value != fallback)
          IconButton(
            tooltip: 'Volver al tema',
            onPressed: () => _set(key, fallback),
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final banner = _on(context, 'header_show_top_banner', unset: false);
    final help = _on(context, HeaderMenuHelp.showKey, unset: true);
    final site = WebsiteSitePartEditing(provider, WebsiteSitePart.header);
    return _SitePartPanel(
      icon: Icons.web_asset_rounded,
      title: 'Encabezado',
      children: [
        _PanelGroup(
          title: 'Logo',
          children: [
            _LogoUploader(
              currentUrl: _value(context, 'logo_url'),
              drawn: _drawnLogo(context),
              ground: tryParseWebsiteEditorColor(
                _value(context, 'header_bg_color', '#FFFFFF'),
              ),
              asyncBinding: _binding('logo_url'),
              onChanged: (url) => _set('logo_url', url),
            ),
            _text(context, 'store_name', 'Nombre de la tienda'),
          ],
        ),
        _SiteMeasuresControl(provider: provider, part: WebsiteSitePart.header),
        _PanelGroup(
          title: 'Aspecto',
          children: [
            _SiteOptions(
              label: 'Al bajar la página',
              value: _value(context, 'header_style', 'sticky'),
              options: const [
                ('sticky', 'Fijo'),
                ('transparent', 'Se va'),
                ('solid', 'Sólido'),
              ],
              onChanged: (value) => _set('header_style', value),
            ),
            const SizedBox(height: 4),
            _SiteOptions(
              label: 'Letras',
              value: _value(context, 'header_color_mode', 'auto'),
              options: const [
                ('auto', 'Automáticas'),
                ('light', 'Oscuras'),
                ('dark', 'Claras'),
              ],
              onChanged: (value) => _set('header_color_mode', value),
            ),
            const SizedBox(height: 4),
            _color(
              context,
              'header_bg_color',
              'Fondo',
              fallback: '#FFFFFF',
              allowAlpha: true,
            ),
            _EditorToggle(
              label: 'Sombra',
              value: _on(context, 'header_shadow', unset: false),
              onChanged: (on) => _set('header_shadow', '$on'),
            ),
            _EditorToggle(
              label: 'Menú en mayúsculas',
              value: _on(context, 'header_navigation_uppercase', unset: true),
              onChanged: (on) => _set('header_navigation_uppercase', '$on'),
            ),
          ],
        ),
        _PanelGroup(
          title: 'Franja de aviso',
          children: [
            _EditorToggle(
              label: 'Franja sobre el encabezado',
              value: banner,
              onChanged: (on) => _set('header_show_top_banner', '$on'),
            ),
            if (banner)
              _PartTextField(
                texts: site,
                text: WebsitePartText.topBanner,
                field: _text(context, 'top_banner_text', 'Texto'),
              ),
          ],
        ),
        _PanelGroup(
          title: 'Menú desplegado',
          children: [
            _color(context, 'header_menu_surface_color', 'Panel'),
            _color(context, 'header_menu_rail_color', 'Columna de secciones'),
            _EditorToggle(
              label: 'Ayuda bajo la foto',
              value: help,
              onChanged: (on) => _set(HeaderMenuHelp.showKey, '$on'),
            ),
            if (help) ...[
              _text(
                context,
                HeaderMenuHelp.titleKey,
                'Título de la ayuda',
                hint: HeaderMenuHelp.defaultTitle,
              ),
              _text(
                context,
                HeaderMenuHelp.textKey,
                'Texto de la ayuda',
                hint: HeaderMenuHelp.defaultText,
                maxLines: 3,
              ),
              _text(
                context,
                HeaderMenuHelp.actionKey,
                'Botón de la ayuda',
                hint: HeaderMenuHelp.defaultWhatsAppAction,
              ),
            ],
          ],
        ),
        _PanelGroup(
          title: 'Enlaces',
          last: true,
          children: [
            _SiteLink(
              icon: Icons.menu_rounded,
              label: 'Menú del sitio',
              onTap: () => WebsiteWorkspaceScope.maybeOf(context)?.open(
                WebsiteWorkspacePanel.navigation,
              ),
            ),
            _SiteLetters(
              site: site,
              text: WebsitePartText.menuLink,
              label: 'Letra de los enlaces',
            ),
            _PartTextField(
              texts: site,
              text: WebsitePartText.loginLabel,
              field: _text(
                context,
                'header_login_label',
                'Entrada a la cuenta',
                hint: websiteSiteTexts['header_login_label'],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _footerNavigationSourceSnapshot(
  Iterable<WebsiteNavigation> navigation,
) {
  Map<String, dynamic> snapshot(WebsiteNavigation item) => <String, dynamic>{
        ...item.toJson(),
        'children': item.children.map(snapshot).toList(growable: false),
      };

  return jsonEncode(navigation.map(snapshot).toList(growable: false));
}

WebsiteNavigation? _findFooterNavigation(
  Iterable<WebsiteNavigation> navigation,
  String id,
) {
  for (final item in navigation) {
    if (item.id == id) return item;
    final nested = _findFooterNavigation(item.children, id);
    if (nested != null) return nested;
  }
  return null;
}

class _FooterNavigationDragArm {
  const _FooterNavigationDragArm({
    required this.intent,
    required this.sourceSnapshot,
    required this.itemId,
    this.parentId,
  });

  final WebsiteSitewideAsyncIntent intent;
  final String sourceSnapshot;
  final String itemId;
  final String? parentId;
}

/// Controls for editing the site footer (special element, not a block)
class _FooterBlockControls extends StatefulWidget {
  final WebsiteEditModeProvider provider;

  const _FooterBlockControls({super.key, required this.provider});

  @override
  State<_FooterBlockControls> createState() => _FooterBlockControlsState();
}

class _FooterBlockControlsState extends State<_FooterBlockControls> {
  String? _selectedFooterSectionId;

  // Inline editor state (Edit happens inside the panel, not a modal)
  String? _editingFooterNavId;
  final _inlineNavLabelController = TextEditingController();
  final _inlineNavLinkValueController = TextEditingController();
  String? _inlineNavParentId;
  NavLinkType _inlineNavLinkType = NavLinkType.page;
  bool _inlineNavIsVisible = true;
  bool _inlineNavShowOnDesktop = true;
  bool _inlineNavShowOnMobile = true;
  bool _inlineNavOpenInNewTab = false;
  bool _isSavingInlineNav = false;

  List<String>? _footerSectionOrderOverride;
  final Map<String, List<String>> _footerLinkOrderOverrideBySection = {};

  // Drag state for visual reordering feedback (sections/tabs)
  String? _draggingSectionId;
  int? _hoveringSectionIndex;

  // Drag state for visual reordering feedback (links within a section)
  String? _draggingLinkId;
  int? _hoveringLinkIndex;
  _FooterNavigationDragArm? _sectionDragArm;
  _FooterNavigationDragArm? _linkDragArm;

  _FooterNavigationDragArm? _captureFooterDragArm({
    required String itemId,
    String? parentId,
  }) {
    final service = context.read<WebsiteService>();
    final intent = widget.provider.captureSitewideAsyncIntent(
      bucket: WebsiteSitewideDraftBucket.footer,
      sourceKeys: const <String>{
        WebsiteSitewideAsyncSourceKey.footerNavigation,
      },
    );
    if (intent == null) return null;
    return _FooterNavigationDragArm(
      intent: intent,
      sourceSnapshot: _footerNavigationSourceSnapshot(
        service.footerNavigation,
      ),
      itemId: itemId,
      parentId: parentId,
    );
  }

  void _cancelFooterDragArm(_FooterNavigationDragArm? arm) {
    if (arm == null) return;
    widget.provider.commitSitewideAsyncIntent(
      arm.intent,
      () => WebsiteInlineMutationResult.unchanged,
    );
  }

  bool _commitFooterDragOrder(
    _FooterNavigationDragArm? arm,
    List<String> orderedIds,
  ) {
    if (arm == null) return false;
    final service = context.read<WebsiteService>();
    final provider = widget.provider;
    final result = provider.commitSitewideAsyncIntent(arm.intent, () {
      if (_footerNavigationSourceSnapshot(service.footerNavigation) !=
          arm.sourceSnapshot) {
        return WebsiteInlineMutationResult.rejected;
      }
      final effective = provider.getEffectiveFooterNavigation(
        service.footerNavigation,
      );
      final siblings = arm.parentId == null
          ? effective
          : _findFooterNavigation(effective, arm.parentId!)?.children;
      if (siblings == null ||
          siblings.where((item) => item.id == arm.itemId).length != 1) {
        return WebsiteInlineMutationResult.rejected;
      }
      final liveIds = siblings.map((item) => item.id).toList(growable: false);
      if (orderedIds.length != liveIds.length ||
          orderedIds.toSet().length != orderedIds.length ||
          !orderedIds.toSet().containsAll(liveIds)) {
        return WebsiteInlineMutationResult.rejected;
      }
      if (arm.parentId == null) {
        provider.updateFooterSectionOrder(orderedIds);
      } else {
        provider.updateFooterLinkOrder(arm.parentId!, orderedIds);
      }
      return WebsiteInlineMutationResult.committed;
    });
    if (!result.accepted || !mounted) return false;
    setState(() {
      if (arm.parentId == null) {
        _footerSectionOrderOverride = orderedIds;
      } else {
        _footerLinkOrderOverrideBySection[arm.parentId!] = orderedIds;
      }
    });
    return true;
  }

  List<WebsiteNavigation> _applyIdOrder(
    List<WebsiteNavigation> items,
    List<String>? orderedIds,
  ) {
    if (orderedIds == null || orderedIds.isEmpty) return items;

    final byId = <String, WebsiteNavigation>{
      for (final i in items) i.id: i,
    };
    final ordered = <WebsiteNavigation>[];
    for (final id in orderedIds) {
      final item = byId[id];
      if (item != null) ordered.add(item);
    }
    for (final item in items) {
      if (!orderedIds.contains(item.id)) {
        ordered.add(item);
      }
    }
    return ordered;
  }

  List<WebsiteNavigation> _getDisplayedFooterSections(WebsiteService service) {
    final editProvider = context.read<WebsiteEditModeProvider>();
    var sections = editProvider.getEffectiveFooterNavigation(
      service.footerNavigation,
    )..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    sections = _applyIdOrder(sections, _footerSectionOrderOverride);

    // Apply visual reordering during drag
    if (_draggingSectionId != null && _hoveringSectionIndex != null) {
      final draggedIndex =
          sections.indexWhere((s) => s.id == _draggingSectionId);
      if (draggedIndex >= 0 && draggedIndex != _hoveringSectionIndex) {
        final item = sections.removeAt(draggedIndex);
        final insertAt = _hoveringSectionIndex!.clamp(0, sections.length);
        sections.insert(insertAt, item);
      }
    }

    return sections;
  }

  List<WebsiteNavigation> _getDisplayedFooterLinks(WebsiteNavigation section) {
    var links = List<WebsiteNavigation>.from(section.children)
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    links = _applyIdOrder(links, _footerLinkOrderOverrideBySection[section.id]);

    // Apply visual reordering during drag
    if (_draggingLinkId != null && _hoveringLinkIndex != null) {
      final draggedIndex = links.indexWhere((l) => l.id == _draggingLinkId);
      if (draggedIndex >= 0 && draggedIndex != _hoveringLinkIndex) {
        final item = links.removeAt(draggedIndex);
        final insertAt = _hoveringLinkIndex!.clamp(0, links.length);
        links.insert(insertAt, item);
      }
    }

    return links;
  }

  @override
  void didUpdateWidget(covariant _FooterBlockControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.provider, widget.provider)) {
      _editingFooterNavId = null;
      _isSavingInlineNav = false;
      _selectedFooterSectionId = null;
      _draggingSectionId = null;
      _hoveringSectionIndex = null;
      _draggingLinkId = null;
      _hoveringLinkIndex = null;
      _readPendingOrders();
    }
  }

  @override
  void initState() {
    super.initState();
    _readPendingOrders();
  }

  void _readPendingOrders() {
    _footerSectionOrderOverride = widget.provider.pendingFooterSectionOrder;
    _footerLinkOrderOverrideBySection
      ..clear()
      ..addAll(widget.provider.pendingFooterLinkOrder);
  }

  String _value(String key, [String fallback = '']) =>
      widget.provider.getEffectiveFooterSetting(
        key,
        context.read<WebsiteService>().getSetting(key, fallback),
      );

  Widget _text(String key, String label, {String? hint, int maxLines = 1}) =>
      _EditorTextField(
        key: ValueKey<String>('website-footer-$key'),
        label: label,
        // The networks were kept under `<red>_handle` before.
        value: _value(
          key,
          context.read<WebsiteService>().getSetting('${key}_handle', ''),
        ),
        hint: hint,
        maxLines: maxLines,
        onChanged: (value) =>
            widget.provider.updateFooterSettings({key: value}),
      );

  Future<void> _addFooterSection() async {
    await _showFooterNavDialog(
      title: 'Nueva columna',
      initialIsSection: true,
    );
  }

  Future<void> _addFooterLink({String? parentId}) async {
    await _showFooterNavDialog(
      title: 'Nuevo enlace',
      initialParentId: parentId,
      initialIsSection: false,
    );
  }

  void _beginInlineFooterNavEdit(WebsiteNavigation nav) {
    setState(() {
      _editingFooterNavId = nav.id;

      // Prefill
      _inlineNavLabelController.text = nav.label;
      _inlineNavLinkValueController.text = nav.linkValue ?? '';
      _inlineNavParentId = nav.parentId;
      _inlineNavLinkType = nav.linkType;
      _inlineNavIsVisible = nav.isVisible;
      _inlineNavShowOnDesktop = nav.showOnDesktop;
      _inlineNavShowOnMobile = nav.showOnMobile;
      _inlineNavOpenInNewTab = nav.openInNewTab;

      // If user clicked edit on a section tab, ensure the section is selected.
      if (nav.parentId == null) {
        _selectedFooterSectionId = nav.id;
      }
    });
  }

  void _cancelInlineFooterNavEdit() {
    setState(() {
      _editingFooterNavId = null;
      _isSavingInlineNav = false;
    });
  }

  /// What the menu calls a link to [href].
  static NavLinkType _navigationTypeOf(String href) =>
      switch (WebsiteLinkKind.of(href)) {
        WebsiteLinkKind.address
            when !href.startsWith('/') && !href.startsWith('#') =>
          NavLinkType.external,
        WebsiteLinkKind.section when href.startsWith('#') => NavLinkType.anchor,
        _ => NavLinkType.page,
      };

  bool _isEditingNav(WebsiteNavigation nav) => _editingFooterNavId == nav.id;

  bool _isInlineEditingSection(WebsiteNavigation nav) {
    // A footer "section" is a top-level item (parent_id = null).
    // Historically we store it with link_type='action' and blank link_value.
    return nav.parentId == null;
  }

  Widget _buildInlineFooterNavEditor(
    WebsiteNavigation nav, {
    required List<WebsiteNavigation> footerParents,
  }) {
    final isSection = _isInlineEditingSection(nav);

    final visibleParents = footerParents
        .where((p) => p.id != nav.id)
        .map((p) => (p.id, p.label))
        .toList();

    String? validate() {
      if (_inlineNavLabelController.text.trim().isEmpty) {
        return 'El texto es requerido.';
      }
      if (!isSection) {
        if (_inlineNavLinkValueController.text.trim().isEmpty) {
          return 'El destino es requerido.';
        }
      }
      return null;
    }

    final errorText = validate();

    final title = isSection ? 'Columna' : 'Enlace';
    final colors = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _PanelLook.field(context),
        borderRadius: BorderRadius.circular(_PanelLook.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: _PanelLook.value(context)
                      .copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar',
                onPressed: _cancelInlineFooterNavEdit,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Texto
          _EditorTextField(
            label: 'Texto',
            value: _inlineNavLabelController.text,
            controller: _inlineNavLabelController,
            onChanged: (_) => setState(() {}),
            hint: isSection
                ? 'Ej: Legal, Ayuda, Empresa'
                : 'Ej: Términos y condiciones',
          ),

          if (!isSection) ...[
            const SizedBox(height: 12),
            _EditorDropdown(
              label: 'Columna',
              value: _inlineNavParentId ?? '',
              options: visibleParents,
              onChanged: (v) => setState(() => _inlineNavParentId = v),
            ),
            const SizedBox(height: 12),
            WebsiteLinkValueEditor(
              label: 'Destino',
              value: _inlineNavLinkValueController.text,
              sitewide: true,
              onChanged: (v) => setState(() {
                _inlineNavLinkValueController.text = v;
                _inlineNavLinkType = _navigationTypeOf(v);
                if (_inlineNavLinkType != NavLinkType.external) {
                  _inlineNavOpenInNewTab = false;
                }
              }),
            ),
            if (_inlineNavLinkType == NavLinkType.external) ...[
              const SizedBox(height: 10),
              _EditorToggle(
                label: 'Abrir en nueva pestaña',
                value: _inlineNavOpenInNewTab,
                onChanged: (v) => setState(() => _inlineNavOpenInNewTab = v),
              ),
            ],
          ],

          const SizedBox(height: 12),
          _EditorToggle(
            label: 'Visible',
            value: _inlineNavIsVisible,
            onChanged: (v) => setState(() => _inlineNavIsVisible = v),
          ),
          const SizedBox(height: 8),
          _EditorToggle(
            label: 'Mostrar en escritorio',
            value: _inlineNavShowOnDesktop,
            onChanged: (v) => setState(() => _inlineNavShowOnDesktop = v),
          ),
          const SizedBox(height: 8),
          _EditorToggle(
            label: 'Mostrar en móvil',
            value: _inlineNavShowOnMobile,
            onChanged: (v) => setState(() => _inlineNavShowOnMobile = v),
          ),

          if (errorText != null) ...[
            const SizedBox(height: 10),
            Text(
              errorText,
              style: TextStyle(color: colors.error, fontSize: 12),
            ),
          ],

          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed:
                      _isSavingInlineNav ? null : _cancelInlineFooterNavEdit,
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: (errorText != null || _isSavingInlineNav)
                      ? null
                      : () {
                          final editProvider =
                              context.read<WebsiteEditModeProvider>();
                          setState(() => _isSavingInlineNav = true);

                          final updated = WebsiteNavigation(
                            id: nav.id,
                            tenantId: nav.tenantId,
                            menuLocation: MenuLocation.footer,
                            label: _inlineNavLabelController.text.trim(),
                            linkType: isSection
                                ? NavLinkType.action
                                : _inlineNavLinkType,
                            linkValue: isSection
                                ? ''
                                : _inlineNavLinkValueController.text.trim(),
                            openInNewTab: (!isSection &&
                                    _inlineNavLinkType == NavLinkType.external)
                                ? _inlineNavOpenInNewTab
                                : false,
                            parentId: isSection ? null : _inlineNavParentId,
                            orderIndex: nav.orderIndex,
                            isVisible: _inlineNavIsVisible,
                            showOnDesktop: _inlineNavShowOnDesktop,
                            showOnMobile: _inlineNavShowOnMobile,
                            cssClass: nav.cssClass,
                            highlight: nav.highlight,
                            createdAt: nav.createdAt,
                            updatedAt: DateTime.now(),
                            children: nav.children,
                            linkedPage: nav.linkedPage,
                          );

                          editProvider.updateFooterNavItem(updated);

                          if (mounted) {
                            setState(() {
                              _isSavingInlineNav = false;
                              _editingFooterNavId = null;
                            });
                          }
                        },
                  child: const Text('Aplicar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _persistFooterSectionOrder(List<String> orderedIds) {
    final editProvider = context.read<WebsiteEditModeProvider>();

    setState(() {
      _footerSectionOrderOverride = orderedIds;
    });

    // Update provider - will be saved when user clicks Guardar
    editProvider.updateFooterSectionOrder(orderedIds);
  }

  void _persistFooterLinkOrder(String parentId, List<String> orderedIds) {
    final editProvider = context.read<WebsiteEditModeProvider>();

    setState(() {
      _footerLinkOrderOverrideBySection[parentId] = orderedIds;
    });

    // Update provider - will be saved when user clicks Guardar
    editProvider.updateFooterLinkOrder(parentId, orderedIds);
  }

  List<String> _moveIdInOrder(List<String> ids, String id, int delta) {
    final fromIndex = ids.indexOf(id);
    if (fromIndex < 0) return ids;

    final toIndex = (fromIndex + delta).clamp(0, ids.length - 1);
    if (toIndex == fromIndex) return ids;

    final next = List<String>.from(ids);
    final moved = next.removeAt(fromIndex);
    next.insert(toIndex, moved);
    return next;
  }

  /// Renders the visual content of a footer section tab (for feedback widget).
  /// This does NOT contain a Draggable to avoid infinite recursion.
  Widget _buildFooterSectionTabContent(
    WebsiteNavigation section, {
    required bool isSelected,
    required Color backgroundColor,
  }) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.drag_indicator_rounded,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              size: 16,
            ),
            const SizedBox(width: 6),
            Text(
              section.label,
              style: _PanelLook.value(context).copyWith(
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Renders the visual content of a footer link row (for feedback widget).
  /// This does NOT contain a Draggable to avoid infinite recursion.
  Widget _buildFooterLinkRowContent(
    WebsiteNavigation link, {
    required double width,
  }) {
    return Material(
      color: WebsiteEditorInspectorTheme.raised,
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      shadowColor: Theme.of(context).colorScheme.shadow,
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: WebsiteEditorInspectorTheme.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.drag_indicator_rounded,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(link.label, style: _PanelLook.value(context)),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds a footer link row with Draggable + DragTarget for reordering.
  Widget _buildFooterLinkRow(
    WebsiteNavigation link, {
    required int index,
    required WebsiteNavigation parentSection,
    required int totalCount,
    required List<String> orderedIds,
    required double width,
  }) {
    final isDropTarget = _hoveringLinkIndex == index && _draggingLinkId != null;
    final isEditing = _isEditingNav(link);
    final colors = Theme.of(context).colorScheme;

    return DragTarget<String>(
      key: ValueKey('footer_link_target_$index'),
      onWillAcceptWithDetails: (details) {
        // Always accept - we'll check for actual reordering in onAccept.
        // Note: Can't use `details.data != link.id` because visual reordering
        // moves the dragged item to the hover position, making them equal!
        return true;
      },
      onMove: (details) {
        // Only update if we're at a different index
        // Note: Don't check details.data != link.id because visual reordering
        // makes them equal at the hover position
        if (_hoveringLinkIndex != index) {
          setState(() {
            _hoveringLinkIndex = index;
          });
        }
      },
      onAcceptWithDetails: (details) {
        // Get fresh section from service to avoid stale children
        final service = context.read<WebsiteService>();
        final freshSection = service.footerNavigation.firstWhere(
          (s) => s.id == parentSection.id,
          orElse: () => parentSection,
        );

        // Get base order and apply current drag state
        var orderedLinks = List<WebsiteNavigation>.from(freshSection.children)
          ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
        orderedLinks = _applyIdOrder(
          orderedLinks,
          _footerLinkOrderOverrideBySection[freshSection.id],
        );

        // Apply the visual reorder from drag state
        if (_draggingLinkId != null && _hoveringLinkIndex != null) {
          final draggedIndex =
              orderedLinks.indexWhere((l) => l.id == _draggingLinkId);
          if (draggedIndex >= 0 && draggedIndex != _hoveringLinkIndex) {
            final item = orderedLinks.removeAt(draggedIndex);
            final insertAt = _hoveringLinkIndex!.clamp(0, orderedLinks.length);
            orderedLinks.insert(insertAt, item);
          }
        }

        final currentOrder = orderedLinks.map((l) => l.id).toList();
        final dragArm = _linkDragArm;
        _commitFooterDragOrder(dragArm, currentOrder);
        setState(() {
          _linkDragArm = null;
          _draggingLinkId = null;
          _hoveringLinkIndex = null;
        });
      },
      builder: (context, candidateData, rejectedData) {
        return Container(
          padding: const EdgeInsets.only(left: 4),
          decoration: BoxDecoration(
            color: isDropTarget
                ? colors.onSurface.withValues(alpha: 0.12)
                : isEditing
                    ? _PanelLook.field(context)
                    : null,
            borderRadius: BorderRadius.circular(_PanelLook.radius),
          ),
          child: Row(
            children: [
              Draggable<String>(
                data: link.id,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                onDragStarted: () {
                  final arm = _captureFooterDragArm(
                    itemId: link.id,
                    parentId: parentSection.id,
                  );
                  setState(() {
                    _linkDragArm = arm;
                    _draggingLinkId = arm == null ? null : link.id;
                  });
                },
                // Note: Don't clear state in onDragEnd - it races with
                // onAcceptWithDetails. Let onAcceptWithDetails handle
                // successful drops, onDraggableCanceled handles failures.
                onDraggableCanceled: (_, __) {
                  _cancelFooterDragArm(_linkDragArm);
                  setState(() {
                    _linkDragArm = null;
                    _draggingLinkId = null;
                    _hoveringLinkIndex = null;
                  });
                },
                feedback: _buildFooterLinkRowContent(link, width: width),
                childWhenDragging: Icon(
                  Icons.drag_indicator_rounded,
                  color: colors.onSurfaceVariant.withValues(alpha: .4),
                  size: 16,
                ),
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    color: colors.onSurfaceVariant,
                    size: 16,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: () => _beginInlineFooterNavEdit(link),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      link.label,
                      style: _PanelLook.value(context).copyWith(
                        color: link.isVisible ? null : colors.onSurfaceVariant,
                        decoration:
                            link.isVisible ? null : TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                ),
              ),
              _buildFooterItemActionsMenu(
                link,
                parent: parentSection,
                itemIndex: index,
                totalCount: totalCount,
                orderedIds: orderedIds,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFooterSectionTab(
    WebsiteNavigation section, {
    required bool isSelected,
    required bool isDropTarget,
    required int index,
    required int totalCount,
    required List<String> orderedIds,
  }) {
    final colors = Theme.of(context).colorScheme;
    // The chosen column raised on the well, as the bar's device.
    final bg = isSelected
        ? colors.onSurface.withValues(alpha: 0.12)
        : Colors.transparent;

    return Material(
      color: isDropTarget ? colors.onSurface.withValues(alpha: 0.18) : bg,
      borderRadius: BorderRadius.circular(_PanelLook.radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(_PanelLook.radius),
        onTap: () => setState(() {
          _selectedFooterSectionId = section.id;
        }),
        child: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle-only drag. Feedback uses non-recursive content builder.
              Draggable<String>(
                data: section.id,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                onDragStarted: () {
                  final arm = _captureFooterDragArm(itemId: section.id);
                  setState(() {
                    _sectionDragArm = arm;
                    _draggingSectionId = arm == null ? null : section.id;
                  });
                },
                // Note: Don't clear state in onDragEnd - it races with
                // onAcceptWithDetails. Let onAcceptWithDetails handle
                // successful drops, onDraggableCanceled handles failures.
                onDraggableCanceled: (_, __) {
                  _cancelFooterDragArm(_sectionDragArm);
                  setState(() {
                    _sectionDragArm = null;
                    _draggingSectionId = null;
                    _hoveringSectionIndex = null;
                  });
                },
                feedback: _buildFooterSectionTabContent(
                  section,
                  isSelected: isSelected,
                  backgroundColor: bg,
                ),
                childWhenDragging: Icon(
                  Icons.drag_indicator_rounded,
                  color: colors.onSurfaceVariant.withValues(alpha: .4),
                  size: 16,
                ),
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    color: colors.onSurfaceVariant,
                    size: 16,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                section.label,
                style: _PanelLook.value(context).copyWith(
                  color: section.isVisible ? null : colors.onSurfaceVariant,
                  decoration:
                      section.isVisible ? null : TextDecoration.lineThrough,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              _buildFooterItemActionsMenu(
                section,
                itemIndex: index,
                totalCount: totalCount,
                orderedIds: orderedIds,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooterItemActionsMenu(
    WebsiteNavigation nav, {
    WebsiteNavigation? parent,
    int? itemIndex,
    int? totalCount,
    List<String>? orderedIds,
  }) {
    return PopupMenuButton<String>(
      tooltip: 'Opciones',
      color: WebsiteEditorInspectorTheme.raised,
      icon: Icon(
        Icons.more_horiz_rounded,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        size: 18,
      ),
      onSelected: (value) async {
        switch (value) {
          case 'move_prev':
          case 'move_next':
          case 'move_up':
          case 'move_down':
            {
              final ids = orderedIds;
              final index = itemIndex;
              final total = totalCount;

              if (ids == null || index == null || total == null) return;

              // Determine movement direction.
              final delta = switch (value) {
                'move_prev' || 'move_up' => -1,
                'move_next' || 'move_down' => 1,
                _ => 0,
              };
              if (delta == 0) return;

              final nextOrder = _moveIdInOrder(ids, nav.id, delta);
              if (nextOrder.length != ids.length) return;

              if (parent == null) {
                _persistFooterSectionOrder(nextOrder);
              } else {
                _persistFooterLinkOrder(parent.id, nextOrder);
              }
              return;
            }
          case 'add_link':
            await _addFooterLink(parentId: nav.id);
            return;
          case 'toggle_visible':
            await _toggleFooterNavVisibility(nav);
            return;
          case 'edit':
            _beginInlineFooterNavEdit(nav);
            return;
          case 'delete':
            await _deleteFooterNav(nav);
            return;
        }
      },
      itemBuilder: (context) {
        final isSection = nav.parentId == null;
        final canReorder = itemIndex != null && totalCount != null;
        final idx = itemIndex ?? -1;
        final total = totalCount ?? 0;
        final canMovePrev = canReorder && idx > 0;
        final canMoveNext = canReorder && idx >= 0 && idx < (total - 1);

        return <PopupMenuEntry<String>>[
          if (canReorder && (canMovePrev || canMoveNext)) ...[
            if (canMovePrev)
              PopupMenuItem(
                value: isSection ? 'move_prev' : 'move_up',
                child: Text(
                  isSection ? 'Mover a la izquierda' : 'Mover arriba',
                ),
              ),
            if (canMoveNext)
              PopupMenuItem(
                value: isSection ? 'move_next' : 'move_down',
                child: Text(
                  isSection ? 'Mover a la derecha' : 'Mover abajo',
                ),
              ),
            const PopupMenuDivider(),
          ],
          if (isSection)
            const PopupMenuItem(
              value: 'add_link',
              child: Text('Agregar enlace'),
            ),
          PopupMenuItem(
            value: 'toggle_visible',
            child: Text(nav.isVisible ? 'Ocultar' : 'Mostrar'),
          ),
          const PopupMenuItem(
            value: 'edit',
            child: Text('Editar'),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'delete',
            child: Text(
              'Eliminar',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ];
      },
    );
  }

  Future<void> _toggleFooterNavVisibility(WebsiteNavigation nav) async {
    final editProvider = context.read<WebsiteEditModeProvider>();
    final effective = editProvider.getEffectiveFooterNavItem(nav);
    editProvider.updateFooterNavItem(
      effective.copyWith(isVisible: !effective.isVisible),
    );
  }

  Future<void> _deleteFooterNav(WebsiteNavigation nav) async {
    final websiteService = context.read<WebsiteService>();
    final sourceNavigation = _footerNavigationSourceSnapshot(
      websiteService.footerNavigation,
    );
    final intent = widget.provider.captureSitewideAsyncIntent(
      bucket: WebsiteSitewideDraftBucket.footer,
      sourceKeys: const <String>{
        WebsiteSitewideAsyncSourceKey.footerNavigation,
      },
    );
    if (intent == null) return;
    final confirmed = await confirmInWebsiteEditor(
      context,
      title: '¿Eliminar «${nav.label}»?',
      detail: nav.hasChildren ? 'Con los enlaces que tiene dentro.' : null,
      action: 'Eliminar',
    );
    if (!confirmed || !mounted) return;

    final liveWebsiteService = context.read<WebsiteService>();
    final liveProvider = widget.provider;
    liveProvider.commitSitewideAsyncIntent(intent, () {
      if (_footerNavigationSourceSnapshot(
            liveWebsiteService.footerNavigation,
          ) !=
          sourceNavigation) {
        return WebsiteInlineMutationResult.rejected;
      }
      final liveNavigation = _findFooterNavigation(
        liveWebsiteService.footerNavigation,
        nav.id,
      );
      if (liveNavigation == null) {
        return WebsiteInlineMutationResult.rejected;
      }
      liveProvider.deleteFooterNavItem(liveNavigation);
      return WebsiteInlineMutationResult.committed;
    });
  }

  Future<void> _showFooterNavDialog({
    required String title,
    WebsiteNavigation? existing,
    String? initialParentId,
    required bool initialIsSection,
  }) async {
    final formKey = GlobalKey<FormState>();
    final labelController = TextEditingController(text: existing?.label ?? '');
    final linkValueController =
        TextEditingController(text: existing?.linkValue ?? '');

    final isSection = initialIsSection;
    var isVisible = existing?.isVisible ?? true;
    var showOnDesktop = existing?.showOnDesktop ?? true;
    var showOnMobile = existing?.showOnMobile ?? true;
    var openInNewTab = existing?.openInNewTab ?? false;
    var linkType = existing?.linkType ?? NavLinkType.page;
    var parentId = initialParentId;

    final service = context.read<WebsiteService>();
    final sourceNavigation = _footerNavigationSourceSnapshot(
      service.footerNavigation,
    );
    final intent = widget.provider.captureSitewideAsyncIntent(
      bucket: WebsiteSitewideDraftBucket.footer,
      sourceKeys: const <String>{
        WebsiteSitewideAsyncSourceKey.footerNavigation,
      },
    );
    if (intent == null) {
      labelController.dispose();
      linkValueController.dispose();
      return;
    }
    final footerParents = widget.provider.getEffectiveFooterNavigation(
      service.footerNavigation,
    );
    if (!isSection) parentId ??= footerParents.firstOrNull?.id;

    await showWebsiteEditorDialog<void>(
      context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return WebsiteEditorDialog(
              title: title,
              width: 440,
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) return;

                    final normalizedLinkValue =
                        isSection ? '' : linkValueController.text.trim();

                    final nav = WebsiteNavigation(
                      id: existing?.id ?? '',
                      tenantId: existing?.tenantId ?? '',
                      menuLocation: MenuLocation.footer,
                      label: labelController.text.trim(),
                      linkType: isSection ? NavLinkType.action : linkType,
                      linkValue: normalizedLinkValue,
                      openInNewTab:
                          (!isSection && linkType == NavLinkType.external)
                              ? openInNewTab
                              : false,
                      parentId: parentId,
                      orderIndex: existing?.orderIndex ?? 0,
                      isVisible: isVisible,
                      showOnDesktop: showOnDesktop,
                      showOnMobile: showOnMobile,
                      createdAt: existing?.createdAt ?? DateTime.now(),
                      updatedAt: DateTime.now(),
                    );

                    final liveService = this.context.read<WebsiteService>();
                    final liveProvider = widget.provider;
                    final result = liveProvider.commitSitewideAsyncIntent(
                      intent,
                      () {
                        if (_footerNavigationSourceSnapshot(
                              liveService.footerNavigation,
                            ) !=
                            sourceNavigation) {
                          return WebsiteInlineMutationResult.rejected;
                        }
                        liveProvider.createFooterNavDraft(nav);
                        return WebsiteInlineMutationResult.committed;
                      },
                    );
                    if (context.mounted) Navigator.pop(context);
                    if (result == WebsiteInlineMutationResult.rejected) {
                      return;
                    }
                  },
                  child: Text(existing != null ? 'Aplicar' : 'Agregar'),
                ),
              ],
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Texto
                    FormField<String>(
                      initialValue: labelController.text,
                      validator: (v) {
                        final value = (v ?? '').trim();
                        if (value.isEmpty) return 'Requerido';
                        return null;
                      },
                      builder: (state) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _EditorTextField(
                              label: 'Texto',
                              value: labelController.text,
                              controller: labelController,
                              onChanged: (v) {
                                state.didChange(v);
                                setState(() {});
                              },
                              hint: isSection
                                  ? 'Ej: Legal, Ayuda, Empresa'
                                  : 'Ej: Términos y condiciones',
                            ),
                            if (state.hasError) ...[
                              const SizedBox(height: 6),
                              Text(
                                state.errorText ?? '',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    if (!isSection && footerParents.isNotEmpty)
                      _EditorDropdown(
                        label: 'Columna',
                        value: parentId ?? '',
                        options: [
                          for (final column in footerParents)
                            (column.id, column.label),
                        ],
                        onChanged: (v) => setState(() => parentId = v),
                      ),

                    if (!isSection) ...[
                      const SizedBox(height: 12),

                      // Destino
                      FormField<String>(
                        initialValue: linkValueController.text,
                        validator: (v) {
                          final value = (v ?? '').trim();
                          if (value.isEmpty) return 'Requerido';
                          return null;
                        },
                        builder: (state) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              WebsiteLinkValueEditor(
                                label: 'Destino',
                                value: linkValueController.text,
                                sitewide: true,
                                onChanged: (v) {
                                  linkValueController.text = v;
                                  state.didChange(v);
                                  setState(() {
                                    linkType = _navigationTypeOf(v);
                                  });
                                },
                              ),
                              if (state.hasError) ...[
                                const SizedBox(height: 6),
                                Text(
                                  state.errorText ?? '',
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                      if (linkType == NavLinkType.external) ...[
                        const SizedBox(height: 10),
                        _EditorToggle(
                          label: 'Abrir en nueva pestaña',
                          value: openInNewTab,
                          onChanged: (v) => setState(() => openInNewTab = v),
                        ),
                      ],
                    ],

                    const SizedBox(height: 12),
                    _EditorToggle(
                      label: 'Visible',
                      value: isVisible,
                      onChanged: (v) => setState(() => isVisible = v),
                    ),
                    const SizedBox(height: 8),
                    _EditorToggle(
                      label: 'Mostrar en escritorio',
                      value: showOnDesktop,
                      onChanged: (v) => setState(() => showOnDesktop = v),
                    ),
                    const SizedBox(height: 8),
                    _EditorToggle(
                      label: 'Mostrar en móvil',
                      value: showOnMobile,
                      onChanged: (v) => setState(() => showOnMobile = v),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    labelController.dispose();
    linkValueController.dispose();
  }

  @override
  void dispose() {
    _inlineNavLabelController.dispose();
    _inlineNavLinkValueController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final websiteService = context.watch<WebsiteService>();
    final footerNavItems = websiteService.footerNavigation;
    final site =
        WebsiteSitePartEditing(widget.provider, WebsiteSitePart.footer);
    final legal = site.at(const WebsiteSiteTextPlace.setting('footer_legal'));

    return _SitePartPanel(
      icon: Icons.call_to_action_outlined,
      title: 'Pie de página',
      children: [
        _SiteMeasuresControl(
          provider: widget.provider,
          part: WebsiteSitePart.footer,
        ),
        _PanelGroup(
          title: 'Columnas y enlaces',
          children: [
            if (footerNavItems.isEmpty)
              Text('Sin enlaces propios', style: _PanelLook.label(context))
            else
              Builder(
                builder: (context) {
                  final sections = _getDisplayedFooterSections(websiteService);

                  final effectiveSelectedId = (_selectedFooterSectionId !=
                              null &&
                          sections.any((s) => s.id == _selectedFooterSectionId))
                      ? _selectedFooterSectionId!
                      : sections.first.id;

                  if (effectiveSelectedId != _selectedFooterSectionId) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      setState(() {
                        _selectedFooterSectionId = effectiveSelectedId;
                      });
                    });
                  }

                  final selectedSection = sections.firstWhere(
                    (s) => s.id == effectiveSelectedId,
                    orElse: () => sections.first,
                  );

                  final links = _getDisplayedFooterLinks(selectedSection);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // "Tabs" (sections) as a horizontal reorderable strip
                      SizedBox(
                        height: 40,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: List.generate(sections.length, (index) {
                              final section = sections[index];
                              final isSelected =
                                  section.id == effectiveSelectedId;

                              final orderedSectionIds =
                                  sections.map((s) => s.id).toList();

                              return DragTarget<String>(
                                onWillAcceptWithDetails: (details) {
                                  return details.data != section.id;
                                },
                                onMove: (details) {
                                  if (details.data != section.id &&
                                      _hoveringSectionIndex != index) {
                                    setState(() {
                                      _hoveringSectionIndex = index;
                                    });
                                  }
                                },
                                onLeave: (_) {
                                  // Don't clear immediately to avoid flicker
                                },
                                onAcceptWithDetails: (details) {
                                  // Get base order from service
                                  var orderedSections =
                                      List<WebsiteNavigation>.from(
                                          websiteService.footerNavigation)
                                        ..sort((a, b) => a.orderIndex
                                            .compareTo(b.orderIndex));
                                  orderedSections = _applyIdOrder(
                                    orderedSections,
                                    _footerSectionOrderOverride,
                                  );

                                  // Apply the visual reorder from drag state
                                  if (_draggingSectionId != null &&
                                      _hoveringSectionIndex != null) {
                                    final draggedIndex =
                                        orderedSections.indexWhere(
                                            (s) => s.id == _draggingSectionId);
                                    if (draggedIndex >= 0 &&
                                        draggedIndex != _hoveringSectionIndex) {
                                      final item = orderedSections
                                          .removeAt(draggedIndex);
                                      final insertAt = _hoveringSectionIndex!
                                          .clamp(0, orderedSections.length);
                                      orderedSections.insert(insertAt, item);
                                    }
                                  }

                                  final currentOrder =
                                      orderedSections.map((s) => s.id).toList();
                                  final dragArm = _sectionDragArm;
                                  _commitFooterDragOrder(
                                    dragArm,
                                    currentOrder,
                                  );
                                  setState(() {
                                    _sectionDragArm = null;
                                    _draggingSectionId = null;
                                    _hoveringSectionIndex = null;
                                  });
                                },
                                builder:
                                    (context, candidateData, rejectedData) {
                                  final isDropTarget = candidateData.isNotEmpty;
                                  return Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints.tightFor(
                                              height: 40),
                                      child: _buildFooterSectionTab(
                                        section,
                                        isSelected: isSelected,
                                        isDropTarget: isDropTarget,
                                        index: index,
                                        totalCount: sections.length,
                                        orderedIds: orderedSectionIds,
                                      ),
                                    ),
                                  );
                                },
                              );
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),

                      // Inline editor for the selected section (when editing a section)
                      if (_isEditingNav(selectedSection))
                        _buildInlineFooterNavEditor(
                          selectedSection,
                          footerParents: sections,
                        ),

                      const SizedBox(height: 4),

                      if (links.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Sin enlaces',
                            style: _PanelLook.label(context),
                          ),
                        )
                      else
                        ConstraintLayoutBuilder(
                          builder: (context, constraints) {
                            final listWidth = constraints.maxWidth;
                            return Column(
                              children: List.generate(links.length, (index) {
                                final link = links[index];
                                final orderedLinkIds =
                                    links.map((l) => l.id).toList();
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildFooterLinkRow(
                                      link,
                                      index: index,
                                      parentSection: selectedSection,
                                      totalCount: links.length,
                                      orderedIds: orderedLinkIds,
                                      width: listWidth,
                                    ),
                                    if (_isEditingNav(link))
                                      _buildInlineFooterNavEditor(
                                        link,
                                        footerParents: sections,
                                      ),
                                  ],
                                );
                              }),
                            );
                          },
                        ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: _AddItemButton(
                    label: 'Enlace',
                    onPressed: () =>
                        _addFooterLink(parentId: _selectedFooterSectionId),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _AddItemButton(
                    label: 'Columna',
                    onPressed: _addFooterSection,
                  ),
                ),
              ],
            ),
            _SiteLetters(
              site: site,
              text: WebsitePartText.footTitle,
              label: 'Letra de los títulos',
            ),
            _SiteLetters(
              site: site,
              text: WebsitePartText.footLink,
              label: 'Letra de los enlaces',
            ),
          ],
        ),
        _PanelGroup(
          title: 'Textos',
          children: [
            _PartTextField(
              texts: site,
              text: WebsitePartText.footAbout,
              field: _text('store_description', 'Bajo el logo', maxLines: 3),
            ),
            _PartTextField(
              texts: site,
              text: WebsitePartText.footLegal,
              field: _EditorTextField(
                key: const ValueKey<String>('website-footer-footer_legal'),
                label: 'Última línea',
                value: legal.wordsOf(WebsitePartText.footLegal),
                hint: websiteFooterLegal(
                  websiteSiteTexts['footer_legal']!,
                  year: DateTime.now().year,
                  store: _value('store_name'),
                ),
                onChanged: (words) =>
                    legal.write(WebsitePartText.footLegal, words: words),
              ),
            ),
          ],
        ),
        _PanelGroup(
          title: 'Contacto',
          children: [
            _text(
              'footer_contact_title',
              'Título',
              hint: websiteSiteTexts['footer_contact_title'],
            ),
            _text('contact_address', 'Dirección'),
            _text('contact_phone', 'Teléfono'),
            _text('contact_email', 'Correo'),
            _SiteLetters(
              site: site,
              text: WebsitePartText.footContact,
              label: 'Letra del contacto',
            ),
          ],
        ),
        _PanelGroup(
          title: 'Redes',
          children: [
            _text(
              'footer_follow_title',
              'Título · teléfono',
              hint: websiteSiteTexts['footer_follow_title'],
            ),
            _text('whatsapp', 'WhatsApp', hint: '+56912345678'),
            _text('instagram', 'Instagram', hint: '@vinabike'),
            _text('facebook', 'Facebook', hint: 'vinabike'),
            _text('tiktok', 'TikTok', hint: '@vinabike'),
            _text('youtube', 'YouTube', hint: 'vinabike'),
            _text('twitter', 'X', hint: '@vinabike'),
          ],
        ),
        _PanelGroup(
          title: 'Pagos',
          last: true,
          children: [
            _EditorToggle(
              label: 'Mostrar los medios de pago',
              value: footerShowsPaymentMethods(
                _value(kFooterPaymentMethodsSettingKey, 'true'),
              ),
              onChanged: (on) => widget.provider.updateFooterSettings({
                kFooterPaymentMethodsSettingKey: '$on',
              }),
            ),
            if (footerShowsPaymentMethods(
              _value(kFooterPaymentMethodsSettingKey, 'true'),
            ))
              _PartTextField(
                texts: site,
                text: WebsitePartText.footPayments,
                field: _text(
                  'footer_payments_title',
                  'Título',
                  hint: websiteSiteTexts['footer_payments_title'],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _AddItemButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  const _AddItemButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.add_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: _PanelLook.field(context),
      borderRadius: BorderRadius.circular(_PanelLook.radius),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(_PanelLook.radius),
        child: Container(
          constraints: BoxConstraints(
            minHeight: VbDensity.resolve(context).isTouch ? 48 : 40,
          ),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: colors.onSurface, size: 17),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _PanelLook.value(context)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
