import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:jaspr/server.dart';
import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_anchor.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_price.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_product_page_template.dart';
import 'package:vinabike_public_core/modules/website/models/website_schedule.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';
import 'package:vinabike_public_core/public_store/models/android_download_words.dart';
import 'package:vinabike_public_core/public_store/models/customer_chat_words.dart';
import 'package:vinabike_public_core/public_store/models/public_product_question.dart';
import 'package:vinabike_public_core/public_store/models/customer_portal_presentation.dart';
import 'package:vinabike_public_core/public_store/models/portal_time_zone.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';
import 'package:vinabike_public_core/public_store/utils/product_url.dart';
import 'package:vinabike_public_core/shared/utils/auth_input_validation.dart';
import 'package:vinabike_public_core/shared/models/product.dart';
import 'package:vinabike_storefront_html/src/website_collage_view.dart'
    show collageCss;
import 'package:vinabike_storefront_html/src/website_ribbon_view.dart'
    show ribbonCss;
import 'package:vinabike_storefront_html/storefront_html.dart';

const _tenant = '5443b130-cc28-45af-a420-cd500b288890';

/// Session tokens as the handler accepts them (40 characters or more).
const _sessionToken = 'sesion-del-equipo-0000000000000000000000000';
const _expiredToken = 'sesion-vencida-000000000000000000000000000000';

/// A customer's saved address, as `customer_addresses` returns it.
const _addressRow = <String, Object?>{
  'id': 'ad000000-0000-4000-8000-000000000001',
  'customer_id': '7e570000-0000-4000-8000-0000000000ab',
  'tenant_id': _tenant,
  'label': 'Casa',
  'recipient_name': 'Ana Prueba',
  'phone': '+56 9 1234 5678',
  'street_address': 'Avenida Libertad',
  'street_number': '1234',
  'apartment': null,
  'comuna': 'Viña del Mar',
  'city': 'Viña del Mar',
  'region': 'Valparaíso',
  'postal_code': null,
  'additional_info': null,
  'is_default': true,
  'created_at': '2026-02-01T00:00:00Z',
  'updated_at': '2026-02-01T00:00:00Z',
};
const _parent = 'c0000000-0000-4000-8000-000000000001';
const _child = 'c0000000-0000-4000-8000-000000000002';
const _hidden = 'c0000000-0000-4000-8000-000000000003';
const _draftPage = 'd0000000-0000-4000-8000-000000000009';
const _brandA = 'b0000000-0000-4000-8000-00000000000a';
const _brandB = 'b0000000-0000-4000-8000-00000000000b';

Map<String, dynamic> _shell() => {
  'settings': {
    'store_name': 'Viñabike',
    'theme_primary_color': '4279385960',
    'contact_address': 'Alvarez 32, Viña del Mar',
    'business_hours_json': jsonEncode([
      {'day': 'MONDAY', 'opens': '10:30', 'closes': '19:00'},
    ]),
  },
  'navigation': [
    {
      'id': 'n1',
      'menu_location': 'header',
      'label': 'Horquillas',
      'link_type': 'category',
      'link_value': _child,
      'order_index': 1,
    },
    {
      'id': 'n2',
      'menu_location': 'header',
      'label': 'Página borrador',
      'link_type': 'page',
      'link_value': _draftPage,
      'order_index': 2,
    },
    {
      'id': 'n3',
      'menu_location': 'header',
      'label': 'Contacto',
      'link_type': 'page',
      'link_value': 'p1',
      'order_index': 3,
    },
  ],
  'pages': [
    {'id': 'p1', 'slug': 'contacto', 'is_home': false, 'title': 'Contacto'},
  ],
  'categories': [
    {
      'id': _parent,
      'name': 'Componentes',
      'parent_id': null,
      'full_path': 'Componentes',
      'show_on_website': true,
    },
    {
      'id': _child,
      'name': 'Horquillas',
      'parent_id': _parent,
      'full_path': 'Componentes > Horquillas',
      'show_on_website': true,
    },
    {
      'id': _hidden,
      'name': 'Interna',
      'parent_id': null,
      'full_path': 'Interna',
      'show_on_website': false,
    },
  ],
  'shipping_tiers': [
    {
      'shipping_gross': 6990,
      'estimated_min_business_days': 3,
      'estimated_max_business_days': 12,
    },
  ],
};

Map<String, dynamic> _product({
  String name = 'Horquilla Suntour 29 Auron 35',
  String sku = 'H911',
}) => {
  'id': '6f1d2a3e-0000-4000-8000-000000000911',
  'tenant_id': _tenant,
  'name': name,
  'sku': sku,
  'price': 550000,
  'stock_quantity': 2,
  'inventory_qty': 2,
  'track_stock': true,
  'is_active': true,
  'is_published': true,
  'show_on_website': true,
  'image_urls': ['https://example.invalid/h911.jpg'],
  'category_id': _child,
  'brand_id': 'b1',
  'model': 'AURON35 Boost EQ',
};

Map<String, dynamic> _page({Map<String, dynamic>? product}) => {
  'product': product ?? _product(),
  'brand_rows': [
    {'id': 'b1', 'name': 'Suntour', 'tenant_id': null, 'is_active': true},
  ],
  'specs': [
    {
      'section_key': 'medidas',
      'section_sort_order': 1,
      'field_sort_order': 1,
      'spec_key': 'travel_mm',
      'spec_label': 'Recorrido',
      'display_value': '160',
      'unit': 'mm',
      'data_type': 'number',
    },
  ],
  'related': [
    {
      ..._product(name: 'Horquilla vecina', sku: 'H912'),
      'id': '6f1d2a3e-0000-4000-8000-000000000912',
    },
  ],
};

/// The product's canonical path, which the page answers without a redirect.
String _canonical([Map<String, dynamic>? product]) =>
    publicProductPath(Product.fromJson(product ?? _product()));

/// What a visitor pays today for each of [ids] among [rows]
/// (`WebsiteCatalogPrice.priceOfRow`).
Map<String, double> _pricesOf(List<Object?> rows, List<String> ids) {
  final prices = <String, double>{};
  for (final row in rows) {
    if (row is! Map || !ids.contains(row['id'])) continue;
    final price = WebsiteCatalogPrice.priceOfRow(
      Map<String, dynamic>.from(row),
    );
    if (price != null) prices[row['id'].toString()] = price;
  }
  return prices;
}

class _FakeReads implements PublicReads {
  _FakeReads({
    this.page,
    this.fail = false,
    this.busy = false,
    this.canEdit = true,
    Map<String, dynamic>? shell,
    this.products = const [],
    this.brandRows = const [],
    this.thumbnails = const [],
    this.facets = const [],
    this.aliases = const {},
    this.byId = const {},
    this.policyRows = const [],
    this.homeRow,
    this.editorPages = const {},
    this.lists = const {},
    this.payments,
    this.orders = const {},
    this.quotes = const {},
    this.portal,
    this.writeOk = true,
    this.auth = const {},
    this.storage = const {},
    this.chats,
    this.chatAnswers = const {},
    this.fits = const {},
    this.retired = const {},
  }) : shellJson = shell;

  /// What `get_public_retired_product_v1` answers for each code, completed
  /// as the reads complete it ([RetiredProductReads]).
  final Map<String, RetiredProductReads> retired;

  /// What `get_public_product_fits_v1` answers for each product: the tubes
  /// that fit it, in that order.
  final Map<String, List<String>> fits;

  /// What `customerChats` answers; null refuses the session.
  final CustomerChatReads? chats;

  /// What each chat command answers; a [PublicReadException] is thrown.
  final Map<String, Object?> chatAnswers;

  /// The chat's reads and writes, as asked.
  final chatCalls = <(String, Map<String, Object?>)>[];

  /// What [recordSearchMiss] was given.
  final misses = <String>[];
  Object? missFailure;

  /// Private Storage objects by `<bucket>/<path>`: their bytes, or the
  /// `statusCode` Storage refuses to sign them with.
  final Map<String, Object> storage;

  /// Every object signed, with how long its link lasts.
  final signed = <(String, int)>[];

  /// What `customerPortal` answers; null refuses the session.
  final CustomerPortalReads? portal;

  /// Whether `customerWrite` writes a row.
  final bool writeOk;

  /// What Auth answers each call (200 when absent); null throws as a
  /// connection that failed.
  final Map<CustomerAuthCall, CustomerAuthAnswer?> auth;

  /// Every write and Auth call, as sent.
  final writes = <Map<String, Object?>>[];
  final authCalls = <(CustomerAuthCall, Map<String, Object?>?)>[];

  final Map<String, dynamic>? page;
  final bool fail;

  /// The database had no turn in time ([DatabaseGate]).
  final bool busy;

  /// What `can_edit_tenant_settings` answers for the editor's session;
  /// null when Supabase refuses the session.
  final bool? canEdit;
  final Map<String, dynamic>? shellJson;
  final List<Object?> products;
  final List<Object?> brandRows;
  final List<Object?> thumbnails;

  /// What the facet read answers; null when it failed.
  final List<Object?>? facets;
  final Map<String, String> aliases;
  final Map<String, Map<String, dynamic>> byId;
  final List<Object?> policyRows;
  final Map<String, dynamic>? homeRow;

  /// The editor's published pages by slug.
  final Map<String, Map<String, dynamic>> editorPages;

  /// The ids each product list of a block reads, by its source
  /// (`featured`, `newest`, `category`).
  final Map<String, List<String>> lists;

  /// `get_public_checkout_capabilities`, as the shell read returns it.
  final Object? payments;

  /// `get_public_online_order_by_access_token` by token.
  final Map<String, Object?> orders;

  /// `get_public_customer_quote_v1` by link.
  final Map<String, Object?> quotes;
  final requested = <String>[];
  final catalogRequests = <CatalogRequest>[];

  @override
  Future<ShellReads> shell() async {
    shellReads++;
    if (fail) throw PublicReadException('down');
    return (shell: shellJson ?? _shell(), payments: payments);
  }

  /// How many times the shell was read.
  var shellReads = 0;

  @override
  Future<ProductPageReads> productPage({String? sku, String? productId}) async {
    requested.add(sku ?? 'id:$productId');
    if (fail) throw PublicReadException('down');
    return (shell: shellJson ?? _shell(), payments: null, page: page);
  }

  @override
  Future<CustomerPortalReads> customerPortal(
    String accessToken, {
    bool files = true,
  }) async {
    requested.add(files ? 'portal' : 'portal without files');
    if (fail) throw PublicReadException('down');
    if (busy) throw PublicReadException('database busy', busy: true);
    final read = portal;
    if (read == null) throw const CustomerSessionRefused();
    return read;
  }

  @override
  Future<Map<String, dynamic>?> customerProfile(String accessToken) async {
    if (fail) throw PublicReadException('down');
    final read = portal;
    if (read == null) throw const CustomerSessionRefused();
    return read.profile;
  }

  /// The account's delivery documents (`list_my_job_delivery_documents_v1`).
  List<Map<String, dynamic>> deliveryDocuments = const [];

  /// The account's receptions (`list_my_job_reception_documents_v1`).
  List<Map<String, dynamic>> receptionDocuments = const [];

  @override
  Future<List<Map<String, dynamic>>> customerReceptionDocuments(
    String accessToken,
  ) async {
    requested.add('reception-documents');
    if (fail) throw PublicReadException('down');
    if (portal == null) throw const CustomerSessionRefused();
    return receptionDocuments;
  }

  /// The workshop notices' documents by their one-time code
  /// (`workshop_notice_document_v1`).
  Map<String, Object?> noticeDocuments = const {};

  @override
  Future<Object?> workshopNoticeDocument(String token) async {
    requested.add('notice-document');
    if (fail) throw PublicReadException('down');
    return noticeDocuments[token];
  }

  /// What each reception link opens (`job_reception_by_link_v1`), and what
  /// signing it leaves (`sign_job_reception_by_link_v1`).
  Map<String, Object?> receptionLinks = const {};
  Map<String, Object?> signedReceptionLinks = const {};
  final receptionSignatures =
      <({String token, String hash, Map<String, Object?> signature})>[];

  @override
  Future<Object?> receptionByLink(String token) async {
    requested.add('reception-link');
    if (fail) throw PublicReadException('down');
    return receptionLinks[token];
  }

  @override
  Future<Object?> signReceptionByLink(
    String token, {
    required String contentHash,
    required Map<String, Object?> signature,
  }) async {
    requested.add('reception-link-sign');
    if (fail) throw PublicReadException('down');
    receptionSignatures.add((
      token: token,
      hash: contentHash,
      signature: signature,
    ));
    return signedReceptionLinks[token];
  }

  @override
  Future<List<Map<String, dynamic>>> customerDeliveryDocuments(
    String accessToken,
  ) async {
    requested.add('delivery-documents');
    if (fail) throw PublicReadException('down');
    if (portal == null) throw const CustomerSessionRefused();
    return deliveryDocuments;
  }

  /// What the QR's code says, and what linking answers.
  Map<String, dynamic> claimPeek = const {'status': 'invalid'};
  Map<String, dynamic> claimAnswer = const {'status': 'linked'};
  final claims = <({String? code, String? phone})>[];
  Map<String, dynamic> phoneSendAnswer = const {
    'status': 'sent',
    'phone_hint': '+56 9 •••• 5678',
  };
  Map<String, dynamic> phoneConfirmAnswer = const {'status': 'linked'};
  final phoneSends = <String>[];
  final phoneCodes = <String>[];
  Map<String, dynamic> noticeAnswer = const {
    'status': 'linked',
    'email_enabled': false,
    'whatsapp_enabled': true,
    'has_email': true,
    'has_mobile': true,
  };
  final noticeChoices = <({bool email, bool whatsapp})>[];
  final greetingChoices = <({String style, String? custom})>[];
  Map<String, dynamic> greetingAnswer = const {
    'status': 'linked',
    'greeting_style': 'two_names',
    'greeting': 'María José',
  };

  @override
  Future<Map<String, dynamic>> claimCodePeek(String code) async {
    requested.add('claim-peek');
    if (fail) throw PublicReadException('down');
    return claimPeek;
  }

  @override
  Future<Map<String, dynamic>> customerClaim(
    String accessToken, {
    String? code,
    String? phone,
  }) async {
    requested.add('claim');
    claims.add((code: code, phone: phone));
    if (portal == null) throw const CustomerSessionRefused();
    return claimAnswer;
  }

  @override
  Future<Map<String, dynamic>> customerPhoneSend(
    String accessToken, {
    required String phone,
  }) async {
    requested.add('phone-send');
    phoneSends.add(phone);
    if (portal == null) throw const CustomerSessionRefused();
    return phoneSendAnswer;
  }

  @override
  Future<Map<String, dynamic>> customerNoticePreferences(
    String accessToken, {
    required bool email,
    required bool whatsapp,
  }) async {
    requested.add('notice-prefs');
    noticeChoices.add((email: email, whatsapp: whatsapp));
    if (portal == null) throw const CustomerSessionRefused();
    return noticeAnswer;
  }

  @override
  Future<Map<String, dynamic>> customerGreeting(
    String accessToken, {
    required String style,
    String? custom,
  }) async {
    requested.add('greeting');
    greetingChoices.add((style: style, custom: custom));
    if (portal == null) throw const CustomerSessionRefused();
    return greetingAnswer;
  }

  @override
  Future<Map<String, dynamic>> customerPhoneConfirm(
    String accessToken, {
    required String code,
  }) async {
    requested.add('phone-confirm');
    phoneCodes.add(code);
    if (portal == null) throw const CustomerSessionRefused();
    return phoneConfirmAnswer;
  }

  @override
  Future<Map<String, dynamic>?> customerEnter(String accessToken) async {
    requested.add('enter');
    if (fail) throw PublicReadException('down');
    if (busy) throw PublicReadException('database busy', busy: true);
    final read = portal;
    if (read == null) throw const CustomerSessionRefused();
    return read.profile;
  }

  @override
  Future<bool> customerWrite(
    String accessToken, {
    required String method,
    required String table,
    Map<String, String> filters = const {},
    Map<String, Object?>? body,
  }) async {
    writes.add({
      'method': method,
      'table': table,
      'filters': filters,
      'body': body,
    });
    return writeOk;
  }

  @override
  Future<CustomerAuthAnswer> customerAuth(
    String accessToken,
    CustomerAuthCall call, {
    Map<String, Object?>? body,
  }) async {
    authCalls.add((call, body));
    if (!auth.containsKey(call)) return (status: 200, code: null, message: '');
    final answer = auth[call];
    if (answer == null) throw const SocketException('down');
    return answer;
  }

  @override
  Future<String?> customerJobFile(String accessToken, String reference) async =>
      reference;

  @override
  Future<String> customerSignedObject(
    String accessToken,
    String bucket,
    String path, {
    required int expiresIn,
  }) async {
    if (fail) throw PublicReadException('down');
    if (accessToken == _expiredToken) throw const CustomerSessionRefused();
    final object = storage['$bucket/$path'];
    if (object is String) throw StorageRefused(object);
    if (object == null) throw const StorageRefused('404');
    signed.add(('$bucket/$path', expiresIn));
    return 'https://example.invalid/storage/v1/object/sign/$bucket/$path?t=x';
  }

  @override
  Future<CustomerChatReads> customerChats(
    String accessToken, {
    String? conversationId,
    int window = 50,
  }) async {
    chatCalls.add(('read', {'conversation': conversationId, 'window': window}));
    if (fail) throw PublicReadException('down');
    final read = chats;
    if (read == null) throw const CustomerSessionRefused();
    return read;
  }

  @override
  Future<Object?> customerChatCommand(
    String accessToken,
    String function,
    Map<String, Object?> params,
  ) async {
    chatCalls.add((function, params));
    final answer = chatAnswers[function];
    if (answer is Exception) throw answer;
    return answer;
  }

  @override
  Future<String?> customerChatFile(
    String accessToken, {
    required String conversationId,
    required String messageId,
  }) async {
    chatCalls.add((
      'file',
      {'conversation': conversationId, 'message': messageId},
    ));
    final answer = chatAnswers['file'];
    return answer is String ? answer : null;
  }

  @override
  Future<void> recordSearchMiss(String term) async {
    if (missFailure case final failure?) throw failure;
    misses.add(term);
  }

  /// What the search looked for instead, by what was typed.
  final corrections = <String, String>{};

  @override
  Future<String?> searchCorrection(String term) async => corrections[term];

  /// The box's category and brand counts asked for, and with «Incluir
  /// agotados» or not.
  final facetCountReads = <({String term, bool includeOutOfStock})>[];

  /// The category and brand rows of [facets]; none at all fails, like a cut
  /// read.
  @override
  Future<List<Object?>> searchFacetCounts(
    String term, {
    required bool includeOutOfStock,
  }) async {
    facetCountReads.add((term: term, includeOutOfStock: includeOutOfStock));
    final rows = facets;
    if (rows == null) throw StateError('categories unavailable');
    return [
      for (final row in rows)
        if (row is Map &&
            (row['facet_key'] == 'category' || row['facet_key'] == 'brand'))
          row,
    ];
  }

  @override
  Future<bool> customerChatMessage(
    String accessToken, {
    required String conversationId,
    required String text,
    required String clientId,
  }) async {
    chatCalls.add((
      'send',
      {'conversation': conversationId, 'text': text, 'client': clientId},
    ));
    final answer = chatAnswers['send'];
    if (answer is Exception) throw answer;
    return answer != false;
  }

  @override
  Future<List<int>?> signedObjectBytes(
    String url, {
    required int maxBytes,
  }) async {
    final path = Uri.parse(
      url,
    ).path.replaceFirst('/storage/v1/object/sign/', '');
    final object = storage[path];
    return object is List<int> && object.length <= maxBytes ? object : null;
  }

  @override
  Future<Object?> publicOrder(String accessToken) async {
    requested.add('order');
    if (fail) throw PublicReadException('down');
    return orders[accessToken];
  }

  @override
  Future<Object?> publicQuote(String accessToken) async {
    requested.add('quote');
    if (fail) throw PublicReadException('down');
    return quotes[accessToken];
  }

  @override
  Future<CartReads> cartProducts(List<String> productIds) async {
    if (fail) throw PublicReadException('down');
    return (
      products: [
        for (final row in products)
          if (row is Map && productIds.contains(row['id'])) row,
      ],
      brandRows: brandRows,
      thumbnails: thumbnails,
    );
  }

  @override
  Future<CartFitsReads> cartFits(List<String> productIds) async {
    if (fail) throw PublicReadException('down');
    final order = <String>[
      for (final id in productIds.take(3))
        for (final fit in fits[id] ?? const <String>[])
          if (!productIds.contains(fit)) fit,
    ];
    return (
      products: [
        for (final row in products)
          if (row is Map && order.contains(row['id'])) row,
      ],
      brandRows: brandRows,
      thumbnails: thumbnails,
      order: order,
      kind: order.isEmpty ? '' : 'tubes',
    );
  }

  /// What [picks] of [page] reads: the hand-picked rows and, for each list
  /// a block asks for, the ids [lists] gives its source, in that order.
  HomePageReads _pageReads(Map<String, dynamic>? page, PagePicker picks) {
    final wanted = page == null ? const PagePicks() : picks(page);
    final read = {
      for (final list in wanted.lists)
        list.key: [...?lists[list.source]].take(list.limit).toList(),
    };
    final ids = {...wanted.ids, for (final ids in read.values) ...ids};
    return (
      shell: shellJson ?? _shell(),
      payments: null,
      page: page,
      products: [
        for (final row in products)
          if (row is Map && ids.contains(row['id'])) row,
      ],
      brandRows: brandRows,
      thumbnails: thumbnails,
      lists: read,
      // As the real read: by id whatever the stock, each row with the offer
      // without stock it carries.
      prices: _pricesOf(products, wanted.priceIds),
      sizes: const {},
    );
  }

  @override
  Future<HomePageReads> homePage(PagePicker picks) async {
    if (fail) throw PublicReadException('down');
    return _pageReads(homeRow, picks);
  }

  @override
  Future<bool> canEditSite(String accessToken) async {
    requested.add('can edit');
    return canEdit ?? (throw const CustomerSessionRefused());
  }

  @override
  Future<HomePageReads> draftPage(
    Map<String, dynamic> page,
    PagePicker picks,
  ) async {
    requested.add('draft');
    if (fail) throw PublicReadException('down');
    return _pageReads(page, picks);
  }

  @override
  Future<HomePageReads> websitePage(String slug, PagePicker picks) async {
    requested.add('pagina:$slug');
    if (fail) throw PublicReadException('down');
    return _pageReads(editorPages[slug], picks);
  }

  @override
  Future<List<Map<String, dynamic>>> guides() async {
    requested.add('guias');
    if (fail) throw PublicReadException('down');
    return [
      for (final row in editorPages.values)
        if (isWebsiteGuidePageRow(row)) row,
    ]..sort((a, b) => '${b['published_at']}'.compareTo('${a['published_at']}'));
  }

  @override
  Future<PolicyPagesReads> policyPages() async {
    if (fail) throw PublicReadException('down');
    return (shell: shellJson ?? _shell(), payments: null, pages: policyRows);
  }

  @override
  Future<CatalogReads> catalog(CatalogRequest request) async {
    catalogRequests.add(request);
    if (fail) throw PublicReadException('down');
    return (
      products: products,
      brandRows: brandRows,
      thumbnails: thumbnails,
      facets: facets,
      optionLabels: const <Object?>[],
    );
  }

  @override
  Future<Map<String, dynamic>?> productById(String id) async => byId[id];

  @override
  Future<String?> productIdForAlias(String path) async => aliases[path];

  @override
  Future<RetiredProductReads?> retiredProduct(String sku) async {
    requested.add('retired:$sku');
    if (fail) throw PublicReadException('down');
    return retired[sku];
  }
}

/// A catalog that answers each page of its rows, as the listing read does.
class _PagedReads extends _FakeReads {
  _PagedReads({super.shell, super.products});

  @override
  Future<CatalogReads> catalog(CatalogRequest request) async {
    catalogRequests.add(request);
    return (
      products: products.skip(request.offset).take(request.limit).toList(),
      brandRows: brandRows,
      thumbnails: thumbnails,
      facets: facets,
      optionLabels: const <Object?>[],
    );
  }
}

/// A catalog that answers the workshop's services apart from the products,
/// as the two reads of `/buscar` get them.
class _SearchReads extends _FakeReads {
  _SearchReads({
    super.shell,
    super.products,
    super.facets,
    super.brandRows,
    this.services = const [],
  });

  final List<Object?> services;

  @override
  Future<CatalogReads> catalog(CatalogRequest request) async {
    catalogRequests.add(request);
    return (
      products: request.services ? services : products,
      brandRows: brandRows,
      thumbnails: thumbnails,
      facets: request.facets ? facets : const <Object?>[],
      optionLabels: const <Object?>[],
    );
  }
}

/// A search with [inStock] products to buy now and [all] counting the ones
/// out of stock too («Incluir agotados»).
class _StockSearchReads extends _SearchReads {
  _StockSearchReads({super.products, required this.all});

  final int all;

  @override
  Future<CatalogReads> catalog(CatalogRequest request) async {
    final read = await super.catalog(request);
    if (!request.includeOutOfStock) return read;
    return (
      products: [
        for (final row in (read.products as List).cast<Map>())
          {...row, 'total_count': all},
      ],
      brandRows: read.brandRows,
      thumbnails: read.thumbnails,
      facets: read.facets,
      optionLabels: read.optionLabels,
    );
  }
}

/// A listing read that fails at once while the shell is still on its way.
class _FailingListingReads extends _FakeReads {
  _FailingListingReads({super.shell});

  @override
  Future<ShellReads> shell() async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return super.shell();
  }

  @override
  Future<CatalogReads> catalog(CatalogRequest request) =>
      Future.error(PublicReadException('down'));
}

const _config = StorefrontConfig(
  supabaseUrl: 'https://example.invalid',
  publishableKey: 'test',
);

Future<Response> _get(
  PublicReads reads,
  String path, {
  String method = 'GET',
  StorefrontConfig config = _config,
  Map<String, String> headers = const {},
  FlutterShell? flutterShell,
  Object? body,
  PageCopies? copies,
  MachineTurns? machines,
  DateTime Function()? clock,
}) => Future.value(
  storefrontHandler(
    config: config,
    reads: reads,
    flutterShell: flutterShell,
    orderSummaryFonts: _repositoryFonts,
    copies: copies,
    machines: machines,
    clock: clock ?? DateTime.now,
  )(
    Request(
      method,
      Uri.parse('http://localhost$path'),
      headers: headers,
      body: body,
    ),
  ),
);

/// A product page whose read does not come back until [hold] is completed.
class _HeldReads extends _FakeReads {
  _HeldReads({super.page});

  final hold = Completer<void>();

  @override
  Future<ProductPageReads> productPage({String? sku, String? productId}) async {
    await hold.future;
    return super.productPage(sku: sku, productId: productId);
  }
}

/// The faces Flutter bundles, from the repository.
final _repositoryFonts = OrderSummaryFonts(
  (face) async => ByteData.sublistView(
    await File('../../assets/fonts/$face.ttf').readAsBytes(),
  ),
);

/// The Flutter store's page, as Hosting would serve it.
class _FakeFlutterShell implements FlutterShell {
  final requested = <String>[];

  @override
  Future<String?> html(String storeUrl) async {
    requested.add(storeUrl);
    return '<!DOCTYPE html><html><head><title>Tienda | Viñabike</title>\n'
        '<meta name="description" content="La portada.">\n'
        '<link rel="canonical" href="https://vinabike.cl">\n'
        '<meta property="og:url" content="https://vinabike.cl">\n'
        '<meta name="robots" content="index,follow">\n'
        '</head><body><noscript><main class="storefront-nojs-fallback">'
        '<h1>Tienda</h1></main></noscript>'
        '<script src="flutter_bootstrap.js"></script></body></html>';
  }
}

Map<String, dynamic> _nav(
  String id,
  String label, {
  String location = 'header',
  String? parent,
  String type = 'page',
  String value = 'p1',
  bool desktop = true,
  bool mobile = true,
}) => {
  'id': id,
  'menu_location': location,
  'label': label,
  'link_type': type,
  'link_value': value,
  'parent_id': parent,
  'order_index': 1,
  'show_on_desktop': desktop,
  'show_on_mobile': mobile,
};

Future<String> _html({
  Map<String, dynamic>? shell,
  Map<String, dynamic>? page,
  StorefrontConfig config = _config,
}) async => _withSharedFiles(
  await (await _get(
    _FakeReads(page: page ?? _page(), shell: shell),
    _canonical(),
    config: config,
  )).readAsString(),
);

/// [html] as the browser has it: each file it links under `/_a/` (the rules
/// and scripts every page shares, `shared_files.dart`) asked of the same
/// server and put where its tag is, as pages carried them until 2026-12-04,
/// and the phone menu's levels after the drawer's first pane
/// ([_withMenuLevels]). Each must come back whole and kept for a year.
Future<String> _withSharedFiles(String html) async =>
    _withMenuLevels(await _withLinkedFiles(html));

Future<String> _withLinkedFiles(String html) async {
  final tags = RegExp(
    r'<link [^>]*href="(/_a/[^"]+\.css)"[^>]*>'
    r'|<script [^>]*src="(/_a/[^"]+\.js)"[^>]*></script>',
  );
  final whole = StringBuffer();
  var at = 0;
  for (final tag in tags.allMatches(html)) {
    final css = tag.group(1);
    final path = css ?? tag.group(2)!;
    final response = await _get(_FakeReads(), path);
    expect(response.statusCode, 200, reason: path);
    expect(
      response.headers['cache-control'],
      'public, max-age=31536000, immutable',
      reason: path,
    );
    final text = await response.readAsString();
    whole
      ..write(html.substring(at, tag.start))
      ..write(css != null ? '<style>$text</style>' : '<script>$text</script>');
    at = tag.end;
  }
  return (whole..write(html.substring(at))).toString();
}

/// [html] with the phone menu's levels (`data-levels`, `PhoneMenu`) asked of
/// the same server and put after the drawer's first pane, as the store's
/// script puts them and as pages carried them until 2026-12-06. The file is
/// a piece of a page: HTML kept a year, never indexed.
Future<String> _withMenuLevels(String html) async {
  final link = RegExp(
    r' data-levels="(/_a/menu-levels\.[0-9a-f]{16}\.html)"',
  ).firstMatch(html);
  if (link == null) return html;
  final path = link.group(1)!;
  final response = await _get(_FakeReads(), path);
  expect(response.statusCode, 200, reason: path);
  expect(
    response.headers['cache-control'],
    'public, max-age=31536000, immutable',
    reason: path,
  );
  expect(response.headers['content-type'], 'text/html; charset=utf-8');
  expect(response.headers['x-robots-tag'], 'noindex');
  final levels = await response.readAsString();
  final page = html.replaceRange(link.start, link.end, '');
  final end = _closingDiv(page, page.indexOf('<div class="menu-sheet"'));
  return page.replaceRange(end, end, levels);
}

/// Where the `<div>` that opens at [start] closes: its `</div>`.
int _closingDiv(String html, int start) {
  var depth = 0;
  for (final tag in RegExp(r'<(/?)div\b[^>]*>').allMatches(html, start)) {
    depth += tag.group(1)!.isEmpty ? 1 : -1;
    if (depth == 0) return tag.start;
  }
  throw StateError('The <div> at $start never closes.');
}

void main() {
  setUpAll(Jaspr.initializeApp);

  // Every page loads the store's global stylesheet, so a class is global:
  // `.sheet`, `.cart`, `.foot` and `.order` (2026-11-03, it hid «A pedido» on
  // a phone) were each a short word one part had already taken, and each
  // cost a round. A class that has a rule of its own is never also another
  // part's modifier (`.stock.order`); the pairs here are one owner's base
  // and variant, on purpose.
  test('no class is both a global rule and another part\'s modifier', () async {
    const intended = {
      'wrap', // `.catalog.wrap`: the layout box and its catalog width.
      'bar', // `.top .wrap.bar`: the header's row.
      'sheet-panel', // `.filters.sheet-panel`: the phone filter sheet.
    };
    final pages = [
      for (final (reads, path) in [
        (_FakeReads(page: _page()), _canonical()),
        (_FakeReads(products: [_product()]), '/productos'),
        (_FakeReads(), '/'),
        (_FakeReads(), '/carrito'),
        (_FakeReads(), '/checkout'),
        (_FakeReads(), '/cotizacion'),
        (_FakeReads(), '/cuenta'),
      ])
        await _withSharedFiles(await (await _get(reads, path)).readAsString()),
    ];
    final clashes = <String>{};
    for (final html in pages) {
      final css = RegExp(
        r'<style[^>]*>([\s\S]*?)</style>',
      ).allMatches(html).map((m) => m.group(1)!).join('\n');
      final own = <String>{};
      final modifiers = <String, String>{};
      for (final rule in RegExp(r'([^{}@;]+)\{').allMatches(css)) {
        for (final raw in rule.group(1)!.split(',')) {
          final selector = raw.trim();
          final bare = RegExp(r'^\.([A-Za-z][\w-]*)$').firstMatch(selector);
          if (bare != null) own.add(bare.group(1)!);
          for (final part in selector.split(RegExp(r'[\s>+~]+'))) {
            final names = RegExp(r'\.([A-Za-z][\w-]*)')
                .allMatches(
                  part.replaceAll(RegExp(r'::?[\w-]+(\([^)]*\))?'), ''),
                )
                .map((m) => m.group(1)!)
                .toList();
            // The first class is the part's own; the rest modify it.
            for (final name in names.skip(1)) {
              modifiers.putIfAbsent(name, () => selector);
            }
          }
        }
      }
      for (final name in own.intersection(modifiers.keys.toSet())) {
        if (!intended.contains(name)) {
          clashes.add('.$name in ${modifiers[name]}');
        }
      }
    }
    expect(clashes, isEmpty);
  });

  // Until 2026-12-04 every page carried the store's rules and scripts
  // inline: 200 of a category page's 391 KB, brought again on every click
  // through the menu.
  group('the files every page shares', () {
    Future<(String, List<String>, List<String>)> linked(String path) async {
      // The home needs its page; without one `/` is the store's 404.
      final reads = path == '/'
          ? _FakeReads(
              homeRow: const {
                'id': 'home',
                'slug': 'inicio',
                'is_published': true,
                'website_blocks': <Map<String, dynamic>>[],
              },
            )
          : _FakeReads();
      final html = await (await _get(reads, path)).readAsString();
      List<String> found(String pattern) => [
        for (final m in RegExp(pattern).allMatches(html)) m.group(1)!,
      ];
      return (
        html,
        found(r'<link href="(/_a/[^"]+)" rel="stylesheet"/>'),
        found(r'<script src="(/_a/[^"]+)"></script>'),
      );
    }

    test('a page links the store\'s rules and scripts, keeps the theme\'s '
        'values and its own, and the browser keeps each file a year', () async {
      // Since 2026-12-05 the home's blocks and the cart's rules and script
      // are files too: the rules of the site's theme, the script the same
      // everywhere.
      const siteSheets = {'/': 'blocks', '/carrito': 'cart'};
      const pageScripts = {'/carrito': 'cart-script'};
      for (final path in ['/', '/productos', _canonical(), '/carrito']) {
        final (html, sheets, scripts) = await linked(path);
        expect(sheets, [
          matches(r'^/_a/store\.[0-9a-f]{16}\.css$'),
          if (siteSheets[path] case final name?)
            matches('^/_a/$name\\.[0-9a-f]{16}\\.css\$'),
        ], reason: path);
        expect(scripts, [
          matches(r'^/_a/store-script\.[0-9a-f]{16}\.js$'),
          matches(r'^/_a/search-script\.[0-9a-f]{16}\.js$'),
          if (pageScripts[path] case final name?)
            matches('^/_a/$name\\.[0-9a-f]{16}\\.js\$'),
        ], reason: path);
        // The theme's values, which change from one site to another.
        expect(html, contains(':root{--primary:'), reason: path);
        // What the files hold is not in the page.
        expect(html, isNot(contains('.top{position:sticky')), reason: path);
        expect(html, isNot(contains("classList.add('js')")), reason: path);
        // The stylesheet comes before the page's own rules, which may
        // override it; the site's after the theme's values, which it reads;
        // the scripts before the page's, which use them.
        expect(html.indexOf(sheets.first), lessThan(html.indexOf('<style')));
        if (sheets.length > 1) {
          expect(html.indexOf('<style'), lessThan(html.indexOf(sheets.last)));
        }
        expect(
          html.indexOf('document.body.dataset.tenant'),
          lessThan(html.indexOf(scripts.first)),
        );
        final inline = RegExp(
          r'<(style|script)>([\s\S]*?)</\1>',
        ).allMatches(html).fold<int>(0, (sum, m) => sum + m.group(2)!.length);
        // What a click through the catalog brings besides the page itself:
        // about 1.8 KB here, with the measurement's script up to 6 KB. The
        // home's blocks (95 KB) and the cart's rules and script (21 KB)
        // were inline until 2026-12-05.
        // The home keeps its blocks' small scripts (carousel, brands,
        // reviews) in the page.
        expect(inline, lessThan((path == '/' ? 16 : 8) * 1024), reason: path);
      }
      final (_, sheets, scripts) = await linked('/productos');
      for (final path in [...sheets, ...scripts]) {
        final plain = await _get(_FakeReads(), path);
        expect(plain.statusCode, 200, reason: path);
        expect(
          plain.headers['cache-control'],
          'public, max-age=31536000, immutable',
        );
        expect(
          plain.headers['content-type'],
          path.endsWith('.css')
              ? 'text/css; charset=utf-8'
              : 'text/javascript; charset=utf-8',
        );
        final text = await plain.readAsString();
        final zipped = await _get(
          _FakeReads(),
          path,
          headers: {'accept-encoding': 'gzip, deflate, br'},
        );
        expect(zipped.headers['content-encoding'], 'gzip');
        final bytes = await zipped.read().expand((chunk) => chunk).toList();
        expect(utf8.decode(gzip.decode(bytes)), text);
        expect(bytes.length, lessThan(text.length ~/ 3), reason: path);
      }
    });

    test('a site\'s stylesheet another server drew the page with is drawn '
        'from the site\'s settings; a theme changed in between gets '
        'today\'s, kept by no one', () async {
      final (_, sheets, _) = await linked('/');
      final blocks = sheets.last;
      expect(blocks, matches(r'^/_a/blocks\.[0-9a-f]{16}\.css$'));
      // A version this server never drew: another server's page, or a theme
      // changed since. The rules come from the settings, not from nothing.
      final other = blocks.replaceFirst(
        RegExp(r'\.[0-9a-f]{16}\.'),
        '.0123456789abcdef.',
      );
      final drawn = await _get(_FakeReads(), other);
      expect(drawn.statusCode, 200);
      expect(drawn.headers['cache-control'], 'no-store');
      expect(drawn.headers['content-type'], 'text/css; charset=utf-8');
      expect(
        await drawn.readAsString(),
        await (await _get(_FakeReads(), blocks)).readAsString(),
      );
      for (final path in [
        '/_a/blocks.0123456789abcdef.js',
        '/_a/cart.css',
        '/_a/cart-script.0123456789abcdef.css',
      ]) {
        final response = await _get(_FakeReads(), path);
        expect(response.statusCode, 404, reason: path);
        expect(response.headers['cache-control'], 'no-store', reason: path);
      }
    });

    test('the checkout links its three scripts in the order they ran, after '
        'the shared ones', () async {
      final (html, sheets, scripts) = await linked('/checkout');
      expect(sheets.last, matches(r'^/_a/checkout\.[0-9a-f]{16}\.css$'));
      expect(scripts.skip(2).toList(), [
        matches(r'^/_a/checkout-records-script\.[0-9a-f]{16}\.js$'),
        matches(r'^/_a/places-script\.[0-9a-f]{16}\.js$'),
        matches(r'^/_a/checkout-script\.[0-9a-f]{16}\.js$'),
      ]);
      expect(html, isNot(contains('window.vinabikeCheckoutRecords')));
    });

    test('a version the server no longer has gets today\'s file, kept by no '
        'one; a name it never had gets nothing', () async {
      final (_, sheets, scripts) = await linked('/productos');
      for (final path in [sheets.single, scripts.first]) {
        final old = path.replaceFirst(
          RegExp(r'\.[0-9a-f]{16}\.'),
          '.0123456789abcdef.',
        );
        final response = await _get(_FakeReads(), old);
        expect(response.statusCode, 200, reason: old);
        expect(response.headers['cache-control'], 'no-store');
        expect(
          await response.readAsString(),
          await (await _get(_FakeReads(), path)).readAsString(),
        );
      }
      for (final path in [
        '/_a/otro.0123456789abcdef.css',
        '/_a/store.0123456789abcdef.js',
        '/_a/store-script.0123456789abcdef.css',
        '/_a/store.css',
        '/_a/',
      ]) {
        final response = await _get(_FakeReads(), path);
        expect(response.statusCode, 404, reason: path);
        expect(response.headers['cache-control'], 'no-store', reason: path);
      }
    });
  });

  test(
    'a product page is whole HTML, fresh on every visit and noindex',
    () async {
      final reads = _FakeReads(page: _page());
      final response = await _get(
        reads,
        '/_html/productos/horquilla-suntour-29-auron-35/H911',
      );
      final html = await response.readAsString();

      expect(response.statusCode, 200);
      expect(response.headers['cache-control'], 'private, no-cache');
      expect(response.headers['x-robots-tag'], 'noindex');
      expect(response.headers['server-timing'], contains('data;dur='));
      expect(reads.requested, ['H911']);
      expect(html, startsWith('<!DOCTYPE html>'));
      expect(html, contains('<html lang="es-CL">'));
      expect(html, isNot(contains('<base')));
      // The brand above the name, and the name without it (2026-11-20).
      expect(html, contains('<p class="brand-line">Suntour</p>'));
      expect(html, contains('<h1>Horquilla 29 Auron 35</h1>'));
      expect(html, contains(r'$550.000'));
      expect(html, contains('Recorrido'));
      expect(html, contains('<meta name="robots" content="noindex,follow"/>'));
      expect(
        html,
        contains(
          'href="https://vinabike.cl/productos/horquilla-suntour-29-auron-35/H911" '
          'rel="canonical"',
        ),
      );
      expect(html, contains('"@type":"Product"'));
      expect(html, contains('"@type":"BreadcrumbList"'));
      expect(html, contains('href="/productos/horquilla-vecina/H912"'));
    },
  );

  test(
    'a tyre offers the tubes that fit it, each added from the page',
    () async {
      // 2026-10-23: the tubes of a tyre's size, as the big stores offer them.
      final tyre = {
        ..._product(name: 'Neumático Freedom Comet 700 x 23C', sku: '19167'),
        'id': '6f1d2a3e-0000-4000-8000-000000019167',
      };
      final tube = {
        ..._product(
          name: 'Cámara RBX 700 x 18-25C válvula francesa 60 mm',
          sku: 'RBX7',
        ),
        'id': '6f1d2a3e-0000-4000-8000-0000000000b7',
        'price': 7000,
        'stock_quantity': 4,
      };
      final read = {
        ..._page(product: tyre),
        'fits': {
          'kind': 'tubes',
          'items': [tube],
        },
      };
      final html = await (await _get(
        _FakeReads(page: read),
        _canonical(tyre),
      )).readAsString();

      expect(html, contains('<section class="fits"'));
      expect(html, contains('Lo que va con este neumático'));
      expect(html, contains('Cámaras que calzan'));
      expect(html, contains('La válvula va con el agujero de tu llanta'));
      expect(html, contains('data-quick-add'));
      expect(
        html,
        contains('data-product-id="6f1d2a3e-0000-4000-8000-0000000000b7"'),
      );
      expect(html, contains('data-max="4"'));
      expect(html, contains('\$ 7.000'));
      // The page script finds the product first, before the fitting ones.
      expect(
        html.indexOf('data-product-id="6f1d2a3e-0000-4000-8000-000000019167"'),
        lessThan(html.indexOf('data-quick-add')),
      );

      final hidden = await (await _get(
        _FakeReads(
          page: read,
          shell: _shell()
            ..['settings'] = {
              ...(_shell()['settings'] as Map),
              websiteProductPageTemplateSettingKey:
                  const WebsiteProductPageTemplate(showFits: false).encode(),
            },
        ),
        _canonical(tyre),
      )).readAsString();
      expect(hidden, isNot(contains('<section class="fits"')));
    },
  );

  test('the buy box and the checkout read the same zones', () async {
    // 2026-10-23: the product page said the nearest zone's «1 a 3 días» as
    // the country's and the checkout a hand-written «3 a 12».
    final shell = _shell()
      ..['shipping_tiers'] = [
        for (final (zone, order, price, min, max) in const [
          ('Región de Valparaíso', 1, 6490, 1, 3),
          ('Santiago', 2, 7490, 2, 4),
          ('Zona austral', 6, 15990, 5, 10),
        ])
          {
            'zone_name': zone,
            'zone_sort_order': order,
            'shipping_gross': price,
            'estimated_min_business_days': min,
            'estimated_max_business_days': max,
          },
      ];
    final product = _product();
    final productHtml = await (await _get(
      _FakeReads(
        page: _page(product: product),
        shell: shell,
      ),
      _canonical(product),
    )).readAsString();
    expect(
      productHtml,
      contains(
        'Región de Valparaíso desde \$ 6.490, 1 a 3 días hábiles. '
        'Resto de Chile continental desde \$ 7.490, hasta 10 días.',
      ),
    );

    final checkoutHtml = await (await _get(
      _FakeReads(shell: shell),
      '/checkout',
    )).readAsString();
    expect(
      checkoutHtml,
      contains('Chile continental, 1 a 10 días hábiles según tu región.'),
    );
    expect(checkoutHtml, isNot(contains('3 a 12')));
  });

  test('a product page says what its own price pays (2026-12-14)', () async {
    // A \$ 249.990 frame said «desde \$ 6.490» and paid \$ 12.990.
    final shell = _shell()
      ..['shipping_tiers'] = [
        for (final (zone, order, from, below, price) in const [
          ('Región de Valparaíso', 1, 0, 150000, 6490),
          ('Región de Valparaíso', 1, 150000, null, 12990),
          ('Santiago', 2, 0, 150000, 7490),
          ('Santiago', 2, 150000, null, 15490),
        ])
          {
            'zone_name': zone,
            'zone_sort_order': order,
            'min_order_gross': from,
            'max_order_gross': below,
            'shipping_gross': price,
            'estimated_min_business_days': order,
            'estimated_max_business_days': order + 2,
          },
      ];
    final fork = _product(); // $ 550.000
    final html = await (await _get(
      _FakeReads(
        page: _page(product: fork),
        shell: shell,
      ),
      _canonical(fork),
    )).readAsString();
    expect(
      html,
      contains(
        'Región de Valparaíso \$ 12.990, 1 a 3 días hábiles. '
        'Resto de Chile continental desde \$ 15.490, hasta 4 días.',
      ),
    );
    expect(html, isNot(contains('desde \$ 6.490')));
  });

  test('a bicycle\'s buy box says its own shipping (20261121120000)', () async {
    // A bicycle ships in its own box: the parcel promise «desde \$ 6.490»
    // would be a lie on its page.
    final shell = _shell()
      ..['shipping_tiers'] = [
        for (final (zone, order, price, bike) in const [
          ('Región de Valparaíso', 1, 6490, 25990),
          ('Santiago', 2, 7490, 30990),
        ])
          {
            'zone_name': zone,
            'zone_sort_order': order,
            'shipping_gross': price,
            'estimated_min_business_days': 1,
            'estimated_max_business_days': 4,
            'bike_shipping_gross': bike,
            'bike_category_ids': ['cat-bicis-ninos'],
          },
      ];
    final bike = _product()..['category_id'] = 'cat-bicis-ninos';
    final bikeHtml = await (await _get(
      _FakeReads(
        page: _page(product: bike),
        shell: shell,
      ),
      _canonical(bike),
    )).readAsString();
    expect(
      bikeHtml,
      contains('Despacho de la bicicleta a Región de Valparaíso \$ 25.990'),
    );
    expect(bikeHtml, isNot(contains('Región de Valparaíso desde \$ 6.490')));

    final other = _product();
    final otherHtml = await (await _get(
      _FakeReads(
        page: _page(product: other),
        shell: shell,
      ),
      _canonical(other),
    )).readAsString();
    expect(otherHtml, contains('Región de Valparaíso desde \$ 6.490'));
    expect(otherHtml, isNot(contains('Despacho de la bicicleta')));
  });

  test(
    'the shipping quote goes with the cart\'s lines (20261121120000)',
    () async {
      final checkoutHtml = await _withSharedFiles(
        await (await _get(_FakeReads(), '/checkout')).readAsString(),
      );
      expect(checkoutHtml, contains('p_lines: shipLines()'));
      expect(checkoutHtml, contains('gross: it.subtotal'));
      final quoteHtml = await (await _get(
        _FakeReads(),
        '/cotizacion',
      )).readAsString();
      expect(quoteHtml, contains('p_lines: shipLines'));
      expect(quoteHtml, contains('product_id: l.productId'));
    },
  );

  test('a description keeps its lines: each detail on its own row', () async {
    // 2026-11-20: the owner wants the supplier's description on top and then
    // one detail per line («Peso: 570 g»). The page used to collapse every
    // line break, gluing the details to the last sentence.
    final pedal = {
      ..._product(name: 'Pedales VP 559', sku: 'P066'),
      'website_description':
          'Pedales de aluminio para BMX y descenso.\r\n'
          'Medida: 9/16"\r\n'
          'Peso: 570 g\r\n\r\n\r\n'
          'Incluye reflectores.',
    };
    final html = await (await _get(
      _FakeReads(
        page: _page(product: pedal),
        shell: _shell(),
      ),
      _canonical(pedal),
    )).readAsString();

    final description = RegExp(
      r'<div class="description">(.*?)</div>',
      dotAll: true,
    ).firstMatch(html)!.group(1)!.replaceAll(RegExp(r'\s+'), ' ');
    expect(
      description,
      contains(
        '<p>Pedales de aluminio para BMX y descenso.<br/>Medida: 9/16"<br/>'
        'Peso: 570 g</p>',
      ),
    );
    expect(description, contains('<p>Incluye reflectores.</p>'));
  });

  test('a workshop service is booked, not put in a cart and shipped', () async {
    // 2026-10-08: «Mantención Básica» said «En stock», «Agregar al
    // carrito» and «Despacho a domicilio desde $6.990».
    final service = {
      ..._product(name: 'Mantención Básica', sku: 'M001'),
      'id': '6f1d2a3e-0000-4000-8000-0000000000m1',
      'product_type': 'service',
      'track_stock': false,
      'price': 24990,
      'website_description': 'Cambio de piolas y fundas y regulación.',
    };
    final shell = _shell()
      ..['settings'] = {
        ...(_shell()['settings'] as Map),
        'whatsapp': '+56 9 9835 7797',
      };
    final html = await (await _get(
      _FakeReads(
        page: _page(product: service),
        shell: shell,
      ),
      _canonical(service),
    )).readAsString();

    expect(html, contains('<h1>Mantención Básica</h1>'));
    expect(html, contains('href="/servicios">Servicios</a>'));
    expect(html, contains('Agendar por WhatsApp'));
    expect(
      html,
      contains(
        'https://wa.me/56998357797?text=${Uri.encodeComponent('Hola, quiero agendar Mantención Básica')}',
      ),
    );
    expect(html, contains('Se hace en el taller'));
    expect(html, contains('Detalles del servicio'));
    expect(html, contains('Otros servicios del taller'));
    expect(html, contains('"@type":"Service"'));
    expect(html, isNot(contains('"@type":"Product"')));
    for (final productWord in [
      'Agregar al carrito',
      'Comprar ahora',
      'Despacho a domicilio',
      'En stock',
      'EN STOCK',
      'SKU: M001',
    ]) {
      expect(html, isNot(contains(productWord)), reason: productWord);
    }
  });

  test(
    'the product page draws the editor\'s template: its words, what it shows '
    'and which side the photos take',
    () async {
      final plain = await _html();
      expect(
        plain,
        contains('<span class="tax">Precio final con IVA incluido</span>'),
      );
      expect(plain, contains('Comprar ahora'));
      // The phone's buy bar, hidden until the form's button leaves sight.
      expect(plain, contains('<div class="buybar" data-buybar hidden>'));
      expect(plain, contains('data-buybar-add'));
      expect(plain, contains('<section class="product"'));
      expect(plain, contains('Productos relacionados'));

      final shell = _shell();
      shell['settings'] = {
        ...shell['settings'] as Map,
        websiteProductPageTemplateSettingKey: const WebsiteProductPageTemplate(
          photoSide: WebsiteProductPhotoSide.right,
          taxNote: '',
          addToCartLabel: 'Lo quiero',
          showBuyNow: false,
          sheetTitle: 'Especificaciones',
          showOriginNote: false,
          showHelp: false,
          relatedTitle: 'También te puede servir',
        ).encode(),
      };
      final html = await _html(shell: shell);
      expect(html, contains('<section class="product photos-right"'));
      expect(html, isNot(contains('class="tax"')));
      expect(html, contains('>Lo quiero</span>'));
      expect(html, isNot(contains('class="buy-now"')));
      expect(html, contains('Especificaciones'));
      expect(html, isNot(contains('Ficha preparada por nuestro equipo')));
      expect(html, isNot(contains('<aside class="help"')));
      expect(html, contains('sheet-row no-help'));
      expect(html, contains('También te puede servir'));

      shell['settings'] = {
        ...shell['settings'] as Map,
        websiteProductPageTemplateSettingKey: const WebsiteProductPageTemplate(
          showRelated: false,
          showPromises: false,
          showHighlights: false,
          showStickyBuyBar: false,
        ).encode(),
      };
      final bare = await _html(shell: shell);
      expect(bare, isNot(contains('<div class="buybar"')));
      expect(bare, isNot(contains('class="related"')));
      expect(bare, isNot(contains('class="promises"')));
      expect(bare, isNot(contains('class="highlights"')));
    },
  );

  group('«Pregunta por este producto»', () {
    final base = PublicProductQuestion.message(
      title: 'Horquilla Suntour 29 Auron 35',
      sku: 'H911',
      price: r'$ 550.000',
      url: 'https://vinabike.cl/productos/horquilla-suntour-29-auron-35/H911',
    );

    test('the message names the product the shop has to find', () {
      expect(
        base,
        'Hola, les escribo por este producto:\n'
        'Horquilla Suntour 29 Auron 35 (SKU H911, \$ 550.000)\n'
        'https://vinabike.cl/productos/horquilla-suntour-29-auron-35/H911',
      );
      expect(
        PublicProductQuestion.message(
          title: 'Casco',
          sku: '',
          price: '',
          url: '',
          question: ' ¿Lo tienen en M? ',
        ),
        'Hola, les escribo por este producto:\nCasco\n\n¿Lo tienen en M?',
      );
      expect(
        PublicProductQuestion.suggestions(inStock: false, technical: true),
        [
          '¿Cuándo les llega?',
          '¿Le sirve a mi bicicleta?',
          '¿Tienen algo parecido?',
        ],
      );
    });

    test('the buy column asks by WhatsApp or the chat, with the product in '
        'the message; the help card opens the same sheet', () async {
      final shell = _shell();
      shell['settings'] = {
        ...shell['settings'] as Map,
        'whatsapp': '+56 9 9835 7797',
      };
      final html = await _html(shell: shell);
      // In stock, the question is one link beside the quote (owner,
      // 2026-11-20: lighter, still there); it opens the sheet with both
      // channels and, without JavaScript, WhatsApp with the product.
      expect(html, contains('<a class="ask-link"'));
      expect(html, contains('¿Dudas? Escríbenos'));
      expect(html, isNot(contains('<div class="qbox"')));
      expect(
        html,
        contains(
          'href="https://wa.me/56998357797?text=${Uri.encodeComponent(base)}"',
        ),
      );
      expect(html, contains('data-question-open="whatsapp"'));
      // The sheet: the product, the questions to tap, the two channels.
      expect(html, contains('<dialog id="pregunta" class="qs"'));
      expect(
        html,
        contains('data-product-id="6f1d2a3e-0000-4000-8000-000000000911"'),
      );
      expect(html, contains('data-action="/cuenta/accion"'));
      expect(html, contains('data-sug="¿Le sirve a mi bicicleta?"'));
      expect(html, contains(PublicProductQuestion.sendWhatsApp));
      expect(html, contains(PublicProductQuestion.sendChat));
      expect(html, contains('.qs-chip{'));
      expect(html, contains("var PENDING = 'vb-question'"));
      expect(
        html,
        contains('data-question-sug="¿Le sirve a mi bicicleta?"'),
        reason: 'the help card marks its own question',
      );
      expect(html, contains('Preguntar por este producto'));
    });

    test('a store without WhatsApp asks by the chat only', () async {
      final html = await _html();
      expect(html, contains('data-question-open="chat"'));
      expect(html, contains('href="/cuenta/chats"'));
      final out = await _html(
        page: _page(
          product: {..._product(), 'stock_quantity': 0, 'inventory_qty': 0},
        ),
      );
      expect(out, contains('<div class="qbox-ch one">'));
      expect(html, isNot(contains('class="qs-btn qs-wa"')));
      expect(html, contains(PublicProductQuestion.sendChat));
    });

    test(
      'out of stock it invites the question; the template hides it',
      () async {
        final out = await _html(
          page: _page(
            product: {..._product(), 'stock_quantity': 0, 'inventory_qty': 0},
          ),
        );
        expect(out, contains('<div class="qbox lead"'));
        expect(
          out,
          contains(PublicProductQuestion.defaultTitle(inStock: false)),
        );
        expect(out, contains('data-sug="¿Cuándo les llega?"'));

        final shell = _shell();
        shell['settings'] = {
          ...shell['settings'] as Map,
          websiteProductPageTemplateSettingKey:
              const WebsiteProductPageTemplate(
                askTitle: '¿Te ayudamos a elegir?',
              ).encode(),
        };
        expect(
          await _html(shell: shell),
          contains('¿Te ayudamos a elegir? Escríbenos'),
          reason: 'the editor\'s words name the link too',
        );
        expect(
          await _html(
            shell: shell,
            page: _page(
              product: {..._product(), 'stock_quantity': 0, 'inventory_qty': 0},
            ),
          ),
          contains('<p class="qbox-title">¿Te ayudamos a elegir?</p>'),
        );
        shell['settings'] = {
          ...shell['settings'] as Map,
          websiteProductPageTemplateSettingKey:
              const WebsiteProductPageTemplate(
                showAsk: false,
                showHelp: false,
              ).encode(),
        };
        final hidden = await _html(shell: shell);
        expect(hidden, isNot(contains('class="qbox')));
        expect(hidden, isNot(contains('<dialog id="pregunta"')));
        expect(hidden, isNot(contains('.qs-chip{')));
      },
    );

    // «Se vende a pedido» (2026-11-03), bought straight away since
    // 2026-11-20: sold out with what the supplier can bring (the reads merge
    // it as `on_order` with how many one purchase may take), the page sells
    // it with the cart and says only its dispatch time, never «a pedido»; a
    // related card carries no tag; Google still reads a back order. Without
    // terms, sold out as before.
    test(
      'sold out but brought by the supplier, it sells with its dispatch time',
      () async {
        const lead = {'leadDaysMin': 3, 'leadDaysMax': 5, 'maxQuantity': 4};
        const soldOut = {'stock_quantity': 0, 'inventory_qty': 0};
        final html = await _html(
          page: {
            ..._page(product: {..._product(), ...soldOut, 'on_order': lead}),
            'related': [
              {
                ..._product(name: 'Horquilla vecina', sku: 'H912'),
                'id': '6f1d2a3e-0000-4000-8000-000000000912',
                ...soldOut,
                'on_order': lead,
              },
            ],
          },
        );
        expect(html, contains('<p class="avail-ok">'));
        expect(html, contains('Despacho en 3 a 5 días hábiles'));
        // «Precio y disponibilidad actualizados» left the page (owner,
        // 2026-11-20); the stock line is the first of the availability box.
        expect(html, isNot(contains('Precio y disponibilidad actualizados.')));
        expect(html, contains('<form class="cart"'));
        expect(html, contains('data-max="4"'));
        expect(html, isNot(contains('A pedido')));
        expect(html, isNot(contains('a pedido')));
        expect(html, isNot(contains('class="quote-box"')));
        expect(html, isNot(contains('class="out')));
        expect(html, contains('"availability":"https://schema.org/BackOrder"'));
        expect(html, isNot(contains('<p class="avail-out">')));
        expect(html, isNot(contains('<span class="out">Agotado</span>')));

        final plain = await _html(
          page: _page(product: {..._product(), ...soldOut}),
        );
        expect(plain, contains('<p class="avail-out">'));
        expect(
          plain,
          contains('"availability":"https://schema.org/OutOfStock"'),
        );
        // Not offered without stock (20261103070000): no quote box, only the
        // question.
        expect(plain, isNot(contains('Te lo conseguimos')));
        expect(plain, contains('<p class="unavailable">NO DISPONIBLE</p>'));

        final quoted = await _html(
          page: _page(
            product: {..._product(), ...soldOut, 'sold_out_offer': 'quote'},
          ),
        );
        expect(quoted, contains('<p class="avail-out">'));
        expect(quoted, contains('Te lo conseguimos'));
        expect(
          quoted,
          contains('"availability":"https://schema.org/OutOfStock"'),
        );
      },
    );
  });

  // Modelos con tallas y colores (20261120230000): the page of a variant
  // shows its model's selector, each value a link to its own page; a size
  // this color does not come in is crossed out and not a link; Google reads
  // one ProductGroup; a related model's card says how many it comes in.
  group('a model with sizes and colors', () {
    Map<String, dynamic> variant(
      String id,
      String name,
      String sku, {
      required String color,
      required String size,
      int stock = 2,
      int price = 65990,
    }) => {
      ..._product(name: name, sku: sku),
      'id': '6f1d2a3e-0000-4000-8000-0000000007$id',
      'price': price,
      'stock_quantity': stock,
      'inventory_qty': stock,
      'image_urls': ['https://example.invalid/$sku.jpg'],
      'options': {'Color': color, 'Talla': size},
    };
    final bnSm = variant(
      '01',
      'Rodillera Suntour 3DF 5.0 Blanco/Negro S/M',
      'R01',
      color: 'Blanco/Negro',
      size: 'S/M',
    );
    final bnXl = variant(
      '02',
      'Rodillera Suntour 3DF 5.0 Blanco/Negro L/XL',
      'R02',
      color: 'Blanco/Negro',
      size: 'L/XL',
      stock: 0,
    );
    final bnXxl = variant(
      '03',
      'Rodillera Suntour 3DF 5.0 Blanco/Negro XXL',
      'R03',
      color: 'Blanco/Negro',
      size: 'XXL',
      stock: 1,
    );
    final nXxl = variant(
      '04',
      'Rodillera Suntour 3DF 5.0 Negra XXL',
      'R04',
      color: 'Negra',
      size: 'XXL',
      stock: 3,
      price: 67990,
    );
    final model = {
      'id': 'model-1',
      'name': 'Rodillera Suntour 3DF 5.0',
      'axes': [
        {
          'name': 'Color',
          'values': ['Blanco/Negro', 'Negra'],
        },
        {
          'name': 'Talla',
          'values': ['S/M', 'L/XL', 'XXL'],
        },
      ],
      'variants': [bnSm, bnXl, bnXxl, nXxl],
    };
    String path(Map<String, dynamic> row) =>
        publicProductPath(Product.fromJson(row));
    // The page's own row comes without options, as get_public_product_page_v2
    // returns it: the current size and color are read from the model's
    // variants (2026-11-20: a fixture with options on the row hid that the
    // live page marked no size and crossed them all out).
    Future<String> pageOf(Map<String, dynamic> row) async => _withSharedFiles(
      await (await _get(
        _FakeReads(
          page: {
            ..._page(product: {...row}..remove('options')),
            'model': model,
          },
        ),
        path(row),
      )).readAsString(),
    );

    test('the selector links each value to its own page', () async {
      final html = await pageOf(bnSm);
      expect(html, contains('<div class="variant-picker">'));
      expect(
        html,
        contains('<h1>Rodillera 3DF 5.0</h1>'),
        reason: 'the model, without the brand the line above names',
      );
      expect(html, contains('Color: <strong>Blanco/Negro</strong>'));
      expect(html, contains('class="swatch-opt on" aria-current="true"'));
      // Negra does not come in S/M: its tile goes to the Negra it comes in.
      expect(
        html,
        contains(
          '<a class="swatch-opt" aria-label="Color Negra" title="Negra" '
          'href="${path(nXxl)}">',
        ),
      );
      expect(html, contains('class="size-opt on" aria-current="true"'));
      // L/XL exists but cannot be bought now: crossed out, still its page.
      expect(
        html,
        contains(
          '<a class="size-opt off" aria-label="Talla L/XL, agotado" '
          'title="L/XL" href="${path(bnXl)}">',
        ),
      );
      expect(
        html,
        contains(
          '<a class="size-opt" aria-label="Talla XXL" title="XXL" '
          'href="${path(bnXxl)}">',
        ),
      );
      expect(html, contains('¿Dudas con la talla? Escríbenos'));
    });

    test(
      'a size the color does not come in is crossed out, not a link',
      () async {
        final html = await pageOf(nXxl);
        expect(html, contains('Color: <strong>Negra</strong>'));
        expect(
          html,
          contains('<span class="size-opt off" aria-disabled="true"'),
        );
        expect(html, isNot(contains('href="${path(bnSm)}">S/M')));
        expect(
          html,
          contains(
            '<a class="swatch-opt" aria-label="Color Blanco/Negro" '
            'title="Blanco/Negro" href="${path(bnXxl)}">',
          ),
          reason: 'Blanco/Negro keeps the size XXL',
        );
      },
    );

    test('Google reads one ProductGroup with every variant', () async {
      final html = await pageOf(bnSm);
      expect(html, contains('"@type":"ProductGroup"'));
      expect(html, contains('"productGroupID":"model-1"'));
      expect(
        html,
        contains(
          '"variesBy":["https://schema.org/color","https://schema.org/size"]',
        ),
      );
      expect(html, contains('"size":"L/XL"'));
      expect(html, contains('"color":"Negra"'));
      expect(
        html,
        contains('"availability":"https://schema.org/OutOfStock"'),
        reason: 'the L/XL that cannot be bought now',
      );
      expect(html, isNot(contains('"@type":"Product","name":"Horquilla')));
    });

    test('without a model the page has no selector', () async {
      final html = await _html();
      expect(html, isNot(contains('class="variant-picker"')));
      expect(html, isNot(contains('ProductGroup')));
      // The script names both; the markup has neither.
      expect(html, contains('<div class="gallery">'));
      expect(html, isNot(contains('<dialog id="opciones"')));
    });

    // 2026-11-21, the owner: changing size or color was «lento… hace un
    // refresh medio raro» (each choice reloaded the page, 1.2–1.4 s to its
    // first byte). The page script asks for the product part alone and
    // swaps it in; the photos stay when the color does.
    test('a size or color comes as the product part alone', () async {
      final response = await _get(
        _FakeReads(
          page: {
            ..._page(product: {...bnXxl}..remove('options')),
            'model': model,
          },
        ),
        path(bnXxl),
        headers: {'x-vinabike-part': 'product'},
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], 'noindex');
      expect(response.headers['vary'], contains('x-vinabike-part'));
      expect(html, contains('<main id="contenido">'));
      expect(html, contains('data-product-id="${bnXxl['id']}"'));
      expect(html, contains('Talla: <strong>XXL</strong>'));
      expect(html, contains('<title>'));
      expect(html, contains('rel="canonical"'));
      expect(html, contains('data-question'));
      // Nothing the page already has: header, footer, styles, scripts.
      expect(html, isNot(contains('<style')));
      expect(html, isNot(contains('<script')));
      expect(html, isNot(contains('<header')));
      expect(html, isNot(contains('<footer')));
      expect(html.length, lessThan(40000));
      // The whole page says it varies by that header.
      final whole = await _get(
        _FakeReads(
          page: {
            ..._page(product: {...bnXxl}..remove('options')),
            'model': model,
          },
        ),
        path(bnXxl),
      );
      expect(whole.headers['vary'], contains('x-vinabike-part'));
      expect(await whole.readAsString(), contains('<style'));
    });

    test('the photos say which color they show', () async {
      expect(await pageOf(bnSm), contains('data-look="Blanco/Negro"'));
      expect(await pageOf(nXxl), contains('data-look="Negra"'));
    });

    test('the sticky bar opens a layer to choose the options', () async {
      final html = await pageOf(bnSm);
      expect(html, contains('<div class="buybar sized" data-buybar hidden>'));
      expect(
        html,
        contains(
          '<dialog id="opciones" class="opts-sheet" '
          'aria-labelledby="opts-title" data-opts-sheet>',
        ),
      );
      expect(html, contains('>Elige color y talla</h2>'));
      expect(html, contains('data-opts-picker'));
      expect(html, contains('data-opts-add'));
      // The script that opens it and swaps the variants in.
      expect(html, contains("'x-vinabike-part': 'product'"));
      expect(html, contains('history.replaceState'));
    });

    test('a choice keeps the pictures already drawn as they are and decodes '
        'the new ones in sight before they take their place (2026-11-22: '
        'each choice made the swatches and the photo blink)', () async {
      final html = await pageOf(bnSm);
      // The page's swap and the layer's copy of the selector.
      expect(html, contains('keepImages(drawnImages(leaving), coming)'));
      expect(html, contains('keepImages(drawnImages([slot]), [copy])'));
      // The new photo, swatches and thumbnails, decoded first.
      expect(html, contains('img.decode()'));
      expect(html, contains('return ready(part).then('));
      // A finger on a choice asks for its photo too.
      expect(html, contains('partOf(path).then(warm)'));
      // And Android's tap highlight does not paint the choice blue for a
      // moment (the owner's video, 2026-11-22): it marks itself at once.
      for (final rule in ['.swatch-opt{', '.size-opt{']) {
        final at = html.indexOf(rule);
        expect(
          html.substring(at, html.indexOf('}', at)),
          contains('-webkit-tap-highlight-color:transparent'),
        );
      }
    });

    // 2026-12-15: the owner asked whether a frame sold by sizes had a size
    // guide and approved its canvas. The figures are the variants' own, from
    // their sheets (`variants[].fit`, 20261215201743).
    group('its size guide', () {
      Map<String, dynamic> fitted(
        Map<String, dynamic> row,
        num min,
        num max, [
        num? reach,
      ]) => {
        ...row,
        'fit': {'height_min_cm': min, 'height_max_cm': max, 'reach_mm': ?reach},
      };
      final sm = fitted(bnSm, 160, 165, 440);
      final xl = fitted(bnXl, 165, 185, 470);
      final xxl = fitted(bnXxl, 180, 190, 490);
      final blackXxl = fitted(nXxl, 180, 190, 490);
      Future<String> guided(
        Map<String, dynamic> row, {
        List<Map<String, dynamic>>? variants,
        WebsiteProductPageTemplate? template,
      }) async {
        final shell = _shell();
        if (template != null) {
          shell['settings'] = {
            ...shell['settings'] as Map,
            websiteProductPageTemplateSettingKey: template.encode(),
          };
        }
        return _withSharedFiles(
          await (await _get(
            _FakeReads(
              page: {
                ..._page(
                  product: {...row}
                    ..remove('options')
                    ..remove('fit'),
                ),
                'model': {
                  ...model,
                  'variants': variants ?? [sm, xl, xxl, blackXxl],
                },
              },
              shell: shell,
            ),
            path(row),
          )).readAsString(),
        );
      }

      // Without the line breaks and the indentation of the markup.
      String flat(String html) => html.replaceAll(RegExp(r'\n\s*'), '');

      test('each size says its height, and a table compares them', () async {
        final html = flat(await guided(xxl));
        expect(
          html,
          contains(
            '<p class="pick-head guided"><span>Talla: <strong>XXL</strong>'
            '<span class="pick-fit"> · 1,80 a 1,90 m</span></span>'
            '<span class="pick-note">Medidas del fabricante</span></p>',
          ),
        );
        expect(html, contains('<ul class="size-list guided">'));
        expect(
          html,
          contains(
            '<a class="size-opt" aria-label="Talla S/M, estatura 1,60 a '
            '1,65 m" title="S/M" data-fit="1,60 a 1,65 m" '
            'href="${path(sm)}"><b>S/M</b><span>1,60–1,65 m</span></a>',
          ),
        );
        // The colors stay as they were: the guide is about sizes.
        expect(html, contains('Color: <strong>Blanco/Negro</strong></p>'));
        expect(
          html,
          contains(
            '<section class="size-guide" aria-labelledby="guia-de-tallas">'
            '<h2 id="guia-de-tallas">Guía de tallas</h2><table>'
            '<thead><tr><th scope="col">Talla</th><th scope="col">Estatura'
            '</th><th scope="col">Reach</th></tr></thead><tbody>'
            '<tr data-size="S/M"><th scope="row">S/M</th>'
            '<td>1,60 a 1,65 m</td><td>440 mm</td></tr>'
            '<tr data-size="L/XL"><th scope="row">L/XL</th>'
            '<td>1,65 a 1,85 m</td><td>470 mm</td></tr>'
            '<tr data-size="XXL" aria-current="true"><th scope="row">XXL</th>'
            '<td>1,80 a 1,90 m</td><td>490 mm</td></tr></tbody></table>'
            '<p>Entre 1,80 y 1,85 m calzan dos tallas: L/XL es más corta y '
            'ágil; XXL, más larga y estable. Reach: largo del cuadro desde '
            'la caja de motor hasta la dirección.</p></section>',
          ),
        );
        // Between the sizes and the stock, as the approved canvas.
        final at = [
          'class="size-list guided"',
          'class="size-guide"',
          'class="avail"',
          '<form class="cart"',
        ].map(html.indexOf).toList();
        expect(at, [...at]..sort());
        expect(at.first, isPositive);
      });

      test('the guide shows every size, also one this color does not come '
          'in', () async {
        final html = await guided(blackXxl);
        expect(
          html,
          contains(
            '<span class="size-opt off" aria-disabled="true" '
            'aria-label="Talla S/M, estatura 1,60 a 1,65 m, no viene en esta '
            'combinación" title="S/M" data-fit="1,60 a 1,65 m"><b>S/M</b>'
            '<span>1,60–1,65 m</span></span>',
          ),
        );
        expect(html, contains('<tr data-size="S/M">'));
        expect(html, contains('<tr data-size="XXL" aria-current="true">'));
      });

      test('the buttons say the size they add', () async {
        final html = await guided(xxl);
        // Whole, and with the short word for a narrow column.
        expect(
          html,
          contains(
            '<span class="add-text"><span data-add-label>'
            '<span class="add-wide">Agregar al carrito</span>'
            '<span class="add-tight">Agregar</span></span>'
            '<span class="add-size"> · Talla XXL</span></span>',
          ),
        );
        // On the phone, how many and which size; the layer shows the rest.
        expect(
          html,
          contains('<span data-buybar-label>Agregar · Talla XXL</span>'),
        );
        expect(
          html,
          contains(
            '<div class="buybar-qty" role="group" aria-label="Cantidad">',
          ),
        );
        expect(html, isNot(contains('<span class="buybar-name">')));
        // The label a person wrote is said whole in both.
        final own = await guided(
          xxl,
          template: const WebsiteProductPageTemplate(
            addToCartLabel: 'Lo quiero',
          ),
        );
        expect(
          own,
          contains(
            '<span data-add-label>Lo quiero</span>'
            '<span class="add-size"> · Talla XXL</span>',
          ),
        );
        expect(
          own,
          contains('<span data-buybar-label>Lo quiero · Talla XXL</span>'),
        );
      });

      test('a size without its height says nothing, and is not in the '
          'table', () async {
        final html = await guided(xxl, variants: [sm, bnXl, xxl, blackXxl]);
        expect(
          html,
          contains('title="L/XL" href="${path(bnXl)}"><b>L/XL</b></a>'),
        );
        expect(html, isNot(contains('<tr data-size="L/XL">')));
        expect(html, contains('<tr data-size="XXL" aria-current="true">'));
        expect(
          html,
          isNot(contains('calzan dos tallas')),
          reason: 'S/M and XXL share no height',
        );
      });

      test('without a reach the table has two columns', () async {
        final html = await guided(
          xxl,
          variants: [
            fitted(bnSm, 160, 175),
            fitted(bnXxl, 172, 188),
            fitted(nXxl, 172, 188),
          ],
        );
        expect(html, isNot(contains('>Reach</th>')));
        expect(html, isNot(contains('Reach:')));
        expect(
          html,
          contains('<p>Entre 1,72 y 1,75 m calzan dos tallas: S/M y XXL.</p>'),
        );
      });

      test('a model without heights has no guide, nor an empty one', () async {
        final html = await pageOf(bnXxl);
        expect(html, isNot(contains('class="size-guide"')));
        expect(html, isNot(contains('Guía de tallas')));
        expect(html, isNot(contains('Medidas del fabricante')));
        expect(html, isNot(contains('data-fit=')));
        expect(
          html,
          contains('<p class="pick-head">Talla: <strong>XXL</strong></p>'),
        );
        expect(html, contains('<ul class="size-list">'));
        // Nor one with a single size that says it.
        final single = await guided(xxl, variants: [bnSm, bnXl, xxl, nXxl]);
        expect(single, isNot(contains('class="size-guide"')));
        expect(single, isNot(contains('data-fit=')));
      });

      test(
        'the editor writes its title and its note, and takes it away',
        () async {
          final written = await guided(
            xxl,
            template: const WebsiteProductPageTemplate(
              sizeGuideTitle: '¿Cuál es tu talla?',
              sizeGuideNote: 'Según la marca',
            ),
          );
          expect(
            written,
            contains('<h2 id="guia-de-tallas">¿Cuál es tu talla?</h2>'),
          );
          expect(
            written,
            contains('<span class="pick-note">Según la marca</span>'),
          );
          final quiet = await guided(
            xxl,
            template: const WebsiteProductPageTemplate(sizeGuideNote: ''),
          );
          expect(quiet, isNot(contains('class="pick-note"')));
          expect(quiet, contains('class="size-guide"'));
          final off = await guided(
            xxl,
            template: const WebsiteProductPageTemplate(showSizeGuide: false),
          );
          expect(off, isNot(contains('class="size-guide"')));
          expect(off, isNot(contains('data-fit=')));
          expect(off, isNot(contains('Estatura recomendada')));
        },
      );

      test('Google reads each size as it did, and who it is for', () async {
        final html = await guided(xxl);
        final group =
            [
              for (final match in RegExp(
                r'<script type="application/ld\+json">(.*?)</script>',
                dotAll: true,
              ).allMatches(html))
                ...(jsonDecode(match.group(1)!) as Map)['@graph'] as List? ??
                    const [],
            ].cast<Map<String, dynamic>>().singleWhere(
              (node) => node['@type'] == 'ProductGroup',
            );
        final variants = (group['hasVariant'] as List)
            .cast<Map<String, dynamic>>();
        expect(
          [for (final variant in variants) variant['size']],
          ['S/M', 'L/XL', 'XXL', 'XXL'],
        );
        expect(variants.first['additionalProperty'], [
          {
            '@type': 'PropertyValue',
            'name': 'Estatura recomendada',
            'value': '1,60 a 1,65 m',
            'minValue': 160,
            'maxValue': 165,
            'unitCode': 'CMT',
          },
          {'@type': 'PropertyValue', 'name': 'Reach', 'value': '440 mm'},
        ]);
        // The page's own variant keeps its technical sheet beside it.
        expect(
          [
            for (final property in variants[2]['additionalProperty'] as List)
              (property as Map)['name'],
          ],
          ['Recorrido', 'Estatura recomendada', 'Reach'],
        );
        // Without the guide nothing is declared that the page does not say.
        expect(await pageOf(bnXxl), isNot(contains('Estatura recomendada')));
      });

      test('a choice marks its height and its row before its page arrives; '
          'how many stays', () async {
        final html = await guided(xxl);
        expect(html, contains("fit.textContent = a.dataset.fit ? ' · ' + "));
        expect(html, contains("querySelectorAll('.size-guide tr[data-size]')"));
        expect(html, contains('[data-bar-step]'));
        expect(html, contains('if (has && wanted > 1) has.value ='));
      });
    });

    test(
      'a related model says how many it comes in and from what price',
      () async {
        final read = {
          ..._page(),
          'related': [
            {
              ..._product(name: 'Guante Suntour Grip M', sku: 'G01'),
              'id': '6f1d2a3e-0000-4000-8000-000000000801',
              'model_id': 'model-2',
              'model_name': 'Guante Suntour Grip',
              'model_summary': {
                'variants': 3,
                'axes': [
                  {'name': 'Color', 'count': 3},
                  {'name': 'Talla', 'count': 2},
                ],
                'priceMin': 29990,
                'priceMax': 31990,
              },
            },
          ],
        };
        final html = await _html(page: read);
        expect(html, contains('<li class="card has-brand has-variants">'));
        expect(html, contains('>Guante Suntour Grip</span>'));
        expect(
          html,
          contains('<span class="model-vars">3 colores · 2 tallas</span>'),
        );
        expect(html, contains(r'Desde $ 29.990'));
      },
    );
  });

  group('the photos slide sideways (2026-11-20)', () {
    final product = {
      ..._product(),
      'image_urls': [
        'https://example.invalid/h911-1.jpg',
        'https://example.invalid/h911-2.jpg',
        'https://example.invalid/h911-3.jpg',
      ],
    };
    Future<String> pageOf(Map<String, dynamic> row) async => _withSharedFiles(
      await (await _get(
        _FakeReads(page: _page(product: row)),
        _canonical(row),
      )).readAsString(),
    );

    test(
      'every photo is a slide; only the first comes with the page',
      () async {
        final html = await pageOf(product);
        expect(
          html,
          contains(
            '<div class="slides" tabindex="0" '
            'aria-label="Fotos de Horquilla Suntour 29 Auron 35">',
          ),
        );
        expect(RegExp('<div class="slide">').allMatches(html), hasLength(3));
        final first = RegExp(
          '<img id="foto"[^>]*>',
        ).firstMatch(html)!.group(0)!;
        expect(first, contains('src="https://example.invalid/h911-1.jpg"'));
        expect(first, contains('fetchpriority="high"'));
        expect(first, isNot(contains('loading=')));
        for (final n in [2, 3]) {
          final later = RegExp(
            '<img [^>]*alt="Horquilla Suntour 29 Auron 35, foto $n de 3"[^>]*>',
          ).firstMatch(html)!.group(0)!;
          expect(later, contains('src="https://example.invalid/h911-$n.jpg"'));
          expect(later, contains('loading="lazy"'));
          expect(
            later,
            contains('alt="Horquilla Suntour 29 Auron 35, foto $n de 3"'),
          );
          expect(later, isNot(contains('fetchpriority')));
        }
        // The thumbnails slide the row: they no longer carry a photo to swap.
        expect(html, contains('aria-label="Foto 1 de 3" aria-current="true"'));
        // On the phone, dots take the thumbnails' place (the approved canvas).
        expect(html, contains('<div class="dots">'));
        expect(
          RegExp(
            r'<button type="button" aria-label="Foto \d de 3"[^>]*>'
            r'<span></span></button>',
          ).allMatches(html),
          hasLength(3),
        );
        expect(html, isNot(contains('data-src="https://example.invalid/h911')));
        // The page script follows the row and wakes the later photos.
        expect(html, contains("gallery.querySelector('.slides')"));
        expect(html, contains("photo.loading = 'eager'"));
      },
    );

    test('one photo is one slide, with nothing to slide', () async {
      final html = await pageOf(_product());
      expect(html, contains('<div class="slides">'));
      expect(RegExp('<div class="slide">').allMatches(html), hasLength(1));
      expect(html, isNot(contains('<ul class="thumbs"')));
      expect(html, isNot(contains('<div class="dots">')));
    });
  });

  group('«Tienda y taller» says where the shop is (2026-11-20)', () {
    Future<String> pageWith(Map<String, String> settings) async => (await _get(
      _FakeReads(
        page: _page(),
        shell: _shell()
          ..['settings'] = {...(_shell()['settings'] as Map), ...settings},
      ),
      _canonical(),
    )).readAsString();

    test('the real address, without the country, opens the map', () async {
      final html = await pageWith({
        'contact_address': 'Alvarez 32, Local 17, Viña del Mar, Chile',
        'google_maps_url': 'https://maps.google.com/?cid=161429',
      });
      expect(
        html,
        contains(
          '<a target="_blank" rel="noopener" '
          'href="https://maps.google.com/?cid=161429"><strong>Tienda y taller</strong>'
          '<span>Alvarez 32, Local 17, Viña del Mar</span></a>',
        ),
      );
      // The owner read «En Chile» as robotic; the pickup line says the
      // same address the same way (the footer keeps the full one).
      expect(html, isNot(contains('En Chile')));
      expect(
        html,
        contains(
          '<span>Retiro en tienda: Alvarez 32, Local 17, Viña del Mar</span>',
        ),
      );
    });

    test('without a saved map link it searches the name and address', () async {
      final html = await pageWith({});
      expect(
        html,
        contains(
          '<a target="_blank" rel="noopener" '
          'href="https://www.google.com/maps/search/?api=1&amp;query='
          'Vi%C3%B1abike%20Alvarez%2032%2C%20Vi%C3%B1a%20del%20Mar">'
          '<strong>Tienda y taller</strong>'
          '<span>Alvarez 32, Viña del Mar</span></a>',
        ),
      );
    });

    test('without an address there is no row', () async {
      final html = await pageWith({'contact_address': ' '});
      expect(html, isNot(contains('Tienda y taller')));
    });
  });

  test(
    'the public path is indexable; a filter or the hidden copy is not',
    () async {
      final public = await _get(
        _FakeReads(page: _page()),
        '/productos/horquilla-suntour-29-auron-35/H911',
      );
      expect(public.statusCode, 200);
      expect(public.headers['x-robots-tag'], isNull);
      expect(
        await public.readAsString(),
        contains(
          '<meta name="robots" content="index,follow,max-image-preview:large"/>',
        ),
      );
      final tracked = await _get(
        _FakeReads(page: _page()),
        '/productos/horquilla-suntour-29-auron-35/H911?utm_source=ig',
      );
      expect(tracked.headers['x-robots-tag'], isNull);
      final sorted = await _get(
        _FakeReads(page: _page()),
        '/productos/horquilla-suntour-29-auron-35/H911?sort=price_asc',
      );
      expect(sorted.headers['x-robots-tag'], 'noindex');
    },
  );

  test(
    'catalog text is escaped in the page and in the structured data',
    () async {
      final hostile = '<script>alert("x")</script> & "comillas"';
      final response = await _get(
        _FakeReads(
          page: _page(product: _product(name: hostile)),
        ),
        _canonical(_product(name: hostile)),
      );
      final html = await response.readAsString();
      expect(html, isNot(contains('<script>alert')));
      expect(html, contains('&lt;script&gt;alert'));
      final jsonLd = RegExp(
        r'<script type="application/ld\+json">(.*?)</script>',
        dotAll: true,
      ).allMatches(html).map((match) => match.group(1)!).join();
      expect(jsonLd, isNot(contains('<')));
      expect(jsonLd, contains(r'\u0026'));
    },
  );

  test(
    'breadcrumbs link public categories and menus resolve like the store',
    () async {
      final response = await _get(_FakeReads(page: _page()), _canonical());
      final html = await response.readAsString();
      final crumbs = RegExp(
        r'<nav class="crumbs".*?</nav>',
        dotAll: true,
      ).firstMatch(html)!.group(0)!;
      expect(crumbs, contains('href="/productos/categoria/componentes"'));
      expect(crumbs, contains('href="/productos/categoria/horquillas"'));
      // The category menu becomes its clean path, the published page its route,
      // and a link to an unpublished page is not drawn.
      expect(
        html,
        contains('<a href="/productos/categoria/horquillas">Horquillas</a>'),
      );
      expect(html, contains('<a href="/contacto">Contacto</a>'));
      expect(html, isNot(contains('Página borrador')));
    },
  );

  test('pages are gzipped for a client that asks', () async {
    final response = await _get(
      _FakeReads(page: _page()),
      _canonical(),
      headers: {'accept-encoding': 'gzip, deflate, br'},
    );
    expect(response.headers['content-encoding'], 'gzip');
    // A product page also varies by the part the page script asks for
    // (2026-11-21).
    expect(response.headers['vary'], 'accept-encoding, x-vinabike-part');
    final bytes = await response.read().expand((chunk) => chunk).toList();
    expect(utf8.decode(gzip.decode(bytes)), contains('<!DOCTYPE html>'));
    final plain = await _get(_FakeReads(page: _page()), _canonical());
    expect(plain.headers['content-encoding'], isNull);
  });

  test('an unknown SKU or path is a 404, a failed read a 503', () async {
    expect((await _get(_FakeReads(), '/productos/x/NOPE')).statusCode, 404);
    expect(
      (await _get(_FakeReads(page: _page()), '/contacto')).statusCode,
      404,
    );
    final failed = await _get(_FakeReads(fail: true), '/productos/x/H911');
    expect(failed.statusCode, 503);
    expect(failed.headers['cache-control'], 'private, no-cache');
    expect(
      (await _get(
        _FakeReads(page: _page()),
        '/productos/x/H911',
        method: 'POST',
      )).statusCode,
      405,
    );
  });

  group('a product the store no longer shows (20261211201500)', () {
    /// A like product as `get_public_retired_product_v1` hands it, completed
    /// as the reads complete it: [onOrder] merges its sold-out offer.
    Map<String, dynamic> like(
      int n, {
      int stock = 2,
      bool photo = true,
      bool onOrder = false,
    }) => {
      ..._product(name: 'Horquilla parecida $n', sku: 'P$n'),
      'id': '7a000000-0000-4000-8000-00000000000$n',
      'stock_quantity': stock,
      'inventory_qty': stock,
      'image_urls': photo ? ['https://example.invalid/p$n.jpg'] : <String>[],
      if (onOrder) ...{
        'sold_out_offer': 'on_order',
        'on_order': {'leadDaysMin': 3, 'leadDaysMax': 5, 'maxQuantity': 2},
      },
    };

    RetiredProductReads retired({
      bool hidden = true,
      String? categoryId = _child,
      List<Object?>? related,
    }) => (
      hidden: hidden,
      categoryId: categoryId,
      related:
          related ??
          [
            like(1),
            like(2, stock: 0, onOrder: true),
            like(3, stock: 0),
            like(4, photo: false),
          ],
      brandRows: const [
        {'id': 'b1', 'name': 'Suntour', 'tenant_id': null, 'is_active': true},
      ],
      thumbnails: const [],
    );

    String pathOf(Map<String, dynamic> row) =>
        publicProductPath(Product.fromJson(row));

    test('hidden on purpose, it answers 410 with like products for sale and '
        'the way to its category', () async {
      final reads = _FakeReads(retired: {'H616': retired()});
      final response = await _get(reads, '/productos/horquilla-xct30/H616');
      expect(response.statusCode, 410);
      expect(response.headers['x-robots-tag'], 'noindex');
      final html = await response.readAsString();
      expect(html, contains('Este producto ya no está a la venta en la web'));
      expect(html, contains('<meta name="robots" content="noindex'));
      expect(
        html,
        contains(
          '<a class="primary-link" href="/productos/categoria/horquillas">'
          'Ver Horquillas</a>',
        ),
      );
      expect(html, contains('data-list-id="ficha-retirada"'));
      // In stock, and sold out but bought with its dispatch time.
      expect(html, contains('href="${pathOf(like(1))}"'));
      expect(html, contains('href="${pathOf(like(2, onOrder: true))}"'));
      // Its card never says «a pedido» nor «Agotado»: its page says the
      // dispatch time (20261120210000).
      expect(html, isNot(contains('>Agotado<')));
      // Sold out without an offer, or without a photo for its card: not
      // offered.
      expect(html, isNot(contains('href="${pathOf(like(3))}"')));
      expect(html, isNot(contains('href="${pathOf(like(4))}"')));
      // The page read first, then the old paths, then the retired read.
      expect(reads.requested, ['H616', 'retired:H616']);
    });

    test('a product on the web that fails another step answers 404 with '
        'the like products', () async {
      final response = await _get(
        _FakeReads(retired: {'H616': retired(hidden: false)}),
        '/productos/horquilla-xct30/H616',
      );
      expect(response.statusCode, 404);
      expect(response.headers['x-robots-tag'], 'noindex');
      final html = await response.readAsString();
      expect(html, contains('Producto no encontrado'));
      expect(html, contains('href="${pathOf(like(1))}"'));
    });

    test(
      'an unknown code is the 404 of always, without like products',
      () async {
        final reads = _FakeReads();
        final response = await _get(reads, '/productos/x/NOPE');
        expect(response.statusCode, 404);
        final html = await response.readAsString();
        expect(html, contains('Producto no encontrado'));
        expect(html, isNot(contains('related-cards')));
        expect(reads.requested, ['NOPE', 'retired:NOPE']);
      },
    );

    test('an old path kept as an alias still goes to its product', () async {
      final product = _product();
      final reads = _FakeReads(
        aliases: {'/productos/nombre-viejo/H616': product['id'] as String},
        byId: {product['id'] as String: product},
        retired: {'H616': retired()},
      );
      final response = await _get(reads, '/productos/nombre-viejo/H616');
      expect(response.statusCode, 301);
      expect(response.headers['location'], _canonical());
      expect(reads.requested, isNot(contains('retired:H616')));
    });

    test(
      'without a category with something for sale it links to the store',
      () async {
        for (final category in [null, _hidden]) {
          final html = await (await _get(
            _FakeReads(
              retired: {
                'H616': retired(categoryId: category, related: const []),
              },
            ),
            '/productos/x/H616',
          )).readAsString();
          expect(
            html,
            contains(
              '<a class="primary-link" href="/productos">'
              'Ver todos los productos</a>',
            ),
            reason: '$category',
          );
          expect(html, isNot(contains('related-cards')), reason: '$category');
        }
      },
    );

    test(
      'a SKU with a space is asked decoded, as the page read asks it',
      () async {
        final reads = _FakeReads(retired: {'RDM37 SD': retired()});
        final response = await _get(reads, '/productos/cambio/RDM37%20SD');
        expect(response.statusCode, 410);
        expect(reads.requested, ['RDM37 SD', 'retired:RDM37 SD']);
      },
    );
  });

  test('canonical and JSON-LD follow the editor\'s store_url', () async {
    final html = await _html(
      shell: {
        ..._shell(),
        'settings': {
          ..._shell()['settings'],
          'store_url': 'https://tienda.example/',
        },
      },
    );
    expect(html, contains('href="https://tienda.example/productos/'));
    expect(
      html,
      contains('"item":"https://tienda.example/productos/categoria/'),
    );
  });

  test(
    'related cards use the canonical brand and their website fields',
    () async {
      final page = _page();
      page['related'] = [
        {
          ...(page['related'] as List).first as Map<String, dynamic>,
          'brand_id': 'b1',
          'brand': 'nombre viejo',
          'website_name': 'Nombre del sitio de la vecina',
        },
      ];
      final html = await _html(page: page);
      expect(html, contains('Nombre del sitio de la vecina'));
    },
  );

  test('menus keep each item\'s phone and desktop visibility', () async {
    final html = await _html(
      shell: {
        ..._shell(),
        'navigation': [
          _nav('a', 'Sólo escritorio', mobile: false),
          _nav('b', 'Sólo teléfono', desktop: false),
          _nav('c', 'En ninguno', desktop: false, mobile: false),
        ],
      },
    );
    // The desktop menu and the phone's sheet are Flutter's two projections.
    final desktop = html.substring(
      html.indexOf('<nav class="menu"'),
      html.indexOf('</nav>', html.indexOf('<nav class="menu"')),
    );
    final sheet = html.substring(
      html.indexOf('<div class="menu-sheet"'),
      html.indexOf('</nav>', html.indexOf('<div class="menu-sheet"')),
    );
    expect(desktop, contains('Sólo escritorio'));
    expect(desktop, isNot(contains('Sólo teléfono')));
    expect(sheet, contains('Sólo teléfono'));
    expect(sheet, isNot(contains('Sólo escritorio')));
    expect(html, isNot(contains('En ninguno')));
  });

  test(
    'the footer draws groups with links, or one «Enlaces» list without groups',
    () async {
      final grouped = await _html(
        shell: {
          ..._shell(),
          'navigation': [
            _nav('g', 'Información', location: 'footer', value: ''),
            _nav('g1', 'Contacto', location: 'footer', parent: 'g'),
            _nav('solo', 'Suelto', location: 'footer'),
          ],
        },
      );
      expect(grouped, contains('<p class="foot-title">Información</p>'));
      expect(grouped, isNot(contains('Suelto')));

      final flat = await _html(
        shell: {
          ..._shell(),
          'navigation': [_nav('solo', 'Suelto', location: 'footer')],
        },
      );
      expect(flat, contains('<p class="foot-title">Enlaces</p>'));
      expect(flat, contains('<a href="/contacto">Suelto</a>'));
    },
  );

  test(
    'another store without a logo shows its name, never Viñabike\'s logo',
    () async {
      final html = await _html(
        config: const StorefrontConfig(
          supabaseUrl: 'https://example.invalid',
          publishableKey: 'test',
          tenantId: '00000000-0000-4000-8000-000000000000',
        ),
      );
      expect(html, isNot(contains('vinabike_logo')));
      expect(html, contains('<span class="logo-name">Viñabike</span>'));
    },
  );

  group('contact', () {
    Map<String, dynamic> shell() => {
      ..._shell(),
      'settings': {
        ...(_shell()['settings'] as Map),
        'contact_email': 'hola@taller.example',
        'contact_phone': '+56 9 1111 2222',
        'whatsapp': '+56 9 1111 2222',
        // A full address saved where a handle was expected.
        'instagram': 'https://www.instagram.com/taller.norte',
        'business_hours_json':
            '{"periods":[${[for (var day = 1; day <= 5; day++) '{"open":{"day":$day,"time":"1030"},"close":{"day":$day,"time":"1900"}}'].join(',')},'
            '{"open":{"day":6,"time":"1030"},"close":{"day":6,"time":"1530"}}]}',
      },
    };

    Map<String, Map<String, dynamic>> contact([
      Map<String, dynamic> data = const {},
    ]) => {
      'contacto': {
        'id': 'page-contacto',
        'slug': 'contacto',
        'title': 'Contacto',
        'meta_title': 'Contacto y Ubicación - Taller',
        'meta_description': 'Ubícanos en Viña del Mar.',
        'is_published': true,
        'website_blocks': [
          {
            'id': 'b-contacto',
            'block_type': 'contact',
            'order_index': 0,
            'is_visible': true,
            'block_data': {'title': '', ...data},
          },
        ],
      },
    };

    test('/contacto draws its title and its contact block, from the store\'s '
        'settings', () async {
      final response = await _get(
        _FakeReads(shell: shell(), editorPages: contact()),
        '/contacto',
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(html, contains('<title>Contacto y Ubicación - Taller</title>'));
      expect(html, contains('"@type":"ContactPage"'));
      expect(
        html,
        contains('href="https://vinabike.cl/contacto" rel="canonical"'),
      );
      expect(
        html,
        matches(
          RegExp(r'<h1>Contacto</h1>\s*<p>Ubícanos en Viña del Mar\.</p>'),
        ),
      );
      // A title taken away is not drawn, nor another in its place.
      expect(html, isNot(contains('class="contact-t"')));
      // The form writes to the store's mailbox, and checks itself.
      expect(html, contains('data-mail="hola@taller.example"'));
      expect(html, contains('data-required="Por favor ingresa tu nombre"'));
      expect(html, contains('data-min="El mensaje debe tener al menos'));
      expect(html, contains('document.querySelectorAll(".cn-form")'));
      // Writing on WhatsApp is under the form, in its column.
      expect(
        html,
        matches(
          RegExp(
            r'<div class="contact-main">\s*<form.*?</form>\s*'
            r'<div class="cn-card cn-wa">.*?<div class="contact-cards">\s*'
            r'<div class="cn-card">',
            dotAll: true,
          ),
        ),
      );
      // Hours grouped by the days that share them.
      expect(html, contains('<span>Lunes a Viernes</span>'));
      expect(html, contains('<span class="cn-time">10:30 - 19:00</span>'));
      expect(html, contains('<span>Domingo</span>'));
      expect(html, contains('<span class="cn-time">Cerrado</span>'));
      expect(html, contains('https://wa.me/56911112222?text='));
      // The saved full address is the link, not instagram.com/https://…
      expect(html, contains('href="https://www.instagram.com/taller.norte"'));
      expect(html, isNot(contains('instagram.com/https')));
      expect(html, isNot(contains('class="fb"')));
      final page = await _get(
        _FakeReads(shell: shell(), editorPages: contact()),
        '/pagina/contacto',
      );
      expect(page.statusCode, 301);
      expect(page.headers['location'], '/contacto');
    });

    test(
      'a contact block shows what it is told to, in its own words',
      () async {
        final response = await _get(
          _FakeReads(
            shell: shell(),
            editorPages: contact({
              'title': 'Visítanos',
              'showForm': false,
              'showHours': false,
              'showWhatsapp': false,
              'showSocial': false,
              'infoTitle': 'Dónde estamos',
              'infoTitleFormatting': {'fontSize': 22},
              'phoneTitle': 'Llámenos',
              'emailTitle': '',
              'contentWidth': 900,
            }),
          ),
          '/contacto',
        );
        final html = await response.readAsString();
        expect(html, contains('<h2 class="contact-t">Visítanos</h2>'));
        expect(
          html,
          matches(RegExp('<h3 style="[^"]*22px[^"]*">Dónde estamos</h3>')),
        );
        expect(html, contains('<p class="cn-dt">Dirección</p>'));
        expect(html, contains('<p class="cn-dt">Llámenos</p>'));
        expect(html, isNot(contains('<p class="cn-dt">Email</p>')));
        expect(html, contains('class="contact-cards row" data-count="1"'));
        expect(html, contains('--m-col:900px'));
        for (final gone in [
          'class="cn-form"',
          'class="cn-hours"',
          'class="cn-card cn-wa"',
          'class="cn-social"',
          'document.querySelectorAll(".cn-form")',
        ]) {
          expect(html, isNot(contains(gone)), reason: gone);
        }
      },
    );

    test('the form\'s fields are named by the block', () async {
      final response = await _get(
        _FakeReads(
          shell: shell(),
          editorPages: contact({'nameLabel': 'Su nombre', 'emailLabel': ''}),
        ),
        '/contacto',
      );
      final html = await response.readAsString();
      expect(
        html,
        contains('<label for="cn-b-contacto-nombre">Su nombre</label>'),
      );
      // One whose name was erased still says what it is for.
      expect(html, isNot(contains('<label for="cn-b-contacto-email"')));
      expect(
        html,
        matches(
          RegExp('<input id="cn-b-contacto-email"[^>]*aria-label="Email"'),
        ),
      );
    });

    test('an unpublished /contacto is a 404', () async {
      final response = await _get(_FakeReads(shell: shell()), '/contacto');
      expect(response.statusCode, 404);
      final html = await response.readAsString();
      // No form and no contact cards (the footer keeps its contact column).
      expect(html, isNot(contains('<form class="cn-form"')));
      expect(html, isNot(contains('class="cn-card')));
      expect(html, contains('<meta name="robots" content="noindex'));
    });

    test('without a mailbox the form cannot send', () async {
      final settings = Map<String, dynamic>.from(shell()['settings'] as Map)
        ..remove('contact_email');
      final response = await _get(
        _FakeReads(
          shell: {...shell(), 'settings': settings},
          editorPages: contact(),
        ),
        '/contacto',
      );
      final html = await response.readAsString();
      expect(html, contains('<button class="cn-send" type="submit" disabled'));
      expect(html, isNot(contains('action="mailto:')));
    });
  });

  test('the heading font is preloaded as its Latin subset', () async {
    final html = await _html();
    final preload = RegExp(
      r'<link[^>]*rel="preload"[^>]*as="font"[^>]*>',
    ).firstMatch(html)!.group(0)!;
    expect(preload, contains('.latin.woff2"'));
    expect(preload, contains('type="font/woff2"'));
    expect(preload, contains('crossorigin'));
    expect(html, contains('format("woff2")'));
  });

  test('each audience gets its own footer, as Flutter decides it', () async {
    final html = await _html(
      shell: {
        ..._shell(),
        'navigation': [
          _nav('g', 'Grupo', location: 'footer', value: '', mobile: false),
          _nav('g1', 'Contacto', location: 'footer', parent: 'g'),
          _nav('solo', 'Suelto', location: 'footer', desktop: false),
        ],
      },
    );
    // Flutter's two footers: columns from 800 px up, collapsible sections
    // below, each with its own audience.
    final wide = html.substring(
      html.indexOf('<div class="foot-wide">'),
      html.indexOf('<div class="foot-narrow">'),
    );
    final narrow = html.substring(html.indexOf('<div class="foot-narrow">'));
    expect(wide, contains('<p class="foot-title">Grupo</p>'));
    expect(wide, isNot(contains('Suelto')));
    expect(narrow, contains('<span>Enlaces</span>'));
    expect(narrow, contains('<a href="/contacto">Suelto</a>'));
    expect(narrow, isNot(contains('Grupo')));
  });

  test('the header and the footer say what their settings say, in the letters '
      'a person gave them', () async {
    final html = await _html(
      shell: {
        ..._shell(),
        'settings': {
          ...(_shell()['settings'] as Map),
          'contact_phone': '+56 9 1111 2222',
          'header_login_label': 'Mi cuenta',
          'footer_contact_title': 'Dónde estamos',
          'footer_legal': '© {año} {tienda} SpA',
          'header_letters': '{"menuLink":{"fontSize":17}}',
          'footer_letters': '{"footLink":{"fontSize":20}}',
        },
        'navigation': [
          _nav('m', 'Bicicletas'),
          _nav('g', 'Grupo', location: 'footer', value: ''),
          _nav('g1', 'Uno', location: 'footer', parent: 'g'),
          _nav('g2', 'Dos', location: 'footer', parent: 'g'),
        ],
      },
    );
    final year = DateTime.now().year;
    expect(html, contains('<p class="legal">© $year Viñabike SpA</p>'));
    expect(html, contains('<p class="foot-title">Dónde estamos</p>'));
    expect(html, matches(RegExp(r'</svg>\s*Mi cuenta\s*</a>')));
    // The letters of one are those of all of its name.
    for (final name in ['Uno', 'Dos']) {
      expect(
        html,
        matches(RegExp('<a href="[^"]*"><span style="[^"]*20px[^"]*">$name')),
      );
    }
    expect(
      html,
      matches(RegExp('<span style="[^"]*17px[^"]*">Bicicletas</span>')),
    );
    // Nothing of the editor's for a visitor.
    expect(html, isNot(contains('data-edit-text')));
    // Their design, with none of it.
    final plain = await _html();
    expect(plain, contains('© $year Viñabike. Todos los derechos reservados.'));
    expect(plain, contains('Iniciar sesión'));
  });

  test(
    'the wide footer is as wide as its widest row, as Flutter\'s Wrap',
    () async {
      final html = await _html(
        shell: {
          ..._shell(),
          'navigation': [
            _nav('a', 'Enlaces', location: 'footer', value: ''),
            _nav('a1', 'Uno', location: 'footer', parent: 'a'),
            _nav('b', 'Información', location: 'footer', value: ''),
            _nav('b1', 'Dos', location: 'footer', parent: 'b'),
          ],
        },
      );
      // Brand 250 + two columns + «Contacto», 200 each, 32 apart: 946 px in
      // one row; below that «Contacto» starts a row of its own under the
      // logo and the rows are 714 px wide, centered.
      expect(
        html,
        contains(
          '.foot-grid{justify-content:flex-start;width:calc('
          'var(--ft-brand,250px) + 3*var(--ft-col,200px) + '
          '3*var(--ft-gap,32px));',
        ),
      );
      expect(
        html,
        contains(
          '@container foot (width<946px){.foot-grid{width:calc('
          'var(--ft-brand,250px) + 2*var(--ft-col,200px) + '
          '2*var(--ft-gap,32px))}}',
        ),
      );
      expect(
        html,
        contains(
          '@container foot (width<714px){.foot-grid{width:calc('
          'var(--ft-brand,250px) + 1*var(--ft-col,200px) + '
          '1*var(--ft-gap,32px))}}',
        ),
      );
    },
  );

  test('the header and the footer are as large, and look, as the site says: '
      'nothing of it on a page while it is the design\'s', () async {
    Future<String> page(Map<String, String> settings) async {
      final shell = _shell();
      return _html(
        shell: {
          ...shell,
          'settings': {
            ...(shell['settings']! as Map).cast<String, Object?>(),
            ...settings,
          },
        },
      );
    }

    final plain = await page(const {});
    expect(plain, contains('<header class="top"'));
    expect(plain, contains('min-height:var(--hd-h,56px)'));
    expect(plain, isNot(contains('--hd-h:')));
    expect(plain, isNot(contains('--hd-bg:')));
    // A visitor's page carries no handles.
    expect(plain, isNot(contains('data-vb-measures')));

    final own = await page(const {
      'header_height': '80',
      'header_logo_height': '500',
      'footer_gap': '60',
      'footer_brand': '300',
      'header_bg_color': '#101418',
      'header_shadow': 'true',
      'header_navigation_uppercase': 'false',
      'tiktok': '@vinabike',
    });
    expect(own, contains('--hd-h:80px'));
    expect(own, contains('--hd-logo:140px'));
    expect(own, contains('--ft-gap:60px'));
    expect(own, contains('--hd-shadow:'));
    expect(own, contains('--hd-case:none'));
    // Its words are white on a dark ground.
    expect(own, contains('<header class="top lit"'));
    // The columns wrap at what they take now.
    expect(own, contains('@container foot (width<'));
    expect(own, isNot(contains('@container foot (width<946px)')));
    expect(own, contains('href="https://tiktok.com/@vinabike"'));

    final apart = await page(const {
      'header_style': 'transparent',
      'header_color_mode': 'light',
    });
    expect(apart, contains('<header class="top goes ink"'));

    // The product page's own colors, only on one.
    expect(plain, isNot(contains('body:has(.pdp) #contenido{')));
    final product = await page(const {
      'theme_product_detail_accent_color': '#C5202B',
      'theme_product_detail_line_color': '#DDDDDD',
    });
    expect(product, contains('body:has(.pdp) #contenido{--primary:'));
    expect(product, contains(';--c-line:'));
  });

  test(
    'a footer item without a destination passes its published children up',
    () async {
      final html = await _html(
        shell: {
          ..._shell(),
          'navigation': [
            _nav('g', 'Información', location: 'footer', value: ''),
            // Links to a page that is not published: structural only.
            _nav(
              'mid',
              'Carpeta',
              location: 'footer',
              parent: 'g',
              value: 'd0000000-0000-4000-8000-000000000009',
            ),
            _nav('leaf', 'Contacto', location: 'footer', parent: 'mid'),
          ],
        },
      );
      expect(html, contains('<p class="foot-title">Información</p>'));
      expect(html, contains('<a href="/contacto">Contacto</a>'));
      expect(html, isNot(contains('Carpeta')));
    },
  );

  test(
    'the footer names the payment methods unless its panel turns them off',
    () async {
      const both = {
        'schemaVersion': 1,
        'methods': [
          {'code': 'mercadopago', 'available': true, 'reasonCode': 'available'},
          {'code': 'transfer', 'available': true, 'reasonCode': 'available'},
        ],
      };
      Future<String> footerWith(Map<String, String> settings) async {
        final response = await _get(
          _FakeReads(
            shell: {
              ..._shell(),
              'settings': {...(_shell()['settings'] as Map), ...settings},
            },
            payments: both,
          ),
          '/checkout',
        );
        final html = await response.readAsString();
        return html.substring(html.indexOf('<footer'));
      }

      const block = 'aria-label="Medios de pago aceptados"';
      expect(await footerWith(const {}), contains(block));
      expect(
        await footerWith(const {'footer_show_payment_methods': 'true'}),
        contains(block),
      );
      final hidden = await footerWith(const {
        'footer_show_payment_methods': 'false',
      });
      expect(hidden, isNot(contains(block)));
      expect(hidden, isNot(contains('Medios de pago')));
      // The rest of the footer is still there.
      expect(hidden, contains('class="foot-rule"'));
      expect(hidden, contains('Todos los derechos reservados'));
    },
  );

  group('catalog', () {
    const id911 = '6f1d2a3e-0000-4000-8000-000000000911';
    List<Object?> rows({int total = 2}) => [
      {..._product(), 'total_count': total},
      {
        ..._product(name: 'Horquilla vecina', sku: 'H912'),
        'id': '6f1d2a3e-0000-4000-8000-000000000912',
        'total_count': total,
      },
    ];
    const facets = <Object?>[
      {
        'facet_key': 'brand',
        'value_id': 'b1',
        'value_label': 'Suntour',
        'item_count': 2,
      },
      {'facet_key': 'price', 'range_min': 100000, 'range_max': 550000},
      {'facet_key': 'summary', 'item_count': 9},
      {'facet_key': 'category', 'value_id': _child, 'item_count': 2},
      {'facet_key': 'category', 'value_id': _hidden, 'item_count': 5},
    ];
    _FakeReads reads({int total = 2, Map<String, dynamic>? shell}) =>
        _FakeReads(
          products: rows(total: total),
          facets: facets,
          shell: shell,
        );

    test(
      'a failed facet read leaves the products, without counts or filters',
      () async {
        // Under a burst `anon`'s 3 s statement timeout cancels the facet
        // read; the page answered 503 to PerplexityBot 22 times (2026-10-06).
        final fake = _FakeReads(products: rows(), facets: null);
        final response = await _get(fake, '/productos');
        final html = await response.readAsString();
        expect(response.statusCode, 200);
        expect(html, contains('Mostrando 1 - 2 de 2 productos'));
        expect(html, contains('href="/productos/horquilla-vecina/H912"'));
        // Every published category, with no number it does not know.
        expect(html, contains('href="/productos/categoria/componentes"'));
        expect(html, contains('<span>Todas</span>'));
        expect(html, contains('<span>Componentes</span>'));
        expect(html, isNot(contains('Todas (')));
        expect(html, isNot(contains('Interna')));
        expect(html, isNot(contains('<h2>Marca</h2>')));
      },
    );

    test('a page of one brand says whose products it lists, with the way back '
        'to every product (the menu\'s «Marcas», 2026-11-21)', () async {
      const kenda = '7fac1000-0000-4000-8000-000000000001';
      const suntour = '7fac1000-0000-4000-8000-000000000002';
      final brands = const [
        {'id': kenda, 'name': 'Kenda', 'tenant_id': null, 'is_active': true},
        {
          'id': suntour,
          'name': 'Suntour',
          'tenant_id': null,
          'is_active': true,
        },
      ];
      final one = await (await _get(
        _FakeReads(products: rows(), brandRows: brands),
        '/productos?brand=$kenda',
      )).readAsString();
      expect(
        one,
        matches(
          RegExp(
            r'<h1 class="trail">\s*<a href="/productos">Productos</a>\s*'
            r'<strong aria-current="page">Kenda</strong>\s*</h1>',
          ),
        ),
      );
      // Two brands, or none, keep the catalog's own title.
      final two = await (await _get(
        _FakeReads(products: rows(), brandRows: brands),
        '/productos?brand=$kenda,$suntour',
      )).readAsString();
      expect(two, contains('<h1 class="trail">PRODUCTOS</h1>'));
      final none = await (await _get(
        _FakeReads(products: rows(), brandRows: brands),
        '/productos',
      )).readAsString();
      expect(none, contains('<h1 class="trail">PRODUCTOS</h1>'));
    });

    test(
      'a failed facet read keeps the active brand and spec filters',
      () async {
        // Their controls are not drawn: applying the price must not widen
        // the results by dropping them (Codex review, 2026-10-07).
        final fake = _FakeReads(products: rows(), facets: null);
        final response = await _get(
          fake,
          '/productos?brand=7fac1000-0000-4000-8000-000000000001'
          '&spec.facet_test_valve=Presta',
        );
        final html = await response.readAsString();
        expect(response.statusCode, 200);
        final filters = html.substring(html.indexOf('data-autosubmit'));
        expect(
          filters,
          contains('name="brand" value="7fac1000-0000-4000-8000-000000000001"'),
        );
        expect(
          filters,
          contains('name="spec.facet_test_valve" value="Presta"'),
        );
      },
    );

    test(
      'an active filter the facet read no longer lists stays, checked, at 0',
      () async {
        // Other filters left the brand and the valve no product, so the read
        // did not list them: applying another filter dropped them silently
        // (Codex review, 2026-10-07). Now the visitor sees them and can take
        // them off; a brand whose name is unknown rides along hidden.
        const kenda = '7fac1000-0000-4000-8000-000000000001';
        const unnamed = '7fac1000-0000-4000-8000-000000000002';
        // The root shows its brands, as the editor sets it.
        final root =
            WebsiteCatalogPresentation.catalogRoot(
              WebsiteCatalogRoot.products,
            ).copyWith(
              facets: const [
                WebsiteCatalogFacet.categories,
                WebsiteCatalogFacet.brand,
              ],
            );
        final fake = _FakeReads(
          shell: {
            ..._shell(),
            'settings': {
              ...(_shell()['settings'] as Map<String, dynamic>),
              websiteCatalogPresentationsSettingKey:
                  const WebsiteCatalogPresentationRegistry(
                    {},
                  ).put(root).encode(),
            },
          },
          products: const [],
          facets: const [
            {
              'facet_key': 'brand',
              'value_id': 'b1',
              'value_label': 'Suntour',
              'item_count': 2,
            },
            {
              'facet_key': 'spec:facet_test_valve:single_select:',
              'value_id': 'Schrader',
              'value_label': 'Válvula',
              'item_count': 3,
              'range_min': 3,
              'range_max': 3,
            },
            {'facet_key': 'summary', 'item_count': 0},
          ],
          brandRows: const [
            {
              'id': kenda,
              'name': 'Kenda',
              'tenant_id': null,
              'is_active': true,
            },
          ],
        );
        final response = await _get(
          fake,
          '/productos?brand=$kenda,$unnamed&spec.facet_test_valve=Presta',
        );
        final html = await response.readAsString();
        expect(response.statusCode, 200);
        final start = html.indexOf('data-autosubmit');
        final filters = html.substring(start, html.indexOf('</form>', start));
        expect(filters, contains('<h2>Marca</h2>'));
        expect(filters, contains('name="brand" value="$kenda" checked'));
        expect(filters, contains('Kenda'));
        expect(
          filters,
          contains('name="spec.facet_test_valve" value="Presta" checked'),
        );
        expect(filters, contains('name="brand" value="b1"'));
        expect(
          filters,
          contains('type="hidden" name="brand" value="$unnamed"'),
        );
        expect(
          filters,
          isNot(contains('type="hidden" name="brand" value="$kenda')),
        );
        expect(filters, isNot(contains('type="hidden" name="spec.')));
        // Nothing listed: one way out, whatever filter emptied it.
        expect(
          html,
          contains(
            '<a class="empty-clear" href="/productos">Quitar los filtros</a>',
          ),
        );
      },
    );

    // GA4's lists (2026-10-07): the store script sends `view_item_list` for
    // each `[data-list-id]` shown and `select_item` for a card opened.
    test('each card carries what Google Analytics counts of it, in its '
        'list', () async {
      final html = await _withSharedFiles(
        await (await _get(reads(), '/productos')).readAsString(),
      );
      final preview = Platform.environment['GA_PREVIEW_OUT'];
      if (preview != null) File(preview).writeAsStringSync(html);
      expect(html, contains('data-list-id="productos"'));
      expect(html, contains('data-list-name="Productos"'));
      expect(html, contains('data-item-id="H912"'));
      expect(html, contains('data-item-name="Horquilla vecina"'));
      expect(html, contains('data-price="550000"'));
      expect(html, contains("track('view_item_list'"));
      expect(html, contains("track('select_item'"));
    });

    test('/productos lists the catalog with its filters, indexable', () async {
      final fake = reads();
      final response = await _get(fake, '/productos');
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], isNull);
      expect(
        html,
        contains(
          '<meta name="robots" content="index,follow,max-image-preview:large"/>',
        ),
      );
      expect(
        html,
        contains('href="https://vinabike.cl/productos" rel="canonical"'),
      );
      expect(html, contains('<h1 class="trail">PRODUCTOS</h1>'));
      expect(html, contains('Mostrando 1 - 2 de 2 productos'));
      expect(html, contains('href="/productos/horquilla-vecina/H912"'));
      // The tree starts at the published roots and counts their branch; an
      // unpublished category is not offered.
      expect(html, contains('href="/productos/categoria/componentes"'));
      expect(html, isNot(contains('Interna')));
      expect(html, contains('<h2>Categorías</h2>'));
      // «Todas» is the facet summary, which also counts what has no
      // published category.
      expect(html, contains('<span>Todas (9)</span>'));
      expect(html, contains('"@type":"CollectionPage"'));
      expect(html, contains('"@type":"ItemList"'));
      expect(fake.catalogRequests.single.categoryIds, isNull);
      expect(fake.catalogRequests.single.limit, 20);
    });

    test(
      '/servicios is the same catalog for the workshop\'s services',
      () async {
        final fake = _FakeReads(
          products: [
            {
              ..._product(name: 'Ajuste de dirección', sku: 'NNV3'),
              'product_type': 'service',
              'price': 3000,
              'total_count': 1,
            },
          ],
          facets: const [
            {'facet_key': 'summary', 'item_count': 1},
          ],
        );
        final response = await _get(fake, '/servicios');
        final html = await response.readAsString();
        expect(response.statusCode, 200);
        // The services, not the products, under the snapshot's own title.
        // The first page a price list would need is read with the shell; a
        // grid then reads its own.
        expect(fake.catalogRequests, hasLength(2));
        expect(fake.catalogRequests.last.services, isTrue);
        expect(fake.catalogRequests.last.limit, 20);
        expect(
          html,
          contains(
            '<title>Servicios y precios del taller de bicicletas | Viñabike',
          ),
        );
        expect(
          html,
          contains('href="https://vinabike.cl/servicios" rel="canonical"'),
        );
        expect(html, contains('<h1 class="trail">SERVICIOS</h1>'));
        // One of them is one: «1 servicio», not «1 servicios» (2026-10-29).
        expect(html, contains('Mostrando 1 - 1 de 1 servicio<'));
        expect(html, contains('<span class="narrow">1 servicio</span>'));
        expect(html, contains('placeholder="Buscar servicios"'));
        expect(html, contains('href="/servicios"'));
        // Each service with its price, as Google read them until today.
        expect(html, contains('"@type":"Service"'));
        expect(html, contains('"price":"3000","priceCurrency":"CLP"'));
        // /productos still asks for products.
        final products = _FakeReads(products: rows(), facets: facets);
        await _get(products, '/productos');
        expect(products.catalogRequests.single.services, isFalse);
      },
    );

    test(
      'an unknown service category answers 404 back to /servicios',
      () async {
        final response = await _get(reads(), '/servicios/categoria/no-existe');
        expect(response.statusCode, 404);
        final html = await response.readAsString();
        expect(html, contains('Ver todos los servicios'));
        expect(html, contains('href="/servicios"'));
      },
    );

    group('services as a price list', () {
      const plans = 'c0000000-0000-4000-8000-0000000000a1';
      const brakes = 'c0000000-0000-4000-8000-0000000000a2';
      Map<String, dynamic> shell({Map<String, Object?> look = const {}}) {
        final shell = _shell();
        shell['settings'] = {
          ...shell['settings'] as Map,
          'google_reviews_rating': '4.4',
          'google_reviews_total': '36',
          websiteCatalogPresentationsSettingKey: jsonEncode({
            'items': [
              {
                'category_id': websiteServicesCatalogPresentationId,
                'layout': 'price_list',
                'hero_title': 'Servicios del taller',
                'hero_description': 'Con su precio, IVA incluido.',
                'hero_action': {
                  'label': 'Agendar por WhatsApp',
                  'href': 'https://wa.me/56998357797',
                },
                'hero_show_rating': true,
                'plans_category_id': plans,
                'closing_title': '¿No ves lo que necesitas?',
                'closing_action': {
                  'label': 'Escribir por WhatsApp',
                  'href': 'https://wa.me/56998357797',
                },
                ...look,
              },
            ],
          }),
        };
        shell['categories'] = [
          ...shell['categories'] as List,
          {
            'id': plans,
            'name': 'Mantenciones',
            'parent_id': null,
            'full_path': 'Servicio / Mantenciones',
            'show_on_website': false,
            'description': 'Para dejar la bici al día de una vez.',
            'sort_order': 1,
          },
          {
            'id': brakes,
            'name': 'Frenos',
            'parent_id': null,
            'full_path': 'Servicio / Frenos',
            'show_on_website': false,
            'sort_order': 2,
          },
        ];
        return shell;
      }

      Map<String, dynamic> service(
        String name,
        String sku,
        num price,
        String? category, {
        String description = '',
        int total = 4,
      }) => {
        ..._product(name: name, sku: sku),
        'id': '6f1d2a3e-0000-4000-8000-${sku.padLeft(12, '0')}',
        'product_type': 'service',
        'price': price,
        'category_id': category,
        'description': description,
        'total_count': total,
      };

      final services = [
        service(
          'Mantención Full',
          '2',
          70000,
          plans,
          description:
              '1) Desarme completo\n2) Mantención de transmisión\n'
              'Limpieza profunda de:\n- Cadena\n- Piñón\n3) Centrado',
        ),
        service(
          'Mantención Básica',
          '1',
          24990,
          plans,
          description: '1) Cambio de piolas\n2) Regulación de frenos',
        ),
        service('Purgado de frenos', '3', 18000, brakes),
        service('Regulación de frenos', '4', 4000, brakes),
      ];

      test('draws the hero, the plans, every service by its group and the '
          'closing band, as the editor set them', () async {
        final fake = _PagedReads(shell: shell(), products: services);
        final response = await _get(fake, '/servicios');
        final html = await response.readAsString();
        expect(response.statusCode, 200);
        // One read of a hundred, in name order, whatever page is asked.
        expect(fake.catalogRequests, hasLength(1));
        expect(fake.catalogRequests.single.limit, 100);
        expect(fake.catalogRequests.single.offset, 0);
        expect(fake.catalogRequests.single.sortBy, 'name');
        expect(fake.catalogRequests.single.services, isTrue);
        expect(html, contains('<h1>Servicios del taller</h1>'));
        expect(html, contains('Con su precio, IVA incluido.'));
        expect(html, contains('href="https://wa.me/56998357797"'));
        expect(html, contains('4,4'));
        expect(html, contains('36 reseñas en Google'));
        // The plans category's own name and description, cheapest first;
        // the plan that includes the most is the one marked.
        expect(html, contains('<h2>Mantenciones</h2>'));
        expect(html, contains('Para dejar la bici al día de una vez.'));
        expect(
          html.indexOf('aria-label="Mantención Básica"'),
          lessThan(html.indexOf('aria-label="Mantención Full"')),
        );
        // Side by side, as TradingView's plans (2026-11-18): the word both
        // names start with above, the rest as the name, the mark beside the
        // word so a long name never pushes it off the column.
        expect(RegExp('class="pl-col hi"').allMatches(html), hasLength(1));
        expect(
          RegExp(
            r'class="pl-col hi">\s*<div class="pl-top">\s*'
            r'<div class="pl-top-l">\s*<span class="pl-kick">Mantención</span>'
            r'\s*<span class="pl-pill">La más completa</span>\s*</div>\s*'
            r'<h3>\s*<a aria-label="Mantención Full" href="([^"]+)">Full</a>',
          ).firstMatch(html)?.group(1),
          publicProductPath(Product.fromJson(services[0])),
        );
        // Without rows, each plan lists what it includes under its button,
        // the buttons on one line (a subgrid as tall as the longest plan).
        expect(html, contains('--pl-span:6;--pl-lines:3'));
        expect(
          html,
          contains(
            'Mantención de transmisión<span class="pl-inc-d">Limpieza '
            'profunda de: cadena, piñón</span>',
          ),
        );
        expect(html, isNot(contains('pl-cell no')));
        expect(html, contains('grid-template-rows:subgrid'));
        // Every other service under its group, cheapest first, priced.
        expect(html, contains('<h2>Todos los servicios</h2>'));
        expect(html, contains('<h3>Frenos</h3>'));
        expect(html, contains('2 servicios'));
        expect(
          html.indexOf('Regulación de frenos</span>'),
          lessThan(html.indexOf('Purgado de frenos</span>')),
        );
        expect(html, contains(r'<span class="pl-price">$ 4.000</span>'));
        expect(html, contains('<h2>¿No ves lo que necesitas?</h2>'));
        expect(html, contains('Escribir por WhatsApp'));
        // The page is still the services catalog Google reads.
        expect(
          html,
          contains('href="https://vinabike.cl/servicios" rel="canonical"'),
        );
        expect(html, contains('"@type":"Service"'));
        expect(html, isNot(contains('Mostrando')));
      });

      test('a visitor sees its texts in their letters and its parts in their '
          'sizes, and nothing of the editor', () async {
        final html = await (await _get(
          _PagedReads(
            shell: shell(
              look: {
                'hero_description': 'Con su precio.\nIVA incluido.',
                'letters': {
                  'heroTitle': {'fontSize': 64, 'italic': true},
                  'closingTitle': {'linkUrl': '/contacto'},
                },
                'sizes': {'heroSpace': 60, 'closingSpace': 9000},
                'closing_action': {
                  'label': 'Escribir',
                  'href': '/contacto',
                  'look': {'fill': '#112233', 'ink': '#FFEEDD'},
                },
              },
            ),
            products: services,
          ),
          '/servicios',
        )).readAsString();
        expect(
          html,
          contains(
            '<h1 style="font-style:italic;font-size:min(64px,12vw);'
            'line-height:1">Servicios del taller</h1>',
          ),
        );
        // (Never past what the editor lets it be.)
        expect(html, matches(RegExp('class="pl-hero"[^>]*--pl-hy:60px')));
        expect(html, matches(RegExp('class="pl-closing"[^>]*--pl-cy:240px')));
        expect(html, contains('href="/contacto">¿No ves lo que necesitas?'));
        expect(
          html,
          matches(RegExp(r'Con su precio\.<br\s*/?>\s*IVA incluido\.')),
        );
        // Its button in its colors.
        expect(
          html,
          matches(
            RegExp('class="pl-btn filled"[^>]*--bk:#112233;--bt:#FFEEDD'),
          ),
        );
        for (final editor in [
          'data-edit-text',
          'data-edit-button',
          'data-vb-fmt',
          'data-vb-measures',
        ]) {
          expect(html, isNot(contains(editor)));
        }
      });

      test('compares the plans by the rows the editor set: a plan without '
          'one says so, and what no row holds follows the rows', () async {
        final fake = _PagedReads(
          shell: shell(
            look: {
              'plan_rows': [
                {
                  'label': 'Frenos',
                  'picks': {
                    services[1]['id']: ['Regulación de frenos'],
                  },
                },
                {
                  'label': 'Mantención de transmisión',
                  'picks': {
                    services[0]['id']: ['Mantención de transmisión'],
                  },
                },
                {
                  // Its line was renamed: the row says nothing true.
                  'label': 'Los 4 ejes',
                  'picks': {
                    services[0]['id']: ['Revisión de los 4 ejes'],
                  },
                },
              ],
            },
          ),
          products: services,
        );
        final html = await (await _get(fake, '/servicios')).readAsString();
        // Two rows, then two extras for the Full (desarme, centrado).
        expect(html, contains('--pl-span:7;--pl-lines:4'));
        expect(
          RegExp(
            r'<li class="pl-cell no">[\s\S]*?<span class="pl-vh">No incluye: '
            r'</span>Mantención de transmisión',
          ).hasMatch(html),
          isTrue,
        );
        expect(
          RegExp(
            r'<li class="pl-cell no">[\s\S]*?<span class="pl-vh">No incluye: '
            r'</span>Frenos',
          ).hasMatch(html),
          isTrue,
        );
        expect(RegExp('class="pl-cell no"').allMatches(html), hasLength(2));
        expect(html, isNot(contains('Los 4 ejes')));
        expect(
          html.indexOf('<span class="pl-line">Mantención de transmisión'),
          lessThan(html.indexOf('<span class="pl-line">Desarme completo')),
        );
      });

      test(
        'a second tab of plans (2026-11-30): the packs of a date apart '
        'from the shop\'s plans, out of the list, the first tab open',
        () async {
          // The owner: «pon los de lo vasquez en un segundo tab».
          const packs = 'c0000000-0000-4000-8000-0000000000a3';
          Map<String, dynamic> withPacks(Map<String, Object?> look) {
            final value = shell(look: look);
            value['categories'] = [
              ...value['categories'] as List,
              {
                'id': packs,
                'name': 'Packs Lo Vásquez',
                'parent_id': null,
                'full_path': 'Servicio / Packs Lo Vásquez',
                'show_on_website': false,
                'description': 'Tu bici lista para la noche del 7 al 8.',
                'sort_order': 0,
              },
            ];
            return value;
          }

          final campaign = [
            ...services,
            service(
              'Pack Lo Vásquez: Completo',
              '7',
              37990,
              packs,
              description:
                  'La puesta a punto y las luces, más cámara y bombín.',
            )..['website_price_mode'] = 'from',
            service(
              'Pack Lo Vásquez: Puesta a punto',
              '5',
              14990,
              packs,
              description: 'Frenos y cambios regulados, cadena lubricada.',
            ),
            service(
              'Pack Lo Vásquez: Noche segura',
              '6',
              27990,
              packs,
              description: 'La puesta a punto más luces para ir de noche.',
            ),
          ];
          Future<String> page(Map<String, Object?> look) async => (await _get(
            _PagedReads(shell: withPacks(look), products: campaign),
            '/servicios',
          )).readAsString();

          final html = await page({
            'plan_tabs': [
              {'category_id': packs},
            ],
          });
          // The titles are the tabs, the first open; the heading stays for
          // readers that skip the tabs.
          expect(html, contains('<h2 class="pl-vh">Planes</h2>'));
          expect(html, contains('role="tablist"'));
          expect(
            html,
            contains(
              '<button id="pl-tab-0" class="pl-tab" type="button" role="tab" '
              'aria-selected="true" aria-controls="pl-pane-0" tabindex="0" '
              'data-pl-tab="0">Mantenciones</button>',
            ),
          );
          expect(
            html,
            contains(
              '<button id="pl-tab-1" class="pl-tab" type="button" role="tab" '
              'aria-selected="false" aria-controls="pl-pane-1" tabindex="-1" '
              'data-pl-tab="1">Packs Lo Vásquez</button>',
            ),
          );
          expect(RegExp(r'id="pl-pane-0"[^>]*hidden').hasMatch(html), isFalse);
          expect(RegExp(r'id="pl-pane-1"[^>]*hidden').hasMatch(html), isTrue);
          expect(
            html,
            contains(
              '<p data-pl-intro="0">Para dejar la bici al día de una vez.</p>',
            ),
          );
          expect(
            html,
            contains(
              '<p data-pl-intro="1" hidden>Tu bici lista para la noche del 7 '
              'al 8.</p>',
            ),
          );
          expect(html, contains("querySelectorAll('[data-pl-tab]')"));
          // The packs, cheapest first, under the words their names share;
          // Completo has the other two inside, so it is the one marked.
          final pane = html.substring(html.indexOf('id="pl-pane-1"'));
          expect(
            pane,
            contains('<span class="pl-kick">Pack Lo Vásquez</span>'),
          );
          expect(
            pane.indexOf('>Puesta a punto</a>'),
            lessThan(pane.indexOf('>Noche segura</a>')),
          );
          expect(
            RegExp(
              r'class="pl-col hi">\s*<div class="pl-top">\s*'
              r'<div class="pl-top-l">\s*<span class="pl-kick">Pack Lo Vásquez'
              r'</span>\s*<span class="pl-pill">La más completa</span>\s*</div>'
              r'\s*<h3>\s*<a aria-label="Pack Lo Vásquez: Completo"',
            ).hasMatch(pane),
            isTrue,
          );
          expect(pane, contains('Desde'));
          // Each table marks its own fullest plan.
          expect(RegExp('class="pl-col hi"').allMatches(html), hasLength(2));
          // Not listed again below.
          expect(html, isNot(contains('<h3>Packs Lo Vásquez</h3>')));
          expect(html, contains('<h3>Frenos</h3>'));

          // Without the tab the packs are a group of the list, as before.
          final listed = await page(const {});
          expect(listed, isNot(contains('role="tablist"')));
          expect(listed, contains('<h2>Mantenciones</h2>'));
          expect(listed, contains('<h3>Packs Lo Vásquez</h3>'));

          // The date over and its packs unpublished, the tab goes by itself.
          final over = await (await _get(
            _PagedReads(
              shell: withPacks({
                'plan_tabs': [
                  {'category_id': packs},
                ],
              }),
              products: services,
            ),
            '/servicios',
          )).readAsString();
          expect(over, isNot(contains('role="tablist"')));
          expect(over, contains('<h2>Mantenciones</h2>'));
          expect(over, isNot(contains('data-pl-tab')));
        },
      );

      test('reads past the hundred the listing answers at a time', () async {
        final many = [
          for (var index = 0; index < 150; index++)
            service(
              'Servicio $index',
              '${100 + index}',
              1000 + index,
              brakes,
              total: 150,
            ),
        ];
        final fake = _PagedReads(shell: shell(), products: many);
        final html = await (await _get(fake, '/servicios')).readAsString();
        expect(fake.catalogRequests.map((request) => request.offset), [0, 100]);
        expect(html, contains('150 servicios'));
        expect(html, contains('Servicio 149'));
      });

      test(
        'a search only hides rows: every service stays in the page, the plans '
        'included',
        () async {
          final fake = _PagedReads(shell: shell(), products: services);
          final html = await (await _get(
            fake,
            '/servicios?q=regulacion',
          )).readAsString();
          // The read is the whole list, without the search or the facets.
          final read = fake.catalogRequests.single;
          expect(read.searchQuery, isEmpty);
          expect(read.facets, isFalse);
          expect(html, contains('value="regulacion"'));
          expect(
            RegExp(
              r'<li data-pl-name="Purgado de frenos" hidden',
            ).hasMatch(html),
            isTrue,
          );
          expect(
            RegExp(
              r'<li data-pl-name="Regulación de frenos" hidden',
            ).hasMatch(html),
            isFalse,
          );
          expect(html, contains('1 servicio<'));
          expect(html, contains('aria-label="Mantención Full"'));
          expect(RegExp(r'<p class="pl-empty" hidden').hasMatch(html), isTrue);

          final none = await (await _get(
            _PagedReads(shell: shell(), products: services),
            '/servicios?q=cadena',
          )).readAsString();
          expect(
            RegExp(r'<p class="pl-empty" data-pl-none').hasMatch(none),
            isTrue,
          );
          expect(none, contains('No hay servicios con ese nombre.'));
        },
      );

      test(
        "the buttons follow the store's links, an anchor in the page",
        () async {
          final fake = _PagedReads(
            shell: shell(
              look: const {
                'hero_action': {'label': 'Ver frenos', 'href': '#g-frenos'},
                'closing_action': {
                  'label': 'Ver tienda',
                  'href': '/tienda/productos',
                },
              },
            ),
            products: services,
          );
          final html = await (await _get(fake, '/servicios')).readAsString();
          expect(html, contains('href="#g-frenos"'));
          expect(html, isNot(contains('href="/#g-frenos"')));
          expect(html, contains('href="/productos"'));
          expect(html, isNot(contains('/tienda/')));
        },
      );

      test('a listing that fails while the shell is read is a 503, not an '
          'unhandled error', () async {
        final response = await _get(
          _FailingListingReads(shell: shell()),
          '/servicios',
        );
        expect(response.statusCode, 503);
      });

      test('Google gets every service of the list', () async {
        final many = [
          for (var index = 0; index < 40; index++)
            service(
              'Servicio $index',
              '${300 + index}',
              1000,
              brakes,
              total: 40,
            ),
        ];
        final html = await (await _get(
          _PagedReads(shell: shell(), products: many),
          '/servicios',
        )).readAsString();
        expect(RegExp('"@type":"Service"').allMatches(html), hasLength(40));
      });

      test(
        'a grid root is the paged catalog, without the price list',
        () async {
          final fake = _PagedReads(
            shell: shell(look: const {'layout': 'grid'}),
            products: services,
          );
          final html = await (await _get(fake, '/servicios')).readAsString();
          expect(fake.catalogRequests.last.limit, 20);
          expect(html, contains('<h1 class="trail">SERVICIOS</h1>'));
          expect(html, isNot(contains('pl-plan')));
          expect(html, isNot(contains('<h1>Servicios del taller</h1>')));
        },
      );
    });

    test('cards use the commercial title and the canonical brand', () async {
      final fake = _FakeReads(
        products: [
          {
            ..._product(),
            'website_name': 'Nombre web',
            'website_merchant_title': 'Nombre comercial',
            'brand': 'nombre viejo',
            'total_count': 1,
          },
        ],
        brandRows: const [
          {'id': 'b1', 'name': 'Suntour', 'tenant_id': null, 'is_active': true},
        ],
        facets: facets,
      );
      final html = await (await _get(fake, '/productos')).readAsString();
      final card = RegExp(
        r'<li class="card[^"]*">.*?</li>',
        dotAll: true,
      ).firstMatch(html)!.group(0)!;
      expect(card, contains('Nombre comercial'));
      expect(card, contains('<span class="maker">Suntour</span>'));
      expect(card, isNot(contains('nombre viejo')));
    });

    test(
      'a category reads its whole branch, with its hero and trail',
      () async {
        final fake = reads(total: 3);
        final response = await _get(fake, '/productos/categoria/componentes');
        final html = await response.readAsString();
        expect(response.statusCode, 200);
        expect(
          fake.catalogRequests.single.categoryIds,
          unorderedEquals([_parent, _child]),
        );
        expect(html, contains('<h1>Componentes</h1>'));
        expect(html, contains('<nav class="subcats"'));
        expect(html, contains('<h2>Subcategorías</h2>'));
        expect(
          html,
          contains(
            '<nav class="trail" aria-label="Ruta"><a href="/productos">',
          ),
        );
        expect(
          html,
          contains(
            'href="https://vinabike.cl/productos/categoria/componentes" '
            'rel="canonical"',
          ),
        );
      },
    );

    test('a subcategory gives Google its whole trail and a photo of what it '
        'sells', () async {
      // Until 2026-10-08 the trail Google read skipped «Componentes» and a
      // category without its own picture shared a link with no image.
      final html = await (await _get(
        reads(total: 3),
        '/productos/categoria/horquillas',
      )).readAsString();
      final graph = RegExp(
        r'<script type="application/ld\+json">(.*?)</script>',
        dotAll: true,
      ).allMatches(html).map((match) => jsonDecode(match.group(1)!));
      final nodes = [
        for (final data in graph)
          ...((data as Map)['@graph'] as List? ?? [data]),
      ];
      final crumbs =
          nodes.firstWhere(
                (node) => node['@type'] == 'BreadcrumbList',
              )['itemListElement']
              as List;
      expect(
        [for (final crumb in crumbs) crumb['name']],
        ['Inicio', 'Productos', 'Componentes', 'Horquillas'],
      );
      expect(
        crumbs[2]['item'],
        'https://vinabike.cl/productos/categoria/componentes',
      );
      expect(
        html,
        contains(
          '<meta property="og:image" '
          'content="https://example.invalid/h911.jpg"/>',
        ),
      );
      expect(
        html,
        contains(
          '<meta name="robots" '
          'content="index,follow,max-image-preview:large"/>',
        ),
      );
    });

    // 2026-10-25: the menu shows every category with something for sale,
    // so «Guantes» with two is a page; a measure's page already had the floor.
    test('a category with one or two products stays out of Google and points '
        'to the published one above it', () async {
      final thin = await _get(reads(), '/productos/categoria/horquillas');
      final html = await thin.readAsString();
      expect(thin.statusCode, 200);
      expect(thin.headers['x-robots-tag'], 'noindex');
      expect(html, contains('<meta name="robots" content="noindex,follow"/>'));
      expect(
        html,
        contains(
          'href="https://vinabike.cl/productos/categoria/componentes" '
          'rel="canonical"',
        ),
      );
      // A root with nothing above it points to the catalog.
      final root = await (await _get(
        reads(),
        '/productos/categoria/componentes',
      )).readAsString();
      expect(
        root,
        contains('href="https://vinabike.cl/productos" rel="canonical"'),
      );
      // Three is a page Google gets.
      final ready = await _get(
        reads(total: 3),
        '/productos/categoria/horquillas',
      );
      expect(ready.headers['x-robots-tag'], isNull);
    });

    test(
      'a category draws the category template unless it has its own look',
      () async {
        Map<String, dynamic> withTemplate({bool ownLook = false}) {
          final shell = _shell();
          shell['settings'] = {
            ...shell['settings'] as Map,
            websiteCatalogPresentationsSettingKey: jsonEncode({
              'items': [
                {
                  'category_id': websiteCategoryTemplatePresentationId,
                  'slug': 'categorias',
                  'grid_density': 'compact',
                  'show_breadcrumbs': false,
                  'show_subcategories': false,
                },
                {
                  'category_id': _parent,
                  'slug': 'componentes',
                  'own_look': ownLook,
                },
              ],
            }),
          };
          return shell;
        }

        final follows = await (await _get(
          reads(shell: withTemplate()),
          '/productos/categoria/componentes',
        )).readAsString();
        expect(follows, contains('<ul class="cards compact"'));
        expect(follows, isNot(contains('<nav class="subcats"')));
        expect(
          follows,
          isNot(contains('<nav class="trail" aria-label="Ruta">')),
        );

        final own = await (await _get(
          reads(shell: withTemplate(ownLook: true)),
          '/productos/categoria/componentes',
        )).readAsString();
        expect(own, isNot(contains('<ul class="cards compact"')));
        expect(own, contains('<nav class="subcats"'));
        expect(own, contains('<nav class="trail" aria-label="Ruta">'));
        // The template is never a page.
        expect(
          (await _get(
            reads(shell: withTemplate()),
            '/productos/categoria/categorias',
          )).statusCode,
          404,
        );
      },
    );

    test(
      'a name shared with a hidden category opens the published one',
      () async {
        final shell = _shell();
        shell['categories'] = [
          ...shell['categories'] as List,
          {
            'id': 'c0000000-0000-4000-8000-000000000004',
            'name': 'Horquillas',
            'parent_id': _hidden,
            'full_path': 'Interna > Horquillas',
            'show_on_website': false,
          },
        ];
        final fake = reads(shell: shell);
        final response = await _get(fake, '/productos/categoria/horquillas');
        expect(response.statusCode, 200);
        expect(fake.catalogRequests.single.categoryIds, [_child]);
      },
    );

    test('an unknown or unpublished category is a 404', () async {
      for (final path in [
        '/productos/categoria/interna',
        '/productos/categoria/no-existe',
      ]) {
        final response = await _get(reads(), path);
        expect(response.statusCode, 404, reason: path);
        expect(response.headers['x-robots-tag'], 'noindex');
        expect(
          await response.readAsString(),
          contains('Esta colección no está disponible'),
        );
      }
    });

    test('a GET form\'s repeated and empty fields become one filter', () async {
      final fake = reads();
      final response = await _get(
        fake,
        '/productos?brand=$_brandA&brand=$_brandB&min_price=&max_price=90000'
        '&spec.valve_standard=Presta&spec.valve_standard=Schrader&q=',
      );
      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], 'noindex');
      final request = fake.catalogRequests.single;
      expect(request.brandIds, unorderedEquals([_brandA, _brandB]));
      expect(request.minPrice, isNull);
      expect(request.maxPrice, 90000);
      expect(request.specFilters, {
        'valve_standard': ['Presta', 'Schrader'],
      });
    });

    test('invalid filters are said, not silently widened', () async {
      final response = await _get(reads(), '/productos?min_price=abc');
      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], 'noindex');
      expect(
        await response.readAsString(),
        contains('La URL contiene filtros de catálogo inválidos.'),
      );
    });

    test('pages link to each other and say which one they are', () async {
      final first = await (await _get(
        reads(total: 45),
        '/productos',
      )).readAsString();
      expect(first, contains('href="/productos?page=2"'));
      expect(first, contains('rel="next"'));
      final second = await _get(reads(total: 45), '/productos?page=2');
      final html = await second.readAsString();
      // Its own canonical page since 2026-10-23 (it said `noindex` and
      // pointed to page 1 before), as Google's pagination guide asks.
      expect(second.headers['x-robots-tag'], isNull);
      expect(
        html,
        contains('href="https://vinabike.cl/productos?page=2" rel="canonical"'),
      );
      expect(html, contains('· página 2</title>'));
      expect(html, contains('Mostrando 21 - 40 de 45 productos'));
    });

    test('the old ?category= opens the category\'s own path', () async {
      final response = await _get(
        reads(),
        '/productos?category=$_child&sort=price_asc',
      );
      expect(response.statusCode, 301);
      expect(
        response.headers['location'],
        '/productos/categoria/horquillas?sort=price_asc',
      );
    });

    test(
      'an old ?category= Flutter cannot resolve becomes its search',
      () async {
        final fake = reads();
        final response = await _get(
          fake,
          '/productos?category=texto-inexistente&cat=$_child',
        );
        // `category` wins over `cat` even when it does not resolve.
        expect(response.statusCode, 200);
        expect(fake.catalogRequests.single.searchQuery, 'texto-inexistente');
        expect(fake.catalogRequests.single.categoryIds, isNull);
      },
    );

    test('a page past the end shows the last one, counted right', () async {
      final response = await _get(
        reads(total: 25),
        '/productos?page=999&page_size=20',
      );
      final html = await response.readAsString();
      expect(html, contains('Mostrando 21 - 25 de 25 productos'));
      expect(html, contains('<span class="num" aria-current="page">2</span>'));
      expect(html, contains('· página 2</title>'));
    });

    test('gzip only for a client that does not refuse it', () async {
      final refused = await _get(
        reads(),
        '/productos',
        headers: {'accept-encoding': 'gzip;q=0, identity'},
      );
      expect(refused.headers['content-encoding'], isNull);
      final weighted = await _get(
        reads(),
        '/productos',
        headers: {'accept-encoding': 'br;q=1.0, gzip;q=0.8'},
      );
      expect(weighted.headers['content-encoding'], 'gzip');
    });

    test('product URLs that are not canonical redirect permanently', () async {
      final slug = await _get(
        _FakeReads(page: _page()),
        '/productos/x/H911?utm_source=ig',
      );
      expect(slug.statusCode, 301);
      expect(slug.headers['location'], '${_canonical()}?utm_source=ig');

      final hidden = await _get(
        _FakeReads(page: _page()),
        '/_html/productos/x/H911',
      );
      expect(hidden.headers['location'], '/_html${_canonical()}');

      final alias = await _get(
        _FakeReads(
          aliases: {'/productos/viejo/OLD1': id911},
          byId: {id911: _product()},
        ),
        '/productos/viejo/OLD1',
      );
      expect(alias.statusCode, 301);
      expect(alias.headers['location'], _canonical());

      for (final path in ['/producto/$id911', '/productos/$id911']) {
        final legacy = await _get(_FakeReads(byId: {id911: _product()}), path);
        expect(legacy.statusCode, 301, reason: path);
        expect(legacy.headers['location'], _canonical(), reason: path);
      }
      expect((await _get(_FakeReads(), '/producto/$id911')).statusCode, 404);
    });

    test('Hosting hands over every unclaimed path: old addresses redirect, an '
        'unknown one is a real 404', () async {
      // Until 2026-10-08 these loaded Flutter, which answered 200 for all.
      for (final (path, location) in [
        ('/tienda', '/'),
        ('/tienda/', '/'),
        ('/tienda/productos?categoria=frenos', '/productos?categoria=frenos'),
        ('/tienda/pedido/ab12?status=approved', '/pedido/ab12?status=approved'),
        ('/tienda/cuenta/mensajes/c1', '/cuenta/mensajes/c1'),
        ('/tienda//evil.example/x', '/evil.example/x'),
        ('/cuenta/mensajes', '/cuenta/chats'),
        ('/cuenta/mensajes/c1', '/cuenta/chats/c1'),
        ('/_html/tienda/contacto', '/_html/contacto'),
      ]) {
        final response = await _get(_FakeReads(), path);
        expect(response.statusCode, 301, reason: path);
        expect(response.headers['location'], location, reason: path);
      }

      // A product by its id goes straight to its page (until 2026-10-08 a
      // static copy of the Flutter page sent it there from the browser).
      for (final path in [
        '/tienda/producto/$id911',
        '/tienda/productos/$id911',
      ]) {
        final legacy = await _get(_FakeReads(byId: {id911: _product()}), path);
        expect(legacy.statusCode, 301, reason: path);
        expect(legacy.headers['location'], _canonical(), reason: path);
      }

      // `/buscar` answers the header's search since 2026-10-24.
      for (final path in [
        '/no-existe',
        '/busqueda',
        '/wp-login.php',
        '/a/b/c',
      ]) {
        final response = await _get(_FakeReads(), path);
        expect(response.statusCode, 404, reason: path);
        expect(response.headers['x-robots-tag'], 'noindex', reason: path);
        final html = await response.readAsString();
        expect(html, contains('No encontramos esta página'), reason: path);
        expect(html, isNot(contains('flutter_bootstrap')), reason: path);
        expect(html, isNot(contains('main.dart.js')), reason: path);
      }
    });

    test(
      'measurement: only public pages, and the browser checks the mark',
      () async {
        final shell = {
          ..._shell(),
          'settings': {..._shell()['settings'], 'seo_ga_id': 'G-TEST123'},
        };
        Future<String> html(
          String path, {
          Map<String, String>? headers,
        }) async => (await _get(
          reads(shell: shell),
          path,
          headers: headers ?? const {},
        )).readAsString();
        // Firebase Hosting strips the `vb_sin_medir` cookie on the way here,
        // so the page's own script reads the mark before loading anything.
        final public = await html('/productos');
        expect(public, contains('G-TEST123'));
        expect(public, contains("var markName = 'vb_sin_medir';"));
        expect(
          public,
          contains('if (readMark()) { writeMark(true); return; }'),
        );
        expect(await html('/_html/productos'), isNot(contains('G-TEST123')));
      },
    );

    test('an unpublished site shows the holding page', () async {
      final response = await _get(
        reads(
          shell: {
            ..._shell(),
            'settings': {..._shell()['settings'], 'site_published': 'false'},
          },
        ),
        '/productos',
      );
      expect(response.headers['x-robots-tag'], 'noindex');
      expect(await response.readAsString(), contains('no está publicado'));
    });
  });

  test('every response names the source the server was built from', () async {
    Future<Response> inner(Request request) async => Response.notFound('');
    final request = Request('GET', Uri.parse('http://localhost/productos'));

    final stamped = await storefrontSourceHeader(
      'core-aaaaaaaaaaaa.server-bbbbbbbbbbbb',
    )(inner)(request);
    expect(
      stamped.headers['x-storefront-source'],
      'core-aaaaaaaaaaaa.server-bbbbbbbbbbbb',
    );
    final plain = await storefrontSourceHeader(null)(inner)(request);
    expect(plain.headers.containsKey('x-storefront-source'), isFalse);

    final config = StorefrontConfig.fromEnvironment({
      'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_x',
      'STOREFRONT_SOURCE': ' core-a.server-b ',
    });
    expect(config.source, 'core-a.server-b');
    expect(
      StorefrontConfig.fromEnvironment({
        'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_x',
      }).source,
      isNull,
    );
  });

  test('a product without a SKU is drawn at its UUID route', () async {
    const id = '6f1d2a3e-0000-4000-8000-000000000912';
    final product = {..._product(), 'id': id, 'sku': null};
    final fake = _FakeReads(
      page: _page(product: product),
      byId: {id: product},
    );
    final response = await _get(fake, '/productos/$id');
    expect(response.statusCode, 200);
    expect(fake.requested, ['id:$id']);
    final html = await response.readAsString();
    expect(
      html,
      contains('href="https://vinabike.cl/productos/$id" rel="canonical"'),
    );

    final singular = await _get(
      _FakeReads(byId: {id: product}),
      '/producto/$id',
    );
    expect(singular.statusCode, 301);
    expect(singular.headers['location'], '/productos/$id');
  });

  // A product's page brought its photo whole wherever it showed, and its
  // neighbors' too: 137 KB for a phone's main photo and 511 KB for eight
  // cards (2026-12-10). It is the page most visits land on.
  group('photos of a product', () {
    const photo = 'https://example.invalid/h911.jpg';
    const other = 'https://example.invalid/h912.jpg';
    Map<String, dynamic> copy(String url, String name) => {
      'source_url': url,
      'source_width': 1200,
      'source_height': 1200,
      'variants': [
        for (final width in [400, 800, 1200])
          {
            'width': width,
            'height': width,
            'url': 'https://example.invalid/$name-$width.webp',
          },
      ],
    };
    Future<String> page(List<Object?> thumbnails) async {
      final read = {
        ..._page(),
        'related': [
          {
            ..._product(name: 'Horquilla vecina', sku: 'H912'),
            'id': '6f1d2a3e-0000-4000-8000-000000000912',
            'image_urls': [other],
          },
        ],
        'thumbnails': thumbnails,
      };
      return (await _get(_FakeReads(page: read), _canonical())).readAsString();
    }

    String image(String html, Pattern mark) => RegExp('<img[^>]*>')
        .allMatches(html)
        .map((match) => match.group(0)!)
        .firstWhere((tag) => tag.contains(mark));

    test(
      'come as small as they show, the main one as it was preloaded',
      () async {
        final html = await page([copy(photo, 'h911'), copy(other, 'h912')]);
        const srcset =
            'https://example.invalid/h911-400.webp 400w, '
            'https://example.invalid/h911-800.webp 800w, '
            'https://example.invalid/h911-1200.webp 1200w';
        const sizes =
            '(max-width: 767px) 72vw, '
            '(max-width: 840px) 50vw, (max-width: 1099px) 420px, '
            '(max-width: 1216px) 55vw, 669px';
        final main = image(html, 'id="foto"');
        expect(main, contains('src="$photo"'));
        expect(main, contains('srcset="$srcset"'));
        expect(main, contains('sizes="$sizes"'));
        expect(
          html,
          contains(
            '<link rel="preload" as="image" href="$photo" '
            'imagesrcset="$srcset" imagesizes="$sizes" fetchpriority="high"/>',
          ),
        );
        // Its neighbor's card and the small one of the question.
        final card = image(html, 'h912');
        expect(card, contains(' src="$other"'));
        expect(
          card,
          contains('srcset="https://example.invalid/h912-400.webp 400w, '),
        );
        expect(card, contains('sizes="(max-width: 867px) calc(40vw - 15px), '));
        expect(
          html,
          contains(
            RegExp(
              r'class="qs-thumb"><img[^>]* src="https://example\.invalid/h911-400\.webp"',
            ),
          ),
        );
      },
    );

    test('are themselves while they have no copies', () async {
      final html = await page(const []);
      expect(image(html, 'id="foto"'), isNot(contains('srcset')));
      expect(image(html, 'h912'), contains('src="$other"'));
      expect(html, isNot(contains('.webp 400w')));
    });
  });

  group('card photos', () {
    const photo = 'https://example.invalid/h911.jpg';
    final facets = [
      {'facet_key': 'summary', 'item_count': 1},
    ];
    Future<String> page({List<Object?> thumbnails = const []}) async {
      final fake = _FakeReads(
        products: [
          {..._product(), 'total_count': 1},
        ],
        thumbnails: thumbnails,
        facets: facets,
      );
      return (await _get(fake, '/productos')).readAsString();
    }

    test('offer the smaller copies and preload the same candidates', () async {
      final html = await page(
        thumbnails: [
          {
            'source_url': photo,
            'source_width': 1200,
            'source_height': 900,
            'variants': [
              {
                'width': 800,
                'height': 600,
                'url': 'https://example.invalid/t-800.jpg',
              },
              {
                'width': 400,
                'height': 300,
                'url': 'https://example.invalid/t-400.jpg',
              },
            ],
          },
        ],
      );
      final card = RegExp(
        r'<li class="card[^"]*">.*?</li>',
        dotAll: true,
      ).firstMatch(html)!.group(0)!;
      const srcset =
          'https://example.invalid/t-400.jpg 400w, '
          'https://example.invalid/t-800.jpg 800w, $photo 1200w';
      // The photo itself and its name are for Google; the browser takes the
      // copies.
      expect(card, contains(' src="$photo"'));
      expect(card, contains('alt="Horquilla Suntour 29 Auron 35"'));
      expect(card, contains('srcset="$srcset"'));
      expect(
        card,
        contains(
          'sizes="(max-width: 599px) calc(50vw - 49px), '
          '(max-width: 699px) calc(33vw - 49px), '
          '(max-width: 899px) calc(50vw - 199px), '
          '(max-width: 1191px) calc(33vw - 149px), '
          '(max-width: 1559px) calc(25vw - 128px), 257px"',
        ),
      );
      final preload = RegExp(
        r'<link[^>]*rel="preload"[^>]*as="image"[^>]*>',
      ).firstMatch(html)!.group(0)!;
      expect(preload, contains('imagesrcset="$srcset"'));
      expect(preload, contains('imagesizes='));
    });

    test('without copies a card keeps the photo', () async {
      final html = await page();
      final card = RegExp(
        r'<li class="card[^"]*">.*?</li>',
        dotAll: true,
      ).firstMatch(html)!.group(0)!;
      expect(card, contains('src="$photo"'));
      expect(card, isNot(contains('srcset')));
    });
  });

  // 2026-12-28, the owner, on a search where another store's collection came
  // up with three photos and ours with none: «se puede hacer que nuestras
  // busquedas igual muestren el preview de las fotos?». Google had one photo
  // of each of our categories: the cards gave it a copy without a name, after
  // 23 photos of the menu.
  group('the photos a page gives Google', () {
    const shopPhoto = 'https://example.invalid/local.jpg';
    const logo = 'https://example.invalid/shared/tienda_logo.png';

    Map<String, dynamic> shell() => _shell()
      ..['settings'] = {
        ...(_shell()['settings'] as Map),
        'seo_og_image': shopPhoto,
      };

    /// A listed product: its photo and how large it is.
    ({Map<String, dynamic> row, Map<String, dynamic> copies}) listed(
      int number, {
      required String name,
      int width = 1200,
      int height = 1200,
      Map<String, dynamic> more = const {},
    }) => (
      row: {
        ..._product(name: name, sku: 'P$number'),
        'id': '6f1d2a3e-0000-4000-8000-00000000000$number',
        'image_urls': ['https://example.invalid/p$number.jpg'],
        'total_count': 3,
        ...more,
      },
      copies: {
        'source_url': 'https://example.invalid/p$number.jpg',
        'source_width': width,
        'source_height': height,
        'variants': [
          {
            'width': 100,
            'height': 100,
            'url': 'https://example.invalid/copia-$number.webp',
          },
        ],
      },
    );

    List<Map<String, dynamic>> nodes(String html) => [
      for (final match in RegExp(
        r'<script type="application/ld\+json">(.*?)</script>',
        dotAll: true,
      ).allMatches(html))
        ...((jsonDecode(match.group(1)!) as Map<String, dynamic>)['@graph']
                    as List? ??
                [jsonDecode(match.group(1)!)])
            .cast<Map<String, dynamic>>(),
    ];

    /// What a shared link shows, and what Google is told is the page's photo.
    ({String? shared, List<Object?> told}) photoOf(String html) => (
      shared: RegExp(
        r'<meta property="og:image" content="([^"]*)"',
      ).firstMatch(html)?.group(1),
      told: [
        for (final node in nodes(html))
          if (node.containsKey('primaryImageOfPage'))
            node['primaryImageOfPage'],
      ],
    );

    test('a listing gives each photo by its own address and its name, and '
        'none of the menus\'', () async {
      final group = listed(
        3,
        name: 'Cuadro Azul Talla S2',
        more: {
          'model_id': 'model-3',
          'model_name': 'Cuadro Enduro 29',
          'model_summary': {
            'variants': 4,
            'axes': [
              {'name': 'Color', 'count': 2},
            ],
          },
        },
      );
      // One color of a model, on a short list: its photo is of that color.
      final color = listed(
        4,
        name: 'Rodillera Negra Talla M',
        more: {
          'model_id': 'model-4',
          'model_name': 'Rodillera 5.0',
          'model_summary': {
            'variants': 2,
            'color': 'Negra',
            'axes': [
              {'name': 'Talla', 'count': 2},
            ],
          },
        },
      );
      final cards = [
        listed(1, name: 'Horquilla Aire 29'),
        listed(2, name: 'Horquilla Resorte 26'),
        group,
        color,
      ];
      const brand = '0b5f2a54-6f43-4b8e-9d55-2f1f0c1d2e3a';
      final withMenu = shell()
        ..['navigation'] = [
          for (final (id, parent, type, value) in [
            ('n1', null, 'page', ''),
            ('n2', 'n1', 'brand', brand),
          ])
            {
              'id': id,
              'menu_location': 'header',
              'parent_id': ?parent,
              'label': 'Marcas',
              'link_type': type,
              'link_value': value,
              'order_index': 1,
              if (parent == null) 'css_class': 'megamenu',
            },
        ]
        ..['brands'] = [
          {
            'id': brand,
            'name': 'Shimano',
            'logo_url': 'https://example.invalid/marca.png',
          },
        ];
      final html = await (await _get(
        _FakeReads(
          shell: withMenu,
          products: [for (final card in cards) card.row],
          thumbnails: [for (final card in cards) card.copies],
        ),
        '/productos/categoria/horquillas',
      )).readAsString();
      final content = html.indexOf('<main');
      expect(html.indexOf('https://example.invalid/marca.png'), isPositive);
      expect(
        html.substring(0, content),
        isNot(matches(RegExp(r'<img[^>]*\ssrc="https'))),
        reason: 'only the store\'s logo comes before the content',
      );
      final photos = [
        for (final match in RegExp(
          '<img[^>]*>',
        ).allMatches(html.substring(content, html.indexOf('</main>'))))
          (
            src: RegExp(r'\ssrc="([^"]*)"').firstMatch(match[0]!)?.group(1),
            alt: RegExp(r'\salt="([^"]*)"').firstMatch(match[0]!)?.group(1),
          ),
      ];
      expect(photos, [
        (src: 'https://example.invalid/p1.jpg', alt: 'Horquilla Aire 29'),
        (src: 'https://example.invalid/p2.jpg', alt: 'Horquilla Resorte 26'),
        (src: 'https://example.invalid/p3.jpg', alt: 'Cuadro Enduro 29'),
        (src: 'https://example.invalid/p4.jpg', alt: 'Rodillera 5.0 Negra'),
      ]);
      expect(html, contains('<span class="name">Rodillera 5.0</span>'));
      expect(
        html,
        contains('<span class="model-vars">Negra · 2 tallas</span>'),
      );
    });

    test('the page\'s photo is one: a shared link shows the one Google is '
        'told', () async {
      final product = photoOf(
        await (await _get(
          _FakeReads(shell: shell(), page: _page()),
          _canonical(),
        )).readAsString(),
      );
      expect(product.shared, 'https://example.invalid/h911.jpg');
      expect(product.told, ['https://example.invalid/h911.jpg']);

      // The pages about the business show the shop.
      for (final (path, reads) in [
        ('/_html/', _FakeReads(shell: shell(), homeRow: {'id': 'home'})),
        (
          '/contacto',
          _FakeReads(
            shell: shell(),
            editorPages: const {
              'contacto': {
                'id': 'c',
                'slug': 'contacto',
                'title': 'Contacto',
                'is_published': true,
                'website_blocks': [
                  {
                    'id': 'b',
                    'block_type': 'contact',
                    'order_index': 0,
                    'is_visible': true,
                    'block_data': <String, dynamic>{},
                  },
                ],
              },
            },
          ),
        ),
      ]) {
        final photo = photoOf(await (await _get(reads, path)).readAsString());
        expect(photo.shared, shopPhoto, reason: path);
        expect(photo.told, [shopPhoto], reason: path);
      }
    });

    test('a page without a photo of its own shares the site\'s and lets '
        'Google choose', () async {
      final photo = photoOf(
        await (await _get(
          _FakeReads(
            shell: shell(),
            products: [listed(1, name: 'Horquilla Aire 29').row],
          ),
          '/productos',
        )).readAsString(),
      );
      expect(photo.shared, shopPhoto);
      expect(photo.told, isEmpty);
    });

    test(
      'the logo in the place of the shop\'s photo stands for no page',
      () async {
        const logo = 'https://example.invalid/123_Logo-tienda.png';
        final site = shell();
        final photo = photoOf(
          await (await _get(
            _FakeReads(
              shell: {
                ...site,
                'settings': {
                  ...(site['settings'] as Map).cast<String, dynamic>(),
                  'seo_og_image': logo,
                },
              },
            ),
            '/',
          )).readAsString(),
        );
        expect(photo.shared, logo);
        expect(photo.told, isEmpty);
      },
    );

    test('a category is represented by the first photo that stands a large '
        'preview, not by a stamp nor a strip', () async {
      final cards = [
        listed(1, name: 'Llavero', width: 185, height: 185),
        listed(2, name: 'Rayo', width: 2400, height: 640),
        listed(3, name: 'Horquilla Aire 29', width: 1200, height: 900),
      ];
      final html = await (await _get(
        _FakeReads(
          shell: shell(),
          products: [for (final card in cards) card.row],
          thumbnails: [for (final card in cards) card.copies],
        ),
        '/productos/categoria/horquillas',
      )).readAsString();
      final photo = photoOf(html);
      expect(photo.shared, 'https://example.invalid/p3.jpg');
      expect(photo.told, ['https://example.invalid/p3.jpg']);
      expect(
        nodes(html).singleWhere(
          (node) => node['@type'] == 'CollectionPage',
        )['primaryImageOfPage'],
        'https://example.invalid/p3.jpg',
      );
    });

    test('a service that only has the store\'s logo is represented by the '
        'shop', () async {
      Future<String> service(String photo) async {
        final row = {
          ..._product(name: 'Ajuste de dirección', sku: 'S001'),
          'product_type': 'service',
          'track_stock': false,
          'image_urls': [photo],
        };
        return (await _get(
          _FakeReads(
            shell: shell(),
            page: _page(product: row),
          ),
          _canonical(row),
        )).readAsString();
      }

      Object? imageOf(String html) => nodes(
        html,
      ).singleWhere((node) => node['@type'] == 'Service')['image'];

      final html = await service(logo);
      expect(photoOf(html).shared, shopPhoto);
      expect(photoOf(html).told, [shopPhoto]);
      expect(imageOf(html), [shopPhoto]);

      // One with a photo of its own keeps it.
      const own = 'https://example.invalid/direccion.jpg';
      final withPhoto = await service(own);
      expect(photoOf(withPhoto).shared, own);
      expect(imageOf(withPhoto), [own]);
    });
  });

  group('information pages', () {
    Map<String, dynamic> row(String slug, List<Map<String, dynamic>> blocks) =>
        {
          'id': 'page-$slug',
          'slug': slug,
          'title': slug == 'envios' ? 'Información de Envíos' : '',
          'meta_description': slug == 'envios'
              ? 'Tarifas y plazos de despacho.'
              : null,
          'is_published': true,
          'website_blocks': blocks,
        };
    Map<String, dynamic> block(
      String id,
      String type,
      int order,
      Map<String, dynamic> data,
    ) => {
      'id': id,
      'block_type': type,
      'order_index': order,
      'is_visible': true,
      'block_data': data,
    };
    final rows = [
      row('envios', [
        block('hero', 'hero', 0, {
          'title': 'Información de Envíos',
          'subtitle': 'Despachos a todo Chile continental',
          'blockHeight': 280,
        }),
        block('features', 'features', 1, {
          'title': 'Opciones de Despacho',
          'features': [
            {'title': 'Retiro en tienda', 'description': 'Sin costo.'},
          ],
          'visibility': {'mobile': false},
        }),
        block('contact', 'contact', 2, {
          'title': 'Visítanos',
          'showForm': false,
        }),
      ]),
      row('nosotros', [
        block('about', 'about', 0, {
          'title': 'Identidad',
          'content': 'Primera línea.\nSegunda línea.\n\nOtro párrafo.',
        }),
      ]),
      // Published but with nothing to read: not linked, and a 404.
      row('terminos', [
        block('t-hero', 'hero', 0, {'title': 'Términos'}),
      ]),
    ];

    test('a page draws its frame, its blocks and the other pages', () async {
      final response = await _get(
        _FakeReads(policyRows: rows),
        '/_html/envios',
      );
      final html = await response.readAsString();

      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], 'noindex');
      expect(html, contains('<h1>Información de Envíos</h1>'));
      expect(html, contains('Tarifas y plazos de despacho.'));
      // The hero's button comes from the block's defaults, as in Flutter.
      expect(html, contains('<h2 class="hero-t">Información de Envíos</h2>'));
      expect(html, contains('href="/productos">Ver Catálogo</a>'));
      expect(html, contains('style="--gap:64px;height:280px"'));
      // Its blocks are drawn as on any page; this one, hidden on phones.
      expect(html, contains('>Opciones de Despacho</h2>'));
      expect(html, contains('<div class="ft-card">'));
      expect(html, contains('>Retiro en tienda</h3>'));
      expect(html, contains('data-block="features" data-bands="1 2"'));
      expect(html, contains('/_a/blocks.'));
      // The contact block without its own data shows the store's.
      expect(html, contains('Alvarez 32, Viña del Mar'));
      expect(html, isNot(contains('Completa tus datos')));
      // The navigation names the pages with something to read.
      expect(html, contains('<a aria-current="page" href="/envios">'));
      expect(html, contains('href="/nosotros"'));
      expect(html, isNot(contains('href="/terminos"><svg')));
      expect(html, contains('"@type":"WebPage"'));
      expect(html, contains('<title>Información de Envíos | Viñabike</title>'));
      expect(response.headers['x-storefront-uncovered'], isNull);
    });

    test('an open information page with a block the HTML does not draw '
        'yet is drawn by Flutter', () async {
      final response = await _get(
        _FakeReads(
          policyRows: [
            row('envios', [
              ...(rows.first['website_blocks'] as List)
                  .cast<Map<String, dynamic>>(),
              block('pie', 'footer', 5, const {}),
            ]),
          ],
        ),
        '/envios',
        flutterShell: _FakeFlutterShell(),
      );
      expect(response.statusCode, 200);
      expect(response.headers['x-storefront-fallback'], 'flutter');
      expect(response.headers['x-robots-tag'], isNull);
      final html = await response.readAsString();
      expect(html, contains('flutter_bootstrap.js'));
      // The page's own head and words, not the home's.
      expect(html, contains('<title>Información de Envíos | Viñabike</title>'));
      expect(
        html,
        contains('<link rel="canonical" href="https://vinabike.cl/envios">'),
      );
      expect(
        html,
        contains(
          '<meta property="og:url" content="https://vinabike.cl/envios">',
        ),
      );
      expect(html, isNot(contains('La portada.')));
      expect(html, contains('<h1>Información de Envíos</h1>'));
      expect(html, isNot(contains('<h1>Tienda</h1>')));
      expect(html, contains('"@type":"WebPage"'));
    });

    test('a block the HTML does not draw yet is named, not guessed', () async {
      final response = await _get(
        _FakeReads(
          policyRows: [
            row('envios', [
              ...(rows.first['website_blocks'] as List)
                  .cast<Map<String, dynamic>>(),
              block('pie', 'footer', 5, const {}),
            ]),
          ],
        ),
        '/_html/envios',
      );
      expect(response.statusCode, 200);
      expect(response.headers['x-storefront-uncovered'], 'footer');
    });

    test('the public path is indexable and keeps single line breaks', () async {
      final response = await _get(_FakeReads(policyRows: rows), '/nosotros');
      final html = await response.readAsString();

      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], isNull);
      expect(
        html,
        contains(
          '<meta name="robots" content="index,follow,max-image-preview:large"/>',
        ),
      );
      expect(html, contains('"@type":"AboutPage"'));
      expect(html, contains('<h1>Sobre nosotros</h1>'));
      expect(html, contains('Primera línea.&#10;Segunda línea.'));
      expect(html, contains('Otro párrafo.'));
    });

    test(
      'a page without public content is a 404 with Flutter\'s message',
      () async {
        for (final path in ['/terminos', '/privacidad']) {
          final response = await _get(_FakeReads(policyRows: rows), path);
          final html = await response.readAsString();
          expect(response.statusCode, 404, reason: path);
          expect(html, contains('no tiene contenido público disponible'));
          expect(
            html,
            contains('<meta name="robots" content="noindex,follow"/>'),
          );
        }
      },
    );
  });

  group('home', () {
    Map<String, dynamic> block(
      String id,
      String type,
      int order,
      Map<String, dynamic> data,
    ) => {
      'id': id,
      'block_type': type,
      'order_index': order,
      'is_visible': true,
      'block_data': data,
    };
    final second = {
      ..._product(name: 'Cassette Eclipse 8v', sku: 'C8'),
      'id': '6f1d2a3e-0000-4000-8000-000000000008',
    };
    Map<String, dynamic> home(List<Map<String, dynamic>> blocks) => {
      'id': 'home',
      'slug': 'inicio',
      'is_published': true,
      'website_blocks': blocks,
    };
    final blocks = [
      block('car', 'carousel', 0, {
        'blockHeight': 750,
        'animation': 'fade',
        'intervalSeconds': 8,
        'slides': [
          {
            'title': 'Taller de bicicletas',
            'subtitle': 'Repuestos y accesorios',
            'imageUrl': 'https://example.invalid/s1.webp',
            'ctaText': 'Ver catálogo',
            'ctaLink': '/productos',
          },
          {
            'title': 'Cámaras',
            'useComposition': true,
            'imageUrl': 'https://example.invalid/s2.png',
            'elements': [
              {
                'id': 'i',
                'type': 'image',
                'imageUrl': 'https://example.invalid/layer.webp',
                'x': 700,
                'y': 120,
                'w': 400,
                'h': 300,
              },
              {
                'id': 't',
                'type': 'text',
                'text': 'CÁMARAS',
                'x': 88,
                'y': 150,
                'w': 610,
                'h': 92,
                'fontSize': 72,
                'anim': 'fadeUp',
              },
              {
                'id': 'b',
                'type': 'button',
                'label': 'Ver cámaras',
                'link': '/productos',
                'style': 'filled',
                'inheritTheme': false,
                'uppercase': true,
                'x': 88,
                'y': 470,
                'w': 220,
                'h': 54,
              },
            ],
          },
        ],
      }),
      block('prod', 'products', 1, {
        'title': 'Productos destacados',
        'productSource': 'manual',
        // The second one is out of stock: the read does not return it.
        'selectedProducts': [second['id'], 'agotado', _product()['id']],
      }),
      block('cats', 'categoryGrid', 2, {
        'categories': [
          {
            'title': 'Horquillas',
            'size': 'large',
            'imageFit': 'contain',
            'imageUrl': 'https://example.invalid/fork.jpg',
            'link': '/productos?category=$_child',
          },
          {
            'title': 'Interna',
            'size': 'large',
            'imageUrl': 'https://example.invalid/x.jpg',
            'link': '/productos?category=$_hidden',
          },
        ],
      }),
      block('brands', 'brandLogos', 3, {
        'title': 'Marcas',
        'blockHeight': 510,
        'brands': [
          {'name': 'Shimano', 'imageUrl': 'https://example.invalid/s.png'},
        ],
      }),
      block('video', 'videoBanner', 4, {
        'title': 'Vive la Aventura',
        'videoUrl': 'https://youtu.be/BnJCsaH5Ybs?si=x',
        'ctaText': 'Descubrir más',
        'ctaLink': '/tienda/productos',
      }),
      block('reviews', 'googleReviews', 5, {'title': 'Reseñas'}),
    ];
    final shell = _shell()
      ..['settings'] = {
        ...(_shell()['settings'] as Map),
        'google_reviews_rating': '4.4',
        'google_reviews_total': '36',
        'google_reviews_data': jsonEncode([
          {'author_name': 'Mia', 'rating': 5, 'text': 'Excelente'},
          {'author_name': 'Juan', 'rating': 3, 'text': 'Pasable'},
        ]),
      };

    test(
      'a picked product shows the copy its smaller photos come from',
      () async {
        const original = 'https://example.invalid/c8.png';
        const optimized = 'https://example.invalid/c8_optimized.jpg';
        final response = await _get(
          _FakeReads(
            homeRow: home([blocks[1]]),
            shell: shell,
            products: [
              {
                ...second,
                'image_url': original,
                'image_url_optimized': optimized,
              },
            ],
            thumbnails: [
              {
                'source_url': optimized,
                'source_width': 1200,
                'source_height': 900,
                'variants': [
                  {
                    'width': 400,
                    'height': 300,
                    'url': 'https://example.invalid/c8-400.jpg',
                  },
                ],
              },
            ],
          ),
          '/_html/',
        );
        final html = await response.readAsString();

        expect(html, contains(' src="$optimized"'));
        expect(html, contains('srcset="https://example.invalid/c8-400.jpg'));
        expect(html, contains('$optimized 1200w'));
        expect(html, isNot(contains(original)));
      },
    );

    // The site lists «available only», and the Royal Baby bikes are sold out
    // but sold with a dispatch time: the home's showcase lost its whole
    // «Bicicletas» tab to that rule on 2026-11-30, while the catalog listed
    // them and the cart sold them. What the cart sells on order is available;
    // what is only quoted is not.
    test('«available only» keeps what the cart sells on order and leaves '
        'out what is only quoted', () async {
      Map<String, dynamic> bike(String id, String name) => {
        ..._product(name: name, sku: id.toUpperCase()),
        'id': id,
        'stock_quantity': 0,
        'inventory_qty': 0,
        'track_stock': true,
      };
      final html = await (await _get(
        _FakeReads(
          homeRow: home([
            block('vit', 'products', 0, {
              'title': 'Para tu próxima salida',
              'productSource': 'trending',
              'maxProducts': 4,
            }),
          ]),
          shell: _shell()
            ..['settings'] = {
              ...(_shell()['settings'] as Map),
              'product_visibility_stock_policy': 'available_only',
            },
          products: [
            {
              ...bike('b1', 'Bicicleta despachada en días'),
              'sold_out_offer': 'on_order',
              'on_order': {
                'leadDaysMin': 3,
                'leadDaysMax': 5,
                'maxQuantity': 2,
              },
            },
            {
              ...bike('b2', 'Bicicleta que sólo se cotiza'),
              'sold_out_offer': 'quote',
            },
            {
              ...bike('b3', 'Bicicleta que el proveedor ya no tiene'),
              'sold_out_offer': 'on_order',
              'on_order': {
                'leadDaysMin': 3,
                'leadDaysMax': 5,
                'maxQuantity': 0,
              },
            },
          ],
          lists: {
            'trending': ['b1', 'b2', 'b3'],
          },
        ),
        '/',
      )).readAsString();
      expect(html, contains('Bicicleta despachada en días'));
      expect(html, isNot(contains('Bicicleta que sólo se cotiza')));
      expect(html, isNot(contains('Bicicleta que el proveedor ya no tiene')));
    });

    // Nothing told whether anyone saw or touched a slide (2026-11-28: «¿esos
    // banners ya tienen visitas?» could only be answered by the visits to
    // the pages they lead to). Each slide is a promotion Google Analytics
    // counts, named by the title its editor shows.
    test('each slide carries what Google Analytics counts of it as a '
        'promotion', () async {
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(
            homeRow: home(blocks),
            shell: shell,
            products: [_product(), second],
          ),
          '/',
        )).readAsString(),
      );
      expect(html, contains('data-promo-id="taller-de-bicicletas"'));
      expect(html, contains('data-promo-name="Taller de bicicletas"'));
      expect(html, contains('data-promo-slot="carrusel_1"'));
      // The second one is drawn as layers and none is marked as its title:
      // the «Cámaras» it stored before its layers is not on any control.
      expect(html, contains('data-promo-id="diapositiva-2"'));
      expect(html, contains('data-promo-name="Diapositiva 2"'));
      expect(html, contains('data-promo-slot="carrusel_2"'));
      expect(html, isNot(contains('data-promo-name="Cámaras"')));
      // Seen once it is on show and in sight; opened by any of its links.
      expect(html, contains("track('view_promotion', promotionOf(slide))"));
      expect(html, contains("track('select_promotion', promo)"));
      expect(html, contains("carousel.addEventListener('car:shown', view)"));
    });

    test('a slide is named by the title its editor shows', () {
      // A plain slide: its «Título».
      expect(carouselSlidePromotion({'title': ' En bici a Lo Vásquez '}, 0), {
        'data-promo-id': 'en-bici-a-lo-vasquez',
        'data-promo-name': 'En bici a Lo Vásquez',
        'data-promo-slot': 'carrusel_1',
      });
      // A slide drawn as layers: the layer marked «Es el título de la
      // diapositiva», whatever lines it is written in, not the title the
      // slide stored before it had layers.
      final layered = {
        'title': 'Horquillas RockShox',
        'useComposition': true,
        'elements': [
          {'id': 'k', 'type': 'text', 'text': 'Desde \$511.990'},
          {'id': 'i', 'type': 'image', 'imageUrl': 'https://example.invalid/f'},
          {
            'id': 'h',
            'type': 'text',
            'text': 'Horquillas\nde aire',
            'heading': true,
          },
          // The same title in the phone's composition.
          {'id': 'h2', 'type': 'text', 'text': 'Horquillas', 'heading': true},
        ],
      };
      expect(carouselSlideTitle(layered), 'Horquillas de aire');
      expect(carouselSlidePromotion(layered, 4), {
        'data-promo-id': 'horquillas-de-aire',
        'data-promo-name': 'Horquillas de aire',
        'data-promo-slot': 'carrusel_5',
      });
      // A title that carries a price from the catalog names the slide
      // without it: the promotion keeps its name when the price changes.
      expect(
        carouselSlideTitle({
          'useComposition': true,
          'elements': [
            {
              'id': 'h',
              'type': 'text',
              'text': 'Packs Lo Vásquez\ndesde {precio}',
              'heading': true,
              'priceProductIds': ['p1'],
            },
          ],
        }),
        'Packs Lo Vásquez desde',
      );
    });

    test('a slide without a title is a promotion named by its place', () {
      for (final slide in <Map<String, dynamic>>[
        {'title': '  '},
        {},
        // Layers and none marked as the title.
        {
          'title': 'Nuevo Slide',
          'elements': [
            {'id': 't', 'type': 'text', 'text': 'Oferta'},
          ],
        },
        // The title layer is empty.
        {
          'useComposition': true,
          'elements': [
            {'id': 't', 'type': 'text', 'text': ' ', 'heading': true},
          ],
        },
      ]) {
        expect(carouselSlidePromotion(slide, 2), {
          'data-promo-id': 'diapositiva-3',
          'data-promo-name': 'Diapositiva 3',
          'data-promo-slot': 'carrusel_3',
        }, reason: '$slide');
      }
      // Only signs: no address can be made of it, the name stays.
      expect(carouselSlidePromotion({'title': '¡¡!!'}, 0), {
        'data-promo-id': 'diapositiva-1',
        'data-promo-name': '¡¡!!',
        'data-promo-slot': 'carrusel_1',
      });
    });

    test('a very long title is cut where Analytics would cut it', () {
      final long = List.filled(30, 'bici').join(' ');
      final promo = carouselSlidePromotion({'title': long}, 0);
      expect(promo['data-promo-name']!.length, lessThanOrEqualTo(100));
      expect(promo['data-promo-name'], startsWith('bici bici'));
      expect(promo['data-promo-id']!.length, lessThanOrEqualTo(100));
    });

    test(
      'draws every block under the header that floats over the first',
      () async {
        final response = await _get(
          _FakeReads(
            homeRow: home(blocks),
            shell: shell,
            products: [_product(), second],
          ),
          '/_html/',
        );
        final html = await response.readAsString();

        expect(response.statusCode, 200);
        expect(response.headers['x-storefront-uncovered'], isNull);
        expect(html, contains('<header class="top over">'));
        // The first slide's photo is the largest paint: fetched first.
        expect(
          html,
          contains(
            'href="https://example.invalid/s1.webp" fetchpriority="high"',
          ),
        );
        expect(html, contains('h.classList.toggle("clear",scrollY<=50)'));
        // The carousel: the first slide's title is the page's heading, the
        // composed slide is drawn as layers, and the page script plays it.
        expect(html, contains('<h1 class="car-t"'));
        expect(html, contains('Taller de bicicletas'));
        expect(html, contains('data-interval="8000"'));
        expect(html, contains('class="cl cl-a-fadeUp cl-text al-left"'));
        expect(html, contains('>VER CÁMARAS</a>'));
        expect(html, contains('document.querySelectorAll("[data-car]")'));
        // A later slide's photos wait for their turn: only the first slide's
        // photo is fetched with the page.
        expect(html, contains('data-src="https://example.invalid/s2.png"'));
        expect(html, contains('data-src="https://example.invalid/layer.webp"'));
        expect(
          html,
          isNot(contains(RegExp(r'[^-]src="https://example.invalid/s2'))),
        );
        expect(
          html,
          isNot(contains(RegExp(r'[^-]src="https://example.invalid/layer'))),
        );
        // The picked products in the author's order, the sold-out one left
        // out, their names as the catalog writes them (2026-10-24).
        final cassette = html.indexOf('>Cassette Eclipse 8v</a>');
        final fork = html.indexOf('>Horquilla Suntour 29 Auron 35</a>');
        expect(cassette, greaterThan(0));
        expect(fork, greaterThan(cassette));
        // A category card whose category is not published is not drawn.
        expect(html, contains('>HORQUILLAS</span>'));
        expect(html, isNot(contains('>INTERNA</span>')));
        // Its `?category=<id>` link goes straight to the clean path.
        expect(html, contains('href="/productos/categoria/horquillas"'));
        expect(html, isNot(contains('?category=')));
        // The brand row is as tall as its content (2026-12-10): its saved
        // 510 px was 172 px of nothing above and below its logos.
        expect(html, isNot(contains('min-height:510px')));
        expect(html, contains(RegExp(r'--logo-h:[0-9.]+px')));
        expect(
          html,
          contains('https://www.youtube.com/embed/BnJCsaH5Ybs?autoplay=1'),
        );
        expect(html, contains('href="/productos">Descubrir más</a>'));
        // The store's synced reviews, only those that reach 4 stars.
        expect(html, contains('en Google (36 reseñas)'));
        expect(html, contains('Excelente'));
        expect(html, isNot(contains('Pasable')));
      },
    );

    test('a block the HTML does not draw yet is named; on the public path '
        'Flutter draws the page', () async {
      final reads = _FakeReads(
        homeRow: home([
          ...blocks,
          block('footer', 'footer', 6, {'companyName': 'Viñabike'}),
        ]),
        shell: shell,
      );
      final flutter = _FakeFlutterShell();
      final hidden = await _get(reads, '/_html/', flutterShell: flutter);
      expect(hidden.statusCode, 200);
      expect(hidden.headers['x-storefront-uncovered'], 'footer');
      expect(await hidden.readAsString(), contains('Taller de bicicletas'));
      expect(flutter.requested, isEmpty);

      final public = await _get(reads, '/', flutterShell: flutter);
      expect(public.statusCode, 200);
      expect(public.headers['x-storefront-fallback'], 'flutter');
      expect(public.headers['x-storefront-uncovered'], 'footer');
      expect(await public.readAsString(), contains('flutter_bootstrap.js'));
      expect(flutter.requested, ['https://vinabike.cl']);
    });

    test('a store without a published home answers 404', () async {
      final response = await _get(_FakeReads(), '/_html/');
      expect(response.statusCode, 404);
    });
  });

  group('guides', () {
    Map<String, dynamic> block(
      int order,
      Map<String, dynamic> data, {
      String type = 'text',
    }) => {
      'id': 'b$order',
      'block_type': type,
      'order_index': order,
      'is_visible': true,
      'block_data': data,
    };
    Map<String, dynamic> guide(
      String slug,
      String title, {
      String template = 'blog',
      String published = '2026-10-08T15:00:00Z',
      int words = 400,
      String? image,
    }) => {
      'id': 'g-$slug',
      'slug': slug,
      'title': title,
      'template': template,
      'meta_description': 'Lo que vemos en el taller sobre $title.',
      'og_image_url': ?image,
      'is_published': true,
      'published_at': published,
      'created_at': published,
      'updated_at': published,
      'website_blocks': [
        block(0, {'text': '¿Cada cuánto?', 'preset': 'heading'}),
        block(1, {'text': List.filled(words, 'palabra').join(' ')}),
      ],
    };
    final pages = {
      'mantencion': guide('mantencion', 'Mantención de bicicleta'),
      'frenos': guide(
        'frenos',
        'Frenos que no frenan',
        published: '2026-10-07T15:00:00Z',
        words: 900,
        image: 'https://cdn.example/caliper.png',
      ),
      'arriendo': guide('arriendo', 'Arriendo', template: 'default'),
      'guias': {
        'id': 'idx',
        'slug': 'guias',
        'title': 'Guías del taller',
        'meta_description': 'Lo que aprendemos arreglando bicicletas.',
        'is_published': true,
        'website_blocks': [
          block(0, {
            'text': '¿No encuentras lo que te pasa?',
            'preset': 'heading',
          }),
        ],
      },
    };

    test('a guide lives at /guias with its trail, date, reading time, '
        'article data and the other guides', () async {
      final shell = _shell();
      shell['pages'] = [
        ...(shell['pages'] as List),
        {
          'id': 'idx',
          'slug': 'guias',
          'is_home': false,
          'title': 'Guías del taller',
        },
      ];
      final response = await _get(
        _FakeReads(editorPages: pages, shell: shell),
        '/guias/mantencion',
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(
        html,
        contains('<h1 class="guide-title">Mantención de bicicleta</h1>'),
      );
      expect(
        html,
        contains('href="https://vinabike.cl/guias/mantencion" rel="canonical"'),
      );
      expect(html, contains('<a href="/guias">Guías del taller</a>'));
      expect(
        html,
        contains('Publicada el 8 de octubre de 2026 · 3 min de lectura'),
      );
      expect(html, contains('<meta property="og:type" content="article"/>'));
      final jsonLd = RegExp(
        r'<script type="application/ld\+json">(.*?)</script>',
        dotAll: true,
      ).allMatches(html).map((match) => jsonDecode(match.group(1)!));
      final nodes = [
        for (final data in jsonLd)
          ...((data as Map)['@graph'] as List? ?? [data]),
      ];
      final article = nodes.firstWhere((node) => node['@type'] == 'Article');
      expect(article['headline'], 'Mantención de bicicleta');
      expect(article['datePublished'], '2026-10-08T15:00:00.000Z');
      expect(article['publisher'], {'@id': 'https://vinabike.cl/#negocio'});
      final crumbs =
          nodes.firstWhere(
                (node) => node['@type'] == 'BreadcrumbList',
              )['itemListElement']
              as List;
      expect(
        [for (final crumb in crumbs) crumb['name']],
        ['Inicio', 'Guías del taller', 'Mantención de bicicleta'],
      );
      // «Sigue leyendo» lists the other guides, never itself nor a page
      // with another template, as rows: the title and what it answers, no
      // reading time repeated on each.
      expect(html, contains('<h2>Sigue leyendo</h2>'));
      expect(html, contains('href="/guias/frenos"'));
      expect(
        html,
        contains('<span class="guide-row-t">Frenos que no frenan</span>'),
      );
      expect(
        html,
        contains(
          '<span class="guide-row-d">Lo que vemos en el taller sobre '
          'Frenos que no frenan.</span>',
        ),
      );
      expect(html, isNot(contains('5 min de lectura')));
      expect(html, isNot(contains('href="/guias/mantencion"')));
      expect(html, isNot(contains('/guias/arriendo')));
      // The trail names the index: no label repeats it over the title. The
      // blocks draw on the guide's column (`.guide-body`).
      expect(html, isNot(contains('guide-eyebrow')));
      expect(html, contains('class="home-page blocks guide-body"'));
    });

    test(
      '«Sigue leyendo» opens with the guide that links to this one',
      () async {
        final cadena = guide(
          'cadena',
          'Cuándo cambiar la cadena',
          published: '2026-10-01T15:00:00Z',
        );
        (cadena['website_blocks'] as List).add({
          ...block(2, {'label': 'La mantención', 'link': '/guias/mantencion'}),
          'block_type': 'button',
        });
        final response = await _get(
          _FakeReads(editorPages: {...pages, 'cadena': cadena}),
          '/guias/mantencion',
        );
        final html = await response.readAsString();
        expect(
          RegExp(
            'class="guide-row-t">([^<]+)<',
          ).allMatches(html).map((match) => match[1]),
          ['Cuándo cambiar la cadena', 'Frenos que no frenan'],
        );
      },
    );

    test('a guide asked at /pagina moves to /guias, and a page that is not '
        'a guide goes back', () async {
      final reads = _FakeReads(editorPages: pages);
      final moved = await _get(reads, '/pagina/mantencion');
      expect(moved.statusCode, 301);
      expect(moved.headers['location'], '/guias/mantencion');
      final back = await _get(reads, '/guias/arriendo');
      expect(back.statusCode, 301);
      expect(back.headers['location'], '/pagina/arriendo');
      final index = await _get(reads, '/pagina/guias');
      expect(index.statusCode, 301);
      expect(index.headers['location'], '/guias');
      final missing = await _get(reads, '/guias/no-existe');
      expect(missing.statusCode, 404);
    });

    test('/guias opens with its own page and lists the guides, newest '
        'first', () async {
      final response = await _get(_FakeReads(editorPages: pages), '/guias');
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(html, contains('<h1 class="guide-title">Guías del taller</h1>'));
      expect(html, contains('Lo que aprendemos arreglando bicicletas.'));
      expect(
        html,
        contains('href="https://vinabike.cl/guias" rel="canonical"'),
      );
      expect(html, contains('content="index,follow,max-image-preview:large"'));
      expect(
        html.indexOf('href="/guias/mantencion"'),
        lessThan(html.indexOf('href="/guias/frenos"')),
      );
      // Ruled rows, the same for every guide: no featured card.
      expect(html, contains('<ul class="guide-rows">'));
      expect(html, isNot(contains('guide-card')));
      // A guide with a page photo shows it in its row's cell; one without
      // keeps only its text.
      expect(
        html,
        contains(
          '<span class="guide-row-f"><img decoding="async" '
          'alt="Frenos que no frenan" loading="lazy" '
          'src="https://cdn.example/caliper.png"/></span>',
        ),
      );
      expect('guide-row-f">'.allMatches(html).length, 1);
      expect('guide-row has-img'.allMatches(html).length, 1);
      expect(html, contains('"@type":"ItemList"'));
      expect(html, isNot(contains('/guias/arriendo')));
      // The index page's own blocks close the list.
      expect(
        html.indexOf('¿No encuentras lo que te pasa?'),
        greaterThan(html.indexOf('href="/guias/frenos"')),
      );
    });

    test('a guide or a page written with capitals moves to its lower-case '
        'address; a longer path under /guias is not a page', () async {
      final reads = _FakeReads(editorPages: pages);
      final guide = await _get(reads, '/Guias/Mantencion');
      expect(guide.statusCode, 301);
      expect(guide.headers['location'], '/guias/mantencion');
      final index = await _get(reads, '/GUIAS');
      expect(index.statusCode, 301);
      expect(index.headers['location'], '/guias');
      final page = await _get(reads, '/Pagina/Arriendo');
      expect(page.statusCode, 301);
      expect(page.headers['location'], '/pagina/arriendo');
      expect((await _get(reads, '/guias/a/b')).statusCode, 404);
    });

    test('a guide draws the editor blocks on its one column: no dark band, '
        'no card, titles at the theme heading size', () async {
      final html = await (await _get(
        _FakeReads(editorPages: pages),
        '/guias/mantencion',
      )).readAsString();
      expect(html, contains('#contenido{--g-col:var(--gd-w,800px)}'));
      expect(
        html,
        contains(
          '.guide-body :is(.sec-in,.ft-in,.prod-in){max-width:var(--g-col)}',
        ),
      );
      expect(
        html,
        contains('.guide-body .sec[data-tone=dark]{--s-bg:var(--soft);'),
      );
      expect(html, contains('border-radius:0;background:none;box-shadow:none'));
      // A block's own padding still wins over the guide's defaults.
      expect(
        html,
        contains(
          '.guide-body .sec{padding:var(--sp-t,64px) '
          'var(--sp-r,var(--g-pad)) var(--sp-b,64px) var(--sp-l,var(--g-pad))}',
        ),
      );
      expect(
        html,
        matches(
          RegExp(r'\.guide-body :is\(\.sec-t,\.st-t,\.ct-t\)\{font-size:\d'),
        ),
      );
    });

    test('a «Ruta» block draws the picker, the map and the profile of each '
        'way, every figure computed from the route it is given', () async {
      final route = {
        ...pages['mantencion']!,
        'id': 'g-ruta',
        'slug': 'ruta',
        'title': 'En bici al santuario',
        'website_blocks': [
          block(0, type: 'route', {
            'map_image': 'https://cdn.example/mapa.svg',
            'map_west': -71.995,
            'map_north': -32.975,
            'map_east': -71.345,
            'map_south': -33.3,
            'map_credit': '© colaboradores de OpenStreetMap',
            'destination': 'Santuario',
            'routes': [
              {
                'label': 'Desde Viña',
                'start': 'Plaza Sucre',
                'track':
                    '-33.0250, -71.5522\n-33.1000, -71.5200\n'
                    '-33.2580, -71.4382',
                'profile': '0, 17\n5, 300\n12, 340\n28.14, 416\n36.18, 291',
                'points':
                    '12,8 | Ruta 68 | Entras por Las Palmas.\n'
                    '36,2 | Santuario | Km 78,8 de la Ruta 68.',
              },
              {
                'label': 'Desde Valparaíso',
                'track': '-33.0400, -71.6200\n-33.2580, -71.4382',
                'profile': '0, 10\n35.3, 291',
              },
            ],
          }),
        ],
      };
      final response = await _get(
        _FakeReads(editorPages: {...pages, 'ruta': route}),
        '/guias/ruta',
      );
      final html = await _withSharedFiles(await response.readAsString());
      expect(response.statusCode, 200);
      expect(response.headers['x-storefront-uncovered'], isNull);
      // The reader picks the start with radio buttons: it works without the
      // script, and the facts of each way are there for the CSS to show.
      expect('class="rt-r"'.allMatches(html).length, 2);
      expect(html, contains('Desde Valparaíso'));
      expect(html, contains('<dd>Plaza Sucre</dd>'));
      expect(html, contains('<dd>36,2 km</dd>'));
      expect(html, contains('<dd>416 m, en el km 28,1</dd>'));
      expect(html, contains('<dd>35,3 km</dd>'));
      // One map per way over the same picture, and each way's profile for a
      // column and for a phone.
      expect('class="rt-svg"'.allMatches(html).length, 2);
      expect(html, contains('href="https://cdn.example/mapa.svg"'));
      expect(html, contains('© colaboradores de OpenStreetMap'));
      expect('class="rt-chart rt-w"'.allMatches(html).length, 2);
      expect('class="rt-chart rt-n"'.allMatches(html).length, 2);
      expect(html, contains('<h3 class="rt-t">Ruta 68</h3>'));
      // Opening a guide, the route sits right under the guide's header; the
      // profile follows the pointer with its own script.
      expect(
        html,
        contains(
          '.guide-head+.blocks:has(>.blk:first-child>.rt,'
          '>.blk:first-child>.zw>.rt){padding-top:0}',
        ),
      );
      expect(html, contains("document.querySelectorAll('.rt-chart')"));
    });

    // What a guide with a route draws after [first], its first block.
    Map<String, dynamic> guideStartingWith(Map<String, dynamic> first) => {
      ...pages['mantencion']!,
      'id': 'g-abre',
      'slug': 'abre',
      'title': 'En bici a Lo Vásquez',
      'website_blocks': [
        first,
        block(1, type: 'route', {
          'destination': 'Santuario',
          'routes': [
            {
              'label': 'Desde Viña',
              'track': '-33.0250, -71.5522\n-33.2580, -71.4382',
              'profile': '0, 17\n36.18, 291',
            },
          ],
        }),
      ],
    };
    Map<String, dynamic> openingCarousel({Map<String, dynamic>? visibility}) =>
        block(0, type: 'carousel', {
          'visibility': ?visibility,
          'scaleHeight': true,
          'blockHeight': 551,
          'slides': [
            {
              'title': 'La ruta',
              'useComposition': true,
              'designWidth': 390,
              'designHeight': 551,
              'elements': [
                {
                  'id': 'imagen',
                  'type': 'image',
                  'x': 0,
                  'y': 0,
                  'w': 390,
                  'h': 507,
                  'imageUrl': 'https://cdn.example/ruta.webp',
                  'altText': 'La ruta desde Viña del Mar',
                },
              ],
            },
          ],
        });
    const onPhones = {
      'version': 2,
      'desktop': false,
      'tablet': false,
      'mobile': true,
    };

    test('a guide that starts with a carousel opens with it, under a header '
        'that floats where the carousel is drawn', () async {
      // 2026-11-29: the three pictures of «En bici a Lo Vásquez» open the
      // guide on a phone. The owner asked for the carousel to be the first
      // thing seen, with the site's header over it carrying the logo, as on
      // the home: above the title, not under it.
      final response = await _get(
        _FakeReads(
          editorPages: {
            ...pages,
            'abre': guideStartingWith(openingCarousel(visibility: onPhones)),
          },
        ),
        '/guias/abre',
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(response.headers['x-storefront-uncovered'], isNull);
      // The carousel, then the guide's title, then the route.
      final opening = html.indexOf('class="home-page blocks guide-open"');
      final carousel = html.indexOf('data-block="carousel" data-bands="0"');
      final title = html.indexOf('class="guide-head article"');
      final body = html.indexOf('class="home-page blocks guide-body"');
      final route = html.indexOf('data-block="route"');
      expect(opening, greaterThan(0));
      expect(carousel, greaterThan(opening));
      expect(title, greaterThan(carousel));
      expect(body, greaterThan(title));
      expect(route, greaterThan(body));
      expect('data-block="carousel"'.allMatches(html).length, 1);
      // The header floats only on a phone: on the other screens the carousel
      // is not drawn and the header stays painted, above the title.
      expect(html, contains('<header class="top over-b"'));
      expect(
        html,
        contains(
          '@media (max-width:639.98px){'
          '.top.over-b{position:fixed;top:0;left:0;right:0}',
        ),
      );
      expect(
        html,
        contains(
          '.top.over-b.clear:not(.mega-open,.ink) .logo img'
          '{filter:brightness(0) invert(1)}',
        ),
      );
      // Its first picture is fetched ahead, and only where it is drawn.
      expect(
        html,
        matches(
          RegExp(
            r'<link rel="preload" as="image" '
            r'href="https://cdn\.example/ruta\.webp" '
            r'media="\(max-width:639\.98px\)" fetchpriority="high"',
          ),
        ),
      );
      // The route is again the first of the guide's blocks.
      expect(
        html,
        matches(
          RegExp(
            r'class="home-page blocks guide-body">\s*<div id="[^"]*" class="blk[^>]*'
            r'data-block="route"',
          ),
        ),
      );
      // The carousel's script comes once, with the route's.
      expect('data-car-prev'.allMatches(html).length, lessThanOrEqualTo(1));
      expect(html, contains("document.querySelectorAll('.rt-chart')"));
    });

    test(
      'a carousel drawn on every screen floats the header on all of them, '
      'and a guide that starts with anything else keeps it painted',
      () async {
        final everywhere = await _get(
          _FakeReads(
            editorPages: {
              ...pages,
              'abre': guideStartingWith(openingCarousel()),
            },
          ),
          '/guias/abre',
        );
        final html = await everywhere.readAsString();
        expect(html, contains('<header class="top over"'));
        expect(html, isNot(contains('over-b')));
        expect(
          html,
          contains(
            '<link rel="preload" as="image" '
            'href="https://cdn.example/ruta.webp" fetchpriority="high"',
          ),
        );
        expect(
          html.indexOf('data-block="carousel"'),
          lessThan(html.indexOf('class="guide-head article"')),
        );

        final plain = await _get(
          _FakeReads(editorPages: pages),
          '/guias/mantencion',
        );
        final plainHtml = await plain.readAsString();
        expect(plainHtml, contains('<header class="top"'));
        expect(plainHtml, isNot(contains('guide-open')));
        expect(plainHtml, isNot(contains('over-b')));
      },
    );

    test('a block drawn only on phones does not take the route off the '
        'header on the other screens', () async {
      // A block shown only on phones before the route is the document's
      // first block at every width, hidden or not: a rule that counts in the
      // document alone left the route 48 px down on a desktop.
      final response = await _get(
        _FakeReads(
          editorPages: {
            ...pages,
            'abre': guideStartingWith(
              block(0, type: 'text', {
                'text': 'Sólo en el teléfono.',
                'visibility': onPhones,
              }),
            ),
          },
        ),
        '/guias/abre',
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      final text = html.indexOf('data-block="text" data-bands="0"');
      final route = html.indexOf('data-block="route"');
      expect(text, greaterThan(html.indexOf('class="guide-head article"')));
      expect(route, greaterThan(text));
      // Each width asks which block is the first one drawn there.
      for (final (query, band) in [
        ('(max-width:639.98px)', 0),
        ('(min-width:640px) and (max-width:1023.98px)', 1),
        ('(min-width:1024px)', 2),
      ]) {
        expect(
          html,
          contains(
            '@media $query{.guide-head+.blocks:has(>.blk:nth-child(1 of '
            ':not([data-bands]:not([data-bands~="$band"])))>.rt)'
            '{padding-top:0}}',
          ),
        );
      }
    });

    test('an index without guides says so and stays out of Google', () async {
      final response = await _get(
        _FakeReads(editorPages: {'guias': pages['guias']!}),
        '/guias',
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(html, contains('Pronto publicaremos las primeras guías.'));
      expect(html, contains('<meta name="robots" content="noindex,follow"/>'));
    });
  });

  group('editor pages', () {
    Map<String, dynamic> block(
      String id,
      String type,
      int order,
      Map<String, dynamic> data,
    ) => {
      'id': id,
      'block_type': type,
      'order_index': order,
      'is_visible': true,
      'block_data': data,
    };
    Map<String, dynamic> page(
      List<Map<String, dynamic>> blocks, {
      String title = 'Arriendo de bicicletas',
      String? metaDescription,
    }) => {
      'id': 'p1',
      'slug': 'arriendo',
      'title': title,
      'meta_description': metaDescription,
      'is_published': true,
      'website_blocks': blocks,
    };
    final blocks = [
      block('h', 'text', 0, {'text': 'Arriendo por día', 'preset': 'heading'}),
      block('t', 'text', 1, {
        'text': 'Casco incluido.\nDevuelve antes de las <19:00> & listo.',
        'maxWidth': 600,
        'formatting': {
          'textAlign': 'center',
          'bold': true,
          'textColor': 0xFF1565C0,
        },
      }),
      block('b', 'button', 2, {
        'label': 'Reservar',
        'link': '/contacto',
        'style': 'outline',
      }),
      block('none', 'button', 3, {'label': 'Sin destino', 'link': ''}),
      block('d', 'divider', 4, {
        'thickness': 4,
        'widthPct': 0.5,
        'color': '#80FF0000',
      }),
      block('js', 'button', 5, {
        'label': 'Truco',
        'link': 'javascript:alert(1)',
      }),
      block('barlow', 'text', 6, {
        'text': 'Barlow',
        'preset': 'heading',
        'formatting': {'fontFamily': 'Barlow', 'fontWeight': 7},
      }),
      block('last', 'text', 7, {'text': 'Uno\n'}),
      block('mail', 'button', 8, {
        'label': 'Escríbenos',
        'link': 'mailto:taller@example.com',
      }),
    ];

    test('draws text, buttons and dividers under the fixed header, with '
        "the page's own title and description", () async {
      final reads = _FakeReads(
        editorPages: {
          'arriendo': page(blocks, metaDescription: 'Bicicletas por día.'),
        },
      );
      final response = await _get(reads, '/pagina/arriendo');
      final html = await response.readAsString();

      expect(response.statusCode, 200);
      expect(response.headers['x-storefront-uncovered'], isNull);
      expect(reads.requested, ['pagina:arriendo']);
      expect(
        html,
        contains('<title>Arriendo de bicicletas | Viñabike</title>'),
      );
      expect(html, contains('content="Bicicletas por día."'));
      expect(html, contains('href="https://vinabike.cl/pagina/arriendo"'));
      expect(html, contains('content="index,follow,max-image-preview:large"'));
      // Only the home's header floats over its first block.
      expect(html, isNot(contains('<header class="top over">')));
      // The editor's default column: 800 wide; Oswald drawn at its regular
      // instance and emboldened, as Flutter draws its variable file.
      expect(
        html,
        contains(
          '<h2 class="ft txt heading" '
          'style="width:min(calc(var(--g-col,800px) / var(--cz,1)),100%);'
          'font-weight:400;-webkit-text-stroke:.032em currentColor">'
          'Arriendo por día</h2>',
        ),
      );
      // Another family draws the weight asked (Barlow has a file for it).
      expect(
        html,
        contains(
          'font-weight:800;font-family:&quot;Barlow&quot;,var(--head)">'
          'Barlow</h2>',
        ),
      );
      // A last line break is one more line in Flutter.
      expect(html, contains('data-break>Uno&#10;</p>'));
      // Only an absolute http(s) link leaves the store, as in Flutter: any
      // other scheme is a path inside it.
      expect(html, isNot(contains('href="javascript:')));
      expect(html, contains('href="/javascript:alert(1)">Truco</a>'));
      // An e-mail or phone link opens the visitor's app.
      expect(html, contains('href="mailto:taller@example.com">Escríbenos</a>'));
      // The text is written whole: its line break is a reference (the
      // renderer indents every line it prints), its markup escaped.
      expect(
        html,
        contains(
          '<p class="ft txt paragraph" '
          'style="width:min(calc(600px / var(--cz,1)),100%);'
          'text-align:center;font-weight:700;color:rgb(21 101 192)">'
          'Casco incluido.&#10;Devuelve antes de las &lt;19:00&gt; &amp; '
          'listo.</p>',
        ),
      );
      expect(
        html,
        contains(
          '<a class="w-btn b-blk outline" href="/contacto">Reservar</a>',
        ),
      );
      // A button with nowhere to go is not drawn; its place keeps the space
      // after it, as Flutter's empty block.
      expect(html, isNot(contains('Sin destino')));
      expect(RegExp(r'data-block="button"').allMatches(html), hasLength(4));
      // Flutter reads the color alpha first.
      expect(
        html,
        contains('width:50%;height:4px;background:rgb(255 0 0 / 0.502)'),
      );
    });

    test('a block the HTML does not draw yet leaves the page to '
        'Flutter', () async {
      final flutter = _FakeFlutterShell();
      for (final extra in [
        block('footer', 'footer', 9, {'companyName': 'Viñabike'}),
      ]) {
        final reads = _FakeReads(
          editorPages: {
            'arriendo': page([...blocks, extra]),
          },
        );
        final public = await _get(
          reads,
          '/pagina/arriendo',
          flutterShell: flutter,
        );
        expect(public.headers['x-storefront-fallback'], 'flutter');
        expect(public.headers['x-storefront-uncovered'], extra['block_type']);
        final hidden = await _get(
          reads,
          '/_html/pagina/arriendo',
          flutterShell: flutter,
        );
        expect(hidden.statusCode, 200);
        expect(await hidden.readAsString(), contains('Arriendo por día'));
      }
      // A button's scalar `style` is its variant, never a surface.
      final button = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([blocks[2]]),
          },
        ),
        '/pagina/arriendo',
        flutterShell: flutter,
      );
      expect(button.headers['x-storefront-fallback'], isNull);
    });

    test('a call to action of a fixed height keeps its design at the sides '
        'the operator did not set, and none without a side set', () async {
      final response = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([
              block('tall', 'cta', 0, {
                'title': 'Reserva',
                'blockHeight': 420,
                'style': {'paddingTop': 32},
              }),
              // Saved as text, as Flutter also reads it.
              block('flat', 'cta', 1, {
                'title': 'Agenda',
                'blockHeight': '300',
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      final html = await _withSharedFiles(await response.readAsString());
      final preview = Platform.environment['CTA_PREVIEW_OUT'];
      if (preview != null) File(preview).writeAsStringSync(html);
      expect(response.headers['x-storefront-fallback'], isNull);
      expect(response.headers['x-storefront-uncovered'], isNull);
      expect(
        html,
        contains('<section class="ct fixed pad" style="height:420px">'),
      );
      expect(html, contains('--sp-t:32px'));
      expect(html, contains('<section class="ct fixed" style="height:300px">'));
      expect(html, contains('.ct.fixed:not(.pad) .ct-in{padding-block:0}'));
    });

    test('a block with a surface of its own is drawn with it, as '
        'WebsiteBlockSurface and its family paint it', () async {
      final response = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([
              ...blocks,
              block('framed', 'text', 9, {
                'text': 'Con fondo',
                'style': {
                  'backgroundColor': '#FFEEDD',
                  'borderWidth': 1,
                  'borderColor': '#112233',
                  'borderRadius': 14,
                  'shadowEnabled': true,
                  'shadowOffsetY': 6,
                  'shadowBlur': 22,
                  'shadowColor': 'rgba(12,37,55,0.13)',
                  'paddingTop': 32,
                },
              }),
              block('phone', 'faq', 10, {
                'title': 'Preguntas',
                'items': [
                  {'question': '¿Hay casco?', 'answer': 'Sí.'},
                ],
                'style': {
                  'backgroundType': 'gradient',
                  'gradientColor1': '#000000',
                  'gradientColor2': '#FFFFFF',
                  'gradientDirection': 'to-right',
                },
                'responsive': {
                  'mobile': {'surfacePaddingTop': 16},
                },
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      expect(response.headers['x-storefront-fallback'], isNull);
      final html = await _withSharedFiles(await response.readAsString());
      // Painted once around the text, which takes the padding set.
      expect(
        html,
        contains(
          'class="srf" style="background:rgb(255 238 221);'
          'border:1px solid rgb(17 34 51);border-radius:14px;overflow:hidden;'
          'box-shadow:0px 6px 26.4px 0px rgb(12 37 55 / 0.13);'
          'padding-top:32px"',
        ),
      );
      // The questions band leaves its tone to the block's gradient and, on a
      // phone, takes the side set; the others keep its design.
      expect(
        html,
        contains(
          'background:linear-gradient(to right,rgb(0 0 0),rgb(255 255 255))',
        ),
      );
      expect(html, contains('blk fill own-bg'));
      expect(html, contains('--sp-t:16px'));
      expect(html, isNot(contains('--sp-b:64px')));
      expect(html, contains('var(--sp-t,112px)'));
    });

    test('a link to a section of the page finds it', () async {
      final response = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([
              block('5f0c2a9e-11aa-4b6d-9c3e-0a1b2c3d4e5f', 'faq', 0, const {
                'title': 'Preguntas',
                'items': [
                  {'question': '¿Cuánto dura?', 'answer': 'Un día.'},
                ],
              }),
              block('boton', 'button', 1, const {
                'label': 'Ver preguntas',
                'link': '#s-5f0c2a9e11',
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      final html = await _withSharedFiles(await response.readAsString());
      expect(
        WebsiteSectionAnchor.of('5f0c2a9e-11aa-4b6d-9c3e-0a1b2c3d4e5f'),
        's-5f0c2a9e11',
      );
      expect(html, contains('<div id="s-5f0c2a9e11" class="blk'));
      expect(html, contains('href="#s-5f0c2a9e11"'));
      // It stops clear of the header, which stays on top.
      expect(html, contains('scroll-margin-top:var(--top-h,56px)'));
    });

    test('draws the FAQ, call to action, features and about blocks as '
        'Flutter composes them', () async {
      final response = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([
              block('faq', 'faq', 0, {
                'title': 'Preguntas',
                'items': [
                  {'question': '¿Hay casco?', 'answer': 'Sí, <incluido>.'},
                ],
              }),
              block('cta1', 'cta', 1, {
                'title': 'Reserva',
                'subtitle': 'Hoy mismo',
                'buttonText': 'Reservar',
                'buttonLink': '/contacto',
              }),
              block('cta2', 'cta', 2, {
                'title': 'Sin destino',
                'buttonText': 'Pronto',
                'buttonLink': '',
                'backgroundImage': 'https://example.invalid/bg.webp',
                'overlayOpacity': 0.4,
                // Not a color the CTA reads (six or eight digits): black.
                'overlayColor': '#f00',
                'blockHeight': 360,
              }),
              block('ft', 'features', 3, {
                'title': 'Por qué',
                'features': [
                  {'icon': 'build', 'title': 'Taller', 'description': ''},
                  {'icon': 'inventada', 'title': 'Otra', 'description': 'X'},
                ],
              }),
              block('ftl', 'features', 4, {
                'title': 'Lista',
                'layout': 'list',
                'features': [
                  {'icon': 'star', 'title': 'Uno', 'description': 'Dos'},
                ],
              }),
              block('ab1', 'about', 5, {
                'title': 'Nosotros',
                'content': 'Taller desde 2015.',
                'titleFormatting': {'lineHeight': 2},
              }),
              block('ab2', 'about', 6, {
                'title': 'Con foto',
                'content': 'Texto',
                'imageUrl': 'https://example.invalid/a.webp',
                'imagePosition': 'left',
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      final html = await response.readAsString();

      expect(response.statusCode, 200);
      expect(response.headers['x-storefront-uncovered'], isNull);
      // FAQ: a section on the gray band; each question opens to its answer,
      // escaped, the first one open.
      expect(html, contains('<section class="sec fq" data-tone="band">'));
      expect(html, contains('<details class="fq-it" open>'));
      expect(html, contains('¿Hay casco?</span>'));
      expect(html, contains('Sí, &lt;incluido&gt;.</p>'));
      // CTA: the title in the heading font over the dark tone; the main
      // button filled with the accent unless the block says another.
      expect(html, contains('<section class="ct">'));
      expect(html, contains('>Reserva</h2>'));
      expect(
        html,
        contains('<a class="sec-btn acc" href="/contacto"><span>Reservar'),
      );
      // A main button without a destination opens the store's WhatsApp, or
      // its contact page when it has none; a photo has its veil.
      expect(
        html,
        contains('<a class="sec-btn acc" href="/contacto"><span>Pronto'),
      );
      expect(html, contains('class="ct fixed" style="height:360px"'));
      expect(html, contains('class="ct-ov" style="opacity:0.4"'));
      // Features: a card per item with its glyph; an unknown name is the
      // star, as in Flutter; a list with the icon in a circle.
      expect(html, contains('class="ft-card"'));
      expect(
        RegExp(r'<path d="M12 17\.25L18\.188 21').allMatches(html),
        hasLength(2),
      );
      expect(html, contains('class="ft-list"'));
      expect(html, contains('class="ft-dot"'));
      // About: a centered column without a photo; the photo first with
      // `data-media` naming its side.
      expect(html, contains('<section class="ab-blk">'));
      // A title whose size follows the width keeps an authored height as a
      // multiplier of the size drawn.
      expect(
        html,
        contains(
          'style="font-weight:400;-webkit-text-stroke:'
          '.032em currentColor;line-height:2">Nosotros</h2>',
        ),
      );
      expect(html, contains('<section class="ab-blk" data-media="left">'));
      expect(html, contains('src="https://example.invalid/a.webp"'));
    });

    test('draws the section blocks as bands on their tones, with the '
        "store's contact, reviews and map", () async {
      const photo =
          'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/'
          'vinabike-assets/website-images/optimized/'
          'website_1770066134089_mechanic-repairing-bicycle-rear-wheel.webp';
      const trail =
          'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/'
          'vinabike-assets/website-images/optimized/'
          'website_1767125519057_20230117-SI202209100564.webp';
      const tubes =
          'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/'
          'vinabike-assets/website/media/5443b130-cc28-45af-a420-cd500b288890/'
          'camaras-trail-editorial-2026-07-src8407252c-cd1bfffe-910b-4bf0-8230-'
          '6ef8177f4c73-web.webp';
      final shell = _shell();
      final reads = _FakeReads(
        shell: {
          ...shell,
          'settings': {
            ...(shell['settings'] as Map<String, dynamic>),
            'theme_accent_color': '4294930176',
            'theme_heading_font': 'Oswald',
            'theme_body_font': 'Barlow',
            'contact_address': 'Alvarez 32, Local 17, Viña del Mar, Chile',
            'contact_email': 'contacto@vinabike.cl',
            'contact_phone': '+56 9 9835 7797',
            'whatsapp': '+56 9 9835 7797',
            'business_google_maps_url':
                'https://maps.google.com/?cid=16142974120618650757',
            'google_reviews_rating': '4.4',
            'google_reviews_total': '36',
            'google_reviews_data': jsonEncode([
              {
                'author_name': 'Mª Loreto Ulloa',
                'rating': 5,
                'relative_time': 'hace 3 semanas',
                'text':
                    'Muchas gracias me ajustaron el manubrio en un '
                    'emergencia. Estoy muy agradecida. Mil gracias. '
                    'Recomendado',
              },
              {
                'author_name': 'Sin texto',
                'rating': 5,
                'relative_time': 'hace 1 mes',
                'text': '',
              },
              {
                'author_name': 'Ofelia Marte',
                'rating': 5,
                'relative_time': 'hace 3 meses',
                'text':
                    'Atención excelente, y el arreglo impecable!! 100% '
                    'recomendable',
              },
              {
                'author_name': 'Casilda Inés',
                'rating': 5,
                'relative_time': 'hace 1 mes',
                'text': 'Todo bien explicado, y a tiempo!!',
              },
            ]),
          },
        },
        editorPages: {
          'taller': {
            'id': 'p2',
            'slug': 'taller',
            'title': 'El taller',
            'is_published': true,
            'website_blocks': [
              block('st', 'stats', 0, {
                'eyebrow': 'El taller en números',
                'title': 'Once años arreglando bicis en Viña del Mar',
                'subtitle': 'Alvarez 32, Local 17 · Viña del Mar',
                'metrics': [
                  {
                    'value': '543',
                    'label':
                        'trabajos de taller registrados desde noviembre de '
                        '2025',
                  },
                  {
                    'source': 'google_rating',
                    'value': '',
                    'suffix': '★',
                    'label': 'en Google, con 36 reseñas',
                  },
                  {
                    'value': '1.575',
                    'label': 'productos en el catálogo de la tienda',
                  },
                  {
                    'value': '2015',
                    'label': 'el año en que abrimos en Viña del Mar',
                  },
                ],
              }),
              block('sv', 'services', 1, {
                'eyebrow': 'Servicios',
                'title': 'Carta del taller',
                'subtitle':
                    'Precios del catálogo, IVA incluido. Antes de empezar te '
                    'mandamos el presupuesto para que lo apruebes.',
                'imageUrl': photo,
                'imageAltText': 'Mecánico trabajando en una rueda trasera',
                'caption': 'En el taller de Alvarez 32',
                'captionDetail': 'Viña del Mar',
                'services': [
                  for (final (name, detail, price) in const [
                    ('Regulación de frenos', '', r'$4.000'),
                    ('Regulación de cambios', '', r'$4.000'),
                    ('Limpieza del sistema de transmisión', '', r'$5.000'),
                    ('Cambio de piola y regulación', '', r'$6.000'),
                    ('Mantención de cambio', '', r'$8.000'),
                    ('Mantención de maza', '', r'$8.000'),
                    ('Centrado de rueda', 'Por rueda.', r'$10.000'),
                    (
                      'Purgado de frenos hidráulicos',
                      'Incluye el cambio de aceite.',
                      r'$18.000',
                    ),
                    (
                      'Enrayado y centrado',
                      'Reemplazo de rayos y niples, y ajuste de tensión.',
                      r'$22.000',
                    ),
                    (
                      'Cambio de fundas y piolas',
                      'De frenos y cambios.',
                      r'$24.000',
                    ),
                  ])
                    {'title': name, 'description': detail, 'price': price},
                ],
              }),
              block('pr', 'pricing', 2, {
                'eyebrow': 'Mantenciones',
                'title': 'Tu bici, de punta a punta',
                'subtitle':
                    'Tres niveles según lo que necesite tu bicicleta. Lo que '
                    'incluye cada uno sale de la ficha del servicio.',
                'plans': [
                  {
                    'name': 'Básica',
                    'tag': 'Nivel 1',
                    'price': r'$24.990',
                    'features': [
                      'Regulación de frenos y cambios',
                      'Lubricación de cadena',
                    ],
                    'ctaText': 'Agendar',
                    'ctaLink': '/contacto',
                  },
                  {
                    'name': 'Semi',
                    'tag': 'Nivel 2',
                    'price': r'$40.000',
                    'features': [
                      'Limpieza profunda de transmisión: cadena, cambios, '
                          'piñón y volante, con lubricación',
                      'Piolas nuevas',
                      'Regulación de frenos y cambios',
                      'Limpieza general de marco, ruedas y dirección',
                      'Renovador de neumáticos',
                    ],
                    'ctaText': 'Agendar',
                    'ctaLink': '/contacto',
                  },
                  {
                    'name': 'Full',
                    'tag': 'Nivel 3',
                    'badge': 'Desarme completo',
                    'price': r'$70.000',
                    'note':
                        r'Frenos mecánicos. Con frenos hidráulicos, $90.000 '
                        'con purgado.',
                    'features': [
                      'Desarme completo de la bicicleta',
                      'Transmisión a fondo, con lubricación',
                      'Cables, piolas y fundas nuevas',
                      'Mantención de frenos y cambios',
                      'Los 4 ejes: apertura y limpieza interna',
                    ],
                    'ctaText': 'Agendar la Full',
                    'ctaLink': '/contacto',
                    'highlighted': true,
                  },
                ],
              }),
              block('ts', 'testimonials', 3, {
                'eyebrow': 'Reseñas en Google',
                'testimonials': <Object?>[],
              }),
              block('gl', 'gallery', 4, {
                'eyebrow': 'Galería',
                'title': 'Del taller a la ruta',
                'images': [
                  {'imageUrl': photo, 'caption': 'Taller', 'altText': 'Taller'},
                  {
                    'imageUrl': tubes,
                    'caption': 'Cámaras',
                    'altText': 'Cámaras',
                  },
                  {'imageUrl': trail, 'caption': 'Ruta', 'altText': 'Ruta'},
                  {
                    'imageUrl': trail,
                    'caption': 'Sendero',
                    'altText': 'Sendero',
                    'focalPointY': 0.6,
                  },
                ],
              }),
              block('tm', 'team', 5, {
                'eyebrow': 'Equipo',
                'title': 'Quién arregla tu bici',
                'members': [
                  {
                    'name': 'Claudio',
                    'role': 'Jefe de taller',
                    'bio': 'Suspensiones y frenos hidráulicos.',
                  },
                  {
                    'name': 'Mecánico',
                    'role': 'Mecánico',
                    'bio': 'Transmisión y ruedas.',
                    'instagram': 'https://instagram.com/vinabike',
                  },
                ],
              }),
              block('fq', 'faq', 6, {
                'eyebrow': 'Preguntas frecuentes',
                'title': 'Envíos y retiro',
                'items': [
                  {
                    'question': '¿Cuánto demora el despacho?',
                    'answer':
                        'Entre 3 y 12 días hábiles a Chile continental, '
                        'contados desde que confirmamos y preparamos tu '
                        'pedido.',
                  },
                  {
                    'question': '¿Puedo retirar en la tienda?',
                    'answer':
                        'Sí, sin costo, en Alvarez 32, Local 17, Viña del '
                        'Mar.',
                  },
                ],
              }),
              block('pb', 'partnersBanner', 7, {
                'title': 'Marcas que trabajamos',
                'items': [
                  for (final name in const [
                    'Shimano',
                    'Maxxis',
                    'ZTTO',
                    'MKR',
                    'Radical Mountain',
                  ])
                    {'label': name},
                ],
              }),
              block('ct', 'cta', 8, {
                'title': 'Agenda tu mantención',
                'subtitle':
                    'Escríbenos por WhatsApp y coordinamos el día, o pasa por '
                    'el taller.',
                'buttonText': 'Escribir por WhatsApp',
                'buttonLink': '',
                'secondaryText': 'Cómo llegar',
                'secondaryLink': '',
                'backgroundImage': trail,
              }),
            ],
          },
        },
      );
      final response = await _get(reads, '/pagina/taller');
      final html = await _withSharedFiles(await response.readAsString());
      final preview = Platform.environment['SECTIONS_PREVIEW_OUT'];
      if (preview != null) File(preview).writeAsStringSync(html);

      expect(response.statusCode, 200);
      expect(response.headers['x-storefront-uncovered'], isNull);
      // Every section is a band on its tone: stats dark, the plans, the
      // gallery and the questions on the light band, the rest on the site's
      // own background.
      for (final (kind, tone) in const [
        ('st', 'dark'),
        ('sv', 'light'),
        ('pr', 'band'),
        ('ts', 'light'),
        ('gl', 'band'),
        ('tm', 'light'),
        ('fq', 'band'),
      ]) {
        expect(html, contains('<section class="sec $kind" data-tone="$tone"'));
      }
      // The dark tone is the primary taken 34 % toward black.
      expect(html, contains('.sec[data-tone=dark],.sec .inv{--s-bg:rgb('));
      // Stats: the suffix apart, in the accent; four figures in a row.
      expect(html, contains('style="--cd:4;--cm:2"'));
      expect(html, contains('>★</span>'));
      // The Google figure is the synced score, not a written one.
      expect(
        html,
        contains('<span class="ft st-num" style="font-weight:400">4,4</span>'),
      );
      // Services: numbered rows, the price to the right, the photo beside.
      expect(html, contains('<span class="sv-n">01</span>'));
      expect(html, contains('<span class="sv-n">10</span>'));
      expect(html, contains(r'$24.000</span>'));
      expect(html, contains('<span>En el taller de Alvarez 32</span>'));
      // Plans: three side by side, the highlighted one on the dark tone with
      // its badge and the accent button.
      expect(html, contains('data-tone="band" data-n="3"'));
      expect(html, contains('<div class="pr-plan inv">'));
      expect(
        html,
        contains('<a class="sec-btn acc" href="/contacto">Agendar la Full</a>'),
      );
      // Testimonials: the store's score and the synced reviews with words
      // (a rating without them is left out), the profile on Maps.
      expect(html, contains('<span class="ts-num">4,4</span>'));
      expect(html, contains('aria-label="4,4 de 5 estrellas"'));
      expect(html, contains('36 reseñas en Google.'));
      expect(html, contains('Ofelia Marte'));
      expect(html, contains('Hace 3 meses · 5 estrellas'));
      expect(html, isNot(contains('Sin texto')));
      expect(
        html,
        contains(
          'class="ts-link" href="https://maps.google.com/?cid=16142974120618650757"',
        ),
      );
      // Gallery: the mosaic, the address in the fourth cell.
      expect(html, contains('style="--dc:2;--dr:2;--mc:2;--mr:2"'));
      expect(html, contains('<p class="gl-street">Alvarez 32, Local 17</p>'));
      expect(html, contains('<p class="gl-city">Viña del Mar</p>'));
      // Team: the person mark without a portrait, a member's Instagram.
      expect(html, contains('<span class="tm-av">'));
      expect(html, contains('href="https://instagram.com/vinabike"'));
      // Questions: the first one open, the invitation to write.
      expect(html, contains('<details class="fq-it" open>'));
      expect(
        html,
        contains('<a href="https://wa.me/56998357797">+56 9 9835 7797</a>'),
      );
      expect(
        html,
        contains('<a href="mailto:contacto@vinabike.cl">contacto@vinabike.cl'),
      );
      // Brands: the label and the names.
      expect(html, contains('<span class="pb-n">Radical Mountain</span>'));
      // Call to action: an empty main button opens the store's WhatsApp,
      // an empty second one its map; the contacts beside.
      expect(
        html,
        contains('<a class="sec-btn acc" href="https://wa.me/56998357797">'),
      );
      expect(
        html,
        contains(
          '<a class="sec-btn ghost" '
          'href="https://maps.google.com/?cid=16142974120618650757">',
        ),
      );
      expect(html, contains('<dt>WhatsApp</dt><dd>+56 9 9835 7797</dd>'));
    });

    test('draws a canvas block: its stage under the layers, a theme button '
        'as the site button, a video under the photo; a product card leaves '
        'it to Flutter', () async {
      Map<String, dynamic> canvas(
        List<Map<String, dynamic>> elements, [
        Map<String, dynamic> extra = const {},
      ]) => {
        'canvasResponsiveVersion': 2,
        'blockHeight': 480.0,
        'heightMode': 'fixed',
        'backgroundColor': '#FF0E2A47',
        'backgroundImageUrl': 'https://example.invalid/taller.webp',
        'backgroundImageAltText': 'El taller',
        'focalPointX': 0.25,
        'focalPointY': 0.5,
        'overlayEnabled': true,
        'overlayColor': '#000000',
        'overlayOpacity': 0.4,
        'elements': elements,
        ...extra,
      };
      const text = {
        'id': 't1',
        'type': 'text',
        'x': 80,
        'y': 120,
        'w': 520,
        'h': 80,
        'text': 'Mantención de temporada',
        'fontSize': 44,
        'color': '#FFFFFFFF',
      };
      const themeButton = {
        'id': 'b1',
        'type': 'button',
        'x': 80,
        'y': 260,
        'w': 220,
        'h': 52,
        'label': 'Agendar',
        'link': '/contacto',
        'style': 'filled',
        'inheritTheme': true,
      };
      final shell = _shell();
      Future<(int, String, String?)> page(Map<String, dynamic> data) async {
        final reads = _FakeReads(
          shell: {
            ...shell,
            'settings': {
              ...(shell['settings'] as Map<String, dynamic>),
              'theme_accent_color': '4294930176',
              'theme_heading_font': 'Oswald',
              'theme_body_font': 'Barlow',
            },
          },
          editorPages: {
            'campana': {
              'id': 'p9',
              'slug': 'campana',
              'title': 'Campaña',
              'is_published': true,
              'website_blocks': [
                {
                  'id': 'cv',
                  'block_type': 'canvas',
                  'order_index': 0,
                  'is_visible': true,
                  'block_data': data,
                },
              ],
            },
          },
        );
        final response = await _get(reads, '/pagina/campana');
        return (
          response.statusCode,
          await response.readAsString(),
          response.headers['x-storefront-uncovered'],
        );
      }

      final (status, html, uncovered) = await page(canvas([text, themeButton]));
      final preview = Platform.environment['CANVAS_PREVIEW_OUT'];
      if (preview != null) File(preview).writeAsStringSync(html);
      expect(status, 200);
      expect(uncovered, isNull);
      // The saved height is the block's, as PageComposition gives it.
      expect(html, contains('style="height:480px"'));
      expect(html, contains('<div class="cv exact">'));
      expect(
        html,
        contains('<div class="cv-st" data-vp="mobile tablet desktop">'),
      );
      expect(html, contains('background:rgb(14 42 71)'));
      expect(html, contains('alt="El taller"'));
      expect(html, contains('object-position:25% 50%'));
      expect(
        html,
        contains('<div class="cv-veil" style="background:rgb(0 0 0 / 0.4)">'),
      );
      expect(html, contains('Mantención de temporada'));
      expect(
        html,
        contains(
          'class="cl cl-tbtn w-btn filled" '
          'style="--x:80;--y:260;--w:220;--h:52" href="/contacto">Agendar</a>',
        ),
      );

      // A layer of a kind it does not know: Flutter draws the page.
      final unknown = await page(
        canvas([
          text,
          {'id': 'm1', 'type': 'mapa', 'x': 0, 'y': 0},
        ]),
      );
      expect(unknown.$3, isNotNull);

      // A video plays under the photo, YouTube before a file as
      // `VideoBannerPlatform`; its source waits for the page to load.
      final video = await page(
        canvas(
          [text],
          {
            'backgroundYoutubeId': 'dQw4w9WgXcQ',
            'backgroundVideoUrl': 'https://cdn.example/taller.mp4',
          },
        ),
      );
      if (preview != null) {
        File('$preview.video.html').writeAsStringSync(video.$2);
      }
      expect(video.$3, isNull);
      expect(video.$2, contains('<div class="cv-media" aria-hidden="true">'));
      expect(
        video.$2,
        contains('data-vsrc="https://www.youtube.com/embed/dQw4w9WgXcQ?'),
      );
      expect(video.$2, isNot(contains(' src="https://www.youtube.com')));
      expect(video.$2, isNot(contains('taller.mp4')));
      expect(
        video.$2.indexOf('class="cv-media"'),
        lessThan(video.$2.indexOf('alt="El taller"')),
      );
      expect(video.$2, contains('.cv-media video,.cv-media iframe'));
      final file = await page(
        canvas(
          [text],
          {'backgroundVideoUrl': 'https://cdn.example/taller.mp4'},
        ),
      );
      expect(file.$3, isNull);
      expect(
        file.$2,
        contains(
          '<video data-vsrc="https://cdn.example/taller.mp4" muted loop '
          'playsinline preload="none">',
        ),
      );
      // Without a video the page carries no script for it.
      expect(html, isNot(contains('.cv-media video,.cv-media iframe')));
    });

    test('a canvas draws its product layers as the store reads them: a '
        'card, a gallery of the newest or of picks, a photo taken from a '
        'product', () async {
      Map<String, dynamic> row(String id, String name) => {
        ..._product(name: name, sku: id.toUpperCase()),
        'id': id,
        'image_urls': ['https://example.invalid/$id.jpg'],
      };
      Map<String, dynamic> at(Map<String, dynamic> layer) => {
        'x': 0,
        'y': 0,
        'w': 300,
        'h': 400,
        ...layer,
      };
      final response = await _get(
        _FakeReads(
          products: [row('p1', 'Casco'), row('p2', 'Rueda'), row('p3', 'Luz')],
          lists: {
            'newest': ['p3', 'p1', 'p2'],
          },
          editorPages: {
            'campana': {
              'id': 'p9',
              'slug': 'campana',
              'title': 'Campaña',
              'is_published': true,
              'website_blocks': [
                {
                  'id': 'cv',
                  'block_type': 'canvas',
                  'order_index': 0,
                  'is_visible': true,
                  'block_data': {
                    'canvasResponsiveVersion': 2,
                    'blockHeight': 1400.0,
                    'heightMode': 'fixed',
                    'elements': [
                      at({'id': 'c1', 'type': 'product', 'productId': 'p1'}),
                      // Not public or out of stock: the box, empty.
                      at({
                        'id': 'c2',
                        'type': 'product',
                        'productId': 'gone',
                        'x': 320,
                      }),
                      at({
                        'id': 'g1',
                        'type': 'productsGallery',
                        'maxProducts': 2,
                        'columns': 2,
                        'y': 420,
                        'w': 620,
                        'h': 100,
                      }),
                      at({
                        'id': 'g2',
                        'type': 'productsGallery',
                        'mode': 'manual',
                        'productIds': ['p2', 'p1'],
                        'layout': 'carousel',
                        'cardWidth': 500,
                        'x': 0,
                        'y': 840,
                        'w': 900,
                      }),
                      at({
                        'id': 'i1',
                        'type': 'image',
                        'productId': 'p2',
                        'imageUrl': 'https://example.invalid/own.jpg',
                        'x': 640,
                        'w': 200,
                        'h': 200,
                      }),
                    ],
                  },
                },
              ],
            },
          },
        ),
        '/pagina/campana',
      );
      final html = await response.readAsString();
      final preview = Platform.environment['CANVAS_PREVIEW_OUT'];
      if (preview != null) {
        File('$preview.products.html').writeAsStringSync(html);
      }
      expect(response.headers['x-storefront-uncovered'], isNull);
      // A card, two newest in the grid and two picks in the row.
      expect('class="pcard"'.allMatches(html), hasLength(5));
      expect(html, contains('class="cl cl-prod empty"'));
      // The newest, at most the gallery's two: Luz and Casco, not Rueda.
      final grid = html.substring(
        html.indexOf('class="cl-gal-grid"'),
        html.indexOf('class="cl-gal-row"'),
      );
      expect(grid, contains('style="--cols:2"'));
      expect(grid, contains('Luz'));
      expect(grid, contains('Casco'));
      expect(grid, isNot(contains('Rueda')));
      // `CanvasBlock` sizes the gallery by its cards: one row of two 300
      // wide (620 less 20 between them), 400 tall.
      expect(html, contains('--w:620;--h:400'));
      // The row: cards of 380 at most, in the order picked.
      final strip = html.substring(html.indexOf('class="cl-gal-row"'));
      expect(strip, contains('style="--cw:380px"'));
      expect(strip.indexOf('>Rueda'), greaterThan(0));
      expect(strip.indexOf('>Rueda'), lessThan(strip.indexOf('>Casco')));
      // The photo is the product's, not the layer's own.
      expect(html, contains('src="https://example.invalid/p2.jpg"'));
      expect(html, isNot(contains('own.jpg')));
    });

    test('a text or a button of a canvas takes its price from the catalog: '
        'the sum of a pack, the cheapest of a «desde», and nothing when '
        'the catalog cannot say it', () async {
      Map<String, dynamic> row(String id, String name, int price) => {
        ..._product(name: name, sku: id.toUpperCase()),
        'id': id,
        'price': price,
      };
      Map<String, dynamic> at(Map<String, dynamic> layer) => {
        'x': 0,
        'y': 0,
        'w': 300,
        'h': 40,
        ...layer,
      };
      final reads = _FakeReads(
        products: [
          row('frenos', 'Regulación de frenos', 4000),
          row('luz', 'Luz delantera', 10000),
          {...row('trasera', 'Luz trasera', 8000), 'website_price': 6000},
          // Sold out and sold with a dispatch time: the cart takes it, so
          // its price is said.
          {
            ...row('horquilla', 'Horquilla', 511990),
            'stock_quantity': 0,
            'inventory_qty': 0,
            'sold_out_offer': 'on_order',
            'on_order': {'leadDaysMin': 3, 'leadDaysMax': 5, 'maxQuantity': 1},
          },
          // Sold out, nothing more: no price to say.
          {
            ...row('agotada', 'Luz agotada', 3000),
            'stock_quantity': 0,
            'inventory_qty': 0,
          },
        ],
        editorPages: {
          'packs': {
            'id': 'p9',
            'slug': 'packs',
            'title': 'Packs',
            'is_published': true,
            'website_blocks': [
              {
                'id': 'cv',
                'block_type': 'canvas',
                'order_index': 0,
                'is_visible': true,
                'block_data': {
                  'canvasResponsiveVersion': 2,
                  'blockHeight': 600.0,
                  'heightMode': 'fixed',
                  'elements': [
                    at({
                      'id': 't1',
                      'type': 'text',
                      'text': 'Frenos al día: {precio}',
                      'priceProductIds': ['frenos'],
                    }),
                    // A pack: what its products cost together, the price
                    // for the site where a product has one.
                    at({
                      'id': 'b1',
                      'type': 'button',
                      'label': 'Noche segura por {precio}',
                      'link': '/servicios',
                      'priceProductIds': ['frenos', 'luz', 'trasera'],
                      'y': 60,
                    }),
                    // A «desde»: the cheapest of the ones on sale.
                    at({
                      'id': 't2',
                      'type': 'text',
                      'text': 'Luces desde {precio}.',
                      'uppercase': true,
                      'priceProductIds': ['luz', 'agotada', 'trasera'],
                      'priceMode': 'lowest',
                      'y': 120,
                    }),
                    // A pack with a product out of stock has no price to
                    // say: the visitor does not see these words.
                    at({
                      'id': 't3',
                      'type': 'text',
                      'text': 'Pack agotado por {precio}',
                      'priceProductIds': ['luz', 'agotada'],
                      'y': 180,
                    }),
                    at({
                      'id': 'b2',
                      'type': 'button',
                      'label': 'Sin producto {precio}',
                      'link': '/servicios',
                      'y': 240,
                    }),
                    // Words that ask for no price are the words.
                    at({
                      'id': 't4',
                      'type': 'text',
                      'text': 'Escrito a mano: \$9.990',
                      'priceProductIds': ['luz'],
                      'y': 300,
                    }),
                    // Two brakes, each charged on its own.
                    at({
                      'id': 't6',
                      'type': 'text',
                      'text': 'Por separado {precio}',
                      'priceProductIds': ['frenos', 'luz'],
                      'priceQuantities': {'frenos': 2},
                      'y': 420,
                    }),
                    // What is sold with a dispatch time has its price.
                    at({
                      'id': 't5',
                      'type': 'text',
                      'text': 'Horquillas desde {precio}.',
                      'priceProductIds': ['horquilla'],
                      'y': 360,
                    }),
                  ],
                },
              },
            ],
          },
        },
      );
      final response = await _get(reads, '/pagina/packs');
      final html = await response.readAsString();
      expect(response.headers['x-storefront-uncovered'], isNull);
      expect(html, contains(r'Frenos al día: $4.000'));
      expect(html, contains(r'Noche segura por $20.000'));
      expect(html, contains(r'LUCES DESDE $6.000.'));
      expect(html, contains(r'Escrito a mano: $9.990'));
      expect(html, contains(r'Horquillas desde $511.990.'));
      expect(html, contains(r'Por separado $18.000'));
      expect(html, isNot(contains('{precio}')));
      expect(html, isNot(contains('Pack agotado')));
      expect(html, isNot(contains('Sin producto')));
      expect(html, isNot(contains('unpriced')));
    });

    test('a page that does not exist answers 404, an upper-case slug the '
        'lower-case page Flutter reads', () async {
      final reads = _FakeReads(editorPages: {'arriendo': page(blocks)});
      final missing = await _get(reads, '/pagina/otra');
      expect(missing.statusCode, 404);

      final upper = await _get(reads, '/pagina/Arriendo?x=1');
      expect(upper.statusCode, 301);
      expect(upper.headers['location'], '/pagina/arriendo?x=1');
    });

    test(
      'a page without blocks is under construction and not indexed',
      () async {
        final response = await _get(
          _FakeReads(editorPages: {'arriendo': page(const [])}),
          '/pagina/arriendo',
        );
        final html = await response.readAsString();

        expect(response.statusCode, 200);
        expect(html, contains('Esta página está en construcción'));
        expect(html, contains('content="noindex,follow"'));
      },
    );

    test('a products block shows the featured, the newest or a category\'s '
        'products as the store reads them; a category it does not name, '
        'none', () async {
      Map<String, dynamic> row(String id, String name) => {
        ..._product(name: name, sku: id.toUpperCase()),
        'id': id,
      };
      final response = await _get(
        _FakeReads(
          products: [
            row('p1', 'Cadena KMC'),
            row('p2', 'Cassette SLX'),
            row('p3', 'Neumático Rekon'),
            row('p4', 'Pedal Shimano'),
            row('p5', 'Tija Kalloy'),
          ],
          lists: {
            'featured': ['p1'],
            'newest': ['p2', 'p3', 'p1', 'p4', 'p5'],
            'category': ['p3'],
          },
          editorPages: {
            'arriendo': page([
              // The editor's new products block: the featured.
              block('f', 'products', 0, {'title': 'Destacados'}),
              block('n', 'products', 1, {
                'title': 'Lo nuevo',
                'productSource': 'newest',
                // The least the block shows (`_boundedInt`, 4 to 16).
                'maxProducts': 4,
              }),
              block('c', 'products', 2, {
                'title': 'Ruedas',
                'productSource': 'category',
                'categoryId': 'cat-ruedas',
              }),
              block('none', 'products', 3, {
                'title': 'Sin categoría',
                'productSource': 'category',
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      expect(response.headers['x-storefront-uncovered'], isNull);
      final html = await response.readAsString();
      List<String> namesIn(String title) {
        final start = html.indexOf('<h2>$title</h2>');
        final end = html.indexOf('</section>', start);
        return RegExp(
              r'Cadena KMC|Cassette SLX|Neumático Rekon|Pedal Shimano|'
              r'Tija Kalloy',
            )
            .allMatches(html.substring(start, end))
            .map((match) => match[0]!)
            .toSet()
            .toList();
      }

      expect(namesIn('Destacados'), ['Cadena KMC']);
      expect(namesIn('Lo nuevo'), [
        'Cassette SLX',
        'Neumático Rekon',
        'Cadena KMC',
        'Pedal Shimano',
      ]);
      expect(namesIn('Ruedas'), ['Neumático Rekon']);
      expect(namesIn('Sin categoría'), isEmpty);
    });

    test('a category grid without a photo on any card lists the published '
        'categories itself, the first two large', () async {
      final response = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([
              block('g', 'categoryGrid', 0, {
                'title': 'Categorías',
                'titleFormatting': {'textAlign': 'center'},
                'categories': [
                  {'title': 'Sin foto', 'link': '/productos'},
                ],
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      expect(response.headers['x-storefront-uncovered'], isNull);
      final html = await response.readAsString();
      expect(html, contains('>COMPONENTES<'));
      expect(html, contains('>HORQUILLAS<'));
      // Not published, and the author's photo-less card is not shown.
      expect(html, isNot(contains('>INTERNA<')));
      expect(html, isNot(contains('>SIN FOTO<')));
      expect('class="cat lg dark'.allMatches(html), hasLength(2));
      expect(html, contains('text-align:center'));
    });

    test('a products carousel is a row that slides, the author\'s count of '
        'cards a row, with its arrows, its bar and the script that turns '
        'it', () async {
      Map<String, dynamic> row(String id, String name) => {
        ..._product(name: name, sku: id.toUpperCase()),
        'id': id,
      };
      final response = await _get(
        _FakeReads(
          products: [row('p1', 'Cadena KMC'), row('p2', 'Cassette SLX')],
          editorPages: {
            'arriendo': page([
              block('car', 'products', 0, {
                'title': 'Destacados',
                'productSource': 'manual',
                'productIds': ['p1', 'p2'],
                'layout': 'carousel',
                'itemsPerRow': 3,
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      expect(response.headers['x-storefront-uncovered'], isNull);
      final html = await response.readAsString();
      expect(html, contains('<section class="prod-blk lg is-rail" data-pblk>'));
      expect(html, contains('<div class="prod-car" data-pcar style="--n:3">'));
      expect(html, contains('<ul class="prod-row" data-list-id="bloque-'));
      expect(html, contains('aria-label="Productos anteriores"'));
      expect(html, contains('aria-label="Más productos"'));
      // No pause without autoplay, and no shuffle unless asked.
      expect(html, isNot(contains('class="prod-play"')));
      expect(html, isNot(contains('data-keep=')));
      expect(
        html,
        contains(
          '<div class="prod-bar" aria-hidden="true"><span></span></div>',
        ),
      );
      expect(html, contains('document.querySelectorAll("[data-pblk]")'));
      expect(html, isNot(contains('class="prod-grid"')));
      expect(html, isNot(contains('role="tablist"')));
    });

    test('a products block with tabs shows each list in its tab, «Lo más '
        'visto» shuffled per visit from twice what it shows, moving by '
        'itself with a pause; a tab without products is left out', () async {
      Map<String, dynamic> row(String id, String name) => {
        ..._product(name: name, sku: id.toUpperCase()),
        'id': id,
      };
      final response = await _get(
        _FakeReads(
          products: [
            for (var i = 1; i <= 9; i++) row('p$i', 'Producto número $i'),
          ],
          lists: {
            'trending': ['p1', 'p2', 'p3', 'p4', 'p5', 'p6', 'p7', 'p8', 'p9'],
            'newest': ['p9', 'p2'],
            'category': [],
          },
          editorPages: {
            'arriendo': page([
              block('vit', 'products', 0, {
                'title': 'Para tu próxima salida',
                'layout': 'carousel',
                'itemsPerRow': 4,
                'maxProducts': 4,
                'rotate': true,
                'autoplay': true,
                'tabs': [
                  {'id': 'lista-1', 'label': '', 'productSource': 'trending'},
                  {
                    'id': 'lista-2',
                    'label': 'Lo nuevo',
                    'productSource': 'newest',
                  },
                  {
                    'id': 'lista-3',
                    'label': 'Bicicletas',
                    'productSource': 'category',
                    'categoryId': 'cat-bici',
                  },
                ],
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      expect(response.headers['x-storefront-uncovered'], isNull);
      final html = await response.readAsString();
      expect(
        html,
        contains(
          '<section class="prod-blk lg is-rail has-tabs" data-pblk '
          'data-autoplay>',
        ),
      );
      expect(
        html,
        contains(
          '<div class="prod-tabs" role="tablist" '
          'aria-label="Para tu próxima salida">',
        ),
      );
      // Two tabs: the default name of «Lo más visto», then «Lo nuevo»;
      // «Bicicletas» has nothing to show.
      final shown = html.substring(
        html.indexOf('<section class="prod-blk'),
        html.indexOf('</section>', html.indexOf('<section class="prod-blk')),
      );
      expect('role="tab"'.allMatches(shown), hasLength(2));
      expect(
        html,
        contains(
          'aria-selected="true" aria-controls="pb-vit-p0" '
          'tabindex="0">Lo más visto</button>',
        ),
      );
      expect(html, contains('>Lo nuevo</button>'));
      expect(html, isNot(contains('>Bicicletas</button>')));
      expect(
        html,
        contains(
          '<div id="pb-vit-p1" class="prod-pane" role="tabpanel" '
          'aria-labelledby="pb-vit-t1" hidden>',
        ),
      );
      // «Lo más visto» reads twice the four it shows and keeps four.
      final first = html.substring(
        html.indexOf('id="pb-vit-p0"'),
        html.indexOf('id="pb-vit-p1"'),
      );
      expect(
        first,
        contains(
          '<ul class="prod-row" data-list-id="bloque-vit-lista-1" '
          'data-list-name="Lo más visto" data-keep="4">',
        ),
      );
      expect(
        RegExp(r'class="pcard(?: has-alt)?"').allMatches(first),
        hasLength(8),
      );
      expect(first, isNot(contains('Producto número 9')));
      expect(first, contains('(document.currentScript)'));
      expect(html, contains('class="prod-play"'));
      expect(html, contains('aria-label="Pausar el movimiento"'));
    });

    // 2026-12-04: the coworker saw the home's showcase name where a light
    // was bought as its brand; every other card already left it out.
    test(
      'a products card names only a brand a shopper can recognize',
      () async {
        final response = await _get(
          _FakeReads(
            products: [
              {
                ..._product(name: 'Luz delantera LED 1000 lúmenes', sku: 'LZ1'),
                'id': 'z1',
                'brand': 'Genérico',
              },
              {
                ..._product(name: 'Cadena Shimano CN-HG40', sku: 'CD1'),
                'id': 'z2',
                'brand': 'Shimano',
              },
            ],
            editorPages: {
              'vitrina': page([
                block('vit', 'products', 0, {
                  'title': 'Para tu próxima salida',
                  'productSource': 'manual',
                  'productIds': ['z1', 'z2'],
                  'showBrand': true,
                }),
              ]),
            },
          ),
          '/pagina/vitrina',
        );
        final html = await response.readAsString();
        expect(html, contains('<span class="pcard-brand">Shimano</span>'));
        expect(html, contains('<span class="pcard-brand"></span>'));
        expect(html, isNot(contains('Genérico')));
        expect(html, isNot(contains('Marca Genérico')));
      },
    );

    test('a products block of services only is the price list of '
        '/servicios: a row each, its name and its price', () async {
      Map<String, dynamic> row(String id, String name, num price) => {
        ..._product(name: name, sku: id.toUpperCase()),
        'id': id,
        'price': price,
        'product_type': 'service',
        'track_stock': false,
      };
      final response = await _get(
        _FakeReads(
          products: [
            row('s1', 'Regulación de frenos', 4000),
            row('s2', 'Purgado de frenos hidráulicos', 18000),
          ],
          editorPages: {
            'arriendo': page([
              block('srv', 'products', 0, {
                'title': 'Servicios de frenos',
                'productSource': 'manual',
                'productIds': ['s1', 's2'],
                'layout': 'grid',
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      final html = await response.readAsString();
      expect(html, contains('<ul class="prod-rows" data-list-id="bloque-'));
      expect(html, isNot(contains('class="pcard"')));
      expect(html, contains('<span class="prod-rname">Regulación de frenos'));
      expect(html, contains('<span class="prod-rprice">\$ 18.000</span>'));
      expect(
        html.indexOf('Regulación de frenos'),
        lessThan(html.indexOf('Purgado de frenos hidráulicos')),
      );
    });

    test('products, a category grid and the brand strip with a surface of '
        'their own stay in HTML and wear it', () async {
      const surface = {
        'backgroundColor': '#FFEEDD',
        'borderRadius': 14,
        'paddingTop': 20,
      };
      final response = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([
              block('p', 'products', 0, {
                'title': 'Destacados',
                'productSource': 'manual',
                'layout': 'grid',
                'style': surface,
              }),
              block('c', 'categoryGrid', 1, {
                'title': 'Categorías',
                'categories': [
                  {
                    'name': 'Ruedas',
                    'imageUrl': 'https://example.invalid/r.jpg',
                    'link': '/productos',
                  },
                ],
                'style': surface,
              }),
              block('b', 'brandLogos', 2, {
                'title': 'Marcas',
                'brands': [
                  {
                    'name': 'Shimano',
                    'imageUrl': 'https://example.invalid/s.png',
                  },
                ],
                'titleFormatting': {'textColor': 0xFFAB1234},
                'style': surface,
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      expect(response.headers['x-storefront-uncovered'], isNull);
      final html = await response.readAsString();
      expect(
        'background:rgb(255 238 221);border-radius:14px'.allMatches(html),
        hasLength(3),
      );
      expect(html, contains('color:rgb(171 18 52)'));
    });

    test('a carousel slide plays its video behind its content: the file '
        'first, else the YouTube it links; a link to anything else is a '
        'plain slide', () async {
      final response = await _get(
        _FakeReads(
          editorPages: {
            'arriendo': page([
              block('car', 'carousel', 0, {
                'slides': [
                  {
                    'title': 'Archivo',
                    'imageUrl': 'https://example.invalid/poster.jpg',
                    'videoFileUrl': 'https://example.invalid/ruta.mp4',
                    'videoUrl': 'https://youtu.be/BnJCsaH5Ybs',
                  },
                  {
                    'title': 'YouTube',
                    'videoUrl': 'https://youtu.be/BnJCsaH5Ybs?si=x',
                  },
                  {'title': 'Vimeo', 'videoUrl': 'https://vimeo.com/1'},
                ],
              }),
            ]),
          },
        ),
        '/pagina/arriendo',
      );
      expect(response.headers['x-storefront-uncovered'], isNull);
      final html = await response.readAsString();
      // The file wins over the link; its photo stays under it as its poster.
      expect(
        html,
        contains(
          '<video data-vsrc="https://example.invalid/ruta.mp4" muted loop '
          'playsinline preload="none" '
          'poster="https://example.invalid/poster.jpg">',
        ),
      );
      expect(
        html,
        contains(
          'data-vsrc="https://www.youtube.com/embed/BnJCsaH5Ybs?autoplay=1'
          '&amp;mute=1&amp;loop=1&amp;playlist=BnJCsaH5Ybs',
        ),
      );
      expect('car-media'.allMatches(html).length, greaterThanOrEqualTo(2));
      expect(html, isNot(contains('vimeo.com')));
      // Nothing plays before the page has loaded: no source is set yet.
      expect(html, isNot(contains(' src="https://example.invalid/ruta.mp4"')));
    });

    test('a carousel of layered slides: a counter with its bars in each '
        'slide\'s ink, text in design units, a leaning title as a heading, '
        'a button with its glyph, a height that follows the composition and '
        'the page heading no slide says', () async {
      Map<String, dynamic> slide(
        String title, {
        String? tone,
        bool plate = false,
      }) => {
        'title': title,
        'useComposition': true,
        'canvasResponsiveVersion': 2,
        'designWidth': 1440,
        'designHeight': 750,
        'scaleText': true,
        'navTone': ?tone,
        if (plate) 'navPlate': true,
        'responsive': {
          'mobile': {'designWidth': 390, 'navTone': 'dark'},
          'tablet': {'designWidth': 390},
          'version': 2,
        },
        'elements': [
          {
            'id': 't',
            'type': 'text',
            'x': 80,
            'y': 170,
            'w': 400,
            'h': 180,
            'text': 'Bicicletas\npara niños',
            'fontRole': 'heading',
            'fontSize': 86,
            'fontWeight': 'w600',
            'lineHeight': 1.05,
            'letterSpacing': 0.34,
            'uppercase': true,
            'skew': -8,
            'heading': true,
            'color': '#F6F1E3',
          },
          {
            'id': 'b',
            'type': 'button',
            'x': 80,
            'y': 430,
            'w': 260,
            'h': 40,
            'label': 'Agenda por WhatsApp',
            'link': 'https://wa.me/56900000000',
            'style': 'text',
            'inheritTheme': false,
            'bgColor': '#FFFFFF',
            'fontSize': 17,
            'fontWeight': 'w500',
            'underline': true,
            'icon': 'whatsapp',
          },
        ],
      };
      Future<String> draw(Map<String, dynamic> data) async {
        final response = await _get(
          _FakeReads(
            editorPages: {
              'arriendo': page([block('car', 'carousel', 0, data)]),
            },
          ),
          '/pagina/arriendo',
        );
        expect(response.headers['x-storefront-uncovered'], isNull);
        return response.readAsString();
      }

      final html = await draw({
        'blockHeight': 750,
        'scaleHeight': true,
        'indicatorStyle': 'bars',
        'indicatorBottomCompact': 88,
        'showArrows': false,
        'accessibleTitle': 'Tienda y taller de bicicletas',
        'slides': [slide('Niños'), slide('Maxxis', tone: 'dark', plate: true)],
      });
      // As tall as its composition: the saved height and each viewport's
      // design width travel as variables, for one version of the block.
      expect(html, contains('class="blk fill bleed car-fit"'));
      expect(html, contains('--chh:750;--chm:390;--cht:390;--chd:1440'));
      expect(html, isNot(contains('style="height:750px')));
      // Its slides say the height they are designed in: the block is never
      // drawn taller (`--cx*`), and their layers fit its height.
      expect(html, contains('--chd:1440;--cxm:750;--cxt:750;--cxd:750'));
      expect(
        html,
        contains(
          '<div class="cnv-set fit" data-vp="desktop" '
          'style="--dw:1440;--dh:750">',
        ),
      );
      // No slide says what the page is about in words of its own: the
      // carousel does, for a reader that goes by headings.
      expect(
        html,
        contains('<h1 class="sr">Tienda y taller de bicicletas</h1>'),
      );
      expect(html, contains('aria-label="Tienda y taller de bicicletas"'));
      // The counter in the slides' design space, in the first slide's ink
      // (a phone's is dark here), narrow on phone and tablet.
      expect(
        html,
        contains(
          '<div class="car-ctl cm-m cm-t" data-tm="d" data-tt="l" '
          'data-td="l" style="--dwm:390;--dwt:390;--dwd:1440;--dhm:750;'
          '--dht:750;--dhd:750;--cb:88">',
        ),
      );
      expect(
        html,
        contains(
          '<span class="car-cnt" aria-hidden="true"><b>1</b> / 2</span>',
        ),
      );
      expect('class="car-dot"'.allMatches(html).length, 2);
      expect(html, isNot(contains('class="car-dots"')));
      expect(html, isNot(contains('class="car-arrow')));
      // Each slide carries its own, for the script to hand over on show.
      expect(html, contains('data-tm="dp" data-tt="dp" data-td="dp"'));
      // The title: a heading under the page's, sized in design units like
      // its box, leaning from the foot of its first letter.
      expect(
        html,
        contains('<h2 style="font:400 calc(86 * var(--s))/1.05 var(--head);'),
      );
      expect(html, contains('letter-spacing:calc(0.34 * var(--s))'));
      expect(html, contains('transform:skewX(-8deg);transform-origin:0 100%'));
      // A space before each break, so a screen reader names two words
      // (R-42, 2026-12-09); on screen the break alone shows.
      expect(html, contains('BICICLETAS <br/>PARA NIÑOS'));
      // A link-like button: its glyph before the words, underlined.
      expect(html, contains('class="cl cl-btn text ico ul"'));
      expect(html, contains('font-weight:500'));
      expect(html, contains('class="cl-ico"'));
      expect(html, contains('M12.04 2C6.58'));

      // Without the options: the dots, the saved height, text in pixels.
      final plain = await draw({
        'blockHeight': 750,
        'slides': [
          slide('Niños')..remove('scaleText'),
          slide('Maxxis')..remove('scaleText'),
        ],
      });
      expect(plain, contains('height:750px'));
      expect(plain, isNot(contains('bleed car-fit')));
      expect(plain, contains('class="car-dots"'));
      expect(plain, isNot(contains('class="car-ctl')));
      expect(plain, isNot(contains('<h1')));
      expect(plain, contains('<h2 style="font:400 86px/90px var(--head);'));
      expect(plain, contains('letter-spacing:0.34px'));
    });

    test('a carousel made shorter shows its whole composition: the layers '
        'of a slide that says its design height fit the carousel\'s height, '
        'its ground keeps covering, and a canvas block\'s never do', () async {
      Map<String, dynamic> image(
        String id,
        num x,
        num y,
        num w,
        num h, {
        String fit = 'cover',
      }) => {
        'id': id,
        'type': 'image',
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'fit': fit,
        'imageUrl': 'https://example.invalid/$id.webp',
      };
      final layers = [
        // The ground: as tall as the design, across it and beside it.
        image('fondo', 0, 0, 1440, 780),
        image('fondo-izq', -560, 0, 560, 780),
        image('fondo-der', 1440, 0, 560, 780),
        // Not a ground: a picture shown whole, a band that is not as tall
        // as the design, and a shape across part of it.
        image('bici', 694, 31, 707, 707, fit: 'contain'),
        image('recorte', 0, -40, 1440, 830, fit: 'contain'),
        image('franja', 0, 0, 1440, 300),
        {'id': 'linea', 'type': 'shape', 'x': 806, 'y': 150, 'w': 554, 'h': 1},
        // A shape under everything is one.
        {'id': 'piso', 'type': 'shape', 'x': 0, 'y': 0, 'w': 1440, 'h': 750},
      ];
      Map<String, dynamic> slide({num? designHeight}) => {
        'title': 'Niños',
        'useComposition': true,
        'canvasResponsiveVersion': 2,
        'designWidth': 1440,
        'designHeight': ?designHeight,
        'elements': layers,
      };
      Future<String> draw(List<Map<String, dynamic>> blocks) async {
        final response = await _get(
          _FakeReads(editorPages: {'arriendo': page(blocks)}),
          '/pagina/arriendo',
        );
        expect(response.headers['x-storefront-uncovered'], isNull);
        return response.readAsString();
      }

      final html = await draw([
        block('car', 'carousel', 0, {
          'blockHeight': 560,
          'scaleHeight': true,
          'slides': [slide(designHeight: 750)],
        }),
      ]);
      // The saved height is under the design's: the carousel is that tall
      // and the set of layers fits it.
      expect(html, contains('--chh:560;'));
      expect(html, contains('--cxm:750;--cxt:750;--cxd:750'));
      expect(
        html,
        contains(
          '<div class="cnv-set fit" data-vp="mobile tablet desktop" '
          'style="--dw:1440;--dh:750">',
        ),
      );
      String layer(String id) => RegExp(
        '<(?:img|div)[^>]*class="(cl[^"]*)"[^>]*$id\\.webp',
      ).firstMatch(html)![1]!;
      expect(layer('fondo'), 'cl cl-g cl-img');
      expect(layer('fondo-izq'), 'cl cl-g cl-img');
      expect(layer('fondo-der'), 'cl cl-g cl-img');
      expect(layer('bici'), 'cl cl-img');
      expect(layer('recorte'), 'cl cl-img');
      expect(layer('franja'), 'cl cl-img');
      expect('class="cl cl-g cl-shape'.allMatches(html).length, 1);
      // A slide that never said its design height keeps going by the
      // width alone, as it always did: nothing to fit it in.
      final unsaid = await draw([
        block('car', 'carousel', 0, {
          'blockHeight': 560,
          'scaleHeight': true,
          'slides': [slide()],
        }),
      ]);
      expect(unsaid, contains('class="blk fill bleed car-fit"'));
      expect(unsaid, isNot(contains('--cxd:')));
      expect(unsaid, isNot(contains('class="cnv-set fit"')));
      expect(unsaid, isNot(contains('cl-g')));
      expect(unsaid, contains('<div class="cnv-set" data-vp='));

      // A canvas block's height is its design's own: its layers never fit.
      final canvas = await draw([
        block('cv', 'canvas', 0, {
          'blockHeight': 440,
          'designWidth': 1120,
          'elements': layers,
        }),
      ]);
      expect(canvas, contains('class="cnv-set"'));
      expect(canvas, isNot(contains('class="cnv-set fit"')));
      expect(canvas, isNot(contains('cl-g')));
    });

    test('the reviews heading reads on what is behind it, and a video '
        'banner with a surface of its own stays in HTML', () async {
      Future<(Response, String)> draw(Map<String, dynamic> data) async {
        final response = await _get(
          _FakeReads(
            editorPages: {
              'arriendo': page([block('r', data['type'] as String, 0, data)]),
            },
          ),
          '/pagina/arriendo',
        );
        return (response, await response.readAsString());
      }

      // The block's own dark color: painted, and the heading and the count
      // take the theme's background as their ink (`_inkFor`).
      final (_, dark) = await draw({
        'type': 'googleReviews',
        'title': 'Reseñas',
        'backgroundColor': '#111111',
        'titleFormatting': {'fontSize': 40},
      });
      expect(
        dark,
        contains(
          '<section class="rv" style="background:rgb(17 17 17);'
          '--rv-ink:rgb(255 255 255);--rv-mut:rgb(255 255 255)">',
        ),
      );
      expect(dark, contains('font-size:40px'));

      // A surface that takes the background over but paints no color: the
      // page shows through and the ink stays the theme's — not white on
      // white, as the Flutter canvas drew it before 2026-10-07.
      final (_, clear) = await draw({
        'type': 'googleReviews',
        'title': 'Reseñas',
        'backgroundColor': '#111111',
        'surfaceStyle': {'backgroundType': 'transparent', 'borderRadius': 14},
      });
      expect(clear, contains('<section class="rv">'));
      expect(clear, isNot(contains('--rv-ink:')));

      // «Sólido» with no color chosen is still the block's own (2026-12-10).
      final (_, unset) = await draw({
        'type': 'googleReviews',
        'title': 'Reseñas',
        'backgroundColor': '#111111',
        'surfaceStyle': {'backgroundType': 'solid', 'borderRadius': 14},
      });
      expect(
        unset,
        contains('<section class="rv" style="background:rgb(17 17 17);'),
      );

      final (banner, framed) = await draw({
        'type': 'videoBanner',
        'title': 'Vive la Aventura',
        'style': {'borderRadius': 10, 'paddingTop': 40},
      });
      expect(banner.headers['x-storefront-uncovered'], isNull);
      expect(framed, contains('border-radius:10px'));
    });

    test('every text the editor offers «Formato» for is drawn with it, or '
        'its block is left to Flutter', () async {
      const ink = 0xFFAB1234;
      final drawnInk = WebsiteRgba.fromArgb(ink).css;
      final silent = <String>[];
      for (final definition in websiteBaseBlockDefinitions.values) {
        for (final field in definition.fields) {
          final targets = [
            if (field.supportsFormatting) (field, null),
            for (final item in field.itemFields)
              if (item.supportsFormatting) (item, field),
          ];
          for (final (text, list) in targets) {
            final data =
                jsonDecode(jsonEncode(definition.defaultData))
                    as Map<String, dynamic>;
            final formatted = {
              text.key: 'Texto ${text.key}',
              text.resolvedFormattingKey: {'textColor': ink},
            };
            // What some texts need to be drawn at all: a photo over its
            // caption, the gallery as a ribbon, the plan that stands out.
            switch ((definition.type, text.key)) {
              case (WebsiteBlockType.services, 'caption' || 'captionDetail'):
                data['imageUrl'] = 'https://example.invalid/taller.webp';
              case (
                WebsiteBlockType.gallery,
                'subtitle' || 'buttonText' || 'note',
              ):
                data['layout'] = 'ribbon';
                data['buttonLink'] = 'https://example.invalid/instagram';
              case (WebsiteBlockType.pricing, 'badge'):
                formatted['highlighted'] = true;
              case _:
            }
            if (list == null) {
              data.addAll(formatted);
            } else {
              final items = data[list.key] is List && data[list.key].isNotEmpty
                  ? List<Object?>.from(data[list.key] as List)
                  : <Object?>[<String, dynamic>{}];
              items[0] = {...?(items[0] as Map?)?.cast(), ...formatted};
              data[list.key] = items;
            }
            final response = await _get(
              _FakeReads(
                // A store with all its data, which the contact block names.
                shell: {
                  ..._shell(),
                  'settings': {
                    ...(_shell()['settings'] as Map<String, dynamic>),
                    'contact_email': 'hola@taller.example',
                    'contact_phone': '+56 9 1111 2222',
                    'whatsapp': '+56 9 1111 2222',
                    'instagram': 'taller.norte',
                  },
                },
                editorPages: {
                  'arriendo': page([block('x', definition.type.name, 0, data)]),
                },
              ),
              '/pagina/arriendo',
            );
            final html = await response.readAsString();
            final left =
                response.headers['x-storefront-uncovered'] != null ||
                response.headers['x-storefront-fallback'] != null;
            if (!left && !html.contains(drawnInk)) {
              silent.add(
                '${definition.type.name}.'
                '${list == null ? '' : '${list.key}[0].'}${text.key}',
              );
            }
          }
        }
      }
      expect(silent, isEmpty);
    });
  });

  test('every stylesheet closes what it opens', () {
    // A stray «}» at the end of the shared stylesheet swallowed the first
    // rule of the next one (2026-10-05): the page theme never applied.
    void balanced(String name, String css) {
      var depth = 0;
      for (final char
          in css.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '').split('')) {
        if (char == '{') depth++;
        if (char == '}') depth--;
        expect(depth, greaterThanOrEqualTo(0), reason: '$name closes early');
      }
      expect(depth, 0, reason: '$name leaves a rule open');
    }

    balanced(
      'storefrontCss',
      storefrontCss(
        primary: '#123f68',
        accent: '#ff6f00',
        headingFont: 'Oswald',
        bodyFont: 'Barlow',
      ),
    );
    balanced('policyPageCss', policyPageCss);
    balanced('homePageCss', homePageCss(WebsiteThemeRoles.resolve((_) => '')));
    balanced(
      'catalogPriceListCss',
      catalogPriceListCss(WebsiteThemeRoles.resolve((_) => '')),
    );
    balanced(
      'editorPageEmptyCss',
      editorPageEmptyCss(WebsiteThemeRoles.resolve((_) => '')),
    );
  });

  group('quote', () {
    final soldOut = {
      ..._product(name: 'Neumático Maxxis Rekon 29 x 2.40', sku: 'MX-REKON'),
      'id': '6f1d2a3e-0000-4000-8000-0000000000a1',
      'price': 45000,
      'tax_rate': 19,
      'stock_quantity': 0,
      'inventory_qty': 0,
    };
    final service = {
      ..._product(name: 'Mantención', sku: 'SV-1'),
      'id': '6f1d2a3e-0000-4000-8000-0000000000a2',
      'price': 20000,
      'product_type': 'service',
    };

    test(
      'the page is the frame, never indexed; it reaches the quote commands',
      () async {
        final response = await _get(_FakeReads(), '/cotizacion');
        final html = await response.readAsString();

        expect(response.statusCode, 200);
        expect(html, contains('<meta name="robots" content="noindex,follow"'));
        expect(html, contains('data-lines-url="/cotizacion/lineas"'));
        expect(html, contains('request_public_customer_quote_v1'));
        expect(html, contains('Tu cotización está vacía'));
        // The shop can answer that there is none (20261230050000).
        expect(html, contains("q.closedAs === 'unavailable'"));
        expect(html, contains('Por ahora no lo tenemos'));
        // The link to a sent quote travels in the fragment, never to the server.
        expect(html, contains("location.hash.replace(/^#/, '')"));
      },
    );

    test('sending asks for the account and offers the notices: email, WhatsApp '
        'or both, never contact fields (owner, 2026-11-02)', () async {
      final html = await (await _get(
        _FakeReads(),
        '/cotizacion',
      )).readAsString();

      expect(html, contains('data-qt-signin'));
      expect(html, contains('Entrar o crear cuenta'));
      expect(html, contains('data-login-url="/cuenta/login"'));
      expect(html, contains('data-account-url="/cuenta/cotizaciones"'));
      expect(html, contains('name="notify_email"'));
      expect(html, contains('name="notify_whatsapp"'));
      expect(html, contains('¿Por dónde te avisamos?'));
      for (final field in ['name="name"', 'name="phone"', 'name="email"']) {
        expect(html, isNot(contains(field)), reason: field);
      }
      // The session is the store's, and the quote opens from «Mi cuenta».
      expect(html, contains('window.vinabikeSession'));
      expect(html, contains('open_my_customer_quote_v1'));
      expect(html, contains('update_public_customer_quote_notify_v1'));
    });

    test('accepting is the checkout of the offer: delivery, payment and the '
        'order page, with the access saved where /pedido reads it '
        '(20261103010000)', () async {
      final html = await (await _get(
        _FakeReads(),
        '/cotizacion',
      )).readAsString();

      expect(html, contains('accept_public_customer_quote_v1'));
      expect(html, contains('quote_public_online_shipping'));
      expect(html, contains('get_public_checkout_capabilities'));
      expect(html, contains('mercadopago-create-preference'));
      expect(html, contains('open_public_customer_quote_order_v1'));
      expect(html, contains('data-order-url="/pedido/"'));
      expect(html, contains('Aceptar y pagar'));
      // The checkout's records come first: the order page reads the access
      // the acceptance saves.
      final records = html.indexOf('window.vinabikeCheckoutRecords =');
      final quote = html.indexOf('accept_public_customer_quote_v1');
      expect(records, greaterThan(-1));
      expect(records, lessThan(quote));
    });

    // The quote page's «Descargar PDF» (20261103050000): the server draws
    // the offer with the link, the same document as the ERP's.
    const link = 'qt_0123456789abcdefghijklmnopqrstuvwxyzABCDEF';
    Map<String, Object?> sentQuote({Object? offer = const {}}) => {
      'quote': {
        'number': 'COT-26-00012',
        'status': 'offered',
        'customerName': 'Pía Contreras',
        'expiresAt': '2026-11-10T03:00:00+00:00',
      },
      'storefront': {
        'schemaVersion': 1,
        'displayName': 'Viñabike',
        'tagline':
            'Repuestos, accesorios y taller de bicicletas en Viña del Mar.',
        'supportEmail': 'contacto@example.invalid',
        'storeUrl': 'https://vinabike.cl',
      },
      'offer': offer == null
          ? null
          : {
              'number': 1,
              'status': 'sent',
              'sentAt': '2026-11-03T15:00:00+00:00',
              'validUntil': '2026-11-10T03:00:00+00:00',
              'subtotal': 50420,
              'taxAmount': 9580,
              'total': 60000,
              'lines': [
                {
                  'name': 'Cámara 29 válvula presta',
                  'quantityRequested': 2,
                  'quantity': 2,
                  'availability': 'in_stock',
                  'unitPrice': 6000,
                  'lineTotal': 12000,
                },
                {
                  'name': 'Neumático Maxxis Rekon 29 x 2.40',
                  'quantityRequested': 1,
                  'quantity': 1,
                  'availability': 'on_order',
                  'unitPrice': 48000,
                  'lineTotal': 48000,
                  'leadDaysMin': 3,
                  'leadDaysMax': 5,
                },
              ],
            },
      'actions': {'accept': true},
    };

    test('the page asks for the offer PDF where the server draws it', () async {
      final html = await (await _get(
        _FakeReads(),
        '/cotizacion',
      )).readAsString();

      expect(html, contains('data-pdf-url="/cotizacion/oferta.pdf"'));
      expect(html, contains('data-act="pdf"'));
      expect(html, contains('Descargar PDF'));
    });

    test('the offer PDF is drawn from the link, sent in the body', () async {
      final reads = _FakeReads(quotes: {link: sentQuote()});
      final response = await _get(
        reads,
        '/cotizacion/oferta.pdf',
        method: 'POST',
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'access_token': link}),
      );
      final bytes = await response.read().expand((chunk) => chunk).toList();

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'application/pdf');
      expect(
        response.headers['content-disposition'],
        'attachment; filename="cotizacion_COT-26-00012.pdf"',
      );
      expect(response.headers['cache-control'], 'no-store');
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(5000));
      expect(reads.requested, ['quote']);
    });

    test('without a sent offer, a link or a POST there is no PDF', () async {
      final reads = _FakeReads(quotes: {link: sentQuote(offer: null)});
      Future<int> post(Object body) async => (await _get(
        reads,
        '/cotizacion/oferta.pdf',
        method: 'POST',
        body: jsonEncode(body),
      )).statusCode;

      expect(await post({'access_token': link}), 404);
      expect(await post({'access_token': '${link}x'}), 404);
      expect(await post({'access_token': 'short'}), 400);
      expect(await post(['not', 'a', 'request']), 400);
      expect((await _get(reads, '/cotizacion/oferta.pdf')).statusCode, 405);
    });

    test('a sold-out product stays in the quote with its stock and how it is '
        'offered beyond it; a service leaves', () async {
      final quoted = {
        ...soldOut,
        'id': '6f1d2a3e-0000-4000-8000-0000000000a3',
        'sold_out_offer': 'quote',
      };
      final ordered = {
        ...soldOut,
        'id': '6f1d2a3e-0000-4000-8000-0000000000a4',
        'sold_out_offer': 'on_order',
        'on_order': {'leadDaysMin': 3, 'leadDaysMax': 5},
      };
      final l = [
        '${soldOut['id']}:3',
        '${quoted['id']}:1',
        '${ordered['id']}:2',
        '${service['id']}:1',
      ].join(',');
      final response = await _get(
        _FakeReads(products: [soldOut, quoted, ordered, service]),
        '/cotizacion/lineas?l=${Uri.encodeQueryComponent(l)}',
      );
      expect(response.statusCode, 200);
      expect(response.headers['cache-control'], 'no-store');
      final body =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      final lines = (body['lines'] as List).cast<Map<String, dynamic>>();

      expect(lines, hasLength(3));
      expect(lines.first['id'], soldOut['id']);
      expect(lines.first['q'], 3);
      expect(lines.first['stock'], 0);
      expect(lines.first['price'], 45000);
      // The page marks it «ya no lo cotizamos» and does not send it.
      expect(lines.first['offer'], 'none');
      expect(lines[1]['offer'], 'quote');
      expect(lines[2]['offer'], 'on_order');
      expect(lines[2]['lead'], {'leadDaysMin': 3, 'leadDaysMax': 5});
      expect(lines.first.containsKey('lead'), isFalse);
      expect(body['gone'], [service['id']]);
    });
  });

  group('cart', () {
    const gone = '6f1d2a3e-0000-4000-8000-00000000dead';
    final fork = {
      ..._product(),
      'tax_rate': 19,
      'stock_quantity': 2,
      'inventory_qty': 2,
    };
    final cassette = {
      ..._product(name: 'Cassette Eclipse 8v', sku: 'C8'),
      'id': '6f1d2a3e-0000-4000-8000-000000000008',
      'price': 35000,
      'tax_rate': 19,
    };

    Future<Map<String, dynamic>> lines(
      String l, {
      List<Object?>? products,
      Map<String, List<String>> fits = const {},
    }) async {
      final response = await _get(
        _FakeReads(products: products ?? [fork, cassette], fits: fits),
        '/carrito/lineas?l=${Uri.encodeQueryComponent(l)}',
      );
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('application/json'));
      expect(response.headers['cache-control'], 'no-store');
      return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    }

    test(
      'the page is the frame, never indexed; its script asks for the lines',
      () async {
        final response = await _get(_FakeReads(), '/carrito');
        final html = await _withSharedFiles(await response.readAsString());

        expect(response.statusCode, 200);
        expect(html, contains('<meta name="robots" content="noindex,follow"'));
        expect(
          html,
          contains('href="https://vinabike.cl/carrito" rel="canonical"'),
        );
        expect(html, contains('data-lines-url="/carrito/lineas"'));
        expect(html, contains('Tu carrito está vacío'));
        // The cart's script runs after the page script that owns the document.
        expect(
          html.indexOf('window.vinabikeCart = {'),
          lessThan(html.indexOf('var cart = window.vinabikeCart;')),
        );
      },
    );

    test(
      'a saved line is kept to the stock, a missing product leaves',
      () async {
        final data = await lines('${fork['id']}:5,$gone:1,${cassette['id']}:1');

        expect(data['lines'], [
          {'id': fork['id'], 'q': 2, 'limit': 2},
          {'id': cassette['id'], 'q': 1, 'limit': 2},
        ]);
        expect(data['gone'], [gone]);
        expect(data['adjusted'], 2);
        expect(data['units'], 3);
        expect(data['unitsText'], '3 unidades en revisión');
        expect(data['payable'], isTrue);
        final items = data['items'] as String;
        // As the catalog writes it (2026-10-24).
        expect(items, contains('>Horquilla Suntour 29 Auron 35</a>'));
        expect(
          items,
          contains('data-act="inc" aria-label="Agregar una unidad" disabled'),
        );
        expect(items, isNot(contains('Stock insuficiente')));
        final summary = data['summary'] as String;
        // 2 × 550.000 + 35.000, IVA included, by line.
        expect(summary, contains('<b>\$ 1.135.000</b>'));
        expect(summary, contains('IVA incluido (19%)'));
        expect(summary, contains('href="/checkout"'));
      },
    );

    test(
      'without a tax rate the cart shows the gross and blocks payment',
      () async {
        final data = await lines(
          '${cassette['id']}:1',
          products: [
            {...cassette}..remove('tax_rate'),
          ],
        );
        final summary = data['summary'] as String;

        expect(data['payable'], isFalse);
        expect(summary, contains('Total productos'));
        expect(
          summary,
          contains('<button class="cs-pay" type="button" disabled>'),
        );
        expect(summary, isNot(contains('href="/checkout"')));
      },
    );

    test('«Te puede faltar» offers what fits, not what the cart has, '
        'and never the lines it reads for the checkout', () async {
      final tyre = {
        ..._product(name: 'Neumático Kenda 29 x 2.10', sku: 'K29'),
        'id': '6f1d2a3e-0000-4000-8000-000000000029',
        'price': 18990,
        'tax_rate': 19,
      };
      final tube = {
        ..._product(name: 'Cámara Kenda 29 x 1.9-2.3', sku: 'CK29'),
        'id': '6f1d2a3e-0000-4000-8000-000000000129',
        'price': 4990,
        'tax_rate': 19,
        'stock_quantity': 7,
        'inventory_qty': 7,
      };
      final fits = {
        tyre['id'] as String: [tube['id'] as String, cassette['id'] as String],
      };
      final data = await lines(
        '${tyre['id']}:1,${cassette['id']}:1',
        products: [tyre, tube, cassette],
        fits: fits,
      );
      final more = data['more'] as String;

      expect(more, contains('Te puede faltar'));
      expect(more, contains('Cámaras que calzan con tu neumático'));
      expect(more, contains('data-sid="${tube['id']}" data-max="7"'));
      expect(more, contains('>Cámara Kenda 29 x 1.9-2.3</a>'));
      expect(more, contains('<b class="cm-price">\$ 4.990</b>'));
      expect(more, contains('data-act="suggest"'));
      // Already in the cart: not offered again.
      expect(more, isNot(contains('data-sid="${cassette['id']}"')));

      final none = await lines('${cassette['id']}:1');
      expect(none['more'], '');

      final checkout = await _get(
        _FakeReads(products: [tyre, tube], fits: fits),
        '/checkout/lineas?l=${tyre['id']}:1',
      );
      final read = await checkout.readAsString();
      expect(read, isNot(contains('Te puede faltar')));
    });

    test(
      'every page names the brand\'s icons; /favicon.ico goes to one',
      () async {
        final html = await (await _get(
          _FakeReads(),
          '/carrito',
        )).readAsString();
        expect(
          html,
          contains(
            '<link rel="icon" type="image/png" sizes="192x192" '
            'href="/icons/Icon-192.png"',
          ),
        );
        // The tab takes the 32 px file: without it Chrome picked the 16 px
        // one and stretched it on a Retina screen (2026-11-13).
        for (final size in const [32, 48, 64]) {
          expect(
            html,
            contains(
              '<link rel="icon" type="image/png" sizes="${size}x$size" '
              'href="/favicon-$size.png"',
            ),
          );
        }
        expect(
          html.indexOf('href="/favicon-32.png"'),
          lessThan(html.indexOf('href="/favicon.png"')),
        );
        expect(
          html,
          contains('href="/icons/Icon-192.png" rel="apple-touch-icon"'),
        );
        final icon = await _get(_FakeReads(), '/favicon.ico');
        expect(icon.statusCode, 301);
        expect(icon.headers['location'], '/icons/Icon-192.png');
      },
    );

    test('saved lines are read as Flutter reads them', () {
      expect(parseSavedCartLines('a:2,b:x,a:5,c:0,,d:1:2,e:3'), [
        (id: 'a', quantity: 5),
        (id: 'e', quantity: 3),
      ]);
    });
  });

  group('checkout', () {
    final cassette = {
      ..._product(name: 'Cassette Eclipse 8v', sku: 'C8'),
      'id': '6f1d2a3e-0000-4000-8000-000000000008',
      'price': 35000,
      'tax_rate': 19,
    };
    const both = {
      'schemaVersion': 1,
      'methods': [
        {'code': 'mercadopago', 'available': true, 'reasonCode': 'available'},
        {'code': 'transfer', 'available': true, 'reasonCode': 'available'},
      ],
    };

    test(
      'checkout explains stock before payment using the editor text',
      () async {
        final response = await _get(
          _FakeReads(
            payments: {
              ...both,
              'transferNotice': 'Le avisaremos al confirmar el stock.',
            },
          ),
          '/checkout',
        );
        final html = await response.readAsString();
        expect(html, contains('Le avisaremos al confirmar el stock.'));
        expect(html, isNot(contains('Recibirás los datos')));
      },
    );

    test('the form is the same for everyone, never indexed, with the store\'s '
        'payment methods and pickup point', () async {
      final response = await _get(_FakeReads(payments: both), '/checkout');
      final html = await _withSharedFiles(await response.readAsString());

      expect(response.statusCode, 200);
      expect(html, contains('<meta name="robots" content="noindex,follow"'));
      expect(
        html,
        contains('href="https://vinabike.cl/checkout" rel="canonical"'),
      );
      expect(html, contains('data-lines-url="/checkout/lineas"'));
      expect(html, contains('data-sb-url="https://example.invalid"'));
      expect(html, contains('data-sb-key="test"'));
      expect(
        html,
        contains(
          'data-pickup-address="Retiro en tienda: Alvarez 32, Viña del Mar"',
        ),
      );
      expect(html, contains('name="payment" value="mercadopago" checked'));
      expect(html, contains('name="payment" value="transfer"'));
      expect(html, contains('RECOMENDADO'));
      expect(html, contains('Retiro en Viñabike'));
      // Records, then the page, both after the script that owns the cart.
      final owner = html.indexOf('window.vinabikeCart = {');
      final records = html.indexOf('window.vinabikeCheckoutRecords = function');
      final page = html.indexOf('var R = window.vinabikeCheckoutRecords(');
      expect(owner, greaterThan(0));
      expect(records, greaterThan(owner));
      expect(page, greaterThan(records));
    });

    test('the hidden copy asks the hidden lines', () async {
      final response = await _get(
        _FakeReads(payments: both),
        '/_html/checkout',
      );
      expect(
        await response.readAsString(),
        contains('data-lines-url="/_html/checkout/lineas"'),
      );
    });

    test(
      'without the payment methods the form says so instead of guessing',
      () async {
        final response = await _get(_FakeReads(), '/checkout');
        final html = await response.readAsString();
        expect(
          html,
          contains('No pudimos verificar los medios de pago disponibles.'),
        );
        expect(html, isNot(contains('name="payment"')));
      },
    );

    test('the lines carry what the order states of each one', () async {
      final response = await _get(
        _FakeReads(products: [cassette]),
        '/checkout/lineas?l=${cassette['id']}:2',
      );
      expect(response.headers['cache-control'], 'no-store');
      final data =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;

      expect(data['valid'], isTrue);
      expect(data['gross'], 70000);
      expect(data['net'], 58824);
      expect(data['tax'], 11176);
      expect(data['items'], [
        {
          'product_id': cassette['id'],
          'product_name': 'Cassette Eclipse 8v',
          'product_sku': 'C8',
          'quantity': 2,
          'unit_price': 35000.0,
          'subtotal': 70000.0,
        },
      ]);
      expect(data['rows'], contains('Cantidad: 2'));
      expect(data['rows'], contains('\$ 70.000'));
    });

    // What the supplier brings (20261120210000, owner: «vende lo a pedido
    // con plazo y compra directa»): the line keeps up to what one purchase
    // may take, says only its dispatch time, and the checkout adds that time
    // to the delivery estimate and says it before paying.
    test(
      'a sold-out product the supplier brings is bought with its dispatch time',
      () async {
        final brought = {
          ..._product(name: 'Cadena SRAM 12v', sku: 'S12'),
          'id': '6f1d2a3e-0000-4000-8000-0000000000b1',
          'price': 30990,
          'tax_rate': 19,
          'stock_quantity': 0,
          'inventory_qty': 0,
          'sold_out_offer': 'on_order',
          'on_order': {'leadDaysMin': 3, 'leadDaysMax': 5, 'maxQuantity': 3},
        };
        Future<Map<String, dynamic>> lines(
          String l, {
          required List<Object?> products,
        }) async {
          final response = await _get(
            _FakeReads(products: products),
            '/carrito/lineas?l=${Uri.encodeQueryComponent(l)}',
          );
          return jsonDecode(await response.readAsString())
              as Map<String, dynamic>;
        }

        final cart = await lines('${brought['id']}:5', products: [brought]);
        final kept = (cart['lines'] as List).cast<Map>().single;
        expect(kept['q'], 3);
        expect(kept['limit'], 3);
        expect(cart['adjusted'], 1);
        expect(cart['items'], contains('Despacho en 3 a 5 días hábiles'));
        expect(cart['items'], isNot(contains('pedido')));
        expect(cart['items'], isNot(contains('Stock insuficiente')));

        final response = await _get(
          _FakeReads(products: [brought, cassette]),
          '/checkout/lineas?l=${brought['id']}:2,${cassette['id']}:1',
        );
        final data =
            jsonDecode(await response.readAsString()) as Map<String, dynamic>;
        expect(data['outOfStock'], isFalse);
        expect((data['lead'] as Map)['min'], 3);
        expect((data['lead'] as Map)['max'], 5);
        expect(
          (data['lead'] as Map)['text'],
          contains('despacho en 3 a 5 días hábiles'),
        );
        expect(data['lead'].toString(), isNot(contains('a pedido')));
        expect(data['rows'], contains('Despacho en 3 a 5 días hábiles'));

        // Everything on the shelf: no dispatch time to add.
        final shelf = await _get(
          _FakeReads(products: [cassette]),
          '/checkout/lineas?l=${cassette['id']}:1',
        );
        final plain =
            jsonDecode(await shelf.readAsString()) as Map<String, dynamic>;
        expect(plain['lead'], isNull);

        // A read without how many cannot be bought that way: the line leaves.
        final unsized = await lines(
          '${brought['id']}:1',
          products: [
            {
              ...brought,
              'on_order': {'leadDaysMin': 3, 'leadDaysMax': 5},
            },
          ],
        );
        expect(unsized['lines'], isEmpty);
        expect(unsized['gone'], [brought['id']]);
      },
    );

    test(
      'without a tax rate the order is blocked, the gross still known',
      () async {
        final response = await _get(
          _FakeReads(
            products: [
              {...cassette}..remove('tax_rate'),
            ],
          ),
          '/checkout/lineas?l=${cassette['id']}:1',
        );
        final data =
            jsonDecode(await response.readAsString()) as Map<String, dynamic>;
        expect(data['valid'], isFalse);
        expect(data['gross'], isNull);
        expect(data['knownGross'], 35000);
        expect(data['block'], isNotEmpty);
      },
    );
  });

  group('order page', () {
    const order = '0d000000-0000-4000-8000-000000000021';
    final token = 'od-test-token-${'x' * 40}';
    Map<String, Object?> envelope({String id = order}) => {
      'order': {
        'id': id,
        'number': 'WEB-26-00021',
        'status': 'confirmed',
        'paymentStatus': 'pending',
        'paymentMethod': 'transfer',
        'deliveryType': 'pickup',
        'createdAt': '2026-10-06T08:30:00.123456+00:00',
        'updatedAt': '2026-10-06T08:31:00+00:00',
        'subtotal': 74790,
        'taxAmount': 14210,
        'shippingCost': 0,
        'discountAmount': 0,
        'total': 89000,
      },
      'items': [
        {
          'name': 'Cassette Eclipse 8v',
          'sku': 'C8',
          'quantity': 1,
          'unitPrice': 89000,
          'subtotal': 89000,
          'taxRate': 19,
        },
      ],
      'storefront': {'schemaVersion': 1, 'displayName': 'Viñabike'},
    };
    Map<String, dynamic> transferShell() {
      final shell = _shell();
      (shell['settings'] as Map<String, String>).addAll(<String, String>{
        'payment_transfer_bank_name': 'Banco de Chile',
        'payment_transfer_account_type': 'Cuenta corriente',
        'payment_transfer_account_number': '81522258',
        'payment_transfer_account_holder': 'NEWEN SpA',
        'payment_transfer_rut': '77.541.999-7',
        'payment_transfer_contact_email': 'contacto@vinabike.cl',
      });
      return shell;
    }

    test('the frame is the same for everyone, never indexed, with the '
        'store\'s transfer details', () async {
      final response = await _get(
        _FakeReads(shell: transferShell()),
        '/pedido/$order',
      );
      final html = await _withSharedFiles(await response.readAsString());

      expect(response.statusCode, 200);
      expect(html, contains('<meta name="robots" content="noindex,follow"'));
      expect(html, contains('data-order="$order"'));
      expect(html, contains('data-pdf-url="/pedido/resumen.pdf"'));
      expect(html, contains('<dt>BANCO</dt><dd>Banco de Chile</dd>'));
      expect(html, contains('<dt>CUENTA CORRIENTE</dt><dd>81522258</dd>'));
      expect(
        html,
        contains(
          'envía el comprobante a contacto@vinabike.cl con tu número de '
          'pedido.',
        ),
      );
      expect(html, isNot(contains('Nuestro equipo te compartirá')));
      // No order, customer or token in the page the server sends.
      expect(html, isNot(contains('WEB-26-00021')));
      final owner = html.indexOf('window.vinabikeCart = {');
      final records = html.indexOf('window.vinabikeCheckoutRecords = function');
      final page = html.indexOf("root.dataset.order");
      expect(owner, greaterThan(0));
      expect(records, greaterThan(owner));
      expect(page, greaterThan(records));
    });

    test('a Mercado Pago return in a tab without the checkout session trades '
        'its preference for a new access before verifying the payment '
        '(20261116001300)', () async {
      final html = await (await _get(
        _FakeReads(),
        '/pedido/$order',
      )).readAsString();

      expect(html, contains('preference_id'));
      expect(html, contains('issue_public_online_order_return_access_v1'));
      expect(html, contains('p_preference_id: preferenceId'));
      // Only after the saved access and the checkout receipt came up empty,
      // and before the payment is verified with the access.
      final saved = html.indexOf('token = access && access.access_token;');
      final trade = html.indexOf('return token ? null : returnAccess().then(');
      final verify = html.indexOf('return processCallback()');
      expect(saved, greaterThan(0));
      expect(trade, greaterThan(saved));
      expect(verify, greaterThan(trade));
      // The words no longer send people to a link the store never sends.
      expect(
        html,
        isNot(contains('abre el enlace seguro enviado por la tienda')),
      );
      expect(
        html,
        contains(
          'Esta sesión no tiene acceso a ese pedido. Ábrelo en la pestaña '
          'donde lo hiciste o revisa el correo de confirmación.',
        ),
      );
    });

    test('without transfer details it says the team will send them', () async {
      final html = await (await _get(
        _FakeReads(),
        '/_html/pedido/$order',
      )).readAsString();
      expect(html, contains('Nuestro equipo te compartirá'));
      expect(html, contains('data-pdf-url="/_html/pedido/resumen.pdf"'));
    });

    test('an id that is not an order id is a page that is not there', () async {
      final response = await _get(_FakeReads(), '/pedido/a.b');
      expect(response.statusCode, 404);
    });

    test(
      'the summary PDF is drawn from the access, sent in the body',
      () async {
        final reads = _FakeReads(orders: {token: envelope()});
        final response = await _get(
          reads,
          '/pedido/resumen.pdf',
          method: 'POST',
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'order_id': order, 'access_token': token}),
        );
        final bytes = await response.read().expand((chunk) => chunk).toList();

        expect(response.statusCode, 200);
        expect(response.headers['content-type'], 'application/pdf');
        expect(
          response.headers['content-disposition'],
          'attachment; filename="pedido_WEB-26-00021.pdf"',
        );
        expect(response.headers['cache-control'], 'no-store');
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        expect(bytes.length, greaterThan(5000));
      },
    );

    test('the PDF needs that order\'s access and a POST', () async {
      final reads = _FakeReads(orders: {token: envelope(id: 'other')});
      Future<int> post(Object body) async => (await _get(
        reads,
        '/pedido/resumen.pdf',
        method: 'POST',
        body: jsonEncode(body),
      )).statusCode;

      expect(await post({'order_id': order, 'access_token': token}), 404);
      expect(await post({'order_id': order, 'access_token': 'short'}), 400);
      expect(await post({'order_id': 'a/b', 'access_token': token}), 400);
      expect((await _get(reads, '/pedido/resumen.pdf')).statusCode, 405);
    });
  });

  group('header', () {
    Map<String, dynamic> withMenu(List<Map<String, Object>> rows) {
      final shell = _shell();
      shell['navigation'] = [...(shell['navigation'] as List), ...rows];
      return shell;
    }

    test('the phone sheet follows Flutter\'s projection: a published '
        'category whose children are all hidden is a plain link', () async {
      final shell = withMenu([
        {
          'id': 'n4',
          'menu_location': 'header',
          'label': 'Accesorios',
          'link_type': 'category',
          'link_value': _parent,
          'order_index': 4,
        },
        {
          'id': 'n5',
          'menu_location': 'header',
          'parent_id': 'n4',
          'label': 'Interna',
          'link_type': 'category',
          'link_value': _hidden,
          'order_index': 1,
        },
      ]);
      final html = await (await _get(
        _FakeReads(shell: shell),
        '/productos',
      )).readAsString();
      final start = html.indexOf('class="menu-sheet"');
      final sheet = html.substring(start, html.indexOf('</nav>', start));
      expect(sheet, isNot(contains('Ver todo Accesorios')));
      expect(sheet, isNot(contains('>Interna<')));
      // A link row, not a row that opens a level with «Ver todo».
      expect(
        RegExp(
          r'<a class="pm-row top"[^>]*href="/productos/categoria/[^"]+"[^>]*>'
          r'\s*<span>Accesorios</span>',
        ).hasMatch(sheet),
        isTrue,
      );
      expect(sheet, isNot(contains('data-pm-open')));
      // Page links keep their page (Contacto), drafts stay out.
      expect(sheet, contains('>Contacto<'));
      expect(sheet, isNot(contains('Página borrador')));
    });

    Map<String, dynamic> wideMenu({String? css = 'megamenu'}) {
      final shell = withMenu([
        {
          'id': 'n4',
          'menu_location': 'header',
          'label': 'Componentes',
          'link_type': 'category',
          'link_value': _parent,
          'order_index': 4,
          'css_class': ?css,
        },
        for (final (id, parent, label, order) in [
          ('n5', 'n4', 'Suspensión', 1),
          ('n6', 'n5', 'Horquillas', 1),
          ('n8', 'n6', 'Horquillas rígidas', 1),
          ('n7', 'n4', 'Frenos', 2),
        ])
          {
            'id': id,
            'menu_location': 'header',
            'parent_id': parent,
            'label': label,
            'link_type': 'category',
            'link_value': _child,
            'order_index': order,
          },
      ]);
      (shell['settings']
          as Map)[websiteCatalogPresentationsSettingKey] = jsonEncode({
        'items': [
          {
            'category_id': _child,
            'slug': 'horquillas',
            'mega_menu_image_url': 'https://img.example/suspension.webp',
            'mega_menu_overlay': 0.5,
            'mega_menu_card_overlay': 0.2,
            'mega_menu_overview_width': 330,
            'mega_menu_content_alignment': 'center',
          },
        ],
      });
      return shell;
    }

    Future<String> desktopMenu(Map<String, dynamic> shell) async {
      final html = await (await _get(
        _FakeReads(shell: shell),
        '/productos',
      )).readAsString();
      final start = html.indexOf('<nav class="menu"');
      return html.substring(start, html.indexOf('<div class="tools">', start));
    }

    test('an item marked «megamenu» opens the wide panel: its sections in a '
        'column of tabs, each section\'s subcategories with theirs under '
        'them, the section\'s photo and the help card', () async {
      final shell = wideMenu();
      (shell['navigation'] as List).cast<Map<String, Object?>>().firstWhere(
        (row) => row['id'] == 'n5',
      )['icon'] = 'rueda';
      (shell['settings'] as Map)['whatsapp'] = '+56 9 1234 5678';
      final menu = await desktopMenu(shell);
      // The trigger is a button; the item's page is «Ver todo …».
      expect(
        menu,
        contains(
          '<button class="mega-btn" type="button" aria-expanded="false" '
          'aria-controls="mega-n4">Componentes</button>',
        ),
      );
      expect(
        menu,
        matches(
          RegExp(
            r'<a class="mega-all" href="/productos/categoria/componentes">\s*'
            r'<span>Ver todo Componentes</span>',
          ),
        ),
      );
      // The column is a vertical tab list, the first section open; every
      // row keeps the icon's place when one section has an icon.
      expect(
        menu,
        contains(
          'class="mega-rail" role="tablist" aria-orientation="vertical" '
          'aria-label="Componentes"',
        ),
      );
      expect(
        menu,
        matches(
          RegExp(
            r'<button id="mega-n4-t-n5" class="mega-sec on" type="button" '
            r'role="tab" aria-selected="true" aria-controls="mega-n4-p-n5" '
            r'tabindex="0" data-branch="n5">\s*<span class="mega-ic"><svg',
          ),
        ),
      );
      expect(
        menu,
        matches(
          RegExp(
            r'<button id="mega-n4-t-n7" class="mega-sec" type="button" '
            r'role="tab" aria-selected="false" aria-controls="mega-n4-p-n7" '
            r'tabindex="-1" data-branch="n7">\s*<span class="mega-ic"></span>'
            r'\s*<span class="mega-sec-l">Frenos</span>',
          ),
        ),
      );
      // Each section is a tab panel: its name, its page (named for the
      // header's search box), its subcategories with theirs under them.
      expect(
        menu,
        contains(
          '<section id="mega-n4-p-n5" class="mega-branch" data-branch="n5" '
          'role="tabpanel" aria-labelledby="mega-n4-t-n5">',
        ),
      );
      expect(
        menu,
        contains(
          '<section id="mega-n4-p-n7" class="mega-branch" data-branch="n7" '
          'role="tabpanel" aria-labelledby="mega-n4-t-n7" hidden>',
        ),
      );
      expect(menu, contains('<p class="mega-title">Suspensión</p>'));
      expect(
        menu,
        contains(
          'class="mega-more" data-label="Suspensión" '
          'href="/productos/categoria/horquillas"',
        ),
      );
      expect(
        menu,
        matches(
          RegExp(
            r'<li class="mega-group"><a class="mega-name" '
            r'href="/productos/categoria/horquillas">Horquillas</a>'
            r'<ul class="mega-subs"><li><a class="mega-sub" '
            r'href="/productos/categoria/horquillas">Horquillas rígidas</a>',
          ),
        ),
      );
      // A leaf section opens its name and page, with nothing under them.
      expect(menu, contains('<p class="mega-title">Frenos</p>'));
      // The section's photo («Catálogo web»), shown with its section only.
      // Its address waits for the visitor to reach for the menu: Google took
      // the menu's photos for the page's (2026-12-28).
      expect(
        menu,
        contains(
          '<img class="mega-photo" '
          'data-src="https://img.example/suspension.webp" alt '
          'decoding="async" data-branch="n5"/>',
        ),
      );
      expect(menu, contains('alt decoding="async" data-branch="n7" hidden/>'));
      expect(menu, isNot(matches(RegExp(r'<img[^>]*\ssrc='))));
      // The help card answers by WhatsApp when the store has a number.
      expect(menu, contains('<p class="mega-help-t">'));
      expect(menu, contains('¿No sabes cuál calza?'));
      expect(
        menu,
        contains(
          'https://wa.me/56912345678?text=Hola%20Vi%C3%B1abike%2C%20quiero',
        ),
      );
      expect(menu, contains('Escribir por WhatsApp'));
    });

    // 2026-10-25: the open header was a dim grey (the dark veil stayed over
    // the white surface), and moving from one menu to the other turned it
    // clear under the open panel (the first menu's late close cleared it).
    test('an open wide menu paints the header as one surface with the '
        'panel, whichever menu opened last', () async {
      final html = await _html(shell: wideMenu());
      expect(html, contains('.top.over.clear.mega-open::before{opacity:0}'));
      expect(html, isNot(contains('.top.over.clear{background-image')));
      expect(
        html,
        contains(
          "header.classList.toggle('mega-open', "
          "!!header.querySelector('[data-mega].in'))",
        ),
      );
      expect(
        RegExp(
          r"header\.classList\.(add|remove)\('mega-open'\)",
        ).hasMatch(html),
        isFalse,
      );
    });

    // 2026-12-04: a click on «Volantes» closed the panel onto «Cadenas»,
    // which stayed a second and a half as if the click had missed.
    test('a link that leaves for another page keeps the panel open with the '
        'link marked and a bar along the top until the page comes; back '
        'from memory the page is as before the click', () async {
      final html = await _html(shell: wideMenu());
      // Decided on the window, after every other handler.
      expect(
        html,
        contains("window.addEventListener('click', function (event) {"),
      );
      expect(html, contains('window.vinabikeLeaves = leaves;'));
      expect(html, contains("link.setAttribute('data-going', '');"));
      expect(
        html,
        contains("document.documentElement.classList.add('leaving');"),
      );
      expect(html, contains("window.addEventListener('pageshow', stay);"));
      expect(html, contains('goingTimer = setTimeout(stay, 8000);'));
      // Not for a new tab, a file, another site or an anchor in the page.
      expect(html, contains('event.metaKey || event.ctrlKey'));
      expect(html, contains("link.hasAttribute('download')"));
      expect(html, contains('link.origin !== location.origin'));
      // The panel stays while leaving, and closes on any other link.
      final click = html.substring(
        html.indexOf("panel.addEventListener('click'"),
        html.indexOf("item.addEventListener('keydown'"),
      );
      expect(
        click.indexOf('window.vinabikeLeaves(event, link)) return;'),
        lessThan(click.indexOf('forceClose();')),
      );
      expect(
        html,
        contains("document.documentElement.classList.contains('leaving')"),
      );
      expect(html, contains('html.leaving body::before{'));
      expect(html, contains('animation:vb-going 1.1s .12s'));
      expect(html, contains('.mega-brand[data-going]{'));
      expect(
        html,
        contains('.menu-sheet :is(a.pm-row,.pm-brand)[data-going]{'),
      );
      expect(
        html,
        contains(
          '@media (prefers-reduced-motion:reduce){html.leaving body::before{',
        ),
      );
    });

    test('the help card takes the editor\'s words, answers by the chat '
        'without WhatsApp, and hides when the editor turns it off', () async {
      final shell = wideMenu();
      final settings = shell['settings'] as Map;
      settings['header_menu_help_title'] = '¿Dudas?';
      settings['header_menu_help_text'] = 'Te ayudamos.';
      final menu = await desktopMenu(shell);
      expect(menu, contains('<span>¿Dudas?</span>'));
      expect(menu, contains('<p>Te ayudamos.</p>'));
      expect(menu, contains('href="/cuenta/chats"'));
      expect(menu, contains('Escribir por el chat'));

      settings['header_menu_help_show'] = 'false';
      expect(await desktopMenu(shell), isNot(contains('mega-help')));
    });

    test('the phone menu opens a level per item with children, with «Ver '
        'todo» and the icons of its rows', () async {
      final shell = wideMenu();
      (shell['navigation'] as List).cast<Map<String, Object?>>().firstWhere(
        (row) => row['id'] == 'n7',
      )['icon'] = 'freno';
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(shell: shell),
          '/productos',
        )).readAsString(),
      );
      final start = html.indexOf('class="menu-sheet"');
      final sheet = html.substring(start, html.indexOf('</header>', start));
      // The script opens the level; without it (no levels) the row leads to
      // its own page.
      expect(
        sheet,
        matches(
          RegExp(
            r'<a class="pm-row top" data-pm-open="pm-n4" aria-haspopup="true" '
            r'href="/productos/categoria/componentes">\s*'
            r'<span>Componentes</span>',
          ),
        ),
      );
      expect(sheet, contains('<div id="pm-n4" class="pm-pane pm-level">'));
      expect(
        sheet,
        matches(
          RegExp(
            r'<a class="pm-back" data-pm-back href="#pm-root">[\s\S]*?'
            r'<span>Menú</span>',
          ),
        ),
      );
      expect(sheet, contains('<p class="pm-h">Componentes</p>'));
      expect(sheet, contains('<span>Ver todo Componentes</span>'));
      // Frenos has an icon, so every row of its level keeps the place.
      expect(
        sheet,
        matches(
          RegExp(
            r'<a class="pm-row" data-pm-open="pm-n5" aria-haspopup="true" '
            r'href="#pm-n5">\s*<span class="ic"></span>\s*'
            r'<span>Suspensión</span>',
          ),
        ),
      );
      expect(
        sheet,
        matches(
          RegExp(
            r'<span class="ic"><svg[^>]*>[\s\S]*?</svg></span>\s*'
            r'<span>Frenos</span>',
          ),
        ),
      );
      // A level opened from a level goes back to it.
      expect(
        sheet,
        matches(
          RegExp(
            r'<div id="pm-n5" class="pm-pane pm-level">[\s\S]*?'
            r'<a class="pm-back" data-pm-back href="#pm-n4">[\s\S]*?'
            r'<span>Componentes</span>',
          ),
        ),
      );
      expect(sheet, contains('data-search-open'));
    });

    // Until 2026-12-06 every page carried the phone menu's levels after the
    // wide menu with the same links: 56 KB (6 KB compressed) of vinabike.cl's
    // pages, for a drawer most visits never open.
    test('the phone menu\'s levels are one file of the site, not part of '
        'every page; a server that did not draw the page draws the same '
        'file from the menu', () async {
      final reads = _FakeReads(shell: wideMenu());
      final pages = [
        for (final path in ['/productos', '/carrito'])
          await (await _get(reads, path)).readAsString(),
      ];
      final links = [
        for (final html in pages)
          RegExp(
            r'<div class="menu-sheet" aria-label="Menú" '
            r'data-levels="(/_a/menu-levels\.[0-9a-f]{16}\.html)">',
          ).firstMatch(html)?.group(1),
      ];
      // The same menu is the same file on every page.
      expect(links.first, isNotNull);
      expect(links.last, links.first);
      for (final html in pages) {
        // The drawer's first pane is the page's; the levels are not.
        expect(html, contains('<div id="pm-root" class="pm-pane">'));
        expect(html, contains('data-pm-open="pm-n4"'));
        expect(html, isNot(contains('pm-pane pm-level')));
        expect(html, isNot(contains('<p class="pm-h">')));
      }
      final file = await (await _get(reads, links.first!)).readAsString();
      expect(file, startsWith('<div id="pm-n4" class="pm-pane pm-level">'));
      expect(file, contains('<div id="pm-n5" class="pm-pane pm-level">'));
      expect(file, contains('<div id="pm-n6" class="pm-pane pm-level">'));
      // No page is the file's: the script marks a level's row for the page.
      expect(file, isNot(contains('aria-current')));

      // A version this server never drew (another server's page, or a menu
      // edited since) is drawn from the menu, and kept by no one.
      final other = links.first!.replaceFirst(
        RegExp(r'\.[0-9a-f]{16}\.'),
        '.0123456789abcdef.',
      );
      final drawn = await _get(reads, other);
      expect(drawn.statusCode, 200);
      expect(drawn.headers['cache-control'], 'no-store');
      expect(drawn.headers['content-type'], 'text/html; charset=utf-8');
      expect(drawn.headers['x-robots-tag'], 'noindex');
      expect(await drawn.readAsString(), file);
      for (final path in [
        '/_a/menu-levels.0123456789abcdef.css',
        '/_a/menu-levels.html',
        '/_a/store.0123456789abcdef.html',
      ]) {
        final response = await _get(reads, path);
        expect(response.statusCode, 404, reason: path);
        expect(response.headers['cache-control'], 'no-store', reason: path);
      }

      // A menu without levels links no file.
      final plain = await (await _get(
        _FakeReads(),
        '/productos',
      )).readAsString();
      expect(plain, isNot(contains('data-levels')));
    });

    test('the phone menu\'s script asks for the levels where the drawer can '
        'open, opens a row touched before they arrive, and marks the row of '
        'the page', () async {
      final html = await _withSharedFiles(
        await (await _get(_FakeReads(), '/productos')).readAsString(),
      );
      expect(html, contains("menuSheet.getAttribute('data-levels')"));
      expect(html, contains("getComputedStyle(menuButton).display !== 'none'"));
      expect(html, contains('if (menuBox.checked) loadLevels();'));
      expect(html, contains("menuSheet.insertAdjacentHTML('beforeend', html)"));
      expect(
        html,
        contains(
          "row.pathname === location.pathname) "
          "row.setAttribute('aria-current', 'page')",
        ),
      );
    });

    test('an item with children but no «megamenu» opens the compact list, '
        'and the panel\'s styles and script come only with a menu', () async {
      final menu = await desktopMenu(wideMenu(css: null));
      expect(menu, contains('<li class="has-drop" data-drop>'));
      expect(menu, contains('VER TODO COMPONENTES'));
      expect(menu, isNot(contains('mega-branch')));
      final plain = await _withSharedFiles(
        await (await _get(_FakeReads(), '/productos')).readAsString(),
      );
      expect(plain, isNot(contains('.mega{')));
      expect(plain, isNot(contains('[data-mega]')));
      final withMenu = await _withSharedFiles(
        await (await _get(
          _FakeReads(shell: wideMenu()),
          '/productos',
        )).readAsString(),
      );
      expect(withMenu, contains('.mega{'));
      expect(withMenu, contains("querySelectorAll('[data-mega]')"));
    });

    test('a «megamenu» whose items are all brands shows their logos in a '
        'grid, each leading to the brand\'s products, the search for any '
        'other, and on the phone the same tiles three across', () async {
      const shimano = '0b5f2a54-6f43-4b8e-9d55-2f1f0c1d2e3a';
      const maxxis = '7c1d9e2b-1a2b-4c3d-8e4f-5a6b7c8d9e0f';
      final shell = withMenu([
        {
          'id': 'n9',
          'menu_location': 'header',
          'label': 'Marcas',
          'link_type': 'page',
          'link_value': '',
          'order_index': 9,
          'css_class': 'megamenu',
        },
        {
          'id': 'n10',
          'menu_location': 'header',
          'parent_id': 'n9',
          'label': 'Shimano',
          'link_type': 'brand',
          // The id as an editor may have saved it: it still leads there.
          'link_value': ' ${shimano.toUpperCase()} ',
          'order_index': 1,
        },
        {
          'id': 'n11',
          'menu_location': 'header',
          'parent_id': 'n9',
          'label': 'Maxxis',
          'link_type': 'brand',
          'link_value': maxxis,
          'order_index': 2,
        },
        {
          'id': 'n12',
          'menu_location': 'header',
          'parent_id': 'n9',
          'label': 'Sin marca',
          'link_type': 'brand',
          'link_value': 'no-es-un-id',
          'order_index': 3,
        },
      ]);
      shell['brands'] = [
        {
          'id': shimano,
          'name': 'Shimano',
          'logo_url': 'https://img.example/shimano.webp',
        },
      ];
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(shell: shell),
          '/productos',
        )).readAsString(),
      );
      final start = html.indexOf('<nav class="menu"');
      final menu = html.substring(
        start,
        html.indexOf('<div class="tools">', start),
      );
      expect(menu, contains('<ul class="mega-brands">'));
      // The badge's ground is the logo itself (2026-11-22): a logo drawn as
      // a box of color fills the whole badge.
      const ground =
          'style="--logo:url(&quot;https://img.example/shimano.webp&quot;)"';
      expect(
        menu,
        matches(
          RegExp(
            '<a class="mega-brand" href="/productos\\?brand=$shimano">'
            '\\s*<span class="mega-brand-logo" ${RegExp.escape(ground)}>'
            r'\s*<img '
            r'data-src="https://img.example/shimano.webp"[^>]*>\s*</span>\s*'
            r'<span class="mega-brand-name">Shimano</span>',
          ),
        ),
      );
      // Without a logo the badge shows the brand's initials.
      expect(
        menu,
        matches(
          RegExp(
            '<a class="mega-brand" href="/productos\\?brand=$maxxis">'
            r'\s*<span class="mega-brand-logo">\s*'
            r'<span class="mega-brand-word">M</span>\s*</span>\s*'
            r'<span class="mega-brand-name">Maxxis</span>',
          ),
        ),
      );
      // An item without a brand's id leads nowhere and is left out.
      expect(menu, isNot(contains('Sin marca')));
      // No column of sections: the brands are the panel.
      expect(menu, isNot(contains('mega-rail')));
      expect(
        menu,
        matches(
          RegExp(
            r'<p class="mega-brands-more">¿Buscas otra marca\? <a '
            r'[^>]*data-search-open[^>]*>',
          ),
        ),
      );
      final sheetStart = html.indexOf('class="menu-sheet"');
      final sheet = html.substring(
        sheetStart,
        html.indexOf('</header>', sheetStart),
      );
      expect(sheet, contains('<div id="pm-n9" class="pm-pane pm-level">'));
      expect(
        sheet,
        matches(
          RegExp(
            r'<div class="pm-brands">\s*'
            '<a class="pm-brand" href="/productos\\?brand=$shimano">'
            '\\s*<span class="pm-brand-logo" ${RegExp.escape(ground)}>'
            r'\s*<img data-src="https://img.example/shimano.webp"',
          ),
        ),
      );
      expect(
        sheet,
        matches(
          RegExp(
            r'<span class="pm-brand-logo">\s*'
            r'<span class="pm-brand-word">M</span>',
          ),
        ),
      );
      expect(html, contains('.mega-brands{'));
      expect(html, contains('.pm-brands{'));
      // Both badges paint that ground under the logo, which reaches their
      // edges, and draw their ring over it.
      for (final badge in ['.mega-brand-logo', '.pm-brand-logo']) {
        final rule = RegExp(
          '${RegExp.escape(badge)}\\{[^}]*\\}',
        ).firstMatch(html)![0]!;
        expect(rule, contains('var(--logo,none) 0 0/25600% 25600% no-repeat'));
        expect(rule, isNot(contains('padding')));
        expect(html, contains('$badge::after{'));
      }
    });

    test('a logo whose address is not a web address gets no ground, and '
        'nothing in an address ends the style early', () async {
      const shimano = '0b5f2a54-6f43-4b8e-9d55-2f1f0c1d2e3a';
      const sram = '1c2d3e4f-5a6b-4c7d-8e9f-0a1b2c3d4e5f';
      final shell = withMenu([
        {
          'id': 'n1',
          'menu_location': 'header',
          'label': 'Marcas',
          'link_type': 'page',
          'link_value': '',
          'order_index': 1,
          'css_class': 'megamenu',
        },
        {
          'id': 'n2',
          'menu_location': 'header',
          'parent_id': 'n1',
          'label': 'Shimano',
          'link_type': 'brand',
          'link_value': shimano,
          'order_index': 1,
        },
        {
          'id': 'n3',
          'menu_location': 'header',
          'parent_id': 'n1',
          'label': 'SRAM',
          'link_type': 'brand',
          'link_value': sram,
          'order_index': 2,
        },
      ]);
      shell['brands'] = [
        {'id': shimano, 'name': 'Shimano', 'logo_url': 'javascript:alert(1)'},
        {
          'id': sram,
          'name': 'SRAM',
          'logo_url': r'https://img.example/s")};body{color:red}/x\y.png',
        },
      ];
      final html = await (await _get(
        _FakeReads(shell: shell),
        '/productos',
      )).readAsString();
      // Not a web address: the logo, without a ground.
      expect(html, isNot(contains('--logo:url(&quot;javascript')));
      expect(
        html,
        matches(
          RegExp(
            r'<span class="mega-brand-logo">\s*<img '
            r'data-src="javascript:alert\(1\)"',
          ),
        ),
      );
      // The quote and the braces travel encoded: the value is one url().
      final grounds = RegExp(
        r'<span class="(?:mega|pm)-brand-logo" style="--logo:url\(&quot;'
        r'(.*?)&quot;\)">',
      ).allMatches(html).map((m) => m[1]!).toList();
      expect(grounds, isNotEmpty);
      for (final address in grounds) {
        expect(
          address,
          'https://img.example/s%22)%7D;body%7Bcolor:red%7D/x/y.png',
        );
      }
    });

    test('the menus\' rules come in the shared file and their colors in '
        'the page, so one file serves every site', () async {
      final html = await (await _get(
        _FakeReads(shell: wideMenu()),
        '/productos',
      )).readAsString();
      expect(
        html,
        matches(
          RegExp(
            r'<link href="/_a/store-menu(-light)?\.[0-9a-f]{16}\.css" '
            r'rel="stylesheet"/>',
          ),
        ),
      );
      expect(
        html,
        matches(RegExp(r'<script src="/_a/menu-script\.[0-9a-f]{16}\.js">')),
      );
      expect(html, contains(':root{--hm-surface:'));
      expect(html, isNot(contains('.mega{')));
      final whole = await _withSharedFiles(html);
      expect(
        whole,
        contains('.top.mega-open{background-color:var(--hm-surface)}'),
      );
      expect(whole, isNot(contains(r'${')));
    });

    test('a desktop menu longer than the bar turns the header compact, as '
        'under 1080 px, instead of running under the tools', () async {
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(shell: wideMenu()),
          '/productos',
        )).readAsString(),
      );
      final start = html.indexOf('<header');
      final header = html.substring(start, html.indexOf('</header>', start));
      // Measured while the page is parsed, inside the header.
      expect(header, contains('classList.add("menu-compact")'));
      expect(header, contains('o=u.scrollWidth+24-n.clientWidth'));
      expect(header, contains('innerWidth<1080'));
      // First its entries come closer, down to 10 px between them; the bar
      // only turns compact when that is not enough.
      expect(header, contains('if(g>=10)s.setProperty("--hd-fit",g+"px")'));
      expect(
        html,
        contains(
          '.menu>ul{display:flex;gap:min(var(--hd-fit,80px),'
          'var(--hd-gap,24px));',
        ),
      );
      // The compact bar's rules, the same as under 1080 px.
      final css = html.substring(
        html.indexOf(':root.menu-compact{'),
        html.indexOf(':root.menu-compact{') + 700,
      );
      expect(css, contains('.menu{display:none}'));
      expect(html, contains('@media (max-width:1079px){'));
      // Without a menu there is nothing to measure.
      final bare = withMenu([]);
      bare['navigation'] = <Object?>[];
      final plain = await (await _get(
        _FakeReads(shell: bare),
        '/productos',
      )).readAsString();
      expect(plain, isNot(contains('classList.add("menu-compact")')));
    });

    test('a signed-in customer is drawn by the page script, from the '
        'session Flutter keeps', () async {
      final html = await (await _get(
        _FakeReads(),
        '/productos',
      )).readAsString();
      expect(html, contains('class="acct" data-acct hidden'));
      expect(html, contains('role="menuitem" href="/cuenta/pedidos"'));
      expect(html, contains('role="menuitem" href="/cuenta/cotizaciones"'));
      expect(html, contains('data-act="sign-out"'));
      expect(
        html,
        contains('class="pm-btn sheet-account" hidden href="/cuenta"'),
      );
      // The body tells the page script where the session lives.
      expect(
        html,
        contains('document.body.dataset.sbUrl="https://example.invalid"'),
      );
      expect(
        accountSessionKey('https://abcd1234.supabase.co'),
        'sb-abcd1234-auth-token',
      );
      expect(html, contains('"sb-example-auth-token"'));
    });
  });

  group('editor draft', () {
    String token() {
      String b64(Map<String, Object?> v) =>
          base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
      return '${b64({'alg': 'HS256'})}.'
          '${b64({'sub': '7e570000-0000-4000-8000-0000000000ee'})}.'
          '${'x' * 43}';
    }

    Map<String, Object?> hero(String id, String title, {int order = 0}) => {
      'id': id,
      'block_type': 'hero',
      'block_data': {'title': title, 'subtitle': ''},
      'is_visible': true,
      'order_index': order,
    };

    Future<(int, Map<String, Object?>, Response)> draft(
      _FakeReads reads,
      Map<String, Object?> body, {
      String? auth,
      Map<String, String> headers = const {},
    }) async {
      final response = await _get(
        reads,
        '/_html/editor/borrador',
        method: 'POST',
        headers: {
          if (auth != '') 'authorization': auth ?? 'Bearer ${token()}',
          'content-type': 'application/json',
          ...headers,
        },
        body: jsonEncode(body),
      );
      expect(response.headers['cache-control'], 'no-store');
      expect(response.headers['x-robots-tag'], 'noindex');
      return (
        response.statusCode,
        jsonDecode(await response.readAsString()) as Map<String, Object?>,
        response,
      );
    }

    test('the home as the editor has it, unsaved blocks and settings '
        'included, never indexed nor measured', () async {
      final reads = _FakeReads(
        shell: {
          ..._shell(),
          'settings': {
            ...(_shell()['settings'] as Map<String, dynamic>),
            'google_analytics_id': 'G-TEST123',
          },
        },
      );
      final (status, answer, _) = await draft(reads, {
        'page': {'home': true},
        'blocks': [
          hero('b-hero', 'Portada sin guardar'),
          {
            'id': 'b-footer',
            'block_type': 'footer',
            'block_data': {'companyName': 'Viñabike'},
            'is_visible': true,
            'order_index': 1,
          },
        ],
        'settings': {'store_name': 'Viñabike borrador'},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      // The hero's title, in capitals by its style as on the site.
      expect(html, contains('Portada sin guardar'));
      expect(html, contains('data-block-id="b-hero"'));
      // A block the HTML does not draw yet stays in its place, named.
      expect(html, contains('data-block-id="b-footer"'));
      expect(html, contains('class="draft-missing"'));
      expect(html, contains('La vista HTML todavía no dibuja este bloque'));
      // The unsaved store name, not the saved one.
      expect(html, contains('Viñabike borrador'));
      expect(html, contains('<meta name="robots" content="noindex,follow"'));
      expect(html, isNot(contains('G-TEST123')));
      expect(html, contains('vbDraftPick'));
      expect(reads.requested, ['can edit', 'draft']);
    });

    test('a family whose drawing changes with a height says how, in the draft '
        'only, so a drag shows it as this server will draw it', () async {
      Map<String, dynamic> block(String id, WebsiteBlockType type, int at) => {
        'id': id,
        'block_type': type.name,
        'block_data': Map<String, dynamic>.from(
          jsonDecode(jsonEncode(websiteBaseBlockDefinitions[type]!.defaultData))
              as Map,
        ),
        'is_visible': true,
        'order_index': at,
      };
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': [
          {
            ...block('b-car', WebsiteBlockType.carousel, 0),
            // Its slide drawn as layers, at 1.440 and 390 px, and its
            // height going with them.
            'block_data': {
              'scaleHeight': true,
              'slides': [
                {
                  'title': 'Niños',
                  'useComposition': true,
                  'canvasResponsiveVersion': 2,
                  'designWidth': 1440,
                  'designHeight': 750,
                  'responsive': {
                    'mobile': {'designWidth': 390},
                    'tablet': {'designWidth': 390},
                    'version': 2,
                  },
                  'elements': const <Object?>[],
                },
              ],
            },
          },
          block('b-video', WebsiteBlockType.videoBanner, 1),
          block('b-cta', WebsiteBlockType.cta, 2),
        ],
        'settings': const <String, Object?>{},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      String tag(String pattern) => RegExp(pattern).firstMatch(html)![0]!;
      // The slide show: `auto` (520 px) until it has a height, and the
      // design widths it takes with its first one.
      expect(
        tag(r'<section[^>]*class="car [^"]*"[^>]*>'),
        contains('data-vb-unsized="auto"'),
      );
      expect(
        tag(r'<div[^>]*data-block-id="b-car"[^>]*>'),
        contains(
          'data-vb-fit="--chm:390;--cht:390;--chd:1440;'
          '--cxm:750;--cxt:750;--cxd:750"',
        ),
      );
      // The video: `fixed` with a height.
      expect(
        tag(r'<section[^>]*class="vb[ "][^>]*>'),
        contains('data-vb-sized="fixed"'),
      );
      // The call to action: `fixed`, its height on itself, `pad` once a
      // padding is set.
      expect(
        tag(r'<section[^>]*class="ct[ "][^>]*>'),
        allOf(
          contains('data-vb-sized="fixed"'),
          contains('data-vb-sized-height'),
          contains('data-vb-padded="pad"'),
        ),
      );
    });

    test('a formatted text tells the page how it is drawn and draws the '
        'theme\'s style, color and link; a button tells its looks, and draws '
        'its size; the products\' words and the video\'s button are written '
        'where they are (2026-12-10)', () async {
      Map<String, dynamic> block(
        String id,
        WebsiteBlockType type,
        int at, [
        Map<String, dynamic> extra = const {},
      ]) => {
        'id': id,
        'block_type': type.name,
        'block_data': {
          ...Map<String, dynamic>.from(
            jsonDecode(
                  jsonEncode(websiteBaseBlockDefinitions[type]!.defaultData),
                )
                as Map,
          ),
          ...extra,
        },
        'is_visible': true,
        'order_index': at,
      };
      final blocks = [
        block('b-hero', WebsiteBlockType.hero, 0, {
          'title': 'Portada',
          'titleFormatting': {
            'textStyle': 'title2',
            'colorRole': 'brand',
            'linkUrl': '/productos',
          },
          'actionSize': 'large',
        }),
        block('b-products', WebsiteBlockType.products, 1, {
          'title': 'Destacados',
          'subtitle': 'Lo nuevo',
          'titleFormatting': {'italic': true},
        }),
        block('b-video', WebsiteBlockType.videoBanner, 2),
        block('b-cta', WebsiteBlockType.cta, 3, {
          'actionVariant': 'outline',
          'actionSize': 'small',
        }),
        block('b-text', WebsiteBlockType.text, 4, {
          'formatting': {'linkUrl': 'javascript:alert(1)'},
        }),
      ];
      // A featured product, for the products block to draw its row and
      // its «Ver todos».
      final reads = _FakeReads(
        products: [
          {..._product(name: 'Cadena KMC', sku: 'P1'), 'id': 'p1'},
        ],
        lists: {
          'featured': ['p1'],
        },
      );
      final (status, answer, _) = await draft(reads, {
        'page': {'home': true},
        'blocks': blocks,
        'settings': const <String, Object?>{},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      String tag(String pattern) => RegExp(pattern).firstMatch(html)![0]!;

      // The hero's title: its preset for the page's toolbar, the theme's
      // second title and brand color, and its words as a link.
      final title = tag(r'<h2 class="hero-t"[^>]*>');
      expect(title, contains('data-edit-text="title"'));
      expect(
        title,
        contains(
          'data-vb-fmt="{&quot;f&quot;:&quot;Oswald&quot;,&quot;w&quot;:900',
        ),
      );
      expect(title, contains('font-size:var(--ts-title2)'));
      expect(title, contains('line-height:var(--ts-title2-lh)'));
      expect(title, contains('color:var(--w-prim)'));
      expect(html, contains('<a class="ft-a" href="/productos">Portada</a>'));
      // A text's link goes where a button's would (`publicHref`): never
      // a script.
      expect(html, isNot(contains('href="javascript:')));
      // The theme's styles, by the window's band.
      expect(html, contains('--ts-title2:48px;--ts-title2-lh:50px'));
      // The hero's button: its own size and the class of each look.
      final heroButton = tag(
        r'<a class="w-btn on-dark[^"]*"[^>]*data-edit-button="hero"[^>]*>',
      );
      expect(heroButton, contains('sz-l'));
      expect(
        heroButton,
        contains(
          'data-vb-look="{&quot;filled&quot;:&quot;filled&quot;,'
          '&quot;outline&quot;:&quot;outline&quot;,&quot;text&quot;:&quot;text&quot;}"',
        ),
      );
      // The products' title and subtitle, and its «Ver todos».
      final products = html.substring(
        html.indexOf('data-block-id="b-products"'),
      );
      expect(
        RegExp(r'<h2[^>]*>').firstMatch(products)![0],
        allOf(
          contains('data-edit-text="title"'),
          contains('font-style:italic'),
        ),
      );
      expect(html, contains('data-edit-text="subtitle"'));
      expect(
        tag(r'<a class="prod-all"[^>]*>'),
        contains('data-edit-button="viewAll"'),
      );
      expect(
        html,
        contains('<span data-vb-label>Ver todos los productos</span>'),
      );
      // The video's button.
      expect(html, contains('data-edit-button="video"'));
      // The call to action's main button: outlined (`ghost`) and small,
      // its words in their own element.
      final cta = tag(
        r'<a class="sec-btn[^"]*"[^>]*data-edit-button="cta"[^>]*>',
      );
      expect(cta, contains('class="sec-btn ghost sz-s"'));
      expect(
        cta,
        contains(
          'data-vb-look="{&quot;filled&quot;:&quot;acc&quot;,'
          '&quot;outline&quot;:&quot;ghost&quot;,&quot;text&quot;:&quot;ghost&quot;}"',
        ),
      );
      // The page's toolbar draws with the server's own formatting.
      expect(html, contains('var vbFmt = (function () {'));
      expect(html, contains('window.vbDraftLinked = function'));
      expect(html, contains('window.vbDraftButtoning = function'));
      // The words go back as written, not as drawn: a title the page
      // draws in capitals was sent back in capitals (`innerText` applies
      // the case), and only `wordsOf` reads them, with the case off.
      expect(
        html,
        contains('.vb-raw,.vb-raw *{text-transform:none!important}'),
      );
      expect('.innerText'.allMatches(html).length, 1);
      expect(html, contains('var text = wordsOf(e.el);'));
      expect(html, contains('var words = wordsOf(l)'));
      // On a phone the block's bar lies along the window's bottom, where
      // it covers none of the block's words; the toolbar goes with its
      // text, never left over a button's card.
      expect(
        html,
        contains("bar.classList.toggle('vb-docked', innerWidth < 600);"),
      );
      expect(html, contains('html.vb-room{padding-bottom:60px}'));
      // Pasted words come in as words, a button's on one line.
      expect(html, contains("document.addEventListener('paste', function"));
      expect(
        html,
        contains(
          "document.execCommand('insertText', false, oneLine ? "
          "text.replace(/\\s*\\n\\s*/g, ' ') : text);",
        ),
      );
      expect(
        html,
        contains(
          '.vb-mark.vb-writing .vb-fmt,.vb-mark.vb-chose .vb-fmt{display:flex}',
        ),
      );

      // A visitor gets the drawing, never what tells the editor how.
      final public = await _get(
        _FakeReads(
          products: [
            {..._product(name: 'Cadena KMC', sku: 'P1'), 'id': 'p1'},
          ],
          lists: {
            'featured': ['p1'],
          },
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final page = await public.readAsString();
      expect(page, contains('font-size:var(--ts-title2)'));
      expect(page, contains('class="prod-all"'));
      expect(page, contains('<a class="ft-a" href="/productos">Portada</a>'));
      expect(page, contains('sz-l'));
      for (final draftOnly in [
        'data-vb-fmt',
        'data-vb-look',
        'data-vb-label',
        'data-edit-button',
        'vbFmt',
      ]) {
        expect(page, isNot(contains(draftOnly)), reason: draftOnly);
      }
    });

    test('the picked block\'s handles: its height on its bottom edge, its '
        'paddings striped, the space after it on its seam; a block that pads '
        'its wrapper says so, and a finger gets 48 px', () async {
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': [
          hero('b-hero', 'Portada'),
          {
            'id': 'b-text',
            'block_type': 'text',
            'block_data': {'content': 'Un párrafo'},
            'is_visible': true,
            'order_index': 1,
          },
        ],
        'settings': const <String, Object?>{},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      // The text pads its wrapper; the hero reads its family's --sp-*.
      expect(
        RegExp(r'<div[^>]*data-block-id="b-text"[^>]*>').firstMatch(html)![0],
        contains('data-pad="wrap"'),
      );
      expect(
        RegExp(r'<div[^>]*data-block-id="b-hero"[^>]*>').firstMatch(html)![0],
        isNot(contains('data-pad')),
      );
      // Each handle writes through the editor, once, when its drag ends.
      for (final call in [
        "send('vbDraftHeight'",
        "send('vbDraftPadding'",
        "send('vbDraftGap'",
        "send('vbDraftScroll'",
      ]) {
        expect(html, contains(call));
      }
      expect(html, contains("handle('vb-edge', 'Alto del bloque'"));
      expect(
        html,
        contains("handle('vb-gap', 'Separación con el bloque de abajo'"),
      );
      // Under its content a block with a minimum height is «Auto».
      expect(html, contains("chipText(edge.firstChild, 'Auto · '"));
      // What a drag shows is what this server draws for the value (owner,
      // 2026-12-10: «los cambios igual deben verse inline en el
      // momento»): a hero without a height says what it changes with one,
      // a minimum takes `minh`, a slide show that keeps its proportions
      // goes in its design's pixels, and a double click shows its result.
      expect(
        RegExp(
          r'<section[^>]*class="hero-blk auto"[^>]*>',
        ).firstMatch(html)![0],
        allOf(
          contains('data-vb-unsized="auto"'),
          contains('data-vb-sized-height'),
        ),
      );
      for (final piece in [
        'function sizeHinted(s, sized, height)',
        "if (s.auto) s.el.setAttribute('class', s.cls); else s.el.classList.add('minh');",
        "s.el.style.setProperty('--chh', String(s.to));",
        'function startFit(s)',
        // A carousel that goes with its composition stops at the height
        // its slides are designed in: taller, an empty band.
        'function fitCap(el)',
        'Math.min(meta.height.max, s.cap || meta.height.max, v)',
        "'máximo del diseño'",
        "if (!meta[kind].only) {",
      ]) {
        expect(html, contains(piece));
      }
      // A saved minimum its content passes says so: the block is «Auto».
      expect(html, contains("'mínimo ' + Math.round(meta.height.value)"));
      // «+» on each seam instead of a label over the block.
      expect(html, contains("add.textContent = '+'"));
      expect(html, isNot(contains('Agregar aquí')));
      // A finger's target.
      expect(html, contains('.vb-edge{bottom:-24px;height:48px}'));
      // The block's label rule is its own: a handle's value is a span
      // too, and a label rule reaching it pinned it to the left under the
      // header and let a press go through it (2026-12-10).
      expect(html, contains('.vb-mark>span{position:absolute;'));
      expect(html, contains('.vb-mark.vb-inside>span{'));
      expect(html, isNot(contains('.vb-mark span{')));
      expect(html, isNot(contains('.vb-mark.vb-inside span{')));
      // The bar lies on the frame's top edge, over the top padding band
      // (which took its buttons' presses): its name on one corner, its
      // buttons on the other, and between them the band is reached.
      expect(
        html,
        contains(
          '.vb-bar{position:absolute;left:0;right:0;top:0;z-index:4;'
          'display:flex;align-items:flex-start;pointer-events:none;',
        ),
      );
      expect(html, contains('.vb-bar>*{pointer-events:auto}'));
      // The controls over the page have one look of their own, whatever
      // the editor's palette is: nothing is painted from it, and no button
      // keeps the browser's own border (owner, 2026-12-10).
      expect(html, contains(':root{--vb-k:#0B0D10;--vb-s:#14171C;'));
      expect(html, contains('--vb-acc:#3DDC97;--vb-onacc:#04201C;'));
      expect(
        html,
        contains(
          '.vb-fmt>button,.vb-ends>button,.vb-card button,.vb-menu button'
          '{all:unset;',
        ),
      );
      for (final gone in [
        'meta.accent',
        'meta.fill',
        'function paint(el)',
        '#1a73e8',
      ]) {
        expect(html, isNot(contains(gone)), reason: gone);
      }
      // One value at a time: a band's under the pointer or held, the
      // height's at rest; nothing shown always on a touch screen.
      expect(
        html,
        contains(
          '.vb-mark[data-held]:not([data-held="height"]) .vb-edge .vb-chip{display:none}',
        ),
      );
      expect(html, isNot(contains('.vb-pad .vb-chip{display:flex}')));
      // Escape lets a handle go in the page, and from the editor where it
      // holds the keys; a text or a button being written ends first
      // (2026-12-10).
      expect(
        html,
        contains(
          "if (key !== 'Escape') { nudge(key, !!shift); return; }\n"
          // An open menu of the bar closes first (stage 4); a text being
          // written, then its layer, then the rest.
          '    if (closeBlockMenu()) return;\n'
          '    if (shifting) letGo();\n'
          '    else if (edit && edit.on) letWordsGo();\n'
          "    else if (layerSel && can('layers')) leaveLayer();\n"
          '    else if (btn && btn.on) finishButton(false);\n'
          '    else if (pic) { if (pic.panning) framePhoto(false); else endPhoto(); }\n'
          '    else if (!letSizeGo()) letGo();',
        ),
      );
      expect(html, contains('if (!document.hasFocus()) window.focus();'));
      // A visitor never sees any of it.
      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': [
              hero('b-hero', 'Portada'),
              {
                'id': 'b-text',
                'block_type': 'text',
                'block_data': {'content': 'Un párrafo'},
                'is_visible': true,
                'order_index': 1,
              },
            ],
          },
        ),
        '/_html/',
      );
      final page = await public.readAsString();
      expect(page, contains('Portada'));
      expect(page, isNot(contains('data-pad')));
      expect(page, isNot(contains('vbDraftPadding')));
      expect(page, isNot(contains('data-vb-')));
    });

    test('every size of a block\'s design is dragged where it shows, and the '
        'store draws the one the operator chose', () async {
      // Owner, 2026-12-10: «¿por qué hay tantas cosas fijas?» and «toda
      // implementación, recuadro o elemento del sitio debe ser ajustable».
      Map<String, Object?> row(
        String id,
        String type,
        int order,
        Map<String, Object?> data,
      ) => {
        'id': id,
        'block_type': type,
        'block_data': data,
        'is_visible': true,
        'order_index': order,
      };
      final blocks = [
        hero('b-hero', 'Portada'),
        row('b-ft', 'features', 1, {
          'title': 'Por qué',
          'contentWidth': 900,
          'itemGap': 5000,
          'items': [
            {'title': 'Rápido', 'description': 'En el día'},
            {'title': 'Cerca', 'description': 'En Viña'},
          ],
        }),
        row('b-ribbon', 'gallery', 2, {
          'layout': 'ribbon',
          'ribbonTextWidth': 300,
        }),
        row('b-mosaic', 'gallery', 3, {'title': 'Fotos', 'rowHeight': 180}),
        row('b-text', 'text', 4, {'content': 'Un párrafo'}),
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
        'settings': const <String, Object?>{},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      String wrapper(String id) => RegExp(
        '<div[^>]*data-block-id="$id"[^>]*>',
      ).firstMatch(html)![0]!.replaceAll('&quot;', '"');
      List<String> sizes(String id) => [
        for (final m in RegExp(r'"k":"(\w+)"').allMatches(wrapper(id))) m[1]!,
      ];

      // What the operator chose, inside its range; what they did not, the
      // stylesheet's own.
      expect(wrapper('b-ft'), contains('--m-col:900px'));
      expect(wrapper('b-ft'), contains(RegExp(r'--m-gap:\d{2,3}px')));
      expect(wrapper('b-ft'), isNot(contains('5000px')));
      expect(wrapper('b-ft'), isNot(contains('--m-item')));
      expect(html, contains('var(--m-item,320px)'));

      // A handle for each size the block has as it is drawn: a ribbon has
      // none of a mosaic's.
      expect(sizes('b-ft'), ['contentWidth', 'itemWidth', 'itemGap']);
      expect(sizes('b-ribbon'), [
        'ribbonInset',
        'ribbonTextWidth',
        'ribbonPhotoShape',
        'ribbonGap',
      ]);
      expect(sizes('b-mosaic'), ['contentWidth', 'rowHeight', 'itemGap']);
      expect(wrapper('b-text'), isNot(contains('data-vb-measures')));

      // The page drags them as the store draws them, and tells the editor.
      for (final piece in [
        'function tuneSeam(m)',
        "s.m.carrier.style.setProperty(s.m.info['var'], s.to + (s.m.info.unit || ''));",
        '.vb-seam',
      ]) {
        expect(html, contains(piece), reason: piece);
      }

      // A visitor gets the sizes and none of the handles.
      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final page = await public.readAsString();
      expect(page, contains('--m-col:900px'));
      expect(page, isNot(contains('data-vb-measures')));
      expect(page, isNot(contains('vb-seam')));
    });

    test('«Ver como cliente» answers the page as a visitor\'s browser shows '
        'it: nothing of the editor\'s in it', () async {
      // Owner, 2026-12-10: «ese debería ser un preview exactamente como si
      // uno entrara a la página web desde un navegador».
      final blocks = [
        hero('b-hero', 'Portada'),
        {
          'id': 'b-hidden',
          'block_type': 'text',
          'block_data': {'text': 'Todavía no'},
          'is_visible': false,
          'order_index': 1,
        },
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
        'preview': true,
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, contains('Portada'));
      expect(html, isNot(contains('Todavía no')));
      for (final mark in [
        'data-block-id',
        'data-vb-',
        'vb-mark',
        'vbDraftPicked',
        'contenteditable',
      ]) {
        expect(html, isNot(contains(mark)), reason: mark);
      }
    });

    test('a block\'s edge enlarges its content where it can grow, and is '
        'not there where it could only add space', () async {
      // Owner, 2026-12-10, on the edge that wrote a minimum height on every
      // family: «lo único que hace… es ponerle más franja… ¿por qué el
      // contenido no se adapta a la nueva altura?… la función de agregar o
      // quitar márgenes debería ser aparte».
      Map<String, Object?> row(
        String id,
        String type,
        int order,
        Map<String, Object?> data,
      ) => {
        'id': id,
        'block_type': type,
        'block_data': data,
        'is_visible': true,
        'order_index': order,
      };
      final blocks = [
        hero('b-hero', 'Portada'),
        row('b-logos', 'brandLogos', 1, {
          'title': 'MARCAS',
          'contentScale': 1.7,
          // A height saved by the old edge moves nothing any more.
          'blockHeight': 510,
          'brands': [
            {'name': 'Uno', 'imageUrl': 'https://example.invalid/1.png'},
          ],
        }),
        row('b-cats', 'categoryGrid', 2, {'title': 'Categorías'}),
        row('b-ribbon', 'gallery', 3, {
          'layout': 'ribbon',
          'contentScale': 0.2,
        }),
        row('b-collage', 'gallery', 4, {
          'layout': 'collage',
          'contentScale': 1.5,
        }),
        row('b-text', 'text', 5, {'content': 'Un párrafo', 'contentScale': 2}),
        row('b-faq', 'faq', 6, {
          'title': 'Preguntas',
          'blockHeight': 900,
          'items': const <Object?>[],
        }),
        row('b-cta', 'cta', 7, {'title': 'Agenda', 'blockHeight': 420}),
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
        'settings': const <String, Object?>{},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      String wrapper(String id) =>
          RegExp('<div[^>]*data-block-id="$id"[^>]*>').firstMatch(html)![0]!;

      // The logos: 1.7 times their size, and no height of the block's.
      expect(wrapper('b-logos'), contains('--cs:1.7'));
      expect(wrapper('b-logos'), contains('data-vb-size="scale"'));
      expect(wrapper('b-logos'), isNot(contains('min-height')));
      expect(wrapper('b-logos'), isNot(contains('minh')));
      // The design's own size writes nothing.
      expect(wrapper('b-cats'), contains('data-vb-size="scale"'));
      expect(wrapper('b-cats'), isNot(contains('--cs')));
      // A ribbon keeps its text beside its photos: never under 0.6.
      expect(wrapper('b-ribbon'), contains('--cs:0.6'));
      // A text and a list of questions too (owner, 2026-12-10: «todo debe
      // ser ajustable»).
      expect(wrapper('b-text'), contains('--cs:2'));
      for (final id in ['b-text', 'b-faq', 'b-cta']) {
        expect(wrapper(id), contains('data-vb-size="scale"'), reason: id);
      }
      // A collage is a composition of fixed proportions.
      expect(wrapper('b-collage'), contains('data-vb-size="auto"'));
      expect(wrapper('b-collage'), isNot(contains('--cs')));
      // What a block holds is enlarged as a whole (`.zw`) in the same
      // column and with the same margins; a ribbon by its own stylesheet,
      // and a block that fills a height is not.
      final magnified = RegExp(r'class="[^"]*\bzm\b');
      for (final id in ['b-logos', 'b-cats', 'b-text', 'b-faq', 'b-cta']) {
        expect(wrapper(id), contains(magnified), reason: id);
      }
      for (final id in ['b-hero', 'b-ribbon', 'b-collage']) {
        expect(wrapper(id), isNot(contains(magnified)), reason: id);
      }
      for (final id in ['b-faq', 'b-text', 'b-logos']) {
        expect(wrapper(id), isNot(contains('min-height')), reason: id);
      }
      // A band with a ground of its own keeps its height, and its handle.
      expect(wrapper('b-cta'), contains('min-height:420px'));
      expect(wrapper('b-hero'), isNot(contains('data-vb-size')));

      // The whole content, in the same column: a length of the page's own
      // (the margins, the column) is divided by what it is drawn at.
      for (final rule in [
        '.blk.zm{--cz:var(--cs,1)}',
        '.zw{zoom:var(--cz,1)}',
        '--rb-h:calc(620px * var(--cs,1))',
      ]) {
        expect(html, contains(rule), reason: rule);
      }
      // A carousel that goes with its composition stops at the height its
      // slides are designed in; their layers go by the smaller of the
      // width's scale and the height's, their ground by the width's alone,
      // centered on what the height leaves of it; the counter with them.
      for (final rule in [
        '.blk.car-fit{--chw:var(--chd);--chx:var(--cxd,99999);'
            'height:min(calc(var(--chh) * 1px),calc(var(--chx) * 1px),'
            'calc(var(--chh) * 100vw / var(--chw)),'
            'calc(var(--chx) * 100vw / var(--chw)))}',
        '@media (max-width:599.98px){.blk.car-fit{--chw:var(--chm);'
            '--chx:var(--cxm,99999)}}',
        '.cnv{position:absolute;inset:0;container:cnv/size;overflow:hidden}',
        '.cnv-set.fit{--s:min(var(--sw),100cqh / var(--dh))}',
        '.cnv-set.fit>.cl-g{--s:var(--sw);',
        'min(0px,(100cqh - var(--dh) * var(--s)) / 2))}',
        '.car{position:relative;height:100%;overflow:hidden;'
            'container:car/size}',
        '--s:min(100cqw / var(--dw),100cqh / var(--dh,.001),1px)',
      ]) {
        expect(html, contains(rule), reason: rule);
      }
      // The pages of logos follow the row's box, and the gap between them.
      expect(html, contains('new ResizeObserver(layout);ro.observe(track)'));

      // The page's edge: the content's size where the server says so, the
      // height where the block fills one, nothing on a block as tall as its
      // content. An editor that still sends a height for these families
      // gets no handle that this server would not draw.
      for (final piece in [
        "var size = pick.target.getAttribute('data-vb-size');",
        "if (meta.scale && size === 'scale') {",
        "handle('vb-edge', 'Tamaño del contenido'",
        "} else if (meta.height && !size) {",
        "send('vbDraftScale', [s.id, phase, v]",
        "s.el.style.setProperty('--cs', String(s.to));",
        "el.style.removeProperty('--cs');",
        "chipText(edge.firstChild, 'Tamaño ' + Math.round(zv * 100) + ' %'",
      ]) {
        expect(html, contains(piece), reason: piece);
      }
      // The space above and below is the margins' own.
      expect(html, contains("handle('vb-pad', 'Margen de arriba'"));
      expect(html, contains("'Margen arriba ' : 'Margen abajo '"));
    });

    test('the handles show under the pointer, not always: no striped bands, '
        'and the page tells the editor which pointer to show', () async {
      // Owner, 2026-12-10: «¿qué es esa mierda de esos márgenes rayados que
      // genera?». The bands of a picked block were always striped. On the
      // Mac app the native view gets no pointer moves: the editor tells the
      // page where the pointer is (`vbDraftHover`) and the page marks what
      // is under it (`vb-hov`) and answers its pointer.
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': [hero('b-hero', 'Portada')],
        'settings': const <String, Object?>{},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, isNot(contains('--vb-hatch')));
      // And what is dragged over it from «Agregar», whose pointer is the
      // editor's: the page answers where it would land.
      expect(html, contains('window.vbDraftDrop = function'));
      // At rest a band draws nothing; it is tinted under the pointer or
      // while held, never striped.
      expect(
        html,
        contains(
          '.vb-pad,.vb-gap{position:absolute;left:0;right:0;box-sizing:border-box;pointer-events:auto;cursor:ns-resize;z-index:1}',
        ),
      );
      expect(
        RegExp(
          r'\.vb-(pad|gap)[^{]*\{[^}]*repeating-linear-gradient',
        ).hasMatch(html),
        isFalse,
      );
      expect(html, contains('.vb-edge.vb-hov::after'));
      expect(html, contains('.vb-pad.vb-hov'));
      expect(html, contains('function hoverChrome(node)'));
      expect(html, contains('return cursorAt(node);'));
      // The edge's zone is wide enough for a pointer: 18 px.
      expect(
        html,
        contains(
          '.vb-edge{position:absolute;left:0;right:0;bottom:-9px;height:18px;',
        ),
      );
    });

    test('its texts name the field they draw, so the operator writes them '
        'where they are; a visitor never sees the names', () async {
      final blocks = [
        {
          ...hero('b-hero', 'Portada'),
          'block_data': {'title': 'Portada', 'subtitle': 'Taller'},
        },
        {
          'id': 'b-faq',
          'block_type': 'faq',
          'block_data': {
            'title': 'Preguntas',
            // An entry that is not an item is skipped, and the editor
            // addresses the others by where they are stored.
            'items': [
              {'question': '¿Arman?', 'answer': 'Sí'},
              'no es una pregunta',
              {'question': '¿Despachan?', 'answer': 'A todo Chile'},
            ],
          },
          'is_visible': true,
          'order_index': 1,
        },
        {
          'id': 'b-ft',
          'block_type': 'features',
          'block_data': {
            'title': 'Por qué',
            'items': [
              {'title': 'Rápido', 'description': 'En el día'},
            ],
          },
          'is_visible': true,
          'order_index': 2,
        },
        {
          'id': 'b-cta',
          'block_type': 'cta',
          'block_data': {'title': 'Agenda', 'description': 'Hoy mismo'},
          'is_visible': true,
          'order_index': 3,
        },
        {
          'id': 'b-text',
          'block_type': 'text',
          'block_data': {'text': 'Un párrafo'},
          'is_visible': true,
          'order_index': 4,
        },
        {
          'id': 'b-car',
          'block_type': 'carousel',
          'block_data': {
            // Loading drops what is not a slide, in the editor's document
            // as here (`normalizeWebsiteBlockData`): the positions agree.
            'slides': [
              {'title': 'Primera', 'subtitle': 'Uno'},
              7,
              {'title': 'Segunda', 'subtitle': 'Dos'},
            ],
          },
          'is_visible': true,
          'order_index': 5,
        },
        {
          'id': 'b-off',
          'block_type': 'text',
          'block_data': {'text': 'Guardado para después'},
          'is_visible': false,
          'order_index': 6,
        },
        {
          'id': 'b-desk',
          'block_type': 'text',
          'block_data': {
            'text': 'Sólo en escritorio',
            'visibility': {'mobile': false},
          },
          'is_visible': true,
          'order_index': 7,
        },
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
      });
      expect(status, 200);
      final html = answer['html'] as String;

      for (final field in [
        'title',
        'subtitle',
        'question@items#0',
        'answer@items#2',
        'title@features,items#0',
        'description@features,items#0',
        'subtitle,description',
        'text',
        'title@slides#1',
        'subtitle@slides#0',
      ]) {
        expect(html, contains('data-edit-text="$field"'), reason: field);
      }
      expect(html, isNot(contains('data-edit-text="answer@items#1"')));
      expect(html, isNot(contains('data-edit-text="title@slides#2"')));
      expect(html, contains('window.vbDraftEditing = function'));
      // A finger ends the writing with «Listo» or ✕, and a phone's keyboard
      // shrinking the window never leaves the text under the fixed header
      // (Android, 2026-10-08).
      expect(html, contains("'data-end': 'keep'"));
      expect(html, contains("'data-end': 'drop'"));
      expect(html, contains('settling = setTimeout(keepWriting, 250)'));
      expect(html, contains('style.scrollPaddingTop = (cover() + 12)'));
      expect(html, contains('if (TOUCH) range.collapse(false);'));
      expect(html, contains('top:var(--vb-badge,8px)'));
      expect(html, contains('.chat-fab{display:none!important}'));
      // A block hidden from the store stays in the draft, veiled and named
      // «Oculto» as on the canvas, so it can be picked and shown again.
      expect(
        RegExp(r'data-block-id="b-off"[^>]*data-hidden').hasMatch(html),
        isTrue,
      );
      expect(html, contains('Guardado para después'));
      expect(
        RegExp(r'data-block-id="b-text"[^>]*data-hidden').hasMatch(html),
        isFalse,
      );
      // Hidden only on a phone: drawn as the store does on the wider bands,
      // veiled «en este tamaño» on the phone's (the canvas edits it there).
      final desk = RegExp(
        r'data-block-id="b-desk"[^>]*',
      ).allMatches(html).map((m) => m[0]!).toList();
      expect(desk.length, 2);
      expect(desk.where((tag) => tag.contains('data-hidden="aqui"')).length, 1);
      expect(desk.where((tag) => !tag.contains('data-hidden')).length, 1);
      // «Vista previa» is the store: no hidden block, nothing veiled.
      final (_, previewAnswer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
        'preview': true,
      });
      final preview = previewAnswer['html'] as String;
      expect(preview, isNot(contains('Guardado para después')));
      expect(RegExp(r'<div[^>]*data-hidden').hasMatch(preview), isFalse);
      expect(preview, contains('Sólo en escritorio'));
      // Nothing of the editor's is in it: it answers as a visit would.
      expect(preview, isNot(contains('data-block-id')));
      // The carousel stays on its slide while the operator edits it.
      expect(html, isNot(contains('data-interval')));

      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final visit = await public.readAsString();
      expect(visit, contains('Despachan'));
      expect(visit, isNot(contains('data-edit-text')));
      expect(visit, isNot(contains('vbDraftEditing')));
      expect(visit, isNot(contains('.chat-fab{display:none!important}')));
      expect(visit, isNot(contains('Guardado para después')));
      // The store draws it only where it shows it.
      expect(
        RegExp(r'data-block="text"[^>]*data-bands').hasMatch(visit),
        isTrue,
      );
      expect(visit, contains('data-interval="5000"'));
    });

    test('its buttons name the block button they draw, so the operator '
        'edits them where they are; a visitor never sees the names', () async {
      final blocks = [
        {
          ...hero('b-hero', 'Portada'),
          'block_data': {
            'title': 'Portada',
            'ctaText': 'Agendar',
            'ctaLink': '/contacto',
          },
        },
        {
          'id': 'b-cta',
          'block_type': 'cta',
          'block_data': {
            'title': 'Agenda',
            'buttonText': 'Escríbenos',
            'buttonLink': '/contacto',
            'secondaryText': 'Cómo llegar',
            'secondaryLink': '/productos',
          },
          'is_visible': true,
          'order_index': 1,
        },
        {
          'id': 'b-pr',
          'block_type': 'pricing',
          'block_data': {
            'title': 'Planes',
            'plans': [
              {
                'name': 'Básica',
                'price': r'$24.990',
                'ctaText': 'Agendar',
                'ctaLink': '/contacto',
              },
              {
                'name': 'Full',
                'price': r'$70.000',
                'ctaText': 'Agendar full',
                'ctaLink': '/contacto',
              },
            ],
          },
          'is_visible': true,
          'order_index': 2,
        },
        {
          'id': 'b-btn',
          'block_type': 'button',
          'block_data': {'label': 'Ver tienda', 'link': '/productos'},
          'is_visible': true,
          'order_index': 3,
        },
        {
          'id': 'b-car',
          'block_type': 'carousel',
          'block_data': {
            'slides': [
              {
                'title': 'Primera',
                'ctaText': 'Comprar',
                'ctaLink': '/productos',
              },
            ],
          },
          'is_visible': true,
          'order_index': 4,
        },
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
      });
      expect(status, 200);
      final html = answer['html'] as String;
      for (final spec in [
        'hero',
        'cta',
        'ctaSecondary',
        'plan#0',
        'plan#1',
        'button',
        'slide#0',
      ]) {
        expect(html, contains('data-edit-button="$spec"'), reason: spec);
      }
      // The button owns its label: the label is not a text of its own.
      expect(html, isNot(contains('data-edit-text="buttonText"')));
      expect(html, isNot(contains('data-edit-text="secondaryText"')));
      expect(html, contains("send('vbDraftButton'"));

      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final visit = await public.readAsString();
      expect(visit, contains('Agendar full'));
      expect(visit, isNot(contains('data-edit-button')));
      expect(visit, isNot(contains('vbDraftButton')));
    });

    test('its header and its footer have handles for their sizes, a button '
        'is drawn as the editor left it and the words of a hero grow with '
        'its height', () async {
      final blocks = [
        {
          'id': 'b-hero',
          'block_type': 'hero',
          'block_data': {
            'title': 'Portada',
            'subtitle': '',
            'ctaText': 'Agendar',
            'ctaLink': '/contacto',
            'blockHeight': 520,
            'contentScale': 1.3,
            'actionLook': {'scale': 1.5, 'width': 300, 'fill': '#C5202B'},
          },
          'is_visible': true,
          'order_index': 0,
        },
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
        'settings': const <String, Object?>{'header_height': '90'},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      String tag(String pattern) => RegExp(pattern).firstMatch(html)![0]!;

      final header = tag(r'<header class="top[^>]*>');
      expect(header, contains('data-block-id="header"'));
      expect(header, contains('&quot;header_height&quot;'));
      expect(header, contains('&quot;header_logo_height_narrow&quot;'));
      final footer = tag(r'<footer class="foot[^>]*>');
      expect(footer, contains('&quot;footer_gap&quot;'));
      // The draft's own setting, before it is saved.
      expect(html, contains('--hd-h:90px'));

      final block = tag(
        r'<div id="[^"]*" class="blk[^>]*data-block-id="b-hero"[^>]*>',
      );
      expect(block, contains('data-vb-grows'));
      expect(block, isNot(contains('data-vb-size')));
      expect(block, contains('height:520px'));
      expect(block, contains('--cs:1.30'));
      final button = tag(r'<a class="w-btn[^>]*data-edit-button="hero"[^>]*>');
      expect(
        button,
        contains(
          'style="zoom:1.5;width:200px;max-width:100%;'
          'box-sizing:border-box;--bk:#C5202B"',
        ),
      );

      // A visitor's page draws the same and carries none of the marks.
      final visit = await (await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      )).readAsString();
      expect(visit, contains('--cs:1.30'));
      expect(visit, contains('zoom:1.5;width:200px'));
      expect(visit, isNot(contains('data-vb-grows')));
      expect(visit, isNot(contains('data-vb-measures')));
    });

    test(
      'its canvas layers name the slide and the layer they draw, so a '
      'click picks them in the panel; a visitor never sees the names',
      () async {
        final blocks = [
          {
            'id': 'b-car',
            'block_type': 'carousel',
            'block_data': {
              'slides': [
                {'title': 'Primera', 'subtitle': 'Uno'},
                {
                  'title': 'Cámaras',
                  'elements': [
                    {
                      'id': 'cam_title',
                      'type': 'text',
                      'text': 'CÁMARAS',
                      'x': 80,
                      'y': 120,
                      'w': 600,
                      'h': 90,
                    },
                    {
                      'id': 'cam_rule',
                      'type': 'shape',
                      'x': 80,
                      'y': 230,
                      'w': 120,
                      'h': 4,
                    },
                    // Words that ask the catalog for a price it cannot
                    // give: the store leaves them out, the draft keeps
                    // their box so the layer can be picked and fixed.
                    {
                      'id': 'cam_price',
                      'type': 'text',
                      'text': 'Desde {precio}',
                      'priceProductIds': ['agotada'],
                      'x': 80,
                      'y': 260,
                      'w': 300,
                      'h': 40,
                    },
                    {
                      'id': 'cam_buy',
                      'type': 'button',
                      'label': 'Comprar por {precio}',
                      'link': '/productos',
                      'x': 80,
                      'y': 320,
                      'w': 300,
                      'h': 48,
                    },
                  ],
                },
              ],
            },
            'is_visible': true,
            'order_index': 0,
          },
        ];
        final (status, answer, _) = await draft(_FakeReads(), {
          'page': {'home': true},
          'blocks': blocks,
        });
        expect(status, 200);
        final html = answer['html'] as String;
        expect(html, contains('data-canvas-slide="1"'));
        expect(html, contains('data-layer="cam_title"'));
        expect(html, contains('data-layer="cam_rule"'));
        expect(
          html,
          contains(
            RegExp(r'class="cl cl-text unpriced"[^>]*data-layer="cam_price"'),
          ),
        );
        expect(
          html,
          contains(
            RegExp(r'class="cl cl-btn unpriced"[^>]*data-layer="cam_buy"'),
          ),
        );
        expect(html, contains('.cl.unpriced::after{content:"Sin precio'));
        expect(html, isNot(contains('Desde {precio}')));
        expect(html, contains("send('vbDraftLayer'"));
        // The picked layer moves and resizes in the page, written by the
        // editor when the drag ends, and lands as the canvas lands it: the
        // slide's grid and pull, lines on what it lined up with.
        expect(html, contains("send('vbDraftLayerDrag'"));
        expect(html, contains('window.vbDraftLayered = function'));
        expect(html, contains('data-grid="8" data-pull="6"'));
        expect(html, isNot(contains('data-pull="6" data-bleed')));
        expect(html, contains("'vb-guide vb-guide-'"));
        // The keys of the canvas: the page's own, or the editor's when it
        // holds the keyboard (macOS).
        expect(html, contains('window.vbDraftKey = function'));
        // Its rotation handle, as the canvas's.
        expect(html, contains("layerTurn.className = 'vb-rot'"));
        expect(html, contains("send('vbDraftLayerCommand'"));
        // A finger moves them too (pointer events), and only the picked
        // layer and the handles keep the finger from scrolling the page.
        expect(html, contains("addEventListener('pointerdown'"));
        expect(html, isNot(contains("addEventListener('mousemove'")));
        expect(
          html,
          contains(
            '[data-vb-touch],.vb-grip,.vb-side,.vb-rot,.vb-edge,.vb-pad,.vb-gap,'
            '.vb-wid,.vb-seam,.vb-chip,.vb-bar b[data-grip]{touch-action:none}',
          ),
        );
        final preview = Platform.environment['DRAFT_PREVIEW_OUT'];
        if (preview != null) File(preview).writeAsStringSync(html);

        final public = await _get(
          _FakeReads(
            homeRow: {
              'id': 'home-row',
              'slug': 'inicio',
              'title': 'Inicio',
              'is_published': true,
              'website_blocks': blocks,
            },
          ),
          '/_html/',
        );
        final visit = await public.readAsString();
        expect(visit, contains('CÁMARAS'));
        expect(visit, isNot(contains('unpriced')));
        expect(visit, isNot(contains('{precio}')));
        expect(visit, isNot(contains('Comprar por')));
        expect(visit, isNot(contains('data-layer')));
        expect(visit, isNot(contains('data-canvas-slide')));
        expect(visit, isNot(contains('data-grid')));
        expect(visit, isNot(contains('vb-guide')));
      },
    );

    test('its photos name the block photo they draw, so the operator '
        'replaces them where they are; a visitor never sees the names', () async {
      final blocks = [
        {
          'id': 'b-gal',
          'block_type': 'gallery',
          'block_data': {
            'title': 'Galería',
            'images': [
              {'imageUrl': 'https://img.test/a.jpg', 'caption': 'Taller'},
              {'imageUrl': 'https://img.test/b.jpg'},
            ],
          },
          'is_visible': true,
          'order_index': 0,
        },
        {
          'id': 'b-team',
          'block_type': 'team',
          'block_data': {
            'title': 'Equipo',
            'members': [
              {'name': 'Ana', 'role': 'Mecánica'},
            ],
          },
          'is_visible': true,
          'order_index': 1,
        },
        // Backgrounds are photos of their own since 2026-12-10.
        {
          'id': 'b-hero',
          'block_type': 'hero',
          'block_data': {
            'title': 'Portada',
            'imageUrl': 'https://img.test/h.jpg',
            'focalPointY': 0.4,
          },
          'is_visible': true,
          'order_index': 2,
        },
        {
          'id': 'b-car',
          'block_type': 'carousel',
          'block_data': {
            'slides': [
              {'title': 'Uno', 'imageUrl': 'https://img.test/s1.jpg'},
              {'title': 'Dos', 'imageUrl': 'https://img.test/s2.jpg'},
            ],
          },
          'is_visible': true,
          'order_index': 3,
        },
        {
          'id': 'b-cta',
          'block_type': 'cta',
          'block_data': {
            'title': 'Agenda',
            'backgroundImage': 'https://img.test/c.jpg',
          },
          'is_visible': true,
          'order_index': 4,
        },
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
      });
      expect(status, 200);
      final html = answer['html'] as String;
      for (final spec in [
        'gallery#0',
        'gallery#1',
        'team#0',
        'hero',
        'slide#0',
        'slide#1',
        'cta',
      ]) {
        expect(html, contains('data-edit-image="$spec"'), reason: spec);
      }
      expect(html, contains("send('vbDraftImage'"));
      // The picked block by key and by its context menu (stage 4).
      for (final part in [
        "{ d: 'duplicate', D: 'duplicate', c: 'copy', C: 'copy', v: 'paste', V: 'paste' }",
        "{ ArrowUp: 'up', ArrowDown: 'down' }",
        "{ Delete: 'delete', Backspace: 'delete', ArrowUp: 'previous', ArrowDown: 'next', Escape: 'unpick' }",
        "document.addEventListener('contextmenu', function (event) {",
        "row('delete', 'Eliminar', 'Supr', false, true)",
      ]) {
        expect(html, contains(part), reason: part);
      }
      // The photo's session: its bar, its framing dragged over it and
      // written once on release, its description, a file dropped on it.
      for (final part in [
        'window.vbDraftImaging = function',
        'window.vbDraftImagePicked = function',
        'window.vbDraftImaged = function',
        "photoMessage(pic, 'focal', { x: p.x, y: p.y });",
        "photoMessage(pic, 'alt', value);",
        "photoMessage(d, 'file', { name: file.name, data: reader.result });",
        "'vbDraftImaging', 'vbDraftImagePicked', 'vbDraftImaged'",
        '<b>Soltar para reemplazar</b>',
      ]) {
        expect(html, contains(part), reason: part);
      }

      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final visit = await public.readAsString();
      expect(visit, contains('https://img.test/a.jpg'));
      expect(visit, isNot(contains('data-edit-image')));
    });

    test('the cards of its lists say their list, where each is stored and its '
        'name, so the operator moves, copies, deletes or adds one where it '
        'is; a visitor never sees them', () async {
      Map<String, Object?> row(
        String id,
        String type,
        int order,
        Map<String, Object?> data,
      ) => {
        'id': id,
        'block_type': type,
        'block_data': data,
        'is_visible': true,
        'order_index': order,
      };
      final blocks = [
        row('b-faq', 'faq', 0, {
          'title': 'Preguntas',
          'items': [
            {'question': '¿Arman bicis?', 'answer': 'Sí.'},
            {'question': '¿Hacen envíos?', 'answer': 'Sí.'},
          ],
        }),
        row('b-feat', 'features', 1, {
          'title': 'Por qué',
          'features': [
            {'title': 'Taller propio', 'description': 'Uno'},
          ],
        }),
        row('b-stats', 'stats', 2, {
          'metrics': [
            {'value': '12', 'label': 'Años'},
          ],
        }),
        row('b-serv', 'services', 3, {
          'services': [
            {'title': 'Mantención', 'price': '\$20.000'},
          ],
        }),
        row('b-plans', 'pricing', 4, {
          'plans': [
            {'name': 'Básico', 'price': '\$10.000'},
          ],
        }),
        row('b-quotes', 'testimonials', 5, {
          'showGoogleRating': false,
          'testimonials': [
            {'comment': 'Muy bien', 'name': 'Cliente'},
          ],
        }),
        row('b-gal', 'gallery', 6, {
          'images': [
            {'imageUrl': 'https://img.test/a.jpg', 'caption': 'Taller'},
          ],
        }),
        row('b-team', 'team', 7, {
          'members': [
            {'name': 'Mecánico', 'role': 'Taller'},
          ],
        }),
        // Large cards are drawn first whatever their stored order.
        row('b-grid', 'categoryGrid', 8, {
          'categories': [
            for (final (name, size) in [
              ('Accesorios', 'medium'),
              ('Ruedas', 'large'),
              ('Frenos', 'medium'),
              ('Transmisión', 'large'),
            ])
              {
                'title': name,
                'size': size,
                'imageUrl': 'https://img.test/$name.jpg',
                'link': '/productos',
              },
          ],
        }),
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
      });
      expect(status, 200);
      final html = answer['html'] as String;
      for (final (spec, name) in [
        ('items#0', '¿Arman bicis?'),
        ('items#1', '¿Hacen envíos?'),
        ('features#0', 'Taller propio'),
        ('metrics#0', '12'),
        ('services#0', 'Mantención'),
        ('plans#0', 'Básico'),
        ('testimonials#0', 'Cliente'),
        ('images#0', 'Taller'),
        ('members#0', 'Mecánico'),
      ]) {
        expect(
          html,
          matches(
            RegExp(
              'data-edit-item="${RegExp.escape(spec)}"'
              '[^>]*data-item-name="${RegExp.escape(name)}"',
            ),
          ),
          reason: spec,
        );
      }
      // The grid's cards: their group, how many of it a wide window shows,
      // and no new card after a large one (it would land among the rest).
      final grid =
          RegExp(
                r'data-edit-item="categories#(\d)"[^>]*'
                r'data-item-group="(\w+)" data-item-room="(\d)"'
                r'( data-item-adds="no")?',
              )
              .allMatches(html)
              .map((m) => '${m[1]} ${m[2]} ${m[3]}${m[4] == null ? '' : ' no'}')
              .toList();
      expect(grid, [
        '1 large 2 no',
        '3 large 2 no',
        '0 medium 4',
        '2 medium 4',
      ]);
      // The page script: the card bar, its «+», the drag and its answer.
      for (final part in [
        "send('vbDraftItem', [id, spec, action, token, to || null],",
        "cardAct(d.el, 'move', { index: storedOf(d.to.el), side: d.to.before ? 'before' : 'after' });",
        'window.vbDraftListed = function (token, ok) {',
        "'vbDraftImaged', 'vbDraftListed', 'vbDraftValued'];",
        "copy.disabled = !room;",
        // One place with the arrows; a copy of the card under the pointer.
        "'<button type=\"button\" data-item=\"prev\">",
        "prev.title = row ? 'Mover a la izquierda' : 'Subir';",
        "copy.classList.add('vb-icopy');",
        "card.getAttribute('data-item-adds') !== 'no'",
      ]) {
        expect(html, contains(part), reason: part);
      }

      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final visit = await public.readAsString();
      expect(visit, contains('¿Arman bicis?'));
      for (final mark in [
        'data-edit-item',
        'data-item-name',
        'data-item-group',
        'data-item-room',
        'data-item-adds',
      ]) {
        expect(visit, isNot(contains(mark)), reason: mark);
      }
    });

    test('its layers say how they are drawn from their value, and a hero '
        'where its words sit; a visitor sees only the drawing', () async {
      Map<String, Object?> row(
        String id,
        String type,
        int order,
        Map<String, Object?> data,
      ) => {
        'id': id,
        'block_type': type,
        'block_data': data,
        'is_visible': true,
        'order_index': order,
      };
      final blocks = [
        row('b-hero', 'hero', 0, {
          'title': 'Portada',
          'imageUrl': 'https://img.test/h.jpg',
          'overlayOpacity': 0.6,
          'showOverlay': false,
          'alignment': 'left',
          'verticalAlignment': 'top',
        }),
        row('b-car', 'carousel', 1, {
          'slides': [
            {'title': 'Uno', 'imageUrl': 'https://img.test/s1.jpg'},
          ],
        }),
        row('b-cta', 'cta', 2, {
          'title': 'Agenda',
          'backgroundImage': 'https://img.test/c.jpg',
          'overlayOpacity': 0,
        }),
        row('b-vid', 'videoBanner', 3, {
          'title': 'Video',
          'imageUrl': 'https://img.test/v.jpg',
        }),
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
      });
      expect(status, 200);
      final html = answer['html'] as String;
      // A layer turned off (or at zero) is there in the draft, invisible,
      // for its «Capa» to be dragged into view.
      expect(
        html,
        contains(
          'class="hero-ov" style="background:linear-gradient('
          'rgb(0 0 0 / 0),rgb(0 0 0 / 0))" data-vb-veil="background:'
          'linear-gradient(rgb(0 0 0 / {0.5}),rgb(0 0 0 / {0.8}))"',
        ),
      );
      expect(
        html,
        contains(
          'data-vb-veil="background:linear-gradient('
          'rgb(0 0 0 / {0.4}),rgb(0 0 0 / {0.7}))" data-vb-veil-for="slides#0"',
        ),
      );
      expect(
        html,
        contains('class="ct-ov" style="opacity:0" data-vb-veil="opacity:{1}"'),
      );
      expect(
        html,
        contains(
          'data-vb-veil="background:linear-gradient('
          'rgb(0 0 0 / {0.3}),rgb(0 0 0 / {1}))"',
        ),
      );
      expect(html, contains('data-align="start" data-valign="start"'));
      // Its inset at the top, under a padding set, and clear of the header
      // floating over the home's first block.
      for (final rule in [
        '.hero-in[data-valign=start]{padding-top:var(--sp-t,64px)}',
        'header.top.over~main .blocks>.blk:first-child '
            '.hero-in[data-valign=start]{padding-top:calc(var(--sp-t,64px) + '
            'var(--top-h,56px))}',
        '@container (max-width:599.98px){.hero-in[data-valign=start]'
            '{padding-top:var(--sp-t,40px)}',
      ]) {
        expect(html, contains(rule), reason: rule);
      }
      // The page's menus and their answer.
      for (final part in [
        "sendValue('veil', +range.value, item);",
        "if (tone) sendValue('tone', tone);",
        "x.setAttribute('data-bmenu', name);",
        "'vbDraftListed', 'vbDraftValued'];",
      ]) {
        expect(html, contains(part), reason: part);
      }

      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final visit = await public.readAsString();
      expect(visit, contains('data-valign="start"'));
      expect(visit, isNot(contains('data-vb-veil')));
      expect(visit, isNot(contains('class="hero-ov"')));
      expect(visit, isNot(contains('class="ct-ov"')));
    });

    test('a Text marks the element its width is drawn on, for its sides to '
        'be dragged as the server draws them; a visitor sees only the '
        'drawing', () async {
      final blocks = [
        {
          'id': 't-1',
          'block_type': 'text',
          'block_data': {
            'text': 'La cadena no se estira',
            'preset': 'paragraph',
            'maxWidth': 640,
          },
          'is_visible': true,
          'order_index': 0,
        },
      ];
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'home': true},
        'blocks': blocks,
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(
        RegExp(
          r'<p class="[^"]*txt paragraph"[^>]*'
          r'style="width:min\(calc\(640px / var\(--cz,1\)\),100%\)"'
          r'[^>]*data-vb-width=""',
        ).hasMatch(html),
        isTrue,
      );
      // The page draws a drag as the server draws the value, and the editor
      // hears it once, when it ends.
      for (final part in [
        "s.txt.style.width = 'min(calc(' + s.to + 'px / var(--cz,1)),100%)';",
        "send('vbDraftWidth', [s.id, phase, v],",
        "handle('vb-wid', 'Ancho del texto, lado derecho', tip, 'width', 'right');",
        '@media (max-width:599.98px){.vb-wid,.vb-wbox,.vb-wghost{display:none!important}}',
        "var list = [640, 800, 1000], def = meta.width['default'];",
      ]) {
        expect(html, contains(part), reason: part);
      }
      // `vb-in` is the video banner's: the page's classes keep clear of it.
      expect(html, isNot(contains("classList.add('vb-in')")));

      final public = await _get(
        _FakeReads(
          homeRow: {
            'id': 'home-row',
            'slug': 'inicio',
            'title': 'Inicio',
            'is_published': true,
            'website_blocks': blocks,
          },
        ),
        '/_html/',
      );
      final visit = await public.readAsString();
      expect(visit, contains('width:min(calc(640px / var(--cz,1)),100%)'));
      expect(visit, isNot(contains('data-vb-width')));
    });

    test('the home named by its row, as the editor names it', () async {
      final reads = _FakeReads(
        homeRow: {
          'id': 'home-row',
          'slug': 'inicio',
          'title': 'Inicio',
          'is_published': true,
          'website_blocks': [hero('saved', 'Portada guardada')],
        },
      );
      final (status, answer, _) = await draft(reads, {
        'path': '/',
        'page': {'slug': 'inicio'},
        'blocks': [hero('b2', 'Segunda'), hero('b1', 'Primera', order: 1)],
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, isNot(contains('Portada guardada')));
      // In the draft's order.
      expect(html.indexOf('Segunda'), lessThan(html.indexOf('Primera')));
      // Another page is not the home's draft.
      final (_, other, _) = await draft(reads, {
        'path': '/',
        'page': {'slug': 'nosotros'},
        'blocks': [hero('b3', 'Otra página')],
      });
      expect(other['html'], contains('Portada guardada'));
      expect(other['html'], isNot(contains('OTRA PÁGINA')));
    });

    test('a page the editor creates, by its slug', () async {
      final (status, answer, _) = await draft(_FakeReads(), {
        'page': {'slug': 'Nosotros', 'title': 'Nosotros'},
        'blocks': [hero('b1', 'Quiénes somos')],
      });
      expect(status, 200);
      expect(answer['html'], contains('Quiénes somos'));
      expect(answer['html'], contains('data-block-id="b1"'));
    });

    test('the guides\' index page is drawn as the store draws /guias: the '
        'list, then its drafted blocks', () async {
      final reads = _FakeReads(
        editorPages: {
          'guias': {
            'id': 'idx',
            'slug': 'guias',
            'title': 'Guías del taller',
            'is_published': true,
            'website_blocks': <Object?>[],
          },
          'frenos': {
            'id': 'g-frenos',
            'slug': 'frenos',
            'title': 'Frenos que no frenan',
            'template': 'blog',
            'is_published': true,
            'published_at': '2026-10-09T12:00:00Z',
            'website_blocks': <Object?>[],
          },
        },
      );
      final (status, answer, _) = await draft(reads, {
        'path': '/pagina/guias',
        'page': {'slug': 'guias'},
        'blocks': [hero('b-cta', 'Escríbenos')],
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, contains('href="/guias/frenos"'));
      expect(html, contains('data-block-id="b-cta"'));
      expect(
        html.indexOf('data-block-id="b-cta"'),
        greaterThan(html.indexOf('href="/guias/frenos"')),
      );
    });

    test('only someone who may save the site gets a draft', () async {
      final body = {
        'page': {'home': true},
        'blocks': [hero('b1', 'x')],
      };
      var reads = _FakeReads(canEdit: false);
      expect((await draft(reads, body)).$2, {'state': 'forbidden'});
      expect(reads.requested, ['can edit']);
      reads = _FakeReads(canEdit: null);
      expect((await draft(reads, body)).$2, {'state': 'expired'});
      reads = _FakeReads();
      expect((await draft(reads, body, auth: '')).$2, {'state': 'invalid'});
      expect(reads.requested, isEmpty);
      expect(
        (await draft(reads, {
          'page': {'slug': '../etc'},
          'blocks': [],
        })).$2,
        {'state': 'invalid'},
      );
      expect((await draft(_FakeReads(fail: true), body)).$2, {
        'state': 'unavailable',
      });
    });

    test('any public page, drawn from the draft with the visit handler: '
        'a category with its unsaved portada, its sections picked', () async {
      final reads = _FakeReads(products: [_product()]);
      final (status, answer, _) = await draft(reads, {
        'path': '/productos/categoria/componentes',
        'page': {'home': true},
        'blocks': [hero('b-hero', 'Portada')],
        'settings': {
          websiteCatalogPresentationsSettingKey: jsonEncode({
            'items': [
              {
                'category_id': _parent,
                'slug': 'componentes',
                'own_look': true,
                'hero_title': 'Componentes sin guardar',
              },
            ],
          }),
        },
      });
      expect(status, 200);
      expect(answer['status'], 200);
      final html = answer['html'] as String;
      expect(html, contains('Componentes sin guardar'));
      expect(html, contains('data-block-id="catalog:$_parent:hero"'));
      expect(html, contains('data-block-id="catalog:$_parent:list"'));
      expect(html, contains('data-block-id="header"'));
      expect(html, contains('data-block-id="footer"'));
      // Named as the canvas names them, for the editor's marks.
      expect(html, contains('data-block-label="Portada"'));
      expect(html, contains('data-block-label="Encabezado"'));
      // The marks are a layer: the page's own elements keep their layout
      // (a forced `position: relative` took the header off its sticky place).
      expect(html, isNot(contains('[data-block-id]{position:relative}')));
      // The home's draft blocks belong to the home, not to this page.
      expect(html, isNot(contains('data-block-id="b-hero"')));
      expect(html, contains('<meta name="robots" content="noindex,follow"'));
      // The editor's script, once, at the end of the page.
      const script = 'window.vbDraftPicked = function';
      expect(script.allMatches(html), hasLength(1));
      expect(html.indexOf(script), greaterThan(html.indexOf('<footer')));
      // Its title and its heights are worked on the page, as a block's.
      expect(
        html,
        matches(
          RegExp(r'<h1[^>]*data-edit-text="heroTitle"[^>]*data-vb-fmt="[^"]+"'),
        ),
      );
      expect(html, matches(RegExp('class="hero"[^>]*heroHeight')));
      expect(html, matches(RegExp('class="wrap catalog"[^>]*filtersWidth')));
    });

    test('a category draws the template of all of them: its letters and its '
        'sizes, unless it has its own', () async {
      Future<String> category(Map<String, Object?> own) async {
        final (status, answer, _) = await draft(
          _FakeReads(products: [_product()]),
          {
            'path': '/productos/categoria/componentes',
            'page': null,
            'blocks': [],
            'settings': {
              websiteCatalogPresentationsSettingKey: jsonEncode({
                'items': [
                  {
                    'category_id': websiteCategoryTemplatePresentationId,
                    'slug': 'categorias',
                    'letters': {
                      'heroTitle': {'fontSize': 30},
                    },
                    'sizes': {'heroHeight': 240, 'filtersWidth': 300},
                  },
                  {'category_id': _parent, 'slug': 'componentes', ...own},
                ],
              }),
            },
          },
        );
        expect(status, 200);
        return answer['html'] as String;
      }

      final shared = await category({'own_look': false});
      expect(
        shared,
        matches(RegExp('<h1[^>]*style="font-weight:900;font-size:30px')),
      );
      expect(shared, matches(RegExp('class="hero"[^>]*--hero:240px')));
      expect(shared, matches(RegExp('class="wrap catalog"[^>]*--fl-w:300px')));
      final own = await category({'own_look': true, 'hero_size': 'compact'});
      expect(own, isNot(matches(RegExp('<h1[^>]*style="'))));
      expect(own, matches(RegExp('class="hero"[^>]*--hero:125px')));
      expect(own, isNot(contains('--fl-w:300px')));
    });

    test('the heading of a page is written where it is, and looks as every '
        'one of its kind', () async {
      Map<String, dynamic> row(String slug, {String template = 'default'}) => {
        'id': 'page-$slug',
        'slug': slug,
        'title': 'Título guardado',
        'meta_description': 'Bajada guardada.',
        'template': template,
        'is_published': true,
        'website_blocks': [
          {
            'id': 'b-about',
            'block_type': 'about',
            'order_index': 0,
            'is_visible': true,
            'block_data': {'title': 'Identidad', 'content': 'Algo que leer.'},
          },
        ],
      };
      const look = {
        'letters': {
          'pageTitle': {'fontSize': 44},
        },
        'sizes': {'pageWidth': 1300, 'columnWidth': 960},
      };
      Map<String, Object?> settings(String kind) => {
        'page_heading_$kind': jsonEncode(look),
      };
      _FakeReads reads({Map<String, Object?> saved = const {}}) => _FakeReads(
        shell: {
          ..._shell(),
          'settings': {
            ...(_shell()['settings'] as Map<String, dynamic>),
            ...saved,
          },
        },
        policyRows: [row('nosotros')],
        editorPages: {
          'cadena': row('cadena', template: 'blog'),
          'guias': row('guias'),
        },
      );
      for (final (path, slug, kind, width) in [
        ('/nosotros', 'nosotros', 'info', '--po-w:1300px'),
        ('/pagina/cadena', 'cadena', 'guide', '--gd-w:960px'),
        ('/guias', 'guias', 'guides', '--gd-w:960px'),
      ]) {
        final (status, answer, _) = await draft(reads(), {
          'path': path,
          'page': {
            'slug': slug,
            'words': {
              'title': 'Título sin guardar',
              'meta_description': '',
              'is_home': 'true',
            },
          },
          'blocks': const <Object?>[],
          'settings': settings(kind),
        });
        expect(status, 200, reason: path);
        expect(answer['status'], slug == 'nosotros' ? 404 : 200, reason: path);
        if (slug == 'nosotros') continue;
        final html = answer['html'] as String;
        expect(html, contains('data-block-id="page-heading:$kind"'));
        expect(
          html,
          matches(
            RegExp(
              '<h1[^>]*data-edit-text="pageTitle"[^>]*data-vb-fmt="[^"]+"'
              '[^>]*font-size:[^>]*44px[^>]*>Título sin guardar</h1>',
            ),
          ),
          reason: path,
        );
        expect(html, matches(RegExp('<main[^>]*style="[^"]*$width')));
        // A text a person took away is not drawn.
        expect(html, isNot(contains('data-edit-text="pageLead"')));
        expect(html, isNot(contains('class="guide-lead"')));
      }

      // An information page needs something to read to be one.
      final (_, info, _) = await draft(reads(), {
        'path': '/nosotros',
        'page': {
          'slug': 'nosotros',
          'words': {'title': 'Quiénes somos'},
        },
        'blocks': row('nosotros')['website_blocks'],
        'settings': settings('info'),
      });
      final side = RegExp(
        '<div class="pol-side"[^>]*>',
      ).firstMatch(info['html'] as String)![0]!.replaceAll('&quot;', '"');
      expect(side, contains('data-block-id="page-heading:info"'));
      expect(
        [for (final m in RegExp(r'"k":"(\w+)"').allMatches(side)) m[1]],
        ['sideWidth', 'sideGap', 'pageWidth'],
      );
      expect(info['html'], matches(RegExp('<h1[^>]*>Quiénes somos</h1>')));
      expect(
        info['html'],
        matches(RegExp('<p[^>]*data-edit-text="pageLead"[^>]*>Bajada')),
      );

      // A visitor gets how it looks and nothing of the editor.
      final public = await (await _get(
        reads(saved: settings('info')),
        '/nosotros',
      )).readAsString();
      expect(
        public,
        matches(RegExp('<h1 style="[^"]*44px[^"]*">Título guardado</h1>')),
      );
      expect(public, contains('<main id="contenido" style="--po-w:1300px">'));
      expect(public, isNot(contains('page-heading:')));
      expect(public, isNot(contains('data-edit-text')));
    });

    test('the product page with the unsaved template, its sections '
        'picked', () async {
      final reads = _FakeReads(page: _page());
      final (status, answer, _) = await draft(reads, {
        'path': _canonical(),
        'page': {'home': true},
        'blocks': [],
        'settings': {
          websiteProductPageTemplateSettingKey:
              const WebsiteProductPageTemplate(
                addToCartLabel: 'Lo quiero',
              ).encode(),
        },
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, contains('>Lo quiero</span>'));
      expect(html, contains('data-block-id="product-page:buy"'));
      expect(html, contains('data-block-id="product-page:sheet"'));
      expect(html, contains('data-block-id="product-page:related"'));
      // Their texts, in the design's words too, and their sizes.
      for (final text in ['sheetTitle', 'helpTitle', 'helpText']) {
        expect(html, contains('data-edit-text="$text"'));
      }
      expect(html, matches(RegExp('class="product"[^>]*photoWidth')));
      expect(html, matches(RegExp('class="details"[^>]*helpWidth')));
    });

    test('the product page in the letters and the sizes of its '
        'template', () async {
      final (status, answer, _) = await draft(_FakeReads(page: _page()), {
        'path': _canonical(),
        'page': null,
        'blocks': [],
        'settings': {
          websiteProductPageTemplateSettingKey:
              const WebsiteProductPageTemplate(
                helpTitle: '¿Dudas?',
                letters: {
                  'helpTitle': {'bold': true, 'fontSize': 22},
                },
                sizes: {'photoWidth': 50, 'helpWidth': 400},
              ).encode(),
        },
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(
        html,
        matches(
          RegExp('data-edit-text="helpTitle"[^>]*font-size:22px[^>]*>¿Dudas?'),
        ),
      );
      expect(html, matches(RegExp('class="product"[^>]*--pd-ph:50"')));
      expect(html, matches(RegExp('class="details"[^>]*--hp-w:400px')));
    });

    test('an information page with the blocks the editor has open, even '
        'before it is published, and with the site unpublished', () async {
      final shell = _shell();
      shell['settings'] = {
        ...shell['settings'] as Map,
        'site_published': 'false',
      };
      final (status, answer, _) = await draft(_FakeReads(shell: shell), {
        'path': '/envios',
        'page': {'slug': 'envios', 'title': 'Envíos'},
        'blocks': [
          {
            'id': 'b-text',
            'block_type': 'about',
            'block_data': {
              'title': 'Despacho a regiones',
              'content': 'Salimos los martes.',
            },
            'is_visible': true,
            'order_index': 0,
          },
          {
            'id': 'b-logos',
            'block_type': 'footer',
            'block_data': <String, Object?>{},
            'is_visible': true,
            'order_index': 1,
          },
        ],
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, isNot(contains('no está publicado')));
      expect(html, contains('Despacho a regiones'));
      expect(html, contains('data-block-id="b-text"'));
      // Its words are worked on the page, as any other block's.
      expect(html, contains('data-edit-text="title"'));
      expect(html, contains('data-edit-text="content,description"'));
      // Not drawn in the HTML yet: named in its place.
      expect(html, contains('data-block-id="b-logos"'));
      expect(html, contains('class="draft-missing"'));
    });

    test('the footer menu as drafted, in place of the saved one', () async {
      Map<String, Object?> link(
        String id,
        String label, {
        String? parent,
        int order = 0,
      }) => {
        'id': id,
        'tenant_id': _tenant,
        'menu_location': 'footer',
        'label': label,
        'link_type': 'external',
        'link_value': 'https://example.invalid/$id',
        'parent_id': parent,
        'order_index': order,
        'is_visible': true,
        'show_on_desktop': true,
        'show_on_mobile': true,
      };
      final shell = _shell();
      shell['navigation'] = [
        ...(shell['navigation'] as List),
        link('saved-section', 'Sección guardada'),
        link('saved-link', 'Enlace guardado', parent: 'saved-section'),
      ];
      final (status, answer, _) = await draft(_FakeReads(shell: shell), {
        'path': '/productos',
        'page': null,
        'blocks': [],
        'footer_navigation': [
          link('draft-section', 'Ayuda'),
          link('draft-link', 'Despachos a regiones', parent: 'draft-section'),
        ],
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, contains('Despachos a regiones'));
      expect(html, isNot(contains('Enlace guardado')));
      // The header's menu is not the footer's: it stays as saved.
      expect(html, contains('Horquillas'));
      expect(
        (await draft(_FakeReads(), {
          'page': null,
          'blocks': [],
          'footer_navigation': [
            {'label': 'sin id'},
          ],
        })).$2,
        {'state': 'invalid'},
      );
    });

    test('the header\'s and the footer\'s texts are written where they are, '
        'each where it is kept', () async {
      final shell = _shell();
      shell['settings'] = {
        ...(shell['settings'] as Map),
        'header_show_top_banner': 'true',
        'top_banner_text': 'Despacho gratis',
        'store_description': 'Repuestos y taller',
        'contact_phone': '+56 9 1111 2222',
      };
      shell['navigation'] = [
        _nav('m', 'Bicicletas'),
        _nav('g', 'Información', location: 'footer', value: ''),
        _nav('g1', 'Nosotros', location: 'footer', parent: 'g'),
      ];
      final (status, answer, _) = await draft(_FakeReads(shell: shell), {
        'path': '/productos',
        'page': null,
        'blocks': [],
        'menu_labels': {'m': 'Nuestras bicis', 'g1': 'Quiénes somos'},
      });
      expect(status, 200);
      final html = answer['html'] as String;
      for (final (place, words) in [
        ('topBanner@site#top_banner_text', 'Despacho gratis'),
        ('menuLink@menu#m', 'Nuestras bicis'),
        ('loginLabel@site#header_login_label', 'Iniciar sesión'),
        ('footAbout@site#store_description', 'Repuestos y taller'),
        ('footTitle@menu#g', 'Información'),
        ('footLink@menu#g1', 'Quiénes somos'),
        ('footTitle@site#footer_contact_title', 'Contacto'),
        ('footContact@site#contact_phone', '+56 9 1111 2222'),
      ]) {
        expect(
          html,
          matches(
            RegExp(
              'data-edit-text="${RegExp.escape(place)}"[^>]*>'
              '${RegExp.escape(words)}<',
            ),
          ),
          reason: place,
        );
      }
      expect(html, contains('data-edit-text="footLegal@site#footer_legal"'));
      expect(html, isNot(contains('>Nosotros<')));
    });

    test('a moved path is drawn where it lands; a path that is not a page '
        'is not drawn', () async {
      final reads = _FakeReads();
      final (status, answer, _) = await draft(reads, {
        'path': '/pagina/Nosotros',
        'page': {'slug': 'nosotros', 'title': 'Nosotros'},
        'blocks': [hero('b1', 'Quiénes somos')],
      });
      expect(status, 200);
      expect(answer['html'], contains('Quiénes somos'));
      for (final path in [
        '/carrito',
        '/checkout',
        '/cuenta',
        '/cuenta/perfil',
        '/editor/borrador',
        '/pedido/x',
        '/healthz',
        'https://example.com/',
        '//example.com/productos',
        '/productos/a/b/c',
      ]) {
        final (code, refused, _) = await draft(_FakeReads(), {
          'path': path,
          'page': {'home': true},
          'blocks': [],
        });
        expect(code, 400, reason: path);
        expect(refused, {'state': 'invalid'}, reason: path);
      }
    });

    test('the draft carries the rules and scripts every page shares inline, '
        'and the phone menu\'s levels: the canvas draws it away from the '
        'store', () async {
      final shell = _shell();
      shell['navigation'] = [
        ...(shell['navigation'] as List),
        _nav('g', 'Información'),
        _nav('g1', 'Contacto', parent: 'g'),
      ];
      final (status, answer, _) = await draft(_FakeReads(shell: shell), {
        'path': '/pagina/Nosotros',
        'page': {'slug': 'nosotros', 'title': 'Nosotros'},
        'blocks': [hero('b1', 'Quiénes somos')],
      });
      expect(status, 200);
      final html = answer['html'] as String;
      expect(html, isNot(contains('/_a/')));
      expect(html, contains('.top{position:sticky;top:0;z-index:10;'));
      expect(html, contains("document.documentElement.classList.add('js')"));
      expect(html, contains(':root{--primary:'));
      expect(html, contains('<div id="pm-g" class="pm-pane pm-level">'));
      expect(html, isNot(contains(' data-levels="')));
    });

    test('without a session the body is never read', () async {
      // A body that never ends: the answer must not wait for it.
      final endless = StreamController<List<int>>();
      // Not awaited: closing a stream nobody listens to never completes.
      addTearDown(() => unawaited(endless.close()));
      final reads = _FakeReads();
      final response = await _get(
        reads,
        '/_html/editor/borrador',
        method: 'POST',
        headers: {'content-type': 'application/json'},
        body: endless.stream,
      ).timeout(const Duration(seconds: 2));
      expect(response.statusCode, 400);
      expect(endless.hasListener, isFalse);
      expect(reads.requested, isEmpty);
    });

    test('the ERP on the web may ask; another site may not', () async {
      Future<Response> preflight(String origin) => _get(
        _FakeReads(),
        '/_html/editor/borrador',
        method: 'OPTIONS',
        headers: {'origin': origin},
      );
      final erp = await preflight('https://project-vinabike.web.app');
      expect(erp.statusCode, 204);
      expect(
        erp.headers['access-control-allow-origin'],
        'https://project-vinabike.web.app',
      );
      expect(
        erp.headers['access-control-allow-headers'],
        contains('authorization'),
      );
      final other = await preflight('https://example.com');
      expect(other.statusCode, 403);
      expect(other.headers['access-control-allow-origin'], isNull);
      final (_, _, response) = await draft(
        _FakeReads(),
        {
          'page': {'home': true},
          'blocks': [hero('b1', 'x')],
        },
        headers: {'origin': 'https://example.com'},
      );
      expect(response.headers['access-control-allow-origin'], isNull);
    });
  });

  group('portal', () {
    setUpAll(usePortalTimeZone);
    // An invented session: the server only reads its `sub` for the filter;
    // the fake reads stand for Supabase, which checks the signature.
    String token() {
      String b64(Map<String, Object?> v) =>
          base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
      return '${b64({'alg': 'HS256'})}.'
          '${b64({'sub': '7e570000-0000-4000-8000-0000000000aa'})}.'
          '${'x' * 43}';
    }

    const customer = '7e570000-0000-4000-8000-0000000000ab';
    const bike = 'b1000000-0000-4000-8000-000000000001';
    CustomerPortalReads portal({
      Map<String, dynamic>? profile = const {
        'id': customer,
        'tenant_id': _tenant,
        'auth_user_id': '7e570000-0000-4000-8000-0000000000aa',
        'name': 'Ana Prueba',
        'email': 'ana@example.invalid',
        'phone': '+56 9 1234 5678',
        'created_at': '2026-01-01T00:00:00Z',
      },
      List<Object?> jobs = const [],
      List<Object?> orders = const [],
      List<Object?> quotes = const [],
      List<Object?> addresses = const [_addressRow],
      Map<String, dynamic> phone = const {},
      Map<String, dynamic> notices = const {},
    }) => (
      shell: _shell(),
      profile: profile,
      addresses: addresses,
      orders: orders,
      quotes: quotes,
      bikes: const [
        {
          'id': bike,
          'model': 'Besatti Priore',
          'bike_type': 'mountain_hardtail',
          'color': 'negra',
          'wheel_size': '27.5',
          'warranty_until': '2027-03-01',
          // Lo que el taller anota de ella no se dibuja aunque llegara.
          'notes': 'RECADO DEL TALLER',
        },
      ],
      jobs: jobs,
      productImages: const [],
      jobFiles: const {},
      phone: phone,
      notices: notices,
    );

    Future<Map<String, Object?>> view(
      _FakeReads reads,
      String page, {
      String query = '',
      String? auth,
    }) async {
      final response = await _get(
        reads,
        portalViewPath,
        method: 'POST',
        headers: {
          'authorization': auth ?? 'Bearer ${token()}',
          'content-type': 'application/json',
        },
        body: jsonEncode({'path': page, 'query': query}),
      );
      expect(response.headers['cache-control'], 'no-store');
      expect(response.headers['x-robots-tag'], 'noindex');
      return jsonDecode(await response.readAsString()) as Map<String, Object?>;
    }

    test(
      'the frame is the way in, with no data, no index and no store '
      'footer; a session switches it to «Preparando» before painting',
      () async {
        for (final path in [
          '/cuenta',
          '/cuenta/pedidos',
          '/cuenta/cotizaciones',
          '/cuenta/servicios',
          '/cuenta/bicicletas',
        ]) {
          final response = await _get(_FakeReads(), path);
          expect(response.statusCode, 200, reason: path);
          final html = await response.readAsString();
          expect(html, contains('data-portal-root'));
          expect(html, contains('data-view-url="/cuenta/vista"'));
          expect(html, contains('data-portal="signedOut"'));
          expect(html, contains('data-portal="loading" hidden'));
          expect(html, contains('data-portal="notCustomer" hidden'));
          expect(html, contains('Entra a tu cuenta'));
          expect(html, contains('href="/cuenta/login"'));
          expect(html, contains('noindex'));
          expect(html, isNot(contains('class="foot')));
          expect(html, contains('"sb-example-auth-token"'));
        }
        final hidden = await (await _get(
          _FakeReads(),
          '/_html/cuenta',
        )).readAsString();
        expect(hidden, contains('data-view-url="/_html/cuenta/vista"'));
      },
    );

    test('the view needs a session and a portal page', () async {
      final reads = _FakeReads(portal: portal());
      expect((await view(reads, '/cuenta', auth: ''))['state'], 'invalid');
      expect((await view(reads, '/cuenta/ayuda'))['state'], 'invalid');
      expect((await view(reads, '/cuenta/chats/x'))['state'], 'invalid');
      expect(
        (await _get(reads, portalViewPath)).statusCode,
        405,
        reason: 'a GET',
      );
    });

    test(
      '«Cotizaciones» lists the account\'s quotes, the one waiting for an '
      'answer says until when, and each opens its page (20261102175500)',
      () async {
        final html =
            (await view(
                  _FakeReads(
                    portal: portal(
                      quotes: const [
                        {
                          'id': '9a1c2a3b-4d5e-4f60-8a71-000000000001',
                          'number': 'COT-26-00007',
                          'status': 'offered',
                          'requestedAt': '2026-11-02T15:00:00Z',
                          'expiresAt': '2026-11-05T15:00:00Z',
                          'lines': 3,
                          'total': 154500,
                        },
                        {
                          'id': '9a1c2a3b-4d5e-4f60-8a71-000000000002',
                          'number': 'COT-26-00003',
                          'status': 'confirming',
                          'requestedAt': '2026-11-01T15:00:00Z',
                          'lines': 1,
                        },
                        // Answered with «there is none» (20261230050000).
                        {
                          'id': '9a1c2a3b-4d5e-4f60-8a71-000000000003',
                          'number': 'COT-26-00002',
                          'status': 'cancelled',
                          'closedAs': 'unavailable',
                          'requestedAt': '2026-10-31T15:00:00Z',
                          'lines': 1,
                          'total': 0,
                        },
                      ],
                    ),
                  ),
                  '/cuenta/cotizaciones',
                ))['html']
                as String;
        expect(html, contains('Cotizaciones'));
        expect(html, contains('COT-26-00007'));
        expect(html, contains('Oferta lista'));
        expect(html, contains('Respóndela antes del 5 nov 2026'));
        expect(
          html,
          contains('href="/cotizacion#q=9a1c2a3b-4d5e-4f60-8a71-000000000001"'),
        );
        expect(html, contains('154.500'));
        expect(html, contains('Confirmando'));
        expect(html, contains('Estamos confirmando precio y plazo'));
        expect(html, contains('1 producto'));
        expect(html, contains('No disponible'));
        expect(html, isNot(contains('Anulada')));
        expect(html, isNot(contains(r'$0')));
      },
    );

    test('without quotes «Cotizaciones» says how to ask for one', () async {
      final html =
          (await view(
                _FakeReads(portal: portal()),
                '/cuenta/cotizaciones',
              ))['html']
              as String;
      expect(html, contains('Todavía no tienes cotizaciones.'));
      expect(html, contains('«Agregar a la cotización»'));
    });

    test('a refused session asks for a renewal; one that is not a customer '
        'is told so', () async {
      expect((await view(_FakeReads(), '/cuenta'))['state'], 'expired');
      expect(
        (await view(
          _FakeReads(portal: portal(profile: null)),
          '/cuenta',
        ))['state'],
        'not-customer',
      );
      expect(
        (await view(_FakeReads(fail: true), '/cuenta'))['state'],
        'not-customer',
      );
      // The database busy says nothing about the customer (2026-10-07).
      expect(
        (await view(_FakeReads(busy: true), '/cuenta'))['state'],
        'unavailable',
      );
    });

    test(
      'the summary greets the customer and says what waits for them',
      () async {
        final html =
            (await view(
                  _FakeReads(
                    portal: portal(
                      jobs: const [
                        {
                          'id': 'j1000000-0000-4000-8000-000000000001',
                          'bike_id': bike,
                          'job_number': 'PG-00493',
                          'status': 'ESPERANDO_APROBACION',
                          'bike_model': 'Besatti Priore',
                          'bike_type': 'mountain_hardtail',
                          'work': [
                            'Mantención de freno',
                            'Puños',
                            'Cadena de 6 a 8 velocidades',
                            'Centrado de rueda',
                            'Retiro de óxido',
                          ],
                          'client_request': 'OJO CON EL PRECIO',
                          'diagnosis': 'RECADO DEL TALLER',
                          'work_performed': 'RECADO DEL TALLER',
                          'total_cost': 48500,
                          'arrival_date': '2026-08-05',
                          'created_at': '2026-08-05T15:00:00Z',
                          'image_urls': [],
                        },
                      ],
                    ),
                  ),
                  '/cuenta',
                ))['html']
                as String;
        expect(html, contains('data-portal="ready"'));
        expect(html, contains('Hola, Ana'));
        expect(html, contains('Cliente desde diciembre de 2025'));
        expect(html, contains('Para ti ahora'));
        expect(
          html,
          contains(
            'Presupuesto de \$ 48.500: Mantención de freno · Puños · Cadena '
            'de 6 a 8 velocidades · 2\u00a0más.',
          ),
        );
        // The job's sheet names all of it, and nothing the workshop wrote
        // for itself, not even if the row brought it.
        expect(html, contains('Trabajo y repuestos'));
        expect(html, contains('Centrado de rueda · Retiro de óxido'));
        expect(html, contains('Besatti Priore'));
        expect(html, isNot(contains('RECADO')));
        expect(html, isNot(contains('OJO CON')));
        expect(html, contains('Responder al taller'));
        expect(html, contains('Tus bicicletas'));
        expect(html, contains('<dialog id="pt-sheet-'));
        expect(html, contains('Garantía hasta el 1 mar 2027'));
        // The tabs, with Resumen open, and the service band.
        expect(
          html,
          contains('class="pt-tab on" aria-current="page" href="/cuenta"'),
        );
        expect(html, contains('Habla con el taller'));
      },
    );

    test(
      'the workshop draws every bike view and opens the one asked for',
      () async {
        final html =
            (await view(
                  _FakeReads(
                    portal: portal(
                      jobs: const [
                        {
                          'id': 'j1000000-0000-4000-8000-000000000002',
                          'bike_id': bike,
                          'job_number': 'PG-00100',
                          'status': 'ENTREGADO',
                          'bike_model': 'Besatti Priore',
                          'work': ['Cadena de 6 a 8 velocidades'],
                          'total_cost': 12000,
                          'arrival_date': '2025-12-28',
                          'created_at': '2025-12-28T15:00:00Z',
                        },
                      ],
                    ),
                  ),
                  '/cuenta/servicios',
                  query: 'bike_id=$bike',
                ))['html']
                as String;
        expect(html, contains('class="pt-back"'));
        expect(html, contains('data-view="all" hidden'));
        expect(html, contains('data-view="$bike"'));
        expect(html, isNot(contains('data-view="$bike" hidden')));
        expect(html, contains('Historial'));
        expect(html, contains('Cadena de 6 a 8 velocidades'));
        expect(html, contains('28 dic 2025'));
      },
    );

    test('an instant becomes the store\'s date; a date stays as it is', () {
      // 02:30 UTC on the 6th is still the 5th in Santiago (UTC−3/−4).
      expect(portalDate(DateTime.parse('2026-10-06T02:30:00Z')), '5 oct 2026');
      expect(portalDate(DateTime.parse('2026-10-06')), '6 oct 2026');
    });

    test('the bike drawing is the shared strokes as SVG', () {
      final svg = customerBikeSvg(CustomerBikeSilhouette.road);
      expect(svg, startsWith('<svg viewBox="0 0 220 132"'));
      expect(svg, contains('stroke-linecap="round"'));
      expect(svg, contains('Q164 78 174 92'));
      expect(customerBikeSvg(CustomerBikeSilhouette.city), contains('A41 41'));
    });

    // ------------------------------------------------------------ 4b

    Future<Map<String, Object?>> action(
      _FakeReads reads,
      String page,
      String name, [
      Map<String, Object?> values = const {},
    ]) async {
      final response = await _get(
        reads,
        portalActionPath,
        method: 'POST',
        headers: {
          'authorization': 'Bearer ${token()}',
          'content-type': 'application/json',
        },
        body: jsonEncode({'path': page, 'action': name, 'values': values}),
      );
      expect(response.headers['cache-control'], 'no-store');
      return jsonDecode(await response.readAsString()) as Map<String, Object?>;
    }

    test('«Avisos del taller» in the profile: one switch per channel, saved '
        'at once; a channel the record cannot receive is not offered '
        '(20261105130000)', () async {
      final reads = _FakeReads(
        portal: portal(
          notices: const {
            'status': 'linked',
            'email_enabled': true,
            'whatsapp_enabled': true,
            'has_email': true,
            'has_mobile': false,
          },
        ),
      );
      final html = (await view(reads, '/cuenta/perfil'))['html'] as String;
      expect(html, contains('Avisos del taller'));
      expect(
        html,
        contains('Te avisamos en cada paso de tu bici en el taller'),
      );
      expect(
        html,
        contains(
          'role="switch" aria-checked="true" data-notice-channel="email" '
          'data-on="true"',
        ),
      );
      expect(html, contains('ana@example.invalid'));
      // The record's phone is not a mobile: WhatsApp is not offered, and what
      // was chosen for it stays.
      expect(
        html,
        contains(
          'role="switch" aria-checked="false" data-notice-channel="whatsapp" '
          'data-on="true" disabled',
        ),
      );
      expect(html, contains('Para WhatsApp necesitamos un celular.'));

      final saved = await action(reads, '/cuenta/perfil', 'notice-prefs', {
        'email': 'false',
        'whatsapp': 'true',
      });
      expect(reads.noticeChoices.single, (email: false, whatsapp: true));
      expect(saved['notices'], {'email': false, 'whatsapp': true});
      expect(saved['toast'], 'Listo. Te avisaremos sólo por WhatsApp.');

      reads.noticeAnswer = const {
        'status': 'linked',
        'email_enabled': false,
        'whatsapp_enabled': false,
        'has_email': true,
        'has_mobile': true,
      };
      expect(
        (await action(reads, '/cuenta/perfil', 'notice-prefs', {
          'email': 'false',
          'whatsapp': 'false',
        }))['toast'],
        'Listo. No te enviaremos avisos del taller.',
      );
      expect(
        (await action(reads, '/cuenta/perfil', 'notice-prefs', {
          'email': 'si',
          'whatsapp': 'true',
        }))['state'],
        'invalid',
        reason: 'only a switch value reaches the base',
      );
      expect(reads.noticeChoices, hasLength(2));

      // Without the account's choice (no record, or the read failed) the
      // section is not drawn.
      final plain =
          (await view(_FakeReads(portal: portal()), '/cuenta/perfil'))['html']
              as String;
      expect(plain, isNot(contains('Avisos del taller')));
    });

    test(
      '«Cómo te saludamos» in the profile: each option shows the name it '
      'gives, saves at once and draws the page again (20261121200000)',
      () async {
        final reads = _FakeReads(
          portal: portal(
            profile: const {
              'id': customer,
              'tenant_id': _tenant,
              'auth_user_id': '7e570000-0000-4000-8000-0000000000aa',
              'name': 'María José Prueba',
              'email': 'majo@example.invalid',
              'greeting_style': 'first_name',
              'created_at': '2026-01-01T00:00:00Z',
            },
          ),
        );
        final html = (await view(reads, '/cuenta/perfil'))['html'] as String;
        expect(html, contains('Cómo te saludamos'));
        // Each name once, the chosen one checked; the custom field stays hidden.
        expect(
          html,
          contains(
            'role="radio" aria-checked="true" data-greeting-style="first_name"',
          ),
        );
        for (final name in [
          'María',
          'María José',
          'José',
          'María José Prueba',
        ]) {
          expect(
            html,
            contains(
              '<span class="pt-row-title"><span class="pt-x">$name</span>',
            ),
          );
        }
        expect(html, contains('Otro nombre'));
        expect(html, contains('data-form="greeting"'));

        final saved = await action(reads, '/cuenta/perfil', 'greeting', {
          'style': 'two_names',
        });
        expect(reads.greetingChoices.single, (
          style: 'two_names',
          custom: null,
        ));
        expect(saved['toast'], 'Listo. Te saludaremos «Hola María José».');
        expect(
          saved['html'],
          isA<String>(),
          reason: 'the page comes back drawn',
        );

        final empty = await action(reads, '/cuenta/perfil', 'greeting', {
          'style': 'custom',
          'custom': '   ',
        });
        expect(empty['errors'], {
          'custom': 'Escribe cómo quieres que te saludemos.',
        });
        expect(
          (await action(reads, '/cuenta/perfil', 'greeting', {
            'style': 'apodo',
          }))['state'],
          'invalid',
          reason: 'only a known option reaches the base',
        );
        await action(reads, '/cuenta/perfil', 'greeting', {
          'style': 'custom',
          'custom': '  Majo  ',
        });
        expect(reads.greetingChoices.last, (style: 'custom', custom: 'Majo'));
        expect(reads.greetingChoices, hasLength(2));
      },
    );

    test('an account without its shop record is offered to confirm its phone; '
        'the code goes by WhatsApp and, written, the page is drawn again '
        '(20261105010000)', () async {
      // Offered: on the summary and on an empty «Taller».
      final offered = _FakeReads(
        portal: portal(
          phone: const {'offer': true, 'suggested_phone': '+56 9 1234 5678'},
        ),
      );
      final summary = (await view(offered, '/cuenta'))['html'] as String;
      expect(summary, contains('data-phone-offer'));
      expect(summary, contains('¿Ya te atendiste en el taller?'));
      expect(summary, contains('data-form="phone-verify"'));
      expect(summary, contains('value="+56 9 1234 5678"'));
      expect(summary, contains('autocomplete="one-time-code"'));
      final workshop =
          (await view(offered, '/cuenta/servicios'))['html'] as String;
      expect(
        workshop,
        contains('Si ya te atendiste con nosotros, confirma tu teléfono'),
      );
      expect(workshop, contains('data-phone="'));
      // Not offered: nothing of it.
      final plain =
          (await view(_FakeReads(portal: portal()), '/cuenta'))['html']
              as String;
      expect(plain, isNot(contains('data-phone-offer')));
      expect(plain, isNot(contains('phone-verify')));

      // Sending: what happened, in the store's words; never the code.
      final sent = await action(offered, '/cuenta', 'phone-send', {
        'phone': '+56 9 1234 5678',
      });
      expect(offered.phoneSends, ['+56 9 1234 5678']);
      expect(sent['phone'], {
        'status': 'sent',
        'message':
            'Escribe el código que enviamos a +56 9 •••• 5678 por WhatsApp.',
      });
      expect(jsonEncode(sent), isNot(contains('"code":')));
      offered.phoneSendAnswer = const {
        'status': 'too_soon',
        'retry_after_seconds': 42,
      };
      expect(
        (await action(offered, '/cuenta', 'phone-send', {
          'phone': '+56 9 1234 5678',
        }))['phone'],
        {
          'status': 'too_soon',
          'message': 'Espera 42 segundos para pedir otro.',
        },
      );
      expect(
        (await action(offered, '/cuenta', 'phone-send', {
          'phone': '123',
        }))['phone'],
        {
          'status': 'invalid_phone',
          'message': 'Revisa el número: tiene que ser un celular.',
        },
      );
      expect(
        offered.phoneSends,
        hasLength(2),
        reason: 'a short number never leaves',
      );

      // Confirming: a wrong code says how many tries are left.
      offered.phoneConfirmAnswer = const {
        'status': 'wrong_code',
        'attempts_left': 1,
      };
      expect(
        (await action(offered, '/cuenta', 'phone-confirm', {
          'code': '12 34 56',
        }))['phone'],
        {
          'status': 'wrong_code',
          'message': 'Código incorrecto. Te queda 1 intento.',
        },
      );
      expect(offered.phoneCodes, ['123456']);
      expect(
        (await action(offered, '/cuenta', 'phone-confirm', {
          'code': '12',
        }))['phone'],
        {
          'status': 'wrong_code',
          'message': 'Escribe los 6 dígitos del código.',
        },
      );
      expect(offered.phoneCodes, hasLength(1));
      // Linked: the page comes back drawn, with the record's jobs.
      offered.phoneConfirmAnswer = const {
        'status': 'linked',
        'first_name': 'Ana',
      };
      final linked = await action(offered, '/cuenta', 'phone-confirm', {
        'code': '654321',
      });
      expect(linked['html'], isA<String>());
      expect(linked['toast'], 'Listo, ya ves tus servicios del taller.');
      offered.phoneConfirmAnswer = const {'status': 'verified_ambiguous'};
      expect(
        (await action(offered, '/cuenta', 'phone-confirm', {
          'code': '654321',
        }))['toast'],
        startsWith('Teléfono confirmado. Está en más de una ficha'),
      );
    });

    test('the profile and addresses frames send their forms to the server; '
        'only the addresses page loads the Places client', () async {
      for (final path in ['/cuenta/perfil', '/cuenta/direcciones']) {
        final html = await _withSharedFiles(
          await (await _get(_FakeReads(), path)).readAsString(),
        );
        expect(
          html,
          contains('data-action-url="/cuenta/accion"'),
          reason: path,
        );
        expect(html, contains('data-portal="signedOut"'), reason: path);
        expect(
          html.contains('google-places-proxy'),
          path == '/cuenta/direcciones',
          reason: path,
        );
      }
    });

    test('the profile shows the facts, the form in place and the password '
        'dialog with its three steps', () async {
      final reads = _FakeReads(portal: portal());
      final html = (await view(reads, '/cuenta/perfil'))['html'] as String;
      expect(reads.requested, contains('portal without files'));
      expect(html, contains('Perfil y seguridad'));
      expect(html, contains('Para tus boletas'));
      // RUT is empty: the row says «AGREGAR» and opens the form.
      expect(html, contains('class="pt-prow-add" aria-label="Agregar"'));
      expect(html, contains('data-form="profile"'));
      expect(html, contains('data-required="Escribe tu nombre"'));
      expect(html, contains('placeholder="12.345.678-9"'));
      expect(html, contains('value="Ana Prueba"'));
      expect(html, contains('Cambiar contraseña'));
      expect(html, contains('Verifica que eres tú'));
      expect(html, contains('Completar seguridad'));
      expect(html, contains(AuthInputValidation.strongPasswordHelper));
      expect(html, contains('Cambia la contraseña con que entras a la tienda'));
      expect(html, isNot(contains('Quedó pendiente cerrar')));
      final pendingResponse = await _get(
        reads,
        portalViewPath,
        method: 'POST',
        headers: {
          'authorization': 'Bearer ${token()}',
          'content-type': 'application/json',
        },
        body: jsonEncode({'path': '/cuenta/perfil', 'pending': true}),
      );
      final pending =
          (jsonDecode(await pendingResponse.readAsString()) as Map)['html']
              as String;
      expect(pending, contains('Quedó pendiente cerrar las demás sesiones.'));
      expect(pending, contains('Tu nueva contraseña ya está activa'));
      expect(pending, contains('data-step-to="revocation"'));
    });

    test('the addresses show each row with what its form and menu need, or '
        'the empty state', () async {
      final html =
          (await view(
                _FakeReads(portal: portal()),
                '/cuenta/direcciones',
              ))['html']
              as String;
      expect(
        html,
        contains('La principal aparece primero al pagar un pedido.'),
      );
      expect(html, contains('Agregar dirección'));
      expect(html, contains('Avenida Libertad 1234, Viña del Mar, Valparaíso'));
      expect(html, contains('Ana Prueba · +56 9 1234 5678'));
      expect(html, contains('data-delete-title="¿Eliminar «Casa»?"'));
      expect(html, contains('&quot;profile_contact&quot;:true'));
      expect(html, contains('aria-label="Opciones de Casa"'));
      expect(html, contains('Usar como principal'));
      expect(html, contains('Nueva dirección'));
      expect(html, contains('Buscar dirección en Google Maps'));
      expect(html, contains('data-required="Requerido"'));
      final empty =
          (await view(
                _FakeReads(portal: portal(addresses: const [])),
                '/cuenta/direcciones',
              ))['html']
              as String;
      expect(empty, contains('No tienes direcciones guardadas.'));
      expect(empty, contains('Agregar la primera dirección'));
      expect(empty, contains('Dónde te enviamos tus pedidos.'));
    });

    test('saving the profile checks the name, writes only the profile '
        'columns of this customer in this store and draws the page', () async {
      final reads = _FakeReads(portal: portal());
      expect(
        (await action(reads, '/cuenta/perfil', 'profile', {
          'name': '  ',
        }))['errors'],
        {'name': 'Escribe tu nombre'},
      );
      expect(reads.writes, isEmpty);
      final saved = await action(reads, '/cuenta/perfil', 'profile', {
        'name': ' Ana María ',
        'rut': '',
        'phone': '+56 9 8765 4321',
        'email': 'otra@example.invalid',
      });
      expect(saved['toast'], 'Guardamos tus datos.');
      expect(saved['html'], contains('data-portal="ready"'));
      final write = reads.writes.single;
      expect(write['method'], 'PATCH');
      expect(write['table'], 'customers');
      expect(write['filters'], {
        'id': 'eq.$customer',
        'tenant_id': 'eq.$_tenant',
      });
      final body = write['body'] as Map<String, Object?>;
      expect(body['name'], 'Ana María');
      expect(body['phone'], '+56 9 8765 4321');
      // An emptied RUT is cleared, and the e-mail is never written.
      expect(body.containsKey('rut'), isTrue);
      expect(body['rut'], isNull);
      expect(body.containsKey('email'), isFalse);
      expect(
        (await action(
          _FakeReads(portal: portal(), writeOk: false),
          '/cuenta/perfil',
          'profile',
          {'name': 'Ana'},
        ))['toast'],
        'No pudimos guardar tus datos. Inténtalo nuevamente.',
      );
    });

    test(
      'an address is checked, created for this customer and store, '
      'changed, made principal or deleted only through its own row',
      () async {
        final reads = _FakeReads(portal: portal());
        final errors =
            (await action(reads, '/cuenta/direcciones', 'address-save', {
                  'label': 'Casa',
                }))['errors']
                as Map;
        expect(errors['recipient_name'], 'Requerido');
        expect(errors['comuna'], 'Requerido');
        expect(errors.containsKey('label'), isFalse);
        final values = {
          'id': '',
          'label': 'Trabajo',
          'recipient_name': 'Ana Prueba',
          'phone': '+56 9 1234 5678',
          'street_address': 'Álvarez',
          'street_number': '32',
          'apartment': '',
          'comuna': 'Viña del Mar',
          'city': 'Viña del Mar',
          'region': 'Valparaíso',
          'postal_code': '2520000',
          'additional_info': '',
          'is_default': false,
          'profile_contact': true,
        };
        final created = await action(
          reads,
          '/cuenta/direcciones',
          'address-save',
          values,
        );
        expect(created['html'], contains('data-portal="ready"'));
        final insert = reads.writes.last;
        expect(insert['method'], 'POST');
        expect(insert['table'], 'customer_addresses');
        final row = insert['body'] as Map<String, Object?>;
        expect(row['customer_id'], customer);
        expect(row['tenant_id'], _tenant);
        expect(row['apartment'], isNull);
        expect(row['is_default'], isFalse);
        expect(row['postal_code'], '2520000');
        expect(row.containsKey('profile_contact'), isFalse);

        const id = 'ad000000-0000-4000-8000-000000000001';
        await action(reads, '/cuenta/direcciones', 'address-save', {
          ...values,
          'id': id,
        });
        expect(reads.writes.last['method'], 'PATCH');
        expect(reads.writes.last['filters'], {
          'id': 'eq.$id',
          'customer_id': 'eq.$customer',
          'tenant_id': 'eq.$_tenant',
        });
        await action(reads, '/cuenta/direcciones', 'address-default', {
          'id': id,
        });
        expect(reads.writes.last['body'], {'is_default': true});
        await action(reads, '/cuenta/direcciones', 'address-delete', {
          'id': id,
        });
        expect(reads.writes.last['method'], 'DELETE');
        expect(reads.writes.last['filters'], {
          'id': 'eq.$id',
          'customer_id': 'eq.$customer',
          'tenant_id': 'eq.$_tenant',
        });
        final count = reads.writes.length;
        expect(
          (await action(reads, '/cuenta/direcciones', 'address-delete', {
            'id': 'not-an-id',
          }))['state'],
          'invalid',
        );
        expect(reads.writes.length, count);
        expect(
          (await action(
            _FakeReads(portal: portal(), writeOk: false),
            '/cuenta/direcciones',
            'address-delete',
            {'id': id},
          ))['toast'],
          'No pudimos eliminar la dirección. Intenta de nuevo.',
        );
      },
    );

    test('the password: checked first, then Auth; a code when Auth asks for '
        'one; only the sessions are retried once it changed', () async {
      var reads = _FakeReads(portal: portal());
      expect(
        (await action(reads, '/cuenta/perfil', 'password', {
          'password': 'corta1',
          'confirm': 'corta1',
        }))['errors'],
        {'password': 'La contraseña debe tener al menos 8 caracteres'},
      );
      expect(
        (await action(reads, '/cuenta/perfil', 'password', {
          'password': 'pedal2026',
          'confirm': 'pedal2025',
        }))['errors'],
        {'confirm': 'Las contraseñas no coinciden'},
      );
      expect(reads.authCalls, isEmpty);
      expect(
        await action(reads, '/cuenta/perfil', 'password', {
          'password': 'pedal2026',
          'confirm': 'pedal2026',
        }),
        {
          'done': true,
          'toast': 'Contraseña actualizada y demás sesiones cerradas.',
        },
      );
      expect(reads.authCalls.map((c) => c.$1), [
        CustomerAuthCall.updatePassword,
        CustomerAuthCall.signOutOthers,
      ]);
      expect(reads.authCalls.first.$2, {'password': 'pedal2026'});

      // The other sessions could not be closed: never the password again.
      reads = _FakeReads(
        portal: portal(),
        auth: {CustomerAuthCall.signOutOthers: null},
      );
      expect(
        await action(reads, '/cuenta/perfil', 'password', {
          'password': 'pedal2026',
          'confirm': 'pedal2026',
        }),
        {'step': 'revocation', 'pending': true},
      );
      expect(
        (await action(reads, '/cuenta/perfil', 'revoke-others'))['error'],
        contains('Reintenta desde Seguridad'),
      );
      expect(
        reads.authCalls.where((c) => c.$1 == CustomerAuthCall.updatePassword),
        hasLength(1),
      );

      // Auth asks for a code: it is mailed, then sent with the password.
      reads = _FakeReads(
        portal: portal(),
        auth: {
          CustomerAuthCall.updatePassword: (
            status: 400,
            code: 'reauthentication_needed',
            message: 'Password update requires reauthentication',
          ),
        },
      );
      expect(
        await action(reads, '/cuenta/perfil', 'password', {
          'password': 'pedal2026',
          'confirm': 'pedal2026',
        }),
        {
          'step': 'verification',
          'notice': 'Enviamos un código de verificación a tu correo asociado.',
        },
      );
      expect(
        (await action(reads, '/cuenta/perfil', 'password', {
          'password': 'pedal2026',
          'code': '12345',
        }))['errors'],
        {'code': 'Ingresa los 6 dígitos del código.'},
      );
      reads = _FakeReads(
        portal: portal(),
        auth: {
          CustomerAuthCall.updatePassword: (
            status: 400,
            code: 'reauthentication_not_valid',
            message: 'Verification code not valid',
          ),
          CustomerAuthCall.reauthenticate: (
            status: 429,
            code: 'over_email_send_rate_limit',
            message: 'rate limit',
          ),
        },
      );
      expect(
        (await action(reads, '/cuenta/perfil', 'password', {
          'password': 'pedal2026',
          'code': '123456',
        }))['error'],
        'El código no es válido. Revísalo e inténtalo nuevamente.',
      );
      expect(reads.authCalls.last.$2, {
        'password': 'pedal2026',
        'nonce': '123456',
      });
      expect(await action(reads, '/cuenta/perfil', 'password-resend'), {
        'step': 'verification',
        'error': 'Espera un momento antes de solicitar otro código.',
      });
      expect(
        (await action(
          _FakeReads(
            portal: portal(),
            auth: {
              CustomerAuthCall.updatePassword: (
                status: 422,
                code: 'same_password',
                message: 'New password should be different',
              ),
            },
          ),
          '/cuenta/perfil',
          'password',
          {'password': 'pedal2026', 'confirm': 'pedal2026'},
        ))['error'],
        'La nueva contraseña debe ser distinta a la contraseña actual.',
      );
    });

    test('after a lost answer, Auth\'s «same password» means it changed: '
        'only the other sessions are closed', () async {
      final reads = _FakeReads(
        portal: portal(),
        auth: {
          CustomerAuthCall.updatePassword: (
            status: 422,
            code: 'same_password',
            message: 'New password should be different',
          ),
        },
      );
      expect(
        await action(reads, '/cuenta/perfil', 'password', {
          'password': 'pedal2026',
          'confirm': 'pedal2026',
          'uncertain': true,
        }),
        {
          'done': true,
          'toast': 'Contraseña actualizada y demás sesiones cerradas.',
        },
      );
      expect(reads.authCalls.last.$1, CustomerAuthCall.signOutOthers);
      // A failed call marks the outcome unknown for the next attempt.
      expect(
        await action(
          _FakeReads(
            portal: portal(),
            auth: {CustomerAuthCall.updatePassword: null},
          ),
          '/cuenta/perfil',
          'password',
          {'password': 'pedal2026', 'confirm': 'pedal2026'},
        ),
        {
          'error': 'No pudimos actualizar la contraseña. Inténtalo nuevamente.',
          'uncertain': true,
        },
      );
    });

    test('a save keeps the pending notice, and a failed read before it '
        'answers Flutter\'s words in the private envelope', () async {
      final reads = _FakeReads(portal: portal());
      final response = await _get(
        reads,
        portalActionPath,
        method: 'POST',
        headers: {
          'authorization': 'Bearer ${token()}',
          'content-type': 'application/json',
        },
        body: jsonEncode({
          'path': '/cuenta/perfil',
          'action': 'profile',
          'values': {'name': 'Ana'},
          'pending': true,
        }),
      );
      final html =
          (jsonDecode(await response.readAsString()) as Map)['html'] as String;
      expect(html, contains('Quedó pendiente cerrar las demás sesiones.'));
      final failed = await _get(
        _FakeReads(fail: true),
        portalActionPath,
        method: 'POST',
        headers: {
          'authorization': 'Bearer ${token()}',
          'content-type': 'application/json',
        },
        body: jsonEncode({
          'path': '/cuenta/direcciones',
          'action': 'address-delete',
          'values': {'id': 'ad000000-0000-4000-8000-000000000001'},
        }),
      );
      expect(failed.statusCode, 200);
      expect(failed.headers['cache-control'], 'no-store');
      expect(
        (jsonDecode(await failed.readAsString()) as Map)['toast'],
        'No pudimos eliminar la dirección. Intenta de nuevo.',
      );
      final get = await _get(reads, portalActionPath);
      expect(get.statusCode, 405);
      expect(get.headers['cache-control'], 'no-store');
      expect(get.headers['x-robots-tag'], 'noindex');
    });

    // ------------------------------------------------------------ 4c

    test('the login is the HTML page: noindex, its own head, the forms, and '
        'the script that hands a fragment link back before painting', () async {
      final response = await _get(_FakeReads(), '/cuenta/login');
      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], 'noindex');
      final html = await response.readAsString();
      expect(html, contains('<title>Iniciar sesión | '));
      expect(
        html,
        contains('href="https://vinabike.cl/cuenta/login" rel="canonical"'),
      );
      expect(html, contains('data-login'));
      expect(html, contains('data-action-url="/cuenta/accion"'));
      expect(html, contains('method="post"'));
      expect(html, contains('Ingresa para revisar pedidos, bicicletas'));
      expect(html, contains('Crea tu cuenta para guardar tus datos'));
      expect(html, contains('Recuperar contraseña'));
      expect(html, contains('enlace'));
      expect(html, contains('class="foot'));
      final hidden = await (await _get(
        _FakeReads(),
        '/_html/cuenta/login',
      )).readAsString();
      expect(hidden, contains('data-action-url="/_html/cuenta/accion"'));
      expect(hidden, isNot(contains('vinabikeAuthHandoff=true')));
    });

    test('only the editor\'s own Google return is answered with Flutter, with '
        'the login head; the hidden copy stays HTML; no Flutter page, try '
        'again', () async {
      for (final query in ['confirmed=true&code=abc&enlace=1', 'enlace=1']) {
        final flutter = _FakeFlutterShell();
        final response = await _get(
          _FakeReads(),
          '/cuenta/login?$query',
          flutterShell: flutter,
        );
        expect(response.statusCode, 200, reason: query);
        expect(response.headers['x-storefront-fallback'], 'flutter');
        expect(response.headers['x-robots-tag'], 'noindex');
        final html = await response.readAsString();
        expect(html, contains('flutter_bootstrap.js'));
        expect(html, contains('<title>Iniciar sesión | '));
        expect(html, contains('noindex'));
      }
      final plain = await _get(
        _FakeReads(),
        '/cuenta/login?confirmed=true',
        flutterShell: _FakeFlutterShell(),
      );
      expect(plain.headers['x-storefront-fallback'], isNull);
      final hidden = await _get(
        _FakeReads(),
        '/_html/cuenta/login?enlace=1',
        flutterShell: _FakeFlutterShell(),
      );
      expect(hidden.headers['x-storefront-fallback'], isNull);
      expect(
        (await _get(_FakeReads(), '/cuenta/login?enlace=1')).statusCode,
        503,
      );
      expect(loginAnsweredByFlutter(['confirmed']), isFalse);
      expect(loginAnsweredByFlutter(['clave']), isFalse);
      // Since 2026-10-08 the page redeems every other link itself.
      for (final keys in [
        ['code'],
        ['error', 'error_code'],
        ['token_hash', 'type'],
        ['access_token', 'refresh_token', 'type'],
      ]) {
        expect(loginAnsweredByFlutter(keys), isFalse, reason: '$keys');
      }
      expect(loginAnsweredByFlutter(['code', 'enlace']), isTrue);
    });

    test('the page redeems a code itself: Google\'s return to /auth/callback '
        'and an account\'s confirmation are the HTML login', () async {
      // Until 2026-10-08 both loaded Flutter (~3,6 MB) to redeem the code
      // and come back.
      for (final path in [
        '/auth/callback?code=abc',
        '/auth/callback?error=access_denied&error_description=x',
        '/auth/callback',
        '/cuenta/login?confirmed=true&code=abc',
        '/cuenta/login?recovery=true&code=abc',
        '/cuenta/login?error=access_denied&error_code=otp_expired',
        '/cuenta/login?token_hash=x&type=recovery',
      ]) {
        final response = await _get(
          _FakeReads(),
          path,
          flutterShell: _FakeFlutterShell(),
        );
        expect(response.statusCode, 200, reason: path);
        expect(response.headers['x-storefront-fallback'], isNull);
        expect(response.headers['x-robots-tag'], 'noindex', reason: path);
        final html = await response.readAsString();
        expect(html, contains('data-login'), reason: path);
        expect(html, isNot(contains('flutter_bootstrap.js')), reason: path);
        // The script redeems with gotrue-dart's request and verifier.
        expect(html, contains("'/auth/v1/token?grant_type=pkce'"));
        expect(html, contains('auth_code: code, code_verifier: verifier'));
        expect(html, contains("'google_oauth_editor_intent'"));
        // The code and the verifier are forgotten once Auth answers, not
        // before: a request that never reached it can be tried again.
        final exchange = html.indexOf("'/auth/v1/token?grant_type=pkce'");
        expect(
          html.indexOf('localStorage.removeItem(VERIFIER)', exchange),
          greaterThan(exchange),
        );
      }

      // What only the browser can tell comes back with `enlace`: the
      // editor's own Google link and a recovery stay Flutter's.
      final editor = await _get(
        _FakeReads(),
        '/auth/callback?code=abc&enlace=1',
        flutterShell: _FakeFlutterShell(),
      );
      expect(editor.headers['x-storefront-fallback'], 'flutter');
      expect(await editor.readAsString(), contains('flutter_bootstrap.js'));

      // A closed store has no login, but the editor's Google link still
      // reaches Flutter.
      final closed = _FakeReads(
        shell: {
          ..._shell(),
          'settings': {..._shell()['settings'], 'site_published': 'false'},
        },
      );
      final callback = await _get(
        closed,
        '/auth/callback?code=abc',
        flutterShell: _FakeFlutterShell(),
      );
      expect(callback.headers['x-storefront-fallback'], 'flutter');
      final login = await _get(
        closed,
        '/cuenta/login',
        flutterShell: _FakeFlutterShell(),
      );
      expect(login.headers['x-storefront-fallback'], isNull);
      expect(await login.readAsString(), isNot(contains('data-login')));
    });

    Future<(int, Map<String, Object?>)> login(
      _FakeReads reads,
      Map<String, Object?> body, {
      String? auth,
    }) async {
      final response = await _get(
        reads,
        portalActionPath,
        method: 'POST',
        headers: {'authorization': ?auth, 'content-type': 'application/json'},
        body: jsonEncode(body),
      );
      expect(response.headers['cache-control'], 'no-store');
      return (
        response.statusCode,
        jsonDecode(await response.readAsString()) as Map<String, Object?>,
      );
    }

    test('check: the core\'s messages for each form, with no session and '
        'nothing read', () async {
      final reads = _FakeReads();
      expect(
        (await login(reads, {
          'action': 'check',
          'form': 'login',
          'values': {'email': '', 'password': ''},
        })).$2,
        {
          'errors': {
            'email': 'El correo es requerido',
            'password': 'Ingresa tu contraseña',
          },
        },
      );
      expect(
        (await login(reads, {
          'action': 'check',
          'form': 'register',
          'values': {'name': ' ', 'email': 'a@b', 'password': 'aaaaaaa1'},
        })).$2,
        {
          'errors': {'name': 'El nombre es requerido'},
        },
      );
      expect(
        (await login(reads, {
          'action': 'check',
          'form': 'reset',
          'values': {'email': 'sin-arroba'},
        })).$2,
        {
          'errors': {'email': 'Ingresa un correo válido'},
        },
      );
      expect(
        (await login(reads, {
          'action': 'check',
          'form': 'login',
          'values': {'email': 'a@b', 'password': 'Aaa1..'},
        })).$2,
        {'errors': <String, Object?>{}},
      );
      final (status, answer) = await login(reads, {
        'action': 'check',
        'form': 'otro',
      });
      expect(status, 400);
      expect(answer['state'], 'invalid');
      expect(reads.requested, isEmpty);
    });

    test('set-password: a link\'s session sets the password through the '
        'store, an invitation is this store\'s customer first, and no code '
        'is ever mailed', () async {
      Future<Map<String, Object?>> setPassword(
        _FakeReads reads,
        String password,
        String confirm, {
        String kind = 'recovery',
      }) async => (await login(reads, {
        'action': 'set-password',
        'kind': kind,
        'values': {'password': password, 'confirm': confirm},
      }, auth: 'Bearer ${token()}')).$2;

      var reads = _FakeReads(portal: portal());
      expect((await setPassword(reads, 'pedal2026', 'pedal2025'))['errors'], {
        'confirm': 'Las contraseñas no coinciden',
      });
      expect(reads.authCalls, isEmpty);
      expect(await setPassword(reads, 'pedal2026', 'pedal2026'), {
        'done': true,
        'toast': 'Contraseña actualizada y demás sesiones cerradas.',
      });
      // Every session closes, the link's too.
      expect(reads.authCalls.map((c) => c.$1), [
        CustomerAuthCall.updatePassword,
        CustomerAuthCall.signOutEverywhere,
      ]);
      // A recovery is an account that already is the store's.
      expect(reads.requested, isNot(contains('enter')));

      // The sessions could not be closed: the same button asks for the
      // closing only (Auth says «same password» once it changed).
      reads = _FakeReads(
        portal: portal(),
        auth: {CustomerAuthCall.signOutEverywhere: null},
      );
      expect(await setPassword(reads, 'pedal2026', 'pedal2026'), {
        'step': 'revocation',
        'pending': true,
      });
      reads = _FakeReads(
        portal: portal(),
        auth: {
          CustomerAuthCall.updatePassword: (
            status: 422,
            code: 'same_password',
            message: 'New password should be different from the old password.',
          ),
        },
      );
      expect(
        (await login(reads, {
          'action': 'set-password',
          'kind': 'recovery',
          'values': {
            'password': 'pedal2026',
            'confirm': 'pedal2026',
            'uncertain': 'true',
          },
        }, auth: 'Bearer ${token()}')).$2,
        {
          'done': true,
          'toast': 'Contraseña actualizada y demás sesiones cerradas.',
        },
      );
      expect(reads.authCalls.last.$1, CustomerAuthCall.signOutEverywhere);

      // An invitation: this store's customer first, then the password.
      reads = _FakeReads(portal: portal());
      expect(
        (await setPassword(
          reads,
          'pedal2026',
          'pedal2026',
          kind: 'invitation',
        ))['done'],
        isTrue,
      );
      expect(reads.requested, ['enter']);
      reads = _FakeReads(portal: portal(profile: null));
      expect(
        await setPassword(reads, 'pedal2026', 'pedal2026', kind: 'invitation'),
        {
          'error':
              'No pudimos preparar tu acceso. Solicita un nuevo correo de '
              'invitación e inténtalo nuevamente.',
        },
      );
      expect(reads.authCalls, isEmpty);
      expect(
        await setPassword(
          _FakeReads(),
          'pedal2026',
          'pedal2026',
          kind: 'invitation',
        ),
        {'state': 'expired'},
      );

      // Auth asking for a code is an answer like another: nothing mailed.
      reads = _FakeReads(
        portal: portal(),
        auth: {
          CustomerAuthCall.updatePassword: (
            status: 400,
            code: 'reauthentication_needed',
            message: 'Password update requires reauthentication',
          ),
        },
      );
      expect(
        (await setPassword(reads, 'pedal2026', 'pedal2026'))['error'],
        'No pudimos actualizar la contraseña. Inténtalo nuevamente.',
      );
      expect(reads.authCalls.map((c) => c.$1), [
        CustomerAuthCall.updatePassword,
      ]);

      // Without the link's session there is nothing to set.
      expect(
        (await login(_FakeReads(portal: portal()), {
          'action': 'set-password',
          'kind': 'recovery',
          'values': {'password': 'pedal2026', 'confirm': 'pedal2026'},
        })).$2,
        {'state': 'invalid'},
      );
    });

    test('the QR page: the code stays out of the address, the answer says '
        'only what the page draws, and linking needs a session', () async {
      final page = await _get(_FakeReads(), '/cuenta/vincular');
      expect(page.statusCode, 200);
      final html = await page.readAsString();
      expect(html, contains('data-claim'));
      expect(html, contains('noindex'));
      // The fragment leaves the address before anything paints.
      expect(html, contains('history.replaceState'));
      expect(html, contains('vb-claim'));

      const code = 'q1w2e3r4t5y6u7i8o9p0a1s2d3f4g5h6j7k8l9z0x1c';
      final reads = _FakeReads(portal: portal())
        ..claimPeek = const {
          'status': 'valid',
          'first_name': 'Dora',
          'bike': 'Trek Marlin 7',
          'job_number': 'PG-T1',
          'purpose': 'delivery',
          'delivered': true,
          // Whatever the function adds later never reaches the page.
          'phone': '+56 9 1234 5678',
        };
      final peek = (await login(reads, {
        'action': 'claim-peek',
        'values': {'code': code},
      })).$2;
      expect(peek['peek'], {
        'status': 'valid',
        'first_name': 'Dora',
        'bike': 'Trek Marlin 7',
        'job_number': 'PG-T1',
        'purpose': 'delivery',
        'delivered': true,
      });
      // A code that is not one is not asked about.
      final before = reads.requested.length;
      expect(
        (await login(reads, {
          'action': 'claim-peek',
          'values': {'code': 'no es un código'},
        })).$2,
        {
          'peek': {'status': 'invalid'},
        },
      );
      expect(reads.requested.length, before);
      expect(
        (await login(_FakeReads(fail: true), {
          'action': 'claim-peek',
          'values': {'code': code},
        })).$2,
        {'state': 'unavailable'},
      );

      // Linking: with the session, the code and the phone typed.
      expect(
        (await login(reads, {
          'action': 'claim',
          'values': {'code': code, 'phone': '+56 9 1234 5678'},
        }, auth: 'Bearer ${token()}')).$2,
        {
          'claim': {'status': 'linked'},
        },
      );
      expect(reads.claims.last, (code: code, phone: '+56 9 1234 5678'));
      // Without a session there is nothing to link.
      expect((await login(reads, {'action': 'claim'})).$1, 400);
      expect(
        (await login(_FakeReads(), {
          'action': 'claim',
          'values': {'code': code},
        }, auth: 'Bearer ${token()}')).$2,
        {'state': 'expired'},
      );
    });

    group('signing the reception from its WhatsApp message', () {
      final code = 'F' * 43;
      const path = '/cuenta/firmar';
      const hash = '3f1c9a';
      const drawn = {
        'width': 330,
        'height': 200,
        'strokes': [
          [10, 20, 60, 80, 120, 40, 200, 60],
        ],
      };
      Map<String, Object?> link(
        String state, {
        String? method,
        String? problem,
      }) => {
        'state': state,
        'problem': ?problem,
        'document': {
          'id': '7ec00000-0000-4000-8000-000000000009',
          'content_hash': hash,
          'job_number': 'PG-00781',
          'received_at': '2026-12-23T18:40:00+00:00',
          'customer': {'name': 'Camila <Rojas>'},
          'item': 'Trek 3700',
          'bikes': [
            {'name': 'Trek 3700'},
          ],
          'asked': ['Mantención'],
          'steps': [
            {
              'kind': 'free',
              'title': '15 días sin costo',
              'body': 'Desde el aviso de que está lista.',
            },
          ],
          'conditions': [
            {'title': 'Garantía', 'body': '45 días por el trabajo.'},
          ],
          'accept_button': 'Acepto las condiciones',
          'sign_button': 'Firmar con el dedo',
          'acceptances': [
            if (method != null)
              {
                'method': method,
                'accepted_at': '2026-12-23T18:52:00+00:00',
                'code': '7F3A-91C2',
                if (method.startsWith('signature')) 'signature': drawn,
              },
          ],
          'storefront': {'schemaVersion': 1, 'displayName': 'Viñabike'},
        },
      };
      Future<(int, Map<String, Object?>)> ask(
        _FakeReads reads,
        Object body, {
        String prefix = '',
      }) async {
        final response = await _get(
          reads,
          '$prefix$path',
          method: 'POST',
          headers: {'content-type': 'application/json'},
          body: jsonEncode(body),
        );
        expect(response.headers['cache-control'], 'no-store');
        expect(response.headers['x-robots-tag'], 'noindex');
        return (
          response.statusCode,
          jsonDecode(await response.readAsString()) as Map<String, Object?>,
        );
      }

      test('the page has nobody\'s data, is never indexed and answers with '
          'the store closed too', () async {
        for (final hidden in [false, true]) {
          final prefix = hidden ? '/_html' : '';
          final reads = _FakeReads(
            shell: {
              ..._shell(),
              'settings': {..._shell()['settings'], 'site_published': 'false'},
            },
          )..receptionLinks = {code: link('open')};
          final response = await _get(reads, '$prefix$path');
          final html = await response.readAsString();
          expect(response.statusCode, 200, reason: prefix);
          expect(response.headers['x-robots-tag'], 'noindex');
          expect(html, contains('noindex,nofollow'));
          expect(html, contains('<meta name="referrer" content="no-referrer'));
          expect(html, contains('data-url="$prefix$path"'));
          expect(html, contains('data-pdf-url="$prefix$path.pdf"'));
          // The code leaves the address before anything paints.
          expect(
            html.indexOf('history.replaceState'),
            allOf(isPositive, lessThan(html.indexOf('<main'))),
          );
          expect(html, contains('vb-firma'));
          // What the shop could not keep is not blamed on their connection
          // (2026-12-24: the base refused every signature and it said so).
          expect(html, contains('No se pudo guardar. La firma sigue aquí'));
          expect(html, contains('No se pudo enviar. La firma sigue aquí'));
          // On a phone the document never scrolls: WhatsApp's browser moves
          // its bar with it, in and out by itself (2026-12-24).
          expect(html, contains('overflow-anchor:none'));
          expect(html, contains('html,body{height:100%;overflow:hidden'));
          expect(html, isNot(contains('PG-00781')));
          expect(html, isNot(contains('flutter_bootstrap.js')));
          expect(reads.requested, isNot(contains('reception-link')));
        }
      });

      test('its code opens the bike\'s terms with the pad, whatever is '
          'written in them stays text', () async {
        final reads = _FakeReads()..receptionLinks = {code: link('open')};
        final (status, answer) = await ask(reads, {'token': code});
        expect(status, 200);
        expect(answer.keys, unorderedEquals(['state', 'number', 'html']));
        expect(answer['state'], 'open');
        expect(answer['number'], 'PG-00781');
        final html = answer['html']! as String;
        expect(html, contains('Trek 3700'));
        expect(html, contains('15 días sin costo'));
        expect(html, contains('45 días por el trabajo.'));
        expect(html, contains('Camila &lt;Rojas&gt;'));
        expect(html, contains('data-pad'));
        expect(html, contains('data-hash="$hash"'));
        expect(html, isNot(contains('data-done')));
        expect(reads.receptionSignatures, isEmpty);
      });

      test('the customer who accepted with the button can still sign, and '
          'sees it', () async {
        final reads = _FakeReads()
          ..receptionLinks = {code: link('open', method: 'whatsapp_button')};
        final html = (await ask(reads, {'token': code})).$2['html']! as String;
        expect(html, contains('rs-before'));
        expect(html, contains(ReceptionAcceptanceWay.whatsapp.title));
        expect(html, contains('data-pad'));
      });

      test('the signature goes with the version that was shown, and the page '
          'comes back signed', () async {
        final reads = _FakeReads()
          ..receptionLinks = {code: link('open')}
          ..signedReceptionLinks = {
            code: link('signed', method: 'signature_link'),
          };
        final (status, answer) = await ask(reads, {
          'token': code,
          'hash': hash,
          'signature': drawn,
        });
        expect(status, 200);
        expect(answer['state'], 'signed');
        final sent = reads.receptionSignatures.single;
        expect((sent.token, sent.hash), (code, hash));
        expect(sent.signature, drawn);
        expect(reads.requested, isNot(contains('reception-link')));
        final html = answer['html']! as String;
        expect(html, contains('data-done'));
        expect(html, contains('7F3A-91C2'));
        expect(html, contains('<svg'));
        expect(html, isNot(contains('data-pad')));
      });

      test(
        'a signature that was not taken says why and leaves the pad',
        () async {
          for (final problem in ['signature_invalid', 'changed']) {
            final reads = _FakeReads()
              ..signedReceptionLinks = {code: link('open', problem: problem)};
            final (status, answer) = await ask(reads, {
              'token': code,
              'hash': 'otra',
              'signature': drawn,
            });
            expect(status, 200);
            expect(answer['state'], 'open', reason: problem);
            expect(answer['problem'], problem);
            expect(answer['html'], contains('data-pad'));
          }
        },
      );

      test('«signed» without a signature to show is not said', () async {
        final reads = _FakeReads()..receptionLinks = {code: link('signed')};
        final (_, answer) = await ask(reads, {'token': code});
        expect(answer['state'], 'closed');
        expect(answer['html'], contains('Ya no hace falta firmarla'));
        expect(answer['html'], isNot(contains('data-pad')));
      });

      test('a code that opens nothing, one that is not a code and a read '
          'that fails', () async {
        final reads = _FakeReads();
        expect((await ask(reads, {'token': code})).$2, {'state': 'gone'});
        expect(reads.requested, ['reception-link']);
        for (final wrong in <Object>[
          {'token': 'corto'},
          {'token': '${'F' * 42}!'},
          <String, Object?>{},
          'nada',
        ]) {
          expect((await ask(reads, wrong)).$2, {'state': 'gone'});
        }
        expect(reads.requested, ['reception-link']);
        for (final body in [
          {'token': code},
          {'token': code, 'hash': hash, 'signature': drawn},
        ]) {
          final (status, answer) = await ask(_FakeReads(fail: true), body);
          expect(status, 503);
          expect(answer, {'state': 'unavailable'});
        }
      });

      test(
        'its PDF: the one that went out, and the signed copy after',
        () async {
          Future<Response> pdf(_FakeReads reads, Object body) => _get(
            reads,
            '$path.pdf',
            method: 'POST',
            headers: {'content-type': 'application/json'},
            body: jsonEncode(body),
          );
          for (final (answer, name) in [
            (link('open'), 'filename="Recepcion PG-00781.pdf"'),
            (link('signed', method: 'signature_link'), 'aceptada.pdf'),
          ]) {
            final response = await pdf(
              _FakeReads()..receptionLinks = {code: answer},
              {'token': code},
            );
            expect(response.statusCode, 200);
            expect(response.headers['content-type'], 'application/pdf');
            expect(response.headers['cache-control'], 'no-store');
            expect(response.headers['content-disposition'], contains(name));
            final bytes = await response
                .read()
                .expand((chunk) => chunk)
                .toList();
            expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
          }
          expect((await pdf(_FakeReads(), {'token': 'corto'})).statusCode, 400);
          expect((await pdf(_FakeReads(), {'token': code})).statusCode, 404);
          expect(
            (await pdf(_FakeReads(fail: true), {'token': code})).statusCode,
            503,
          );
          expect((await _get(_FakeReads(), '$path.pdf')).statusCode, 405);
        },
      );
    });

    test(
      'a workshop notice\'s PDF: the quote, the receipt or a supplier\'s '
      'order for its one-time code, with the name the recipient sees',
      () async {
        final quoteCode = 'Q' * 43;
        final receiptCode = 'R' * 43;
        final orderCode = 'P' * 43;
        final receptionCode = 'C' * 43;
        final acceptedCode = 'A' * 43;
        const storefront = {'schemaVersion': 1, 'displayName': 'Viñabike'};
        // The reception the customer accepts (20261224020000).
        const receptionId = '7ec00000-0000-4000-8000-000000000001';
        Map<String, Object?> reception([Object? acceptance]) => {
          'kind': 'reception',
          'document': {
            'id': receptionId,
            'job_number': 'PG-00781',
            'received_at': '2026-12-23T18:40:00+00:00',
            'customer': {'name': 'Camila Rojas'},
            'item': 'Trek 3700',
            'steps': [
              {
                'kind': 'free',
                'title': '15 días sin costo',
                'body': 'Desde el aviso de que está lista.',
              },
            ],
            'conditions': <Object>[],
            'accept_button': 'Acepto las condiciones',
            'acceptances': [?acceptance],
            'storefront': storefront,
          },
        };
        Future<Response> pdf(_FakeReads reads, Object body) => _get(
          reads,
          '/cuenta/aviso.pdf',
          method: 'POST',
          headers: {'content-type': 'application/json'},
          body: jsonEncode(body),
        );
        final reads = _FakeReads()
          ..noticeDocuments = {
            receptionCode: reception(),
            acceptedCode: reception({
              'method': 'whatsapp_button',
              'accepted_at': '2026-12-23T18:44:00+00:00',
              'phone': '56955550101',
              'button_text': 'Acepto las condiciones',
              'code': '7F3A-91C2',
            }),
            quoteCode: {
              'kind': 'quote',
              'document': {
                'job_number': 'PG-00671',
                'customer': {'name': 'Camila Torres'},
                'item': 'Trek Marlin 7',
                'issued_at': '2026-11-07T14:00:00+00:00',
                'lines': [
                  {
                    'kind': 'service',
                    'name': 'Cambio de cassette 11-46',
                    'quantity': 1,
                    'unit_price': 39990,
                    'total': 39990,
                  },
                ],
                'subtotal': 39990,
                'discount': 0,
                'total': 39990,
                'storefront': storefront,
              },
            },
            receiptCode: {
              'kind': 'delivery',
              'document': {
                'job_number': 'PG-00672',
                'delivered_at': '2026-11-07T19:30:00+00:00',
                'service_warranty_days': 14,
                'service_warranty_expires_at': '2026-11-21T19:30:00+00:00',
                'parts_warranty_months': 2,
                'parts_warranty_expires_at': '2027-01-07T19:30:00+00:00',
                'snapshot': {
                  'customer': {'name': 'Camila Torres'},
                  'lines': [
                    {'kind': 'service', 'name': 'Mantención', 'quantity': 1},
                  ],
                },
                'storefront': storefront,
              },
            },
            // The open order a supplier gets in the morning (20261122030000).
            orderCode: {
              'kind': 'supplier_order',
              'document': {
                'order_number': 'PED-202611-48213',
                'issued_at': '2026-11-23T12:30:00+00:00',
                'buyer': {'name': 'Viñabike', 'city': 'Viña del Mar'},
                'supplier': {'name': 'MKR Imports', 'payment_terms': 'net30'},
                'lines': [
                  {
                    'product_id': 'p1',
                    'name': 'Neumático 29 x 2.40',
                    'quantity': 2,
                    'unit_cost': 21008,
                  },
                ],
                'note': 'Para el pedido WEB-26-00031.',
                'storefront': storefront,
              },
            },
          };

        final quote = await pdf(reads, {'token': quoteCode});
        expect(quote.statusCode, 200);
        expect(quote.headers['content-type'], 'application/pdf');
        expect(quote.headers['cache-control'], 'no-store');
        expect(
          quote.headers['content-disposition'],
          'attachment; filename="Presupuesto PG-00671.pdf"',
        );
        final bytes = await quote.read().expand((chunk) => chunk).toList();
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

        // The reception names itself with its accent (RFC 6266) and says which
        // version it is, so the sender keeps that exact file.
        final left = await pdf(reads, {'token': receptionCode});
        expect(left.statusCode, 200);
        expect(
          left.headers['content-disposition'],
          'attachment; filename="Recepcion PG-00781.pdf"; '
          "filename*=UTF-8''Recepci%C3%B3n%20PG-00781.pdf",
        );
        expect(left.headers['x-recepcion'], receptionId);
        final leftBytes = await left.read().expand((chunk) => chunk).toList();
        expect(String.fromCharCodes(leftBytes.take(5)), '%PDF-');
        final accepted = await pdf(reads, {'token': acceptedCode});
        expect(accepted.headers['x-recepcion'], '$receptionId; aceptada');
        expect(
          accepted.headers['content-disposition'],
          contains('aceptada.pdf'),
        );
        expect(quote.headers.containsKey('x-recepcion'), isFalse);

        final receipt = await pdf(reads, {'token': receiptCode});
        expect(receipt.statusCode, 200);
        expect(
          receipt.headers['content-disposition'],
          'attachment; filename="Comprobante PG-00672.pdf"',
        );

        final order = await pdf(reads, {'token': orderCode});
        expect(order.statusCode, 200);
        expect(order.headers['content-type'], 'application/pdf');
        expect(
          order.headers['content-disposition'],
          'attachment; filename="pedido_PED-202611-48213.pdf"',
        );
        final orderBytes = await order.read().expand((chunk) => chunk).toList();
        expect(String.fromCharCodes(orderBytes.take(5)), '%PDF-');

        // An unknown, spent or expired code says nothing; a malformed one is
        // not even asked.
        expect((await pdf(reads, {'token': 'X' * 43})).statusCode, 404);
        final asked = reads.requested.length;
        expect((await pdf(reads, {'token': 'corto'})).statusCode, 400);
        expect((await pdf(reads, <String, Object>{})).statusCode, 400);
        expect(reads.requested.length, asked);
        expect(
          (await pdf(_FakeReads(fail: true), {'token': quoteCode})).statusCode,
          503,
        );
        expect((await _get(reads, '/cuenta/aviso.pdf')).statusCode, 405);
      },
    );

    test('a delivered job\'s document: the PDF of one of the account\'s own '
        'jobs, and nothing without the session', () async {
      const jobId = 'b2040000-0000-4000-8000-000000000031';
      Map<String, dynamic> document(String job) => {
        'job_id': job,
        'job_number': 'PG-T1',
        'delivered_at': '2026-11-04T19:30:00+00:00',
        'service_warranty_days': 14,
        'service_warranty_expires_at': '2026-11-18T19:30:00+00:00',
        'service_warranty_days_remaining': 9,
        'parts_warranty_months': 2,
        'parts_warranty_expires_at': '2027-01-04T19:30:00+00:00',
        'parts_warranty_days_remaining': 61,
        'snapshot': {
          'customer': {'name': 'Dora Pérez'},
          'lines': [
            {'kind': 'service', 'name': 'Mantención', 'quantity': 1},
          ],
        },
        'storefront': {'schemaVersion': 1, 'displayName': 'Viñabike'},
      };
      Future<Response> pdf(_FakeReads reads, Object body, {String? auth}) =>
          _get(
            reads,
            '/cuenta/comprobante.pdf',
            method: 'POST',
            headers: {
              'authorization': ?auth,
              'content-type': 'application/json',
            },
            body: jsonEncode(body),
          );
      final reads = _FakeReads(portal: portal())
        ..deliveryDocuments = [document(jobId)];
      final ok = await pdf(reads, {'job_id': jobId}, auth: 'Bearer ${token()}');
      expect(ok.statusCode, 200);
      expect(ok.headers['content-type'], 'application/pdf');
      expect(ok.headers['cache-control'], 'no-store');
      final bytes = await ok.read().expand((chunk) => chunk).toList();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      // Another job's id: not one of this account's.
      expect(
        (await pdf(reads, {
          'job_id': 'b2040000-0000-4000-8000-000000000099',
        }, auth: 'Bearer ${token()}')).statusCode,
        404,
      );
      expect((await pdf(reads, {'job_id': jobId})).statusCode, 400);
      expect(
        (await pdf(reads, {
          'job_id': 'x',
        }, auth: 'Bearer ${token()}')).statusCode,
        400,
      );
      expect(
        (await pdf(_FakeReads(), {
          'job_id': jobId,
        }, auth: 'Bearer ${token()}')).statusCode,
        401,
      );

      // Each job carries its own document and invoice.
      final jobs = customerJobsWithDocuments(
        [
          {'id': jobId, 'invoice_id': 'inv-1'},
          {'id': 'other', 'invoice_id': null},
        ],
        documents: [document(jobId)],
        invoices: [
          {
            'id': 'inv-1',
            'invoice_number': 'FV-T1',
            'total': 45000,
            'balance': 0,
          },
        ],
      );
      final first = jobs.first as Map;
      expect((first['delivery_document'] as Map)['job_number'], 'PG-T1');
      expect((first['invoice'] as Map)['invoice_number'], 'FV-T1');
      expect((jobs.last as Map).containsKey('delivery_document'), isFalse);
      // Only a service: there is no parts warranty to state.
      expect(customerJobWarrantyFacts(Map<String, dynamic>.from(first)), [
        ('Servicio', 'Quedan 9 días · hasta el 18 nov 2026'),
      ]);
      // With an installed part, the parts warranty too.
      final withPart = Map<String, dynamic>.from(first)
        ..['delivery_document'] = {
          ...document(jobId),
          'snapshot': {
            'lines': [
              {'kind': 'service', 'name': 'Mantención', 'quantity': 1},
              {'kind': 'part', 'name': 'Pastillas', 'quantity': 2},
            ],
          },
        };
      expect(customerJobWarrantyFacts(withPart), [
        ('Servicio', 'Quedan 9 días · hasta el 18 nov 2026'),
        ('Repuestos', 'Quedan 61 días · hasta el 4 ene 2027'),
      ]);
      expect(
        customerJobInvoiceFacts(
          Map<String, dynamic>.from(first),
        )!.where((fact) => fact.$2 != null).map((fact) => fact.$1),
        ['Número', 'Total'],
      );
    });

    test('a job\'s reception: its PDF with the acceptance on it, only the '
        'account\'s own, and how it was accepted in the job', () async {
      const jobId = 'b2040000-0000-4000-8000-000000000032';
      Map<String, dynamic> reception({String? method}) => {
        'id': 'b2040000-0000-4000-8000-0000000000d1',
        'job_id': jobId,
        'job_number': 'PG-T2',
        'received_at': '2026-12-22T14:00:00+00:00',
        'customer': {'name': 'Dora Pérez'},
        'bikes': [
          {'name': 'Trek Marlin 5'},
        ],
        'asked': ['Mantención'],
        'steps': [
          {
            'kind': 'free',
            'title': 'Sin costo',
            'body': '15 días desde el aviso de que está lista.',
          },
        ],
        'conditions': [
          {'title': 'Garantía', 'body': '45 días por el trabajo.'},
        ],
        'storefront': {'schemaVersion': 1, 'displayName': 'Viñabike'},
        if (method != null)
          'acceptances': [
            {
              'method': method,
              'accepted_at': '2026-12-22T14:20:00+00:00',
              'code': '7F3A-91C2',
              if (method.startsWith('signature'))
                'signature': {
                  'width': 330,
                  'height': 200,
                  'strokes': [
                    [10, 20, 60, 80, 120, 40],
                  ],
                },
            },
          ],
      };
      Future<Response> pdf(_FakeReads reads, Object body, {String? auth}) =>
          _get(
            reads,
            '/cuenta/recepcion.pdf',
            method: 'POST',
            headers: {
              'authorization': ?auth,
              'content-type': 'application/json',
            },
            body: jsonEncode(body),
          );
      final session = 'Bearer ${token()}';
      final reads = _FakeReads(portal: portal())
        ..receptionDocuments = [reception(method: 'signature')];
      final ok = await pdf(reads, {'job_id': jobId}, auth: session);
      expect(ok.statusCode, 200);
      expect(ok.headers['content-type'], 'application/pdf');
      expect(ok.headers['cache-control'], 'no-store');
      expect(
        ok.headers['content-disposition'],
        contains('filename="Recepcion PG-T2'),
      );
      final bytes = await ok.read().expand((chunk) => chunk).toList();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(reads.requested, ['reception-documents']);
      // Another job's id, no session, one that expired, the base down.
      expect(
        (await pdf(reads, {
          'job_id': 'b2040000-0000-4000-8000-000000000099',
        }, auth: session)).statusCode,
        404,
      );
      expect((await pdf(reads, {'job_id': jobId})).statusCode, 400);
      expect(
        (await pdf(_FakeReads(), {'job_id': jobId}, auth: session)).statusCode,
        401,
      );
      expect(
        (await pdf(_FakeReads(fail: true), {
          'job_id': jobId,
        }, auth: session)).statusCode,
        503,
      );
      expect((await _get(reads, '/cuenta/recepcion.pdf')).statusCode, 405);

      // Each job says how its own was accepted; without one, nothing.
      List<(String, String?)>? facts(Map<String, dynamic> document) =>
          customerJobReceptionFacts(
            Map<String, dynamic>.from(
              customerJobsWithDocuments(
                    [
                      {'id': jobId},
                    ],
                    documents: const [],
                    invoices: const [],
                    receptions: [document],
                  ).single
                  as Map,
            ),
          );
      expect(facts(reception(method: 'signature')), [
        ('Condiciones', 'Aceptadas el 22 dic 2026 · con tu firma en el taller'),
      ]);
      expect(facts(reception(method: 'whatsapp_button')), [
        ('Condiciones', 'Aceptadas el 22 dic 2026 · por WhatsApp'),
      ]);
      expect(facts(reception(method: 'quote_button')), [
        ('Condiciones', 'Aceptadas el 22 dic 2026 · con el presupuesto'),
      ]);
      expect(facts(reception(method: 'signature_link')), [
        (
          'Condiciones',
          'Aceptadas el 22 dic 2026 · con tu firma, por WhatsApp',
        ),
      ]);
      expect(facts(reception()), [('Condiciones', 'Por aceptar')]);
      expect(facts({...reception(), 'job_id': 'other'}), isNull);

      // The job's sheet offers it.
      Future<String> sheet({Map<String, dynamic>? document}) async =>
          (await view(
                _FakeReads(
                  portal: portal(
                    jobs: [
                      {
                        'id': jobId,
                        'job_number': 'PG-T2',
                        'status': 'pendiente',
                        'created_at': '2026-12-22T14:00:00Z',
                        'reception_document': ?document,
                      },
                    ],
                  ),
                ),
                '/cuenta/servicios',
              ))['html']
              as String;
      final offered = await sheet(document: reception(method: 'signature'));
      expect(offered, contains('data-reception-doc="$jobId"'));
      expect(offered, contains('data-file-name="recepcion_PG-T2.pdf"'));
      expect(offered, contains('Descargar recepción'));
      expect(offered, contains('con tu firma en el taller'));
      // The drawing of the signature goes in the PDF, not in the page.
      expect(offered, isNot(contains('strokes')));
      expect(offered, isNot(contains('7F3A-91C2')));
      expect(await sheet(), isNot(contains('data-reception-doc')));
    });

    test('enter links the code an account created from the QR left pending, '
        'before the store\'s customer is read', () async {
      String b64(Map<String, Object?> v) =>
          base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
      final pending =
          '${b64({'alg': 'HS256'})}.'
          '${b64({
            'sub': '7e570000-0000-4000-8000-0000000000aa',
            'user_metadata': {'vinabike_claim_code': 'q1w2e3r4t5y6u7i8o9p0a1s2d3f4g5h6j7k8l9z0x1c', 'vinabike_claim_phone': '+56 9 1234 5678'},
          })}.'
          '${'x' * 43}';
      final reads = _FakeReads(portal: portal());
      expect(
        (await login(reads, {'action': 'enter'}, auth: 'Bearer $pending')).$2,
        {'state': 'entered'},
      );
      // The base takes the code from the account itself.
      expect(reads.requested, ['claim', 'enter']);
      expect(reads.claims.single, (code: null, phone: null));
      // Nothing pending: entering is what it was.
      final plain = _FakeReads(portal: portal());
      await login(plain, {'action': 'enter'}, auth: 'Bearer ${token()}');
      expect(plain.requested, ['enter']);
    });

    test('enter: the store\'s customer behind the session, the signup phone '
        'kept when the profile has none', () async {
      final reads = _FakeReads(portal: portal());
      expect(
        (await login(reads, {'action': 'enter'}, auth: 'Bearer ${token()}')).$2,
        {'state': 'entered'},
      );
      expect(reads.requested, ['enter']);
      expect(reads.writes, isEmpty);
      expect(
        (await login(_FakeReads(portal: portal(profile: null)), {
          'action': 'enter',
        }, auth: 'Bearer ${token()}')).$2,
        {'state': 'not-customer'},
      );
      expect(
        (await login(_FakeReads(), {
          'action': 'enter',
        }, auth: 'Bearer ${token()}')).$2,
        {'state': 'expired'},
      );
      expect(
        (await login(_FakeReads(fail: true), {
          'action': 'enter',
        }, auth: 'Bearer ${token()}')).$2,
        {'state': 'not-customer'},
      );
      expect(
        (await login(_FakeReads(busy: true), {
          'action': 'enter',
        }, auth: 'Bearer ${token()}')).$2,
        {'state': 'unavailable'},
      );
      // No session: not an action the login can send.
      expect((await login(reads, {'action': 'enter'})).$1, 400);

      String b64(Map<String, Object?> v) =>
          base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
      final withPhone =
          '${b64({'alg': 'HS256'})}.'
          '${b64({
            'sub': '7e570000-0000-4000-8000-0000000000aa',
            'user_metadata': {'phone': ' +56 9 8765 4321 '},
          })}.'
          '${'x' * 43}';
      final noPhone = _FakeReads(
        portal: portal(
          profile: const {
            'id': customer,
            'tenant_id': _tenant,
            'auth_user_id': '7e570000-0000-4000-8000-0000000000aa',
            'name': 'Ana Prueba',
            'phone': null,
          },
        ),
      );
      expect(
        (await login(noPhone, {
          'action': 'enter',
        }, auth: 'Bearer $withPhone')).$2,
        {'state': 'entered'},
      );
      expect(noPhone.writes.single['table'], 'customers');
      expect(noPhone.writes.single['filters'], {
        'id': 'eq.$customer',
        'tenant_id': 'eq.$_tenant',
      });
      expect(
        (noPhone.writes.single['body'] as Map)['phone'],
        '+56 9 8765 4321',
      );
      // A profile with a phone keeps it.
      final kept = _FakeReads(portal: portal());
      await login(kept, {'action': 'enter'}, auth: 'Bearer $withPhone');
      expect(kept.writes, isEmpty);
    });

    test('a refused session is renewed before any write', () async {
      final reads = _FakeReads();
      expect(
        (await action(reads, '/cuenta/perfil', 'profile', {
          'name': 'Ana',
        }))['state'],
        'expired',
      );
      expect(reads.writes, isEmpty);
      expect(
        (await action(
          _FakeReads(portal: portal()),
          '/cuenta/perfil',
          'borrar',
        ))['state'],
        'invalid',
      );
    });

    // ------------------------------------------------------------ 4h

    group('«Soporte»', () {
      const me = '7e570000-0000-4000-8000-0000000000aa';
      const open = 'c1000000-0000-4000-8000-000000000001';
      const other = 'c1000000-0000-4000-8000-000000000002';
      const job = 'd1000000-0000-4000-8000-000000000001';
      Map<String, dynamic> conversation(
        String id, {
        String status = 'active',
        String? title,
        String? contextType,
        String? contextId,
        Map<String, dynamic>? last,
      }) => {
        'id': id,
        'title': title,
        'status': status,
        'reject_reason': null,
        'context_type': contextType,
        'context_id': contextId,
        'last_message_at': '2026-03-30T15:04:00Z',
        'created_at': '2026-03-29T12:00:00Z',
        'messages': [?last],
      };
      Map<String, dynamic> message(
        String id,
        String content, {
        String sender = 'e1000000-0000-4000-8000-0000000000ee',
        String type = 'text',
        Map<String, dynamic> metadata = const {},
        String at = '2026-03-30T15:04:00Z',
      }) => {
        'id': id,
        'conversation_id': open,
        'sender_id': sender,
        'content': content,
        'type': type,
        'metadata': metadata,
        'created_at': at,
      };
      CustomerChatReads chats({
        List<Map<String, dynamic>>? conversations,
        List<Map<String, dynamic>> messages = const [],
        bool more = false,
        Map<String, String> files = const {},
      }) => (
        conversations:
            conversations ??
            [
              conversation(
                open,
                status: 'pending',
                last: message('m0', 'Hola, ¿tienen frenos?', sender: me),
              ),
              conversation(
                other,
                title: 'Chat: Trabajo #PG-00305',
                contextType: 'job',
                contextId: job,
                last: message('m9', 'Está lista tu bici'),
              ),
            ],
        messages: messages,
        more: more,
        files: files,
      );
      Future<Map<String, Object?>> chatView(
        _FakeReads reads,
        String path, {
        int? window,
      }) async {
        final response = await _get(
          reads,
          portalViewPath,
          method: 'POST',
          headers: {
            'authorization': 'Bearer ${token()}',
            'content-type': 'application/json',
          },
          body: jsonEncode({'path': path, 'query': '', 'window': ?window}),
        );
        return jsonDecode(await response.readAsString())
            as Map<String, Object?>;
      }

      test('its frames are the portal with its styles and script; an id '
          'that is not one is a 404', () async {
        for (final path in ['/cuenta/chats', '/cuenta/chats/$open']) {
          final response = await _get(_FakeReads(), path);
          expect(response.statusCode, 200, reason: path);
          final html = await response.readAsString();
          expect(html, contains('data-portal-root'));
          expect(html, contains('.pt-chatpage{'));
          expect(html, contains('window.vinabikePortal'));
          expect(html, contains('realtime/v1/websocket'));
          expect(html, contains('.chat-fab{display:none}'));
          expect(html, isNot(contains('flutter_bootstrap.js')));
        }
        // Only «Soporte» carries them.
        final other = await (await _get(
          _FakeReads(),
          '/cuenta',
        )).readAsString();
        expect(other, isNot(contains('.pt-chatpage{')));
        expect(other, isNot(contains('realtime/v1/websocket')));
        expect((await _get(_FakeReads(), '/cuenta/chats/x')).statusCode, 404);
      });

      test(
        'the list: each conversation, its last message and its state',
        () async {
          final reads = _FakeReads(portal: portal(), chats: chats());
          final html =
              (await chatView(reads, '/cuenta/chats'))['html']! as String;
          expect(reads.chatCalls.single.$2, {
            'conversation': null,
            'window': 50,
          });
          expect(html, contains('<h1 class="pt-chat-title">'));
          expect(html, contains(customerChatLead));
          expect(html, contains('data-chat-new'));
          expect(html, contains('href="/cuenta/chats/$open"'));
          expect(html, contains('Tú: Hola, ¿tienen frenos?'));
          expect(html, contains('Esperando al equipo'));
          expect(html, contains('Trabajo #PG-00305'));
          expect(html, contains('Está lista tu bici'));
          expect(
            html,
            contains(
              'aria-current="page" href="/cuenta/chats"><span class="pt-x">Soporte',
            ),
          );
          expect(html, contains('id="pt-chat-new"'));
          expect(html, isNot(contains('data-chat-compose')));

          final none =
              (await chatView(
                    _FakeReads(
                      portal: portal(),
                      chats: chats(conversations: []),
                    ),
                    '/cuenta/chats',
                  ))['html']!
                  as String;
          expect(none, contains(customerChatEmptyTitle));
          expect(none, contains(customerChatEmptyBody));
        },
      );

      test('a conversation: its messages by day, the store\'s request, its '
          'files and the composer while it can be written', () async {
        const image = 'a1000000-0000-4000-8000-000000000001';
        const document = 'a1000000-0000-4000-8000-000000000002';
        Map<String, dynamic> file(String id, String ext, String mime) => {
          'attachment_id': id,
          'storage_bucket': 'chat-attachments',
          'storage_path': '$_tenant/$open/$id.$ext',
          'content_type': mime,
          'filename': 'presupuesto.$ext',
        };
        final reads = _FakeReads(
          portal: portal(),
          chats: chats(
            more: true,
            messages: [
              message(
                'm1',
                'Hola, ¿tienen frenos?',
                sender: me,
                at: '2026-03-29T15:04:00Z',
              ),
              message('m2', 'Sí, te mando la foto'),
              message(
                'm3',
                '',
                type: 'image',
                metadata: file(image, 'jpg', 'image/jpeg'),
              ),
              message(
                'm4',
                '',
                type: 'document',
                metadata: file(document, 'pdf', 'application/pdf'),
              ),
              message(
                'm5',
                'Cambio de pastillas: \$25.000',
                type: 'action_request',
                metadata: {'action_type': 'approve_quote', 'status': 'pending'},
              ),
            ],
            files: {'m3': 'https://example.invalid/sign/foto?token=t'},
          ),
        );
        final html =
            (await chatView(reads, '/cuenta/chats/$open', window: 100))['html']!
                as String;
        expect(reads.chatCalls.single.$2, {
          'conversation': open,
          'window': 100,
        });
        expect(html, contains('data-chat="$open"'));
        expect(html, contains('data-chat-window="100"'));
        expect(html, contains('29/03/2026'));
        expect(html, contains('30/03/2026'));
        expect(html, contains('class="pt-msg mine" data-msg="m1"'));
        expect(html, contains('class="pt-msg" data-msg="m2" data-mine="0"'));
        expect(html, contains('12:04'));
        expect(
          html,
          contains('src="https://example.invalid/sign/foto?token=t"'),
        );
        // No link for the document: «no disponible · Reintentar».
        expect(html, contains('presupuesto.pdf no disponible · Reintentar'));
        expect(
          html,
          contains('<p class="pt-ask-title"><span class="pt-x">Presupuesto'),
        );
        expect(html, contains('Espera tu respuesta'));
        expect(html, contains('data-chat-answer="accepted"'));
        expect(html, contains('Aprobar presupuesto'));
        expect(html, contains('data-chat-answer="declined"'));
        expect(html, contains('id="pt-chat-changes"'));
        expect(html, contains(customerChatWaiting));
        expect(html, contains('placeholder="$customerChatHintPending"'));
        expect(html, contains('data-chat-older'));
        expect(html, contains('class="pt-back"'));
      });

      test('archived, unknown and about a job', () async {
        final archived =
            (await chatView(
                  _FakeReads(
                    portal: portal(),
                    chats: chats(
                      conversations: [conversation(open, status: 'resolved')],
                    ),
                  ),
                  '/cuenta/chats/$open',
                ))['html']!
                as String;
        expect(archived, contains(customerChatArchived));
        expect(archived, isNot(contains('data-chat-compose')));

        final unknown =
            (await chatView(
                  _FakeReads(
                    portal: portal(),
                    chats: chats(conversations: []),
                  ),
                  '/cuenta/chats/$open',
                ))['html']!
                as String;
        expect(unknown, contains(customerChatUnavailable));
        expect(unknown, isNot(contains('data-chat-compose')));

        final about =
            (await chatView(
                  _FakeReads(
                    portal: portal(
                      jobs: [
                        {
                          'id': job,
                          'job_number': 'PG-00305',
                          'bike_id': bike,
                          'status': 'finalizado',
                          'customer_id': customer,
                          'tenant_id': _tenant,
                          'arrival_date': '2026-03-20T12:00:00Z',
                          'created_at': '2026-03-20T12:00:00Z',
                          'bike_model': 'Besatti Priore',
                          'work': ['Mantención de freno'],
                        },
                      ],
                    ),
                    chats: chats(
                      conversations: [
                        conversation(open, contextType: 'job', contextId: job),
                      ],
                    ),
                  ),
                  '/cuenta/chats/$open',
                ))['html']!
                as String;
        expect(about, contains('class="pt-chat-side"'));
        expect(about, contains('Servicio PG-00305'));
        expect(about, contains('Mantención de freno'));
        expect(about, contains('Ver el trabajo'));
        expect(about, contains(customerChatDetails));
        expect(about, contains('class="pt-col pt-chat-main thread side"'));
      });

      test('a new consultation names this store\'s key; a refusal says so, a '
          'lost answer may have opened it', () async {
        final reads = _FakeReads(
          portal: portal(),
          chatAnswers: {
            'create_customer_support_request': {'conversation_id': open},
          },
        );
        expect(
          await action(reads, '/cuenta/chats', 'chat-new', {
            'message': '  Necesito una mantención  ',
            'key': 'abcdef0123456789',
          }),
          {'conversation': open},
        );
        expect(reads.chatCalls.single.$1, 'create_customer_support_request');
        expect(reads.chatCalls.single.$2, {
          'p_initial_message': 'Necesito una mantención',
          'p_context_type': null,
          'p_context_id': null,
          'p_idempotency_key': 'web:abcdef0123456789',
        });
        // From a product page: a consultation about that product.
        final about = _FakeReads(
          portal: portal(),
          chatAnswers: {
            'create_customer_support_request': {'conversation_id': open},
          },
        );
        expect(
          await action(about, '/cuenta/chats', 'chat-new', {
            'message': 'Hola, les escribo por este producto',
            'key': 'abcdef0123456789',
            'product': '6F1D2A3E-0000-4000-8000-000000000911',
          }),
          {'conversation': open},
        );
        expect(about.chatCalls.single.$2, {
          'p_initial_message': 'Hola, les escribo por este producto',
          'p_context_type': 'product',
          'p_context_id': '6f1d2a3e-0000-4000-8000-000000000911',
          'p_idempotency_key': 'web:abcdef0123456789',
        });
        await action(about, '/cuenta/chats', 'chat-new', {
          'message': 'Hola',
          'key': 'abcdef0123456780',
          'product': 'no-es-un-id',
        });
        expect(about.chatCalls.last.$2['p_context_type'], isNull);
        for (final values in [
          {'message': '', 'key': 'abcdef0123456789'},
          {
            'message': 'x' * (customerChatMessageMaxLength + 1),
            'key': 'abcdef0123456789',
          },
          {'message': 'Hola', 'key': 'corta'},
        ]) {
          expect(
            (await action(reads, '/cuenta/chats', 'chat-new', values))['state'],
            'invalid',
          );
        }
        expect(
          await action(
            _FakeReads(
              portal: portal(),
              chatAnswers: {
                'create_customer_support_request': PublicReadException(
                  'refused',
                  statusCode: 403,
                ),
              },
            ),
            '/cuenta/chats',
            'chat-new',
            {'message': 'Hola', 'key': 'abcdef0123456789'},
          ),
          {'toast': customerChatNewFailed},
        );
        expect(
          await action(
            _FakeReads(
              portal: portal(),
              chatAnswers: {
                'create_customer_support_request': const SocketException('x'),
              },
            ),
            '/cuenta/chats',
            'chat-new',
            {'message': 'Hola', 'key': 'abcdef0123456789'},
          ),
          {'toast': customerChatNewFailed, 'uncertain': true},
        );
      });

      test('a message goes with its key; a refused one says so', () async {
        final reads = _FakeReads(portal: portal());
        expect(
          await action(reads, '/cuenta/chats/$open', 'chat-send', {
            'conversation': open,
            'text': ' ¿A qué hora cierran? ',
            'client': 'k0123456789abcdef',
          }),
          {'sent': true},
        );
        expect(reads.chatCalls.single.$2, {
          'conversation': open,
          'text': '¿A qué hora cierran?',
          'client': 'k0123456789abcdef',
        });
        expect(
          await action(
            _FakeReads(portal: portal(), chatAnswers: {'send': false}),
            '/cuenta/chats/$open',
            'chat-send',
            {
              'conversation': open,
              'text': 'Hola',
              'client': 'k0123456789abcdef',
            },
          ),
          {'toast': customerChatSendFailed},
        );
        expect(
          await action(
            _FakeReads(
              portal: portal(),
              chatAnswers: {'send': const SocketException('x')},
            ),
            '/cuenta/chats/$open',
            'chat-send',
            {
              'conversation': open,
              'text': 'Hola',
              'client': 'k0123456789abcdef',
            },
          ),
          {'toast': customerChatSendFailed, 'uncertain': true},
        );
        expect(
          (await action(reads, '/cuenta/chats/$open', 'chat-send', {
            'conversation': 'x',
            'text': 'Hola',
            'client': 'k0123456789abcdef',
          }))['state'],
          'invalid',
        );
        // The composer takes as much as the base takes for a consultation,
        // in both stores; the server holds the same line (Codex 10).
        expect(
          await action(reads, '/cuenta/chats/$open', 'chat-send', {
            'conversation': open,
            'text': 'ñ' * customerChatMessageMaxLength,
            'client': 'k0123456789abcdef',
          }),
          {'sent': true},
        );
        expect(
          (await action(reads, '/cuenta/chats/$open', 'chat-send', {
            'conversation': open,
            'text': 'a' * (customerChatMessageMaxLength + 1),
            'client': 'k0123456789abcdef',
          }))['state'],
          'invalid',
        );
        // Counted in code points, as the base counts: an emoji is one (two
        // UTF-16 units), an accent typed apart is one more (Codex 11). The
        // request carries the longest message even at six bytes a point.
        for (final (text, answer) in [
          ('\u{1F6B2}' * customerChatMessageMaxLength, {'sent': true}),
          ('e\u0301' * (customerChatMessageMaxLength ~/ 2), {'sent': true}),
          (
            'a${'\u0001' * (customerChatMessageMaxLength - 2)}b',
            {'sent': true},
          ),
          (
            'e\u0301' * (customerChatMessageMaxLength ~/ 2 + 1),
            {'state': 'invalid'},
          ),
        ]) {
          expect(
            await action(reads, '/cuenta/chats/$open', 'chat-send', {
              'conversation': open,
              'text': text,
              'client': 'k0123456789abcdef',
            }),
            answer,
          );
        }
      });

      test('reading, answering the store and opening a file', () async {
        final reads = _FakeReads(
          portal: portal(),
          chatAnswers: {'file': 'https://example.invalid/sign/doc?token=t'},
        );
        expect(
          await action(reads, '/cuenta/chats/$open', 'chat-read', {
            'conversation': open,
            'message': 'f1000000-0000-4000-8000-000000000001',
          }),
          {'read': true},
        );
        expect(reads.chatCalls.last.$1, 'mark_conversation_read');
        expect(reads.chatCalls.last.$2, {
          'p_conversation_id': open,
          'p_read_through_message_id': 'f1000000-0000-4000-8000-000000000001',
        });
        const ask = 'f1000000-0000-4000-8000-000000000002';
        expect(
          await action(reads, '/cuenta/chats/$open', 'chat-answer', {
            'message': ask,
            'type': 'approve_quote',
            'status': 'accepted',
          }),
          {'toast': customerChatAccepted},
        );
        expect(reads.chatCalls.last.$1, 'respond_to_action_request');
        expect(reads.chatCalls.last.$2, {
          'p_message_id': ask,
          'p_action_type': 'approve_quote',
          'p_status': 'accepted',
          'p_metadata_updates': <String, Object?>{},
        });
        expect(
          await action(reads, '/cuenta/chats/$open', 'chat-answer', {
            'message': ask,
            'type': 'approve_quote',
            'status': 'declined',
            'note': 'Sin el cambio de cadena',
          }),
          {'toast': customerChatDeclined},
        );
        expect(reads.chatCalls.last.$2['p_metadata_updates'], {
          'response_note': 'Sin el cambio de cadena',
        });
        for (final values in [
          {'message': ask, 'type': 'approve_quote', 'status': 'declined'},
          {'message': ask, 'type': 'pay_now', 'status': 'accepted'},
          {
            'message': ask,
            'type': 'confirm_delivery',
            'status': 'declined',
            'note': 'x',
          },
        ]) {
          expect(
            (await action(
              reads,
              '/cuenta/chats/$open',
              'chat-answer',
              values,
            ))['state'],
            'invalid',
          );
        }
        expect(
          await action(
            _FakeReads(
              portal: portal(),
              chatAnswers: {
                'respond_to_action_request': PublicReadException(
                  'refused',
                  statusCode: 400,
                ),
              },
            ),
            '/cuenta/chats/$open',
            'chat-answer',
            {'message': ask, 'type': 'confirm_delivery', 'status': 'accepted'},
          ),
          {'toast': customerChatAnswerFailed},
        );
        // A rule of the base says why, as Flutter shows it.
        expect(
          await action(
            _FakeReads(
              portal: portal(),
              chatAnswers: {
                'respond_to_action_request': PublicReadException(
                  'refused',
                  statusCode: 400,
                  code: '23514',
                  reason: 'La cotización venció y requiere revisión del taller',
                ),
              },
            ),
            '/cuenta/chats/$open',
            'chat-answer',
            {'message': ask, 'type': 'approve_quote', 'status': 'accepted'},
          ),
          {
            'toast':
                'No se pudo registrar la respuesta: La cotización venció y '
                'requiere revisión del taller',
          },
        );
        expect(
          await action(
            _FakeReads(
              portal: portal(),
              chatAnswers: {'respond_to_action_request': TimeoutException('x')},
            ),
            '/cuenta/chats/$open',
            'chat-answer',
            {'message': ask, 'type': 'confirm_delivery', 'status': 'accepted'},
          ),
          {'toast': customerChatAnswerUncertain},
        );
        expect(
          await action(reads, '/cuenta/chats/$open', 'chat-file', {
            'conversation': open,
            'message': ask,
          }),
          {'url': 'https://example.invalid/sign/doc?token=t'},
        );
        expect(
          await action(
            _FakeReads(portal: portal()),
            '/cuenta/chats/$open',
            'chat-file',
            {'conversation': open, 'message': ask},
          ),
          {'toast': customerChatFileRenewFailed},
        );
        expect(
          await action(
            _FakeReads(
              portal: portal(),
              chatAnswers: {
                'mark_conversation_read': const CustomerSessionRefused(),
              },
            ),
            '/cuenta/chats/$open',
            'chat-read',
            {'conversation': open, 'message': ask},
          ),
          {'state': 'expired'},
        );
      });
    });
  });

  group('the team\'s Android download', () {
    const bucket = 'erp-mobile-releases';
    const apk = '$_tenant/android/releases/1.0.16+116/vinabike-erp-1.0.16.apk';
    final digest = List.filled(64, 'a').join();
    Map<String, Object?> manifest({String path = apk}) => {
      'schema_version': 1,
      'package_name': 'com.vinabike.erp',
      'version_code': 116,
      'version_name': '1.0.16',
      'apk_object_path': path,
      'sha256': digest,
      'size_bytes': 30,
      'apk_parts': [
        {
          'object_path': '$path.part000',
          'sha256': List.filled(64, 'b').join(),
          'size_bytes': 20,
        },
        {
          'object_path': '$path.part001',
          'sha256': List.filled(64, 'c').join(),
          'size_bytes': 10,
        },
      ],
      'published_at': '2026-10-08T03:00:00Z',
      'commit': List.filled(40, 'd').join(),
    };
    Map<String, Object> published([Object? latest]) => {
      '$bucket/$_tenant/android/latest.json':
          latest ?? utf8.encode(jsonEncode(manifest())),
      '$bucket/$apk.part000': const <int>[],
      '$bucket/$apk.part001': const <int>[],
    };
    Future<Map<String, Object?>> ask(
      _FakeReads reads, {
      String token = _sessionToken,
      bool parts = false,
    }) async {
      final response = await _get(
        reads,
        androidReleasePath,
        method: 'POST',
        headers: {'authorization': 'Bearer $token'},
        body: jsonEncode({'parts': parts}),
      );
      expect(response.statusCode, 200);
      expect(response.headers['cache-control'], 'no-store');
      return jsonDecode(await response.readAsString()) as Map<String, Object?>;
    }

    test(
      'the page is HTML, never indexed, with the store closed too',
      () async {
        for (final hidden in [false, true]) {
          final prefix = hidden ? '/_html' : '';
          final response = await _get(
            _FakeReads(
              shell: {
                ..._shell(),
                'settings': {
                  ..._shell()['settings'],
                  'site_published': 'false',
                },
              },
            ),
            '$prefix$androidDownloadPath',
          );
          final html = await response.readAsString();
          expect(response.statusCode, 200, reason: prefix);
          expect(response.headers['x-robots-tag'], 'noindex');
          expect(
            html,
            contains('<h1 class="ad-title">$androidDownloadTitle</h1>'),
          );
          expect(
            html,
            contains('data-release-url="$prefix$androidReleasePath"'),
          );
          expect(html, contains('<meta name="robots" content="noindex'));
          expect(html, isNot(contains('flutter_bootstrap.js')));
          // The words the script fills in are the ones Flutter shows.
          expect(html, contains(jsonEncode(androidDownloadProgress('{n}'))));
          expect(html, contains(jsonEncode(androidDownloadVersion('{v}'))));
          expect(html, contains(jsonEncode(androidDownloadEmailError('')!)));
        }
      },
    );

    test('the release as the session may read it, without links', () async {
      final reads = _FakeReads(storage: published());
      expect(await ask(reads), {
        'state': 'ready',
        'version': '1.0.16',
        'summary': null,
        'size': 30,
        'sha256': digest,
        'file': 'vinabike-erp-1.0.16.apk',
      });
      // The manifest's link lasts a minute, as `MobileReleaseRepository`.
      expect(reads.signed, [('$bucket/$_tenant/android/latest.json', 60)]);
    });

    test('with parts, each piece signed for ten minutes', () async {
      final reads = _FakeReads(storage: published());
      final answer = await ask(reads, parts: true);
      expect(answer['parts'], [
        {
          'url':
              'https://example.invalid/storage/v1/object/sign/$bucket/'
              '$apk.part000?t=x',
          'size': 20,
          'sha256': List.filled(64, 'b').join(),
        },
        {
          'url':
              'https://example.invalid/storage/v1/object/sign/$bucket/'
              '$apk.part001?t=x',
          'size': 10,
          'sha256': List.filled(64, 'c').join(),
        },
      ]);
      expect(reads.signed.skip(1), [
        ('$bucket/$apk.part000', 600),
        ('$bucket/$apk.part001', 600),
      ]);
    });

    test('what Storage and the manifest refuse, as Flutter says it', () async {
      // Not published (Storage's 404), or not this account's to read.
      expect(await ask(_FakeReads()), {'state': 'unpublished'});
      expect(await ask(_FakeReads(storage: published('403'))), {
        'state': 'forbidden',
      });
      // A manifest that breaks its rules, or names another store's file.
      expect(
        await ask(_FakeReads(storage: published(utf8.encode('{"x":1}')))),
        {'state': 'failed'},
      );
      expect(
        await ask(
          _FakeReads(
            storage: published(
              utf8.encode(
                jsonEncode(
                  manifest(
                    path:
                        '7e570000-0000-4000-8000-000000000001/android/'
                        'releases/1/x.apk',
                  ),
                ),
              ),
            ),
          ),
        ),
        {'state': 'failed'},
      );
      // Larger than Flutter reads.
      expect(
        await ask(
          _FakeReads(storage: published(List.filled(128 * 1024 + 1, 32))),
        ),
        {'state': 'failed'},
      );
      // A session Supabase no longer takes: the page asks to sign in.
      expect(
        await ask(_FakeReads(storage: published()), token: _expiredToken),
        {'state': 'expired'},
      );
      expect(await ask(_FakeReads(fail: true, storage: published())), {
        'state': 'failed',
      });
    });

    test('a body larger than a kilobyte is refused unread', () async {
      final reads = _FakeReads(storage: published());
      final response = await _get(
        reads,
        androidReleasePath,
        method: 'POST',
        headers: {'authorization': 'Bearer $_sessionToken'},
        body: Stream.fromIterable([
          utf8.encode('{"parts":false,"x":"'),
          List.filled(4096, 0x61),
          utf8.encode('"}'),
        ]),
      );
      expect(response.statusCode, 400);
      expect(reads.signed, isEmpty);
    });

    test('only a POST with a session', () async {
      final get = await _get(_FakeReads(), androidReleasePath);
      expect(get.statusCode, 405);
      final anonymous = await _get(
        _FakeReads(storage: published()),
        androidReleasePath,
        method: 'POST',
        body: '{}',
      );
      expect(anonymous.statusCode, 400);
      expect(jsonDecode(await anonymous.readAsString()), {'state': 'invalid'});
    });
  });

  // 2026-10-23, owner: «a la altura de grandes empresas». A category's page
  // for one of its measures or brands is a page of its own, the category's
  // guide is drawn under its products and page 2 is its own canonical page.
  group('a category\'s guide and its pages for a measure', () {
    const key = 'facet_test_rim';
    WebsiteCatalogPresentation forks({bool allow = true}) =>
        WebsiteCatalogPresentation(
          categoryId: _child,
          slug: 'horquillas',
          seoTitle: 'Horquillas desde {desde} | Viñabike',
          guide: const WebsiteCatalogGuide(
            title: 'Cómo elegir una horquilla',
            text: 'Primero el aro de la rueda.\n\nDespués el recorrido.',
            questions: [
              WebsiteCatalogQuestion(
                question: '¿Qué recorrido necesito?',
                answer: '100 mm para cross country.',
              ),
              WebsiteCatalogQuestion(question: 'A medio escribir', answer: ''),
            ],
            link: WebsiteActionValue(
              label: 'Ver todos los componentes',
              href: '/productos/categoria/componentes',
            ),
          ),
          landings: [
            WebsiteCatalogLanding(
              slug: 'aro-29',
              label: 'Aro 29',
              specFilters: const {
                key: ['622'],
              },
              heroDescription: 'Horquillas para rueda 29.',
              seoTitle: '{cantidad} horquillas aro 29 desde {desde}',
              allowIndexing: allow,
            ),
          ],
        );
    _FakeReads reads(
      WebsiteCatalogPresentation presentation, {
      int total = 3,
    }) => _FakeReads(
      shell: {
        ..._shell(),
        'settings': {
          ...(_shell()['settings'] as Map<String, dynamic>),
          websiteCatalogPresentationsSettingKey:
              const WebsiteCatalogPresentationRegistry(
                {},
              ).put(presentation).encode(),
        },
      },
      products: [
        for (var i = 0; i < total.clamp(0, 3); i++)
          {
            ..._product(name: 'Horquilla $i', sku: 'H$i'),
            'id': '6f1d2a3e-0000-4000-8000-00000000010$i',
            'total_count': total,
          },
      ],
      facets: const [
        {'facet_key': 'price', 'range_min': 120000, 'range_max': 550000},
        {
          'facet_key': 'spec:facet_test_rim:number:mm',
          'value_id': '622',
          'value_label': 'Aro',
          'item_count': 3,
          'range_min': 5,
          'range_max': 5,
        },
        {
          'facet_key': 'spec:facet_test_rim:number:mm',
          'value_id': '584',
          'value_label': 'Aro',
          'item_count': 2,
          'range_min': 5,
          'range_max': 5,
        },
        {'facet_key': 'category', 'value_id': _child, 'item_count': 3},
        {'facet_key': 'summary', 'item_count': 5},
      ],
    );

    test('the page lists the category with its filter, under its own '
        'address, title and text', () async {
      final fake = reads(forks());
      final response = await _get(
        fake,
        '/productos/categoria/horquillas/aro-29',
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], isNull);
      expect(
        html,
        contains(
          'href="https://vinabike.cl/productos/categoria/horquillas/aro-29" '
          'rel="canonical"',
        ),
      );
      expect(html, contains('<h1>Horquillas aro 29</h1>'));
      expect(html, contains('Horquillas para rueda 29.'));
      // `{cantidad}` and `{desde}` from the listing and its counts.
      expect(
        html,
        contains('<title>3 horquillas aro 29 desde \$ 120.000</title>'),
      );
      final request = fake.catalogRequests.single;
      expect(request.categoryIds, [_child]);
      expect(request.specFilters, {
        key: ['622'],
      });
      // What the page fixes is not offered again; its siblings are links.
      expect(html, isNot(contains('name="spec.$key"')));
      expect(
        html,
        contains('<a href="/productos/categoria/horquillas">Ver todo</a>'),
      );
      expect(
        html,
        contains(
          '<a aria-current="page" '
          'href="/productos/categoria/horquillas/aro-29">Aro 29</a>',
        ),
      );
      // The trail and Google's breadcrumb end in the page.
      expect(
        html,
        contains(
          '"name":"Horquillas","item":"https://vinabike.cl/productos/categoria/horquillas"',
        ),
      );
      expect(
        html,
        contains(
          '"name":"Horquillas aro 29","item":"https://vinabike.cl/productos/categoria/horquillas/aro-29"',
        ),
      );
    });

    test(
      'a page with fewer than three products points to its category',
      () async {
        final response = await _get(
          reads(forks(), total: 2),
          '/productos/categoria/horquillas/aro-29',
        );
        final html = await response.readAsString();
        expect(response.statusCode, 200);
        expect(response.headers['x-robots-tag'], 'noindex');
        expect(
          html,
          contains(
            'href="https://vinabike.cl/productos/categoria/horquillas" '
            'rel="canonical"',
          ),
        );
      },
    );

    test('the category filtered by exactly a page\'s value moves to it; a '
        'page that no longer exists, to its category', () async {
      final filtered = await _get(
        reads(forks()),
        '/productos/categoria/horquillas?spec.$key=622',
      );
      expect(filtered.statusCode, 301);
      expect(
        filtered.headers['location'],
        '/productos/categoria/horquillas/aro-29',
      );
      // Anything more is a visitor's list, not the page.
      final sorted = await _get(
        reads(forks()),
        '/productos/categoria/horquillas?spec.$key=622&sort=price_asc',
      );
      expect(sorted.statusCode, 200);
      final gone = await _get(
        reads(forks()),
        '/productos/categoria/horquillas/aro-27-5',
      );
      expect(gone.statusCode, 301);
      expect(gone.headers['location'], '/productos/categoria/horquillas');
    });

    test('the category links its pages and draws its guide under the '
        'products', () async {
      final response = await _get(
        reads(forks()),
        '/productos/categoria/horquillas',
      );
      final html = await response.readAsString();
      expect(response.statusCode, 200);
      expect(html, contains('<span class="landings-label">Por aro</span>'));
      expect(
        html,
        contains('<a href="/productos/categoria/horquillas/aro-29">Aro 29</a>'),
      );
      expect(
        html,
        contains('<title>Horquillas desde \$ 120.000 | Viñabike</title>'),
      );
      final guide = html.substring(html.indexOf('<section class="guide"'));
      expect(
        guide,
        contains('<h2 class="guide-t">Cómo elegir una horquilla</h2>'),
      );
      expect(guide, contains('<p>Primero el aro de la rueda.</p>'));
      expect(guide, contains('<p>Después el recorrido.</p>'));
      expect(guide, contains('¿Qué recorrido necesito?'));
      expect(guide, isNot(contains('A medio escribir')));
      expect(
        guide,
        contains(
          '<a href="/productos/categoria/componentes">'
          'Ver todos los componentes</a>',
        ),
      );
      expect(html, contains('"@type":"FAQPage"'));
      // The editor's own title for the row wins over the filter's name.
      final titled = await (await _get(
        reads(forks().copyWith(landingsLabel: 'Por rueda')),
        '/productos/categoria/horquillas',
      )).readAsString();
      expect(titled, contains('<span class="landings-label">Por rueda</span>'));
      expect(html, contains('"name":"¿Qué recorrido necesito?"'));
    });

    test('a category with subcategories links its pages after them, in one '
        'row', () async {
      final parent = WebsiteCatalogPresentation(
        categoryId: _parent,
        slug: 'componentes',
        landings: forks().landings,
      );
      const own = '/productos/categoria/componentes/aro-29';
      final html = await (await _get(
        reads(parent),
        '/productos/categoria/componentes',
      )).readAsString();
      final row = html.substring(html.indexOf('<nav class="subcats"'));
      expect(
        row.substring(0, row.indexOf('</nav>')),
        allOf(contains('>Horquillas</a>'), contains('<a href="$own">Aro 29')),
      );
      expect(html, isNot(contains('class="landings"')));

      // On the page itself the row leads back to its category.
      final page = await (await _get(reads(parent), own)).readAsString();
      expect(page, contains('class="landings"'));
      expect(page, contains('>Ver todo</a>'));

      // Without the subcategories in sight, its pages keep their row.
      final alone = await (await _get(
        reads(parent.copyWith(showSubcategories: false, ownLook: true)),
        '/productos/categoria/componentes',
      )).readAsString();
      expect(alone, isNot(contains('<nav class="subcats"')));
      expect(alone, contains('class="landings"'));
    });

    test(
      'page 2 is its own canonical page; past the end, the last one',
      () async {
        for (final (path, page) in [
          ('/productos/categoria/horquillas?page=2', 2),
          ('/productos/categoria/horquillas?pagina=2', 2),
          ('/productos/categoria/horquillas?page=9', 2),
        ]) {
          final response = await _get(reads(forks(), total: 25), path);
          final html = await response.readAsString();
          expect(response.statusCode, 200, reason: path);
          expect(response.headers['x-robots-tag'], isNull, reason: path);
          expect(
            html,
            contains(
              'href="https://vinabike.cl/productos/categoria/horquillas?page=$page" '
              'rel="canonical"',
            ),
            reason: path,
          );
          expect(html, contains('· página $page</title>'), reason: path);
        }
        final first = await _get(
          reads(forks(), total: 25),
          '/productos/categoria/horquillas?page=1',
        );
        expect(first.headers['x-robots-tag'], 'noindex');
      },
    );
  });

  group('searches with no results', () {
    // 2026-10-24: what visitors search and do not find goes to the ERP's
    // «Búsquedas» (catalog_search_miss_record_v1 decides what stays).
    Future<Response> post(_FakeReads reads, Object body, {String? type}) =>
        _get(
          reads,
          '/buscar/sin-resultados',
          method: 'POST',
          body: body,
          headers: {
            'content-type': type ?? 'application/x-www-form-urlencoded',
          },
        );

    test('the page\'s beacon hands the search to the base, and answers '
        'nothing', () async {
      final reads = _FakeReads(page: _page());
      final response = await post(reads, 'q=+rueditas+de+apoyo+');
      expect(response.statusCode, 204);
      expect(response.headers['cache-control'], 'no-store');
      expect(reads.misses, ['rueditas de apoyo']);

      for (final body in ['q=x', 'otro=algo', 'q=${'a' * 81}']) {
        expect((await post(reads, body)).statusCode, 204, reason: body);
      }
      expect(reads.misses, ['rueditas de apoyo'], reason: 'too short or long');
      expect((await post(reads, 'q=${'a' * 2000}')).statusCode, 413);
      expect((await _get(reads, '/buscar/sin-resultados')).statusCode, 405);

      final failing = _FakeReads(page: _page())
        ..missFailure = const SocketException('x');
      expect((await post(failing, 'q=bujes')).statusCode, 204);
    });

    test('an empty search says what it looked for, offers the ways on and '
        'tells the store', () async {
      final shell = _shell();
      shell['settings'] = {
        ...shell['settings'] as Map,
        'whatsapp': '+56 9 9835 7797',
        'product_visibility_stock_policy': 'available_only',
      };
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(shell: shell),
          '/productos?q=rueditas',
        )).readAsString(),
      );
      expect(html, contains('data-search-miss="rueditas"'));
      expect(html, contains('No encontramos «rueditas»'));
      expect(html, contains(PublicProductQuestion.notFoundLead));
      expect(
        html,
        contains(
          'https://wa.me/56998357797?text=${Uri.encodeComponent(PublicProductQuestion.notFoundMessage('rueditas'))}',
        ),
      );
      expect(html, contains('>Buscar en los agotados</a>'));
      expect(html, contains('window.vinabikeSearchMiss = searchMiss'));

      // A filter that empties it is not a word the store misses.
      final filtered = await (await _get(
        _FakeReads(shell: shell),
        '/productos?q=rueditas&min_price=900000',
      )).readAsString();
      expect(filtered, isNot(contains('data-search-miss=')));
      expect(filtered, contains('Quitar los filtros'));
    });

    test('the header\'s box asks by WhatsApp with the search', () async {
      final html = await _html();
      expect(html, contains('data-ask-missing="Hola, busqué'));
      expect(html, contains('miss(shownEmpty)'));
    });
  });

  group('header search', () {
    // 2026-10-24: the magnifier opens a box that suggests while the visitor
    // types, as the Flutter store's did before the move to HTML.
    final products = [
      {..._product(), 'total_count': 12},
      {
        ..._product(name: 'Horquilla vecina', sku: 'H912'),
        'id': '6f1d2a3e-0000-4000-8000-000000000912',
        'stock_quantity': 0,
        'inventory_qty': 0,
        'total_count': 12,
      },
    ];
    final services = [
      {
        ..._product(name: 'Mantención de horquilla', sku: 'S1'),
        'id': '6f1d2a3e-0000-4000-8000-0000000000s1',
        'price': 25000,
        'is_service': true,
      },
    ];
    const facets = <Object?>[
      {'facet_key': 'category', 'value_id': _child, 'item_count': 12},
      {'facet_key': 'category', 'value_id': _hidden, 'item_count': 3},
    ];

    // Since 2026-11-20 what the supplier brings is bought like what is on
    // the shelf and the box shows it without a tag («No decir directamente
    // que es a pedido»).
    test(
      'a sold-out product the supplier brings shows no tag in the box',
      () async {
        final reads = _SearchReads(
          products: [
            {
              ..._product(),
              'stock_quantity': 0,
              'inventory_qty': 0,
              'on_order': {
                'leadDaysMin': 3,
                'leadDaysMax': 5,
                'maxQuantity': 4,
              },
              'total_count': 1,
            },
          ],
        );
        final response = await _get(reads, '/buscar?q=horquilla');
        final json = jsonDecode(await response.readAsString()) as Map;
        final found = (json['products'] as List).cast<Map>().single;
        expect(found['out'], isFalse);
        expect(found.containsKey('order'), isFalse);
        // Every page's script draws it so.
        final page = await (await _get(reads, '/productos')).readAsString();
        expect(page, isNot(contains('A pedido')));
      },
    );

    test('/buscar answers the products, services and categories found, '
        'cached briefly and out of Google', () async {
      final reads = _SearchReads(
        products: products,
        services: services,
        facets: facets,
        brandRows: const [
          {'id': 'b1', 'name': 'Suntour', 'tenant_id': null, 'is_active': true},
        ],
      );
      final response = await _get(reads, '/buscar?q=horquilla');
      final json = jsonDecode(await response.readAsString()) as Map;

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], contains('application/json'));
      expect(response.headers['x-robots-tag'], contains('noindex'));
      expect(
        response.headers['cache-control'],
        'public, max-age=60, s-maxage=300',
      );
      expect(json['q'], 'horquilla');
      expect(json['all'], '/productos?q=horquilla');
      expect(json['total'], 12);
      final found = (json['products'] as List).cast<Map>();
      expect(found.map((p) => p['name']), [
        'Horquilla Suntour 29 Auron 35',
        'Horquilla vecina',
      ]);
      expect(found.first['brand'], 'Suntour');
      expect(found.first['price'], r'$ 550.000');
      expect(found.first['id'], 'H911');
      expect(found.first['value'], 550000);
      expect(found.first['path'], _canonical());
      expect(found.first['img'], 'https://example.invalid/h911.jpg');
      expect(found.map((p) => p['out']), [false, true]);
      expect(found.map((p) => p['order']), [null, null]);
      final workshop = (json['services'] as List).cast<Map>();
      expect(workshop.single['name'], 'Mantención de horquilla');
      expect(workshop.single['out'], false);
      // The category named by the words leads to itself; an unpublished one
      // is never offered, whatever it holds.
      expect(json['categories'], [
        {
          'name': 'Horquillas',
          'parent': 'Componentes',
          'count': 12,
          'path': '/productos/categoria/horquillas',
        },
      ]);
      // The catalog's own search, once for products and once for the
      // workshop, without the catalog's filters: the categories are only
      // counted (2026-10-29).
      expect(reads.catalogRequests.map((r) => r.searchQuery), [
        'horquilla',
        'horquilla',
      ]);
      expect(
        reads.catalogRequests.map((r) => (r.services, r.limit, r.facets)),
        [(false, 6, false), (true, 3, false)],
      );
      expect(reads.facetCountReads, [
        (term: 'horquilla', includeOutOfStock: false),
      ]);
    });

    test('a category the words do not name leads to itself filtered by the '
        'search', () async {
      final reads = _SearchReads(products: products, facets: facets);
      final json =
          jsonDecode(
                await (await _get(reads, '/buscar?q=suntour')).readAsString(),
              )
              as Map;
      expect(json['categories'], [
        {
          'name': 'Horquillas',
          'parent': 'Componentes',
          'count': 12,
          'path': '/productos/categoria/horquillas?q=suntour',
        },
      ]);
    });

    // 2026-12-04, the owner with «weinmann» in the box: «que encuentre la
    // marca en sí… que uno pueda seleccionar la marca y te lleve a todos los
    // productos de esa marca».
    const suntour = 'b0000000-0000-4000-8000-000000000001';
    const rockShox = 'b0000000-0000-4000-8000-000000000002';
    const generic = 'b0000000-0000-4000-8000-000000000003';
    const radical = 'b0000000-0000-4000-8000-000000000004';
    const brandFacets = <Object?>[
      {'facet_key': 'category', 'value_id': _child, 'item_count': 12},
      {
        'facet_key': 'brand',
        'value_id': suntour,
        'value_label': 'Suntour',
        'value_image': 'https://example.invalid/suntour.png',
        'item_count': 9,
      },
      {
        'facet_key': 'brand',
        'value_id': rockShox,
        'value_label': 'RockShox',
        'item_count': 2,
      },
      {
        'facet_key': 'brand',
        'value_id': radical,
        'value_label': 'Radical Mountain',
        'item_count': 3,
      },
      {
        'facet_key': 'brand',
        'value_id': generic,
        'value_label': 'Genérico',
        'item_count': 7,
      },
    ];
    Future<Map> searched(String query) async =>
        jsonDecode(
              await (await _get(
                _SearchReads(products: products, facets: brandFacets),
                '/buscar?$query',
              )).readAsString(),
            )
            as Map;

    test('a brand the words name leads to all its products, with its '
        'logo', () async {
      expect((await searched('q=suntour'))['brands'], [
        {
          'name': 'Suntour',
          'count': 9,
          'path': '/productos?brand=$suntour',
          'logo': 'https://example.invalid/suntour.png',
          'ground': 'url("https://example.invalid/suntour.png")',
          'initials': 'S',
        },
      ]);
      // Written apart, as the owner did («rock shox»), it is still the
      // brand the store writes together.
      expect(
        ((await searched('q=rock%20shox'))['brands'] as List).map(
          (b) => (b['name'], b['path']),
        ),
        [('RockShox', '/productos?brand=$rockShox')],
      );
      // Named among other words, it is that brand within the search.
      expect(
        ((await searched('q=horquilla%20suntour'))['brands'] as List)
            .single['path'],
        '/productos?q=horquilla+suntour&brand=$suntour',
      );
    });

    test('with no brand named, the brands of what is found, filtered by the '
        'search; never one that is no brand', () async {
      final json = await searched('q=horquilla');
      final brands = (json['brands'] as List).cast<Map>();
      expect(brands.map((b) => (b['name'], b['count'], b['path'])), [
        ('Suntour', 9, '/productos?q=horquilla&brand=$suntour'),
        ('Radical Mountain', 3, '/productos?q=horquilla&brand=$radical'),
        ('RockShox', 2, '/productos?q=horquilla&brand=$rockShox'),
      ]);
      // A brand with no logo shows its initials.
      expect(brands[1].containsKey('logo'), isFalse);
      expect(brands[1]['initials'], 'RM');
      // A word that only joins others names no brand: «con» is not
      // Continental, which would then hide the others.
      final joined =
          jsonDecode(
                await (await _get(
                  _SearchReads(
                    products: products,
                    facets: const [
                      {
                        'facet_key': 'brand',
                        'value_id': suntour,
                        'value_label': 'Continental',
                        'item_count': 4,
                      },
                      {
                        'facet_key': 'brand',
                        'value_id': rockShox,
                        'value_label': 'Maxxis',
                        'item_count': 6,
                      },
                    ],
                  ),
                  '/buscar?q=neumatico%20con%20camara',
                )).readAsString(),
              )
              as Map;
      expect((joined['brands'] as List).map((b) => b['name']), [
        'Maxxis',
        'Continental',
      ]);
    });

    test('«Incluir agotados» keeps the search and stock=all in each category '
        'and brand, as their counts include it', () async {
      final json = await searched('q=suntour&stock=all');
      expect(
        (json['categories'] as List).single['path'],
        '/productos/categoria/horquillas?q=suntour&stock=all',
      );
      expect(
        (json['brands'] as List).single['path'],
        '/productos?q=suntour&brand=$suntour&stock=all',
      );
      // «Horquillas» is named by «horquilla»: without «Incluir agotados» it
      // leads to its page as before; with it, to the search there.
      expect(
        ((await searched('q=horquilla&stock=all'))['categories'] as List)
            .single['path'],
        '/productos/categoria/horquillas?q=horquilla&stock=all',
      );
    });

    test('a category counts what its page lists, the unpublished categories '
        'below it too', () async {
      // 2026-11-01: «sillin» offered «Asientos 2» while the box listed nine,
      // seven of them in Asiento and Collerín, unpublished, below Asientos.
      const steerers = 'c0000000-0000-4000-8000-000000000004';
      final shell = _shell();
      shell['categories'] = [
        ...shell['categories'] as List,
        {
          'id': steerers,
          'name': 'Tubos de dirección',
          'parent_id': _child,
          'full_path': 'Componentes > Horquillas > Tubos de dirección',
          'show_on_website': false,
        },
      ];
      final reads = _SearchReads(
        shell: shell,
        products: products,
        facets: const [
          {'facet_key': 'category', 'value_id': _child, 'item_count': 2},
          {'facet_key': 'category', 'value_id': steerers, 'item_count': 5},
        ],
      );
      final json =
          jsonDecode(
                await (await _get(reads, '/buscar?q=suntour')).readAsString(),
              )
              as Map;
      // Componentes holds the same seven: the more specific one is offered.
      expect(json['categories'], [
        {
          'name': 'Horquillas',
          'parent': 'Componentes',
          'count': 7,
          'path': '/productos/categoria/horquillas?q=suntour',
        },
      ]);

      // With products of its own, Componentes is offered for those, after
      // the more specific one that holds more («shimano» → Shifters 14, not
      // Componentes 58).
      final broader = _SearchReads(
        shell: shell,
        products: products,
        facets: const [
          {'facet_key': 'category', 'value_id': _parent, 'item_count': 3},
          {'facet_key': 'category', 'value_id': _child, 'item_count': 2},
          {'facet_key': 'category', 'value_id': steerers, 'item_count': 5},
        ],
      );
      final both =
          jsonDecode(
                await (await _get(broader, '/buscar?q=suntour')).readAsString(),
              )
              as Map;
      expect((both['categories'] as List).map((c) => (c['name'], c['count'])), [
        ('Horquillas', 7),
        ('Componentes', 3),
      ]);
    });

    test('one letter reads nothing; a long term is cut', () async {
      final reads = _SearchReads(products: products, facets: facets);
      final short =
          jsonDecode(await (await _get(reads, '/buscar?q=h')).readAsString())
              as Map;
      expect(short['total'], 0);
      expect(short['products'], isEmpty);
      expect(reads.catalogRequests, isEmpty);

      await _get(reads, '/buscar?q=${'a' * 120}');
      expect(reads.catalogRequests.first.searchQuery, 'a' * 80);
    });

    test('«Incluir agotados» asks for what is out of stock and keeps it in '
        '«Ver todos»', () async {
      final reads = _SearchReads(products: products, facets: facets);
      final json =
          jsonDecode(
                await (await _get(
                  reads,
                  '/buscar?q=horquilla&stock=all',
                )).readAsString(),
              )
              as Map;
      final productRead = reads.catalogRequests.firstWhere((r) => !r.services);
      expect(productRead.includeOutOfStock, isTrue);
      expect(productRead.limit, 6);
      expect(
        reads.catalogRequests.firstWhere((r) => r.services).includeOutOfStock,
        isFalse,
      );
      // The database lists what can be bought first (20261024060000).
      expect((json['products'] as List).map((p) => (p as Map)['out']), [
        false,
        true,
      ]);
      expect(json['all'], '/productos?q=horquilla&stock=all');
      // Its categories count what it lists, the out of stock too.
      expect(reads.facetCountReads.single.includeOutOfStock, isTrue);

      final plain = _SearchReads(products: products, facets: facets);
      await _get(plain, '/buscar?q=horquilla');
      expect(plain.catalogRequests.first.includeOutOfStock, isFalse);
      expect(plain.catalogRequests.first.limit, 6);
    });

    test('the box and the catalog offer «Incluir agotados» while the store '
        'keeps what is out of stock out of its listings', () async {
      final page = await (await _get(
        _FakeReads(page: _page()),
        _canonical(),
      )).readAsString();
      expect(page, contains('class="srch-opt"'));
      expect(page, contains('Incluir agotados'));

      final catalog = _FakeReads(products: products, facets: facets);
      final widened = await (await _get(
        catalog,
        '/productos?q=horquilla&stock=all',
      )).readAsString();
      expect(catalog.catalogRequests.first.includeOutOfStock, isTrue);
      expect(
        widened,
        contains('<input type="checkbox" name="stock" value="all" checked/>'),
      );
      expect(widened, contains('<h2>Agotados</h2>'));

      // Only a search widens: a plain listing does not offer it.
      final listing = _FakeReads(products: products, facets: facets);
      final plain = await (await _get(
        listing,
        '/productos?stock=all',
      )).readAsString();
      expect(listing.catalogRequests.first.includeOutOfStock, isFalse);
      expect(plain, isNot(contains('<h2>Agotados</h2>')));

      // «no aparecen» in «Reglas de la tienda»: neither offers it.
      final hidden = _shell()
        ..['settings'] = {
          ...(_shell()['settings'] as Map),
          'product_visibility_search_out_of_stock': 'hide',
        };
      final closed = await (await _get(
        _FakeReads(products: products, facets: facets, shell: hidden),
        '/productos?q=horquilla',
      )).readAsString();
      expect(closed, isNot(contains('<h2>Agotados</h2>')));
      expect(closed, isNot(contains('class="srch-opt"')));

      // «aparecen en los listados»: a search already shows them.
      final all = _shell()
        ..['settings'] = {
          ...(_shell()['settings'] as Map),
          'product_visibility_stock_policy': 'all',
        };
      final open = await (await _get(
        _FakeReads(products: products, facets: facets, shell: all),
        '/productos?q=horquilla',
      )).readAsString();
      expect(open, isNot(contains('class="srch-opt"')));
    });

    test('every page carries the box; without JavaScript the magnifier is '
        'still the catalog search', () async {
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(page: _page()),
          _canonical(),
        )).readAsString(),
      );
      expect(
        html,
        contains(
          '<a aria-label="Buscar productos" aria-haspopup="dialog" '
          'aria-keyshortcuts="/" data-search-open href="/productos#buscar">',
        ),
      );
      expect(
        html,
        contains('<div class="srch" data-search hidden data-ask-missing='),
      );
      expect(html, contains('action="/productos" method="get"'));
      expect(html, contains('name="q"'));
      expect(html, contains("fetch(api + '/buscar?q='"));
      // Without a search origin the box asks its own page.
      expect(html, isNot(contains('data-api=')));
    });

    // 2026-10-25: a suggestion took 0.7–1.0 s, ~200 ms of it Firebase
    // Hosting relaying the request to Cloud Run; and while typing nothing
    // was drawn but the answer to exactly what was typed.
    test('the box asks the service directly, follows the typing and answers '
        'the store across origins only', () async {
      const direct = StorefrontConfig(
        supabaseUrl: 'https://example.invalid',
        publishableKey: 'test',
        searchOrigin: 'https://storefront-html.example.run.app',
      );
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(page: _page()),
          _canonical(),
          config: direct,
        )).readAsString(),
      );
      expect(
        html,
        contains('data-api="https://storefront-html.example.run.app"'),
      );
      // The connection opens with the box; the answer to a search the
      // typing continues is drawn meanwhile, and none is cancelled.
      expect(html, contains("link.rel = 'preconnect'"));
      expect(html, contains('var near = closest();'));
      expect(html, isNot(contains('.abort()')));
      expect(html, contains('setTimeout(ask, 90)'));
      // One question at a time, always about what is typed now.
      expect(html, contains('if (asking) return;'));

      Future<Response> from(String origin) => _get(
        _FakeReads(),
        '/buscar?q=cadena',
        config: direct,
        headers: {'origin': origin},
      );
      final store = await from('https://vinabike.cl');
      expect(
        store.headers['access-control-allow-origin'],
        'https://vinabike.cl',
      );
      expect(store.headers['vary'], contains('origin'));
      final www = await from('https://www.vinabike.cl');
      expect(
        www.headers['access-control-allow-origin'],
        'https://www.vinabike.cl',
      );
      final other = await from('https://otra-tienda.example');
      expect(other.headers['access-control-allow-origin'], isNull);
      // A short term answers at once, across origins too.
      final short = await _get(
        _FakeReads(),
        '/buscar?q=c',
        config: direct,
        headers: {'origin': 'https://vinabike.cl'},
      );
      expect(
        short.headers['access-control-allow-origin'],
        'https://vinabike.cl',
      );
      // A busy database's 503 too: without the header the box's page read
      // it as a CORS failure (2026-10-29).
      Future<Response> failing(String origin) => _get(
        _FakeReads(fail: true),
        '/buscar?q=cadena',
        config: direct,
        headers: {'origin': origin},
      );
      final busy = await failing('https://vinabike.cl');
      expect(busy.statusCode, 503);
      expect(
        busy.headers['access-control-allow-origin'],
        'https://vinabike.cl',
      );
      final busyOther = await failing('https://otra-tienda.example');
      expect(busyOther.statusCode, 503);
      expect(busyOther.headers['access-control-allow-origin'], isNull);
      // A page's 503 is read by nobody else.
      final page = await _get(
        _FakeReads(fail: true),
        '/productos',
        config: direct,
        headers: {'origin': 'https://vinabike.cl'},
      );
      expect(page.statusCode, 503);
      expect(page.headers['access-control-allow-origin'], isNull);
    });

    test('a misspelt search says what it looked for, and names the '
        'categories by it', () async {
      final reads = _SearchReads(
        products: [
          {..._product(name: 'Casco MTB Giro', sku: 'C1'), 'total_count': 1},
        ],
      )..corrections['kasco'] = 'casco';
      final json =
          jsonDecode(
                await (await _get(reads, '/buscar?q=kasco')).readAsString(),
              )
              as Map;
      expect(json['q'], 'kasco');
      expect(json['fixed'], 'casco');
      final plain =
          jsonDecode(
                await (await _get(reads, '/buscar?q=casco')).readAsString(),
              )
              as Map;
      expect(plain.containsKey('fixed'), isFalse);

      final html = await _withSharedFiles(
        await (await _get(reads, '/')).readAsString(),
      );
      expect(html, contains('Resultados para «<b>'));
      expect(html, contains('var q = d.fixed || d.q'));
    });

    test('few in stock: the box is told how many more are out of stock, '
        'and offers them instead of a dead end', () async {
      final reads = _StockSearchReads(
        products: [
          {
            ..._product(name: 'Neumático Kenda 29 x 2.25', sku: 'N1'),
            'total_count': 1,
          },
        ],
        all: 18,
      );
      final json =
          jsonDecode(
                await (await _get(
                  reads,
                  '/buscar?q=neumatico%2029',
                )).readAsString(),
              )
              as Map;
      expect(json['total'], 1);
      expect(json['agotados'], 17);
      final counted = reads.catalogRequests.where((r) => r.includeOutOfStock);
      expect(counted.single.limit, 1);
      expect(counted.single.services, isFalse);
      // Only the total: the category facets are the slowest read there is,
      // and its one row needs no photo, brand or identity.
      expect(counted.single.facets, isFalse);
      expect(counted.single.complete, isFalse);

      // With «Incluir agotados» they are listed already: nothing to count.
      reads.catalogRequests.clear();
      final all =
          jsonDecode(
                await (await _get(
                  reads,
                  '/buscar?q=neumatico%2029&stock=all',
                )).readAsString(),
              )
              as Map;
      expect(all.containsKey('agotados'), isFalse);
      expect(reads.catalogRequests.where((r) => r.limit == 1), isEmpty);

      // A full list in stock asks nothing more.
      final full = _StockSearchReads(
        products: [
          for (var n = 0; n < 6; n++)
            {..._product(name: 'Cadena $n', sku: 'K$n'), 'total_count': 22},
        ],
        all: 30,
      );
      final listed =
          jsonDecode(
                await (await _get(full, '/buscar?q=cadena')).readAsString(),
              )
              as Map;
      expect(listed.containsKey('agotados'), isFalse);
      expect(full.catalogRequests.where((r) => r.includeOutOfStock), isEmpty);

      final html = await _withSharedFiles(
        await (await _get(reads, '/')).readAsString(),
      );
      expect(html, contains('con stock hoy'));
      expect(html, contains('Ver también '));
      // A search only the workshop answers leads to all its services.
      expect(
        html,
        contains('href="/servicios">Ver todos los servicios del taller'),
      );
    });

    test('the box marks a decimal whole, with a comma as its point, and a '
        'number only where one starts', () async {
      final html = await _withSharedFiles(
        await (await _get(_FakeReads(), '/')).readAsString(),
      );
      expect(
        html,
        contains(
          r"function points(s) { return s.replace(/(\d),(?=\d)/g, '$1.'); }",
        ),
      );
      expect(html, contains(r'/[a-z0-9ñ]+(?:\.\d+)*/g'));
      expect(html, contains(r"!/[0-9.]/.test(folded.charAt(k - 1))"));
    });

    test('the same letters again, or from the next visitor, read nothing '
        'more; an answer missing its categories is asked again', () async {
      final reads = _SearchReads(products: products, facets: facets);
      for (var visit = 0; visit < 3; visit++) {
        final response = await _get(reads, '/buscar?q=horquilla');
        expect(response.statusCode, 200);
        expect((jsonDecode(await response.readAsString()) as Map)['total'], 12);
      }
      // One visit read it: the products with their categories, the workshop.
      expect(reads.catalogRequests, hasLength(2));
      // «Incluir agotados» is another answer.
      await _get(reads, '/buscar?q=horquilla&stock=all');
      expect(reads.catalogRequests, hasLength(4));

      // The facet read failed: the products are shown, and not kept.
      final partial = _SearchReads(products: products, facets: null);
      await _get(partial, '/buscar?q=horquilla');
      await _get(partial, '/buscar?q=horquilla');
      expect(partial.catalogRequests, hasLength(4));
    });

    test('the box says it is looking, asks a failed search once more, and '
        'then says so with a way to try again', () async {
      final html = await _withSharedFiles(
        await (await _get(_FakeReads(), '/')).readAsString(),
      );
      expect(html, contains('else if (!near && shown === null) waiting(q);'));
      expect(html, contains('Buscando «'));
      expect(html, contains('failed[key] = true;'));
      expect(html, contains('No pudimos buscar «'));
      expect(html, contains('data-search-retry'));
      // What a screen reader hears agrees in number.
      expect(html, contains("d.total === 1 ? '1 producto'"));
    });

    test('suggestions in a row read the shell once', () async {
      final reads = _FakeReads();
      for (final term in ['ca', 'cad', 'cade']) {
        expect((await _get(reads, '/buscar?q=$term')).statusCode, 200);
      }
      expect(reads.shellReads, 1);
      // A page still reads it fresh.
      await _get(reads, '/productos');
      expect(reads.shellReads, 2);
    });
  });

  // Every visit built its page from scratch (~0.4 s of reads, 2026-11-28):
  // a public page is now kept and answered from memory until the database
  // says something it shows changed (`PageCopies`).
  group('kept pages', () {
    late String stamp;
    late PageCopies copies;

    setUp(() {
      stamp = 'a';
      // Asked on every request: the test moves the stamp, not the clock.
      copies = PageCopies(stamp: () async => stamp, askEvery: Duration.zero);
    });

    // The same product, at another price.
    Map<String, dynamic> priced(int price) =>
        _page(product: {..._product(), 'price': price});

    test('a product page is answered from memory until something it shows '
        'changes', () async {
      final first = await _get(
        _FakeReads(page: priced(550000)),
        _canonical(),
        copies: copies,
      );
      expect(await first.readAsString(), contains(r'$550.000'));
      expect(first.headers['server-timing'], startsWith('data;dur='));

      // The base already says otherwise, but nothing told the server yet.
      final kept = await _get(
        _FakeReads(page: priced(610000)),
        _canonical(),
        copies: copies,
      );
      final keptHtml = await kept.readAsString();
      expect(keptHtml, contains(r'$550.000'));
      expect(keptHtml, isNot(contains(r'$610.000')));
      expect(kept.headers['server-timing'], startsWith('kept;dur='));
      expect(kept.headers['cache-control'], 'private, no-cache');
      expect(kept.headers['content-type'], 'text/html; charset=utf-8');

      stamp = 'b';
      final rebuilt = await _get(
        _FakeReads(page: priced(610000)),
        _canonical(),
        copies: copies,
      );
      final rebuiltHtml = await rebuilt.readAsString();
      expect(rebuiltHtml, contains(r'$610.000'));
      expect(rebuiltHtml, isNot(contains(r'$550.000')));
      expect(rebuilt.headers['server-timing'], startsWith('data;dur='));
    });

    test('the page a browser that takes gzip gets is kept apart', () async {
      final reads = _FakeReads(page: _page());
      final packed = await _get(
        reads,
        _canonical(),
        headers: {'accept-encoding': 'gzip, br'},
        copies: copies,
      );
      expect(packed.headers['content-encoding'], 'gzip');
      final plain = await _get(reads, _canonical(), copies: copies);
      expect(plain.headers['content-encoding'], isNull);
      expect(await plain.readAsString(), contains('<!DOCTYPE html>'));
      final again = await _get(
        reads,
        _canonical(),
        headers: {'accept-encoding': 'gzip, br'},
        copies: copies,
      );
      expect(again.headers['content-encoding'], 'gzip');
      expect(again.headers['server-timing'], startsWith('kept;'));
      expect(
        utf8.decode(gzip.decode(await again.read().expand((c) => c).toList())),
        contains('<!DOCTYPE html>'),
      );
      expect(copies.kept, 2);
    });

    test('the home, the catalog, a category and the site\'s own pages are '
        'kept', () async {
      final reads = _FakeReads(products: [_product()]);
      for (final path in [
        '/',
        '/productos',
        '/productos?page=2',
        '/productos/categoria/horquillas',
        '/servicios',
        '/contacto',
        '/guias',
      ]) {
        final first = await _get(reads, path, copies: copies);
        if (first.statusCode != 200) continue;
        await first.readAsString();
        final second = await _get(reads, path, copies: copies);
        expect(
          second.headers['server-timing'],
          startsWith('kept;'),
          reason: path,
        );
      }
      expect(copies.kept, greaterThanOrEqualTo(4));
    });

    test('a visitor\'s own pages and a search are read every time', () async {
      final reads = _FakeReads(products: [_product()], page: _page());
      for (final path in [
        '/carrito',
        '/checkout',
        '/cotizacion',
        '/cuenta',
        '/cuenta/login',
        '/buscar?q=horquilla',
        '/productos?q=horquilla',
        '/_html/productos',
        '/_html${_canonical()}',
      ]) {
        for (var visit = 0; visit < 2; visit++) {
          final answer = await _get(reads, path, copies: copies);
          expect(
            answer.headers['server-timing'] ?? '',
            isNot(startsWith('kept;')),
            reason: path,
          );
        }
      }
      // Neither is what a browser only asks the headers of.
      await _get(reads, _canonical(), method: 'HEAD', copies: copies);
      expect(copies.kept, 0);
    });

    test(
      'an ad\'s click id gets the kept page and leaves none of its own',
      () async {
        final reads = _FakeReads(page: _page());
        final clicked = await _get(
          reads,
          '${_canonical()}?fbclid=IwAR0abc',
          copies: copies,
        );
        expect(clicked.statusCode, 200);
        expect(copies.kept, 0);
        await _get(reads, _canonical(), copies: copies);
        expect(copies.kept, 1);
        final again = await _get(
          reads,
          '${_canonical()}?gclid=xyz&utm_source=google',
          copies: copies,
        );
        expect(again.headers['server-timing'], startsWith('kept;'));
        expect(await again.readAsString(), isNot(contains('gclid')));
      },
    );

    test('a redirect to the page\'s address is not kept', () async {
      final reads = _FakeReads(page: _page());
      final moved = await _get(
        reads,
        '/productos/otro-nombre/H911',
        copies: copies,
      );
      expect(moved.statusCode, 301);
      expect(copies.kept, 0);
    });

    test(
      'a page whose read fails answers «try again» and keeps nothing',
      () async {
        final failed = await _get(
          _FakeReads(fail: true),
          _canonical(),
          copies: copies,
        );
        expect(failed.statusCode, 503);
        expect(copies.kept, 0);
        final back = await _get(
          _FakeReads(page: _page()),
          _canonical(),
          copies: copies,
        );
        expect(back.statusCode, 200);
      },
    );
  });

  // The wait for the next page is spent while the visitor decides: Chrome
  // asks for it when the pointer rests on its link (Speculation Rules).
  test(
    'a page tells the browser it may read the next one before the click',
    () async {
      final html = await (await _get(_FakeReads(), '/')).readAsString();
      final rules = RegExp(
        r'<script type="speculationrules">(.*?)</script>',
        dotAll: true,
      ).firstMatch(html);
      expect(rules, isNotNull);
      final decoded = jsonDecode(rules!.group(1)!) as Map<String, dynamic>;
      // Read, never drawn: no script of the next page runs before the visit.
      expect(decoded.keys, ['prefetch']);
      final rule = (decoded['prefetch'] as List).single as Map<String, dynamic>;
      expect(rule['eagerness'], 'moderate');
      final where = (rule['where'] as Map)['and'] as List;
      expect(where.first, {'href_matches': '/*'});
      final left = ((where[1] as Map)['not'] as Map)['href_matches'] as List;
      // The visitor's own pages are read when asked for.
      expect(
        left,
        containsAll(['/carrito*', '/checkout*', '/cuenta*', '/pedido/*']),
      );
      // The hidden copy is nobody's next page.
      final hidden = await (await _get(
        _FakeReads(products: [_product()]),
        '/_html/productos',
      )).readAsString();
      expect(hidden, isNot(contains('speculationrules')));
    },
  );

  // The home's collage (2026-12-01): the shop's Instagram photos cover the
  // gallery edge to edge, newest first, with the text piece on them.
  group('collage', () {
    String photo(String id) =>
        'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/'
        'vinabike-assets/website/instagram/5443b130-cc28-45af-a420-cd500b288890/$id.jpg';
    final now = DateTime.now().toUtc();
    final items = [
      for (var index = 0; index < 14; index++)
        {
          'id': 'ig-$index',
          'kind': index.isEven ? 'story' : 'post',
          'type': 'IMAGE',
          'image': photo('ig-$index'),
          'permalink': index.isEven
              ? null
              : 'https://www.instagram.com/p/ig-$index/',
          'taken_at': now.subtract(Duration(days: index * 3)).toIso8601String(),
          'origin': 'api',
        },
    ];
    Map<String, dynamic> collageShell() {
      final shell = _shell();
      return {
        ...shell,
        'settings': {
          ...(shell['settings'] as Map<String, dynamic>),
          'instagram': 'https://www.instagram.com/vina.bike',
          'instagram_media_v1': jsonEncode({'version': 1, 'items': items}),
        },
      };
    }

    Map<String, dynamic> home(Map<String, dynamic> data) => {
      'id': 'home',
      'slug': 'inicio',
      'is_published': true,
      'website_blocks': [
        {
          'id': 'gl-collage',
          'block_type': 'gallery',
          'order_index': 0,
          'is_visible': true,
          'block_data': data,
        },
      ],
    };

    const collage = {
      'eyebrow': 'Instagram · @vina.bike',
      'title': 'Desde el taller',
      'subtitle': 'Lo último de nuestras historias y publicaciones.',
      'buttonText': 'Síguenos en Instagram',
      'note': 'Se actualiza solo con cada historia y publicación.',
      'layout': 'collage',
      'source': 'instagram',
      'fullBleed': true,
      'instagramItems': {
        'ig-0': {'link': '/productos', 'focalPointY': 0.68},
        'ig-2': {'hidden': true},
      },
    };

    test('the newest photos cover the block, each in its three places', () async {
      final html = await _withSharedFiles(
        await (await _get(
          _FakeReads(homeRow: home(collage), shell: collageShell()),
          '/',
        )).readAsString(),
      );
      expect(
        html,
        contains('<section class="clg" aria-labelledby="clg-gl-collage">'),
      );
      // Twelve places on a desktop: the newest twelve that are not hidden.
      final tiles = RegExp(r'<li class="clg-t[^"]*"').allMatches(html).length;
      expect(tiles, 12);
      expect(html, isNot(contains(photo('ig-2'))));
      // The publications first (ig-1…ig-13), then the stories: ig-12, the
      // oldest story, has no place.
      expect(html, contains(photo('ig-13')));
      expect(html, isNot(contains(photo('ig-12'))));
      // The newest publication takes the tall place in each composition.
      expect(
        html,
        contains(
          '<li class="clg-t" style="--clg-pl:0%;--clg-pt:0%;--clg-pw:36.923%;--clg-ph:37.647%;--clg-pz:1;'
          '--clg-tl:63.802%;--clg-tt:0%;--clg-tw:36.198%;--clg-th:54.889%;--clg-tz:5;'
          '--clg-dl:38.889%;--clg-dt:0%;--clg-dw:20.833%;--clg-dh:83.281%;--clg-dz:10">',
        ),
      );
      // Its own link, framing and the date in its chip.
      expect(
        html,
        contains(
          '<a aria-label="Historia de hoy. Abre el enlace" href="/productos">',
        ),
      );
      expect(html, contains('style="object-position:50% 68%"'));
      expect(html, contains('<span class="clg-when clg-on">Hoy</span>'));
      // A story leads to the profile, a post to itself, in a new tab.
      expect(
        html,
        contains('aria-label="Publicación de hace 3 días. Abre Instagram"'),
      );
      expect(html, contains('href="https://www.instagram.com/p/ig-1/"'));
      expect(html, contains('target="_blank" rel="noopener"'));
      // The seventh is not on a phone, the tenth not on a tablet either.
      expect(html, contains('<li class="clg-t clg-np" style="--clg-tl:'));
      expect(
        html,
        contains('<li class="clg-t clg-np clg-nt" style="--clg-dl:'),
      );
      // The text piece, the button to the profile and the badge.
      expect(
        html,
        contains(
          '<h2 class="clg-title" id="clg-gl-collage">Desde el taller</h2>',
        ),
      );
      expect(html, contains('class="clg-btn"'));
      expect(html, contains('href="https://www.instagram.com/vina.bike"'));
      expect(html, contains('Síguenos en Instagram'));
      expect(html, contains('<span class="clg-av" aria-hidden="true">'));
      expect(html, contains('<svg class="clg-cn" viewBox="0 0 440 400"'));
      // The stylesheet picks the composition by the block's own width.
      expect(html, contains('@container (min-width:600px){'));
      expect(html, contains('@container (min-width:1200px){'));
    });

    // The collage shares the home's stylesheet with the carousel's canvas
    // layers (`.cl`, `.cl-btn`…). Its first version (2026-12-01) was named
    // `.cl` too: every layer of the seven slides took its
    // `position:relative` and fell under the slide's first image, out of
    // sight, until the owner saw the slides empty. Its classes are its own.
    test('the collage styles only its own classes, none of another block', () {
      Set<String> classes(String css) => {
        for (final match in RegExp(
          r'\.(-?[_a-zA-Z][\w-]*)',
        ).allMatches(css.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')))
          match[1]!,
      };
      final collage = collageCss();
      final own = classes(collage);
      expect(own, contains('clg'));
      expect(
        own.where((name) => name != 'clg' && !name.startsWith('clg-')),
        isEmpty,
      );
      final home = homePageCss(WebsiteThemeRoles.resolve((_) => ''));
      expect(home, contains(collage));
      expect(
        classes(home.replaceFirst(collage, '')).intersection(own),
        isEmpty,
      );
    });

    // The pieces are stacked with z-index 1–21 and the sticky header is 10:
    // without its own stacking context, scrolling the home on a desktop
    // put the blue bike and the shop's front over the header (2026-12-01,
    // the owner: «whats fucking wrong with this?»).
    test('the collage keeps its layers under the sticky header', () {
      expect(
        collageCss(),
        contains(
          '.clg{container-type:inline-size;position:relative;isolation:isolate;',
        ),
      );
      expect(
        storefrontCss(
          primary: '#123f68',
          accent: '#ff6f00',
          headingFont: 'Oswald',
          bodyFont: 'Barlow',
        ),
        contains('.top{position:sticky;top:0;z-index:10;'),
      );
    });

    test('a collage of the block\'s own photos keeps their order', () async {
      final html = await (await _get(
        _FakeReads(
          homeRow: home({
            'title': 'El taller',
            'layout': 'collage',
            'images': [
              {'imageUrl': photo('a'), 'altText': 'El taller'},
              {'imageUrl': ''},
              {'imageUrl': photo('c'), 'link': '/servicios'},
            ],
          }),
          shell: collageShell(),
        ),
        '/',
      )).readAsString();
      expect(RegExp(r'<li class="clg-t').allMatches(html).length, 2);
      expect(html, contains('alt="El taller"'));
      expect(html, contains('href="/servicios"'));
      // No Instagram glyph nor chips: the photos are the block's.
      expect(html, isNot(contains('<span class="clg-when')));
    });
  });

  // The home's ribbon (2026-12-02), «Cinta»: the owner chose it over the
  // collage, the photos as tall as the block and the date inside each one;
  // on the phone, one line («Instagram · @vina.bike») and two icon buttons.
  group('ribbon', () {
    String photo(String id) =>
        'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/'
        'vinabike-assets/website/instagram/5443b130-cc28-45af-a420-cd500b288890/$id.jpg';
    final now = DateTime.now().toUtc();
    List<Map<String, dynamic>> items(int count) => [
      for (var index = 0; index < count; index++)
        {
          'id': 'ig-$index',
          'kind': index.isEven ? 'story' : 'post',
          'type': 'IMAGE',
          'image': photo('ig-$index'),
          'permalink': index.isEven
              ? null
              : 'https://www.instagram.com/p/ig-$index/',
          'taken_at': now.subtract(Duration(days: index * 3)).toIso8601String(),
          'origin': 'api',
        },
    ];
    Map<String, dynamic> shell(int count) {
      final base = _shell();
      return {
        ...base,
        'settings': {
          ...(base['settings'] as Map<String, dynamic>),
          'instagram': 'https://www.instagram.com/vina.bike',
          'instagram_media_v1': jsonEncode({
            'version': 1,
            'items': items(count),
          }),
        },
      };
    }

    Map<String, dynamic> home(Map<String, dynamic> data) => {
      'id': 'home',
      'slug': 'inicio',
      'is_published': true,
      'website_blocks': [
        {
          'id': 'gl-ribbon',
          'block_type': 'gallery',
          'order_index': 0,
          'is_visible': true,
          'block_data': data,
        },
      ],
    };

    const ribbon = {
      'eyebrow': 'Instagram · @vina.bike',
      'title': 'Desde el taller',
      'subtitle': 'Lo último de nuestras historias y publicaciones.',
      'buttonText': 'Síguenos en Instagram',
      'note': 'Se actualiza solo con cada historia y publicación.',
      'layout': 'ribbon',
      'source': 'instagram',
      'fullBleed': true,
      'instagramItems': {
        'ig-0': {'link': '/productos', 'focalPointY': 0.68},
        'ig-2': {'hidden': true},
      },
    };

    // Owner, 2026-12-10: «¿podemos optimizar qué tan rápido y fluido
    // aparecen las imágenes?». Each photo came whole, at 1.080 px or more,
    // to pass 349 px wide.
    test('a photo brings the copy its place needs', () async {
      Map<String, dynamic> copy(String id, {String as = 'webp'}) => {
        'source_url': photo(id),
        'source_width': 720,
        'source_height': 1280,
        'variants': [
          for (final width in [400, 720])
            {
              'width': width,
              'height': width * 16 ~/ 9,
              'url': 'https://example.invalid/$id-$width.$as',
            },
        ],
      };
      final reads = {
        ...shell(14),
        'photo_copies': [copy('ig-1'), copy('ig-3', as: 'jpg')],
      };
      String img(String html, String id) => RegExp(
        '<img[^>]* src="${RegExp.escape(photo(id))}"[^>]*>',
      ).firstMatch(html)!.group(0)!;
      final html = await (await _get(
        _FakeReads(homeRow: home(ribbon), shell: reads),
        '/',
      )).readAsString();
      final first = img(html, 'ig-1');
      // The copy as wide as the photo does for it.
      expect(
        first,
        contains(
          'srcset="https://example.invalid/ig-1-400.webp 400w, '
          'https://example.invalid/ig-1-720.webp 720w"',
        ),
      );
      expect(
        first,
        contains(
          'sizes="(max-width: 599px) 220px, (max-width: 1199px) 293px, '
          '349px"',
        ),
      );
      // Without a copy, or with one that may not look the same: the photo.
      expect(img(html, 'ig-3'), isNot(contains('srcset')));
      expect(img(html, 'ig-5'), isNot(contains('srcset')));

      // A smaller ribbon shows smaller photos.
      final smaller = await (await _get(
        _FakeReads(
          homeRow: home({...ribbon, 'contentScale': 0.6}),
          shell: reads,
        ),
        '/',
      )).readAsString();
      expect(
        img(smaller, 'ig-1'),
        contains(
          'sizes="(max-width: 599px) 132px, (max-width: 1199px) 176px, '
          '210px"',
        ),
      );
    });

    test('every photo passes twice, the copy hidden, its date inside', () async {
      final html = await (await _get(
        _FakeReads(homeRow: home(ribbon), shell: shell(14)),
        '/',
      )).readAsString();
      expect(
        html,
        contains(
          '<section class="rb rb-move" aria-labelledby="rb-gl-ribbon" style="--rb-n:13">',
        ),
      );
      // Thirteen photos (the hidden one out), then their copy for the loop,
      // out of the screen reader and the keyboard.
      expect(RegExp(r'<li class="rb-c">').allMatches(html).length, 13);
      expect(
        RegExp(
          r'<li class="rb-c rb-copy" aria-hidden="true">',
        ).allMatches(html).length,
        13,
      );
      expect(html, isNot(contains(photo('ig-2'))));
      expect(RegExp(r'tabindex="-1"').allMatches(html).length, 13);
      // The publications first: the ribbon starts with the newest one.
      final first = html.indexOf('<li class="rb-c">');
      expect(
        html.indexOf(photo('ig-1'), first),
        lessThan(html.indexOf(photo('ig-0'), first)),
      );
      // The date inside the photo, the story's bar, its link and framing.
      expect(html, contains('<span class="rb-when rb-on">Hoy</span></a>'));
      expect(html, contains('<span class="rb-seg" aria-hidden="true"></span>'));
      expect(
        html,
        contains(
          '<a aria-label="Historia de hoy. Abre el enlace" href="/productos">',
        ),
      );
      expect(html, contains('style="object-position:50% 68%"'));
      // The text, the button and, for the phone, the round one; «Pausar»
      // waits for its script.
      expect(
        html,
        contains('<h2 class="rb-title" id="rb-gl-ribbon">Desde el taller</h2>'),
      );
      expect(html, contains('class="rb-btn"'));
      expect(html, contains('class="rb-follow"'));
      expect(html, contains('aria-label="Síguenos en Instagram"'));
      expect(
        html,
        contains(
          '<button class="rb-pause" type="button" hidden aria-pressed="false" aria-label="Pausar las fotos">',
        ),
      );
      expect(html, contains('b.hidden=false'));
    });

    test('a few photos stay still: no copy, no pause', () async {
      final html = await (await _get(
        _FakeReads(
          homeRow: home({...ribbon, 'instagramItems': {}}),
          shell: shell(4),
        ),
        '/',
      )).readAsString();
      expect(
        html,
        contains('<section class="rb" aria-labelledby="rb-gl-ribbon"'),
      );
      expect(RegExp(r'<li class="rb-c">').allMatches(html).length, 4);
      expect(html, isNot(contains('rb-copy" aria-hidden')));
      expect(html, isNot(contains('<button class="rb-pause"')));
      expect(html, isNot(contains('b.hidden=false')));
    });

    test('it moves by one list; the phone is one line over the photos', () {
      final css = ribbonCss();
      expect(
        css,
        contains(
          '@keyframes rb-move{to{transform:translateX(calc(var(--rb-n) * (var(--rb-pw) + var(--rb-g)) * -1))}}',
        ),
      );
      final phone = RegExp(
        r'@container \(max-width:599\.98px\)\{(.*?)\n\}',
        dotAll: true,
      ).firstMatch(css)![1]!;
      expect(phone, contains('.rb-lede,.rb-note,.rb-btn,.rb-cn{display:none}'));
      expect(phone, contains('.rb-follow{display:grid}'));
      expect(phone, contains('clip:rect(0 0 0 0)'));
      // The photos' height, times the block's own size (`--cs`).
      expect(phone, contains('--rb-h:calc(391px * var(--cs,1))'));
      expect(phone, contains('color:var(--rb-ink)'));
      // Beside the text, the photos are as tall as the block.
      expect(css, contains('.rb-in{height:calc(620px * var(--cs,1));'));
      expect(css, contains('--rb-h:calc(620px * var(--cs,1))'));
      expect(css, contains('.rb-in{height:calc(520px * var(--cs,1));'));
      // Pointing, being in it or «Pausar» stops it; less motion, still.
      expect(
        css,
        contains(
          '.rb-paused .rb-strip,.rb-rail:hover .rb-strip,.rb-rail:focus-within .rb-strip{animation-play-state:paused}',
        ),
      );
      expect(
        css,
        contains(
          '@media (prefers-reduced-motion:reduce){.rb-move .rb-strip{animation:none}',
        ),
      );
    });

    test('it is on the background the operator gives it, in an ink that '
        'reads there', () async {
      Future<String> section(Map<String, dynamic>? style) async {
        final html = await (await _get(
          _FakeReads(
            homeRow: home({...ribbon, 'style': ?style}),
            shell: shell(2),
          ),
          '/',
        )).readAsString();
        return RegExp(r'<section class="rb[^>]*>').firstMatch(html)![0]!;
      }

      expect(await section(null), isNot(contains('--rb-ground:')));
      expect(
        await section({'backgroundColor': '#FFB71C1C'}),
        allOf(
          contains('class="rb rb-own"'),
          contains('--rb-ground:rgb(183 28 28)'),
        ),
      );
      expect(
        await section({'backgroundColor': '#FFF4F1EA'}),
        contains('class="rb rb-own rb-lt"'),
      );
    });

    test('the ribbon styles only its own classes, under the sticky header', () {
      Set<String> classes(String css) => {
        for (final match in RegExp(
          r'\.(-?[_a-zA-Z][\w-]*)',
        ).allMatches(css.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')))
          match[1]!,
      };
      final ribbon = ribbonCss();
      final own = classes(ribbon);
      expect(own, contains('rb'));
      expect(
        own.where((name) => name != 'rb' && !name.startsWith('rb-')),
        isEmpty,
      );
      final home = homePageCss(WebsiteThemeRoles.resolve((_) => ''));
      expect(home, contains(ribbon));
      expect(classes(home.replaceFirst(ribbon, '')).intersection(own), isEmpty);
      expect(
        ribbon,
        contains(
          '.rb{container-type:inline-size;position:relative;isolation:isolate;',
        ),
      );
    });
  });

  // On 2026-12-03 a crawler asked for every product page at two a second
  // on top of the shop's day; the database slowed down and the server kept
  // sending it reads, each one cancelled at its limit: 4,133 requests in 96
  // minutes and two thirds of the store's answers a 503. A program's page
  // now takes its turn (`MachineTurns`) and is not built at all while the
  // database is strained (`DatabaseStrain`).
  group('a program takes its turn', () {
    const crawler = {'user-agent': 'crwl/0.1 (+https://example.org/crwl)'};
    const person = {
      'user-agent':
          'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like '
          'Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
    };

    DatabaseStrain strained() {
      final strain = DatabaseStrain(onStrained: (_, _) {});
      for (var i = 0; i < 3; i++) {
        strain.failed();
      }
      return strain;
    }

    test('with the database strained a crawler is told when to come back '
        'and nothing is read', () async {
      final reads = _FakeReads(page: _page(), products: [_product()]);
      final turns = MachineTurns(strain: strained());
      for (final path in [_canonical(), '/productos', '/', '/no-existe']) {
        final response = await _get(
          reads,
          path,
          headers: crawler,
          machines: turns,
        );
        expect(response.statusCode, 503, reason: path);
        expect(response.headers['retry-after'], '30');
        expect(response.headers['x-robots-tag'], 'noindex');
        expect(response.headers['cache-control'], 'private, no-cache');
        expect(await response.readAsString(), contains('Vuelve a pedir'));
      }
      expect(reads.requested, isEmpty);
      expect(reads.catalogRequests, isEmpty);
      expect(reads.shellReads, 0);
    });

    test('a person\'s page is built all the same', () async {
      final reads = _FakeReads(page: _page());
      final response = await _get(
        reads,
        _canonical(),
        headers: person,
        machines: MachineTurns(strain: strained()),
      );
      expect(response.statusCode, 200);
      expect(reads.requested, hasLength(1));
    });

    test('a page this server keeps is handed to a crawler even then', () async {
      final copies = PageCopies(
        stamp: () async => 'a',
        askEvery: Duration.zero,
      );
      final strain = DatabaseStrain(onStrained: (_, _) {});
      final turns = MachineTurns(strain: strain, restShare: 0);
      final built = await _get(
        _FakeReads(page: _page()),
        _canonical(),
        headers: person,
        copies: copies,
        machines: turns,
      );
      expect(built.statusCode, 200);
      for (var i = 0; i < 3; i++) {
        strain.failed();
      }

      final reads = _FakeReads(page: _page());
      final kept = await _get(
        reads,
        _canonical(),
        headers: crawler,
        copies: copies,
        machines: turns,
      );
      expect(kept.statusCode, 200);
      expect(kept.headers['server-timing'], startsWith('kept;dur='));
      expect(reads.requested, isEmpty);
      // One it does not keep is not built for it.
      final other = await _get(
        reads,
        '/productos',
        headers: crawler,
        copies: copies,
        machines: turns,
      );
      expect(other.statusCode, 503);
    });

    test('a crawler\'s pages are built one at a time: the one that cannot '
        'wait is told to come back, a person is not held', () async {
      final turns = MachineTurns(
        restShare: 0,
        maxWait: const Duration(milliseconds: 30),
      );
      final held = _HeldReads(page: _page());
      final first = _get(held, _canonical(), headers: crawler, machines: turns);
      await pumpEventQueue();
      expect(turns.taken, isTrue);

      final reads = _FakeReads(page: _page(), products: [_product()]);
      final second = await _get(
        reads,
        '/productos',
        headers: crawler,
        machines: turns,
      );
      expect(second.statusCode, 429);
      expect(second.headers['retry-after'], '10');
      expect(second.headers['x-robots-tag'], 'noindex');
      expect(reads.catalogRequests, isEmpty);

      final human = await _get(
        reads,
        _canonical(),
        headers: person,
        machines: turns,
      );
      expect(human.statusCode, 200);

      held.hold.complete();
      expect((await first).statusCode, 200);
      await pumpEventQueue();
      expect(turns.taken, isFalse);
      // The lane is free again: the crawler's next page is built.
      final third = await _get(
        reads,
        '/productos',
        headers: crawler,
        machines: turns,
      );
      expect(third.statusCode, 200);
    });

    test('a crawler\'s page that fails gives its turn back', () async {
      final turns = MachineTurns(restShare: 0);
      final failed = await _get(
        _FakeReads(fail: true),
        _canonical(),
        headers: crawler,
        machines: turns,
      );
      expect(failed.statusCode, 503);
      expect(failed.headers['retry-after'], '5');
      expect(turns.taken, isFalse);
    });

    test('without turns every page is built as it is asked', () async {
      final reads = _FakeReads(page: _page());
      final response = await _get(reads, _canonical(), headers: crawler);
      expect(response.statusCode, 200);
      expect(reads.requested, hasLength(1));
    });
  });
  // R-42 (2026-12-09): «En bici a Lo Vásquez» opened the home until the
  // morning after the ride, because nothing said until when. A block or a
  // slide with dates leaves the site on its own, and a page kept in memory
  // is built again at that moment although nothing in the database moved.
  group('dates of a block or a slide', () {
    // December in Chile is UTC−3: the ride's slide ends «mar 8 dic, 23:59».
    const rideEnd = {'until': '2026-12-09T02:59:00Z'};
    const christmas = {
      'from': '2026-12-14T03:00:00Z',
      'until': '2026-12-25T02:59:00Z',
    };
    final afterRide = DateTime.utc(2026, 12, 9, 11, 30);

    Map<String, dynamic> slide(String title, [Map<String, String>? schedule]) =>
        {
          'title': title,
          'imageUrl': 'https://example.invalid/${title.hashCode}.webp',
          'schedule': ?schedule,
        };
    Map<String, dynamic> carousel(List<Map<String, dynamic>> slides) => {
      'id': 'car',
      'block_type': 'carousel',
      'order_index': 0,
      'is_visible': true,
      'block_data': {'slides': slides},
    };
    Map<String, dynamic> hero(
      String id,
      String title,
      int order, [
      Map<String, String>? schedule,
    ]) => {
      'id': id,
      'block_type': 'hero',
      'order_index': order,
      'is_visible': true,
      'block_data': {'title': title, 'subtitle': '', 'schedule': ?schedule},
    };
    Map<String, dynamic> home(List<Map<String, dynamic>> blocks) => {
      'id': 'home',
      'slug': 'inicio',
      'is_published': true,
      'website_blocks': blocks,
    };

    test('a visitor gets only what is within its dates', () async {
      final response = await _get(
        _FakeReads(
          homeRow: home([
            carousel([
              slide('En bici a Lo Vásquez', rideEnd),
              slide('Bicicletas para niños'),
              slide('Navidad', christmas),
            ]),
            hero('night', 'Packs de la noche', 1, rideEnd),
            hero('shop', 'Taller de bicicletas', 2),
          ]),
        ),
        '/',
        clock: () => afterRide,
      );
      final html = await response.readAsString();
      expect(html, contains('Bicicletas para niños'));
      expect(html, contains('Taller de bicicletas'));
      for (final gone in [
        'Lo Vásquez',
        'LO VÁSQUEZ',
        'Navidad',
        'NAVIDAD',
        'PACKS DE LA NOCHE',
      ]) {
        expect(html, isNot(contains(gone)), reason: gone);
      }
      // When the page changes is the server's: it would tell a campaign's
      // date before the campaign.
      expect(response.headers.keys, isNot(contains(pageValidUntilHeader)));
    });

    test(
      'a carousel whose every slide is out of its dates is not drawn',
      () async {
        final html = await (await _get(
          _FakeReads(
            homeRow: home([
              carousel([slide('En bici a Lo Vásquez', rideEnd)]),
              hero('shop', 'Taller de bicicletas', 1),
            ]),
          ),
          '/',
          clock: () => afterRide,
        )).readAsString();
        expect(html, isNot(contains('<section class="car')));
        expect(html, isNot(contains('Lo Vásquez')));
        expect(html, contains('Taller de bicicletas'));
      },
    );

    test('a kept home is built again the minute a date passes', () async {
      var now = DateTime.utc(2026, 12, 9, 2, 50);
      final copies = PageCopies(stamp: () async => 'same', now: () => now);
      final reads = _FakeReads(
        homeRow: home([
          carousel([
            slide('En bici a Lo Vásquez', rideEnd),
            slide('Bicicletas para niños'),
          ]),
        ]),
      );
      Future<Response> visit() =>
          _get(reads, '/', copies: copies, clock: () => now);

      final first = await visit();
      expect(await first.readAsString(), contains('Lo Vásquez'));
      expect(first.headers.keys, isNot(contains(pageValidUntilHeader)));
      now = DateTime.utc(2026, 12, 9, 2, 58);
      final kept = await visit();
      expect(kept.headers['server-timing'], startsWith('kept;'));
      expect(await kept.readAsString(), contains('Lo Vásquez'));

      now = DateTime.utc(2026, 12, 9, 2, 59);
      final after = await visit();
      expect(after.headers['server-timing'], isNot(startsWith('kept;')));
      final html = await after.readAsString();
      expect(html, isNot(contains('Lo Vásquez')));
      expect(html, contains('Bicicletas para niños'));
      expect(after.headers.keys, isNot(contains(pageValidUntilHeader)));
    });

    test(
      'the editor keeps what is out of its dates, marked with when',
      () async {
        String b64(Map<String, Object?> v) =>
            base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
        final token =
            '${b64({'alg': 'HS256'})}.'
            '${b64({'sub': '7e570000-0000-4000-8000-0000000000ee'})}.'
            '${'x' * 43}';
        final now = DateTime.now().toUtc();
        final ended = now.subtract(const Duration(days: 1));
        final starts = now.add(const Duration(days: 5));
        final response = await _get(
          _FakeReads(),
          '/_html/editor/borrador',
          method: 'POST',
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'page': {'home': true},
            'blocks': [
              carousel([
                slide('En bici a Lo Vásquez', {
                  'until': ended.toIso8601String(),
                }),
                slide('Bicicletas para niños'),
              ]),
              hero('xmas', 'Navidad', 1, {'from': starts.toIso8601String()}),
            ],
          }),
        );
        expect(response.statusCode, 200);
        final html =
            (jsonDecode(await response.readAsString()) as Map)['html']
                as String;
        // The ended slide is still there to be picked, saying so.
        expect(html, contains('Lo Vásquez'));
        expect(
          html,
          contains(
            '<span class="car-when">No se ve · terminó '
            '${websiteScheduleMoment(ended, now: now)}</span>',
          ),
        );
        // The block that has not started is veiled, with its start.
        expect(html, contains('data-hidden="fechas"'));
        expect(
          html,
          contains(
            'data-hidden-label="No se ve · desde '
            '${websiteScheduleMoment(starts, now: now)}"',
          ),
        );
      },
    );
    test('a title written on two lines reads as two words', () async {
      final html = await (await _get(
        _FakeReads(
          homeRow: home([
            {
              'id': 'canvas',
              'block_type': 'canvas',
              'order_index': 0,
              'is_visible': true,
              'block_data': {
                'elements': [
                  {
                    'id': 't',
                    'type': 'text',
                    'text': 'Neumáticos\nMaxxis',
                    'heading': true,
                    'x': 80,
                    'y': 120,
                    'w': 600,
                    'h': 160,
                    'fontSize': 64,
                  },
                ],
              },
            },
          ]),
        ),
        '/',
        clock: () => afterRide,
      )).readAsString();
      expect(html, contains('Neumáticos <br/>Maxxis'));
    });
  });
}
