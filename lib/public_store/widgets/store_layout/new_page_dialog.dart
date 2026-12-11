part of '../public_store_layout.dart';

/// «Nueva página»: its name, its address and whether it is a guide.
class _NewPageDialog extends StatefulWidget {
  const _NewPageDialog({required this.create});

  /// Creates it. What goes wrong is told here, where it can be tried again.
  final Future<WebsitePage> Function({
    required String title,
    required String slug,
    required PageTemplate template,
  }) create;

  /// The address a page of this [name] takes.
  static String slugOf(String name) => name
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

  @override
  State<_NewPageDialog> createState() => _NewPageDialogState();
}

class _NewPageDialogState extends State<_NewPageDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _address = TextEditingController();

  /// Until it is written by hand the address is the name's.
  bool _ownAddress = false;
  PageTemplate _template = PageTemplate.defaultTemplate;
  bool _creating = false;
  String? _error;

  String get _slug => _NewPageDialog.slugOf(_address.text);

  bool get _ready =>
      !_creating && _name.text.trim().isNotEmpty && _slug.isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_ready) return;
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final page = await widget.create(
        title: _name.text.trim(),
        slug: _slug,
        template: _template,
      );
      if (mounted) Navigator.of(context).pop(page);
    } catch (error) {
      debugPrint('No se pudo crear la página: $error');
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = switch (error) {
          PostgrestException(code: '23505') =>
            'Otra página ya tiene esa dirección',
          WebsiteEditorWriteSupersededException() =>
            'La sesión del editor cambió',
          _ => 'No se pudo crear la página',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final guide = _template == PageTemplate.blog;
    return WebsiteEditorDialog(
      title: 'Nueva página',
      width: 420,
      closable: !_creating,
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey('website-new-page-create'),
          onPressed: _ready ? () => unawaited(_create()) : null,
          child: Text(_creating ? 'Creando' : 'Crear'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Nombre', style: WebsiteEditorLook.label(context)),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('website-new-page-name'),
            controller: _name,
            autofocus: true,
            style: WebsiteEditorLook.value(context),
            textCapitalization: TextCapitalization.sentences,
            decoration: WebsiteEditorLook.input(context),
            onChanged: (name) => setState(() {
              if (!_ownAddress) _address.text = _NewPageDialog.slugOf(name);
            }),
            onSubmitted: (_) => unawaited(_create()),
          ),
          const SizedBox(height: 14),
          Text('Dirección', style: WebsiteEditorLook.label(context)),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('website-new-page-address'),
            controller: _address,
            style: WebsiteEditorLook.value(context),
            decoration: WebsiteEditorLook.input(context).copyWith(
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 12, right: 2),
                child: Text(
                  guide ? '/guias/' : '/pagina/',
                  style: WebsiteEditorLook.value(context).copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              prefixIconConstraints: const BoxConstraints(),
            ),
            onChanged: (_) => setState(() => _ownAddress = true),
            onSubmitted: (_) => unawaited(_create()),
          ),
          const SizedBox(height: 16),
          VbSegmented<PageTemplate>(
            groupLabel: 'Qué es',
            value: _template,
            options: const [
              VbSegmentedOption(
                value: PageTemplate.defaultTemplate,
                label: 'Página',
              ),
              VbSegmentedOption(value: PageTemplate.blog, label: 'Guía'),
            ],
            onChanged: (template) => setState(() => _template = template),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 14),
            Text(
              error,
              style: WebsiteEditorLook.value(context).copyWith(
                color: colors.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
