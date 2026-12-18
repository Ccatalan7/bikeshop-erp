import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../modules/inventory/models/brand_directory.dart';
import '../../../modules/messaging/utils/conversation_channel_presentation.dart';
import '../right_toolbar_service.dart';
import '../../utils/bike_finder_search.dart';
import '../../utils/chilean_utils.dart';
import '../../utils/shop_time.dart';
import '../supabase_functions_region.dart';
import '../tenant_service.dart';
import '../../widgets/status_badge.dart';
import 'global_search_entry.dart';
import 'global_search_interpretation.dart';
import 'global_search_query.dart';

/// Lo que contestó el servidor para una consulta.
@immutable
class GlobalSearchServerAnswer {
  const GlobalSearchServerAnswer({
    required this.text,
    required this.entries,
    required this.totals,
    required this.finance,
    this.corrected,
  });

  /// Lo escrito, tal cual se preguntó.
  final String text;

  /// Lo que el servidor buscó en vez de [text] porque [text] no encontró nada
  /// y tenía una letra mal puesta («darnika» → «darinka»); `null` si buscó
  /// lo escrito.
  final String? corrected;

  final List<GlobalSearchEntry> entries;

  /// Cuántas hay de verdad en cada clase, aunque lleguen menos filas.
  final Map<GlobalSearchKind, int> totals;

  /// Quien pregunta ve finanzas.
  final bool finance;
}

/// Los registros del buscador, **leídos del servidor en cada consulta**
/// (`global_search_v1`, 2026-12-18).
///
/// **Por qué ya no viven en el cliente.** Antes se bajaba todo el taller
/// —~7.000 filas de 12 fuentes— al abrir el buscador y cada 10 minutos: lo
/// recién creado no aparecía hasta la carga siguiente, los gastos, los pagos y
/// el banco no estaban, los permisos por rol no se aplicaban, y la API corta
/// cada lectura en 2.000 filas, que los productos iban a pasar en semanas sin
/// que nadie lo notara. Ahora el servidor contesta lo que hay, para esa
/// persona, en 40 a 70 ms; el cliente sólo ordena.
///
/// Una respuesta vieja nunca pisa a una nueva: cada pregunta lleva su número
/// y sólo se publica la última.
class GlobalSearchRecords extends ChangeNotifier {
  GlobalSearchRecords({
    SupabaseClient? client,
    TenantService? tenantService,
    this.debounce = const Duration(milliseconds: 110),
  })  : _client = client,
        _tenantService = tenantService;

  final SupabaseClient? _client;
  final TenantService? _tenantService;

  /// Cuánto se espera a que se deje de teclear antes de preguntar.
  final Duration debounce;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;
  TenantService get _tenants => _tenantService ?? TenantService();

  GlobalSearchServerAnswer? _answer;
  String _asked = '';
  bool _loading = false;
  Object? _lastError;
  int _sequence = 0;
  Timer? _timer;
  String? _scopeKey;

  /// La última respuesta que llegó. Puede ser de una consulta anterior
  /// mientras llega la de ahora: [isCurrent] lo dice.
  GlobalSearchServerAnswer? get answer => _answer;

  bool get isLoading => _loading;
  Object? get lastError => _lastError;

  /// La respuesta publicada es de [text].
  bool isCurrent(String text) => _answer?.text == text.trim();

  /// Pregunta por [text], cuando se deje de teclear.
  void search(String text) {
    final asked = text.trim();
    if (asked == _asked && (_loading || isCurrent(asked))) return;
    _asked = asked;
    _timer?.cancel();
    final sequence = ++_sequence;
    if (asked.length < 2) {
      _loading = false;
      notifyListeners();
      return;
    }
    _loading = true;
    _lastError = null;
    notifyListeners();
    _timer = Timer(debounce, () => unawaited(_run(asked, sequence)));
  }

  /// Deja de esperar respuestas (se cerró el buscador).
  void cancel() {
    _timer?.cancel();
    _sequence++;
    _asked = '';
    _loading = false;
  }

  Future<void> _run(String text, int sequence) async {
    try {
      final result = await fetch(text);
      if (sequence != _sequence) return;
      _answer = result;
      _lastError = null;
    } catch (error) {
      if (sequence != _sequence) return;
      _lastError = error;
      debugPrint('[global-search] el servidor no contestó: $error');
    } finally {
      if (sequence == _sequence) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Una consulta directa, sin esperar ni publicar: la usan «N más» y las
  /// pruebas.
  Future<GlobalSearchServerAnswer> fetch(
    String text, {
    int limit = 8,
    GlobalSearchKind? onlyKind,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    final tenantId = await _tenants.getTenantId();
    if (userId == null || tenantId == null || tenantId.isEmpty) {
      throw StateError('Sin sesión o sin taller');
    }
    final scope = '$userId|$tenantId';
    if (_scopeKey != scope) {
      // Otra cuenta u otro taller: lo de antes no es de esta persona.
      _scopeKey = scope;
      _answer = null;
    }
    final serverKind =
        onlyKind == null ? null : globalSearchServerKind(onlyKind);
    final value = await _supabase.rpc<dynamic>(
      'global_search_v1',
      params: <String, dynamic>{
        'p_tenant_id': tenantId,
        'p_query': text,
        'p_limit': limit,
        if (serverKind != null) 'p_kinds': <String>[serverKind],
      },
    );
    if (_scopeKey != scope) throw StateError('Cambió la sesión');
    return parseGlobalSearchAnswer(text.trim(), value);
  }

  /// Lo que Claude leyó en [text], para esta persona en este taller, o
  /// `null` si no hay lectura o no contestó. Una frase ya preguntada no se
  /// vuelve a pagar: se recuerda mientras la app esté abierta.
  Future<GlobalSearchInterpretation?> interpret(
    String text,
    List<GlobalSearchEntry> destinations,
  ) async {
    final asked = text.trim();
    final userId = _supabase.auth.currentUser?.id;
    final tenantId = await _tenants.getTenantId();
    if (userId == null || tenantId == null || tenantId.isEmpty) return null;
    final key =
        '$userId|$tenantId|${GlobalSearchQuery.parse(asked).normalized}';
    if (_interpretations.containsKey(key)) return _interpretations[key];
    try {
      final response = await _supabase.functions.invoke(
        'global-search-interpret',
        body: <String, Object?>{
          'tenant_id': tenantId,
          'query': asked,
          'destinations': globalSearchInterpretCatalog(destinations),
        },
        headers: kSupabaseFunctionsRegionHeaders,
      );
      final result = parseGlobalSearchInterpretation(asked, response.data);
      if (_interpretations.length >= 60) {
        _interpretations.remove(_interpretations.keys.first);
      }
      _interpretations[key] = result;
      return result;
    } catch (error) {
      // Sin lectura el buscador sigue igual; no se guarda, se puede volver a
      // preguntar.
      debugPrint('[global-search] Claude no contestó: $error');
      return null;
    }
  }

  final Map<String, GlobalSearchInterpretation?> _interpretations =
      <String, GlobalSearchInterpretation?>{};

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// El nombre de cada clase en `global_search_v1`.
String? globalSearchServerKind(GlobalSearchKind kind) => switch (kind) {
      GlobalSearchKind.customer => 'customer',
      GlobalSearchKind.product => 'product',
      GlobalSearchKind.supplier => 'supplier',
      GlobalSearchKind.website => 'supplier',
      GlobalSearchKind.expense => 'expense',
      GlobalSearchKind.salesInvoice => 'sales_invoice',
      GlobalSearchKind.purchase => 'purchase',
      GlobalSearchKind.job => 'job',
      GlobalSearchKind.bike => 'bike',
      GlobalSearchKind.category => 'category',
      GlobalSearchKind.brand => 'brand',
      GlobalSearchKind.employee => 'employee',
      GlobalSearchKind.conversation => 'conversation',
      GlobalSearchKind.attachment => 'attachment',
      GlobalSearchKind.bank => 'bank',
      GlobalSearchKind.payment => 'payment',
      GlobalSearchKind.action => null,
      GlobalSearchKind.menu => null,
    };

/// Convierte la respuesta de `global_search_v1` en filas del buscador.
@visibleForTesting
GlobalSearchServerAnswer parseGlobalSearchAnswer(String text, dynamic value) {
  final root = value is Map ? Map<String, dynamic>.from(value) : const {};
  final kinds = root['kinds'] is Map
      ? Map<String, dynamic>.from(root['kinds'] as Map)
      : const <String, dynamic>{};
  final entries = <GlobalSearchEntry>[];
  final totals = <GlobalSearchKind, int>{};

  List<Map<String, dynamic>> rowsOf(String key) {
    final part = kinds[key];
    if (part is! Map) return const <Map<String, dynamic>>[];
    final rows = part['rows'];
    return <Map<String, dynamic>>[
      if (rows is List)
        for (final row in rows)
          if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  void total(String key, GlobalSearchKind kind) {
    final part = kinds[key];
    if (part is Map && part['total'] is num) {
      totals[kind] = (part['total'] as num).toInt();
    }
  }

  void add(GlobalSearchEntry? entry) {
    if (entry != null) entries.add(entry);
  }

  for (final row in rowsOf('customer')) {
    add(_customerEntry(row));
  }
  total('customer', GlobalSearchKind.customer);
  for (final row in rowsOf('product')) {
    add(globalSearchProductEntry(row));
  }
  total('product', GlobalSearchKind.product);
  var websites = 0;
  for (final row in rowsOf('supplier')) {
    add(globalSearchSupplierEntry(row));
    final site = globalSearchSupplierWebsiteEntry(row);
    if (site != null) {
      websites++;
      add(site);
    }
  }
  total('supplier', GlobalSearchKind.supplier);
  if (websites > 0) totals[GlobalSearchKind.website] = websites;
  for (final row in rowsOf('expense')) {
    add(globalSearchExpenseEntry(row));
  }
  total('expense', GlobalSearchKind.expense);
  for (final row in rowsOf('sales_invoice')) {
    add(_salesInvoiceEntry(row));
  }
  total('sales_invoice', GlobalSearchKind.salesInvoice);
  for (final row in rowsOf('purchase')) {
    add(_purchaseEntry(row));
  }
  total('purchase', GlobalSearchKind.purchase);
  for (final row in rowsOf('job')) {
    add(globalSearchJobEntry(row));
  }
  total('job', GlobalSearchKind.job);
  for (final row in rowsOf('bike')) {
    add(_bikeEntry(row));
  }
  total('bike', GlobalSearchKind.bike);
  for (final row in rowsOf('category')) {
    add(globalSearchCategoryEntry(row));
  }
  total('category', GlobalSearchKind.category);
  for (final row in rowsOf('brand')) {
    add(globalSearchBrandEntry(row));
  }
  total('brand', GlobalSearchKind.brand);
  for (final row in rowsOf('employee')) {
    add(_employeeEntry(row));
  }
  total('employee', GlobalSearchKind.employee);
  for (final row in rowsOf('conversation')) {
    add(globalSearchConversationEntry(
      row,
      counterpartyImageUrl: _text(row['counterparty_image_url']),
    ));
  }
  total('conversation', GlobalSearchKind.conversation);
  for (final row in rowsOf('attachment')) {
    add(globalSearchAttachmentEntry(row));
  }
  total('attachment', GlobalSearchKind.attachment);
  for (final row in rowsOf('bank')) {
    add(globalSearchBankEntry(row));
  }
  total('bank', GlobalSearchKind.bank);
  for (final row in rowsOf('payment')) {
    add(globalSearchPaymentEntry(row));
  }
  total('payment', GlobalSearchKind.payment);

  final corrected = root['corrected'];
  return GlobalSearchServerAnswer(
    text: text,
    entries: List<GlobalSearchEntry>.unmodifiable(entries),
    totals: Map<GlobalSearchKind, int>.unmodifiable(totals),
    finance: root['finance'] == true,
    corrected:
        corrected is String && corrected.trim().isNotEmpty ? corrected : null,
  );
}

String? _text(dynamic value) {
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

DateTime? _timestamp(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse('$value');
}

num? _number(dynamic value) {
  if (value is num) return value;
  if (value is String) return num.tryParse(value);
  return null;
}

int? _wholePesos(dynamic value) {
  final amount = _number(value);
  return amount?.abs().round();
}

String _money(num value) => ChileanUtils.formatCurrency(value.toDouble());

/// El RUT se teclea con puntos, sin puntos y a veces sin guion. Se indexan las
/// dos formas para que las tres maneras de escribirlo encuentren a la persona.
String? _compactIdentity(String? value) {
  if (value == null) return null;
  final compact = normalizeBikeFinderSearch(value).replaceAll(
    RegExp(r'[^a-z0-9]'),
    '',
  );
  return compact.isEmpty ? null : compact;
}

/// El estado de una pega llega en MAYÚSCULAS con guion bajo
/// (`ESPERANDO_REPUESTOS`, medido en producción). Se presenta como frase, que
/// es como se dice en el taller; no se traduce ni se reinterpreta.
String? _jobStatusLabel(String? status) {
  if (status == null || status.isEmpty) return null;
  final words = status.toLowerCase().replaceAll('_', ' ');
  return words[0].toUpperCase() + words.substring(1);
}

String _bikeLabel(Map<String, dynamic> row) {
  final parts = <String>[
    if (_text(row['brand']) != null) _text(row['brand'])!,
    if (_text(row['model']) != null) _text(row['model'])!,
  ];
  return parts.isEmpty ? 'Bicicleta' : parts.join(' ');
}

GlobalSearchEntry _customerEntry(Map<String, dynamic> row) {
  final name = _text(row['name']) ?? 'Cliente sin nombre';
  final rut = _text(row['rut']);
  final phone = _text(row['phone']);
  final city = _text(row['city']);
  final isActive = row['is_active'] != false;

  return GlobalSearchEntry(
    kind: GlobalSearchKind.customer,
    id: 'customer:${row['id']}',
    title: name,
    subtitle: <String>[
      if (rut != null) rut,
      if (phone != null) phone,
      if (city != null) city,
      if (!isActive) 'Inactivo',
    ].join(' · '),
    identifier: rut,
    otherKeys: <String>{
      if (phone != null) phone,
      // El celular se pega con y sin el 56 del país.
      if (_compactIdentity(phone) case final String compact
          when compact.length == 11 && compact.startsWith('56'))
        compact.substring(2),
    },
    imageUrl: _text(row['image_url']),
    route: '/clientes/${row['id']}',
    updatedAt: _timestamp(row['updated_at']),
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(name, weight: 135),
      BikeFinderSearchField(rut, weight: 130),
      BikeFinderSearchField(_compactIdentity(rut), weight: 130),
      BikeFinderSearchField(phone, weight: 128),
      BikeFinderSearchField(_compactIdentity(phone), weight: 128),
      BikeFinderSearchField(city, weight: 60),
    ],
  );
}

@visibleForTesting
GlobalSearchEntry globalSearchProductEntry(Map<String, dynamic> row) {
  final name = _text(row['name']) ?? 'Producto sin nombre';
  final sku = _text(row['sku']);
  final barcode = _text(row['barcode']);
  final brand = _text(row['brand']);
  final model = _text(row['model']);
  final category = _text(row['category_name']);
  final isService = row['is_service'] == true;
  final isActive = row['is_active'] != false;
  final stock = row['stock_quantity'];

  return GlobalSearchEntry(
    kind: GlobalSearchKind.product,
    id: 'product:${row['id']}',
    title: name,
    subtitle: <String>[
      if (sku != null) 'SKU $sku',
      if (category != null) category,
      if (!isService && stock is num) _stockLabel(stock),
      if (isService) 'Servicio',
      if (!isActive) 'Inactivo',
    ].join(' · '),
    identifier: sku,
    otherKeys: <String>{if (barcode != null) barcode},
    // La variante optimizada primero: es la misma preferencia de la tienda y
    // acá se dibuja a 26 px, donde la grande no aporta nada y pesa.
    imageUrl: _text(row['image_url_optimized']) ?? _text(row['image_url']),
    icon: isService ? Icons.handyman_outlined : null,
    route: '/inventory/products/${row['id']}/edit',
    updatedAt: _timestamp(row['updated_at']),
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(name, weight: 135),
      BikeFinderSearchField(sku, weight: 140),
      BikeFinderSearchField(barcode, weight: 130),
      BikeFinderSearchField(brand, weight: 100),
      BikeFinderSearchField(model, weight: 100),
      BikeFinderSearchField(category, weight: 70),
    ],
  );
}

String _stockLabel(num stock) {
  if (stock <= 0) return 'Sin stock';
  if (stock == 1) return '1 en stock';
  return '${stock.toStringAsFixed(0)} en stock';
}

/// Una marca como resultado: abre su página, con sus productos, quién la trae,
/// los archivos que la nombran y los trabajos donde se usó (2026-11-15).
///
/// La segunda línea usa las cifras de la lista de Marcas
/// (`brand_directory_v1`): lo que guarda y quién la trae.
@visibleForTesting
GlobalSearchEntry globalSearchBrandEntry(Map<String, dynamic> row) {
  final brand = BrandDirectoryEntry.fromJson(row);
  final supplier = brand.supplier;
  // Como un proveedor retirado: se sigue encontrando, detrás de las activas.
  int weight(int base) => brand.isActive ? base : base * 60 ~/ 100;

  return GlobalSearchEntry(
    kind: GlobalSearchKind.brand,
    id: 'brand:${brand.id}',
    title: brand.name,
    subtitle: <String>[
      'Marca',
      if (brand.products == 0)
        'sin productos'
      else ...<String>[
        _countLabel(brand.products, 'producto'),
        if (brand.inStock > 0) '${brand.inStock} con stock',
      ],
      if (supplier != null)
        brand.otherSuppliers > 0
            ? '${supplier.name} y ${brand.otherSuppliers} más'
            : supplier.name,
      if (!brand.isActive) 'Inactiva',
    ].join(' · '),
    imageUrl: brand.logoUrl,
    route: '/inventory/brands/${brand.id}',
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(brand.name, weight: weight(135)),
      // Quién la trae es contexto, no su nombre: «ciclex» muestra primero
      // al proveedor y después las marcas que trae.
      BikeFinderSearchField(supplier?.name, weight: weight(60)),
    ],
  );
}

/// Una categoría del inventario, que abre lo que guarda.
///
/// **Abrir una categoría es ver sus productos**, en la lista de inventario
/// filtrada por ella y sus subcategorías. Una categoría de sólo servicios abre
/// la lista de servicios, porque en la de productos estaría vacía.
///
/// **La segunda línea dice dónde está y cuánto guarda**: «Componentes / Ruedas
/// · 122 productos». La cuenta la hace el servidor como la hace la lista al
/// abrirla —activos, con sus subcategorías y sin los componentes de un juego—,
/// así que el número que promete es el que se ve.
@visibleForTesting
GlobalSearchEntry globalSearchCategoryEntry(Map<String, dynamic> row) {
  final id = _text(row['id']) ?? '';
  final name = _text(row['name']) ?? 'Categoría sin nombre';
  final parentPath = _text(row['parent_path']);
  final productCount = _number(row['product_count'])?.toInt() ?? 0;
  final serviceCount = _number(row['service_count'])?.toInt() ?? 0;
  final servicesOnly = serviceCount > 0 && productCount == 0;

  return GlobalSearchEntry(
    kind: GlobalSearchKind.category,
    id: 'category:$id',
    title: name,
    subtitle: <String>[
      if (parentPath != null) parentPath,
      if (productCount > 0) _countLabel(productCount, 'producto'),
      if (serviceCount > 0) _countLabel(serviceCount, 'servicio'),
      if (productCount == 0 && serviceCount == 0) 'Sin productos',
    ].join(' · '),
    imageUrl: _text(row['image_url']),
    route: Uri(
      path: servicesOnly ? '/inventory/services' : '/inventory/products',
      queryParameters: <String, String>{'category': id},
    ).toString(),
    updatedAt: _timestamp(row['updated_at']),
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(name, weight: 135),
      // Dónde está pesa como contexto, no como nombre.
      BikeFinderSearchField(parentPath, weight: 60),
    ],
  );
}

String _countLabel(int count, String singular) =>
    count == 1 ? '1 $singular' : '$count ${singular}s';

/// La fecha corta de un documento: «15 dic», y con el año si no es éste.
String _dateLabel(DateTime value) {
  final local = shopTime(value);
  final now = shopTime(DateTime.now());
  final day = '${local.day} ${_monthsEs[local.month - 1]}';
  return local.year == now.year ? day : '$day ${local.year}';
}

GlobalSearchEntry _salesInvoiceEntry(Map<String, dynamic> row) {
  final number = _text(row['invoice_number']) ?? 'Factura';
  final customer = _text(row['customer_name']);
  final rawStatus = _text(row['status']);
  final status =
      rawStatus == null ? null : vinabikeDocumentStatusLabel(rawStatus);
  final total = _number(row['total']);
  final balance = _number(row['balance']);
  final date = _timestamp(row['date']);
  final owes = balance != null &&
      balance > 0 &&
      rawStatus != 'cancelled' &&
      rawStatus != 'draft';

  return GlobalSearchEntry(
    kind: GlobalSearchKind.salesInvoice,
    id: 'sales_invoice:${row['id']}',
    title: number,
    emphasis: total == null ? null : _money(total),
    subtitle: <String>[
      if (customer != null) customer,
      if (date != null) _dateLabel(date),
      if (owes) 'Por cobrar ${_money(balance)}' else if (status != null) status,
    ].join(' · '),
    identifier: number,
    isDocument: true,
    amount: _wholePesos(total),
    occurredAt: date,
    route: '/sales/invoices/${row['id']}',
    updatedAt: _timestamp(row['updated_at']) ?? date,
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(number, weight: 140),
      BikeFinderSearchField(customer, weight: 115),
      BikeFinderSearchField(_text(row['customer_rut']), weight: 120),
      BikeFinderSearchField(_compactIdentity(_text(row['customer_rut'])),
          weight: 120),
    ],
  );
}

GlobalSearchEntry _purchaseEntry(Map<String, dynamic> row) {
  final number = _text(row['invoice_number']) ?? 'Documento de compra';
  final supplier = _text(row['supplier_name']);
  final supplierNumber = _text(row['supplier_invoice_number']);
  final rawStatus = _text(row['status']);
  final status =
      rawStatus == null ? null : vinabikeDocumentStatusLabel(rawStatus);
  final total = _number(row['total']);
  final balance = _number(row['balance']);
  final date = _timestamp(row['date']);
  final owes = balance != null &&
      balance > 0 &&
      rawStatus != 'cancelled' &&
      rawStatus != 'draft';

  return GlobalSearchEntry(
    kind: GlobalSearchKind.purchase,
    id: 'purchase_invoice:${row['id']}',
    title: number,
    emphasis: total == null ? null : _money(total),
    subtitle: <String>[
      if (supplier != null) supplier,
      if (supplierNumber != null && supplierNumber != number)
        'Doc. $supplierNumber',
      if (date != null) _dateLabel(date),
      if (owes) 'Por pagar ${_money(balance)}' else if (status != null) status,
    ].join(' · '),
    identifier: number,
    otherKeys: <String>{if (supplierNumber != null) supplierNumber},
    isDocument: true,
    amount: _wholePesos(total),
    occurredAt: date,
    route: '/purchases/${row['id']}',
    updatedAt: _timestamp(row['updated_at']) ?? date,
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(number, weight: 140),
      BikeFinderSearchField(supplier, weight: 120),
      BikeFinderSearchField(supplierNumber, weight: 125),
    ],
  );
}

/// Un gasto, con lo que se busca de él a la vista: cuánto, cuál, a quién,
/// cuándo y si está pagado (2026-12-18).
///
/// **El título dice qué fue.** Las notas cuando dicen algo; cuando son la
/// categoría de nuevo («Gasto Arriendo») o no hay, la categoría y el mes:
/// «Arriendo · diciembre 2026». Los arriendos de cada mes con el mismo título
/// no se distinguen; con el mes, sí.
@visibleForTesting
GlobalSearchEntry globalSearchExpenseEntry(Map<String, dynamic> row) {
  final number = _text(row['expense_number']);
  final notes = _text(row['notes']);
  final category = _text(row['category_name']);
  final counterparty = _text(row['supplier_name']);
  final total = _number(row['total_amount']);
  final balance = _number(row['balance']);
  final paid = _text(row['payment_status']) == 'paid';
  final date = _timestamp(row['issue_date']);

  final genericNotes = notes == null ||
      (category != null &&
          normalizeBikeFinderSearch(notes)
                  .replaceFirst(RegExp(r'^gasto\s+'), '') ==
              normalizeBikeFinderSearch(category));
  final String title;
  if (!genericNotes) {
    title = notes;
  } else if (date != null) {
    final local = shopTime(date);
    title = '${category ?? 'Gasto'} · ${_monthsLong[local.month - 1]} '
        '${local.year}';
  } else {
    title = category ?? number ?? 'Gasto';
  }

  return GlobalSearchEntry(
    kind: GlobalSearchKind.expense,
    id: 'expense:${row['id']}',
    title: title,
    emphasis: total == null ? null : _money(total),
    // El estado antes que la contraparte: en un teléfono la línea se corta,
    // y «Pagado» importa más que repetir a quién.
    subtitle: <String>[
      if (number != null) number,
      if (date != null) _dateLabel(date),
      if (paid)
        'Pagado'
      else if (balance != null && balance > 0)
        'Por pagar ${_money(balance)}'
      else
        'Pendiente',
      if (counterparty != null) counterparty,
    ].join(' · '),
    identifier: number,
    otherKeys: <String>{
      if (_text(row['document_number']) case final String document) document,
    },
    isDocument: true,
    amount: _wholePesos(total),
    occurredAt: date,
    route: '/accounting/expenses/${row['id']}',
    updatedAt: _timestamp(row['updated_at']) ?? date,
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(number, weight: 140),
      BikeFinderSearchField(counterparty, weight: 120),
      BikeFinderSearchField(notes, weight: 110),
      BikeFinderSearchField(category, weight: 100),
      BikeFinderSearchField(_text(row['document_number']), weight: 120),
    ],
  );
}

/// Un movimiento de la cartola. Sólo sale cuando se pide —un monto,
/// «banco», «transferencia»—: conciliado, lo representa su documento.
///
/// Abre el documento con que se concilió, que es donde se sigue el trabajo;
/// sin conciliar, la conciliación.
@visibleForTesting
GlobalSearchEntry globalSearchBankEntry(Map<String, dynamic> row) {
  final description = _text(row['description']) ?? 'Movimiento';
  final amount = _number(row['amount']);
  final debit = _text(row['direction']) == 'debit';
  final date = _timestamp(row['booking_date']);
  final target = row['target'] is Map
      ? Map<String, dynamic>.from(row['target'] as Map)
      : null;
  final targetLabel = _text(target?['label']);
  final targetKind = _text(target?['kind']);
  final expenseId = _text(target?['expense_id']);
  final targetId = _text(target?['id']);

  final route = switch (targetKind) {
    'expense' ||
    'expense_payment' when expenseId != null =>
      '/accounting/expenses/$expenseId',
    'sales_payment' when targetId != null => '/sales/payments/$targetId',
    'purchase_payment' when targetId != null => '/purchases/payments/$targetId',
    _ => '/accounting/bank-reconciliation',
  };

  return GlobalSearchEntry(
    kind: GlobalSearchKind.bank,
    id: 'bank_row:${row['id']}',
    title: bankMovementTitle(description),
    emphasis:
        amount == null ? null : '${debit ? '−' : '+'}${_money(amount.abs())}',
    subtitle: <String>[
      if (date != null) _dateLabel(date),
      if (targetLabel != null)
        'Conciliado con $targetLabel'
      else if (target != null)
        'Conciliado'
      else
        'Sin conciliar',
    ].join(' · '),
    amount: _wholePesos(amount),
    occurredAt: date,
    route: route,
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(description, weight: 120),
      BikeFinderSearchField(_text(row['counterparty_observed']), weight: 120),
      BikeFinderSearchField(_text(row['document_number']), weight: 110),
      BikeFinderSearchField(targetLabel, weight: 100),
    ],
  );
}

/// La glosa del banco, legible: «APP-TRASPASO A:Paula Ejemplo» →
/// «Traspaso a Paula Ejemplo». Sólo se toca el prefijo del canal y la
/// primera palabra: los nombres quedan como vienen.
String bankMovementTitle(String description) {
  var text = description
      .replaceFirst(
          RegExp(r'^(app|web|cajero)\s*-\s*', caseSensitive: false), '')
      .replaceAllMapped(RegExp(r'\b(A|DE):\s*', caseSensitive: false),
          (m) => '${m.group(1)!.toLowerCase()} ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.isEmpty) return description;
  final space = text.indexOf(' ');
  final first = space < 0 ? text : text.substring(0, space);
  if (first.length > 2 && first == first.toUpperCase()) {
    final fixed = first[0] + first.substring(1).toLowerCase();
    text = space < 0 ? fixed : '$fixed${text.substring(space)}';
  }
  return text;
}

/// Un pago de una venta o de una compra. Los de un gasto se leen en el gasto.
@visibleForTesting
GlobalSearchEntry globalSearchPaymentEntry(Map<String, dynamic> row) {
  final sales = _text(row['side']) == 'sales';
  final document = _text(row['document_number']);
  final counterparty = _text(row['counterparty']);
  final method = _text(row['method']);
  final amount = _number(row['amount']);
  final date = _timestamp(row['date']);
  final id = _text(row['id']);

  return GlobalSearchEntry(
    kind: GlobalSearchKind.payment,
    id: '${sales ? 'sales' : 'purchase'}_payment:$id',
    title:
        '${sales ? 'Cobro' : 'Pago'}${document == null ? '' : ' · $document'}',
    emphasis: amount == null ? null : _money(amount),
    subtitle: <String>[
      if (counterparty != null) counterparty,
      if (method != null) method,
      if (date != null) _dateLabel(date),
    ].join(' · '),
    amount: _wholePesos(amount),
    occurredAt: date,
    route: sales ? '/sales/payments/$id' : '/purchases/payments/$id',
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(document, weight: 130),
      BikeFinderSearchField(counterparty, weight: 120),
      BikeFinderSearchField(_text(row['reference']), weight: 100),
      BikeFinderSearchField(method, weight: 70),
    ],
  );
}

/// Un trabajo: su número, el cliente y **todas** sus bicicletas. Una pega con
/// dos bicicletas se encuentra por cualquiera de las dos
/// (`mechanic_job_bikes`), no sólo por la que quedó en `bike_id`.
@visibleForTesting
GlobalSearchEntry globalSearchJobEntry(Map<String, dynamic> row) {
  final number = _text(row['job_number']) ?? 'Trabajo';
  final customer = _text(row['customer_name']);
  final bikes = _text(row['bike_labels']) ?? _text(row['bike_label']);
  final request = _text(row['client_request']);
  final status = _jobStatusLabel(_text(row['status']));

  return GlobalSearchEntry(
    kind: GlobalSearchKind.job,
    id: 'mechanic_job:${row['id']}',
    title: number,
    subtitle: <String>[
      if (customer != null) customer,
      if (bikes != null) bikes,
      if (status != null) status,
    ].join(' · '),
    identifier: number,
    isDocument: true,
    route: '/taller/pegas/${row['id']}',
    updatedAt: _timestamp(row['updated_at']),
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(number, weight: 140),
      BikeFinderSearchField(customer, weight: 120),
      BikeFinderSearchField(bikes, weight: 110),
      BikeFinderSearchField(request, weight: 75),
    ],
  );
}

GlobalSearchEntry _bikeEntry(Map<String, dynamic> row) {
  final label = _bikeLabel(row);
  final owner = _text(row['owner_name']);
  final serial = _text(row['serial_number']);
  final color = _text(row['color']);

  // Una bicicleta se abre dentro de la ficha de su dueño, en la pestaña de
  // bicicletas: es donde ya vive en este ERP.
  final route = Uri(
    path: '/clientes/${row['customer_id']}',
    queryParameters: <String, String>{
      'tab': 'bicicletas',
      'bike_id': '${row['id']}',
    },
  ).toString();

  return GlobalSearchEntry(
    kind: GlobalSearchKind.bike,
    id: 'bike:${row['id']}',
    title: label,
    subtitle: <String>[
      if (owner != null && owner.isNotEmpty) owner,
      if (serial != null) 'Serie $serial',
      if (color != null) color,
    ].join(' · '),
    identifier: serial,
    otherKeys: <String>{
      if (_text(row['qr_code']) case final String qr) qr,
    },
    route: route,
    updatedAt: _timestamp(row['updated_at']),
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(label, weight: 125),
      BikeFinderSearchField(owner, weight: 118),
      BikeFinderSearchField(serial, weight: 135),
      BikeFinderSearchField(_text(row['qr_code']), weight: 135),
      BikeFinderSearchField(color, weight: 65),
    ],
  );
}

/// Un proveedor, y para quien ve finanzas, **lo que se le ha pagado**: «12
/// gastos · $1.234.567». Los gastos se le cuentan por su vínculo y también por
/// el nombre exacto de la contraparte, porque los que llegaron por la cartola
/// traen sólo el nombre (la mayoría de los arriendos, 2026-12-18).
@visibleForTesting
GlobalSearchEntry globalSearchSupplierEntry(Map<String, dynamic> row) {
  final name = _text(row['name']) ?? 'Proveedor';
  final rut = _text(row['rut']);
  final trade = _text(row['trade_name']);
  final legal = _text(row['legal_name']);
  final isActive = row['is_active'] != false;
  // Los alias son nombres del registro, no sinónimos inventados: cuando dos
  // fichas del mismo proveedor se unifican, el nombre de la que se retira
  // queda como alias de la que sigue, y buscarlo tiene que llevar a ella.
  final aliases = <String>[
    for (final alias in (row['aliases'] as List?) ?? const <Object?>[])
      if (_text(alias) case final String value) value,
  ];
  // La ficha retirada no le gana a la que la absorbió.
  int weight(int base) => isActive ? base : base * 60 ~/ 100;

  final money = _supplierMoney(row);

  return GlobalSearchEntry(
    kind: GlobalSearchKind.supplier,
    id: 'supplier:${row['id']}',
    title: name,
    emphasis: money?.$1,
    subtitle: <String>[
      'Proveedor',
      if (money?.$2 case final String detail) detail,
      if (money == null && rut != null) rut,
      if (money == null && trade != null && trade != name) trade,
      if (!isActive) 'Inactivo',
    ].join(' · '),
    identifier: rut,
    imageUrl: _text(row['image_url']),
    route: '/purchases/suppliers/${row['id']}',
    updatedAt: _timestamp(row['updated_at']),
    alsoNamed: aliases.toSet(),
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(name, weight: weight(135)),
      for (final alias in aliases)
        BikeFinderSearchField(alias, weight: weight(130)),
      BikeFinderSearchField(trade, weight: weight(120)),
      BikeFinderSearchField(legal, weight: weight(110)),
      BikeFinderSearchField(rut, weight: weight(125)),
      BikeFinderSearchField(_compactIdentity(rut), weight: weight(125)),
    ],
  );
}

/// «9 compras · $456.789», y aparte «último 26 nov · al día».
(String, String)? _supplierMoney(Map<String, dynamic> row) {
  Map<String, dynamic>? part(String key) =>
      row[key] is Map ? Map<String, dynamic>.from(row[key] as Map) : null;
  final purchases = part('purchases');
  final expenses = part('expenses');
  if (purchases == null && expenses == null) return null;

  final counts = <String>[];
  var pending = 0.0;
  DateTime? last;
  void read(Map<String, dynamic>? source, String singular, String plural) {
    final count = _number(source?['count'])?.toInt() ?? 0;
    if (count == 0) return;
    final total = _number(source?['total']) ?? 0;
    counts.add('$count ${count == 1 ? singular : plural} · ${_money(total)}');
    pending += (_number(source?['pending']) ?? 0).toDouble();
    final when = _timestamp(source?['last']);
    if (when != null && (last == null || when.isAfter(last!))) last = when;
  }

  read(purchases, 'compra', 'compras');
  read(expenses, 'gasto', 'gastos');
  if (counts.isEmpty) return null;
  final lastSeen = last;
  return (
    counts.join(' · '),
    <String>[
      if (pending > 0) 'debe ${_money(pending)}' else 'al día',
      if (lastSeen != null) 'último ${_dateLabel(lastSeen)}',
    ].join(' · '),
  );
}

/// Convierte una fila de `messaging_attachments` en un resultado abrible.
///
/// Devuelve `null` cuando la fila no alcanza para abrir nada: sin ruta de
/// almacenamiento no hay archivo que mostrar.
///
/// También la usa la página de una marca («Archivos recibidos», 2026-11-15):
/// `brand_page_v1` devuelve las filas con esta misma forma, para que un archivo
/// se nombre con las mismas palabras en los dos lugares.
GlobalSearchEntry? globalSearchAttachmentEntry(Map<String, dynamic> row) {
  final path = _text(row['storage_path']);
  final name = _text(row['original_filename']);
  if (path == null || name == null) return null;

  final conversation = _firstMap(row['conversations']);
  final counterparty = _text(conversation?['title']);
  final channel = _text(conversation?['channel']);
  final person = _conversationPersonName(conversation);
  final extension =
      (_text(row['extension']) ?? name.split('.').last).toLowerCase();
  final attachedAt = _timestamp(row['attached_at']);

  // **La pista nombra la conversación entera, no sólo la empresa**: «Ciclex
  // · Pedro Ejemplo», igual que el encabezado del chat.
  final origin = <String>[
    if (counterparty != null) counterparty,
    if (person != null && person != counterparty) person,
    if (channel != null)
      ConversationChannelPresentation.shortLabelForChannel(channel),
  ].join(' · ');

  return GlobalSearchEntry(
    kind: GlobalSearchKind.attachment,
    id: 'attachment:${row['id']}',
    title: name,
    subtitle: <String>[
      if (origin.isNotEmpty) origin,
      if (attachedAt != null) _dateLabel(attachedAt),
    ].join(' · '),
    route: '/chat',
    icon: _attachmentIcon(extension),
    updatedAt: attachedAt,
    occurredAt: attachedAt,
    fromServer: true,
    attachment: GlobalSearchAttachment(
      storagePath: path,
      fileName: name,
      extension: extension,
      contentType:
          _text(row['declared_mime_type']) ?? 'application/octet-stream',
      origin: origin.isEmpty ? 'Conversación' : origin,
      sizeBytes:
          row['size_bytes'] is num ? (row['size_bytes'] as num).toInt() : null,
    ),
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(name, weight: 135),
      // De quién vino pesa como campo y **no** como nombre: el archivo no se
      // llama Pedro, viene de Pedro.
      BikeFinderSearchField(counterparty, weight: 110),
      BikeFinderSearchField(person, weight: 110),
      BikeFinderSearchField(extension, weight: 70),
    ],
  );
}

/// `http:`, `mailto:`, `ftp:`… cualquier esquema al principio.
final RegExp _schemePrefix =
    RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false);

/// Un dominio de verdad: etiquetas alfanuméricas separadas por puntos.
final RegExp _hostShape = RegExp(
  r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$',
);

bool _looksLikeHost(String host) => _hostShape.hasMatch(host.toLowerCase());

/// El sitio web de un proveedor, como una fila que se puede abrir en un
/// espacio nuevo, como una pestaña.
///
/// `null` cuando el proveedor no tiene sitio, o cuando lo que tiene no es una
/// dirección que se pueda abrir.
@visibleForTesting
GlobalSearchEntry? globalSearchSupplierWebsiteEntry(Map<String, dynamic> row) {
  final name = _text(row['name']);
  final website = _text(row['website']);
  if (name == null || website == null) return null;

  // **Un esquema se detecta por los dos puntos, no por `://`.** `mailto:x@y.cl`
  // no trae `//`, así que anteponerle `https://` lo convertía en una dirección
  // válida a otro anfitrión.
  final hasScheme = _schemePrefix.hasMatch(website);
  final url = hasScheme ? website : 'https://$website';
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!_looksLikeHost(uri.host)) return null;

  // El dominio sin `www.` es como se lee y como se teclea.
  final host = uri.host.startsWith('www.') ? uri.host.substring(4) : uri.host;

  return GlobalSearchEntry(
    kind: GlobalSearchKind.website,
    id: 'supplier_website:${row['id']}',
    title: 'Sitio web de $name',
    subtitle: host,
    route: url,
    browserUrl: url,
    imageUrl: _text(row['image_url']),
    updatedAt: _timestamp(row['updated_at']),
    fromServer: true,
    // Responde al nombre del proveedor y a su dominio: las dos maneras en que
    // alguien lo pide.
    alsoNamed: <String>{name, host},
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(name, weight: 130),
      BikeFinderSearchField(host, weight: 125),
      const BikeFinderSearchField('sitio web pagina catalogo', weight: 60),
    ],
  );
}

/// Convierte una conversación en un resultado que se abre en su hilo.
///
/// **Un hilo responde a más de un nombre.** Se titula con la empresa —el chat
/// de Ciclex se llama «Ciclex»— pero en el taller se pide por la persona
/// con la que uno habla. Ese nombre ya está en el registro (el vínculo de
/// WhatsApp y la ficha del contacto) y entra como nombre de la fila.
///
/// Devuelve `null` cuando la fila no alcanza para abrir un hilo.
@visibleForTesting
GlobalSearchEntry? globalSearchConversationEntry(
  Map<String, dynamic> row, {
  String? counterpartyImageUrl,
}) {
  final id = _text(row['id']);
  if (id == null) return null;

  final binding = _firstMap(row['whatsapp_conversation_bindings']);
  final supplierContact =
      binding == null ? null : _firstMap(binding['supplier_contacts']);

  final contact = _conversationPersonName(row);
  final phone = _text(binding?['external_phone_number']);
  final channel = _text(row['channel']);
  final channelLabel =
      ConversationChannelPresentation.shortLabelForChannel(channel);
  final lastMessageAt = _timestamp(row['last_message_at']);

  // Un hilo sin título se llama como la persona; sin ninguno de los dos, por su
  // canal — que es lo único cierto que queda.
  final title =
      _text(row['title']) ?? contact ?? 'Conversación · $channelLabel';

  final normalizedTitle = normalizeBikeFinderSearch(title);
  final showsContact =
      contact != null && normalizeBikeFinderSearch(contact) != normalizedTitle;

  return GlobalSearchEntry(
    kind: GlobalSearchKind.conversation,
    id: 'conversation:$id',
    title: title,
    // El número **es** el identificador del hilo: así lo encuentra quien pega
    // «+56 9 1234 5678» desde WhatsApp.
    identifier: phone,
    subtitle: <String>[
      if (showsContact) contact,
      channelLabel,
      if (lastMessageAt != null) _dateLabel(lastMessageAt),
    ].join(' · '),
    route: Uri(
      path: '/chat',
      queryParameters: <String, String>{'conversation': id},
    ).toString(),
    conversationId: id,
    // Proveedores y clientes son dos bandejas distintas.
    toolbarTool: _text(row['counterparty_type']) == 'supplier'
        ? ToolbarTool.supplierMessages
        : ToolbarTool.messages,
    icon: ConversationChannelPresentation.iconForChannel(channel),
    imageUrl: counterpartyImageUrl,
    updatedAt: lastMessageAt,
    fromServer: true,
    alsoNamed: <String>{if (contact != null) contact},
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(title, weight: 135),
      // La persona pesa como el título porque **es** el otro nombre del hilo.
      BikeFinderSearchField(contact, weight: 132),
      BikeFinderSearchField(phone, weight: 120),
      BikeFinderSearchField(_compactIdentity(phone), weight: 120),
      BikeFinderSearchField(_text(supplierContact?['role']), weight: 70),
      BikeFinderSearchField(_text(row['counterparty_type']), weight: 55),
      BikeFinderSearchField(channelLabel, weight: 55),
    ],
  );
}

/// Con quién se habla en esa conversación, si se sabe.
///
/// El nombre de la ficha del contacto manda sobre el del perfil de WhatsApp.
String? _conversationPersonName(Map<String, dynamic>? conversation) {
  final binding = _firstMap(conversation?['whatsapp_conversation_bindings']);
  if (binding == null) return null;
  return _text(_firstMap(binding['supplier_contacts'])?['name']) ??
      _text(binding['contact_name']);
}

/// PostgREST devuelve un embed uno-a-muchos como lista y uno-a-uno como mapa.
/// Se aceptan las dos formas.
Map<String, dynamic>? _firstMap(dynamic value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  if (value is List) {
    for (final item in value) {
      if (item is Map) return Map<String, dynamic>.from(item);
    }
  }
  return null;
}

const List<String> _monthsEs = <String>[
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];

const List<String> _monthsLong = <String>[
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', //
  'septiembre', 'octubre', 'noviembre', 'diciembre',
];

IconData _attachmentIcon(String extension) => switch (extension) {
      'pdf' => Icons.picture_as_pdf_outlined,
      'jpg' ||
      'jpeg' ||
      'png' ||
      'gif' ||
      'webp' ||
      'heic' =>
        Icons.image_outlined,
      'xlsx' || 'xls' || 'csv' => Icons.table_chart_outlined,
      'doc' || 'docx' => Icons.article_outlined,
      _ => Icons.insert_drive_file_outlined,
    };

GlobalSearchEntry _employeeEntry(Map<String, dynamic> row) {
  final name = <String>[
    if (_text(row['first_name']) != null) _text(row['first_name'])!,
    if (_text(row['last_name']) != null) _text(row['last_name'])!,
  ].join(' ');
  final role = _text(row['job_title']);
  final number = _text(row['employee_number']);

  return GlobalSearchEntry(
    kind: GlobalSearchKind.employee,
    id: 'employee:${row['id']}',
    title: name.isEmpty ? 'Persona del equipo' : name,
    subtitle: <String>[
      if (role != null) role,
      if (_text(row['status']) != null) _text(row['status'])!,
    ].join(' · '),
    identifier: number,
    route: '/hr/employees/${row['id']}',
    updatedAt: _timestamp(row['updated_at']),
    fromServer: true,
    fields: <BikeFinderSearchField>[
      BikeFinderSearchField(name, weight: 135),
      BikeFinderSearchField(role, weight: 90),
      BikeFinderSearchField(number, weight: 120),
    ],
  );
}
