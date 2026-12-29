import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../models/supplier_due.dart';
import '../models/supplier_quote.dart';
import '../models/supplier_transfer.dart';
import 'supplier_box_service.dart';

/// Lo que deben los proveedores, lo último que cotizó cada uno y lo que ya se le
/// transfirió sin tener la compra, leído de la base (`supplier_dues_v1`). Uno para toda la app: el chat, el pedido y la caja
/// muestran lo mismo, y lo que se dice en una pantalla se ve en las otras.
class SupplierDuesService extends ChangeNotifier {
  SupplierDuesService({SupplierDuesGateway? gateway, bool followsBoxes = false})
      : _gateway = gateway ?? const SupplierDuesGateway() {
    if (followsBoxes) SupplierBoxService.changes.addListener(_reload);
  }

  static SupplierDuesService shared = SupplierDuesService(followsBoxes: true);

  final SupplierDuesGateway _gateway;

  List<SupplierDue> _dues = const [];
  List<SupplierQuote> _quotes = const [];
  List<SupplierAdvance> _advances = const [];
  bool _money = false;
  DateTime? _readAt;
  Future<void>? _loading;
  String? _tenant;
  AsyncCallback? _stop;
  final Set<String> _busy = {};

  /// Quien no lleva la contabilidad ve la plata, y no la cierra.
  bool get canCloseMoney => _money;
  bool isBusy(String dueId) => _busy.contains(dueId);

  List<SupplierDue> of(String? supplierId) => supplierId == null
      ? const []
      : [
          for (final due in _dues)
            if (due.supplierId == supplierId) due,
        ];

  /// Lo que cotizó y todavía hay que mirar.
  SupplierQuote? quoteOf(String? supplierId) {
    for (final quote in _quotes) {
      if (quote.supplierId == supplierId) return quote;
    }
    return null;
  }

  /// Lo que se le transfirió y ninguna compra ha usado. Sólo lo ve quien lleva
  /// la contabilidad.
  List<SupplierAdvance> advancesOf(String? supplierId) => supplierId == null
      ? const []
      : [
          for (final advance in _advances)
            if (advance.supplierId == supplierId) advance,
        ];

  /// Lee todo. Nunca lanza: un chat o un pedido sirven igual sin esto.
  Future<void> load() =>
      _loading ??= _read().whenComplete(() => _loading = null);

  /// Alguien lo va a mostrar: queda atento a los cambios del taller, y se lee si
  /// lo que hay tiene más de un minuto. Con otra cuenta, parte de cero.
  void follow() {
    final tenant = _tenantNow();
    if (tenant != null && tenant != _tenant) {
      if (_tenant != null) {
        _dues = const [];
        _quotes = const [];
        _advances = const [];
        _money = false;
        _readAt = null;
      }
      _tenant = tenant;
      unawaited(_watch(tenant));
    }
    final readAt = _readAt;
    if (readAt == null ||
        DateTime.now().difference(readAt) > const Duration(minutes: 1)) {
      unawaited(load());
    }
  }

  String? _tenantNow() {
    try {
      return _gateway.tenantId;
    } catch (error) {
      debugPrint('[SupplierDues] tenant: $error');
      return null;
    }
  }

  Future<void> _watch(String tenantId) async {
    final before = _stop;
    _stop = null;
    try {
      await before?.call();
      _stop = await _gateway.watch(tenantId, _reload);
    } catch (error) {
      debugPrint('[SupplierDues] watch: $error');
      if (_tenant == tenantId) _tenant = null;
    }
  }

  void _reload() => unawaited(load());

  Future<void> _read() async {
    try {
      final read = await _gateway.load();
      if (read == null) return;
      _dues = read.dues;
      _quotes = read.quotes;
      _advances = read.advances;
      _money = read.money;
      _readAt = DateTime.now();
      notifyListeners();
    } catch (error) {
      debugPrint('[SupplierDues] load: $error');
    }
  }

  /// Dice en qué quedó. Devuelve si quedó así: lo que ya entró al stock no se
  /// deshace por aquí.
  Future<bool> end(SupplierDue due, SupplierDueEnd how) async {
    if (!_busy.add(due.id)) return false;
    notifyListeners();
    try {
      final left = await _gateway.end(due.id, how);
      _dues = [
        for (final other in _dues)
          if (other.supplierId != due.supplierId) other,
        ...left,
      ];
      return how != SupplierDueEnd.open ||
          left.any((other) => other.id == due.id);
    } catch (error) {
      debugPrint('[SupplierDues] end: $error');
      return false;
    } finally {
      _busy.remove(due.id);
      notifyListeners();
    }
  }

  /// La cotización se leyó mal o era de otra cosa: lo pedido queda como antes.
  Future<bool> dropQuote(SupplierQuote quote, {bool back = false}) async {
    if (!_busy.add(quote.id)) return false;
    notifyListeners();
    try {
      final left = await _gateway.dropQuote(quote.id, back: back);
      _quotes = [
        for (final other in _quotes)
          if (other.supplierId != quote.supplierId) other,
        ...left,
      ];
      return true;
    } catch (error) {
      debugPrint('[SupplierDues] dropQuote: $error');
      return false;
    } finally {
      _busy.remove(quote.id);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    SupplierBoxService.changes.removeListener(_reload);
    unawaited(_stop?.call());
    super.dispose();
  }
}

typedef SupplierDuesRead = ({
  List<SupplierDue> dues,
  List<SupplierQuote> quotes,
  List<SupplierAdvance> advances,
  bool money,
});

/// El viaje a la base.
class SupplierDuesGateway {
  const SupplierDuesGateway();

  SupabaseClient get _supabase => Supabase.instance.client;

  String? get tenantId => TenantService().currentTenantId;

  Future<SupplierDuesRead?> load() async {
    try {
      final raw = await _supabase.rpc<Object?>('supplier_dues_v1');
      if (raw is! Map) return null;
      return (
        dues: SupplierDue.listFrom(raw['dues']),
        quotes: SupplierQuote.listFrom(raw['quotes']),
        advances: SupplierAdvance.listFrom(raw['advances']),
        money: raw['money'] == true,
      );
    } on PostgrestException catch (error) {
      // Una base sin la función todavía: nada que mostrar.
      if (error.code == 'PGRST202') return null;
      rethrow;
    }
  }

  /// Lo que ese proveedor sigue debiendo después.
  Future<List<SupplierDue>> end(String dueId, SupplierDueEnd how) async {
    final raw = await _supabase.rpc<Object?>('supplier_due_close_v1', params: {
      'p_due_id': dueId,
      'p_how': how.code,
    });
    return SupplierDue.listFrom(raw is Map ? raw['dues'] : null);
  }

  /// Lo que ese proveedor sigue teniendo cotizado después.
  Future<List<SupplierQuote>> dropQuote(String quoteId,
      {bool back = false}) async {
    final raw = await _supabase.rpc<Object?>('supplier_quote_drop_v1', params: {
      'p_quote_id': quoteId,
      'p_back': back,
    });
    return SupplierQuote.listFrom(raw is Map ? raw['quotes'] : null);
  }

  Future<AsyncCallback> watch(String tenantId, VoidCallback refresh) async {
    final dues = await TenantTableChanges.instance.listen(
      client: _supabase,
      tenantId: tenantId,
      table: 'supplier_dues',
      readRows: false,
      onChange: (_) => refresh(),
      onReload: refresh,
    );
    final quotes = await TenantTableChanges.instance.listen(
      client: _supabase,
      tenantId: tenantId,
      table: 'supplier_quotes',
      readRows: false,
      onChange: (_) => refresh(),
      onReload: refresh,
    );
    final advances = await TenantTableChanges.instance.listen(
      client: _supabase,
      tenantId: tenantId,
      table: 'supplier_advances',
      readRows: false,
      onChange: (_) => refresh(),
      onReload: refresh,
    );
    return () async {
      dues.unsubscribe();
      quotes.unsubscribe();
      advances.unsubscribe();
    };
  }
}
