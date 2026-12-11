import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../shared/widgets/vb_segmented.dart';
import '../models/website_editor_capability.dart';
import '../models/website_page_models.dart';
import 'website_editor_dialog.dart';
import 'website_editor_look.dart';

/// Draws the control of a page's photo: [url] is the one it has («» for
/// none) and [onChanged] takes the one chosen, null while the page saves.
typedef WebsitePagePhotoBuilder = Widget Function(
  BuildContext context, {
  required String url,
  required ValueChanged<String>? onChanged,
});

/// A page of the site: a new one's name, address and kind; and of one there
/// is, also how it reads in Google, its photo and whether a customer sees it.
class WebsitePageDialog extends StatefulWidget {
  const WebsitePageDialog({
    super.key,
    required this.save,
    this.page,
    this.photo,
  });

  /// Null for a new one.
  final WebsitePage? page;

  /// Keeps it. What goes wrong is told here, where it can be tried again.
  final Future<WebsitePage> Function(WebsitePage page) save;

  final WebsitePagePhotoBuilder? photo;

  /// The address a page of this [name] takes.
  static String addressOf(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'[áàäâ]'), 'a')
      .replaceAll(RegExp(r'[éèëê]'), 'e')
      .replaceAll(RegExp(r'[íìïî]'), 'i')
      .replaceAll(RegExp(r'[óòöô]'), 'o')
      .replaceAll(RegExp(r'[úùüû]'), 'u')
      .replaceAll('ñ', 'n')
      .replaceAll(RegExp(r'[^a-z0-9\s-]'), '')
      .replaceAll(RegExp(r'\s+'), '-')
      .replaceAll(RegExp(r'-+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');

  /// Whether the store itself leads to [page] by its address, so changing it
  /// would leave that address without a page (`/contacto`, `/nosotros`…).
  static bool hasFixedAddress(WebsitePage page) {
    final path = page.fullPath;
    return !path.startsWith('/pagina/') &&
        !(page.template == PageTemplate.blog && path.startsWith('/guias/'));
  }

  @override
  State<WebsitePageDialog> createState() => _WebsitePageDialogState();
}

class _WebsitePageDialogState extends State<WebsitePageDialog> {
  late final WebsitePage? _page = widget.page;
  late final TextEditingController _name =
      TextEditingController(text: _page?.title ?? '');
  late final TextEditingController _address =
      TextEditingController(text: _page?.slug ?? '');
  late final TextEditingController _googleTitle =
      TextEditingController(text: _page?.metaTitle ?? '');
  late final TextEditingController _googleText =
      TextEditingController(text: _page?.metaDescription ?? '');
  late PageTemplate _template = _page?.template ?? PageTemplate.defaultTemplate;
  late bool _visible = _page?.isPublished ?? true;
  late String _photo = _page?.ogImageUrl?.trim() ?? '';

  /// Until it is written by hand, a new page's address is its name's.
  late bool _ownAddress = _page != null;
  late final bool _fixed =
      _page != null && WebsitePageDialog.hasFixedAddress(_page);
  bool _saving = false;
  String? _error;

  String get _slug =>
      _fixed ? _page!.slug : WebsitePageDialog.addressOf(_address.text);

  bool get _ready =>
      !_saving && _name.text.trim().isNotEmpty && _slug.isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _googleTitle.dispose();
    _googleText.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_ready) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? text(TextEditingController controller) {
      final value = controller.text.trim();
      return value.isEmpty ? null : value;
    }

    try {
      final saved = await widget.save(
        WebsitePage(
          id: _page?.id ?? '',
          tenantId: _page?.tenantId ?? '',
          slug: _slug,
          title: _name.text.trim(),
          metaTitle: text(_googleTitle),
          metaDescription: text(_googleText),
          metaKeywords: _page?.metaKeywords,
          // The photo shown here, so «Quitar» clears it and an unrelated
          // change keeps it.
          ogImageUrl: _photo.isEmpty ? null : _photo,
          isPublished: _visible,
          isHome: _page?.isHome ?? false,
          isSystem: _page?.isSystem ?? false,
          template: _template,
          publishedAt: _page?.publishedAt,
          createdAt: _page?.createdAt ?? DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      if (mounted) Navigator.of(context).pop(saved);
    } catch (error) {
      debugPrint('No se pudo guardar la página: $error');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = switch (error) {
          PostgrestException(code: '23505') =>
            'Otra página ya tiene esa dirección',
          WebsiteEditorWriteSupersededException() =>
            'La sesión del editor cambió',
          _ => _page == null
              ? 'No se pudo crear la página'
              : 'No se pudo guardar la página',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return WebsiteEditorDialog(
      title: page?.title ?? 'Nueva página',
      width: page == null ? 420 : 520,
      closable: !_saving,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: ValueKey<String>(
            page == null ? 'website-new-page-create' : 'website-page-save',
          ),
          onPressed: _ready ? () => unawaited(_save()) : null,
          child: Text(
            page == null
                ? (_saving ? 'Creando' : 'Crear')
                : (_saving ? 'Guardando' : 'Guardar'),
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _named(
            'Nombre',
            TextField(
              key: const ValueKey<String>('website-new-page-name'),
              controller: _name,
              autofocus: page == null,
              style: WebsiteEditorLook.value(context),
              textCapitalization: TextCapitalization.sentences,
              decoration: WebsiteEditorLook.input(context),
              onChanged: (name) => setState(() {
                if (!_ownAddress) {
                  _address.text = WebsitePageDialog.addressOf(name);
                }
              }),
              onSubmitted: (_) => unawaited(_save()),
            ),
          ),
          const SizedBox(height: 14),
          _named('Dirección', _addressField(context)),
          if (!_fixed) ...[
            const SizedBox(height: 16),
            VbSegmented<PageTemplate>(
              groupLabel: 'Qué es',
              value: _template == PageTemplate.blog
                  ? PageTemplate.blog
                  : PageTemplate.defaultTemplate,
              options: const [
                VbSegmentedOption(
                  value: PageTemplate.defaultTemplate,
                  label: 'Página',
                ),
                VbSegmentedOption(value: PageTemplate.blog, label: 'Guía'),
              ],
              onChanged: (template) => setState(() => _template = template),
            ),
          ],
          if (page != null) ..._ofOneThere(context),
          if (_error case final error?) ...[
            const SizedBox(height: 14),
            Text(
              error,
              style: WebsiteEditorLook.value(context).copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _named(String name, Widget field, {Widget? aside}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(name, style: WebsiteEditorLook.label(context)),
              ),
              if (aside != null) aside,
            ],
          ),
          const SizedBox(height: 6),
          field,
        ],
      );

  Widget _addressField(BuildContext context) {
    final muted = WebsiteEditorLook.value(context).copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    if (_fixed) {
      return InputDecorator(
        decoration: WebsiteEditorLook.input(context),
        child: SelectableText(_page!.fullPath, style: muted),
      );
    }
    return TextField(
      key: const ValueKey<String>('website-new-page-address'),
      controller: _address,
      style: WebsiteEditorLook.value(context),
      decoration: WebsiteEditorLook.input(context).copyWith(
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 12, right: 2),
          child: Text(
            _template == PageTemplate.blog ? '/guias/' : '/pagina/',
            style: muted,
          ),
        ),
        prefixIconConstraints: const BoxConstraints(),
      ),
      onChanged: (_) => setState(() => _ownAddress = true),
      onSubmitted: (_) => unawaited(_save()),
    );
  }

  List<Widget> _ofOneThere(BuildContext context) => [
        const SizedBox(height: 22),
        Text(
          'En Google',
          style: WebsiteEditorLook.value(context)
              .copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        _named(
          'Título',
          TextField(
            key: const ValueKey<String>('website-page-google-title'),
            controller: _googleTitle,
            style: WebsiteEditorLook.value(context),
            decoration:
                WebsiteEditorLook.input(context, hint: _name.text.trim()),
          ),
          aside: _count(_googleTitle, 60),
        ),
        const SizedBox(height: 14),
        _named(
          'Descripción',
          TextField(
            key: const ValueKey<String>('website-page-google-text'),
            controller: _googleText,
            style: WebsiteEditorLook.value(context),
            minLines: 2,
            maxLines: 4,
            decoration: WebsiteEditorLook.input(context),
          ),
          aside: _count(_googleText, 160),
        ),
        if (widget.photo case final photo?) ...[
          const SizedBox(height: 14),
          photo(
            context,
            url: _photo,
            onChanged: _saving
                ? null
                : (url) {
                    if (mounted) setState(() => _photo = url);
                  },
          ),
        ],
        if (!(_page?.isHome ?? false)) ...[
          const SizedBox(height: 14),
          SwitchListTile(
            key: const ValueKey<String>('website-page-visible'),
            value: _visible,
            onChanged: _saving
                ? null
                : (visible) => setState(() => _visible = visible),
            title: Text('Visible', style: WebsiteEditorLook.value(context)),
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ],
      ];

  /// How long what is written is, of how long it reads whole in Google.
  Widget _count(TextEditingController controller, int limit) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final length = value.text.characters.length;
          return Text(
            '$length / $limit',
            style: WebsiteEditorLook.label(context).copyWith(
              color:
                  length > limit ? Theme.of(context).colorScheme.error : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );
        },
      );
}
