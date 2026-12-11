import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../models/website_page_models.dart';
import '../models/website_seo_settings_aliases.dart';
import '../providers/website_edit_mode_provider.dart';
import '../services/website_service.dart';
import '../widgets/website_admin_ui.dart';
import '../widgets/website_editor_dialog.dart';
import '../widgets/website_editor_look.dart';
import '../widgets/website_editor_navigation_guard.dart';
import '../widgets/website_media_picker.dart';
import '../widgets/website_page_dialog.dart';
import '../widgets/website_page_image_field.dart';

/// «Páginas»: the site's own pages and its guides. What is touched opens in
/// the editor; the rest of what can be done with one is at its end.
class PageManagementPage extends StatefulWidget {
  const PageManagementPage({
    super.key,
    this.embedded = false,
    this.onNewPage,
    this.onOpenPage,
  });

  final bool embedded;

  /// How a new page is made, and how one is opened, by whoever shows this
  /// and has its own way (the editor).
  final Future<void> Function()? onNewPage;
  final Future<void> Function(WebsitePage page)? onOpenPage;

  @override
  State<PageManagementPage> createState() => _PageManagementPageState();
}

enum _PageAction { settings, visibility, home, copy, open, delete }

class _PageManagementPageState extends State<PageManagementPage> {
  bool _loading = true;
  bool _failed = false;
  List<WebsitePage> _pages = const <WebsitePage>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final service = context.read<WebsiteService>();
    var failed = false;
    try {
      await service.loadPages();
    } catch (error) {
      debugPrint('No se pudieron leer las páginas: $error');
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _pages = List<WebsitePage>.of(service.pages);
      _failed = failed && _pages.isEmpty;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) => WebsiteAdminShell(
        embedded: widget.embedded,
        title: 'Páginas',
        column: WebsiteAdminBody.column,
        actions: [
          FilledButton.icon(
            key: const ValueKey<String>('website-pages-new'),
            onPressed: () => unawaited(_newPage()),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Nueva página'),
          ),
        ],
        child: _loading
            ? const Center(child: BrandedLoading())
            : _failed
                ? Center(
                    child: OutlinedButton(
                      onPressed: () {
                        setState(() => _loading = true);
                        unawaited(_load());
                      },
                      child: const Text('Reintentar'),
                    ),
                  )
                : _list(),
      );

  Widget _list() {
    int byName(WebsitePage a, WebsitePage b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    final pages = [
      for (final page in _pages)
        if (page.template != PageTemplate.blog) page,
    ]..sort(
        (a, b) => a.isHome == b.isHome ? byName(a, b) : (a.isHome ? -1 : 1));
    final guides = [
      for (final page in _pages)
        if (page.template == PageTemplate.blog) page,
    ]..sort(byName);
    return WebsiteAdminBody(
      maxWidth: WebsiteAdminBody.column,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (guides.isNotEmpty) _heading('Páginas', pages.length),
          for (final page in pages) _row(page),
          if (guides.isNotEmpty) ...[
            const SizedBox(height: 12),
            _heading('Guías', guides.length),
            for (final page in guides) _row(page),
          ],
        ],
      ),
    );
  }

  Widget _heading(String name, int count) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: name),
              TextSpan(
                text: '  $count',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ],
          ),
          style: WebsiteEditorLook.label(context)
              .copyWith(fontWeight: FontWeight.w700),
        ),
      );

  Widget _row(WebsitePage page) {
    final colors = Theme.of(context).colorScheme;
    return WebsiteEditorRow(
      key: ValueKey<String>('website-page-${page.slug}'),
      title: page.title.isEmpty ? page.slug : page.title,
      aside: page.fullPath,
      tall: true,
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Icon(
          page.isHome
              ? Icons.home_outlined
              : page.template == PageTemplate.blog
                  ? Icons.menu_book_outlined
                  : Icons.article_outlined,
          size: 18,
          color: colors.onSurfaceVariant,
        ),
      ),
      faded: !page.isPublished,
      mark: page.isPublished ? null : _hidden(context),
      onTap: () => unawaited(_open(page)),
      actionsAlways: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.tune_rounded, size: 17),
          tooltip: 'Ajustes de ${page.title}',
          color: colors.onSurfaceVariant,
          onPressed: () => unawaited(_settings(page)),
        ),
        _menu(page),
      ],
    );
  }

  Widget _hidden(BuildContext context) {
    final accent = VinabikeThemeRoles.maybeOf(context)?.warning.accent ??
        Theme.of(context).colorScheme.tertiary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(
          'Oculta',
          style: WebsiteEditorLook.label(context)
              .copyWith(color: accent, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  Widget _menu(WebsitePage page) {
    final colors = Theme.of(context).colorScheme;
    PopupMenuItem<_PageAction> item(
      _PageAction action,
      String name, {
      bool destructive = false,
    }) =>
        PopupMenuItem<_PageAction>(
          value: action,
          height: 40,
          child: Text(
            name,
            style: WebsiteEditorLook.value(context).copyWith(
              color: destructive ? colors.error : null,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
    return PopupMenuButton<_PageAction>(
      tooltip: 'Más de ${page.title}',
      icon: Icon(
        Icons.more_horiz_rounded,
        size: 18,
        color: colors.onSurfaceVariant,
      ),
      onSelected: (action) => unawaited(_act(action, page)),
      itemBuilder: (_) => [
        item(_PageAction.settings, 'Ajustes'),
        if (!page.isHome) ...[
          item(
            _PageAction.visibility,
            page.isPublished ? 'Ocultar' : 'Mostrar',
          ),
          item(_PageAction.home, 'Usar como inicio'),
        ],
        const PopupMenuDivider(height: 9),
        item(_PageAction.copy, 'Copiar la dirección'),
        item(_PageAction.open, 'Abrir en el navegador'),
        if (!page.isSystem && !WebsitePageDialog.hasFixedAddress(page)) ...[
          const PopupMenuDivider(height: 9),
          item(_PageAction.delete, 'Eliminar', destructive: true),
        ],
      ],
    );
  }

  /// The page as a customer opens it, once the store has an address.
  String? _publicAddress(WebsitePage page) {
    final origin = WebsiteSeoSettingsAliases.normalizeHttpsOrigin(
      context.read<WebsiteService>().getSetting('store_url', ''),
    );
    return origin.isEmpty ? null : '$origin${page.fullPath}';
  }

  Future<void> _act(_PageAction action, WebsitePage page) async {
    final service = context.read<WebsiteService>();
    try {
      switch (action) {
        case _PageAction.settings:
          return _settings(page);
        case _PageAction.visibility:
          await service.togglePagePublished(page.id, !page.isPublished);
        case _PageAction.home:
          final sure = await confirmInWebsiteEditor(
            context,
            title: '¿«${page.title}» como inicio?',
            detail: 'Es lo primero que ve quien entra a la tienda.',
            action: 'Usar como inicio',
            destructive: false,
          );
          if (!sure) return;
          await service.setHomePage(page.id);
        case _PageAction.copy:
          final address = _publicAddress(page);
          if (address == null) return;
          await Clipboard.setData(ClipboardData(text: address));
          return _say('Dirección copiada');
        case _PageAction.open:
          final address = _publicAddress(page);
          if (address == null) return;
          await launchUrl(
            Uri.parse(address),
            mode: LaunchMode.externalApplication,
          );
          return;
        case _PageAction.delete:
          final sure = await confirmInWebsiteEditor(
            context,
            title: '¿Eliminar «${page.title}»?',
            detail: 'Con todo lo que tiene. No se puede deshacer.',
            action: 'Eliminar',
          );
          if (!sure) return;
          await service.deletePage(page.id);
      }
      await _load();
    } catch (error) {
      debugPrint('No se pudo cambiar la página: $error');
      _say('No se pudo cambiar la página');
    }
  }

  void _say(String words) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(words)));
  }

  Future<void> _newPage() async {
    final make = widget.onNewPage;
    if (make != null) {
      await make();
      if (mounted) await _load();
      return;
    }
    final service = context.read<WebsiteService>();
    final created = await showWebsiteEditorDialog<WebsitePage>(
      context,
      builder: (_) => WebsitePageDialog(save: service.createPage),
    );
    if (created == null || !mounted) return;
    await _load();
    if (mounted) await _open(created);
  }

  Future<void> _settings(WebsitePage page) async {
    final service = context.read<WebsiteService>();
    final saved = await showWebsiteEditorDialog<WebsitePage>(
      context,
      builder: (_) => WebsitePageDialog(
        page: page,
        save: service.updatePage,
        photo: (context, {required url, required onChanged}) =>
            WebsitePageImageField(
          url: url,
          isGuide: page.template == PageTemplate.blog,
          onPick: onChanged == null
              ? null
              : () => unawaited(_pickPhoto(context, url, onChanged)),
          onClear: onChanged == null ? null : () => onChanged(''),
        ),
      ),
    );
    if (saved != null && mounted) await _load();
  }

  /// The site's image picker, as every image of the editor is chosen.
  Future<void> _pickPhoto(
    BuildContext context,
    String current,
    ValueChanged<String> onChanged,
  ) async {
    final asset = await showWebsiteMediaPicker(
      context: context,
      currentUrl: current.isEmpty ? null : current,
    );
    final url = asset?.publicUrl.trim() ?? '';
    if (mounted && url.isNotEmpty) onChanged(url);
  }

  /// Opens [page] in the editor, keeping what is not saved of the one there.
  Future<void> _open(WebsitePage page) async {
    final open = widget.onOpenPage;
    if (open != null) return open(page);
    final editor = context.read<WebsiteEditModeProvider>();
    final samePage =
        editor.currentPageId == page.id || editor.currentPageSlug == page.slug;
    final decision = await WebsiteEditorNavigationGuard.authorize(
      context,
      intent: samePage
          ? WebsiteEditorNavigationIntent.samePage
          : WebsiteEditorNavigationIntent.switchPage,
    );
    if (!decision.isAllowed || !mounted || !decision.commit()) return;
    final path = page.isHome ? '/tienda' : '/tienda/pagina/${page.slug}';
    context.go('$path?edit=true');
  }
}
