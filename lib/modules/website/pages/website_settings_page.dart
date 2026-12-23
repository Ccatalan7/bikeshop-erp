import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/tenant.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../models/website_seo_settings_aliases.dart';
import '../services/website_service.dart';
import '../widgets/website_admin_ui.dart';
import '../widgets/website_editor_look.dart';
import '../widgets/website_media_picker.dart';

/// A part of the site's data. A page of settings holds one or several.
enum WebsiteSettingsGroup {
  store('Tienda'),
  contact('Contacto'),
  social('Redes'),
  transfer('Transferencia'),
  transferMessages('Correos de pedidos por transferencia'),
  search('En Google'),
  products('Productos en Google'),
  business('Empresa'),
  audience('Visitas');

  const WebsiteSettingsGroup(this.title);

  final String title;
}

/// What each page of the editor's settings holds of the site's data.
abstract final class WebsiteSettingsGroups {
  static const List<WebsiteSettingsGroup> store = <WebsiteSettingsGroup>[
    WebsiteSettingsGroup.store,
    WebsiteSettingsGroup.contact,
    WebsiteSettingsGroup.social,
  ];
  static const List<WebsiteSettingsGroup> payments = <WebsiteSettingsGroup>[
    WebsiteSettingsGroup.transfer,
    WebsiteSettingsGroup.transferMessages,
  ];
  static const List<WebsiteSettingsGroup> search = <WebsiteSettingsGroup>[
    WebsiteSettingsGroup.search,
    WebsiteSettingsGroup.products,
    WebsiteSettingsGroup.business,
    WebsiteSettingsGroup.audience,
  ];
}

/// One value of `website_settings` and how it is asked for.
class _Setting {
  const _Setting(
    this.key,
    this.group,
    this.label, {
    this.hint,
    this.lines = 1,
    this.wide = false,
    this.limit,
    this.keyboard,
    this.check,
  });

  final String key;
  final WebsiteSettingsGroup group;
  final String label;
  final String? hint;
  final int lines;
  final bool wide;
  final int? limit;
  final TextInputType? keyboard;
  final String? Function(String value)? check;
}

String? _needed(String value) => value.isEmpty ? 'Falta' : null;

String? _mail(String value) =>
    value.isEmpty || value.contains('@') ? null : 'No es un correo';

String? _origin(String value) {
  if (value.isEmpty) return 'Falta';
  return WebsiteSeoSettingsAliases.normalizeHttpsOrigin(value).isEmpty
      ? 'Sólo el dominio, con https'
      : null;
}

/// The shape `scripts/sync_seo_index.sh` asks of it, so a bad one is told
/// here and not when the store is built.
String? _measurement(String value) =>
    value.isEmpty || RegExp(r'^G-[A-Z0-9]+$').hasMatch(value)
        ? null
        : 'Es como G-XXXXXXXXXX';

/// Suggestions populate empty editor fields only on request. Neither the
/// storefront nor the mail worker uses these drafts as a runtime fallback.
const _transferMessages = [
  (
    key: 'received',
    label: 'Pedido recibido',
    subject: 'Recibimos su pedido',
    body: 'Gracias por elegirnos. Estamos revisando el stock. '
        'Aún no necesita transferir. Le avisaremos por correo.',
  ),
  (
    key: 'confirmed',
    label: 'Stock confirmado',
    subject: 'Su pedido está confirmado',
    body: 'Tenemos en stock todo lo que pidió. Ya puede transferir con estos '
        'datos. Si su banco le pide un correo para avisar, puede poner el que '
        'aparece aquí: así vemos su pago apenas llega. También puede enviarnos '
        'el comprobante con el número de su pedido.',
  ),
  // Vacío no sale: lo demás es obligatorio para que el sistema esté encendido.
  (
    key: 'reminder',
    label: 'Recordatorio, 4 h antes de vencer',
    subject: 'Su pedido sigue apartado',
    body:
        'Le guardamos su pedido hasta la hora que aparece aquí. Si todavía lo '
        'quiere, puede transferir con estos mismos datos. Si ya transfirió, no '
        'tiene que hacer nada más: le avisamos apenas veamos su pago.',
  ),
  (
    key: 'missing',
    label: 'Falta stock',
    subject: 'Nos falta stock para su pedido',
    body: 'Lo sentimos. Nos falta parte de su pedido. '
        'Por ahora no hace falta transferir. Le escribiremos para ver las opciones.',
  ),
  (
    key: 'paid',
    label: 'Pago confirmado',
    subject: 'Su compra está confirmada',
    body: 'Recibimos su pago. Muchas gracias por su compra. Estamos preparando '
        'su pedido para enviarlo y le avisaremos por correo cuando salga.',
  ),
  (
    key: 'ready',
    label: 'Retiro',
    subject: 'Su compra está confirmada y lista para retirar',
    body: 'Recibimos su pago. Muchas gracias por su compra. Ya puede retirar '
        'su pedido en la tienda. Si necesita coordinar el retiro, puede '
        'responder este correo.',
  ),
];

/// Everything this page writes. What the company's own record writes
/// ([_companyOwnedSeoFields]) is not here: it is shown, and changed there.
final List<_Setting> _settings = [
  ..._baseSettings,
  const _Setting(
    'payment_transfer_checkout',
    WebsiteSettingsGroup.transferMessages,
    'Al elegir transferencia en la tienda',
    wide: true,
    limit: 180,
  ),
  for (final message in _transferMessages) ...[
    _Setting(
      'payment_transfer_${message.key}_subject',
      WebsiteSettingsGroup.transferMessages,
      '${message.label} · Asunto',
      wide: true,
      limit: 110,
    ),
    _Setting(
      'payment_transfer_${message.key}_body',
      WebsiteSettingsGroup.transferMessages,
      '${message.label} · Mensaje',
      lines: 3,
      wide: true,
      limit: 800,
    ),
  ],
];

const List<_Setting> _baseSettings = [
  _Setting('store_name', WebsiteSettingsGroup.store, 'Nombre', check: _needed),
  _Setting(
    'store_url',
    WebsiteSettingsGroup.store,
    'Dirección web',
    hint: 'https://',
    keyboard: TextInputType.url,
    check: _origin,
  ),
  _Setting(
    'store_description',
    WebsiteSettingsGroup.store,
    'Descripción',
    lines: 2,
    wide: true,
  ),
  _Setting(
    'contact_email',
    WebsiteSettingsGroup.contact,
    'Correo',
    keyboard: TextInputType.emailAddress,
    check: _mail,
  ),
  _Setting(
    'contact_phone',
    WebsiteSettingsGroup.contact,
    'Teléfono',
    hint: '+56',
    keyboard: TextInputType.phone,
  ),
  _Setting(
    'whatsapp',
    WebsiteSettingsGroup.contact,
    'WhatsApp',
    hint: '+56 9',
    keyboard: TextInputType.phone,
  ),
  _Setting(
    'contact_address',
    WebsiteSettingsGroup.contact,
    'Dirección',
    hint: 'Calle, número, ciudad',
  ),
  _Setting(
    'instagram',
    WebsiteSettingsGroup.social,
    'Instagram',
    hint: 'Usuario o dirección',
  ),
  _Setting(
    'facebook',
    WebsiteSettingsGroup.social,
    'Facebook',
    hint: 'Usuario o dirección',
  ),
  _Setting(
    'twitter',
    WebsiteSettingsGroup.social,
    'X',
    hint: 'Usuario o dirección',
  ),
  _Setting(
    'youtube',
    WebsiteSettingsGroup.social,
    'YouTube',
    hint: 'Canal o dirección',
  ),
  _Setting(
    'payment_transfer_bank_name',
    WebsiteSettingsGroup.transfer,
    'Banco',
  ),
  _Setting(
    'payment_transfer_account_type',
    WebsiteSettingsGroup.transfer,
    'Tipo de cuenta',
  ),
  _Setting(
    'payment_transfer_account_number',
    WebsiteSettingsGroup.transfer,
    'Número de cuenta',
  ),
  _Setting(
    'payment_transfer_account_holder',
    WebsiteSettingsGroup.transfer,
    'Titular',
  ),
  _Setting('payment_transfer_rut', WebsiteSettingsGroup.transfer, 'RUT'),
  _Setting(
    'payment_transfer_contact_email',
    WebsiteSettingsGroup.transfer,
    'Correo para el comprobante',
    keyboard: TextInputType.emailAddress,
    check: _mail,
  ),
  _Setting(
    'payment_transfer_instructions',
    WebsiteSettingsGroup.transfer,
    'Indicaciones para el cliente',
    lines: 2,
    wide: true,
  ),
  _Setting(
    'seo_meta_title',
    WebsiteSettingsGroup.search,
    'Título',
    wide: true,
    limit: 60,
  ),
  _Setting(
    'seo_meta_description',
    WebsiteSettingsGroup.search,
    'Descripción',
    lines: 3,
    wide: true,
    limit: 165,
  ),
  _Setting(
    'seo_product_title_template',
    WebsiteSettingsGroup.products,
    'Título',
    wide: true,
  ),
  _Setting(
    'seo_product_description_template',
    WebsiteSettingsGroup.products,
    'Descripción',
    lines: 2,
    wide: true,
  ),
  _Setting(
    'seo_ga_id',
    WebsiteSettingsGroup.audience,
    'Google Analytics',
    hint: 'G-XXXXXXXXXX',
    check: _measurement,
  ),
  _Setting('seo_fb_pixel_id', WebsiteSettingsGroup.audience, 'Meta Pixel'),
];

/// The photo a shared link of the site shows.
const String _shareImageKey = 'seo_og_image';

/// What the company's record keeps and `CompanyProfileService` writes into
/// the site's settings every time it is saved: changing it here would make
/// a second writer whose cleared values the first one brings back.
const List<({String key, String label})> _companyOwnedSeoFields = [
  (key: 'business_legal_name', label: 'Razón social'),
  (key: 'business_tax_id', label: 'RUT'),
  (key: 'seo_address_street', label: 'Calle'),
  (key: 'seo_address_city', label: 'Ciudad'),
  (key: 'seo_address_region', label: 'Región'),
  (key: 'seo_address_postal', label: 'Código postal'),
  (key: 'seo_address_country', label: 'País'),
];

/// What a template of the products' texts can name.
const String _templateWords =
    '{product_name}  {store_name}  {product_brand}  {product_price}  '
    '{product_sku}  {product_description}';

/// The data of the site: the store, how it is reached, how it is paid by
/// transfer and how it reads in Google. [groups] says which of them.
class WebsiteSettingsPage extends StatefulWidget {
  const WebsiteSettingsPage({
    super.key,
    this.embedded = false,
    this.title = 'Configuración del sitio',
    this.groups = WebsiteSettingsGroup.values,
    this.actions = const <Widget>[],
  });

  final bool embedded;
  final String title;
  final List<WebsiteSettingsGroup> groups;

  /// What can be done from its heading, by whoever shows it.
  final List<Widget> actions;

  @override
  State<WebsiteSettingsPage> createState() => _WebsiteSettingsPageState();
}

class _WebsiteSettingsPageState extends State<WebsiteSettingsPage> {
  /// What was written and not saved yet, by tenant and key: another page of
  /// the settings can be opened and come back to it as it was left.
  static final Map<String, Map<String, String>> _unsaved =
      <String, Map<String, String>>{};

  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final GlobalKey _searchSection = GlobalKey();

  late final List<_Setting> _shown = [
    for (final setting in _settings)
      if (widget.groups.contains(setting.group)) setting,
  ];
  late final Map<String, TextEditingController> _texts = {
    for (final setting in _shown) setting.key: TextEditingController(),
  };

  /// What each one was when it was read: what is not this is not saved.
  final Map<String, String> _read = <String, String>{};

  String _shareImage = '';
  Map<String, String> _company = const <String, String>{};
  String _tenantId = '';
  bool _loading = true;
  bool _failed = false;
  bool _saving = false;
  String? _error;

  bool get _holdsSearch => widget.groups.contains(WebsiteSettingsGroup.search);

  @override
  void initState() {
    super.initState();
    for (final MapEntry(:key, value: text) in _texts.entries) {
      text.addListener(() => _changed(key, text.text));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _drafts =>
      _unsaved.putIfAbsent(_tenantId, () => <String, String>{});

  /// What is written here and is not what was read. What was not read is
  /// not a change: an empty field would be saved over what it holds.
  Map<String, String> get _changes => {
        for (final setting in _shown)
          if (_read[setting.key] case final was?
              when _texts[setting.key]!.text.trim() != was)
            setting.key: _texts[setting.key]!.text.trim(),
        if (_read[_shareImageKey] case final was?
            when _holdsSearch && _shareImage != was)
          _shareImageKey: _shareImage,
      };

  void _changed(String key, String value) {
    if (_loading) return;
    if (value.trim() == _read[key]) {
      _drafts.remove(key);
    } else {
      _drafts[key] = value;
    }
    setState(() => _error = null);
  }

  Future<void> _load() async {
    final service = context.read<WebsiteService>();
    final tenants = context.read<TenantService>();
    var failed = false;
    try {
      await service.loadSettings();
      final row = await tenants.getCurrentTenant();
      if (!mounted) return;
      final tenant = row == null ? null : Tenant.fromJson(row);
      _tenantId = tenant?.id ?? '';
      _show(service, tenant);
    } catch (error) {
      debugPrint('No se leyeron los ajustes del sitio: $error');
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = failed;
    });
    if (failed) return;
    final asked = GoRouter.maybeOf(context) == null
        ? null
        : GoRouterState.of(context).uri.queryParameters['section'];
    if (asked != 'seo') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _searchSection.currentContext;
      if (!mounted || target == null) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  /// Puts in the fields what [service] holds, and over it what was left
  /// written and not saved.
  void _show(WebsiteService service, Tenant? tenant) {
    String read(_Setting setting) {
      final saved = service.getSetting(setting.key, '').trim();
      if (saved.isNotEmpty) return saved;
      // What the store draws while it has none of its own.
      return switch (setting.key) {
        'store_name' => tenant?.shopName ?? '',
        'store_url' => switch (tenant?.subdomain) {
            final String name when name.isNotEmpty =>
              'https://$name.bikeshop-erp.app',
            _ => '',
          },
        'contact_email' => tenant?.ownerEmail ?? '',
        'seo_meta_title' => service.getSetting('meta_title', ''),
        'seo_meta_description' => service.getSetting('meta_description', ''),
        'seo_product_title_template' => '{product_name} | {store_name}',
        'seo_product_description_template' => '{product_description}',
        _ => '',
      };
    }

    for (final setting in _shown) {
      final value = read(setting);
      _read[setting.key] = value;
      _texts[setting.key]!.text = _drafts[setting.key] ?? value;
    }
    _read[_shareImageKey] = service.getSetting(_shareImageKey, '').trim();
    _shareImage = _drafts[_shareImageKey] ?? _read[_shareImageKey]!;
    _company = {
      for (final field in _companyOwnedSeoFields)
        field.key: field.key == 'seo_address_city'
            ? service.getSetting(
                'seo_address_city',
                service.getSetting('seo_address_locality', ''),
              )
            : service.getSetting(field.key, ''),
    };
  }

  void _discard() {
    for (final setting in _shown) {
      _drafts.remove(setting.key);
      _texts[setting.key]!.text = _read[setting.key] ?? '';
    }
    if (_holdsSearch) _drafts.remove(_shareImageKey);
    setState(() {
      if (_holdsSearch) _shareImage = _read[_shareImageKey] ?? '';
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving || !(_form.currentState?.validate() ?? false)) return;
    // Only what was changed: another place of the editor writes some of
    // these too, and what was read here may no longer be what it wrote.
    final changes = _changes;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<WebsiteService>().saveSettings(changes);
      if (!mounted) return;
      setState(() {
        _read.addAll(changes);
        changes.keys.forEach(_drafts.remove);
      });
    } catch (error) {
      debugPrint('No se guardaron los ajustes del sitio: $error');
      if (mounted) setState(() => _error = 'No se pudo guardar');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => WebsiteAdminShell(
        embedded: widget.embedded,
        title: widget.title,
        column: WebsiteAdminBody.column,
        actions: widget.actions,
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
                : _fields(),
      );

  Widget _fields() => Stack(
        children: [
          Form(
            key: _form,
            child: WebsiteAdminBody(
              maxWidth: WebsiteAdminBody.column,
              padding: EdgeInsets.fromLTRB(
                WebsiteAdminBody.gutterOf(context),
                0,
                WebsiteAdminBody.gutterOf(context),
                96,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (at, group) in widget.groups.indexed)
                    WebsiteAdminSection(
                      key: group == WebsiteSettingsGroup.search
                          ? _searchSection
                          : null,
                      title: group.title,
                      first: at == 0,
                      child: _group(group),
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: WebsiteAdminSaveBar(
              visible: _changes.isNotEmpty,
              saving: _saving,
              error: _error,
              onSave: () => unawaited(_save()),
              onDiscard: _discard,
            ),
          ),
        ],
      );

  Widget _group(WebsiteSettingsGroup group) {
    final fields = [
      for (final setting in _shown)
        if (setting.group == group)
          (field: _field(setting), wide: setting.wide),
    ];
    return switch (group) {
      WebsiteSettingsGroup.search => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WebsiteAdminFields(fields: fields),
            const SizedBox(height: 18),
            _searchResult(),
            const SizedBox(height: 22),
            Text('Foto al compartir', style: WebsiteEditorLook.label(context)),
            const SizedBox(height: 8),
            WebsiteImagePickerField(
              currentUrl: _shareImage.isEmpty ? null : _shareImage,
              enableBackgroundRemoval: false,
              onChanged: (url) => _setShareImage(url.trim()),
            ),
          ],
        ),
      WebsiteSettingsGroup.products => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WebsiteAdminFields(fields: fields),
            const SizedBox(height: 10),
            SelectableText(
              _templateWords,
              style: WebsiteEditorLook.label(context),
            ),
          ],
        ),
      WebsiteSettingsGroup.business => _business(),
      WebsiteSettingsGroup.transferMessages => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'El número de pedido se agrega al asunto. La cuenta y el correo '
              'para el comprobante van en Stock confirmado y en Recordatorio. '
              'El recordatorio es opcional: vacío, no se envía. Los demás '
              'también se muestran en la página del pedido.',
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _suggestMessages,
              child: const Text('Completar textos vacíos con sugerencias'),
            ),
            const SizedBox(height: 16),
            WebsiteAdminFields(fields: fields),
          ],
        ),
      _ => WebsiteAdminFields(fields: fields),
    };
  }

  void _suggestMessages() {
    final checkout = _texts['payment_transfer_checkout']!;
    if (checkout.text.trim().isEmpty) {
      checkout.text = 'Primero revisaremos el stock. Cuando esté confirmado, '
          'le enviaremos los datos para transferir por correo.';
    }
    for (final message in _transferMessages) {
      final prefix = 'payment_transfer_${message.key}';
      final subject = _texts['${prefix}_subject']!;
      final body = _texts['${prefix}_body']!;
      if (subject.text.trim().isEmpty) subject.text = message.subject;
      if (body.text.trim().isEmpty) body.text = message.body;
    }
  }

  void _setShareImage(String url) {
    _drafts[_shareImageKey] = url;
    if (url == _read[_shareImageKey]) _drafts.remove(_shareImageKey);
    setState(() {
      _shareImage = url;
      _error = null;
    });
  }

  Widget _field(_Setting setting) => WebsiteAdminField(
        fieldKey: ValueKey<String>('website-setting-${setting.key}'),
        label: setting.label,
        controller: _texts[setting.key]!,
        hint: setting.key == 'payment_transfer_contact_email'
            ? context.read<WebsiteService>().getSetting('contact_email')
            : setting.hint,
        lines: setting.lines,
        limit: setting.limit,
        keyboard: setting.keyboard,
        check: setting.check,
      );

  /// What the company's record says of itself to Google.
  Widget _business() {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final field in _companyOwnedSeoFields)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 120,
                  child: Text(
                    field.label,
                    style:
                        WebsiteEditorLook.label(context).copyWith(height: 1.5),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: switch ((_company[field.key] ?? '').trim()) {
                    '' => Text(
                        'Sin definir',
                        style: WebsiteEditorLook.value(context)
                            .copyWith(color: colors.error),
                      ),
                    final value => Text(
                        value,
                        style: WebsiteEditorLook.value(context),
                      ),
                  },
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        OutlinedButton(
          onPressed: () => context.push('/settings/company'),
          child: const Text('Editar empresa'),
        ),
      ],
    );
  }

  /// The site as Google lists it, with what is written.
  Widget _searchResult() {
    String now(String key) => (_texts[key]?.text ??
            context.read<WebsiteService>().getSetting(key, ''))
        .trim();
    final title = now('seo_meta_title');
    final name = now('store_name');
    final description = now('seo_meta_description');
    final address = now('store_url');
    return Semantics(
      label: 'Cómo se ve en Google',
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: const TextStyle(color: Color(0xFF202124), fontSize: 13),
            ),
            Text(
              address,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF4D5156), fontSize: 12),
            ),
            const SizedBox(height: 6),
            Text(
              title.isEmpty ? name : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF1A0DAB),
                fontSize: 19,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              description.isEmpty ? now('store_description') : description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF4D5156),
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
