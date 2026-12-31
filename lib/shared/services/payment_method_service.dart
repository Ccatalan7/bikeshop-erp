import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/payment_method.dart';
import 'tenant_service.dart';

/// Service for managing payment methods
/// Loads payment methods dynamically from the database
class PaymentMethodService extends ChangeNotifier {
  final SupabaseClient _supabase = Supabase.instance.client;

  List<PaymentMethod> _paymentMethods = [];
  List<PaymentMethod> _inactiveMethods = [];
  final Map<String, PaymentMethod> _historicalMethods = {};
  bool _isLoading = false;
  Future<void>? _reading;
  String? _error;

  List<PaymentMethod> get paymentMethods => _paymentMethods;

  /// Los que ya no se ofrecen. Sólo salen en Configuración, para volver a
  /// activarlos: al desactivar uno desaparecía de ahí y no había cómo volver.
  List<PaymentMethod> get inactivePaymentMethods => _inactiveMethods;
  List<PaymentMethod> get incomingPaymentMethods => _paymentMethods
      .where((method) => method.supportsInbound)
      .toList(growable: false);
  List<PaymentMethod> get outgoingPaymentMethods => _paymentMethods
      .where((method) => method.supportsOutbound)
      .toList(growable: false);
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// Load the payment methods from database, sorted by sort_order. Only the
  /// active ones are offered.
  ///
  /// Whoever asks while a read is on its way waits for that same one. It used
  /// to come back at once with an empty list, as if the shop had no way of
  /// being paid. [forceRefresh] reads again after it: what it brings may be
  /// from before the change that asked for the refresh.
  Future<void> loadPaymentMethods({bool forceRefresh = false}) async {
    final reading = _reading;
    if (reading != null) {
      await reading;
      if (!forceRefresh) return;
    }
    if (!forceRefresh && _paymentMethods.isNotEmpty) return;
    await (_reading ??= _read().whenComplete(() => _reading = null));
  }

  Future<void> _read() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final tenantId = await _requireTenantId();
      final response = await _supabase
          .from('payment_methods')
          .select()
          .eq('tenant_id', tenantId)
          .order('sort_order', ascending: true);
      final methods = [
        for (final row in response as List)
          PaymentMethod.fromJson(row as Map<String, dynamic>),
      ];
      _paymentMethods = methods.where((method) => method.isActive).toList();
      _inactiveMethods = methods.where((method) => !method.isActive).toList();
    } catch (e, stack) {
      debugPrint('PaymentMethodService.loadPaymentMethods error: $e');
      debugPrint('Stack trace: $stack');
      _error = 'No se pudieron cargar los métodos de pago.';
      _paymentMethods = [];
      _inactiveMethods = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Get a payment method by ID
  PaymentMethod? getPaymentMethodById(String id) {
    try {
      return _paymentMethods.firstWhere((pm) => pm.id == id);
    } catch (e) {
      return _historicalMethods[id];
    }
  }

  /// Hydrates deactivated methods referenced by historical documents without
  /// making them selectable for new payments.
  Future<void> loadReferencedPaymentMethods(Iterable<String> ids) async {
    final missing = ids
        .where((id) => id.isNotEmpty && getPaymentMethodById(id) == null)
        .toSet();
    if (missing.isEmpty) return;

    try {
      final tenantId = await _requireTenantId();
      final response = await _supabase
          .from('payment_methods')
          .select()
          .inFilter('id', missing.toList())
          .eq('tenant_id', tenantId);
      for (final row in response as List) {
        final method = PaymentMethod.fromJson(
          Map<String, dynamic>.from(row as Map),
        );
        _historicalMethods[method.id] = method;
      }
      notifyListeners();
    } catch (e) {
      debugPrint(
        'PaymentMethodService.loadReferencedPaymentMethods error: $e',
      );
    }
  }

  /// Get a payment method by code (case-insensitive)
  PaymentMethod? getPaymentMethodByCode(String code) {
    try {
      return _paymentMethods.firstWhere(
        (pm) => pm.code.toUpperCase() == code.toUpperCase(),
      );
    } catch (e) {
      return null;
    }
  }

  /// Refresh payment methods from database
  Future<void> refresh() async {
    await loadPaymentMethods(forceRefresh: true);
  }

  /// A write by id is scoped to the session's tenant explicitly, not only by
  /// row-level security.
  Future<String> _requireTenantId() async {
    final tenantId = await TenantService().getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No hay una tienda activa en la sesión.');
    }
    return tenantId;
  }

  /// What a save sends. The id and the dates belong to the database: a new
  /// method has no id yet, and an edit was moving its creation date.
  Map<String, dynamic> _savedFields(PaymentMethod method) => method.toJson()
    ..remove('id')
    ..remove('created_at')
    ..remove('updated_at');

  /// Create a new payment method (admin only)
  Future<PaymentMethod?> createPaymentMethod(PaymentMethod method) async {
    try {
      final response = await _supabase
          .from('payment_methods')
          .insert(_savedFields(method))
          .select()
          .single();

      final created = PaymentMethod.fromJson(response);
      await refresh();
      return created;
    } catch (e) {
      debugPrint('PaymentMethodService.createPaymentMethod error: $e');
      return null;
    }
  }

  /// Update an existing payment method (admin only). Its code stays: the cash
  /// count, payroll, the bank and the web orders know cash and transfer by it.
  Future<PaymentMethod?> updatePaymentMethod(PaymentMethod method) =>
      _update(method.id, _savedFields(method)..remove('code'));

  /// Stop offering a method, or offer it again. Nothing is deleted: what was
  /// already charged with it keeps its name.
  Future<PaymentMethod?> setPaymentMethodActive(
    String id, {
    required bool active,
  }) =>
      _update(id, {'is_active': active});

  /// A write that fails leaves the list as it was: whoever asked for it tells
  /// the person. [error] is only for a list that did not load.
  Future<PaymentMethod?> _update(String id, Map<String, dynamic> fields) async {
    try {
      final tenantId = await _requireTenantId();
      final response = await _supabase
          .from('payment_methods')
          .update({
            ...fields,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', id)
          .eq('tenant_id', tenantId)
          .select()
          .single();

      final updated = PaymentMethod.fromJson(response);
      await refresh();
      return updated;
    } catch (e) {
      debugPrint('PaymentMethodService._update error: $e');
      return null;
    }
  }
}
