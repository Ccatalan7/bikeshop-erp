import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:vinabike_public_core/modules/website/models/website_catalog_price.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';
import 'package:vinabike_public_core/public_store/models/cart_suggestions_copy.dart';
import 'package:vinabike_public_core/public_store/models/customer_chat_words.dart';
import 'package:vinabike_public_core/public_store/models/customer_portal_snapshot.dart';
import 'package:vinabike_public_core/public_store/models/public_commerce_product_projection.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';
import 'package:vinabike_public_core/public_store/models/public_product_identity_columns.dart';
import 'package:vinabike_public_core/public_store/models/public_product_model.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';

import 'block_product_picks.dart';
import 'database_gate.dart';
import 'machine_turns.dart';
import 'storefront_config.dart';
import 'storefront_shell.dart';

/// What every page reads first: the shell (`get_public_storefront_shell_v1`)
/// and the payment methods the store can confirm, at the same time.
typedef ShellReads = ({Map<String, dynamic> shell, Object? payments});

/// A product page: the shell and the page read
/// (`get_public_product_page_v2`, by SKU or by id), in one round trip.
typedef ProductPageReads = ({
  Map<String, dynamic> shell,
  Object? payments,
  Map<String, dynamic>? page,
});

/// A product the page does not show, by its code
/// (`get_public_retired_product_v1`, 20261211201500): whether it was hidden
/// on purpose (the page answers 410; otherwise it fails another step of the
/// rule and answers 404), the category the page links to (the nearest with
/// something for sale; null for the whole catalog) and the like products that
/// can be bought today, completed as the product page's related ones: their
/// sold-out offers, their brands' rows and the copies of their photos.
typedef RetiredProductReads = ({
  bool hidden,
  String? categoryId,
  List<Object?> related,
  List<Object?> brandRows,
  List<Object?> thumbnails,
});

/// One catalog listing, already scoped to its categories.
class CatalogRequest {
  const CatalogRequest({
    required this.categoryIds,
    required this.searchQuery,
    required this.brandIds,
    required this.specFilters,
    required this.minPrice,
    required this.maxPrice,
    required this.onlyInStock,
    required this.sortBy,
    required this.limit,
    required this.offset,
    this.services = false,
    this.facets = true,
    this.optionLabels = true,
    this.includeOutOfStock = false,
    this.complete = true,
    this.eachColor = false,
  });

  final List<String>? categoryIds;
  final String searchQuery;
  final List<String> brandIds;
  final Map<String, List<String>>? specFilters;
  final double? minPrice;
  final double? maxPrice;

  /// The visitor's availability filter; the site's stock policy is applied by
  /// the listing read itself.
  final bool onlyInStock;
  final String sortBy;
  final int limit;
  final int offset;

  /// `/servicios`: the workshop's services instead of the products.
  final bool services;

  /// A search the visitor widens to what is out of stock («Incluir
  /// agotados»); the database lets it through only when the store offers it
  /// (`p_include_out_of_stock`, 20261024050000).
  final bool includeOutOfStock;

  /// Whether to read the filters too (facets and option names); a price
  /// list reads only its rows.
  final bool facets;

  /// With [facets], whether to read the spec options' names too: the
  /// header's search (`/buscar`) wants only where its products are.
  final bool optionLabels;

  /// Whether to complete the rows (identity columns, brands, card photos).
  /// A read that only wants `total_count` does not: the box's count of what
  /// is out of stock read three more tables for one row (2026-10-29).
  final bool complete;

  /// A category or a brand's page as it opens, with nothing the visitor
  /// asked for: when the list is short, each color of a model gets its card
  /// ([publicShortListCards]).
  final bool eachColor;
}

/// The listing (`get_public_products_faceted_v2`), its rows completed like
/// the Flutter catalog completes them (`publicProductIdentityColumns` and the
/// `product_brands` rows of their brands), the smaller copies of their card
/// photos (`get_public_image_thumbnails_v1`), its filters with the
/// per-category counts (`get_public_product_facets_v2`) and the option names
/// (`get_public_spec_option_labels_v1`). The facets read takes longest and
/// runs beside the others; `facets` is `null` when it failed, and the page
/// keeps its products.
typedef CatalogReads = ({
  List<Object?> products,
  List<Object?> brandRows,
  List<Object?> thumbnails,
  List<Object?>? facets,
  List<Object?> optionLabels,
});

/// The shell and the store's information pages ([publicPolicySlugs]) that
/// are published, each with its visible blocks (`website_pages` and
/// `website_blocks`, as the Flutter store reads them), in one round trip.
typedef PolicyPagesReads = ({
  Map<String, dynamic> shell,
  Object? payments,
  List<Object?> pages,
});

/// The home: the shell, the published page with `is_home` and its visible
/// blocks, and the products its product blocks pick by hand, completed like
/// a catalog listing (only those in stock, as Flutter's block asks).
typedef HomePageReads = ({
  Map<String, dynamic> shell,
  Object? payments,
  Map<String, dynamic>? page,
  List<Object?> products,
  List<Object?> brandRows,
  List<Object?> thumbnails,

  /// The ids of each list the page's blocks ask for, in its order, by
  /// [BlockProductList.key]; their rows are among [products].
  Map<String, List<String>> lists,

  /// What a visitor pays today for each product the page's words name the
  /// price of (`WebsiteCatalogPrice`, [PagePicks.priceIds]), by id: one the
  /// cart does not take today is missing.
  Map<String, double> prices,

  /// What each product a block offers by size fits, by id
  /// ([PagePicks.sizeCategories]); empty when it could not be read, and the
  /// block lists its category as any other.
  Map<String, WebsiteProductSizes> sizes,
});

/// The saved cart's products by id, in stock or not (Flutter's
/// `restorePublicStoreCartForTenant` asks `get_public_products` with
/// `p_only_in_stock: false`), completed like a listing and with the tax rate
/// checkout needs (`get_public_product_tax_classifications`): without it the
/// cart blocks payment instead of inventing IVA, as Flutter does.
typedef CartReads = ({
  List<Object?> products,
  List<Object?> brandRows,
  List<Object?> thumbnails,
});

/// What goes with the cart's products (`get_public_product_fits_v1`: the
/// tubes that fit a tyre, the tyres a tube fits), in stock: their rows
/// completed as a listing, the ids in the order they fit and what they are
/// (`tubes` or `tyres`) (2026-10-24).
typedef CartFitsReads = ({
  List<Object?> products,
  List<Object?> brandRows,
  List<Object?> thumbnails,
  List<String> order,
  String kind,
});

/// The customer's account as the portal reads it, with the customer's own
/// session (`CustomerAccountService`: the idempotent
/// `provision_current_public_store_customer`, then `customers` by
/// `auth_user_id` and tenant, their addresses (the principal first, then the
/// newest), orders with their lines,
/// and their active bikes and jobs, of which the base gives only what the
/// portal shows (`list_my_bikes_v1`, `list_my_workshop_jobs_v1`, each job
/// with its bike). [profile] is null when the session is not a customer of
/// this store; [productImages] are the order lines' products (`customerOrderImageColumns`, public); [jobFiles]
/// each job file's link to show it, resolved with the same session (only
/// when asked: the profile and addresses pages show none).
typedef CustomerPortalReads = ({
  Map<String, dynamic> shell,
  Map<String, dynamic>? profile,
  List<Object?> addresses,
  List<Object?> orders,
  List<Object?> quotes,
  List<Object?> bikes,
  List<Object?> jobs,
  List<Object?> productImages,
  Map<String, String> jobFiles,
  // What the portal offers about the account's phone
  // (`customer_portal_phone_state_v1`, 20261105010000); empty when it failed.
  Map<String, dynamic> phone,
  // Where the workshop's notices go (`get_my_workshop_notice_preferences_v1`,
  // 20261105130000); empty when it failed.
  Map<String, dynamic> notices,
});

/// The portal's support chat as the customer reads it ([PublicReads.customerChats]):
/// the conversations, newest first, each with its last message; and for the
/// open one its latest messages, oldest first, whether older ones exist and
/// a short link to each private file, by message id.
typedef CustomerChatReads = ({
  List<Map<String, dynamic>> conversations,
  List<Map<String, dynamic>> messages,
  bool more,
  Map<String, String> files,
});

/// The chat's audited commands a customer may run.
const customerChatCommands = {
  'create_customer_support_request',
  'mark_conversation_read',
  'respond_to_action_request',
};

/// What Supabase Auth answered a customer's request: its [status] and, when
/// it refused, its error code and message (the request is never kept).
typedef CustomerAuthAnswer = ({int status, String? code, String message});

/// The Supabase Auth calls the portal makes with the customer's session.
enum CustomerAuthCall {
  /// `PUT /auth/v1/user` with `{password, nonce?}`.
  updatePassword,

  /// `GET /auth/v1/reauthenticate`: mails the customer a one-time code.
  reauthenticate,

  /// `POST /auth/v1/logout?scope=others`: closes every other session.
  signOutOthers,

  /// `POST /auth/v1/logout?scope=global`: closes every session, this one
  /// too (an e-mail link's, once it set the password).
  signOutEverywhere,
}

/// Storage did not sign a private object for the session's user:
/// [statusCode] is what Storage named (`404` for an object it does not show
/// this user, as Flutter's `StorageException` reads it), or the HTTP status.
class StorageRefused implements Exception {
  const StorageRefused(this.statusCode);
  final String statusCode;
  @override
  String toString() => 'StorageRefused($statusCode)';
}

/// Supabase refused the customer's session (expired or not valid): the page
/// renews it and asks again, or shows the way in.
class CustomerSessionRefused implements Exception {
  const CustomerSessionRefused();
  @override
  String toString() => 'CustomerSessionRefused';
}

abstract interface class PublicReads {
  Future<ShellReads> shell();

  /// The products of the visitor's saved cart, by id.
  Future<CartReads> cartProducts(List<String> productIds);

  /// [CartFitsReads] for the first lines of the cart ([productIds]).
  Future<CartFitsReads> cartFits(List<String> productIds);

  /// By [sku], or by [productId] for a product without one (its canonical
  /// route is `/productos/<uuid>`).
  Future<ProductPageReads> productPage({String? sku, String? productId});
  Future<CatalogReads> catalog(CatalogRequest request);

  /// A published product's row by id, for the old `/productos/<uuid>` links.
  Future<Map<String, dynamic>?> productById(String id);

  /// The product an old URL path points to (`product_url_aliases`), if any.
  Future<String?> productIdForAlias(String path);

  /// What the page of a product it does not show offers instead
  /// ([RetiredProductReads]); null when no product of the store has [sku].
  Future<RetiredProductReads?> retiredProduct(String sku);

  Future<PolicyPagesReads> policyPages();

  /// [picks] says what of the catalog the page's blocks show (a function of
  /// the page, so it runs after it): the products they pick and the lists
  /// they ask for.
  Future<HomePageReads> homePage(PagePicker picks);

  /// A published editor page by its slug (`/pagina/<slug>`, Flutter's
  /// `DynamicWebsitePage`), read as [homePage] reads the home.
  Future<HomePageReads> websitePage(String slug, PagePicker picks);

  /// The published guides (editor pages with the «Guía» template,
  /// `isWebsiteGuidePageRow`), newest first, each with its blocks for the
  /// reading time (`/guias`, 2026-10-08).
  Future<List<Map<String, dynamic>>> guides();

  /// An order through its access token
  /// (`get_public_online_order_by_access_token`, the read Flutter's order
  /// page makes), for its summary PDF; null when the token opens nothing.
  Future<Object?> publicOrder(String accessToken);

  /// A quote through its link (`get_public_customer_quote_v1`, the read the
  /// quote page makes), for its offer PDF; null when the link opens nothing.
  Future<Object?> publicQuote(String accessToken);

  /// The quote or the receipt of a workshop notice for the PDF on top of its
  /// WhatsApp message (`workshop_notice_document_v1`, 20261107130000), read
  /// with the notice's one-time [token]; null when it is unknown, spent or
  /// expired. Never retried: each read counts a use of the code.
  Future<Object?> workshopNoticeDocument(String token);

  /// The reception a customer opens with the link of its WhatsApp message
  /// (`job_reception_by_link_v1`, 20261224080000): `{state, document}`, or
  /// null when the code opens nothing.
  Future<Object?> receptionByLink(String token);

  /// The customer's signature on the version they saw
  /// (`sign_job_reception_by_link_v1`): the reception as it was left, with a
  /// `problem` when the signature was not taken.
  Future<Object?> signReceptionByLink(
    String token, {
    required String contentHash,
    required Map<String, Object?> signature,
  });

  /// Whether the session [accessToken] may edit this store's site: the rule
  /// saving the site follows (`can_edit_tenant_settings`), asked as that
  /// person. Throws [CustomerSessionRefused] when Supabase does not accept
  /// the token. The token is only sent to Supabase.
  Future<bool> canEditSite(String accessToken);

  /// What a draft of the editor needs besides its own blocks and settings:
  /// the shell, the payment methods and what [page]'s blocks show of the
  /// catalog, read as [homePage] reads them.
  Future<HomePageReads> draftPage(Map<String, dynamic> page, PagePicker picks);

  /// The portal's reads with the customer's [accessToken]; throws
  /// [CustomerSessionRefused] when Supabase does not accept it. The token is
  /// only sent to Supabase: never kept nor written to a log. [files] resolves
  /// the jobs' files.
  Future<CustomerPortalReads> customerPortal(
    String accessToken, {
    bool files = true,
  });

  /// The session's customer row in this store, or null (no provisioning:
  /// the page that sends a write has read the account already).
  Future<Map<String, dynamic>?> customerProfile(String accessToken);

  /// What entering does once Supabase Auth gave a session: the store's
  /// customer behind it, created first when it is missing (the idempotent
  /// `provision_current_public_store_customer`, as
  /// `CustomerAccountService._loadCustomerData`), or null when the session
  /// cannot be one (the function refuses it).
  Future<Map<String, dynamic>?> customerEnter(String accessToken);

  /// The account's delivery and warranty documents
  /// (`list_my_job_delivery_documents_v1`): only its own, as the customer
  /// sees them. Throws [CustomerSessionRefused].
  Future<List<Map<String, dynamic>>> customerDeliveryDocuments(
    String accessToken,
  );

  /// The account's reception documents (`list_my_job_reception_documents_v1`):
  /// of each job, the one it accepted or the last it was given. Throws
  /// [CustomerSessionRefused].
  Future<List<Map<String, dynamic>>> customerReceptionDocuments(
    String accessToken,
  );

  /// What the QR of a reception or a delivery says before there is an
  /// account (`peek_customer_portal_claim_code_v1`): whether [code] works,
  /// the first name and which bike. Never the phone or the e-mail.
  Future<Map<String, dynamic>> claimCodePeek(String code);

  /// The session's account linked to the shop's customer record with the
  /// QR's [code] (`claim_customer_portal_code_v1`); without [code], with the
  /// one the account left pending when it was created. Throws
  /// [CustomerSessionRefused] when Supabase does not accept the token.
  Future<Map<String, dynamic>> customerClaim(
    String accessToken, {
    String? code,
    String? phone,
  });

  /// Sends the WhatsApp code that confirms the account's phone
  /// (`customer-phone-verification`, 20261105010000): what happened and
  /// where it went, never the code. Sent once: a retry could send two.
  /// Throws [CustomerSessionRefused].
  Future<Map<String, dynamic>> customerPhoneSend(
    String accessToken, {
    required String phone,
  });

  /// The account writes the code (`confirm_customer_phone_verification_v1`):
  /// linked to its shop record, confirmed, or why not. Throws
  /// [CustomerSessionRefused].
  Future<Map<String, dynamic>> customerPhoneConfirm(
    String accessToken, {
    required String code,
  });

  /// The account chooses where the workshop's notices go
  /// (`set_my_workshop_notice_preferences_v1`, 20261105130000): by e-mail,
  /// by WhatsApp or both. Answers the choice as the base kept it. Throws
  /// [CustomerSessionRefused].
  Future<Map<String, dynamic>> customerNoticePreferences(
    String accessToken, {
    required bool email,
    required bool whatsapp,
  });

  /// The account chooses how messages greet it
  /// (`set_my_customer_greeting_v1`, 20261121200000): first name, two names,
  /// second name, full name or a [custom] one. Answers the record's greeting
  /// as the base kept it. Throws [CustomerSessionRefused].
  Future<Map<String, dynamic>> customerGreeting(
    String accessToken, {
    required String style,
    String? custom,
  });

  /// A write of the customer's own [table] (`customers` or
  /// `customer_addresses`) with their session: row security decides, and
  /// [filters] must name the store (`tenant_id`). [method] is `PATCH`,
  /// `POST` or `DELETE`; true when a row was written.
  Future<bool> customerWrite(
    String accessToken, {
    required String method,
    required String table,
    Map<String, String> filters = const {},
    Map<String, Object?>? body,
  });

  /// [call] to Supabase Auth with the customer's session; throws
  /// [CustomerSessionRefused] when Auth does not accept it. Neither the
  /// session nor [body] (a password) is kept or written to a log.
  Future<CustomerAuthAnswer> customerAuth(
    String accessToken,
    CustomerAuthCall call, {
    Map<String, Object?>? body,
  });

  /// A link to open one of a job's files now
  /// (`WorkshopAssetService.resolve`), or null when the session may not.
  Future<String?> customerJobFile(String accessToken, String reference);

  /// A signed link to a private Storage object, asked as the session's own
  /// user, so Storage's row security decides (`createSignedUrl`). Throws
  /// [StorageRefused] when it does not sign.
  Future<String> customerSignedObject(
    String accessToken,
    String bucket,
    String path, {
    required int expiresIn,
  });

  /// The bytes behind a signed Storage link, never from a cache; null when
  /// Storage does not answer 200 or the object is larger than [maxBytes].
  Future<List<int>?> signedObjectBytes(String url, {required int maxBytes});

  /// The customer's conversations with the store, as
  /// `getCustomerConversations` reads them (support, from the portal, where
  /// the session's user takes part), and with [conversationId] its latest
  /// [window] messages (`getMessagesStream`) and a link to each private file
  /// (`createCachedPreviewSignedUrl`). As the customer, every read naming
  /// the store; throws [CustomerSessionRefused] when Supabase does not
  /// accept the session.
  Future<CustomerChatReads> customerChats(
    String accessToken, {
    String? conversationId,
    int window = 50,
  });

  /// One of [customerChatCommands] as the customer: what it answers. A
  /// refusal is a [PublicReadException] with Supabase's status.
  Future<Object?> customerChatCommand(
    String accessToken,
    String function,
    Map<String, Object?> params,
  );

  /// A fresh link to the private file of [messageId] in [conversationId]
  /// (`createRuntimeSignedUrl`), read and signed as the customer; null when
  /// the message carries none or Storage does not sign it.
  Future<String?> customerChatFile(
    String accessToken, {
    required String conversationId,
    required String messageId,
  });

  /// A search the store showed nothing for (`catalog_search_miss_record_v1`,
  /// 2026-10-24): the base searches again and keeps it only if the whole
  /// store lists nothing, without anything that looks like someone's data.
  Future<void> recordSearchMiss(String term);

  /// What the search looked for instead of [term], corrected against the
  /// store's own words (`get_public_search_correction_v1`, 2026-10-28:
  /// «kasco» is «casco»), or null when it looked for what was typed.
  Future<String?> searchCorrection(String term);

  /// Where and whose the products [term] lists are, as facet rows: how many
  /// in each active category (`facet_key` `category`, `value_id`,
  /// `item_count`) and of each active brand (`facet_key` `brand`, its name in
  /// `value_label` and its logo in `value_image`), from
  /// `get_public_search_facet_counts_v1` (2026-12-04; the categories alone
  /// since 2026-10-29): the catalog's own numbers without computing its
  /// other filters.
  Future<List<Object?>> searchFacetCounts(
    String term, {
    required bool includeOutOfStock,
  });

  /// The customer's text in a conversation (`ChatProvider.sendMessage`),
  /// marked with [clientId] (`client_message_id`): true once it is there. A
  /// send whose answer was lost and is sent again finds it and is not
  /// written twice.
  Future<bool> customerChatMessage(
    String accessToken, {
    required String conversationId,
    required String text,
    required String clientId,
  });
}

/// The claims of a customer's session token, read without checking its
/// signature: only to name what Supabase will check when the same token is
/// sent (`user_metadata` of the account), never to decide who it is.
Map<String, Object?> customerSessionClaims(String token) {
  final parts = token.split('.');
  if (parts.length != 3) return const {};
  try {
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return payload is Map ? Map<String, Object?>.from(payload) : const {};
  } on FormatException {
    return const {};
  }
}

class PublicReadException implements Exception {
  PublicReadException(
    this.message, {
    this.statusCode,
    this.busy = false,
    this.code,
    this.reason,
  });
  final String message;

  /// What Supabase answered, when it answered.
  final int? statusCode;

  /// The database's error code and its words, when PostgREST gave them for
  /// a customer's call (a rule of the base the customer can be told,
  /// `23514`). Never written to a log: it may name the customer's data.
  final String? code;
  final String? reason;

  /// No turn at the database in time ([DatabaseGate]).
  final bool busy;

  /// Worth asking again in a moment: the database was busy or Supabase
  /// failed on its side. A refusal (4xx) says something about the request.
  bool get retryable =>
      busy ||
      switch (statusCode) {
        null => false,
        408 || 429 => true,
        final code => code >= 500,
      };
  @override
  String toString() => 'PublicReadException: $message';
}

/// Calls the public Supabase functions with the publishable key, as `anon`.
class SupabasePublicReads implements PublicReads {
  SupabasePublicReads(
    this.config, {
    HttpClient? client,
    DatabaseGate? gate,
    DatabaseStrain? strain,
    this.shellCheckEvery = const Duration(seconds: 15),
    this.keepsAnswers = false,
  }) : _strain = strain,
       _client =
           client ??
           (HttpClient()
             ..connectionTimeout = const Duration(seconds: 5)
             // Supabase's edge drops a kept-alive connection after a short
             // quiet spell, and the next read on it fails with «Connection
             // reset by peer» (seen 2026-10-05 after ~40 s): close them
             // first. Not much sooner, though: a new connection costs ~0.3 s
             // (the change stamp took 348 ms on one and ~30 ms on a kept one,
             // 2026-11-28), and at 10 s a quiet store paid it on every visit.
             ..idleTimeout = const Duration(seconds: 30)),
       _gate =
           gate ??
           DatabaseGate(
             strained: strain == null ? null : () => strain.strained,
           );

  final StorefrontConfig config;
  final HttpClient _client;

  /// Keeps what the database answered until something a page shows changes
  /// ([renewAnswers]): for the editor, which draws the same page again with
  /// every change of its draft. Each drawing read it all anew, two seconds
  /// after every change (owner, 2026-12-10: «todos los cambios tienen como
  /// un delay… así no funcionan otros editores»).
  final bool keepsAnswers;
  final _answers = <String, String>{};
  int _answersWeight = 0;
  String? _answersMark;
  DateTime _answersCheckedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// The most the kept answers weigh, in characters.
  static const _answersLimit = 24 * 1024 * 1024;

  /// Those who may edit the site, by the digest of their session, and until
  /// when their answer is good. The session itself is never kept.
  final _editors = <String, DateTime>{};

  /// Lets go of the kept answers when the database says something a page
  /// shows changed since ([changeStamp]); asked again when [mark] is
  /// another (the editor saved), or after a few seconds.
  Future<void> renewAnswers({required String mark}) async {
    if (!keepsAnswers) return;
    final now = DateTime.now();
    if (mark == _answersMark &&
        now.difference(_answersCheckedAt) < const Duration(seconds: 5)) {
      return;
    }
    final known = _lastChangeStamp;
    try {
      if (await changeStamp() != known) _letAnswersGo();
    } on Object {
      // Unknown: read everything again.
      _letAnswersGo();
    }
    _answersMark = mark;
    _answersCheckedAt = now;
  }

  void _letAnswersGo() {
    _answers.clear();
    _answersWeight = 0;
  }

  void _keepAnswer(String key, String text) {
    if (!keepsAnswers) return;
    if (_answersWeight + text.length > _answersLimit) _letAnswersGo();
    _answersWeight += text.length - (_answers[key]?.length ?? 0);
    _answers[key] = text;
  }

  /// How long a page trusts the kept shell before asking whether it changed:
  /// an edit in the site editor reaches every page within this time.
  final Duration shellCheckEvery;

  /// Every round trip to the database, the visitor's own included, takes
  /// its turn here.
  final DatabaseGate _gate;

  /// Told of every read the database did not answer for lack of room
  /// ([_saysNoRoom], a timeout, no turn at the gate): what tells this
  /// server to send it less ([DatabaseStrain]).
  final DatabaseStrain? _strain;

  static const _timeout = Duration(seconds: 15);

  /// A read that failed but whose page can go on without it.
  static final _unavailable = Object();

  /// The answers of public reads already on their way, by function and
  /// arguments: a burst on one page (a crawler asked `/productos` a dozen
  /// times in a few seconds) asks Supabase once. Shared as text, so no two
  /// requests hold the same decoded rows.
  final _inFlight = <String, Future<String>>{};

  @override
  Future<ShellReads> shell() async {
    final results = await Future.wait([_shell(), _payments()]);
    return (shell: results[0] as Map<String, dynamic>, payments: results[1]);
  }

  @override
  Future<ProductPageReads> productPage({String? sku, String? productId}) async {
    final results = await Future.wait([
      _shell(),
      _payments(),
      _rpc('get_public_product_page_v2', {
        'p_tenant_id': config.tenantId,
        'p_sku': ?sku,
        'p_product_id': ?productId,
        // Its model with every size and color, and related products without
        // its own sizes (20261120230000).
        'p_group_models': true,
      }),
    ]);
    final page = results[2];
    if (page is! Map) {
      return (
        shell: results[0] as Map<String, dynamic>,
        payments: results[1],
        page: null,
      );
    }
    final read = Map<String, dynamic>.from(page);
    _keepPageCopies(read);
    // Beside the offers, and it never fails.
    final copies = _copiesOf(_productPagePhotos(read));
    final offered = await _pageWithSoldOutOffers(read);
    return (
      shell: results[0] as Map<String, dynamic>,
      payments: results[1],
      page: {...offered, 'thumbnails': await copies},
    );
  }

  /// The photos a product's page shows: all of its own, and the first of
  /// its other sizes and colors, of what goes with it and of what is like
  /// it.
  static Set<String> _productPagePhotos(Map<String, dynamic> read) {
    List<String> photos(Object? row) => row is Map
        ? PublicCommerceProductProjection.fromJson(
            Map<String, dynamic>.from(row),
          ).imageUrls
        : const [];
    Object? inside(String key, String list) => switch (read[key]) {
      final Map<Object?, Object?> map => map[list],
      _ => null,
    };
    return {
      ...photos(read['product']),
      for (final rows in [
        read['related'],
        inside('fits', 'items'),
        inside('model', 'variants'),
      ])
        if (rows is List)
          for (final row in rows) ...photos(row).take(1),
    };
  }

  /// How the product and its related ones are offered without stock: one
  /// read, merged into each row ([_withSoldOutOffer]). Sold out, the page
  /// offers to quote only what the shop quotes; without the read they say
  /// «Agotado».
  Future<Map<String, dynamic>> _pageWithSoldOutOffers(
    Map<String, dynamic> read,
  ) async {
    final product = read['product'];
    final related = read['related'];
    // The model's variants are judged like the page: each one's sizes are
    // bought now, with a dispatch time or not at all (20261120230000).
    final model = read['model'];
    final variants = model is Map ? model['variants'] : null;
    // They come with the page since 20261219043000; asked for apart only of
    // a database that does not bring them.
    final brought = read['sold_out_offers'];
    final offers = brought is Map
        ? Map<String, Object?>.from(brought)
        : await _soldOutOffers([
            if (product is Map) product,
            if (variants is List) ...variants,
            if (related is List) ...related,
          ]);
    if (offers.isEmpty) return read;
    return {
      ...read,
      if (product is Map) 'product': _withSoldOutOffer(product, offers),
      if (related is List)
        'related': [
          for (final row in related)
            if (row is Map) _withSoldOutOffer(row, offers) else row,
        ],
      if (model is Map && variants is List)
        'model': {
          ...Map<String, dynamic>.from(model),
          'variants': [
            for (final row in variants)
              if (row is Map) _withSoldOutOffer(row, offers) else row,
          ],
        },
    };
  }

  /// How each good among [rows] is offered once it has no stock, by id, as
  /// `get_public_sold_out_offers_v1` answers (20261103070000): on order with
  /// its lead time, or quoted; one the shop does not offer is missing. It is
  /// asked for every good, in stock too: the quote page needs it for what a
  /// customer asks beyond the stock. The read never names the supplier; a
  /// failed one offers nothing without stock.
  Future<Map<String, Object?>> _soldOutOffers(Iterable<Object?> rows) async {
    final ids = {
      for (final row in rows)
        if (row is Map &&
            row['product_type'] != 'service' &&
            _uuid.hasMatch(row['id']?.toString() ?? ''))
          row['id'].toString(),
    }.take(200).toList();
    if (ids.isEmpty) return const {};
    try {
      final read = await _rpc('get_public_sold_out_offers_v1', {
        'p_tenant_id': config.tenantId,
        'p_product_ids': ids,
      });
      return read is Map ? Map<String, Object?>.from(read) : const {};
    } catch (error) {
      stderr.writeln('sold-out offers unavailable: $error');
      return const {};
    }
  }

  /// The row with its offer without stock: `sold_out_offer` (`on_order` or
  /// `quote`) and, on order, `on_order` with the dispatch time and how many
  /// one purchase may take (20261120210000): «Despacho en 3 a 5 días
  /// hábiles» for the visitor, a back order for Google.
  static Map<String, dynamic> _withSoldOutOffer(
    Map<Object?, Object?> row,
    Map<String, Object?> offers,
  ) {
    final offer = offers[row['id']?.toString()];
    final mode = offer is Map ? offer['mode'] : null;
    return {
      ...Map<String, dynamic>.from(row),
      if (mode == 'on_order' || mode == 'quote') 'sold_out_offer': mode,
      if (offer is Map && mode == 'on_order')
        'on_order': {
          'leadDaysMin': offer['leadDaysMin'],
          'leadDaysMax': offer['leadDaysMax'],
          'maxQuantity': offer['maxQuantity'],
        },
    };
  }

  @override
  Future<PolicyPagesReads> policyPages() async {
    final results = await Future.wait([
      _shell(),
      _payments(),
      _select('website_pages', {
        'select':
            'id,slug,title,meta_title,meta_description,meta_keywords,'
            'og_image_url,is_published,'
            'website_blocks(id,block_type,block_data,is_visible,order_index)',
        'tenant_id': 'eq.${config.tenantId}',
        'is_published': 'eq.true',
        'slug': 'in.(${publicPolicySlugs.join(',')})',
        'website_blocks.tenant_id': 'eq.${config.tenantId}',
      }),
    ]);
    return (
      shell: results[0] as Map<String, dynamic>,
      payments: results[1],
      pages: results[2] as List<Object?>,
    );
  }

  @override
  Future<CartReads> cartProducts(List<String> productIds) async {
    final ids = productIds.where(_uuid.hasMatch).toSet().toList();
    if (ids.isEmpty) {
      return (
        products: const <Object?>[],
        brandRows: const <Object?>[],
        thumbnails: const <Object?>[],
      );
    }
    final results = await Future.wait([
      _rpc('get_public_products', {
        'p_tenant_id': config.tenantId,
        'p_product_ids': ids,
        'p_only_in_stock': false,
        'p_sort_by': 'name',
        'p_limit': ids.length,
        'p_offset': 0,
      }),
      // A failed classification keeps the rows: the cart then blocks
      // payment, as Flutter's `_attachCheckoutTaxRates` does.
      _rpc('get_public_product_tax_classifications', {
        'p_tenant_id': config.tenantId,
        'p_product_ids': ids,
      }).catchError((Object error) {
        stderr.writeln('cart tax classification unavailable: $error');
        return const <Object?>[];
      }),
    ]);
    final rows = results[0] is List ? results[0] as List : const <Object?>[];
    final listing = await _completeRows(rows.cast<Object?>());
    final taxRates = <String, Object?>{
      for (final row in results[1] is List ? results[1] as List : const [])
        if (row is Map && row['id'] != null)
          row['id'].toString(): row['tax_rate'],
    };
    return (
      products: [
        for (final row in listing.rows)
          if (row is Map)
            {
              ...row,
              if (taxRates.containsKey(row['id']?.toString()))
                'tax_rate': taxRates[row['id'].toString()],
            },
      ],
      brandRows: listing.brands,
      thumbnails: listing.thumbnails,
    );
  }

  @override
  Future<CartFitsReads> cartFits(List<String> productIds) async {
    const none = (
      products: <Object?>[],
      brandRows: <Object?>[],
      thumbnails: <Object?>[],
      order: <String>[],
      kind: '',
    );
    final ids = productIds
        .where(_uuid.hasMatch)
        .toSet()
        .take(CartSuggestionsCopy.askedLines)
        .toList();
    if (ids.isEmpty) return none;
    final answers = await Future.wait([
      for (final id in ids)
        _rpc('get_public_product_fits_v1', {
          'p_tenant_id': config.tenantId,
          'p_product_id': id,
          'p_limit': 6,
        }).catchError((Object error) {
          stderr.writeln('cart fits unavailable: $error');
          return const <Object?>[];
        }),
    ]);
    final order = <String>[];
    var kind = '';
    for (final answer in answers) {
      if (answer is! List) continue;
      final rows =
          [
            for (final row in answer)
              if (row is Map) row,
          ]..sort(
            (a, b) => ((a['fit_position'] as num?) ?? 0).compareTo(
              (b['fit_position'] as num?) ?? 0,
            ),
          );
      for (final row in rows) {
        final id = (row['product_id'] ?? '').toString();
        final rowKind = (row['kind'] ?? '').toString();
        // One kind under one title: the first line with fits sets it.
        if (kind.isNotEmpty && rowKind != kind) continue;
        if (id.isEmpty || ids.contains(id) || order.contains(id)) continue;
        order.add(id);
        kind = rowKind;
      }
    }
    if (order.isEmpty) return none;
    final read = await _rpc('get_public_products', {
      'p_tenant_id': config.tenantId,
      'p_product_ids': order,
      'p_only_in_stock': true,
      'p_sort_by': 'name',
      'p_limit': order.length,
      'p_offset': 0,
    });
    final listing = await _completeRows(
      (read is List ? read : const <Object?>[]).cast<Object?>(),
    );
    return (
      products: listing.rows,
      brandRows: listing.brands,
      thumbnails: listing.thumbnails,
      order: order,
      kind: kind,
    );
  }

  @override
  Future<Object?> publicOrder(String accessToken) =>
      // Not retried: each read counts a use of the token.
      _rpcOnceDecoded('get_public_online_order_by_access_token', {
        'p_token': accessToken,
      });

  @override
  Future<Object?> publicQuote(String accessToken) =>
      // Not retried either: each read counts a use of the link.
      _rpcOnceDecoded('get_public_customer_quote_v1', {'p_token': accessToken});

  @override
  Future<Object?> workshopNoticeDocument(String token) =>
      _rpcOnceDecoded('workshop_notice_document_v1', {'p_token': token});

  @override
  Future<Object?> receptionByLink(String token) =>
      _rpcOnceDecoded('job_reception_by_link_v1', {'p_token': token});

  @override
  Future<Object?> signReceptionByLink(
    String token, {
    required String contentHash,
    required Map<String, Object?> signature,
  }) =>
      // Sent once: a repeated tap is the same signature for the database, but
      // only the customer sends it again.
      _rpcOnceDecoded('sign_job_reception_by_link_v1', {
        'p_token': token,
        'p_content_hash': contentHash,
        'p_signature': signature,
      });

  @override
  Future<HomePageReads> homePage(PagePicker picks) =>
      _editorPage({'is_home': 'eq.true'}, picks);

  @override
  Future<HomePageReads> websitePage(String slug, PagePicker picks) =>
      _editorPage({'slug': 'eq.$slug'}, picks);

  @override
  Future<List<Map<String, dynamic>>> guides() async {
    final rows = await _select('website_pages', {
      'select':
          'id,slug,title,meta_title,meta_description,og_image_url,template,'
          'is_home,published_at,created_at,updated_at,'
          'website_blocks(block_type,block_data,is_visible,order_index)',
      'tenant_id': 'eq.${config.tenantId}',
      'is_published': 'eq.true',
      'template': 'eq.$websiteGuideTemplate',
      'website_blocks.tenant_id': 'eq.${config.tenantId}',
      'order': 'published_at.desc.nullslast,created_at.desc',
      'limit': '200',
    });
    return [
      for (final row in rows)
        if (row is Map && isWebsiteGuidePageRow(row))
          Map<String, dynamic>.from(row),
    ];
  }

  /// One published editor page ([which] picks it) with its blocks, and what
  /// its blocks show of the catalog.
  Future<HomePageReads> _editorPage(
    Map<String, String> which,
    PagePicker picks,
  ) async {
    final results = await Future.wait([
      _shell(),
      _payments(),
      _select('website_pages', {
        'select':
            'id,slug,title,meta_title,meta_description,meta_keywords,'
            'og_image_url,is_published,is_home,template,published_at,'
            'created_at,updated_at,'
            'website_blocks(id,block_type,block_data,is_visible,order_index)',
        'tenant_id': 'eq.${config.tenantId}',
        ...which,
        'is_published': 'eq.true',
        'website_blocks.tenant_id': 'eq.${config.tenantId}',
        'limit': '1',
      }),
    ]);
    final pages = results[2] as List<Object?>;
    final page = pages.isNotEmpty && pages.first is Map
        ? Map<String, dynamic>.from(pages.first as Map)
        : null;
    final shell = results[0] as Map<String, dynamic>;
    // Beside the products, and it never fails.
    final copies = _copiesOf(publicSitePhotos(page?['website_blocks']));
    final listing = await _pageProducts(
      page == null ? const PagePicks() : picks(page),
    );
    return (
      shell: _withCopies(shell, await copies),
      payments: results[1],
      page: page,
      products: listing.rows,
      brandRows: listing.brands,
      thumbnails: listing.thumbnails,
      lists: listing.lists,
      prices: listing.prices,
      sizes: listing.sizes,
    );
  }

  /// What a page's blocks show of the catalog, in stock and public and
  /// completed like a listing: the products they pick by hand
  /// (`get_public_products` by id) and each list they ask for
  /// ([BlockProductList]), read together.
  Future<
    ({
      List<Object?> rows,
      List<Object?> brands,
      List<Object?> thumbnails,
      Map<String, List<String>> lists,
      Map<String, double> prices,
      Map<String, WebsiteProductSizes> sizes,
    })
  >
  _pageProducts(PagePicks picks) async {
    if (picks.isEmpty) {
      return (
        rows: const <Object?>[],
        brands: const <Object?>[],
        thumbnails: const <Object?>[],
        lists: const <String, List<String>>{},
        prices: const <String, double>{},
        sizes: const <String, WebsiteProductSizes>{},
      );
    }
    final pricesRead = _prices(picks.priceIds);
    final sizesRead = _sizes(picks.sizeCategories);
    // A list that cannot be read leaves its block empty, as Flutter's
    // products block does when its read fails, instead of the whole page.
    Future<Object?> optional(String what, Future<Object?> read) async {
      try {
        return await read;
      } on Exception catch (error) {
        stderr.writeln('page products read failed ($what): $error');
        return const <Object?>[];
      }
    }

    final reads = await Future.wait([
      if (picks.ids.isEmpty)
        Future<Object?>.value(const <Object?>[])
      else
        optional(
          'picked',
          _rpc('get_public_products', {
            'p_tenant_id': config.tenantId,
            'p_product_ids': picks.ids,
            'p_only_in_stock': true,
            'p_sort_by': 'name',
            'p_limit': picks.ids.length,
            'p_offset': 0,
          }),
        ),
      for (final list in picks.lists)
        optional(
          list.key,
          // «Lo más visto» and «Recién llegados» (20261130230000): what can
          // be bought today, with a photo, a card per model.
          list.source == 'trending' || list.source == 'newest'
              ? _rpc('get_public_showcase_products_v1', {
                  'p_tenant_id': config.tenantId,
                  'p_order': list.source,
                  if (list.categoryId case final id?) 'p_category_ids': [id],
                  'p_limit': list.limit,
                })
              : list.source == 'featured'
              ? _rpc('get_public_featured_products', {
                  'p_tenant_id': config.tenantId,
                  'p_limit': list.limit,
                })
              : _rpc('get_public_products', {
                  'p_tenant_id': config.tenantId,
                  if (list.categoryId case final id?) 'p_category_ids': [id],
                  'p_only_in_stock': true,
                  'p_sort_by': list.source == 'newest' ? 'newest' : 'name',
                  'p_limit': list.limit,
                  'p_offset': 0,
                }),
        ),
    ]);
    List<Object?> rowsOf(Object? read) =>
        read is List ? read.cast<Object?>() : const <Object?>[];
    final byId = <String, Object?>{};
    void keep(List<Object?> rows) {
      for (final row in rows) {
        if (row is Map && row['id'] != null) {
          byId.putIfAbsent(row['id'].toString(), () => row);
        }
      }
    }

    keep(rowsOf(reads.first));
    final lists = <String, List<String>>{};
    for (final (index, list) in picks.lists.indexed) {
      final rows = rowsOf(reads[index + 1]);
      keep(rows);
      lists[list.key] = [
        for (final row in rows)
          if (row is Map && row['id'] != null) row['id'].toString(),
      ];
    }
    final listing = await _completeRows(byId.values.toList(growable: false));
    return (
      rows: listing.rows,
      brands: listing.brands,
      thumbnails: listing.thumbnails,
      lists: lists,
      prices: await pricesRead,
      sizes: await sizesRead,
    );
  }

  /// What the products of [categories] fit, by the size printed on a tyre
  /// (`get_public_product_size_fits_v1`). A read that fails says nothing:
  /// the block then lists its category as any other.
  Future<Map<String, WebsiteProductSizes>> _sizes(
    List<String> categories,
  ) async {
    if (categories.isEmpty) return const {};
    try {
      final read = await _rpc('get_public_product_size_fits_v1', {
        'p_tenant_id': config.tenantId,
        'p_category_ids': categories,
      });
      return WebsiteProductSizes.byProduct(
        read is List ? read.cast<Object?>() : const <Object?>[],
      );
    } on Exception catch (error) {
      stderr.writeln('page sizes read failed: $error');
      return const {};
    }
  }

  /// What a visitor pays today for each of [ids]
  /// (`WebsiteCatalogPrice.priceOfRow`): the products by id whatever their
  /// stock (`get_public_products` keeps the rule of what is sold online),
  /// each with its offer without stock, so what is sold with a dispatch
  /// time has its price and what is only sold out has none. A read that
  /// fails says no price, and the words that asked for one are not shown.
  Future<Map<String, double>> _prices(List<String> ids) async {
    if (ids.isEmpty) return const {};
    try {
      final read = await _rpc('get_public_products', {
        'p_tenant_id': config.tenantId,
        'p_product_ids': ids,
        'p_only_in_stock': false,
        'p_sort_by': 'name',
        'p_limit': ids.length,
        'p_offset': 0,
      });
      final rows = read is List ? read.cast<Object?>() : const <Object?>[];
      final offers = await _soldOutOffers(rows);
      final prices = <String, double>{};
      for (final row in rows) {
        if (row is! Map || row['id'] == null) continue;
        final price = WebsiteCatalogPrice.priceOfRow(
          _withSoldOutOffer(row, offers),
        );
        if (price != null) prices[row['id'].toString()] = price;
      }
      return prices;
    } on Exception catch (error) {
      stderr.writeln('page prices read failed: $error');
      return const {};
    }
  }

  @override
  Future<bool> canEditSite(String accessToken) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    final now = DateTime.now();
    final session = keepsAnswers
        ? sha256.convert(utf8.encode(accessToken)).toString()
        : null;
    if (session != null) {
      _editors.removeWhere((_, until) => until.isBefore(now));
      if (_editors.containsKey(session)) return true;
    }
    final answer = await _customerRpc(accessToken, 'can_edit_tenant_settings', {
      'p_tenant_id': config.tenantId,
    });
    if (session != null && answer == true) {
      _editors[session] = now.add(const Duration(minutes: 1));
    }
    return answer == true;
  }

  @override
  Future<HomePageReads> draftPage(
    Map<String, dynamic> page,
    PagePicker picks,
  ) async {
    final results = await Future.wait([
      _shell(),
      _payments(),
      _pageProducts(picks(page)),
    ]);
    final listing =
        results[2]
            as ({
              List<Object?> rows,
              List<Object?> brands,
              List<Object?> thumbnails,
              Map<String, List<String>> lists,
              Map<String, double> prices,
              Map<String, WebsiteProductSizes> sizes,
            });
    return (
      shell: results[0] as Map<String, dynamic>,
      payments: results[1],
      page: page,
      products: listing.rows,
      brandRows: listing.brands,
      thumbnails: listing.thumbnails,
      lists: listing.lists,
      prices: listing.prices,
      sizes: listing.sizes,
    );
  }

  @override
  Future<CatalogReads> catalog(CatalogRequest request) async {
    final filters = {
      'p_tenant_id': config.tenantId,
      'p_category_ids': request.categoryIds,
      'p_search_term': request.searchQuery.isEmpty ? null : request.searchQuery,
      'p_product_type': request.services ? 'service' : 'product',
      'p_only_in_stock': request.onlyInStock,
      'p_brand_ids': request.brandIds.isEmpty ? null : request.brandIds,
      'p_spec_filters': request.specFilters,
      'p_min_price': request.minPrice,
      'p_max_price': request.maxPrice,
      if (request.includeOutOfStock) 'p_include_out_of_stock': true,
      // One card per model: its sizes and colors are chosen on its page,
      // and the filters count models (20261120230000).
      'p_group_models': true,
    };
    List<Object?> list(Object? value) => value is List ? value : const [];
    // The filters are not the page: under a burst the facet read is the one
    // `anon`'s 3 s statement timeout cancels (500), and the whole catalog
    // answered 503 although its products had been read (22 times to
    // PerplexityBot on 2026-10-06). Without them the page lists its products
    // and leaves the counts and filters out, like Flutter's unavailable
    // snapshot.
    Future<Object?> optional(String name, Future<Object?> read) =>
        read.catchError((Object error) {
          stderr.writeln('catalog $name unavailable: $error');
          return _unavailable;
        });
    final listingRead =
        _rpc('get_public_products_faceted_v2', {
          ...filters,
          'p_sort_by': request.sortBy,
          'p_limit': request.limit,
          'p_offset': request.offset,
        }).then(
          (rows) async => request.complete
              ? await _completeRows(
                  request.eachColor
                      ? await _withEachColor(list(rows))
                      : list(rows),
                )
              : (
                  rows: list(rows),
                  brands: const <Object?>[],
                  thumbnails: const <Object?>[],
                ),
        );
    final facetsRead = request.facets
        ? optional('facets', _rpc('get_public_product_facets_v2', filters))
        : Future<Object?>.value(const <Object?>[]);
    final labelsRead = request.facets && request.optionLabels
        ? optional(
            'option labels',
            _rpc('get_public_spec_option_labels_v1', {
              'p_tenant_id': config.tenantId,
            }),
          )
        : Future<Object?>.value(const <Object?>[]);
    // The brands the URL filters by, named even when the other filters
    // leave them no product and the facet read no longer lists them: their
    // checkbox stays, checked, so the visitor sees why nothing is listed
    // and can take them off.
    final selectedBrandIds = request.brandIds.where(_uuid.hasMatch).toSet();
    final selectedBrandsRead = request.facets && selectedBrandIds.isNotEmpty
        ? optional('selected brands', _brandRows(selectedBrandIds))
        : Future<Object?>.value(const <Object?>[]);
    final listing = await listingRead;
    final facets = await facetsRead;
    final labels = await labelsRead;
    final selectedBrands = list(await selectedBrandsRead);
    final listedBrandIds = {
      for (final row in listing.brands)
        if (row is Map) row['id']?.toString(),
    };
    return (
      products: listing.rows,
      brandRows: [
        ...listing.brands,
        for (final row in selectedBrands)
          if (row is Map && !listedBrandIds.contains(row['id']?.toString()))
            row,
      ],
      thumbnails: listing.thumbnails,
      facets: identical(facets, _unavailable) ? null : list(facets),
      optionLabels: list(labels),
    );
  }

  /// [rows] with each color of a model on a card of its own, when they are
  /// the whole of a short list ([publicModelColorRows]); the total each row
  /// carries counts them. The colors come from the model's own read, as on
  /// its page, and one that cannot be bought now is left out, as the listing
  /// leaves it. A read that fails leaves the list as it was.
  Future<List<Object?>> _withEachColor(List<Object?> rows) async {
    final total = switch (rows.firstOrNull) {
      final Map<Object?, Object?> row => (row['total_count'] as num?)?.toInt(),
      _ => null,
    };
    if (total == null ||
        total != rows.length ||
        total > publicShortListCards ||
        !rows.any((row) => row is Map && publicRowHasColors(row))) {
      return rows;
    }
    try {
      final models = await Future.wait([
        for (final row in rows)
          if (row is Map && publicRowHasColors(row))
            _rpc('get_public_product_model_v1', {
              'p_tenant_id': config.tenantId,
              'p_product_id': row['id'],
            }).then(PublicProductModel.fromJson)
          else
            Future<PublicProductModel?>.value(),
      ]);
      final offers = await _soldOutOffers([
        for (final model in models) ...?model?.variants,
      ]);
      final cards = [
        for (final (index, row) in rows.indexed)
          if (models[index] case final model?)
            ...publicModelColorRows(
              Map<String, dynamic>.from(row! as Map),
              model,
              available: (variant) => PublicCommerceProductProjection.fromJson(
                _withSoldOutOffer(variant, offers),
              ).purchasable,
            )
          else
            row,
      ];
      return [
        for (final card in cards)
          card is Map
              ? {
                  ...Map<String, dynamic>.from(card),
                  'total_count': cards.length,
                }
              : card,
      ];
    } catch (error) {
      stderr.writeln('listing colors unavailable: $error');
      return rows;
    }
  }

  /// Active brands by id: the store's own and the shared catalog's
  /// (`tenant_id` null), never another store's.
  Future<List<Object?>> _brandRows(Iterable<String> ids) =>
      _select('product_brands', {
        'select': 'id,name,tenant_id,is_active',
        'id': 'in.(${ids.join(',')})',
        'is_active': 'eq.true',
        'or': '(tenant_id.is.null,tenant_id.eq.${config.tenantId})',
      });

  @override
  Future<Map<String, dynamic>?> productById(String id) async {
    final rows = await _rpc('get_public_products', {
      'p_tenant_id': config.tenantId,
      'p_product_ids': [id],
      'p_only_in_stock': false,
      'p_limit': 1,
    });
    if (rows is List && rows.isNotEmpty && rows.first is Map) {
      return Map<String, dynamic>.from(rows.first as Map);
    }
    return null;
  }

  @override
  Future<String?> productIdForAlias(String path) async {
    final id = await _rpc('resolve_public_product_url_alias', {
      'p_tenant_id': config.tenantId,
      'p_alias_path': path,
    });
    final text = id?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  @override
  Future<RetiredProductReads?> retiredProduct(String sku) async {
    final read = await _rpc('get_public_retired_product_v1', {
      'p_tenant_id': config.tenantId,
      'p_sku': sku,
    });
    if (read is! Map) return null;
    final related = read['related'] is List
        ? read['related'] as List<Object?>
        : const <Object?>[];
    // Sold out, a like product is bought with its dispatch time or not at
    // all, as on the product page (20261120210000); the read never fails.
    final offersRead = _soldOutOffers(related);
    final copies = _copiesOf({
      for (final row in related)
        if (row is Map)
          ...PublicCommerceProductProjection.fromJson(
            Map<String, dynamic>.from(row),
          ).imageUrls.take(1),
    });
    final offers = await offersRead;
    final category = (read['categoryId'] ?? '').toString();
    return (
      hidden: read['hidden'] == true,
      categoryId: category.isEmpty ? null : category,
      related: [
        for (final row in related)
          if (row is Map) _withSoldOutOffer(row, offers),
      ],
      brandRows: read['brand_rows'] is List
          ? read['brand_rows'] as List<Object?>
          : const <Object?>[],
      thumbnails: await copies,
    );
  }

  /// A listing's rows with their public identity columns, the brand rows
  /// their cards are named from and the smaller copies of their card photos.
  /// Like Flutter, a failed completion keeps the rows as the listing returned
  /// them; without copies a card shows the large photo.
  Future<({List<Object?> rows, List<Object?> brands, List<Object?> thumbnails})>
  _completeRows(List<Object?> rows) async {
    String ids(Iterable<Object?> values) => values
        .map((value) => value?.toString().trim() ?? '')
        .where(_uuid.hasMatch)
        .toSet()
        .join(',');
    final productIds = ids(rows.map((row) => row is Map ? row['id'] : null));
    if (productIds.isEmpty) {
      return (
        rows: rows,
        brands: const <Object?>[],
        thumbnails: const <Object?>[],
      );
    }
    final brandIds = {
      for (final row in rows)
        if (row is Map && _uuid.hasMatch(row['brand_id']?.toString() ?? ''))
          row['brand_id'].toString(),
    };
    // The identity columns carry no photo: the card's is the listing row's.
    final photos = {
      for (final row in rows)
        if (row is Map)
          ...PublicCommerceProductProjection.fromJson(
            Map<String, dynamic>.from(row),
          ).imageUrls.take(1),
    }.toList();
    // Sold out but sold with a dispatch time: bought like the rest
    // (20261120210000);
    // the quote page reads what is quoted beyond the stock (20261103070000).
    final offersRead = _soldOutOffers(rows);
    // Each layer falls back on its own, as in Flutter: a failed brand read
    // keeps the commercial titles, and the other way round.
    Future<List<Object?>> layer(String name, Future<List<Object?>> read) =>
        read.catchError((Object error) {
          stderr.writeln('listing $name unavailable: $error');
          return const <Object?>[];
        });
    final completed = await Future.wait([
      layer(
        'identity',
        _select('products', {
          'select': publicProductIdentityColumns,
          'tenant_id': 'eq.${config.tenantId}',
          'id': 'in.($productIds)',
        }),
      ),
      if (brandIds.isEmpty)
        Future.value(const <Object?>[])
      else
        layer('brands', _brandRows(brandIds)),
      if (photos.isEmpty)
        Future.value(const <Object?>[])
      else
        layer(
          'thumbnails',
          _rpc('get_public_image_thumbnails_v1', {
            'p_tenant_id': config.tenantId,
            'p_urls': photos,
          }).then((value) => value is List ? value : const <Object?>[]),
        ),
    ]);
    final identity = {
      for (final row in completed[0])
        if (row is Map && row['id'] != null) row['id'].toString(): row,
    };
    final offers = await offersRead;
    return (
      rows: [
        for (final row in rows)
          if (row is Map)
            _withSoldOutOffer({
              ...row,
              ...?identity[row['id']?.toString()],
            }, offers)
          else
            row,
      ],
      brands: completed[1],
      thumbnails: completed[2],
    );
  }

  @override
  Future<CustomerPortalReads> customerPortal(
    String accessToken, {
    bool files = true,
    bool relinked = false,
  }) async {
    final userId = _sessionUser(accessToken);
    if (userId == null) throw const CustomerSessionRefused();
    final tenant = config.tenantId;
    Future<List<Object?>> profileRead() =>
        _customerSelect(accessToken, 'customers', {
          'select': '*',
          'auth_user_id': 'eq.$userId',
          'tenant_id': 'eq.$tenant',
          'limit': '1',
        });
    // The account's creation is idempotent and almost always done: read the
    // profile beside it, and again after it only when it was missing.
    final provision = _customerRpc(
      accessToken,
      'provision_current_public_store_customer',
      {'p_tenant_id': tenant},
    );
    final first = await Future.wait<Object?>([
      _shell(),
      profileRead(),
      provision.then<Object?>((_) => null),
    ]);
    final shell = first[0] as Map<String, dynamic>;
    var rows = first[1] as List<Object?>;
    if (rows.isEmpty) rows = await profileRead();
    final row = rows.isEmpty ? null : rows.first;
    final profile =
        row is Map &&
            row['auth_user_id']?.toString() == userId &&
            row['tenant_id']?.toString() == tenant
        ? Map<String, dynamic>.from(row)
        : null;
    if (profile == null) {
      return (
        shell: shell,
        profile: null,
        addresses: const <Object?>[],
        orders: const <Object?>[],
        quotes: const <Object?>[],
        bikes: const <Object?>[],
        jobs: const <Object?>[],
        productImages: const <Object?>[],
        jobFiles: const <String, String>{},
        phone: const <String, dynamic>{},
        notices: const <String, dynamic>{},
      );
    }
    final customer = profile['id'].toString();
    final second = await Future.wait<List<Object?>>([
      _customerSelect(accessToken, 'customer_addresses', {
        'select': '*',
        'customer_id': 'eq.$customer',
        'tenant_id': 'eq.$tenant',
        'order': 'is_default.desc,created_at.desc',
      }),
      _customerSelect(accessToken, 'online_orders', {
        'select': customerOrderColumns,
        'customer_id': 'eq.$customer',
        'tenant_id': 'eq.$tenant',
        'order': 'created_at.desc',
      }),
      // The customer's bikes and jobs (20261217230000): only what the portal
      // shows of each; the rest of the row is the workshop's.
      for (final function in const [
        'list_my_bikes_v1',
        'list_my_workshop_jobs_v1',
      ])
        _customerRpc(accessToken, function, {
          'p_tenant_id': tenant,
        }).then<List<Object?>>((rows) => rows is List ? rows : const []),
      // «Cotizaciones» (20261102175500); the rest of the portal draws without
      // it when it fails.
      _customerRpc(accessToken, 'list_my_customer_quotes_v1', {
            'p_tenant_id': tenant,
          })
          .then<List<Object?>>((rows) => rows is List ? rows : const [])
          .catchError((Object error) {
            if (error is CustomerSessionRefused) throw error;
            stderr.writeln('portal quotes unavailable: ${error.runtimeType}');
            return const <Object?>[];
          }),
      // The delivery and warranty documents and the invoices of the jobs
      // (20261104200000): each job carries its own; the portal draws the
      // jobs without them when they fail.
      for (final function in const [
        'list_my_job_delivery_documents_v1',
        'list_my_sales_invoices_v1',
      ])
        _customerRpc(accessToken, function, {'p_tenant_id': tenant})
            .then<List<Object?>>((rows) => rows is List ? rows : const [])
            .catchError((Object error) {
              if (error is CustomerSessionRefused) throw error;
              stderr.writeln(
                'portal $function unavailable: ${error.runtimeType}',
              );
              return const <Object?>[];
            }),
      // The account's phone (20261105010000): whether to offer confirming
      // it, and the shop record created after it was confirmed, linked now.
      _customerRpc(accessToken, 'customer_portal_phone_state_v1', {
        'p_tenant_id': tenant,
      }).then<List<Object?>>((state) => [state]).catchError((Object error) {
        if (error is CustomerSessionRefused) throw error;
        stderr.writeln('portal phone state unavailable: ${error.runtimeType}');
        return const <Object?>[];
      }),
      // Where the workshop's notices go (20261105130000); the profile draws
      // without the choice when it fails.
      _customerRpc(accessToken, 'get_my_workshop_notice_preferences_v1', {
        'p_tenant_id': tenant,
      }).then<List<Object?>>((state) => [state]).catchError((Object error) {
        if (error is CustomerSessionRefused) throw error;
        stderr.writeln(
          'portal notice preferences unavailable: ${error.runtimeType}',
        );
        return const <Object?>[];
      }),
      // What the customer accepted when each bike was left (20261224020000);
      // the jobs draw without it when it fails.
      _customerRpc(accessToken, 'list_my_job_reception_documents_v1', {
            'p_tenant_id': tenant,
          })
          .then<List<Object?>>((rows) => rows is List ? rows : const [])
          .catchError((Object error) {
            if (error is CustomerSessionRefused) throw error;
            stderr.writeln(
              'portal receptions unavailable: ${error.runtimeType}',
            );
            return const <Object?>[];
          }),
    ]);
    final phoneState = second[7].isNotEmpty && second[7].first is Map
        ? Map<String, dynamic>.from(second[7].first as Map)
        : const <String, dynamic>{};
    final notices = second[8].isNotEmpty && second[8].first is Map
        ? Map<String, dynamic>.from(second[8].first as Map)
        : const <String, dynamic>{};
    // The account now has the shop's record: what it shows is that record's.
    if (phoneState['linked_now'] == true && !relinked) {
      return customerPortal(accessToken, files: files, relinked: true);
    }
    final orders = second[1];
    final jobs = customerJobsWithDocuments(
      second[3],
      documents: second[5],
      invoices: second[6],
      receptions: second[9],
    );
    final productIds = <String>{
      for (final order in orders)
        if (order is Map)
          for (final item in order['online_order_items'] as List? ?? const [])
            if (item is Map &&
                _uuid.hasMatch(item['product_id']?.toString().trim() ?? ''))
              item['product_id'].toString().trim(),
    };
    final references = <String>{
      if (files)
        for (final job in jobs)
          if (job is Map)
            for (final value in job['image_urls'] as List? ?? const [])
              if (value is String && value.trim().isNotEmpty) value.trim(),
    };
    final third = await Future.wait<Object?>([
      productIds.isEmpty
          ? Future.value(const <Object?>[])
          : _select('products', {
              'select': customerOrderImageColumns,
              'tenant_id': 'eq.$tenant',
              'id': 'in.(${productIds.join(',')})',
            }).catchError((Object error) {
              // Flutter shows the rows without photos when this fails.
              stderr.writeln(
                'portal order images unavailable: ${error.runtimeType}',
              );
              return const <Object?>[];
            }),
      Future.wait([
        for (final reference in references)
          customerJobFile(
            accessToken,
            reference,
          ).then((url) => MapEntry(reference, url)),
      ]),
    ]);
    return (
      shell: shell,
      profile: profile,
      addresses: second[0],
      orders: orders,
      quotes: second[4],
      bikes: second[2],
      jobs: jobs,
      productImages: third[0] as List<Object?>,
      jobFiles: {
        for (final entry in third[1] as List<MapEntry<String, String?>>)
          if (entry.value != null) entry.key: entry.value!,
      },
      phone: phoneState,
      notices: notices,
    );
  }

  @override
  Future<String?> customerJobFile(String accessToken, String reference) async {
    final uri = Uri.tryParse(reference);
    final needsResolution =
        uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.path.startsWith(
          '/storage/v1/object/public/vinabike-assets/mechanic_jobs/',
        );
    if (!needsResolution) return reference;
    final expected =
        '${config.supabaseUrl}/storage/v1/object/public/vinabike-assets/'
        'mechanic_jobs/';
    if (!reference.startsWith(expected)) return null;
    try {
      final raw = await _customerRpc(
        accessToken,
        'workshop_legacy_asset_read_v1',
        {'p_reference': reference},
      );
      if (raw is! Map) return null;
      if (raw['mode'] == 'legacy' && raw['url'] == reference) return reference;
      const bucket = 'workshop-legacy-private';
      final path = raw['path'];
      if (raw['mode'] != 'private' ||
          raw['bucket'] != bucket ||
          path is! String ||
          path.split('/').length != 4) {
        return null;
      }
      final signed = await _customerPost(
        accessToken,
        '/storage/v1/object/sign/$bucket/$path',
        {'expiresIn': 300},
      );
      final relative = signed is Map ? signed['signedURL'] : null;
      if (relative is! String || relative.isEmpty) return null;
      return '${config.supabaseUrl}/storage/v1$relative';
    } on CustomerSessionRefused {
      rethrow;
    } on Object catch (error) {
      // No server payload nor private link in the log, as Flutter.
      stderr.writeln('portal job file unavailable: ${error.runtimeType}');
      return null;
    }
  }

  @override
  Future<String> customerSignedObject(
    String accessToken,
    String bucket,
    String path, {
    required int expiresIn,
  }) => _retrying(
    () => _atTheDatabase(() async {
      // The path goes as written, as `createSignedUrl` sends it: Storage
      // signs the name it reads in the address, so `1.0.16%2B116` would
      // sign a name no link can open (2026-10-08).
      if (path.contains(RegExp(r'[?#%]'))) throw const StorageRefused('400');
      final uri = Uri.parse(
        '${config.supabaseUrl}/storage/v1/object/sign/$bucket/$path',
      );
      final request = await _client.openUrl('POST', uri).timeout(_timeout);
      request.headers
        ..set('apikey', config.publishableKey)
        ..set('authorization', 'Bearer $accessToken')
        ..contentType = ContentType.json;
      request.write(jsonEncode({'expiresIn': expiresIn}));
      final (response, text) = await _exchange(request);
      if (response.statusCode == 401) throw const CustomerSessionRefused();
      Object? body;
      try {
        body = text.isEmpty ? null : jsonDecode(text);
      } on FormatException {
        body = null;
      }
      final relative = body is Map ? body['signedURL'] : null;
      if (response.statusCode < 300 &&
          relative is String &&
          relative.isNotEmpty) {
        return '${config.supabaseUrl}/storage/v1$relative';
      }
      // Storage names an expired or bad token in the body (`InvalidJWT`,
      // «jwt expired») rather than with a 401.
      final error = body is Map ? '${body['error']} ${body['message']}' : '';
      if (error.toLowerCase().contains('jwt')) {
        throw const CustomerSessionRefused();
      }
      final named = body is Map ? body['statusCode'] : null;
      throw StorageRefused(named == null ? '${response.statusCode}' : '$named');
    }),
  );

  @override
  Future<List<int>?> signedObjectBytes(String url, {required int maxBytes}) =>
      _retrying(() async {
        final uri = Uri.parse(url);
        // Only this project's Storage: the link was signed here.
        if (!url.startsWith('${config.supabaseUrl}/storage/v1/object/sign/')) {
          return null;
        }
        final request = await _client.getUrl(uri).timeout(_timeout);
        request.headers
          ..set('cache-control', 'no-cache, no-store, max-age=0')
          ..set('pragma', 'no-cache');
        final response = await request.close().timeout(_timeout);
        if (response.statusCode != 200) {
          await response.drain<void>();
          return null;
        }
        final bytes = <int>[];
        await for (final chunk in response.timeout(_timeout)) {
          bytes.addAll(chunk);
          if (bytes.length > maxBytes) return null;
        }
        return bytes;
      });

  @override
  Future<CustomerChatReads> customerChats(
    String accessToken, {
    String? conversationId,
    int window = 50,
  }) async {
    final userId = _sessionUser(accessToken);
    if (userId == null) throw const CustomerSessionRefused();
    final tenant = config.tenantId;
    final open = conversationId != null && _uuid.hasMatch(conversationId)
        ? conversationId
        : null;
    final size = window.clamp(1, 500);
    final reads = await Future.wait<List<Object?>>([
      _customerSelect(accessToken, 'conversations', {
        'select':
            'id,title,status,reject_reason,context_type,context_id,'
            'last_message_at,created_at,'
            'conversation_participants!inner(user_id),'
            'messages(id,content,sender_id,created_at,type,message_sequence)',
        'type': 'eq.support',
        'channel': 'eq.website_portal',
        'tenant_id': 'eq.$tenant',
        'conversation_participants.user_id': 'eq.$userId',
        // Only the last message: Flutter reads them all for the preview.
        'messages.order': 'message_sequence.desc',
        'messages.limit': '1',
        'order': 'last_message_at.desc.nullslast,created_at.desc',
        'limit': '200',
      }),
      if (open != null)
        _customerSelect(accessToken, 'messages', {
          'select':
              'id,conversation_id,sender_id,content,type,metadata,'
              'created_at,message_sequence',
          'conversation_id': 'eq.$open',
          'tenant_id': 'eq.$tenant',
          'order': 'message_sequence.desc,created_at.desc',
          'limit': '${size + 1}',
        }),
    ]);
    final conversations = [
      for (final row in reads[0])
        if (row is Map) Map<String, dynamic>.from(row),
    ];
    // A conversation the account is not in is never opened, even if a read
    // answered rows of it.
    final known = open != null && conversations.any((c) => c['id'] == open);
    final rows = known ? reads[1] : const <Object?>[];
    final messages = [
      for (final row in rows.take(size).toList().reversed)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
    final files = <String, String>{};
    await Future.wait([
      for (final message in messages)
        if (customerChatFilePath(
              Map<String, dynamic>.from(message['metadata'] as Map? ?? {}),
              open!,
            )
            case final path?)
          customerSignedObject(
            accessToken,
            customerChatFileBucket,
            path,
            expiresIn: customerChatFileLinkSeconds,
          ).then((url) => files['${message['id']}'] = url).catchError((
            Object error,
          ) {
            if (error is CustomerSessionRefused) throw error;
            // Flutter shows «no disponible · Reintentar».
            stderr.writeln('chat file unavailable: ${error.runtimeType}');
            return '';
          }),
    ]);
    return (
      conversations: conversations,
      messages: messages,
      more: known && rows.length > size,
      files: files,
    );
  }

  @override
  Future<Object?> customerChatCommand(
    String accessToken,
    String function,
    Map<String, Object?> params,
  ) {
    if (!customerChatCommands.contains(function)) {
      throw ArgumentError('not a chat command: $function');
    }
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    // Each is idempotent in the base (a key, a read mark, a decision keyed
    // by its message), so a lost answer can be asked again. A new
    // consultation names this store, whatever the caller says.
    return _customerRpc(accessToken, function, {
      ...params,
      if (function == 'create_customer_support_request')
        'p_tenant_id': config.tenantId,
    });
  }

  @override
  Future<String?> customerChatFile(
    String accessToken, {
    required String conversationId,
    required String messageId,
  }) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    if (!_uuid.hasMatch(conversationId) || !_uuid.hasMatch(messageId)) {
      return null;
    }
    final rows = await _customerSelect(accessToken, 'messages', {
      'select': 'id,metadata',
      'id': 'eq.$messageId',
      'conversation_id': 'eq.$conversationId',
      'tenant_id': 'eq.${config.tenantId}',
      'limit': '1',
    });
    final row = rows.isEmpty ? null : rows.first;
    final metadata = row is Map && row['metadata'] is Map
        ? Map<String, dynamic>.from(row['metadata'] as Map)
        : const <String, dynamic>{};
    final path = customerChatFilePath(metadata, conversationId);
    if (path == null) return null;
    try {
      return await customerSignedObject(
        accessToken,
        customerChatFileBucket,
        path,
        expiresIn: customerChatFileLinkSeconds,
      );
    } on StorageRefused {
      return null;
    }
  }

  @override
  Future<void> recordSearchMiss(String term) async {
    await _rpc('catalog_search_miss_record_v1', {
      'p_tenant_id': config.tenantId,
      'p_term': term,
    });
  }

  @override
  Future<String?> searchCorrection(String term) async {
    final fixed = await _rpc('get_public_search_correction_v1', {
      'p_tenant_id': config.tenantId,
      'p_search_term': term,
    });
    final text = fixed?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  @override
  Future<List<Object?>> searchFacetCounts(
    String term, {
    required bool includeOutOfStock,
  }) async {
    final rows = await _rpc('get_public_search_facet_counts_v1', {
      'p_tenant_id': config.tenantId,
      'p_search_term': term,
      'p_include_out_of_stock': includeOutOfStock,
      'p_group_models': true,
    });
    return [
      for (final row in rows is List ? rows : const [])
        if (row is Map &&
            row['value_id'] != null &&
            (row['facet_key'] == 'category' || row['facet_key'] == 'brand'))
          {
            'facet_key': row['facet_key'],
            'value_id': row['value_id'].toString(),
            if (row['value_label'] != null) 'value_label': row['value_label'],
            if (row['value_image'] != null) 'value_image': row['value_image'],
            'item_count': row['item_count'],
          },
    ];
  }

  @override
  Future<bool> customerChatMessage(
    String accessToken, {
    required String conversationId,
    required String text,
    required String clientId,
  }) async {
    final userId = _sessionUser(accessToken);
    if (userId == null) throw const CustomerSessionRefused();
    if (!_uuid.hasMatch(conversationId)) return false;
    final tenant = config.tenantId;
    Future<bool> already() async =>
        (await _customerSelect(accessToken, 'messages', {
          'select': 'id',
          'conversation_id': 'eq.$conversationId',
          'tenant_id': 'eq.$tenant',
          'sender_id': 'eq.$userId',
          'metadata->>client_message_id': 'eq.$clientId',
          'limit': '1',
        })).isNotEmpty;
    if (await already()) return true;
    try {
      await _customerSend(
        accessToken,
        'POST',
        Uri.parse('${config.supabaseUrl}/rest/v1/messages'),
        {
          'conversation_id': conversationId,
          'sender_id': userId,
          'content': text,
          'type': 'text',
          'metadata': {'client_message_id': clientId},
        },
        'messages post',
        prefer: 'return=minimal',
      );
      return true;
    } on CustomerSessionRefused {
      rethrow;
    } on PublicReadException catch (error) {
      // The same send arrived twice at once: the base keeps one row per key
      // (`messages_one_per_client_key`) and refused the second.
      if (error.code == '23505' && await already()) return true;
      // Row security refused it: the conversation is not open to them.
      if (error.statusCode case final code? when code >= 400 && code < 500) {
        return false;
      }
      rethrow;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> customerDeliveryDocuments(
    String accessToken,
  ) => _customerJobDocuments(accessToken, 'list_my_job_delivery_documents_v1');

  @override
  Future<List<Map<String, dynamic>>> customerReceptionDocuments(
    String accessToken,
  ) => _customerJobDocuments(accessToken, 'list_my_job_reception_documents_v1');

  Future<List<Map<String, dynamic>>> _customerJobDocuments(
    String accessToken,
    String function,
  ) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    final answer = await _customerRpc(accessToken, function, {
      'p_tenant_id': config.tenantId,
    });
    return [
      if (answer is List)
        for (final row in answer)
          if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  @override
  Future<Map<String, dynamic>> claimCodePeek(String code) async {
    final answer = await _rpc('peek_customer_portal_claim_code_v1', {
      'p_tenant_id': config.tenantId,
      'p_code': code,
    });
    return answer is Map
        ? Map<String, dynamic>.from(answer)
        : const {'status': 'invalid'};
  }

  @override
  Future<Map<String, dynamic>> customerClaim(
    String accessToken, {
    String? code,
    String? phone,
  }) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    final answer = await _customerRpc(
      accessToken,
      'claim_customer_portal_code_v1',
      {'p_tenant_id': config.tenantId, 'p_code': code, 'p_phone': phone},
    );
    return answer is Map
        ? Map<String, dynamic>.from(answer)
        : const {'status': 'invalid'};
  }

  @override
  Future<Map<String, dynamic>> customerPhoneSend(
    String accessToken, {
    required String phone,
  }) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    // Not retried: a second request could send a second code.
    final answer = await _customerSend(
      accessToken,
      'POST',
      Uri.parse(
        '${config.supabaseUrl}/functions/v1/customer-phone-verification',
      ),
      {'tenantId': config.tenantId, 'phone': phone},
      'phone code',
    );
    return answer is Map
        ? Map<String, dynamic>.from(answer)
        : const {'status': 'unavailable'};
  }

  @override
  Future<Map<String, dynamic>> customerNoticePreferences(
    String accessToken, {
    required bool email,
    required bool whatsapp,
  }) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    final answer = await _customerSend(
      accessToken,
      'POST',
      Uri.parse(
        '${config.supabaseUrl}/rest/v1/rpc/set_my_workshop_notice_preferences_v1',
      ),
      {
        'p_tenant_id': config.tenantId,
        'p_email_enabled': email,
        'p_whatsapp_enabled': whatsapp,
      },
      'set_my_workshop_notice_preferences_v1',
    );
    return answer is Map
        ? Map<String, dynamic>.from(answer)
        : const {'status': 'unavailable'};
  }

  @override
  Future<Map<String, dynamic>> customerGreeting(
    String accessToken, {
    required String style,
    String? custom,
  }) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    final answer = await _customerSend(
      accessToken,
      'POST',
      Uri.parse(
        '${config.supabaseUrl}/rest/v1/rpc/set_my_customer_greeting_v1',
      ),
      {
        'p_tenant_id': config.tenantId,
        'p_greeting_style': style,
        'p_greeting_custom_name': custom,
      },
      'set_my_customer_greeting_v1',
    );
    return answer is Map
        ? Map<String, dynamic>.from(answer)
        : const {'status': 'unavailable'};
  }

  @override
  Future<Map<String, dynamic>> customerPhoneConfirm(
    String accessToken, {
    required String code,
  }) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    final answer = await _customerSend(
      accessToken,
      'POST',
      Uri.parse(
        '${config.supabaseUrl}/rest/v1/rpc/confirm_customer_phone_verification_v1',
      ),
      {'p_tenant_id': config.tenantId, 'p_code': code},
      'confirm_customer_phone_verification_v1',
    );
    return answer is Map
        ? Map<String, dynamic>.from(answer)
        : const {'status': 'unavailable'};
  }

  @override
  Future<Map<String, dynamic>?> customerEnter(String accessToken) async {
    if (_sessionUser(accessToken) == null) {
      throw const CustomerSessionRefused();
    }
    try {
      await _customerRpc(
        accessToken,
        'provision_current_public_store_customer',
        {'p_tenant_id': config.tenantId},
      );
    } on PublicReadException catch (error) {
      // The database busy or failing is not an answer about the customer:
      // the page says «try again», not «not a customer».
      if (error.retryable) rethrow;
      // Refused (an unconfirmed e-mail, an inactive or taken customer): not
      // a customer of this store. Only the kind is logged.
      stderr.writeln('customer enter refused: ${error.message}');
      return null;
    }
    return customerProfile(accessToken);
  }

  @override
  Future<Map<String, dynamic>?> customerProfile(String accessToken) async {
    final userId = _sessionUser(accessToken);
    if (userId == null) throw const CustomerSessionRefused();
    final tenant = config.tenantId;
    final rows = await _customerSelect(accessToken, 'customers', {
      'select': '*',
      'auth_user_id': 'eq.$userId',
      'tenant_id': 'eq.$tenant',
      'limit': '1',
    });
    final row = rows.isEmpty ? null : rows.first;
    return row is Map &&
            row['auth_user_id']?.toString() == userId &&
            row['tenant_id']?.toString() == tenant
        ? Map<String, dynamic>.from(row)
        : null;
  }

  static const _customerTables = {'customers', 'customer_addresses'};

  @override
  Future<bool> customerWrite(
    String accessToken, {
    required String method,
    required String table,
    Map<String, String> filters = const {},
    Map<String, Object?>? body,
  }) async {
    if (!_customerTables.contains(table) ||
        !const {'PATCH', 'POST', 'DELETE'}.contains(method)) {
      throw ArgumentError('not a portal write: $method $table');
    }
    final names = method == 'POST'
        ? (body ?? const {})['tenant_id']?.toString() == config.tenantId
        : filters['tenant_id'] == 'eq.${config.tenantId}';
    if (!names) throw ArgumentError('a portal write names its store');
    Future<Object?> send() => _customerSend(
      accessToken,
      method,
      Uri.parse(
        '${config.supabaseUrl}/rest/v1/$table',
      ).replace(queryParameters: filters.isEmpty ? null : filters),
      body,
      '$table ${method.toLowerCase()}',
      prefer: 'return=representation',
    );
    // A change or a removal can be sent twice; a new row cannot.
    final written = method == 'POST' ? await send() : await _retrying(send);
    return written is List && written.isNotEmpty;
  }

  @override
  Future<CustomerAuthAnswer> customerAuth(
    String accessToken,
    CustomerAuthCall call, {
    Map<String, Object?>? body,
  }) async {
    final (method, path) = switch (call) {
      CustomerAuthCall.updatePassword => ('PUT', '/auth/v1/user'),
      CustomerAuthCall.reauthenticate => ('GET', '/auth/v1/reauthenticate'),
      CustomerAuthCall.signOutOthers => (
        'POST',
        '/auth/v1/logout?scope=others',
      ),
      CustomerAuthCall.signOutEverywhere => (
        'POST',
        '/auth/v1/logout?scope=global',
      ),
    };
    final request = await _client
        .openUrl(method, Uri.parse('${config.supabaseUrl}$path'))
        .timeout(_timeout);
    request.headers
      ..set('apikey', config.publishableKey)
      ..set('authorization', 'Bearer $accessToken');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final (response, text) = await _exchange(request);
    Object? decoded;
    try {
      decoded = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      decoded = null;
    }
    final error = decoded is Map ? decoded : const {};
    final rawCode = error['error_code'] ?? error['code'];
    final code = rawCode is String ? rawCode : null;
    final message =
        (error['msg'] ?? error['message'] ?? error['error_description'] ?? '')
            .toString();
    if (response.statusCode == 401 ||
        const {
          'bad_jwt',
          'no_authorization',
          'session_not_found',
          'session_expired',
        }.contains(code)) {
      throw const CustomerSessionRefused();
    }
    return (
      status: response.statusCode,
      code: response.statusCode < 300 ? null : code,
      message: response.statusCode < 300 ? '' : message,
    );
  }

  /// The user a session token names (`sub`). Not trusted for anything but
  /// the filter Flutter also applies: Supabase checks the signature of every
  /// read that carries it.
  static String? _sessionUser(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final sub = payload is Map ? payload['sub']?.toString() : null;
      return sub != null && _uuid.hasMatch(sub) ? sub : null;
    } on FormatException {
      return null;
    }
  }

  Future<List<Object?>> _customerSelect(
    String token,
    String table,
    Map<String, String> query,
  ) async {
    final decoded = await _retrying(
      () => _customerSend(
        token,
        'GET',
        Uri.parse(
          '${config.supabaseUrl}/rest/v1/$table',
        ).replace(queryParameters: query),
        null,
        table,
      ),
    );
    return decoded is List ? decoded : const [];
  }

  Future<Object?> _customerRpc(
    String token,
    String function,
    Map<String, Object?> body,
  ) => _retrying(
    () => _customerSend(
      token,
      'POST',
      Uri.parse('${config.supabaseUrl}/rest/v1/rpc/$function'),
      body,
      function,
    ),
  );

  Future<Object?> _customerPost(
    String token,
    String path,
    Map<String, Object?> body,
  ) => _retrying(
    () => _customerSend(
      token,
      'POST',
      Uri.parse('${config.supabaseUrl}$path'),
      body,
      'storage sign',
    ),
  );

  Future<Object?> _customerSend(
    String token,
    String method,
    Uri uri,
    Map<String, Object?>? body,
    String name, {
    String? prefer,
  }) => _atTheDatabase(() async {
    final request = await _client.openUrl(method, uri).timeout(_timeout);
    request.headers
      ..set('apikey', config.publishableKey)
      ..set('authorization', 'Bearer $token');
    if (prefer != null) request.headers.set('prefer', prefer);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final (response, text) = await _exchange(request);
    if (response.statusCode == 401) throw const CustomerSessionRefused();
    if (response.statusCode >= 300) {
      Object? error;
      try {
        error = text.isEmpty ? null : jsonDecode(text);
      } on FormatException {
        error = null;
      }
      throw PublicReadException(
        '$name → ${response.statusCode}',
        statusCode: response.statusCode,
        code: error is Map ? error['code']?.toString() : null,
        reason: error is Map ? error['message']?.toString() : null,
      );
    }
    return text.isEmpty ? null : jsonDecode(text);
  });

  /// Sends [request] and reads its answer, each step within [_timeout].
  /// Past it the request is aborted, not only abandoned: the place it held
  /// at the database is handed on, and it must really be free.
  Future<(HttpClientResponse, String)> _exchange(
    HttpClientRequest request,
  ) async {
    try {
      final response = await request.close().timeout(_timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (_saysNoRoom(response.statusCode, text)) _strain?.failed();
      return (response, text);
    } on TimeoutException {
      request.abort();
      _strain?.failed();
      rethrow;
    }
  }

  /// Whether Supabase's answer is the database having no room: a statement
  /// cancelled at its time limit (`57014`, which PostgREST answers as a
  /// 500), no connection free in its pool (`PGRST003`) or its gateway
  /// giving up. Any other failure says something about the request, and
  /// asking less often would not change it.
  static bool _saysNoRoom(int status, String text) =>
      status == 502 ||
      status == 503 ||
      status == 504 ||
      (status == 500 &&
          (text.contains('"57014"') || text.contains('PGRST003')));

  /// [send] when the database has a place for it; a read that waited too
  /// long fails like any other, so its page answers «try again».
  Future<T> _atTheDatabase<T>(Future<T> Function() send) async {
    try {
      return await _gate.run(send);
    } on DatabaseBusy {
      _strain?.failed();
      throw PublicReadException('database busy', busy: true);
    }
  }

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// Every read here is idempotent, so one that fails on the connection
  /// itself (a kept-alive socket the other side already closed) is asked
  /// again once, on a fresh connection, before the visitor sees an error.
  Future<T> _retrying<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on HttpException {
      return read();
    } on SocketException {
      return read();
    }
  }

  Future<List<Object?>> _select(String table, Map<String, String> query) async {
    final key = '$table?${jsonEncode(query)}';
    final String text =
        _answers[key] ?? await _retrying(() => _selectOnce(table, query));
    _keepAnswer(key, text);
    final decoded = jsonDecode(text);
    return decoded is List ? decoded : const <Object?>[];
  }

  Future<String> _selectOnce(String table, Map<String, String> query) =>
      _atTheDatabase(() async {
        final uri = Uri.parse(
          '${config.supabaseUrl}/rest/v1/$table',
        ).replace(queryParameters: query);
        final request = await _client.getUrl(uri).timeout(_timeout);
        request.headers
          ..set('apikey', config.publishableKey)
          ..set('authorization', 'Bearer ${config.publishableKey}');
        final (response, text) = await _exchange(request);
        if (response.statusCode >= 300) {
          throw PublicReadException(
            '$table → ${response.statusCode}',
            statusCode: response.statusCode,
          );
        }
        return text;
      });

  /// How long the payment methods named in the footer are kept.
  static const _paymentsKeptFor = Duration(minutes: 1);

  /// The shell every page shows (menus, categories, public settings,
  /// shipping tiers) with the stamp the database gave it, as text, and the
  /// photos it names.
  ({String stamp, String text, Set<String> photos, DateTime checkedAt})?
  _keptShell;
  Future<String>? _shellCheck;
  ({String text, DateTime at})? _keptPayments;

  /// Every page read the whole shell (~200 kB, ~37 kB compressed) and
  /// crawlers ask for ~4,400 pages a day: the largest share of the project's
  /// egress for a value that changes when someone edits the site
  /// (2026-10-31). Now a page asks, at most every [shellCheckEvery], whether
  /// the stamp it knows is still current — a reply of a few dozen bytes — and
  /// the shell travels only when it changed. Kept as text and decoded per
  /// page, so no two requests share the same rows.
  Future<Map<String, dynamic>> _shell() async {
    final kept = _keptShell;
    final text =
        kept != null &&
            DateTime.now().difference(kept.checkedAt) < shellCheckEvery
        ? kept.text
        : await (_shellCheck ??= _checkShell().whenComplete(() {
            _shellCheck = null;
          }));
    final shell = jsonDecode(text);
    if (shell is! Map) throw PublicReadException('shell is not an object');
    return _withCopies(
      Map<String, dynamic>.from(shell),
      await _copiesOf(_keptShell?.photos ?? const {}),
    );
  }

  /// [shell] with the records of these [copies] too
  /// (`StorefrontShell.photoCopies`).
  Map<String, dynamic> _withCopies(
    Map<String, dynamic> shell,
    List<Object?> copies,
  ) => copies.isEmpty
      ? shell
      : {
          ...shell,
          StorefrontShell.photoCopiesKey: [
            if (shell[StorefrontShell.photoCopiesKey]
                case final List<Object?> known)
              ...known,
            ...copies,
          ],
        };

  /// The record of the smaller copies of each photo of the site this server
  /// has asked about (`null`, the database has none yet), and until when it
  /// is good. A page shows dozens of them on every visit and their copies
  /// change when the site's content does.
  final _copies = <String, ({Object? row, DateTime until})>{};
  static const _copiesKeptFor = Duration(minutes: 10);

  /// The records of the copies of [photos]. A page waits for them only the
  /// first time, and not for long: without them an image is its photo.
  Future<List<Object?>> _copiesOf(Set<String> photos) async {
    if (photos.isEmpty) return const [];
    final now = DateTime.now();
    final asked = [
      for (final photo in photos)
        if (_copies[photo]?.until.isBefore(now) ?? true) photo,
    ];
    if (asked.isNotEmpty) {
      final read = _readCopies(asked, now);
      if (asked.any((photo) => !_copies.containsKey(photo))) {
        await read.timeout(const Duration(seconds: 2), onTimeout: () {});
      }
    }
    return [for (final photo in photos) ?_copies[photo]?.row];
  }

  /// Keeps the records that came with a product's page (`photo_copies`,
  /// 20261219043000), so its photos are not asked for in a second trip. The
  /// page brings the copies of every photo its rows name: one named there and
  /// without a record has none yet. A photo its rows do not name is asked for
  /// as always.
  void _keepPageCopies(Map<String, dynamic> read) {
    final brought = read['photo_copies'];
    if (brought is! List) return;
    final until = DateTime.now().add(_copiesKeptFor);
    final found = {
      for (final row in brought)
        if (row is Map) row['source_url']?.toString(): row,
    };
    Object? inside(String key, String list) => switch (read[key]) {
      final Map<Object?, Object?> map => map[list],
      _ => null,
    };
    for (final rows in [
      [read['product']],
      read['related'],
      inside('fits', 'items'),
      inside('model', 'variants'),
    ]) {
      if (rows is! List) continue;
      for (final row in rows) {
        if (row is! Map) continue;
        for (final named in [
          row['website_image_url'],
          row['website_image_url_optimized'],
          row['image_url'],
          row['image_url_optimized'],
          if (row['website_image_urls'] case final List<Object?> photos)
            ...photos,
          if (row['image_urls'] case final List<Object?> photos) ...photos,
        ]) {
          final photo = named?.toString().trim() ?? '';
          if (photo.isEmpty) continue;
          _copies[photo] = (row: found[photo], until: until);
        }
      }
    }
  }

  Future<void> _readCopies(List<String> photos, DateTime now) async {
    // The read takes 200 photos at a time.
    for (var start = 0; start < photos.length; start += 200) {
      final some = photos.skip(start).take(200).toList();
      try {
        final rows = await _rpc('get_public_image_thumbnails_v1', {
          'p_tenant_id': config.tenantId,
          'p_urls': some,
        });
        final found = {
          if (rows is List)
            for (final row in rows)
              if (row is Map) row['source_url']?.toString(): row,
        };
        for (final photo in some) {
          _copies[photo] = (row: found[photo], until: now.add(_copiesKeptFor));
        }
      } on Object catch (error) {
        stderr.writeln('photo copies unavailable: $error');
        // What was known stays, and it is asked again in a moment.
        for (final photo in some) {
          _copies[photo] = (
            row: _copies[photo]?.row,
            until: now.add(const Duration(minutes: 1)),
          );
        }
      }
    }
  }

  Future<String> _checkShell() async {
    final kept = _keptShell;
    final answer = await _rpc('get_public_storefront_shell_if_changed_v1', {
      'p_tenant_id': config.tenantId,
      'p_known_stamp': kept?.stamp,
    });
    if (answer is! Map) throw PublicReadException('shell is not an object');
    final stamp = answer['stamp'];
    if (stamp is! String) throw PublicReadException('shell has no stamp');
    final shell = answer['shell'];
    final String text;
    if (shell == null && kept != null && kept.stamp == stamp) {
      text = kept.text;
    } else if (shell is Map) {
      text = jsonEncode(shell);
    } else {
      throw PublicReadException('shell is not an object');
    }
    _keptShell = (
      stamp: stamp,
      text: text,
      photos: shell == null ? kept!.photos : publicSitePhotos(shell),
      checkedAt: DateTime.now(),
    );
    return text;
  }

  /// The footer names no payment method when this read fails: unknown is not
  /// an answer, the same rule the Flutter footer follows. A failed read is
  /// not kept.
  Future<Object?> _payments() async {
    final kept = _keptPayments;
    if (kept != null && DateTime.now().difference(kept.at) < _paymentsKeptFor) {
      return kept.text.isEmpty ? null : jsonDecode(kept.text);
    }
    try {
      final value = await _rpc('get_public_checkout_capabilities', {
        'p_tenant_id': config.tenantId,
      });
      _keptPayments = (
        text: value == null ? '' : jsonEncode(value),
        at: DateTime.now(),
      );
      return value;
    } on Object catch (error) {
      stderr.writeln('payment capabilities unavailable: $error');
      return null;
    }
  }

  Future<Object?> _rpc(String function, Map<String, Object?> body) async {
    final key = '$function ${jsonEncode(body)}';
    // A block body: `remove` returns this very future, and `whenComplete`
    // would wait for it forever.
    final String text =
        _answers[key] ??
        await (_inFlight[key] ??= _retrying(() => _rpcOnce(function, body))
            .whenComplete(() {
              _inFlight.remove(key);
            }));
    _keepAnswer(key, text);
    return text.isEmpty ? null : jsonDecode(text);
  }

  /// One ask, decoded. The order read returned the bare text until
  /// 2026-11-03, and its PDF route, which expects the answer, said «Pedido no
  /// encontrado» to every real order.
  Future<Object?> _rpcOnceDecoded(
    String function,
    Map<String, Object?> body,
  ) async {
    final text = await _rpcOnce(function, body);
    return text.isEmpty ? null : jsonDecode(text);
  }

  Future<String> _rpcOnce(String function, Map<String, Object?> body) =>
      _atTheDatabase(() => _post(function, body));

  /// The function's answer as text, asked at once: [_rpcOnce] gives it its
  /// turn at the database first.
  Future<String> _post(String function, Map<String, Object?> body) async {
    final uri = Uri.parse('${config.supabaseUrl}/rest/v1/rpc/$function');
    final request = await _client.postUrl(uri).timeout(_timeout);
    request.headers
      ..set('apikey', config.publishableKey)
      ..set('authorization', 'Bearer ${config.publishableKey}')
      ..contentType = ContentType.json;
    request.write(
      jsonEncode({
        for (final entry in body.entries)
          if (entry.value != null) entry.key: entry.value,
      }),
    );
    final (response, text) = await _exchange(request);
    if (response.statusCode >= 300) {
      throw PublicReadException(
        '$function → ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }
    return text;
  }

  String? _lastChangeStamp;

  /// Whether anything a public page shows changed
  /// (`get_public_storefront_change_stamp_v1`, 20261128083000): the stamp
  /// moves with a price, a stock, a product or anything the site editor
  /// writes. [PageCopies] keeps the pages built while it stands.
  ///
  /// Asked outside the [DatabaseGate]: it reads no page data (about a
  /// millisecond), and behind four slow reads it would hold a page that is
  /// already in memory.
  ///
  /// When it moves, what this server keeps on its own is asked again before
  /// the next page is built: a shell or the payment methods read before the
  /// change would be kept inside a page under the new stamp, and stay there
  /// for as long as nothing else changes.
  Future<String> changeStamp() async {
    final text = await _retrying(
      () => _post('get_public_storefront_change_stamp_v1', {
        'p_tenant_id': config.tenantId,
      }),
    );
    final stamp = text.isEmpty ? null : jsonDecode(text);
    if (stamp is! String || stamp.isEmpty) {
      throw PublicReadException('change stamp is not text');
    }
    if (stamp != _lastChangeStamp) {
      _lastChangeStamp = stamp;
      final kept = _keptShell;
      if (kept != null) {
        _keptShell = (
          stamp: kept.stamp,
          text: kept.text,
          photos: kept.photos,
          checkedAt: DateTime.fromMillisecondsSinceEpoch(0),
        );
      }
      _keptPayments = null;
    }
    return stamp;
  }
}

/// Each job with its reception (`reception_document`), its delivery and
/// warranty document (`delivery_document`), both by `job_id`, and its invoice
/// (`invoice`, by the job's `invoice_id`), as the portal's job sheet draws them.
List<Object?> customerJobsWithDocuments(
  List<Object?> jobs, {
  required List<Object?> documents,
  required List<Object?> invoices,
  List<Object?> receptions = const [],
}) {
  Map<String, Map<String, dynamic>> byJob(List<Object?> rows) => {
    for (final row in rows)
      if (row is Map && row['job_id'] != null)
        row['job_id'].toString(): Map<String, dynamic>.from(row),
  };
  final deliveries = byJob(documents), left = byJob(receptions);
  final byId = <String, Map<String, dynamic>>{
    for (final invoice in invoices)
      if (invoice is Map && invoice['id'] != null)
        invoice['id'].toString(): Map<String, dynamic>.from(invoice),
  };
  return [
    for (final job in jobs)
      if (job is Map)
        {
          ...Map<String, dynamic>.from(job),
          'reception_document': ?left[job['id']?.toString()],
          'delivery_document': ?deliveries[job['id']?.toString()],
          'invoice': ?byId[job['invoice_id']?.toString()],
        }
      else
        job,
  ];
}
