import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/bikeshop_models.dart';
import 'bike_pending_work.dart';
import 'job_line_approvals.dart' show JobLineApprovalService;

export 'bike_pending_work.dart' show JobDiagnosisOption;

/// Una línea del trabajo como está en la pantalla, guardada o no. Es lo que
/// la regla necesita para saber qué resuelve.
@immutable
class JobDiagnosisLine {
  const JobDiagnosisLine({
    required this.name,
    this.productId,
    this.itemType,
    this.systemKey,
    this.side = 'none',
  });

  final String name;
  final String? productId;
  final String? itemType;
  final String? systemKey;
  final String side;

  Map<String, dynamic> toJson() => {
        if (productId != null) 'product_id': productId,
        if (itemType != null) 'item_type': itemType,
        if (systemKey != null) 'system_key': systemKey,
        'name': name,
        'side': side,
      };
}

/// Pregunta a la base qué pide la hoja de diagnóstico que ninguna línea
/// resuelve (`job_diagnosis_gaps_v1`, 20261217160000). La regla es una sola y
/// vive allá: la misma que lee «Hoy».
class JobDiagnosisGapService {
  JobDiagnosisGapService({SupabaseClient? client}) : _client = client;

  static JobDiagnosisGapService shared = JobDiagnosisGapService();

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<List<BikePendingWork>> load({
    required Map<String, dynamic> sheet,
    required List<JobDiagnosisLine> lines,
    String? jobId,
    String? bikeId,
    String request = '',
  }) async {
    final rows = await _supabase.rpc(
      'job_diagnosis_gaps_v1',
      params: {
        'p_sheet': sheet,
        'p_lines': [for (final line in lines) line.toJson()],
        'p_job_id': jobId,
        'p_bike_id': bikeId,
        'p_request': request.isEmpty ? null : request,
      },
    );
    return [
      for (final raw in rows is List ? rows : const [])
        if (_gap(raw, jobId: jobId, bikeId: bikeId) case final gap?) gap,
    ];
  }

  /// Lo que hay para esa pieza y calza con la ficha de la bici, primero lo que
  /// alcanza y más se usa.
  Future<List<JobDiagnosisOption>> options(BikePendingWork item) async {
    final gap = item.gap;
    if (gap == null) return const [];
    final rows = await _supabase.rpc(
      'job_diagnosis_gap_options_v1',
      params: {
        'p_key': gap.key,
        'p_search': gap.search,
        'p_bike_id': item.bikeId,
        'p_side': gap.side,
        'p_quantity': item.quantity,
        // Cambiar una maza ofrece mazas, no su mantención.
        'p_change': gap.asked == 'change',
      },
    );
    return [
      for (final raw in rows is List ? rows : const [])
        if (JobDiagnosisOption.fromMap(raw) case final option?) option,
    ];
  }

  /// «No hace falta». Con [dismissed] en falso, vuelve a pedirse.
  Future<void> dismiss(BikePendingWork item, {bool dismissed = true}) async {
    final gap = item.gap;
    final jobBikeId = gap?.jobBikeId;
    if (gap == null || jobBikeId == null) return;
    await _supabase.rpc(
      'dismiss_job_diagnosis_gap_v1',
      params: {
        'p_job_bike_id': jobBikeId,
        'p_key': gap.key,
        'p_name': item.name,
        'p_reason': item.reason,
        'p_dismissed': dismissed,
      },
    );
  }

  static String describeError(Object error) =>
      JobLineApprovalService.describeError(error);

  static BikePendingWork? _gap(Object? raw, {String? jobId, String? bikeId}) {
    if (raw is! Map) return null;
    final gap = BikePendingGap.fromMap(raw);
    final name = raw['name']?.toString().trim() ?? '';
    if (gap == null || name.isEmpty) return null;
    final quantity = double.tryParse(raw['quantity']?.toString() ?? '') ?? 1;
    String? text(Object? value) {
      final text = value?.toString().trim() ?? '';
      return text.isEmpty ? null : text;
    }

    return BikePendingWork(
      itemId: '',
      jobId: jobId ?? '',
      bikeId: bikeId,
      sameJob: true,
      basis: BikePendingBasis.sheet,
      name: name,
      detail: text(raw['detail']),
      reason: text(raw['reason']),
      quantity: quantity,
      unitPrice: 0,
      gap: gap,
      line: MechanicJobItem.fromJson({
        'product_name': name,
        'item_type': gap.service ? 'service' : 'product',
        'location_key': gap.side,
        'quantity': quantity,
      }),
    );
  }
}

/// Lo que pide el diagnóstico de la bici que se está mirando, y lo que pidió
/// el cliente, con la hoja, el pedido y las líneas como van en la pantalla. Se
/// le avisa en cada cambio y pregunta una vez que la persona deja de escribir.
class JobDiagnosisGapController extends ChangeNotifier {
  JobDiagnosisGapController({
    JobDiagnosisGapService? service,
    this.settle = const Duration(milliseconds: 500),
  }) : _service = service;

  final JobDiagnosisGapService? _service;

  /// Cuánto espera sin cambios antes de preguntar.
  final Duration settle;

  JobDiagnosisGapService get _shared =>
      _service ?? JobDiagnosisGapService.shared;

  List<BikePendingWork> _items = const [];
  final Set<String> _busyKeys = {};

  /// Las que ya tienen su línea y la base todavía no lo sabe, con la pregunta
  /// que iba cuando se pusieron.
  final Map<String, int> _addedKeys = {};
  String? _scope;
  String? _asked;
  bool _answered = false;
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;

  List<BikePendingWork> get items => _items;

  /// Ya se sabe qué falta en la bici que se está mirando.
  bool get answered => _answered;
  Set<String> get busyKeys => Set.unmodifiable(_busyKeys);
  Set<String> get addedKeys => Set.unmodifiable(_addedKeys.keys);

  /// Lo que se ve ahora. Con otra bici u otro trabajo, lo de antes sale
  /// altiro; con un cambio en la misma, se queda hasta saber qué falta.
  void watch({
    required Map<String, dynamic> sheet,
    required List<JobDiagnosisLine> lines,
    String? jobId,
    String? bikeId,
    String request = '',
    bool enabled = true,
  }) {
    final scope = '$jobId/$bikeId/$enabled';
    final moved = scope != _scope;
    final asked = '$scope ${jsonEncode([
          sheet,
          [for (final line in lines) line.toJson()],
          request,
        ])}';
    if (asked == _asked) return;
    _scope = scope;
    _asked = asked;
    _timer?.cancel();
    final generation = ++_generation;
    final asks = enabled && (sheet.isNotEmpty || request.isNotEmpty);
    // Se llama mientras se dibuja: lo que cambia aquí se avisa después.
    if ((moved || !asks) && (_items.isNotEmpty || _answered == asks)) {
      _items = const [];
      _answered = !asks;
      scheduleMicrotask(_tell);
    }
    if (!asks) return;
    Future<void> ask() async {
      var items = const <BikePendingWork>[];
      try {
        items = await _shared.load(
          sheet: sheet,
          lines: lines,
          jobId: jobId,
          bikeId: bikeId,
          request: request,
        );
      } catch (error) {
        // Es una ayuda: si no se puede leer, no se muestra nada.
        debugPrint('Could not read what the diagnosis asks: $error');
      }
      if (_disposed || generation != _generation) return;
      _items = items;
      _addedKeys.removeWhere((_, before) => before < generation);
      _answered = true;
      _tell();
    }

    // En un trabajo que todavía no existe, el pedido se está escribiendo.
    final typing = jobId == null && sheet.isEmpty;
    _timer = Timer(
      moved && !typing ? Duration.zero : settle,
      () => unawaited(ask()),
    );
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  /// Agrega con [build] lo que se eligió, que dice si quedó puesto. Un segundo
  /// toque no lo pone dos veces: queda «Agregado» hasta que la base ve la
  /// línea, y ahí la fila sale sola.
  Future<void> add(
    BikePendingWork item,
    Future<bool> Function() build,
  ) async {
    if (_addedKeys.containsKey(item.key) || !_busyKeys.add(item.key)) return;
    _tell();
    try {
      if (await build()) _addedKeys[item.key] = _generation;
    } finally {
      _busyKeys.remove(item.key);
      _tell();
    }
  }

  /// «No hace falta»: sale altiro y vuelve a su lugar si la base no lo tomó.
  /// Con [dismissed] en falso se deshace.
  Future<void> dismiss(BikePendingWork item, {bool dismissed = true}) async {
    final before = _items;
    if (dismissed) {
      _items = [
        for (final other in before)
          if (other.key != item.key) other,
      ];
    } else if (!before.any((other) => other.key == item.key)) {
      _items = [...before, item];
    }
    _tell();
    try {
      await _shared.dismiss(item, dismissed: dismissed);
    } catch (_) {
      _items = before;
      _tell();
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
