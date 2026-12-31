import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../../../shared/utils/shop_time.dart';
import '../models/bikeshop_models.dart';
import 'chat_review_service.dart' show chatReviewMoney;
import 'job_diagnosis_gaps.dart' show JobDiagnosisGapService;
import 'job_line_approvals.dart' show JobLineApprovalService;

/// Por qué una línea que salió de un trabajo cuenta como pendiente
/// (`bike_pending_work_v1`, 20261217110000).
enum BikePendingBasis {
  /// Alguien marcó «No aceptó».
  declined('declined'),

  /// Iba en el presupuesto que se envió.
  sent('sent'),

  /// El cliente la había aprobado.
  approved('approved'),

  /// La encontró el diagnóstico y salió antes de ofrecerla.
  job('job'),

  /// Lo pide el diagnóstico y nadie lo puso (20261217160000).
  sheet('sheet');

  const BikePendingBasis(this.code);

  final String code;

  static BikePendingBasis fromCode(Object? code) {
    for (final basis in values) {
      if (basis.code == code) return basis;
    }
    return BikePendingBasis.job;
  }
}

/// Con qué se resuelve algo que pide el diagnóstico: un producto o servicio
/// del catálogo, con lo que queda en stock.
@immutable
class JobDiagnosisOption {
  const JobDiagnosisOption({
    required this.productId,
    required this.name,
    required this.price,
    this.stock,
    this.service = false,
    this.offer = false,
  });

  final String productId;
  final String name;
  final double price;

  /// Nulo en un servicio.
  final int? stock;
  final bool service;

  /// La ficha del producto y la de la bici coinciden en todo lo que importa.
  final bool offer;

  static JobDiagnosisOption? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['product_id']?.toString() ?? '';
    final name = raw['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    return JobDiagnosisOption(
      productId: id,
      name: name,
      price: double.tryParse(raw['price']?.toString() ?? '') ?? 0,
      stock: int.tryParse(raw['stock']?.toString() ?? ''),
      service: raw['service'] == true,
      offer: raw['offer'] == true,
    );
  }
}

/// Lo que el diagnóstico pide y no tiene línea: qué pieza, de qué bici del
/// trabajo, y cómo se busca lo que la resuelve.
class BikePendingGap {
  const BikePendingGap({
    required this.key,
    this.jobBikeId,
    this.search,
    this.service = false,
    this.side = 'none',
    this.install = 0,
    this.asked,
    this.best,
    this.about,
  });

  /// `pads:brakes`, `chain:chain`.
  final String key;

  /// Nulo en un trabajo que todavía no se guarda.
  final String? jobBikeId;

  /// `patin freno`.
  final String? search;

  /// Se resuelve con un servicio; en falso, con un repuesto.
  final bool service;

  /// `front`, `rear`, o `none` si son los dos o no tiene lado.
  final String side;

  /// Lo que se suma a cada repuesto por ponerlo (20261223170000). Cero si una
  /// línea del trabajo ya lo hace.
  final double install;

  /// Lo escribió el cliente en su pedido: `change`, `service`, `review` o
  /// `full`. Nulo si lo pide la hoja (20261223190000).
  final String? asked;

  /// Lo que se agrega de un toque: el servicio que nombra su pedido, o el
  /// repuesto que calza por ficha y está en la bodega.
  final JobDiagnosisOption? best;

  /// Desde cuánto, cuando el repuesto hay que elegirlo.
  final double? about;

  /// Pidió cambiar o hacer algo: tiene precio sin revisar la bici antes.
  bool get wanted => asked == 'change' || asked == 'service';

  /// Lo que cuesta una, puesta. Nulo si nadie lo sabe todavía.
  double? get price => switch (best) {
        final best? => priceWith(best),
        null => about == null ? null : about! + install,
      };

  /// Lo que costaría una con [option], puesta.
  double priceWith(JobDiagnosisOption option) =>
      option.price + (option.service ? 0 : install);

  /// El precio trae la instalación del repuesto.
  bool get installed => install > 0 && price != null && best?.service != true;

  static BikePendingGap? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    if (key == null) return null;
    return BikePendingGap(
      key: key,
      jobBikeId: _text(raw['job_bike_id']),
      search: _text(raw['search']),
      service: raw['service'] == true,
      side: _text(raw['side']) ?? 'none',
      install: double.tryParse(raw['install']?.toString() ?? '') ?? 0,
      asked: _text(raw['asked']),
      best: JobDiagnosisOption.fromMap(raw['best']),
      about: double.tryParse(raw['about']?.toString() ?? ''),
    );
  }
}

/// Un trabajo que le falta a una bicicleta: se sacó de un presupuesto, el
/// trabajo se canceló, o lo pidió el diagnóstico, y nadie lo hizo después.
class BikePendingWork {
  const BikePendingWork({
    required this.itemId,
    required this.jobId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.line,
    this.declinedId,
    this.jobNumber,
    this.bikeId,
    this.sameJob = false,
    this.basis = BikePendingBasis.sent,
    this.detail,
    this.offeredUnitPrice,
    this.total,
    this.reason,
    this.note,
    this.leftAt,
    this.gap,
  });

  /// La fila que guardó la salida. Nula cuando la línea sigue en un trabajo
  /// cancelado.
  final String? declinedId;
  final String itemId;
  final String jobId;
  final String? jobNumber;
  final String? bikeId;

  /// Salió del trabajo que se está mirando.
  final bool sameJob;
  final BikePendingBasis basis;
  final String name;

  /// `Rueda trasera · 26" · 36H`, `Delantero`.
  final String? detail;
  final double quantity;

  /// Lo que cuesta hoy.
  final double unitPrice;

  /// Lo que se le ofreció entonces.
  final double? offeredUnitPrice;
  final double? total;

  /// Lo que marcó el taller en el diagnóstico: `Muy gastada`. Nunca un
  /// porcentaje: el de la hoja lo pone el formulario, no una medición.
  final String? reason;

  /// El motivo que alguien escribió al marcar «No aceptó».
  final String? note;
  final DateTime? leftAt;

  /// Lo pide el diagnóstico y nunca fue una línea: no tiene precio hasta que
  /// alguien elige con qué se resuelve.
  final BikePendingGap? gap;

  /// La línea como estaba, para volver a ponerla igual.
  final MechanicJobItem line;

  String get key => switch (gap) {
        final gap? => 'gap:${gap.jobBikeId ?? jobId}:${gap.key}',
        null => declinedId ?? itemId,
      };

  /// Nadie se lo ofreció.
  bool get untold =>
      basis == BikePendingBasis.job || basis == BikePendingBasis.sheet;

  double get amount => total ?? (quantity * unitPrice);

  /// Lo que costaría ponerlo: lo de la línea, o lo de aquello con que se
  /// resuelve. Nulo si nadie lo sabe hasta elegirlo.
  double? get cost => switch (gap) {
        null => amount,
        final gap => gap.price == null ? null : gap.price! * quantity,
      };

  /// El repuesto está por elegir: el precio es el del que más se usa.
  bool get approximate => gap != null && gap!.best == null && cost != null;

  static BikePendingWork? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final itemId = map['item_id']?.toString() ?? '';
    final jobId = map['job_id']?.toString() ?? '';
    final name = map['name']?.toString().trim() ?? '';
    final item = map['item'];
    if (jobId.isEmpty || name.isEmpty || item is! Map) return null;
    final gap = BikePendingGap.fromMap(item['gap']);
    if (itemId.isEmpty && gap == null) return null;
    final quantity = _amount(map['quantity']) ?? 1;
    final unitPrice = _amount(map['unit_price']) ?? 0;
    return BikePendingWork(
      declinedId: _text(map['declined_id']),
      itemId: itemId,
      jobId: jobId,
      jobNumber: _text(map['job_number']),
      bikeId: _text(map['bike_id']),
      sameJob: map['same_job'] == true,
      basis: BikePendingBasis.fromCode(map['basis']),
      name: name,
      detail: _text(map['detail']),
      quantity: quantity,
      unitPrice: unitPrice,
      offeredUnitPrice: _amount(map['offered_unit_price']),
      total: _amount(map['total']),
      reason: _text(map['reason']),
      note: _text(map['note']),
      leftAt: DateTime.tryParse(map['left_at']?.toString() ?? '')?.toUtc(),
      gap: gap,
      line: MechanicJobItem.fromJson({
        if (gap != null) ...{
          'product_name': name,
          'item_type': gap.service ? 'service' : 'product',
          'location_key': gap.side,
        } else
          ...Map<String, dynamic>.from(item)
            ..removeWhere((key, _) => _identity.contains(key)),
        'quantity': quantity,
        'unit_price': unitPrice,
        'total_price': quantity * unitPrice,
      }),
    );
  }
}

/// Lo que era de la línea de antes y no de la que se vuelve a poner.
const _identity = {
  'id',
  'tenant_id',
  'job_id',
  'job_bike_id',
  'created_at',
  'updated_at',
  'quantity_before',
};

/// Lo pendiente de un mismo trabajo, en el orden en que llegó.
class BikePendingGroup {
  const BikePendingGroup(this.items);

  final List<BikePendingWork> items;

  BikePendingWork get first => items.first;
  bool get sameJob => first.sameJob;

  /// Nada de esto se le ofreció al cliente: se dice una vez, en el encabezado.
  bool get untold => items.every((item) => item.untold);

  /// Lo que falta: sin las que ya se pusieron en el trabajo.
  List<BikePendingWork> without(Set<String> added) => [
        for (final item in items)
          if (!added.contains(item.key)) item,
      ];

  static List<BikePendingGroup> of(Iterable<BikePendingWork> items) {
    final byJob = <String, List<BikePendingWork>>{};
    for (final item in items) {
      byJob.putIfAbsent(item.jobId, () => []).add(item);
    }
    return [for (final group in byJob.values) BikePendingGroup(group)];
  }
}

/// `Quedó fuera`, o `Sin hacer del 18 nov` si viene de otro trabajo. No dice
/// «pendiente»: al lado de un monto se lee como deuda.
String bikePendingHeading(BikePendingGroup group, {DateTime? now}) {
  if (group.sameJob) return 'Quedó fuera';
  final at = group.first.leftAt;
  return at == null
      ? 'Sin hacer'
      : 'Sin hacer del ${bikePendingDay(at, now: now)}';
}

/// `18 nov`, y con el año cuando no es éste.
String bikePendingDay(DateTime at, {DateTime? now}) {
  final day = shopTime(at);
  final today = shopTime(now ?? DateTime.now());
  final text = '${day.day} ${_months[day.month - 1]}';
  return day.year == today.year ? text : '$text ${day.year}';
}

/// `2 × $22.000`, o `$16.000` si es una sola.
String bikePendingPrice(BikePendingWork item) {
  final price = chatReviewMoney(item.gap?.price ?? item.unitPrice);
  return item.quantity == 1
      ? price
      : '${bikePendingQuantity(item.quantity)} × $price';
}

/// `$16.000`; `≈ $16.000` si el repuesto está por elegir; vacío si no se sabe.
String bikePendingCost(BikePendingWork item) => switch (item.cost) {
      null => '',
      final cost => '${item.approximate ? '≈ ' : ''}${chatReviewMoney(cost)}',
    };

/// La suma, y qué tan cierta es: `desde` cuando a algo le falta el precio, `≈`
/// cuando algo está por elegir.
String bikePendingSum(Iterable<BikePendingWork> items) {
  final known = items.fold(0.0, (sum, item) => sum + (item.cost ?? 0));
  if (known == 0) return '';
  final sure = items.any((item) => item.cost == null)
      ? 'desde '
      : items.any((item) => item.approximate)
          ? '≈ '
          : '';
  return '$sure${chatReviewMoney(known)}';
}

/// `quedan 5`, `queda 1`, `sin stock`.
String bikePendingStock(int stock) => switch (stock) {
      <= 0 => 'sin stock',
      1 => 'queda 1',
      _ => 'quedan $stock',
    };

String bikePendingQuantity(double quantity) =>
    quantity == quantity.roundToDouble()
        ? quantity.toInt().toString()
        : quantity.toString().replaceAll('.', ',');

/// Lo que se sabe de por qué faltaba: `Trasero · Cambio urgente · No se
/// ofreció`. Lo que iba en el presupuesto no se repite en cada fila, ni con
/// [untold] lo que ya dice el encabezado.
String bikePendingFacts(BikePendingWork item, {bool untold = false}) {
  final offered = item.offeredUnitPrice;
  final best = item.gap?.best;
  return [
    // Reponer un rayo se cobra como «Centrado de rueda»: se dice qué pidió.
    if (best != null &&
        !foldSearchText(best.name)
            .contains(foldSearchText(item.name).split(' ').first))
      item.name,
    if (item.detail != null) item.detail!,
    // «Lo que pidió» ya dice que lo pidió.
    if (item.reason != null && !(item.gap?.wanted ?? false)) item.reason!,
    switch (item.basis) {
      BikePendingBasis.declined => item.note ?? 'No aceptó',
      BikePendingBasis.job ||
      BikePendingBasis.sheet =>
        untold ? null : 'No se ofreció',
      BikePendingBasis.approved => 'Estaba aprobada',
      BikePendingBasis.sent => null,
    },
    if (offered != null && (offered - item.unitPrice).abs() >= 1)
      'se ofreció en ${chatReviewMoney(offered)}',
    if (item.gap?.installed ?? false) 'con instalación',
    if (best?.stock case final stock?) bikePendingStock(stock),
  ].nonNulls.join(' · ');
}

const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sept', 'oct', 'nov', 'dic',
];

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

/// Lee lo pendiente de unas bicicletas y descarta lo que ya no corre.
class BikePendingWorkService {
  BikePendingWorkService({SupabaseClient? client}) : _client = client;

  static BikePendingWorkService shared = BikePendingWorkService();

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Lo pendiente de [bikeIds]; con [jobId], también lo que salió de ese
  /// trabajo y lo de sus bicis. Una sola lectura.
  Future<List<BikePendingWork>> load({
    Iterable<String> bikeIds = const [],
    String? jobId,
  }) async {
    final bikes = {...bikeIds}.toList();
    if (bikes.isEmpty && jobId == null) return const [];
    final rows = await _supabase.rpc(
      'bike_pending_work_v1',
      params: {'p_bike_ids': bikes, 'p_job_id': jobId},
    );
    return [
      for (final raw in rows is List ? rows : const [])
        if (BikePendingWork.fromMap(raw) case final item?) item,
    ];
  }

  /// «Ya no corre». Con [dismissed] en falso, vuelve a estar pendiente.
  Future<void> dismiss(BikePendingWork item, {bool dismissed = true}) async {
    // Lo que pidió un diagnóstico nunca fue una línea: se descarta en su hoja.
    if (item.gap != null) {
      return JobDiagnosisGapService(client: _client)
          .dismiss(item, dismissed: dismissed);
    }
    await _supabase.rpc(
      'dismiss_bike_pending_work_v1',
      params: {
        'p_item_id': item.itemId,
        'p_declined_id': item.declinedId,
        'p_dismissed': dismissed,
      },
    );
  }

  static String describeError(Object error) =>
      JobLineApprovalService.describeError(error);
}

/// Lo pendiente que muestra un formulario de trabajo: lo de las bicis que
/// tiene y lo que salió de él. Agregar una deja la línea puesta sin guardar,
/// y aquí queda cuál es, para que no se ponga dos veces.
class BikePendingWorkController extends ChangeNotifier {
  BikePendingWorkController({BikePendingWorkService? service})
      : _service = service;

  final BikePendingWorkService? _service;

  List<BikePendingWork> _items = const [];
  final Map<String, String> _lineByKey = {};

  /// Dónde iba cada una que se descartó, para devolverla a su lugar.
  final Map<String, int> _placeByKey = {};
  final Set<String> _busyKeys = {};
  int _generation = 0;
  bool _disposed = false;

  /// Las que se están poniendo ahora. Cada una va por su cuenta: se pueden
  /// tocar varias seguidas.
  Set<String> get busyKeys => Set.unmodifiable(_busyKeys);

  BikePendingWorkService get _shared =>
      _service ?? BikePendingWorkService.shared;

  /// Lee lo de esas bicis y de ese trabajo. Si falla, no se muestra nada: es
  /// una ayuda, no un dato del trabajo ni de la ficha.
  Future<void> load({
    required Iterable<String> bikeIds,
    String? jobId,
  }) async {
    final generation = ++_generation;
    var items = const <BikePendingWork>[];
    try {
      items = await _shared.load(bikeIds: bikeIds, jobId: jobId);
    } catch (error) {
      debugPrint('Could not load the pending work: $error');
    }
    if (_disposed || generation != _generation) return;
    _items = items;
    _lineByKey.removeWhere((key, _) => !items.any((item) => item.key == key));
    notifyListeners();
  }

  /// Los grupos que van con [bikeId] (la pestaña): los de antes, o con
  /// [sameJob] los que salieron de este trabajo. Con [anyBike], también lo
  /// que no dice de qué bici es.
  List<BikePendingGroup> groups({
    required bool sameJob,
    String? bikeId,
    bool anyBike = false,
  }) =>
      BikePendingGroup.of([
        for (final item in _items)
          if (item.sameJob == sameJob &&
              (item.bikeId == bikeId || (anyBike && sameJob)))
            item,
      ]);

  /// Las que ya tienen su línea entre [lineIds].
  Set<String> addedAmong(Iterable<String> lineIds) {
    final present = lineIds.toSet();
    return {
      for (final entry in _lineByKey.entries)
        if (present.contains(entry.value)) entry.key,
    };
  }

  /// Pone la línea de [item] con [build]. Un segundo toque en la misma no la
  /// pone dos veces.
  Future<void> add(
    BikePendingWork item,
    Future<String?> Function(BikePendingWork item) build,
  ) async {
    if (!_busyKeys.add(item.key)) return;
    notifyListeners();
    try {
      final lineId = await build(item);
      if (lineId != null) _lineByKey[item.key] = lineId;
    } finally {
      _busyKeys.remove(item.key);
      if (!_disposed) notifyListeners();
    }
  }

  /// La base le dio su id a una línea que estaba sin guardar.
  void adopt(String clientKey, String persistedId) {
    for (final entry in _lineByKey.entries.toList()) {
      if (entry.value == clientKey) _lineByKey[entry.key] = persistedId;
    }
  }

  /// «Ya no corre»: sale altiro y vuelve si la base no lo tomó. Con
  /// [dismissed] en falso se deshace, y queda donde estaba.
  Future<void> dismiss(BikePendingWork item, {bool dismissed = true}) async {
    final before = _items;
    final at = before.indexWhere((other) => other.key == item.key);
    if (dismissed) {
      if (at >= 0) {
        _placeByKey[item.key] = at;
        _items = [...before]..removeAt(at);
      }
    } else if (at < 0) {
      final place = _placeByKey[item.key] ?? before.length;
      _items = [...before]..insert(place.clamp(0, before.length), item);
    }
    if (!_disposed) notifyListeners();
    try {
      await _shared.dismiss(item, dismissed: dismissed);
    } catch (_) {
      if (!_disposed) {
        _items = before;
        notifyListeners();
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
