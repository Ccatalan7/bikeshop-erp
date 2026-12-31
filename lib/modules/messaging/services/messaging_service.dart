import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/services/tenant_broadcast_channel.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../models/conversation.dart';
import '../models/conversation_context_hint.dart';
import '../models/message.dart';
import '../models/message_reaction.dart';
import '../utils/conversation_activity.dart';
import '../utils/message_receipt_projection.dart';
import '../utils/message_side.dart';
import '../utils/whatsapp_message_filters.dart';
import 'message_outbox.dart';
import 'messaging_attachment_service.dart';
import 'messaging_command_idempotency_store.dart';
import 'whatsapp_cloud_service.dart';
import '../../../shared/utils/contact_greeting.dart';
import '../../../shared/utils/supplier_whatsapp_phone.dart';
// For VoidCallback

class MessageReceiptRealtimeUpdate {
  final String conversationId;
  final String messageId;
  final String externalStatus;

  /// El número del mensaje, si la señal lo dice (`20261231850000`).
  final int? messageSequence;

  /// The row as realtime delivered it: enough to paint the receipt without
  /// another round trip to the server.
  final Map<String, dynamic> record;

  const MessageReceiptRealtimeUpdate({
    required this.conversationId,
    required this.messageId,
    required this.externalStatus,
    this.messageSequence,
    this.record = const {},
  });
}

/// Lo que devuelve «Es de un proveedor»: a qué proveedor y persona quedó
/// atado el chat.
class SupplierChatAssignment {
  const SupplierChatAssignment({
    required this.conversationId,
    required this.supplierId,
    required this.supplierName,
    required this.supplierContactId,
    required this.contactCreated,
  });

  factory SupplierChatAssignment.fromJson(Map<String, dynamic> json) {
    return SupplierChatAssignment(
      conversationId: json['conversation_id']?.toString() ?? '',
      supplierId: json['supplier_id']?.toString() ?? '',
      supplierName: json['supplier_name']?.toString() ?? '',
      supplierContactId: json['supplier_contact_id']?.toString(),
      contactCreated: json['contact_created'] == true,
    );
  }

  final String conversationId;
  final String supplierId;
  final String supplierName;
  final String? supplierContactId;
  final bool contactCreated;
}

class MessageHistoryPage {
  final List<Message> messages;
  final bool hasMore;
  final int? nextBeforeSequence;

  const MessageHistoryPage({
    required this.messages,
    required this.hasMore,
    required this.nextBeforeSequence,
  });
}

/// El saludo de una fila de `supplier_contacts` (`name`, `greeting_style`,
/// `greeting_custom_name`), o null si no hay con qué saludar. PostgREST trae
/// la persona de un vínculo como objeto; una lista se toma por su primera.
String? supplierContactGreetingFromRow(Object? row) =>
    contactGreetingFromRow(row);

/// Lo mismo para cualquier fila con `name`, `greeting_style` y
/// `greeting_custom_name`: un contacto de proveedor o un cliente.
String? contactGreetingFromRow(Object? row) {
  final contact = row is List ? (row.isEmpty ? null : row.first) : row;
  if (contact is! Map) return null;
  final name = contact['name']?.toString() ?? '';
  return usableContactGreetingName(
    fullName: name,
    style: ContactGreetingStyle.fromWire(contact['greeting_style']),
    customName: contact['greeting_custom_name']?.toString(),
  );
}

@visibleForTesting
String? resolveSupplierMessagingContactName(Map<String, dynamic>? supplier) {
  if (supplier == null) return null;

  final salesRepresentative = supplier['sales_rep_name']?.toString().trim();
  // «Contacto de WhatsApp» es el nombre provisorio de alguien que nadie ha
  // nombrado: saludarlo «Hola Contacto» es peor que preguntar.
  if (salesRepresentative != null &&
      salesRepresentative.isNotEmpty &&
      salesRepresentative != unnamedWhatsAppContactName) {
    return salesRepresentative.split(RegExp(r'\s+')).first;
  }

  final contactPerson = supplier['contact_person']?.toString().trim();
  return contactPerson == null || contactPerson.isEmpty
      ? null
      : contactPerson.split(RegExp(r'\s+')).first;
}

/// Every row the inbox context chips may need, fetched in one read. It is a
/// superset: the selection rules stay in [_fetchContextHintsForConversations].
class _ContextHintRows {
  final List<Map<String, dynamic>> bindings;
  final List<Map<String, dynamic>> supplierContacts;
  final List<Map<String, dynamic>> suppliers;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> salesInvoices;
  final List<Map<String, dynamic>> purchaseInvoices;
  final List<Map<String, dynamic>> onlineOrders;
  final List<Map<String, dynamic>> jobs;
  final List<Map<String, dynamic>> bikes;
  final List<Map<String, dynamic>> jobBikes;

  const _ContextHintRows({
    required this.bindings,
    required this.supplierContacts,
    required this.suppliers,
    required this.customers,
    required this.salesInvoices,
    required this.purchaseInvoices,
    required this.onlineOrders,
    required this.jobs,
    required this.bikes,
    required this.jobBikes,
  });

  static List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  factory _ContextHintRows.fromJson(dynamic json) {
    final map = json is Map ? json : const {};
    return _ContextHintRows(
      bindings: _rows(map['bindings']),
      supplierContacts: _rows(map['supplier_contacts']),
      suppliers: _rows(map['suppliers']),
      customers: _rows(map['customers']),
      salesInvoices: _rows(map['sales_invoices']),
      purchaseInvoices: _rows(map['purchase_invoices']),
      onlineOrders: _rows(map['online_orders']),
      jobs: _rows(map['mechanic_jobs']),
      bikes: _rows(map['bikes']),
      jobBikes: _rows(map['mechanic_job_bikes']),
    );
  }

  static List<Map<String, dynamic>> where(
    List<Map<String, dynamic>> rows,
    String column,
    Set<String> values,
  ) {
    if (values.isEmpty) return const [];
    return rows
        .where((row) => values.contains(row[column]?.toString()))
        .toList(growable: false);
  }
}

class MessagingService {
  static const int recentMessageStreamLimit = 250;

  /// Lo que se lee al volver de un rato sin señal: lo nuevo, y los vistos de lo
  /// último.
  static const int afterGapLimit = 40;
  static const int historyPageSize = 100;

  static final MessagingCommandIdempotencyStore _commandIdempotencyStore =
      MessagingCommandIdempotencyStore();

  MessagingService({SupabaseClient? client, TenantService? tenantService})
      : _client = client ?? Supabase.instance.client,
        _tenantServiceOverride = tenantService;

  final SupabaseClient _client;
  final TenantService? _tenantServiceOverride;

  TenantService get _tenantService => _tenantServiceOverride ?? TenantService();

  /// Get current user ID
  String? get currentUserId => _client.auth.currentUser?.id;

  /// Quiénes son o fueron del taller, por su cuenta: la lee cualquiera del
  /// equipo, y a un cliente le contesta vacío (`staff_names_v1`).
  Future<Map<String, String>> staffNames() async {
    final answer = await _client.rpc('staff_names_v1');
    return {
      if (answer is Map)
        for (final MapEntry(:key, :value) in answer.entries) '$key': '$value',
    };
  }

  /// A write by id is scoped to the session's tenant explicitly, not only by
  /// row-level security.
  Future<String> _requireTenantId() async {
    final tenantId = (await _tenantService.getTenantId())?.trim();
    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('No se pudo determinar el tenant activo');
    }
    return tenantId;
  }

  Future<void> _assertMessagingCommandSession({
    required String expectedUserId,
    required String expectedTenantId,
  }) async {
    if (currentUserId != expectedUserId) {
      throw Exception('La sesión cambió antes de completar la operación');
    }

    final activeTenantId = await _tenantService.getTenantId();
    if (currentUserId != expectedUserId || activeTenantId != expectedTenantId) {
      throw Exception(
          'El tenant activo cambió antes de completar la operación');
    }
  }

  (String?, String?) _normalizedContextPair(
    String? contextType,
    String? contextId,
  ) {
    final normalizedType = _normalizeConversationContextType(contextType);
    final normalizedId = _text(contextId);
    if ((normalizedType == null) != (normalizedId == null)) {
      throw Exception(
          'El tipo y el identificador de contexto son inseparables');
    }
    return (normalizedType, normalizedId);
  }

  String _normalizeWhatsAppPhone(String phone) {
    var cleaned = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleaned.startsWith('56') && cleaned.length > 9) {
      cleaned = cleaned.substring(2);
    }

    if (!cleaned.startsWith('9')) {
      cleaned = '9$cleaned';
    }

    return '56$cleaned';
  }

  String? _normalizeConversationContextType(String? contextType) {
    final normalized = contextType?.trim().toLowerCase().replaceAll('-', '_');
    if (normalized == null || normalized.isEmpty) return null;

    return switch (normalized) {
      'online_order' || 'website_order' || 'web_order' => 'order',
      'job' ||
      'invoice' ||
      'purchase_invoice' ||
      'bike' ||
      'product' ||
      'order' ||
      'supplier' ||
      'customer' =>
        normalized,
      _ => throw Exception('Tipo de contexto no permitido: $contextType'),
    };
  }

  bool _isDuplicateParticipantError(Object error) {
    return error is PostgrestException && error.code == '23505';
  }

  String? _text(dynamic value) {
    final text = value?.toString().trim();
    if (text == null || text.isEmpty || text == 'null') return null;
    return text;
  }

  double? _doubleValue(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  DateTime? _dateValue(dynamic value) {
    final text = _text(value);
    if (text == null) return null;
    return DateTime.tryParse(text);
  }

  void _debugInboxService(
    String event,
    Stopwatch stopwatch, {
    Map<String, Object?> details = const {},
  }) {
    if (!kDebugMode) return;

    final parts = <String>[
      event,
      'elapsed=${stopwatch.elapsedMilliseconds}ms',
      ...details.entries.map((entry) => '${entry.key}=${entry.value}'),
    ];
    debugPrint('[InboxSync] service:${parts.join(' ')}');
  }

  Map<String, dynamic> _rowMap(dynamic row) {
    if (row is Map<String, dynamic>) return row;
    return Map<String, dynamic>.from(row as Map);
  }

  (String?, String?) _primaryContextFromConversation(dynamic rawConversation) {
    final json = _rowMap(rawConversation);
    String? contextType = _text(json['context_type']);
    String? contextId = _text(json['context_id']);

    final contexts = json['conversation_contexts'];
    if ((contextType == null || contextId == null) && contexts is List) {
      dynamic selectedContext;
      for (final context in contexts) {
        if (context is Map && context['is_primary'] == true) {
          selectedContext = context;
          break;
        }
      }
      if (selectedContext == null && contexts.isNotEmpty) {
        selectedContext = contexts.first;
      }
      if (selectedContext is Map) {
        contextType ??= _text(selectedContext['context_type']);
        contextId ??= _text(selectedContext['context_id']);
      }
    }

    return (contextType, contextId);
  }

  String _jobStatusLabel(dynamic rawStatus) {
    final status = _text(rawStatus)?.toUpperCase();
    return switch (status) {
      'PENDIENTE' => 'Pendiente',
      'DIAGNOSTICO' => 'Diagnóstico',
      'ESPERANDO_APROBACION' => 'Esperando aprobación',
      'ESPERANDO_REPUESTOS' => 'Esperando repuestos',
      'EN_CURSO' => 'En curso',
      'FINALIZADO' => 'Finalizado',
      'ENTREGADO' => 'Entregado',
      'CANCELADO' => 'Cancelado',
      _ => _text(rawStatus) ?? 'Trabajo activo',
    };
  }

  String? _jobStatusColor(Map<String, dynamic> job) {
    final joinedStatus = job['job_status'];
    if (joinedStatus is Map) {
      final color = _text(joinedStatus['color']);
      if (color != null) return color;
    }

    final status = _text(job['status'])?.toUpperCase();
    return switch (status) {
      'PENDIENTE' => '#F59E0B',
      'DIAGNOSTICO' => '#3B82F6',
      'ESPERANDO_APROBACION' => '#F59E0B',
      'ESPERANDO_REPUESTOS' => '#8B5CF6',
      'EN_CURSO' => '#06B6D4',
      'FINALIZADO' => '#10B981',
      'ENTREGADO' => '#16A34A',
      'CANCELADO' => '#EF4444',
      _ => null,
    };
  }

  /// Terminado sigue en el taller: es justo cuando el cliente pregunta si la
  /// puede retirar. La misma regla de `isMechanicJobIntakeInWorkshop`.
  bool _isOpenJob(Map<String, dynamic> job) {
    final status = _text(job['status'])?.toUpperCase();
    return status != 'ENTREGADO' && status != 'CANCELADO';
  }

  DateTime _jobSortDate(Map<String, dynamic> job) {
    return _dateValue(job['status_updated_at']) ??
        _dateValue(job['updated_at']) ??
        _dateValue(job['arrival_date']) ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }

  String? _bikeNameFromRow(Map<String, dynamic>? bike) {
    if (bike == null) return null;
    final parts = <String>[
      if (_text(bike['brand']) != null) _text(bike['brand'])!,
      if (_text(bike['model']) != null) _text(bike['model'])!,
      if (_text(bike['year']) != null) _text(bike['year'])!,
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  String? _invoiceStatusLabel(dynamic rawStatus) {
    final status = _text(rawStatus)?.toLowerCase();
    return switch (status) {
      'draft' => 'Borrador',
      'sent' => 'Enviada',
      'confirmed' => 'Confirmada',
      'paid' => 'Pagada',
      'overdue' => 'Vencida',
      'cancelled' || 'canceled' => 'Cancelada',
      _ => _text(rawStatus),
    };
  }

  String? _purchaseInvoiceStatusLabel(dynamic rawStatus) {
    final status = _text(rawStatus)?.toLowerCase();
    return switch (status) {
      'draft' => 'Borrador',
      'sent' => 'Enviada',
      'confirmed' => 'Confirmada',
      'received' => 'Recibida',
      'paid' => 'Pagada',
      'cancelled' || 'canceled' => 'Anulada',
      _ => _text(rawStatus),
    };
  }

  Set<String> _phoneLookupCandidates(String phone) {
    final trimmed = phone.trim();
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    final candidates = <String>{trimmed};
    if (digits.isNotEmpty) {
      candidates.add(digits);
      candidates.add('+$digits');
      if (digits.startsWith('56') && digits.length > 2) {
        final local = digits.substring(2);
        candidates.add(local);
        candidates.add('+56 $local');
        candidates.add('+56$local');
      } else {
        candidates.add('56$digits');
        candidates.add('+56$digits');
      }
    }
    return candidates.where((candidate) => candidate.trim().isNotEmpty).toSet();
  }

  Future<Map<String, ConversationContextHint>>
      _fetchContextHintsForConversations(List<dynamic> rawConversations) async {
    if (rawConversations.isEmpty) return {};

    // The tenant boundary is the RPC's (the caller's staff tenant), not a
    // client-side id.
    final conversationRows = <String, Map<String, dynamic>>{};
    final contextTypeByConversation = <String, String?>{};
    final contextIdByConversation = <String, String?>{};
    final customerIdByConversation = <String, String>{};
    final contactNameByConversation = <String, String>{};
    final supplierContactIdByConversation = <String, String>{};
    final supplierContactRowsById = <String, Map<String, dynamic>>{};
    final phoneByConversation = <String, String>{};
    final explicitJobIds = <String>{};
    final explicitInvoiceIds = <String>{};
    final explicitPurchaseInvoiceIds = <String>{};
    final supplierIdByConversation = <String, String>{};
    final orderIds = <String>{};
    final creatorIds = <String>{};

    for (final raw in rawConversations) {
      final row = _rowMap(raw);
      final conversationId = _text(row['id']);
      if (conversationId == null) continue;
      conversationRows[conversationId] = row;

      final (contextType, contextId) = _primaryContextFromConversation(row);
      contextTypeByConversation[conversationId] = contextType;
      contextIdByConversation[conversationId] = contextId;

      if (contextType == 'customer' && contextId != null) {
        customerIdByConversation[conversationId] = contextId;
      } else if (contextType == 'job' && contextId != null) {
        explicitJobIds.add(contextId);
      } else if (contextType == 'invoice' && contextId != null) {
        explicitInvoiceIds.add(contextId);
      } else if (contextType == 'purchase_invoice' && contextId != null) {
        explicitPurchaseInvoiceIds.add(contextId);
      } else if (contextType == 'supplier' && contextId != null) {
        supplierIdByConversation[conversationId] = contextId;
      } else if (contextType == 'order' && contextId != null) {
        orderIds.add(contextId);
      }

      final createdBy = _text(row['created_by']);
      if (createdBy != null && row['type'] == 'support') {
        creatorIds.add(createdBy);
      }
    }

    // One read brings every row the rules below may need (a superset); the
    // fifteen dependent round trips it replaces took about four seconds.
    final rows = _ContextHintRows.fromJson(
      await _client.rpc(
        'inbox_context_hint_rows_v1',
        params: {
          'p_conversation_ids': conversationRows.keys.toList(),
          'p_job_ids': explicitJobIds.toList(),
          'p_invoice_ids': explicitInvoiceIds.toList(),
          'p_purchase_invoice_ids': explicitPurchaseInvoiceIds.toList(),
          'p_order_ids': orderIds.toList(),
          'p_creator_ids': creatorIds.toList(),
          'p_supplier_ids': supplierIdByConversation.values.toSet().toList(),
        },
      ),
    );

    final customerRowsById = <String, Map<String, dynamic>>{};
    final customerRowsByAuthId = <String, Map<String, dynamic>>{};

    void captureCustomer(dynamic rawCustomer) {
      final customer = _rowMap(rawCustomer);
      final id = _text(customer['id']);
      if (id != null) customerRowsById[id] = customer;
      final authUserId = _text(customer['auth_user_id']);
      if (authUserId != null) customerRowsByAuthId[authUserId] = customer;
    }

    Future<void> loadCustomersByIds(Set<String> ids) async {
      final missingIds = ids.where((id) => !customerRowsById.containsKey(id));
      if (missingIds.isEmpty) return;
      for (final row
          in _ContextHintRows.where(rows.customers, 'id', missingIds.toSet())) {
        captureCustomer(row);
      }
    }

    try {
      final bindings = rows.bindings;

      final phoneCandidatesByConversation = <String, Set<String>>{};
      final allPhoneCandidates = <String>{};
      for (final rawBinding in bindings as List) {
        final binding = _rowMap(rawBinding);
        final conversationId = _text(binding['conversation_id']);
        if (conversationId == null) continue;

        final customerId = _text(binding['customer_id']);
        if (customerId != null) {
          customerIdByConversation[conversationId] = customerId;
        }

        final contactName = _text(binding['contact_name']);
        if (contactName != null) {
          contactNameByConversation[conversationId] = contactName;
        }
        final supplierContactId = _text(binding['supplier_contact_id']);
        if (supplierContactId != null) {
          supplierContactIdByConversation[conversationId] = supplierContactId;
        }

        final phone = _text(binding['external_phone_number']);
        if (phone != null) {
          phoneByConversation[conversationId] = phone;
          final candidates = _phoneLookupCandidates(phone);
          phoneCandidatesByConversation[conversationId] = candidates;
          allPhoneCandidates.addAll(candidates);
        }
      }

      // La persona del hilo, cuando el vínculo la conoce: manda sobre
      // cualquier deducción por número o nombre de perfil.
      if (supplierContactIdByConversation.isNotEmpty) {
        final contactRows = _ContextHintRows.where(
          rows.supplierContacts,
          'id',
          supplierContactIdByConversation.values.toSet(),
        );
        for (final rawContact in contactRows as List) {
          final contact = _rowMap(rawContact);
          final contactId = _text(contact['id']);
          if (contactId != null) supplierContactRowsById[contactId] = contact;
        }
      }

      if (allPhoneCandidates.isNotEmpty) {
        final customersByPhone =
            _ContextHintRows.where(rows.customers, 'phone', allPhoneCandidates);
        for (final rawCustomer in customersByPhone as List) {
          final customer = _rowMap(rawCustomer);
          captureCustomer(customer);
          final phone = _text(customer['phone']);
          final customerId = _text(customer['id']);
          if (phone == null || customerId == null) continue;
          for (final entry in phoneCandidatesByConversation.entries) {
            if (entry.value.contains(phone)) {
              customerIdByConversation.putIfAbsent(entry.key, () => customerId);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('⚠️ Error loading WhatsApp context hints: $e');
    }

    final supplierRowsById = <String, Map<String, dynamic>>{};
    final supplierPhoneCandidatesById = <String, Set<String>>{};
    try {
      for (final rawSupplier in rows.suppliers) {
        final supplier = _rowMap(rawSupplier);
        final supplierId = _text(supplier['id']);
        if (supplierId == null) continue;
        supplierRowsById[supplierId] = supplier;

        final candidates = <String>{};
        final phone =
            _text(supplier['sales_rep_phone']) ?? _text(supplier['phone']);
        final primaryPhone = _text(supplier['phone']);
        final salesRepPhone = _text(supplier['sales_rep_phone']);
        if (phone != null) candidates.addAll(_phoneLookupCandidates(phone));
        if (primaryPhone != null) {
          candidates.addAll(_phoneLookupCandidates(primaryPhone));
        }
        if (salesRepPhone != null) {
          candidates.addAll(_phoneLookupCandidates(salesRepPhone));
        }
        if (candidates.isNotEmpty) {
          supplierPhoneCandidatesById[supplierId] = candidates;
        }
      }

      for (final phoneEntry in phoneByConversation.entries) {
        final phoneCandidates = _phoneLookupCandidates(phoneEntry.value);
        for (final supplierEntry in supplierPhoneCandidatesById.entries) {
          if (phoneCandidates.intersection(supplierEntry.value).isNotEmpty) {
            supplierIdByConversation.putIfAbsent(
              phoneEntry.key,
              () => supplierEntry.key,
            );
            break;
          }
        }
      }
    } catch (e) {
      debugPrint('⚠️ Error loading supplier context hints: $e');
    }

    if (creatorIds.isNotEmpty) {
      try {
        for (final row in _ContextHintRows.where(
          rows.customers,
          'auth_user_id',
          creatorIds,
        )) {
          captureCustomer(row);
        }
        for (final entry in conversationRows.entries) {
          final createdBy = _text(entry.value['created_by']);
          if (createdBy == null) continue;
          final customer = customerRowsByAuthId[createdBy];
          final customerId = customer == null ? null : _text(customer['id']);
          if (customerId != null) {
            customerIdByConversation.putIfAbsent(entry.key, () => customerId);
          }
        }
      } catch (e) {
        debugPrint('⚠️ Error loading creator context customers: $e');
      }
    }

    final invoiceRowsById = <String, Map<String, dynamic>>{};
    Future<void> loadInvoicesByIds(Set<String> ids) async {
      final missingIds = ids.where((id) => !invoiceRowsById.containsKey(id));
      if (missingIds.isEmpty) return;
      for (final invoice in _ContextHintRows.where(
        rows.salesInvoices,
        'id',
        missingIds.toSet(),
      )) {
        final id = _text(invoice['id']);
        if (id != null) invoiceRowsById[id] = invoice;
      }
    }

    await loadInvoicesByIds(explicitInvoiceIds);

    final purchaseInvoiceRowsById = <String, Map<String, dynamic>>{};
    Future<void> loadPurchaseInvoicesByIds(Set<String> ids) async {
      final missingIds =
          ids.where((id) => !purchaseInvoiceRowsById.containsKey(id));
      if (missingIds.isEmpty) return;
      for (final invoice in _ContextHintRows.where(
        rows.purchaseInvoices,
        'id',
        missingIds.toSet(),
      )) {
        final id = _text(invoice['id']);
        if (id != null) purchaseInvoiceRowsById[id] = invoice;
      }
    }

    await loadPurchaseInvoicesByIds(explicitPurchaseInvoiceIds);
    for (final entry in contextIdByConversation.entries) {
      if (contextTypeByConversation[entry.key] != 'purchase_invoice') continue;
      final invoice = purchaseInvoiceRowsById[entry.value];
      final supplierId = invoice == null ? null : _text(invoice['supplier_id']);
      if (supplierId != null) supplierIdByConversation[entry.key] = supplierId;
    }

    for (final entry in contextIdByConversation.entries) {
      if (contextTypeByConversation[entry.key] != 'invoice') continue;
      final invoice = invoiceRowsById[entry.value];
      final customerId = invoice == null ? null : _text(invoice['customer_id']);
      if (customerId != null) customerIdByConversation[entry.key] = customerId;
      final customerName =
          invoice == null ? null : _text(invoice['customer_name']);
      if (customerName != null) {
        contactNameByConversation[entry.key] = customerName;
      }
    }

    if (orderIds.isNotEmpty) {
      try {
        final ordersById = <String, Map<String, dynamic>>{};
        for (final row
            in _ContextHintRows.where(rows.onlineOrders, 'id', orderIds)) {
          final order = _rowMap(row);
          final id = _text(order['id']);
          if (id != null) ordersById[id] = order;
        }
        for (final entry in contextIdByConversation.entries) {
          if (contextTypeByConversation[entry.key] != 'order') continue;
          final order = ordersById[entry.value];
          if (order == null) continue;
          final customerId = _text(order['customer_id']);
          if (customerId != null) {
            customerIdByConversation[entry.key] = customerId;
          }
          final customerName = _text(order['customer_name']);
          if (customerName != null) {
            contactNameByConversation[entry.key] = customerName;
          }
          final phone = _text(order['customer_phone']);
          if (phone != null) phoneByConversation[entry.key] = phone;
        }
      } catch (e) {
        debugPrint('⚠️ Error loading order context hints: $e');
      }
    }

    final activePurchaseInvoiceBySupplierId = <String, Map<String, dynamic>>{};
    final latestPurchaseInvoiceBySupplierId = <String, Map<String, dynamic>>{};
    final supplierIds = supplierIdByConversation.values.toSet();
    if (supplierIds.isNotEmpty) {
      try {
        // The bundle is ordered by date, newest first, like the former read.
        for (final rawInvoice in _ContextHintRows.where(
          rows.purchaseInvoices,
          'supplier_id',
          supplierIds,
        )) {
          final invoice = _rowMap(rawInvoice);
          final invoiceId = _text(invoice['id']);
          if (invoiceId != null) purchaseInvoiceRowsById[invoiceId] = invoice;

          final supplierId = _text(invoice['supplier_id']);
          if (supplierId == null) continue;
          latestPurchaseInvoiceBySupplierId.putIfAbsent(
            supplierId,
            () => invoice,
          );
          final latest = latestPurchaseInvoiceBySupplierId[supplierId];
          if (ConversationActivity.isPurchaseInProgress(
            status: _text(invoice['status']),
            date: _dateValue(invoice['date']),
            latest: _dateValue(latest?['date']),
          )) {
            activePurchaseInvoiceBySupplierId.putIfAbsent(
              supplierId,
              () => invoice,
            );
          }
        }
      } catch (e) {
        debugPrint(
            '⚠️ Error loading active supplier purchase context hints: $e');
      }
    }

    final jobRowsById = <String, Map<String, dynamic>>{};
    final jobRowsByInvoiceId = <String, Map<String, dynamic>>{};

    void captureJob(dynamic rawJob) {
      final job = _rowMap(rawJob);
      final id = _text(job['id']);
      if (id != null) jobRowsById[id] = job;
      final invoiceId = _text(job['invoice_id']);
      if (invoiceId != null) jobRowsByInvoiceId[invoiceId] = job;
    }

    Future<void> loadJobsByIds(Set<String> ids) async {
      final missingIds = ids.where((id) => !jobRowsById.containsKey(id));
      if (missingIds.isEmpty) return;
      for (final row
          in _ContextHintRows.where(rows.jobs, 'id', missingIds.toSet())) {
        captureJob(row);
      }
    }

    await loadJobsByIds(explicitJobIds);
    for (final entry in contextIdByConversation.entries) {
      if (contextTypeByConversation[entry.key] != 'job') continue;
      final job = jobRowsById[entry.value];
      final customerId = job == null ? null : _text(job['customer_id']);
      if (customerId != null) customerIdByConversation[entry.key] = customerId;
    }

    final invoiceIdsNeedingJob = {...explicitInvoiceIds};
    if (invoiceIdsNeedingJob.isNotEmpty) {
      for (final row in _ContextHintRows.where(
        rows.jobs,
        'invoice_id',
        invoiceIdsNeedingJob,
      )) {
        captureJob(row);
      }
    }

    await loadCustomersByIds(customerIdByConversation.values.toSet());

    final activeJobByCustomerId = <String, Map<String, dynamic>>{};
    final customerIds = customerIdByConversation.values.toSet();
    if (customerIds.isNotEmpty) {
      try {
        final jobs =
            _ContextHintRows.where(rows.jobs, 'customer_id', customerIds)
                .where(_isOpenJob)
                .toList()
              ..sort((a, b) => _jobSortDate(b).compareTo(_jobSortDate(a)));
        for (final job in jobs) {
          captureJob(job);
          final customerId = _text(job['customer_id']);
          if (customerId != null) {
            activeJobByCustomerId.putIfAbsent(customerId, () => job);
          }
        }
      } catch (e) {
        debugPrint('⚠️ Error loading active customer job context hints: $e');
      }
    }

    final selectedJobByConversation = <String, Map<String, dynamic>>{};
    final invoiceIdsToLoad = <String>{...explicitInvoiceIds};
    for (final conversationId in conversationRows.keys) {
      final contextType = contextTypeByConversation[conversationId];
      final contextId = contextIdByConversation[conversationId];
      final customerId = customerIdByConversation[conversationId];

      Map<String, dynamic>? job;
      if (contextType == 'job' && contextId != null) {
        job = jobRowsById[contextId];
      } else if (contextType == 'invoice' && contextId != null) {
        job = jobRowsByInvoiceId[contextId];
      }
      job ??= customerId == null ? null : activeJobByCustomerId[customerId];

      if (job != null) {
        selectedJobByConversation[conversationId] = job;
        final invoiceId = _text(job['invoice_id']);
        if (invoiceId != null) invoiceIdsToLoad.add(invoiceId);
      }
    }

    await loadInvoicesByIds(invoiceIdsToLoad);

    final bikeRowsById = <String, Map<String, dynamic>>{};
    final bikeNameByJobId = <String, String>{};
    final bikeIdByJobId = <String, String>{};
    final bikeIds = <String>{};
    final selectedJobIds = <String>{};
    for (final job in selectedJobByConversation.values) {
      final jobId = _text(job['id']);
      if (jobId != null) selectedJobIds.add(jobId);
      final bikeId = _text(job['bike_id']);
      if (bikeId != null) bikeIds.add(bikeId);
    }

    if (bikeIds.isNotEmpty) {
      for (final bike in _ContextHintRows.where(rows.bikes, 'id', bikeIds)) {
        final id = _text(bike['id']);
        if (id != null) bikeRowsById[id] = bike;
      }
    }

    if (selectedJobIds.isNotEmpty) {
      try {
        // The bundle is ordered by order_index, like the former read.
        for (final rawRow in _ContextHintRows.where(
          rows.jobBikes,
          'job_id',
          selectedJobIds,
        )) {
          final row = _rowMap(rawRow);
          final jobId = _text(row['job_id']);
          if (jobId == null || bikeNameByJobId.containsKey(jobId)) continue;
          final bikeId = _text(row['bike_id']);
          if (bikeId != null) bikeIdByJobId[jobId] = bikeId;
          final bike = row['bike'] is Map ? _rowMap(row['bike']) : null;
          final bikeName = _bikeNameFromRow(bike);
          if (bikeName != null) bikeNameByJobId[jobId] = bikeName;
        }
      } catch (e) {
        debugPrint('⚠️ Error loading context job bikes: $e');
      }
    }

    final result = <String, ConversationContextHint>{};
    for (final conversationId in conversationRows.keys) {
      final customerId = customerIdByConversation[conversationId];
      final customer = customerId == null ? null : customerRowsById[customerId];
      final job = selectedJobByConversation[conversationId];
      final contextType = contextTypeByConversation[conversationId];
      final contextId = contextIdByConversation[conversationId];
      final explicitInvoiceId = contextType == 'invoice' ? contextId : null;
      final explicitPurchaseInvoiceId =
          contextType == 'purchase_invoice' ? contextId : null;
      final jobInvoiceId = job == null ? null : _text(job['invoice_id']);
      final invoiceId = explicitInvoiceId ?? jobInvoiceId;
      final invoice = invoiceId == null ? null : invoiceRowsById[invoiceId];
      final supplierId = supplierIdByConversation[conversationId];
      final supplier = supplierId == null ? null : supplierRowsById[supplierId];
      final purchaseInvoice = explicitPurchaseInvoiceId == null
          ? (supplierId == null
              ? null
              : activePurchaseInvoiceBySupplierId[supplierId] ??
                  latestPurchaseInvoiceBySupplierId[supplierId])
          : purchaseInvoiceRowsById[explicitPurchaseInvoiceId];
      final jobId = job == null ? null : _text(job['id']);
      final jobBikeId = jobId == null ? null : bikeIdByJobId[jobId];
      final directBikeId = job == null ? null : _text(job['bike_id']);
      final bikeId = directBikeId ?? jobBikeId;
      final bikeName = jobId == null
          ? null
          : bikeNameByJobId[jobId] ?? _bikeNameFromRow(bikeRowsById[bikeId]);

      final linkedContactId = supplierContactIdByConversation[conversationId];
      final linkedContact = linkedContactId == null
          ? null
          : supplierContactRowsById[linkedContactId];
      final hint = ConversationContextHint(
        customerId: customerId,
        customerName: _text(customer == null ? null : customer['name']) ??
            contactNameByConversation[conversationId],
        customerImageUrl:
            _text(customer == null ? null : customer['image_url']),
        phone: _text(customer == null ? null : customer['phone']) ??
            _text(supplier == null ? null : supplier['sales_rep_phone']) ??
            _text(supplier == null ? null : supplier['phone']) ??
            phoneByConversation[conversationId],
        primaryContextType: contextType,
        primaryContextId: contextId,
        jobId: jobId,
        jobNumber: job == null ? null : _text(job['job_number']),
        jobStatus: job == null
            ? null
            : (job['job_status'] is Map
                    ? _text((job['job_status'] as Map)['name'])
                    : null) ??
                _jobStatusLabel(job['status']),
        jobStatusColor: job == null ? null : _jobStatusColor(job),
        bikeId: bikeId,
        bikeName: bikeName,
        invoiceId: invoiceId,
        invoiceNumber:
            invoice == null ? null : _text(invoice['invoice_number']),
        invoiceStatus:
            invoice == null ? null : _invoiceStatusLabel(invoice['status']),
        invoiceBalance:
            invoice == null ? null : _doubleValue(invoice['balance']),
        invoiceTotal: invoice == null ? null : _doubleValue(invoice['total']),
        supplierId: supplierId,
        supplierName: _text(supplier == null ? null : supplier['name']) ??
            (purchaseInvoice == null
                ? null
                : _text(purchaseInvoice['supplier_name'])),
        supplierImageUrl:
            _text(supplier == null ? null : supplier['image_url']),
        supplierPhone:
            _text(supplier == null ? null : supplier['sales_rep_phone']) ??
                _text(supplier == null ? null : supplier['phone']) ??
                phoneByConversation[conversationId],
        whatsAppPhone: phoneByConversation[conversationId],
        contactPersonName:
            (linkedContact == null ? null : _text(linkedContact['name'])) ??
                (supplier == null
                    ? null
                    : supplierContactPersonName(
                        supplierName: _text(supplier['name']),
                        bindingContactName:
                            contactNameByConversation[conversationId],
                        threadPhone: phoneByConversation[conversationId],
                        salesRepName: _text(supplier['sales_rep_name']),
                        salesRepPhone: _text(supplier['sales_rep_phone']),
                      )),
        contactPersonId:
            linkedContact == null ? null : _text(linkedContact['id']),
        contactPersonRole:
            linkedContact == null ? null : _text(linkedContact['role']),
        contactPersonIsActive:
            linkedContact == null ? null : linkedContact['is_active'] != false,
        contactPersonIsPrimary:
            linkedContact == null ? null : linkedContact['is_primary'] == true,
        supplierPrimaryContactName:
            supplier == null ? null : _text(supplier['sales_rep_name']),
        purchaseInvoiceId:
            purchaseInvoice == null ? null : _text(purchaseInvoice['id']),
        purchaseInvoiceNumber: purchaseInvoice == null
            ? null
            : _text(purchaseInvoice['invoice_number']),
        purchaseInvoiceStatus: purchaseInvoice == null
            ? null
            : _purchaseInvoiceStatusLabel(purchaseInvoice['status']),
        purchaseInvoiceBalance: purchaseInvoice == null
            ? null
            : _doubleValue(purchaseInvoice['balance']),
        purchaseInvoiceTotal: purchaseInvoice == null
            ? null
            : _doubleValue(purchaseInvoice['total']),
      );

      if (hint.hasCustomer || hint.hasSupplier || hint.hasOperationalContext) {
        result[conversationId] = hint;
      }
    }

    return result;
  }

  /// Refreshes only the derived business context shown beside inbox rows.
  /// Conversation previews and unread counts have their own faster read path.
  Future<Map<String, ConversationContextHint>> getConversationContextHints(
    List<Conversation> conversations,
  ) async {
    final conversationIds =
        conversations.map((conversation) => conversation.id).toList();
    final contextsByConversation = <String, List<Map<String, dynamic>>>{};
    if (conversationIds.isNotEmpty) {
      try {
        final contextRows = await _client
            .from('conversation_contexts')
            .select(
              'conversation_id, context_type, context_id, is_primary',
            )
            .inFilter('conversation_id', conversationIds);
        for (final rawContext in contextRows as List) {
          final context = _rowMap(rawContext);
          final conversationId = _text(context['conversation_id']);
          if (conversationId == null) continue;
          contextsByConversation
              .putIfAbsent(conversationId, () => [])
              .add(context);
        }
      } catch (error) {
        debugPrint('⚠️ Error loading conversation context links: $error');
      }
    }

    final rows = conversations
        .map(
          (conversation) => <String, dynamic>{
            'id': conversation.id,
            'type': conversation.type,
            'channel': conversation.channel,
            'created_by': conversation.createdBy,
            'context_type': conversation.contextType,
            'context_id': conversation.contextId,
            'conversation_contexts':
                contextsByConversation[conversation.id] ?? const [],
          },
        )
        .toList(growable: false);
    return _optionalContextHints(rows);
  }

  Future<Map<String, ConversationContextHint>> _optionalContextHints(
    List<dynamic> rows,
  ) async {
    try {
      return await _fetchContextHintsForConversations(rows);
    } catch (e) {
      debugPrint('⚠️ Error loading context hint rows: $e');
      return {};
    }
  }

  Future<void> _addCurrentUserAsParticipant({
    required String conversationId,
    required String userId,
    String? tenantId,
    String role = 'member',
  }) async {
    try {
      final data = {
        'conversation_id': conversationId,
        'user_id': userId,
        'role': role,
        if (tenantId != null) 'tenant_id': tenantId,
      };
      await _client.from('conversation_participants').insert(data);
    } catch (error) {
      if (!_isDuplicateParticipantError(error)) rethrow;
    }
  }

  Future<Set<String>> getConversationIdsForContext({
    required String contextType,
    required String contextId,
  }) async {
    final normalizedContextType = _normalizeConversationContextType(
      contextType,
    );
    if (normalizedContextType == null || contextId.isEmpty) return {};

    final activeRows = await _client
        .from('conversations')
        .select('id')
        .eq('context_type', normalizedContextType)
        .eq('context_id', contextId);

    final contextRows = await _client
        .from('conversation_contexts')
        .select('conversation_id')
        .eq('context_type', normalizedContextType)
        .eq('context_id', contextId);

    return {
      for (final row in activeRows) row['id']?.toString(),
      for (final row in contextRows) row['conversation_id']?.toString(),
    }.whereType<String>().toSet();
  }

  /// Los hilos antiguos pueden tener el folio sólo en el título. Mantener la
  /// misma búsqueda por contenido del lateral, limitada a folios sin comodines.
  Future<Set<String>> getConversationIdsByTitle(String identifier) async {
    final folio = identifier.trim();
    if (!RegExp(r'^(PG|FV|INV)-[0-9]+$', caseSensitive: false)
        .hasMatch(folio)) {
      return {};
    }
    final rows = await _client
        .from('conversations')
        .select('id')
        .ilike('title', '%$folio%');
    return {for (final row in rows) row['id'] as String};
  }

  Future<List<Conversation>> getConversations({
    String? type,
    bool includeContextHints = true,
  }) async {
    final userId = currentUserId;
    if (userId == null) return [];
    return _readInbox(userId, type, includeContextHints);
  }

  /// Un resultado vacío para un id elimina esa fila de la bandeja. Por eso
  /// una lectura parcial fallida debe llegar al propietario de la lista.
  Future<List<Conversation>> getConversationsByIds(
    Set<String> conversationIds, {
    String? type,
    bool includeContextHints = true,
  }) async {
    if (conversationIds.isEmpty) return [];
    final userId = currentUserId;
    if (userId == null) throw StateError('Se necesita una sesión activa');

    // El último mensaje devuelve hasta tres filas por chat y admite 500 ids.
    // Los nombres usan filtros en la URL. Mantener ambos dentro de sus límites.
    const batchSize = 100;
    final ids = conversationIds.toList(growable: false);
    final result = <Conversation>[];
    for (var start = 0; start < ids.length; start += batchSize) {
      result.addAll(await _readInbox(
        userId,
        type,
        includeContextHints,
        requestedIds: ids.skip(start).take(batchSize).toSet(),
      ));
      if (userId != currentUserId) {
        throw StateError('La sesión cambió durante la lectura de mensajes');
      }
    }
    if (ids.length > batchSize) result.sort(Conversation.compareActivity);
    return result;
  }

  Future<List<Conversation>> _readInbox(
    String userId,
    String? type,
    bool includeContextHints, {
    Set<String>? requestedIds,
  }) async {
    final stopwatch = Stopwatch()..start();
    final filter = type == 'support' || type == 'internal' ? type : null;
    final changes = requestedIds == null
        ? null
        : await _inboxChanges(requestedIds.toList(), filter);
    final rows = changes?.conversations ??
        await _client.rpc('inbox_conversations_v1', params: {
          'p_type': filter,
        });
    final data = (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
    _debugInboxService(
      'getConversations:baseRows',
      stopwatch,
      details: {
        'type': type ?? 'all',
        'rows': data.length,
        'includeContextHints': includeContextHints,
      },
    );

    if (userId != currentUserId) {
      throw StateError('La sesión cambió durante la lectura de mensajes');
    }
    if (data.isEmpty) return [];
    final conversationIds = data.map((json) => json['id'] as String).toSet();
    if (requestedIds != null && !requestedIds.containsAll(conversationIds)) {
      throw StateError('La bandeja devolvió conversaciones no solicitadas');
    }

    // Collect support conversation IDs and creator IDs to fetch customer names
    // and WhatsApp contact names in batch.
    final Set<String> supportConversationIds = {};
    final Set<String> creatorIds = {};
    for (var json in data) {
      final createdBy = json['created_by'];
      if (createdBy != null && json['type'] == 'support') {
        creatorIds.add(createdBy);
      }
      if (json['type'] == 'support' && json['id'] != null) {
        supportConversationIds.add(json['id'].toString());
      }
    }

    final unreadFuture = (() async {
      final List<dynamic> rows = changes?.unread ??
          await _client
              .from('conversation_unread_counts')
              .select('conversation_id, unread_count')
              .eq('user_id', userId);
      _debugInboxService(
        'getConversations:unread',
        stopwatch,
        details: {'rows': rows.length},
      );
      return rows;
    })();

    final latestMessagesFuture = (() async {
      final latestMessages = changes == null
          ? await _fetchLatestMessagesForConversations(conversationIds)
          : _latestByConversation(changes.latest);
      _debugInboxService(
        'getConversations:latestMessages',
        stopwatch,
        details: {'rows': latestMessages.length},
      );
      return latestMessages;
    })();

    final whatsappNamesFuture = (() async {
      if (!includeContextHints || supportConversationIds.isEmpty) {
        _debugInboxService(
          'getConversations:whatsappNames',
          stopwatch,
          details: {'skipped': true},
        );
        return <dynamic>[];
      }

      try {
        final response = await _client
            .from('whatsapp_conversation_bindings')
            .select('conversation_id, contact_name, external_phone_number')
            .inFilter(
              'conversation_id',
              supportConversationIds.toList(),
            );
        final rows = response as List<dynamic>;
        _debugInboxService(
          'getConversations:whatsappNames',
          stopwatch,
          details: {'rows': rows.length},
        );
        return rows;
      } catch (e) {
        if (requestedIds != null) rethrow;
        debugPrint('Error fetching WhatsApp contact names: $e');
        return <dynamic>[];
      }
    })();

    final customerNamesFuture = (() async {
      if (!includeContextHints || creatorIds.isEmpty) {
        _debugInboxService(
          'getConversations:customerNames',
          stopwatch,
          details: {'skipped': true},
        );
        return <dynamic>[];
      }

      try {
        final response = await _client
            .from('customers')
            .select('auth_user_id, name')
            .inFilter('auth_user_id', creatorIds.toList());
        final rows = response as List<dynamic>;
        _debugInboxService(
          'getConversations:customerNames',
          stopwatch,
          details: {'rows': rows.length},
        );
        return rows;
      } catch (e) {
        if (requestedIds != null) rethrow;
        debugPrint('Error fetching customer names: $e');
        return <dynamic>[];
      }
    })();

    final contextHintsFuture = (() async {
      if (!includeContextHints) {
        _debugInboxService(
          'getConversations:contextHints',
          stopwatch,
          details: {
            'included': false,
            'rows': 0,
          },
        );
        return <String, ConversationContextHint>{};
      }

      final hints = requestedIds == null
          ? await _optionalContextHints(data)
          : await _fetchContextHintsForConversations(data);
      _debugInboxService(
        'getConversations:contextHints',
        stopwatch,
        details: {
          'included': true,
          'rows': hints.length,
        },
      );
      return hints;
    })();

    final inboxPieces = await Future.wait<dynamic>([
      unreadFuture,
      latestMessagesFuture,
      whatsappNamesFuture,
      customerNamesFuture,
      contextHintsFuture,
    ]);
    final unreadResponse = inboxPieces[0] as List<dynamic>;
    final latestMessages = inboxPieces[1] as Map<String, Map<String, dynamic>>;
    final whatsappNameRows = inboxPieces[2] as List<dynamic>;
    final customerNameRows = inboxPieces[3] as List<dynamic>;
    final contextHints = inboxPieces[4] as Map<String, ConversationContextHint>;

    final Map<String, int> unreadMap = {};
    for (var row in unreadResponse) {
      final conversationId = row['conversation_id']?.toString();
      if (conversationId == null) continue;
      unreadMap[conversationId] = row['unread_count'] ?? 0;
    }

    final Map<String, String> whatsappContactNames = {};
    for (final binding in whatsappNameRows) {
      final conversationId = binding['conversation_id']?.toString();
      final contactName = binding['contact_name']?.toString().trim();
      final phone = binding['external_phone_number']?.toString().trim();
      if (conversationId == null) continue;
      if (contactName != null && contactName.isNotEmpty) {
        whatsappContactNames[conversationId] = contactName;
      } else if (phone != null && phone.isNotEmpty) {
        whatsappContactNames[conversationId] = phone;
      }
    }

    // Fetch customer names for creators
    Map<String, String> customerNames = {};
    for (var c in customerNameRows) {
      if (c['auth_user_id'] != null && c['name'] != null) {
        customerNames[c['auth_user_id']] = c['name'];
      }
    }

    final conversations = data.map((json) {
      // Inject unread count and creator name into json before parsing.
      final conversationId = json['id']?.toString();
      final latestMessage =
          conversationId == null ? null : latestMessages[conversationId];
      final participates = _currentUserParticipates(json, userId);
      final serverUnreadCount =
          conversationId == null ? 0 : unreadMap[conversationId] ?? 0;
      json['unread_count'] = serverUnreadCount > 0
          ? serverUnreadCount
          : _needsSharedInboxUnreadHint(
              conversation: json,
              latestMessage: latestMessage,
              userId: userId,
              currentUserParticipates: participates,
            )
              ? 1
              : 0;
      if (latestMessage != null) {
        final lastMessage = latestMessage;
        json['last_message_id'] = lastMessage['id'];
        json['last_message_sequence'] = lastMessage['message_sequence'];
        json['last_message_content'] = lastMessage['content'];
        json['last_message_type'] = lastMessage['type'];
        json['last_message_metadata'] = lastMessage['metadata'];
        json['last_message_direction'] = lastMessage['message_direction'];
        json['last_message_external_status'] = lastMessage['external_status'];
        json['last_message_is_mine'] =
            lastMessage['sender_id']?.toString() == userId;
        json['last_message_sender_id'] = lastMessage['sender_id'];
      }
      final createdBy = json['created_by'];
      if (conversationId != null &&
          whatsappContactNames.containsKey(conversationId)) {
        json['creator_name'] = whatsappContactNames[conversationId];
      } else if (createdBy != null && customerNames.containsKey(createdBy)) {
        json['creator_name'] = customerNames[createdBy];
      }
      final contextHint =
          conversationId == null ? null : contextHints[conversationId];
      if (contextHint != null) {
        json['context_hint'] = contextHint.toJson();
      }
      return Conversation.fromJson(json);
    }).toList();
    _debugInboxService(
      'getConversations:done',
      stopwatch,
      details: {'rows': conversations.length},
    );
    return conversations;
  }

  /// Lo que la lista muestra de esos chats, en una pregunta
  /// (`inbox_changes_v1`). Eran tres, en dos viajes, y las hacía cada aparato
  /// con cada mensaje de cualquier chat.
  Future<
      ({
        List<dynamic> conversations,
        List<dynamic> unread,
        List<dynamic> latest
      })> _inboxChanges(List<String> ids, String? type) async {
    final asked = {'p_conversation_ids': ids};
    try {
      final answer = await _client.rpc('inbox_changes_v1',
          params: {...asked, 'p_type': type}) as Map<String, dynamic>;
      return (
        conversations: answer['conversations'] as List,
        unread: answer['unread'] as List,
        latest: answer['latest'] as List,
      );
    } on PostgrestException catch (error) {
      // Una base sin la migración 20261231850000 contesta de a una.
      if (error.code != 'PGRST202') rethrow;
      final answers = await Future.wait<dynamic>([
        _client.rpc('inbox_conversations_by_ids_v1',
            params: {...asked, 'p_type': type}),
        _client.rpc('inbox_unread_counts_by_ids_v1', params: asked),
        _client.rpc('inbox_latest_messages_v1', params: asked),
      ]);
      return (
        conversations: answers[0] as List,
        unread: answers[1] as List,
        latest: answers[2] as List,
      );
    }
  }

  Future<Map<String, Map<String, dynamic>>>
      _fetchLatestMessagesForConversations(Set<String> conversationIds) async {
    if (conversationIds.isEmpty) return {};

    try {
      // One read that decides access once per conversation and returns the
      // three newest rows of each, newest first. The former cross-conversation
      // sort paid row-level security per message row (2.1 s on average).
      return _latestByConversation(await _client.rpc(
        'inbox_latest_messages_v1',
        params: {'p_conversation_ids': conversationIds.toList()},
      ) as List<dynamic>);
    } catch (e) {
      debugPrint('⚠️ Error fetching latest message previews: $e');
      return {};
    }
  }

  Map<String, Map<String, dynamic>> _latestByConversation(List<dynamic> rows) {
    final latestByConversation = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final message = Map<String, dynamic>.from(row as Map);
      if (isUnsupportedWhatsAppCompanionRow(message)) continue;

      final conversationId = message['conversation_id']?.toString();
      if (conversationId == null) continue;
      latestByConversation.putIfAbsent(conversationId, () => message);
    }
    return latestByConversation;
  }

  bool _currentUserParticipates(dynamic conversation, String userId) {
    final participants = conversation['conversation_participants'];
    if (participants is! List) return false;

    return participants.any(
      (participant) => participant['user_id']?.toString() == userId,
    );
  }

  bool _needsSharedInboxUnreadHint({
    required dynamic conversation,
    required Map<String, dynamic>? latestMessage,
    required String userId,
    required bool currentUserParticipates,
  }) {
    if (latestMessage == null || currentUserParticipates) return false;
    if (conversation['type']?.toString() != 'support') return false;

    final status = conversation['status']?.toString();
    if (status == 'resolved' || status == 'rejected') return false;

    final messageType = latestMessage['type']?.toString();
    if (messageType == 'system') return false;

    final senderId = latestMessage['sender_id']?.toString();
    if (senderId == userId) return false;

    final direction = latestMessage['message_direction']?.toString();
    if (direction == 'outbound') return false;

    final createdAt = DateTime.tryParse(
      latestMessage['created_at']?.toString() ?? '',
    );
    if (createdAt == null) return false;

    final staffLastReadAt = _dateValue(conversation['staff_last_read_at']);
    if (staffLastReadAt != null && !createdAt.isAfter(staffLastReadAt)) {
      return false;
    }

    if (DateTime.now().difference(createdAt.toLocal()) >
        const Duration(days: 7)) {
      return false;
    }

    // Shared WhatsApp/web support threads may not have a staff participant row
    // yet. Until the current user opens the chat, show one clear unread hint.
    return direction == 'inbound' || senderId == null || senderId.isNotEmpty;
  }

  /// Fetch all conversations linked to a specific customer (via conversation_contexts)
  Future<List<Conversation>> getConversationsForCustomer(
      String customerId) async {
    // Collect all conversation IDs related to this customer:
    // 1. Direct: context_type='customer', context_id=customerId
    // 2. Via their jobs: context_type='job', context_id IN customer's job IDs
    // 3. Via their invoices: context_type='invoice', context_id IN customer's invoice IDs

    // Fetch job IDs and invoice IDs for this customer in parallel, plus direct contexts
    final tenantId = await _requireTenantId();
    final results = await Future.wait([
      // Direct customer contexts
      _client
          .from('conversation_contexts')
          .select('conversation_id')
          .eq('context_type', 'customer')
          .eq('context_id', customerId)
          .eq('tenant_id', tenantId),
      // Job IDs for this customer
      _client
          .from('mechanic_jobs')
          .select('id')
          .eq('customer_id', customerId)
          .eq('tenant_id', tenantId),
      // Invoice IDs for this customer
      _client
          .from('sales_invoices')
          .select('id')
          .eq('customer_id', customerId)
          .eq('tenant_id', tenantId),
    ]);

    final Set<String> ids = {};

    // Add direct context conversation IDs
    for (var row in results[0] as List) {
      ids.add(row['conversation_id'] as String);
    }

    // Collect job IDs and invoice IDs
    final jobIds = (results[1] as List).map((r) => r['id'] as String).toList();
    final invoiceIds =
        (results[2] as List).map((r) => r['id'] as String).toList();

    // Fetch job-linked conversation IDs
    if (jobIds.isNotEmpty) {
      final jobContexts = await _client
          .from('conversation_contexts')
          .select('conversation_id')
          .eq('context_type', 'job')
          .inFilter('context_id', jobIds)
          .eq('tenant_id', tenantId);
      for (var row in jobContexts as List) {
        ids.add(row['conversation_id'] as String);
      }
    }

    // Fetch invoice-linked conversation IDs
    if (invoiceIds.isNotEmpty) {
      final invoiceContexts = await _client
          .from('conversation_contexts')
          .select('conversation_id')
          .eq('context_type', 'invoice')
          .inFilter('context_id', invoiceIds)
          .eq('tenant_id', tenantId);
      for (var row in invoiceContexts as List) {
        ids.add(row['conversation_id'] as String);
      }
    }

    if (ids.isEmpty) return [];

    final data = await _client
        .from('conversations')
        .select(
            '*, conversation_participants(user_id), conversation_contexts(*)')
        .inFilter('id', ids.toList())
        .eq('tenant_id', tenantId)
        .order('last_message_at', ascending: false);

    // Inject unread counts
    final userId = currentUserId;
    Map<String, int> unreadMap = {};
    if (userId != null) {
      final unreadResponse = await _client
          .from('conversation_unread_counts')
          .select('conversation_id, unread_count')
          .eq('user_id', userId);
      for (var row in unreadResponse) {
        unreadMap[row['conversation_id']] = row['unread_count'] ?? 0;
      }
    }

    return (data as List).map((json) {
      json['unread_count'] = unreadMap[json['id']] ?? 0;
      return Conversation.fromJson(json);
    }).toList();
  }

  /// Mark a conversation as read for the current user
  Future<void> markAsRead(
    String conversationId, {
    required String readThroughMessageId,
  }) async {
    if (currentUserId == null) throw Exception('Not authenticated');
    if (conversationId.trim().isEmpty || readThroughMessageId.trim().isEmpty) {
      throw Exception('La evidencia de lectura está incompleta');
    }

    await _client.rpc('mark_conversation_read', params: {
      'p_conversation_id': conversationId,
      'p_read_through_message_id': readThroughMessageId,
    });
  }

  /// Build a portable, audit-friendly snapshot of one conversation.
  ///
  /// This complements tenant-level database backups with a focused chat export
  /// that staff can download directly from the conversation info panel.
  Future<Map<String, dynamic>> getConversationArchiveSnapshot(
    String conversationId,
  ) async {
    final tenantId = await _requireTenantId();
    final conversation = await _client
        .from('conversations')
        .select()
        .eq('id', conversationId)
        .eq('tenant_id', tenantId)
        .single();

    final results = await Future.wait<dynamic>([
      _client
          .from('conversation_participants')
          .select()
          .eq('conversation_id', conversationId)
          .eq('tenant_id', tenantId),
      _client
          .from('conversation_contexts')
          .select()
          .eq('conversation_id', conversationId)
          .eq('tenant_id', tenantId)
          .order('added_at', ascending: true),
      _client
          .from('messages')
          .select()
          .eq('conversation_id', conversationId)
          .eq('tenant_id', tenantId)
          .order('message_sequence', ascending: true)
          .order('created_at', ascending: true),
      _client
          .from('whatsapp_conversation_bindings')
          .select()
          .eq('conversation_id', conversationId)
          .eq('tenant_id', tenantId),
    ]);

    final participants = List<Map<String, dynamic>>.from(results[0] as List);
    final contexts = List<Map<String, dynamic>>.from(results[1] as List);
    final messages = List<Map<String, dynamic>>.from(results[2] as List);
    final whatsappBindings =
        List<Map<String, dynamic>>.from(results[3] as List);

    final channelIds = whatsappBindings
        .map((binding) => binding['channel_id']?.toString())
        .whereType<String>()
        .toSet()
        .toList();

    List<Map<String, dynamic>> whatsappChannels = [];
    if (channelIds.isNotEmpty) {
      final channels = await _client
          .from('whatsapp_channels')
          .select(
            'id, tenant_id, phone_number_id, business_account_id, display_name, display_phone_number, is_active, created_at, updated_at',
          )
          .inFilter('id', channelIds)
          .eq('tenant_id', tenantId);
      whatsappChannels = List<Map<String, dynamic>>.from(channels as List);
    }

    final attachmentCount = messages.where((message) {
      final type = message['type']?.toString();
      final metadata = message['metadata'];
      return type == 'image' ||
          type == 'file' ||
          (metadata is Map &&
              [
                'attachment_id',
                'url',
                'media_url',
                'documentUrl',
                'document_url'
              ].any(
                (key) => metadata.containsKey(key),
              ));
    }).length;
    final attachmentManifest = messages
        .map((message) {
          final metadata = message['metadata'];
          if (metadata is! Map) return null;
          final attachmentId = metadata['attachment_id']?.toString().trim();
          final storageBucket =
              metadata['storage_bucket'] ?? metadata['storageBucket'];
          final storagePath =
              metadata['storage_path'] ?? metadata['storagePath'];
          final manifest = <String, dynamic>{
            'message_id': message['id'],
            'created_at': message['created_at'],
            'type': message['type'],
            'filename': metadata['filename'] ??
                metadata['documentFilename'] ??
                metadata['document_filename'],
            'content_type': metadata['contentType'] ?? metadata['content_type'],
            'size_bytes': metadata['sizeBytes'] ?? metadata['size_bytes'],
            if (attachmentId != null && attachmentId.isNotEmpty)
              'attachment_id': attachmentId,
            if (storageBucket != null) 'storage_bucket': storageBucket,
            if (storagePath != null) 'storage_path': storagePath,
          };

          if (attachmentId != null &&
              attachmentId.isNotEmpty &&
              storageBucket == MessagingAttachmentService.bucketName &&
              storagePath != null) {
            return manifest;
          }

          final legacyCandidates = [
            metadata['url'],
            metadata['media_url'],
            metadata['documentUrl'],
            metadata['document_url'],
            if (message['type'] == 'image' || message['type'] == 'file')
              message['content'],
          ];
          final expectedHost = Uri.tryParse(_client.storage.url)?.host;
          for (final candidate in legacyCandidates) {
            if (MessagingAttachmentService.isTrustedLegacyPublicUrl(
              candidate?.toString(),
              expectedStorageHost: expectedHost,
            )) {
              return {...manifest, 'legacy_url': candidate};
            }
          }
          return null;
        })
        .whereType<Map<String, dynamic>>()
        .toList();

    final externalMessageCount = messages
        .where((message) => message['external_provider'] != null)
        .length;

    return {
      'archive_version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'conversation_id': conversationId,
      'summary': {
        'message_count': messages.length,
        'participant_count': participants.length,
        'context_count': contexts.length,
        'attachment_reference_count': attachmentCount,
        'external_message_count': externalMessageCount,
      },
      'conversation': conversation,
      'participants': participants,
      'contexts': contexts,
      'messages': messages,
      'attachment_manifest': attachmentManifest,
      'whatsapp_bindings': whatsappBindings,
      'whatsapp_channels': whatsappChannels,
    };
  }

  /// Get messages stream for a specific conversation.
  ///
  /// With [staffTenantId] (the ERP) nothing subscribes to `postgres_changes`:
  /// the recent window is read through PostgREST, and after that only the
  /// messages the tenant's messaging topic says changed ([openChatStream],
  /// migration `20260916010000`). Dos equipos con un chat abierto mantenían
  /// viva la revisión de cambios de la base toda la noche (2026-12-04). A
  /// store customer has no tenant profile and keeps the RLS-scoped stream.
  ///
  /// [missed]: el número de un mensaje de este chat que la lista ya muestra y
  /// aquí no está.
  Stream<List<Message>> getMessagesStream(
    String conversationId, {
    String? staffTenantId,
    Stream<int>? missed,
  }) {
    List<Message> timeline(List<Map<String, dynamic>> data) {
      final messages = data
          .map((json) => Message.fromJson(json, currentUserId: currentUserId))
          .where((message) => !isUnsupportedWhatsAppCompanionMessage(message))
          .toList()
        ..sort(compareMessageTimelineOrder);
      return messages;
    }

    if (staffTenantId != null && staffTenantId.isNotEmpty) {
      return openChatStream(
        read: ({ids, required limit}) async {
          final chat = _client
              .from('messages')
              .select()
              .eq('conversation_id', conversationId);
          final rows =
              await (ids == null ? chat : chat.inFilter('id', ids.toList()))
                  .order('message_sequence', ascending: false)
                  .limit(limit);
          return timeline([
            for (final row in rows) Map<String, dynamic>.from(row),
          ]);
        },
        listen: (
            {required onMessage,
            required onReceipt,
            required onMissed,
            required onGap}) async {
          final topic = messagingTopic(staffTenantId);
          // Con el tema ya andando no hubo un rato sin señal: lo que cambie
          // desde ahora llega, y la primera lectura trae lo anterior.
          var away = !TenantBroadcastHub.instance.isLive(topic);
          final again = missed?.listen(onMissed);
          final listener = await TenantBroadcastHub.instance.listen(
            client: _client,
            topic: topic,
            onEvent: (payload) {
              if (payload['table'] != 'messages') return;
              if (_text(payload['conversation_id']) != conversationId) return;
              final id = _text(payload['message_id']);
              final status = payload['operation'] == 'update'
                  ? _text(payload['external_status'])
                  : null;
              id != null && status != null
                  ? onReceipt(id, status)
                  : onMessage(id);
            },
            onStatus: (status, _) {
              final live = status == TenantBroadcastStatus.subscribed;
              if (live && away) onGap();
              away = !live;
            },
          );
          return () async {
            await again?.cancel();
            await listener.cancel();
          };
        },
      );
    }

    return _client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('message_sequence', ascending: false)
        .limit(recentMessageStreamLimit)
        .map(timeline);
  }

  /// El chat abierto: lo último al abrirlo y, desde ahí, sólo lo que cambia.
  ///
  /// **Por qué (2026-12-31).** Cada aviso leía otra vez los 250 últimos
  /// mensajes: hasta 457 kB, y cuatro veces por un WhatsApp que sale (enviado,
  /// aceptado, entregado, leído). El aviso ya dice cuál cambió, y un visto dice
  /// además en qué quedó ([paintedReceipt]): ése no se lee.
  ///
  /// Broadcast no repite lo que mandó mientras nadie escuchaba: cuando la señal
  /// vuelve se lee lo último ([afterGapLimit]), siempre. Antes la segunda vuelta
  /// en cinco minutos no leía nada, y lo que llegó en ese corte no aparecía en
  /// el chat abierto hasta el próximo mensaje.
  @visibleForTesting
  static Stream<List<Message>> openChatStream({
    required Future<List<Message>> Function({
      Set<String>? ids,
      required int limit,
    }) read,
    required Future<Future<void> Function()> Function({
      required ValueChanged<String?> onMessage,
      required void Function(String id, String status) onReceipt,
      required ValueChanged<int> onMissed,
      required VoidCallback onGap,
    }) listen,
  }) {
    late final StreamController<List<Message>> controller;
    Future<void> Function()? cancel;
    var closed = false;
    var reading = false;
    // Lo que falta leer: todo, lo último, o éstos.
    var whole = true;
    var latest = false;
    final changed = <String>{};
    final known = <String, Message>{};
    var newest = 0;
    var missed = 0;

    void show() {
      final timeline = known.values.toList()..sort(compareMessageTimelineOrder);
      while (timeline.length > recentMessageStreamLimit) {
        known.remove(timeline.removeAt(0).id);
      }
      controller.add(timeline);
    }

    bool waits() {
      if (whole || latest || changed.isNotEmpty) return true;
      // La lista ya muestra uno que aquí no llegó. Se mira al terminar de leer:
      // casi siempre es el mismo que venía en camino.
      if (missed <= newest) return false;
      missed = 0;
      return latest = true;
    }

    Future<void> pump() async {
      if (closed || reading) return;
      reading = true;
      try {
        while (waits()) {
          final List<Message> rows;
          final opening = whole;
          if (whole) {
            whole = latest = false;
            changed.clear();
            rows = await read(limit: recentMessageStreamLimit);
          } else if (latest) {
            latest = false;
            rows = await read(limit: afterGapLimit);
          } else {
            final ids = changed.take(50).toSet();
            changed.removeAll(ids);
            rows = await read(ids: ids, limit: ids.length);
          }
          if (closed) return;
          // Un mensaje que esta persona no puede ver no trae nada.
          if (rows.isEmpty && !opening) continue;
          for (final message in rows) {
            known[message.id] = keepStrongerReceipt(message, known[message.id]);
            newest = math.max(newest, message.messageSequence ?? 0);
          }
          show();
        }
      } catch (error, stackTrace) {
        // No se sabe qué faltó: el próximo aviso lee todo.
        whole = true;
        if (!closed) controller.addError(error, stackTrace);
      } finally {
        reading = false;
      }
    }

    controller = StreamController<List<Message>>(
      onListen: () {
        unawaited(pump());
        unawaited(() async {
          try {
            final joined = await listen(
              onMessage: (id) {
                id == null ? latest = true : changed.add(id);
                unawaited(pump());
              },
              onReceipt: (id, status) {
                if (closed) return;
                final shown = known[id];
                final painted =
                    shown == null ? null : paintedReceipt(shown, status);
                if (painted == null) {
                  changed.add(id);
                } else {
                  known[id] = painted;
                  show();
                }
                unawaited(pump());
              },
              onMissed: (number) {
                missed = math.max(missed, number);
                unawaited(pump());
              },
              onGap: () {
                latest = true;
                unawaited(pump());
              },
            );
            if (closed) {
              await joined();
              return;
            }
            cancel = joined;
          } catch (error, stackTrace) {
            if (!closed) controller.addError(error, stackTrace);
          }
        }());
      },
      onCancel: () async {
        closed = true;
        final joined = cancel;
        cancel = null;
        if (joined != null) await joined();
      },
    );
    return controller.stream;
  }

  /// A stream of what [read] returns: once when it is listened to, and again
  /// after every signal [listen] reports. A read that is still in flight
  /// when a signal arrives is followed by one more, never by a pile of them.
  ///
  /// The first read does not wait for the topic to be joined, and a second
  /// one follows the join: what changed in between is not lost. With the topic
  /// already joined ([isLive]) there is no in between.
  @visibleForTesting
  static Stream<T> signalDrivenStream<T>({
    required Future<T> Function() read,
    required Future<Future<void> Function()> Function(VoidCallback onSignal)
        listen,
    bool Function()? isLive,
  }) {
    late final StreamController<T> controller;
    Future<void> Function()? cancel;
    var closed = false;
    var reading = false;
    var again = false;

    Future<void> pump() async {
      if (closed) return;
      if (reading) {
        again = true;
        return;
      }
      reading = true;
      try {
        do {
          again = false;
          final value = await read();
          if (closed) return;
          controller.add(value);
        } while (again && !closed);
      } catch (error, stackTrace) {
        if (!closed) controller.addError(error, stackTrace);
      } finally {
        reading = false;
      }
    }

    controller = StreamController<T>(
      onListen: () {
        final live = isLive?.call() ?? false;
        unawaited(pump());
        unawaited(() async {
          try {
            final joined = await listen(() => unawaited(pump()));
            if (closed) {
              await joined();
              return;
            }
            cancel = joined;
            if (!live) unawaited(pump());
          } catch (error, stackTrace) {
            if (!closed) controller.addError(error, stackTrace);
          }
        }());
      },
      onCancel: () async {
        closed = true;
        final joined = cancel;
        cancel = null;
        if (joined != null) await joined();
      },
    );
    return controller.stream;
  }

  /// Reacciones de una conversación, agrupadas por mensaje.
  ///
  /// Van por separado del timeline porque viven en su propia tabla: `messages`
  /// se transmite por realtime y un stream de Supabase no puede traer una
  /// relación embebida. Mezclarlas en el mensaje obligaría a recargar el
  /// timeline entero cada vez que alguien pone un emoji.
  Future<Map<String, List<MessageReaction>>> getReactionsForConversation(
    String conversationId,
  ) async {
    final response = await _client
        .from('message_reactions')
        .select(
          'id, message_id, emoji, reactor_user_id, reactor_wa_id, '
          'reactor_name, created_at',
        )
        .eq('conversation_id', conversationId);
    return _groupReactionsByMessage(response as List<dynamic>);
  }

  /// Realtime de reacciones de una conversación.
  ///
  /// Con [staffTenantId] (el ERP) la base avisa qué reacción cambió por el
  /// tema privado de la tienda (`tenant_table_changes.dart`) y se vuelven a
  /// leer las de esta conversación; el cliente de la tienda, sin perfil de
  /// tienda, conserva el stream con RLS.
  Stream<Map<String, List<MessageReaction>>> getReactionsStream(
    String conversationId, {
    String? staffTenantId,
  }) {
    if (staffTenantId != null && staffTenantId.isNotEmpty) {
      return signalDrivenStream<Map<String, List<MessageReaction>>>(
        read: () => getReactionsForConversation(conversationId),
        isLive: () => TenantBroadcastHub.instance
            .isLive(tableChangesTopic(staffTenantId)),
        listen: (onSignal) async {
          final subscription = await TenantTableChanges.instance.listen(
            client: _client,
            tenantId: staffTenantId,
            table: 'message_reactions',
            where: {'conversation_id': conversationId},
            readRows: false,
            onChange: (_) => onSignal(),
          );
          return subscription.unsubscribe;
        },
      );
    }

    return _client
        .from('message_reactions')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .map((rows) => _groupReactionsByMessage(rows));
  }

  Map<String, List<MessageReaction>> _groupReactionsByMessage(
    List<dynamic> rows,
  ) {
    final grouped = <String, List<MessageReaction>>{};
    for (final row in rows) {
      final reaction = MessageReaction.fromJson(
        Map<String, dynamic>.from(row as Map),
      );
      grouped.putIfAbsent(reaction.messageId, () => []).add(reaction);
    }
    return grouped;
  }

  /// Pone o reemplaza la reacción del usuario actual sobre un mensaje.
  ///
  /// El índice único de (mensaje, reactor) hace que reemplazar sea un upsert y
  /// no un segundo chip: es la regla de WhatsApp, y la impone el motor.
  Future<void> setMyReaction({
    required String messageId,
    required String conversationId,
    required String emoji,
  }) async {
    final userId = currentUserId;
    if (userId == null) {
      throw StateError('No hay sesión para reaccionar');
    }
    // El inquilino se resuelve aquí y no en la UI: `Conversation` no lo lleva y
    // adivinarlo en la capa de arriba es cómo se filtran datos entre tenants.
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No hay inquilino resuelto para reaccionar');
    }
    await _client.from('message_reactions').upsert(
      {
        'tenant_id': tenantId,
        'message_id': messageId,
        'conversation_id': conversationId,
        'reactor_user_id': userId,
        'emoji': emoji,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'message_id, reactor_key',
    );
  }

  /// Reacciona a un mensaje de WhatsApp: lo manda al contacto y deja que la
  /// función de envío escriba la fila sólo si Meta la aceptó.
  ///
  /// [emoji] vacío la retira.
  Future<void> sendWhatsAppReaction({
    required Message message,
    required String emoji,
  }) async {
    final externalMessageId =
        message.metadata['external_message_id']?.toString();
    if (externalMessageId == null || externalMessageId.isEmpty) {
      // Un mensaje que nunca salió por WhatsApp no tiene a qué apuntar allá.
      throw StateError('Este mensaje no existe en WhatsApp');
    }

    final bindings = await _client
        .from('whatsapp_conversation_bindings')
        .select('external_phone_number')
        .eq('conversation_id', message.conversationId)
        .limit(1);
    final phone = (bindings as List).isEmpty
        ? null
        : (bindings.first as Map)['external_phone_number']?.toString();
    if (phone == null || phone.trim().isEmpty) {
      throw StateError('La conversación no tiene teléfono de WhatsApp');
    }

    await WhatsAppCloudService().sendReaction(
      phoneNumber: phone,
      conversationId: message.conversationId,
      messageId: message.id,
      externalMessageId: externalMessageId,
      emoji: emoji,
    );
  }

  Future<void> removeMyReaction({required String messageId}) async {
    final userId = currentUserId;
    if (userId == null) return;
    final tenantId = await _requireTenantId();
    await _client
        .from('message_reactions')
        .delete()
        .eq('message_id', messageId)
        .eq('reactor_user_id', userId)
        .eq('tenant_id', tenantId);
  }

  /// Reads one immutable page immediately before [beforeSequence]. Realtime
  /// continues to own the latest page; callers merge this older snapshot into
  /// their current timeline so a late response can never replace live rows.
  Future<MessageHistoryPage> getMessagesBefore(
    String conversationId, {
    required int beforeSequence,
    int limit = historyPageSize,
  }) async {
    final safeLimit = limit.clamp(1, 200);
    final response = await _client
        .from('messages')
        .select()
        .eq('conversation_id', conversationId)
        .lt('message_sequence', beforeSequence)
        .order('message_sequence', ascending: false)
        .limit(safeLimit + 1);
    final rows = response as List<dynamic>;
    final hasMore = rows.length > safeLimit;
    final pageRows = rows.take(safeLimit).toList(growable: false);
    int? nextBeforeSequence;
    for (final row in pageRows) {
      final value = (row as Map)['message_sequence'];
      final sequence = value is int
          ? value
          : value is num
              ? value.toInt()
              : int.tryParse(value?.toString() ?? '');
      if (sequence != null &&
          (nextBeforeSequence == null || sequence < nextBeforeSequence)) {
        nextBeforeSequence = sequence;
      }
    }
    final messages = pageRows
        .map((row) => Message.fromJson(
              Map<String, dynamic>.from(row as Map),
              currentUserId: currentUserId,
            ))
        .where((message) => !isUnsupportedWhatsAppCompanionMessage(message))
        .toList()
      ..sort(compareMessageTimelineOrder);

    return MessageHistoryPage(
      messages: messages,
      hasMore: hasMore,
      nextBeforeSequence: nextBeforeSequence,
    );
  }

  /// Lightweight initial page used to warm the inbox before a thread opens.
  /// The live stream remains authoritative once the conversation is visible.
  Future<List<Message>> getRecentMessages(
    String conversationId, {
    int limit = 60,
  }) async {
    final safeLimit = limit.clamp(1, 100);
    final response = await _client
        .from('messages')
        .select()
        .eq('conversation_id', conversationId)
        .order('message_sequence', ascending: false)
        .order('created_at', ascending: false)
        .limit(safeLimit);
    final messages = (response as List<dynamic>)
        .map((row) => Message.fromJson(
              Map<String, dynamic>.from(row as Map),
              currentUserId: currentUserId,
            ))
        .where((message) => !isUnsupportedWhatsAppCompanionMessage(message))
        .toList()
      ..sort(compareMessageTimelineOrder);
    return messages;
  }

  /// Reads only the messages whose provider evidence changed. RLS remains the
  /// tenant/user authorization boundary for the returned rows.
  Future<Map<String, Message>> getMessagesByIds(
    Iterable<String> messageIds,
  ) async {
    final ids = messageIds.where((id) => id.isNotEmpty).toSet();
    if (ids.isEmpty) return const {};

    final response = await _client
        .from('messages')
        .select()
        .inFilter('id', ids.toList(growable: false));
    final messages = <String, Message>{};
    for (final row in response as List<dynamic>) {
      final message = Message.fromJson(
        Map<String, dynamic>.from(row as Map),
        currentUserId: currentUserId,
      );
      if (isUnsupportedWhatsAppCompanionMessage(message)) continue;
      messages[message.id] = message;
    }
    return messages;
  }

  /// Resolves the authoritative latest row for each affected conversation
  /// without reloading unrelated inbox rows or their context enrichment.
  Future<Map<String, Message>> getLatestMessagesForConversations(
    Iterable<String> conversationIds,
  ) async {
    final ids = conversationIds.where((id) => id.isNotEmpty).toSet();
    if (ids.isEmpty) return const {};

    // One round trip for every conversation instead of one per conversation.
    final rows = await _client.rpc(
      'inbox_latest_messages_v1',
      params: {'p_conversation_ids': ids.toList()},
    ) as List<dynamic>;

    final latest = <String, Message>{};
    for (final row in rows) {
      if (row == null) continue;
      final message = Message.fromJson(
        Map<String, dynamic>.from(row as Map),
        currentUserId: currentUserId,
      );
      if (isUnsupportedWhatsAppCompanionMessage(message)) continue;
      latest.putIfAbsent(message.conversationId, () => message);
    }
    return latest;
  }

  /// Una para toda la app: varias pantallas crean su propio servicio, y los
  /// mensajes de un chat salen en el orden en que se escribieron.
  static MessageOutbox outbox = MessageOutbox(
    insert: (row) => Supabase.instance.client.from('messages').insert(row),
    sender: () {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      return userId == null
          ? null
          : (userId: userId, tenantId: TenantService().currentTenantId);
    },
  );

  /// Termina cuando el servidor lo tiene, y sólo lanza si lo rechazó: sin
  /// conexión sigue intentando ([MessageOutbox]). Con la misma
  /// `client_message_id` es un solo mensaje.
  Future<void> sendMessage({
    required String conversationId,
    required String content,
    String type = 'text',
    Map<String, dynamic>? metadata,
    String? threadRootMessageId,
  }) async {
    if (currentUserId == null) throw Exception('Not authenticated');
    await outbox.send(OutgoingMessage.write(
      conversationId: conversationId,
      content: content,
      type: type,
      metadata: metadata,
      threadRootMessageId: threadRootMessageId,
    ));
  }

  /// Lo que se escribió en una vez anterior y no alcanzó a llegar.
  Future<List<OutgoingMessage>> messagesLeftToSend() => outbox.waiting();

  /// Manda uno de esos: es el mismo mensaje, no otro.
  Future<void> sendAgain(OutgoingMessage message) => outbox.send(message);

  /// Vuelve a la persona en vez de salir.
  Future<void> forgetUnsent(OutgoingMessage message) =>
      outbox.forget(message.key);

  /// Por conversación de WhatsApp: el número al que escribe el hilo (el del
  /// vínculo, que puede no ser el de la ficha si el contacto cambió de
  /// teléfono) y la última vez que ese contacto escribió, que abre la ventana
  /// de 24 h en la que Meta acepta archivos y texto libre. Una conversación
  /// sin vínculo no aparece.
  Future<Map<String, ({String? phone, DateTime? lastInboundAt})>>
      getWhatsAppBindingSummaries(Iterable<String> conversationIds) async {
    final ids = conversationIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      // Sesión todavía sin taller: un error, para que quien pregunta
      // reintente en vez de creer que ningún chat tiene vínculo.
      throw StateError('Sin taller en la sesión.');
    }
    final rows = await _client
        .from('whatsapp_conversation_bindings')
        .select('conversation_id, external_phone_number, last_inbound_at')
        .eq('tenant_id', tenantId)
        .inFilter('conversation_id', ids) as List<dynamic>;
    final result = <String, ({String? phone, DateTime? lastInboundAt})>{};
    for (final row in rows) {
      final id = row['conversation_id']?.toString();
      if (id == null) continue;
      final at = DateTime.tryParse(row['last_inbound_at']?.toString() ?? '');
      final phone = _text(row['external_phone_number']);
      final previous = result[id];
      final previousAt = previous?.lastInboundAt;
      result[id] = (
        phone: phone ?? previous?.phone,
        lastInboundAt:
            previousAt != null && (at == null || previousAt.isAfter(at))
                ? previousAt
                : at,
      );
    }
    return result;
  }

  /// Create or resolve a WhatsApp-backed support conversation without sending.
  ///
  /// This is the handoff point for ERP actions that need to contact a customer
  /// through our internal inbox. Transport still happens later from ChatWindow.
  Future<String> openWhatsAppSupportConversation({
    required String phoneNumber,
    required String contactName,
    String? customerId,
    String? contextType,
    String? contextId,
  }) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');

    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('No se pudo resolver el tenant del usuario');
    }

    final channel = await _client
        .from('whatsapp_channels')
        .select('id, phone_number_id')
        .eq('tenant_id', tenantId)
        .eq('is_active', true)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();

    if (channel == null) {
      throw Exception('No hay un canal de WhatsApp activo para este tenant');
    }

    final normalizedPhone = _normalizeWhatsAppPhone(phoneNumber);
    final normalizedContactName = contactName.trim();
    final normalizedCustomerId = _text(customerId);
    final (normalizedContextType, normalizedContextId) =
        _normalizedContextPair(contextType, contextId);
    final fingerprintParts = <Object?>[
      channel['id']?.toString(),
      normalizedPhone,
      normalizedContactName,
      normalizedCustomerId,
      normalizedContextType,
      normalizedContextId,
    ];
    return _commandIdempotencyStore.execute(
      namespace: MessagingCommandNamespace.whatsappSupportOpen,
      userId: userId,
      tenantId: tenantId,
      fingerprintParts: fingerprintParts,
      command: (commandKey) async {
        await _assertMessagingCommandSession(
          expectedUserId: userId,
          expectedTenantId: tenantId,
        );
        final result = await _client.rpc(
          'open_whatsapp_support_conversation',
          params: {
            'p_tenant_id': tenantId,
            'p_channel_id': channel['id'],
            'p_wa_id': normalizedPhone,
            'p_phone_number': normalizedPhone,
            'p_contact_name': normalizedContactName,
            'p_customer_id': normalizedCustomerId,
            'p_context_type': normalizedContextType,
            'p_context_id': normalizedContextId,
            'p_idempotency_key': commandKey,
          },
        );

        final data = Map<String, dynamic>.from(result as Map);
        final conversationId = data['conversation_id']?.toString();
        if (conversationId == null || conversationId.isEmpty) {
          throw Exception('No se pudo abrir la conversación de WhatsApp');
        }
        return conversationId;
      },
    );
  }

  /// Resolve the customer contact directly from a business context before a
  /// conversation exists. Used by embedded entity chat surfaces.
  Future<Map<String, dynamic>?> getSupportContextContact({
    required String contextType,
    required String contextId,
  }) async {
    try {
      final tenantId = await _requireTenantId();
      Future<Map<String, dynamic>?> loadCustomerById(String? customerId) async {
        if (customerId == null || customerId.isEmpty) return null;

        final customer = await _client
            .from('customers')
            .select('id, name, phone')
            .eq('id', customerId)
            .eq('tenant_id', tenantId)
            .limit(1)
            .maybeSingle();

        if (customer == null) return null;

        final phone = customer['phone']?.toString().trim();
        if (phone == null || phone.isEmpty) return null;

        return {
          'customer_id': customer['id']?.toString(),
          'name': customer['name']?.toString(),
          'phone': phone,
        };
      }

      final normalizedContextType = _normalizeConversationContextType(
        contextType,
      );

      if (normalizedContextType == 'customer') {
        return loadCustomerById(contextId);
      }

      if (normalizedContextType == 'job') {
        final job = await _client
            .from('mechanic_jobs')
            .select('customer_id')
            .eq('id', contextId)
            .eq('tenant_id', tenantId)
            .limit(1)
            .maybeSingle();

        return loadCustomerById(job?['customer_id']?.toString());
      }

      if (normalizedContextType == 'invoice') {
        final invoice = await _client
            .from('sales_invoices')
            .select('customer_id, customer_name')
            .eq('id', contextId)
            .eq('tenant_id', tenantId)
            .limit(1)
            .maybeSingle();

        final customerContact = await loadCustomerById(
          invoice?['customer_id']?.toString(),
        );
        if (customerContact == null) return null;

        final invoiceCustomerName = invoice?['customer_name']?.toString();
        if (invoiceCustomerName != null && invoiceCustomerName.isNotEmpty) {
          customerContact['name'] = invoiceCustomerName;
        }

        return customerContact;
      }

      if (normalizedContextType == 'order') {
        final order = await _client
            .from('online_orders')
            .select('customer_id, customer_name, customer_phone')
            .eq('id', contextId)
            .eq('tenant_id', tenantId)
            .limit(1)
            .maybeSingle();

        if (order == null) return null;

        final orderPhone = order['customer_phone']?.toString().trim();
        if (orderPhone != null && orderPhone.isNotEmpty) {
          return {
            'customer_id': order['customer_id']?.toString(),
            'name': order['customer_name']?.toString(),
            'phone': orderPhone,
          };
        }

        return loadCustomerById(order['customer_id']?.toString());
      }

      return null;
    } catch (e) {
      debugPrint('⚠️ Error resolving support context contact: $e');
      return null;
    }
  }

  /// Listen for messaging changes that can affect inbox order or unread badges.
  RealtimeChannel subscribeToConversationsUpdates(
    VoidCallback onUpdate, {
    ValueChanged<MessageReceiptRealtimeUpdate>? onMessageReceiptUpdate,
  }) {
    final channelName =
        'public:messaging-inbox-${DateTime.now().microsecondsSinceEpoch}';
    void handleChange(PostgresChangePayload payload) {
      final receiptUpdate = _messageReceiptUpdate(payload);
      if (receiptUpdate != null) {
        onMessageReceiptUpdate?.call(receiptUpdate);
        return;
      }
      // Every other mutation may change lifecycle, participants, context,
      // ordering or unread evidence. ChatProvider coalesces this authoritative
      // refresh, so no state-bearing UPDATE is silently discarded here.
      onUpdate();
    }

    return _client
        .channel(channelName)
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversations',
          callback: handleChange,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversation_participants',
          callback: handleChange,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          callback: handleChange,
        )
        .subscribe();
  }

  /// Staff variant of [subscribeToConversationsUpdates]: one private
  /// Broadcast topic per tenant, fed by the triggers of migration
  /// `20260916010000`, instead of three unfiltered postgres_changes
  /// subscriptions. The payload carries only the table, the operation, the
  /// ids and, for a receipt, the delivery status: never content. What each
  /// callback means is in [readMessagingSignal]; listeners without
  /// [onConversationUpdate] still receive [onUpdate].
  ///
  /// [onTeamUpdate]: en un chat del equipo se avisó un mensaje (`isReceipt`) o
  /// se movió una pregunta: la bandeja no cambia por eso. [onRead]: alguien leyó
  /// ese chat, esta persona u otra.
  Future<TenantBroadcastListener> subscribeToTenantMessagingUpdates({
    required String tenantId,
    required VoidCallback onUpdate,
    ValueChanged<String>? onConversationUpdate,
    ValueChanged<String>? onMessage,
    void Function(String conversationId, {required bool isReceipt})?
        onTeamUpdate,
    void Function(String conversationId, {int? through})? onRead,
    ValueChanged<MessageReceiptRealtimeUpdate>? onMessageReceiptUpdate,
    void Function(TenantBroadcastStatus status, Object? error)? onStatus,
  }) {
    return TenantBroadcastHub.instance.listen(
      client: _client,
      topic: messagingTopic(tenantId),
      onStatus: onStatus,
      onEvent: (payload) => readMessagingSignal(
        payload,
        onUpdate: onUpdate,
        onConversationUpdate: onConversationUpdate,
        onMessage: onMessage,
        onTeamUpdate: onTeamUpdate,
        onRead: onRead,
        onMessageReceiptUpdate: onMessageReceiptUpdate,
      ),
    );
  }

  /// Qué dice un aviso de la mensajería, para que cada quien lea sólo lo que
  /// le falta (`broadcast_messaging_change`):
  /// - [onMessage]: llegó o salió un mensaje de ese chat;
  /// - [onRead]: alguien lo leyó, y en uno con clientes hasta qué mensaje;
  /// - [onMessageReceiptUpdate]: avanzó el visto de un mensaje que salió;
  /// - [onConversationUpdate]: cambió otra cosa del chat, y lo que no tenga a
  ///   quién decírselo aparte;
  /// - [onUpdate]: no dice de qué chat.
  @visibleForTesting
  static void readMessagingSignal(
    Map<String, dynamic> payload, {
    required VoidCallback onUpdate,
    ValueChanged<String>? onConversationUpdate,
    ValueChanged<String>? onMessage,
    void Function(String conversationId, {required bool isReceipt})?
        onTeamUpdate,
    void Function(String conversationId, {int? through})? onRead,
    ValueChanged<MessageReceiptRealtimeUpdate>? onMessageReceiptUpdate,
  }) {
    String? text(Object? value) {
      final said = value is String ? value.trim() : '';
      return said.isEmpty ? null : said;
    }

    final id = text(payload['conversation_id']);
    if (id == null) return onUpdate();
    final table = payload['table'];
    final updated = payload['operation'] == 'update';
    if (table == 'messages' && updated) {
      final messageId = text(payload['message_id']);
      final status = text(payload['external_status']);
      if (messageId != null && status != null) {
        onMessageReceiptUpdate?.call(
          MessageReceiptRealtimeUpdate(
            conversationId: id,
            messageId: messageId,
            externalStatus: status,
            messageSequence: (payload['message_sequence'] as num?)?.toInt(),
          ),
        );
        return;
      }
    }
    if (table == 'messages' && !updated && onMessage != null) {
      return onMessage(id);
    }
    if (onTeamUpdate != null &&
        const {'team_message_notices', 'team_questions'}.contains(table)) {
      return onTeamUpdate(id, isReceipt: table == 'team_message_notices');
    }
    if (onRead != null && updated) {
      if (table == 'conversation_participants') return onRead(id);
      if (payload['read_through'] case final num through
          when table == 'conversations') {
        return onRead(id, through: through.toInt());
      }
    }
    onConversationUpdate == null ? onUpdate() : onConversationUpdate(id);
  }

  MessageReceiptRealtimeUpdate? _messageReceiptUpdate(
    PostgresChangePayload payload,
  ) {
    if (payload.table != 'messages' ||
        payload.eventType != PostgresChangeEvent.update) {
      return null;
    }

    final record = payload.newRecord;
    final messageId = _text(record['id']);
    final conversationId = _text(record['conversation_id']);
    final externalStatus = _text(record['external_status']);
    if (messageId == null || conversationId == null || externalStatus == null) {
      return null;
    }

    return MessageReceiptRealtimeUpdate(
      conversationId: conversationId,
      messageId: messageId,
      externalStatus: externalStatus,
      record: Map<String, dynamic>.from(record),
    );
  }

  /// Watches canonical conversation lifecycle changes, including status
  /// transitions that the high-volume employee inbox listener intentionally
  /// coalesces. RLS remains the authority over which rows a customer can see.
  RealtimeChannel subscribeToConversationLifecycleUpdates(
    VoidCallback onUpdate, {
    String? conversationId,
  }) {
    final channel = _client.channel(
      'public:conversation-lifecycle-${DateTime.now().microsecondsSinceEpoch}',
    );
    final normalizedId = conversationId?.trim();

    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'conversations',
      filter: normalizedId == null || normalizedId.isEmpty
          ? null
          : PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'id',
              value: normalizedId,
            ),
      callback: (_) => onUpdate(),
    );
    return channel.subscribe();
  }

  Future<String> _createStaffSupportConversation({
    String? title,
    String? customerUserId,
    String? contextType,
    String? contextId,
  }) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');
    final tenantId = (await _tenantService.getTenantId())?.trim();
    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('No se pudo determinar el tenant activo');
    }
    final normalizedTitle = _text(title);
    final normalizedCustomerUserId = _text(customerUserId);
    final (normalizedContextType, normalizedContextId) =
        _normalizedContextPair(contextType, contextId);

    return _commandIdempotencyStore.execute(
      namespace: MessagingCommandNamespace.staffSupportCreate,
      userId: userId,
      tenantId: tenantId,
      fingerprintParts: [
        normalizedTitle,
        normalizedCustomerUserId,
        normalizedContextType,
        normalizedContextId,
      ],
      command: (commandKey) async {
        await _assertMessagingCommandSession(
          expectedUserId: userId,
          expectedTenantId: tenantId,
        );
        final result = await _client.rpc(
          'create_staff_support_conversation',
          params: {
            'p_tenant_id': tenantId,
            'p_title': normalizedTitle,
            'p_customer_user_id': normalizedCustomerUserId,
            'p_context_type': normalizedContextType,
            'p_context_id': normalizedContextId,
            'p_idempotency_key': commandKey,
          },
        );
        if (result is! Map) {
          throw Exception('El servidor no confirmó el chat de soporte');
        }
        final data = Map<String, dynamic>.from(result);
        final conversationId = _text(data['conversation_id']);
        if (conversationId == null || data['status'] != 'active') {
          throw Exception('El servidor no confirmó el chat de soporte');
        }
        return conversationId;
      },
    );
  }

  Future<String> _createStaffInternalConversation({
    required List<String> participantIds,
    required bool isGroup,
    String? title,
  }) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');
    final tenantId = (await _tenantService.getTenantId())?.trim();
    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('No se pudo determinar el tenant activo');
    }
    final normalizedParticipantIds = participantIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty && id != userId)
        .toSet()
        .toList()
      ..sort();
    final normalizedTitle = _text(title);

    return _commandIdempotencyStore.execute(
      namespace: MessagingCommandNamespace.staffInternalCreate,
      userId: userId,
      tenantId: tenantId,
      fingerprintParts: [
        isGroup,
        normalizedTitle,
        normalizedParticipantIds,
      ],
      command: (commandKey) async {
        await _assertMessagingCommandSession(
          expectedUserId: userId,
          expectedTenantId: tenantId,
        );
        final result = await _client.rpc(
          'create_staff_internal_conversation',
          params: {
            'p_tenant_id': tenantId,
            'p_participant_ids': normalizedParticipantIds,
            'p_title': normalizedTitle,
            'p_is_group': isGroup,
            'p_idempotency_key': commandKey,
          },
        );
        if (result is! Map) {
          throw Exception('El servidor no confirmó el chat interno');
        }
        final data = Map<String, dynamic>.from(result);
        final conversationId = _text(data['conversation_id']);
        if (conversationId == null ||
            data['status'] != 'active' ||
            data['is_group'] != isGroup) {
          throw Exception('El servidor no confirmó el chat interno');
        }
        return conversationId;
      },
    );
  }

  /// Create a staff-owned support conversation with a deliverable recipient.
  Future<String> createSupportTicket({
    required String title,
    String? contextType,
    String? contextId,
  }) async {
    return _createStaffSupportConversation(
      title: title,
      contextType: contextType,
      contextId: contextId,
    );
  }

  /// Create or get existing "Internal" chat with another employee
  Future<String> createInternalChat(String otherUserId) async {
    return _createStaffInternalConversation(
      participantIds: [otherUserId],
      isGroup: false,
    );
  }

  // ===========================================================================
  // GROUP & OUTBOUND CHAT METHODS
  // ===========================================================================

  /// Create a new internal group chat
  Future<String> createGroupChat({
    required List<String> participantIds,
    required String title,
  }) async {
    return _createStaffInternalConversation(
      participantIds: participantIds,
      title: title,
      isGroup: true,
    );
  }

  /// Create a new support chat initiated by Employee (Outbound)
  Future<String> createOutboundSupportChat(
    String customerUserId, {
    String? contextType,
    String? contextId,
  }) async {
    return _createStaffSupportConversation(
      customerUserId: customerUserId,
      contextType: contextType,
      contextId: contextId,
    );
  }

  /// Archives a conversation while preserving its messages, participants,
  /// provider receipts and workshop/accounting links as audit evidence.
  Future<void> archiveConversation(String conversationId) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');

    debugPrint('📦 Archiving conversation: $conversationId');

    try {
      await _client.rpc('archive_conversation', params: {
        'p_conversation_id': conversationId,
      });
      debugPrint('✅ Conversation archived successfully');
    } catch (e) {
      debugPrint('❌ Error archiving conversation: $e');
      rethrow;
    }
  }

  /// Update the context linking of a conversation
  /// Allows linking an existing chat to a Job, Invoice, etc.
  Future<void> updateConversationContext({
    required String conversationId,
    String? contextType,
    String? contextId,
  }) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');
    final (normalizedContextType, normalizedContextId) =
        _normalizedContextPair(contextType, contextId);

    debugPrint(
        '🔗 Linking conversation $conversationId to $normalizedContextType/$normalizedContextId');

    try {
      await _client.rpc('set_conversation_primary_context', params: {
        'p_conversation_id': conversationId,
        'p_context_type': normalizedContextType,
        'p_context_id': normalizedContextId,
      });

      debugPrint('✅ Conversation context updated successfully');
    } catch (e) {
      debugPrint('❌ Error updating conversation context: $e');
      rethrow;
    }
  }

  /// Un chat de WhatsApp de Mensajería es de un proveedor (2026-10-13: el
  /// vendedor nuevo de Comercial Ciclo escribió desde un número que el ERP no
  /// conocía). El servidor guarda el número como contacto del proveedor —o
  /// usa el que ya existe— y el chat pasa entero a Proveedores. La misma
  /// [operationId] repite el recibo en vez de duplicar el contacto.
  Future<SupplierChatAssignment> assignConversationToSupplier({
    required String conversationId,
    required String supplierId,
    required String operationId,
    String? contactName,
    bool isPrimary = false,
  }) async {
    final name = contactName?.trim();
    final result = await _client.rpc(
      'assign_whatsapp_conversation_to_supplier',
      params: {
        'p_conversation_id': conversationId,
        'p_supplier_id': supplierId,
        'p_operation_id': operationId,
        'p_contact': {
          if (name != null && name.isNotEmpty) 'name': name,
          'is_primary': isPrimary,
        },
      },
    );
    return SupplierChatAssignment.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  // ===========================================================================
  // CUSTOMER CHAT METHODS
  // ===========================================================================

  /// Create a chat request from customer portal
  /// The first message is the request itself - simple, frictionless
  Future<String> createChatRequest({
    required String initialMessage,
    String? contextType,
    String? contextId,
    required String tenantId,
  }) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');
    final normalizedMessage = initialMessage.trim();
    final normalizedTenantId = tenantId.trim();
    final (normalizedContextType, normalizedContextId) =
        _normalizedContextPair(contextType, contextId);
    final fingerprintParts = <Object?>[
      normalizedMessage,
      normalizedContextType,
      normalizedContextId,
    ];
    final conversationId = await _commandIdempotencyStore.execute(
      namespace: MessagingCommandNamespace.customerSupportRequest,
      userId: userId,
      tenantId: normalizedTenantId,
      fingerprintParts: fingerprintParts,
      command: (commandKey) async {
        await _assertMessagingCommandSession(
          expectedUserId: userId,
          expectedTenantId: normalizedTenantId,
        );
        final result = await _client.rpc(
          'create_customer_support_request',
          params: {
            'p_tenant_id': normalizedTenantId,
            'p_initial_message': normalizedMessage,
            'p_context_type': normalizedContextType,
            'p_context_id': normalizedContextId,
            'p_idempotency_key': commandKey,
          },
        );
        final data = Map<String, dynamic>.from(result as Map);
        final conversationId = data['conversation_id']?.toString();
        if (conversationId == null || conversationId.isEmpty) {
          throw Exception('No se pudo crear la consulta de soporte');
        }
        return conversationId;
      },
    );

    debugPrint('✅ Created chat request: $conversationId');
    return conversationId;
  }

  /// Get conversations for a customer (supports filtering by status)
  Future<List<Map<String, dynamic>>> getCustomerConversations({
    String? status,
  }) async {
    final userId = currentUserId;
    if (userId == null) return [];

    // Build query dynamically
    dynamic query = _client.from('conversations').select('''
      *,
      conversation_participants!inner(user_id, role),
      messages(id, content, sender_id, created_at, type)
    ''').eq('type', 'support').eq('channel', 'website_portal');

    if (status != null) {
      query = query.eq('status', status);
    }

    final response = await query.order('last_message_at', ascending: false);
    final List<dynamic> data = response as List<dynamic>;

    // Filter to only include convos where current user is participant
    return data
        .where((conv) {
          final participants = conv['conversation_participants'] as List?;
          return participants?.any((p) => p['user_id'] == userId) ?? false;
        })
        .map((conv) => Map<String, dynamic>.from(conv))
        .toList();
  }

  /// Accept a chat request (for employees)
  Future<void> acceptChatRequest(String conversationId) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');
    final tenantId = await _requireTenantId();

    await _client
        .from('conversations')
        .update({
          'status': 'active',
          'accepted_by': userId,
          'accepted_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', conversationId)
        .eq('tenant_id', tenantId);

    await _addCurrentUserAsParticipant(
      conversationId: conversationId,
      userId: userId,
    );

    debugPrint('✅ Accepted chat request: $conversationId');
  }

  /// Reject a chat request (for employees)
  Future<void> rejectChatRequest(String conversationId, String reason) async {
    final userId = currentUserId;
    if (userId == null) throw Exception('Not authenticated');
    final tenantId = await _requireTenantId();

    await _client
        .from('conversations')
        .update({
          'status': 'rejected',
          'reject_reason': reason,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', conversationId)
        .eq('tenant_id', tenantId);

    debugPrint('❌ Rejected chat request: $conversationId');
  }

  /// Resolve a chat (mark as completed)
  Future<void> resolveChat(String conversationId) async {
    final tenantId = await _requireTenantId();
    await _client
        .from('conversations')
        .update({
          'status': 'resolved',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', conversationId)
        .eq('tenant_id', tenantId);

    debugPrint('✅ Resolved chat: $conversationId');
  }

  /// Get pending chat requests (for employee inbox)
  Future<List<Map<String, dynamic>>> getPendingChatRequests() async {
    final response = await _client
        .from('conversations')
        .select('''
      *,
      conversation_participants(user_id, role),
      messages(id, content, sender_id, created_at, type),
      conversation_contexts(context_type, context_id, is_primary)
    ''')
        .eq('type', 'support')
        .eq('status', 'pending')
        .order('created_at', ascending: true);

    return List<Map<String, dynamic>>.from(response);
  }

  /// Get sender info for a user ID (employee or customer)
  /// Get sender info for a user ID (employee or customer)
  Future<Map<String, dynamic>?> getSenderInfo(String senderId) async {
    try {
      // Use secure RPC to fetch public info without hitting table RLS
      final result = await _client.rpc('get_public_user_info', params: {
        'p_user_id': senderId,
      }).maybeSingle();

      if (result != null) {
        return Map<String, dynamic>.from(result);
      }
      return null;
    } catch (e) {
      debugPrint('⚠️ Error fetching sender info: $e');
      return null;
    }
  }

  /// El nombre con que los mensajes saludan a la persona de este chat de
  /// proveedor, tal como se eligió en su ficha («Cómo saludarle»,
  /// 20261119200000). Ya viene resuelto: la plantilla lo usa tal cual.
  ///
  /// Primero, la persona del chat (`supplier_contact_id` del vínculo: cada
  /// número es una persona desde 20261013190000); si el chat no tiene una con
  /// nombre, la principal del proveedor; y si tampoco, la primera palabra del
  /// vendedor o contacto de la ficha vieja. Sin ninguno devuelve null y el
  /// envío se niega con el motivo.
  ///
  /// Hasta el 2026-11-19 saludaba siempre con la primera palabra de la
  /// principal, aunque el chat fuera con otra persona.
  Future<String?> getSupplierTemplateContactName({
    required String conversationId,
    String? supplierId,
    bool rethrowOnError = false,
  }) async {
    try {
      final tenantId = (await _tenantService.getTenantId())?.trim();
      if (tenantId == null || tenantId.isEmpty) return null;

      final binding = await _client
          .from('whatsapp_conversation_bindings')
          .select(
            'supplier_contact_id, '
            'supplier_contacts(name, greeting_style, greeting_custom_name)',
          )
          .eq('tenant_id', tenantId)
          .eq('conversation_id', conversationId)
          .not('supplier_contact_id', 'is', null)
          .order('updated_at', ascending: false)
          .limit(1)
          .maybeSingle();
      final threadGreeting =
          supplierContactGreetingFromRow(binding?['supplier_contacts']);
      if (threadGreeting != null) return threadGreeting;

      var resolvedSupplierId = _text(supplierId);
      if (resolvedSupplierId == null) {
        final conversation = await _client
            .from('conversations')
            .select(
              'context_type, context_id, conversation_contexts(context_type, context_id, is_primary)',
            )
            .eq('tenant_id', tenantId)
            .eq('id', conversationId)
            .limit(1)
            .maybeSingle();

        if (conversation != null) {
          final (contextType, contextId) =
              _primaryContextFromConversation(conversation);
          if (contextType == 'supplier') {
            resolvedSupplierId = contextId;
          } else if (contextType == 'purchase_invoice' && contextId != null) {
            final purchase = await _client
                .from('purchase_invoices')
                .select('supplier_id')
                .eq('tenant_id', tenantId)
                .eq('id', contextId)
                .limit(1)
                .maybeSingle();
            resolvedSupplierId = _text(purchase?['supplier_id']);
          }
        }
      }

      if (resolvedSupplierId == null) return null;
      return await _primarySupplierGreeting(tenantId, resolvedSupplierId);
    } catch (error) {
      debugPrint(
        '⚠️ Error resolving supplier WhatsApp template contact: $error',
      );
      if (rethrowOnError) rethrow;
      return null;
    }
  }

  /// El saludo de la persona principal de un proveedor —a quien se le manda
  /// el pedido—, elegido en su ficha; sin principal con nombre, la primera
  /// palabra del vendedor o contacto de la ficha vieja; y si no, null.
  Future<String?> getSupplierPrimaryContactGreeting(String supplierId) async {
    final tenantId = await _requireTenantId();
    return _primarySupplierGreeting(tenantId, supplierId);
  }

  Future<String?> _primarySupplierGreeting(
    String tenantId,
    String supplierId,
  ) async {
    final primary = await _client
        .from('supplier_contacts')
        .select('name, greeting_style, greeting_custom_name')
        .eq('tenant_id', tenantId)
        .eq('supplier_id', supplierId)
        .eq('is_primary', true)
        .eq('is_active', true)
        .limit(1)
        .maybeSingle();
    final primaryGreeting = supplierContactGreetingFromRow(primary);
    if (primaryGreeting != null) return primaryGreeting;

    final supplier = await _client
        .from('suppliers')
        .select('sales_rep_name, contact_person')
        .eq('tenant_id', tenantId)
        .eq('id', supplierId)
        .limit(1)
        .maybeSingle();
    return resolveSupplierMessagingContactName(supplier);
  }

  /// El saludo de un cliente en una plantilla: el que eligió su ficha («Cómo
  /// saludarle», 20261121200000) si el chat está ligado a uno; si no, el
  /// primer nombre de [fallbackName] (el nombre del chat). Null si no hay con
  /// qué saludar: el envío se niega con el motivo en vez de saludar
  /// «Hola Contacto».
  Future<String?> getCustomerTemplateGreeting({
    required String? customerId,
    String? fallbackName,
    bool rethrowOnError = false,
  }) async {
    String? byFirstName() => usableContactGreetingName(
          fullName: fallbackName ?? '',
          style: ContactGreetingStyle.firstName,
        );
    final id = _text(customerId);
    if (id == null) return byFirstName();
    try {
      final tenantId = await _requireTenantId();
      final customer = await _client
          .from('customers')
          .select('name, greeting_style, greeting_custom_name')
          .eq('tenant_id', tenantId)
          .eq('id', id)
          .limit(1)
          .maybeSingle();
      return contactGreetingFromRow(customer) ?? byFirstName();
    } catch (error) {
      debugPrint('⚠️ Error resolving the customer greeting: $error');
      if (rethrowOnError) rethrow;
      return byFirstName();
    }
  }

  /// Resolve the customer contact for a support conversation.
  ///
  /// Prefers an existing WhatsApp binding and falls back to the customer
  /// participant linked through `customers.auth_user_id`.
  Future<Map<String, dynamic>?> getSupportConversationContact(
    String conversationId, {
    bool rethrowOnError = false,
  }) async {
    try {
      final tenantId = await _requireTenantId();
      Future<Map<String, dynamic>?> loadCustomerById(String? customerId) async {
        if (customerId == null || customerId.isEmpty) {
          return null;
        }

        final customer = await _client
            .from('customers')
            .select('id, name, phone')
            .eq('id', customerId)
            .eq('tenant_id', tenantId)
            .limit(1)
            .maybeSingle();

        if (customer == null) {
          return null;
        }

        final phone = customer['phone']?.toString();
        if (phone == null || phone.isEmpty) {
          return null;
        }

        return {
          'customer_id': customer['id']?.toString(),
          'name': customer['name']?.toString(),
          'phone': phone,
        };
      }

      Future<String?> loadLastFirstContactTemplateAt() async {
        final messages = await _client
            .from('messages')
            .select('created_at, metadata')
            .eq('conversation_id', conversationId)
            .eq('tenant_id', tenantId)
            .eq('external_provider', 'whatsapp')
            .eq('message_direction', 'outbound')
            .order('created_at', ascending: false)
            .limit(20);

        for (final message in messages) {
          final metadata = message['metadata'];
          if (metadata is Map &&
              metadata['template_purpose'] == 'first_contact') {
            return message['created_at']?.toString();
          }
        }

        return null;
      }

      Future<String?> loadLastInboundMessageAt() async {
        final messages = await _client
            .from('messages')
            .select('created_at, sender_id, type, content, message_direction')
            .eq('conversation_id', conversationId)
            .eq('tenant_id', tenantId)
            .order('created_at', ascending: false)
            .limit(50);

        for (final message in messages) {
          final direction = message['message_direction']?.toString();
          final isInbound = cameFromContact(
            direction: direction,
            senderId: message['sender_id']?.toString(),
            type: message['type']?.toString(),
            content: message['content']?.toString() ?? '',
          );

          if (isInbound) {
            return message['created_at']?.toString();
          }
        }

        return null;
      }

      String? latestTimestamp(String? first, String? second) {
        if (first == null || first.isEmpty) return second;
        if (second == null || second.isEmpty) return first;

        final firstDate = DateTime.tryParse(first);
        final secondDate = DateTime.tryParse(second);
        if (firstDate == null) return second;
        if (secondDate == null) return first;

        return secondDate.toUtc().isAfter(firstDate.toUtc()) ? second : first;
      }

      final binding = await _client
          .from('whatsapp_conversation_bindings')
          .select(
            'customer_id, contact_name, external_phone_number, last_inbound_at, last_outbound_at',
          )
          .eq('conversation_id', conversationId)
          .eq('tenant_id', tenantId)
          .limit(1)
          .maybeSingle();

      String? customerId = binding?['customer_id']?.toString();
      String? contactName = binding?['contact_name']?.toString();
      String? phoneNumber = binding?['external_phone_number']?.toString();
      var lastInboundAt = binding?['last_inbound_at']?.toString();
      final lastOutboundAt = binding?['last_outbound_at']?.toString();

      if (phoneNumber != null && phoneNumber.isNotEmpty) {
        return {
          'customer_id': customerId,
          'name': contactName,
          'phone': phoneNumber,
          'last_inbound_at': lastInboundAt,
          'last_outbound_at': lastOutboundAt,
        };
      }

      final lastFirstContactTemplateAt = await loadLastFirstContactTemplateAt();
      final lastInboundMessageAt = await loadLastInboundMessageAt();
      lastInboundAt = latestTimestamp(
        lastInboundAt,
        lastInboundMessageAt,
      );

      if (customerId != null && customerId.isNotEmpty) {
        final customerContact = await loadCustomerById(customerId);
        if (customerContact != null) {
          contactName = customerContact['name']?.toString() ?? contactName;
          phoneNumber = customerContact['phone']?.toString() ?? phoneNumber;
        }
      }

      final conversation = await _client
          .from('conversations')
          .select(
              'id, context_type, context_id, conversation_contexts(context_type, context_id, is_primary)')
          .eq('id', conversationId)
          .eq('tenant_id', tenantId)
          .limit(1)
          .maybeSingle();

      if (conversation != null) {
        String? contextType = conversation['context_type']?.toString();
        String? contextId = conversation['context_id']?.toString();

        final contexts = conversation['conversation_contexts'];
        if ((contextType == null || contextId == null) &&
            contexts is List &&
            contexts.isNotEmpty) {
          final primaryContext = contexts.firstWhere(
            (context) => context['is_primary'] == true,
            orElse: () => contexts.first,
          );
          contextType =
              primaryContext['context_type']?.toString() ?? contextType;
          contextId = primaryContext['context_id']?.toString() ?? contextId;
        }

        if (contextType == 'invoice' &&
            contextId != null &&
            contextId.isNotEmpty) {
          final invoice = await _client
              .from('sales_invoices')
              .select('customer_id, customer_name')
              .eq('id', contextId)
              .eq('tenant_id', tenantId)
              .limit(1)
              .maybeSingle();

          customerId = invoice?['customer_id']?.toString();
          final customerContact = await loadCustomerById(customerId);
          if (customerContact != null) {
            contactName = customerContact['name']?.toString() ?? contactName;
            phoneNumber = customerContact['phone']?.toString() ?? phoneNumber;
          }

          final invoiceCustomerName = invoice?['customer_name']?.toString();
          if (invoiceCustomerName != null && invoiceCustomerName.isNotEmpty) {
            contactName = invoiceCustomerName;
          }
        }

        if (contextType == 'job' && contextId != null && contextId.isNotEmpty) {
          final job = await _client
              .from('mechanic_jobs')
              .select('customer_id')
              .eq('id', contextId)
              .eq('tenant_id', tenantId)
              .limit(1)
              .maybeSingle();

          customerId = job?['customer_id']?.toString();
          final customerContact = await loadCustomerById(customerId);
          if (customerContact != null) {
            contactName = customerContact['name']?.toString() ?? contactName;
            phoneNumber = customerContact['phone']?.toString() ?? phoneNumber;
          }
        }

        if (contextType == 'order' &&
            contextId != null &&
            contextId.isNotEmpty) {
          final order = await _client
              .from('online_orders')
              .select('customer_id, customer_name, customer_phone')
              .eq('id', contextId)
              .eq('tenant_id', tenantId)
              .limit(1)
              .maybeSingle();

          customerId = order?['customer_id']?.toString() ?? customerId;

          final orderCustomerName = order?['customer_name']?.toString();
          if (orderCustomerName != null && orderCustomerName.isNotEmpty) {
            contactName = orderCustomerName;
          }

          final orderPhone = order?['customer_phone']?.toString();
          if (orderPhone != null && orderPhone.isNotEmpty) {
            phoneNumber = orderPhone;
          } else {
            final customerContact = await loadCustomerById(customerId);
            if (customerContact != null) {
              contactName = customerContact['name']?.toString() ?? contactName;
              phoneNumber = customerContact['phone']?.toString() ?? phoneNumber;
            }
          }
        }
      }

      if (phoneNumber != null && phoneNumber.isNotEmpty) {
        return {
          'customer_id': customerId,
          'name': contactName,
          'phone': phoneNumber,
          'last_inbound_at': lastInboundAt,
          'last_outbound_at': lastOutboundAt,
          'last_first_contact_template_at': lastFirstContactTemplateAt,
        };
      }

      final participants = await _client
          .from('conversation_participants')
          .select('user_id')
          .eq('conversation_id', conversationId);

      final participantIds = (participants as List)
          .map((row) => row['user_id']?.toString())
          .whereType<String>()
          .where((userId) => userId != currentUserId)
          .toList();

      if (participantIds.isEmpty) {
        return null;
      }

      final customers = await _client
          .from('customers')
          .select('id, auth_user_id, name, phone')
          .inFilter('auth_user_id', participantIds);

      for (final rawCustomer in customers) {
        final customer = Map<String, dynamic>.from(rawCustomer);
        final phone = customer['phone']?.toString();
        if (phone != null && phone.isNotEmpty) {
          return {
            'customer_id': customer['id']?.toString(),
            'name': customer['name']?.toString() ?? contactName,
            'phone': phone,
            'last_inbound_at': lastInboundAt,
            'last_outbound_at': lastOutboundAt,
            'last_first_contact_template_at': lastFirstContactTemplateAt,
          };
        }
      }

      return null;
    } catch (e) {
      debugPrint('⚠️ Error resolving support conversation contact: $e');
      if (rethrowOnError) rethrow;
      return null;
    }
  }

  /// Get all support conversations grouped by status (for ERP inbox)
  Future<Map<String, List<Map<String, dynamic>>>> getSupportInbox() async {
    final response = await _client.from('conversations').select('''
      *,
      conversation_participants(user_id, role),
      messages(id, content, sender_id, created_at, type),
      conversation_contexts(context_type, context_id, is_primary)
    ''').eq('type', 'support').order('last_message_at', ascending: false);

    final conversations = List<Map<String, dynamic>>.from(response);

    // Group by status
    return {
      'pending': conversations.where((c) => c['status'] == 'pending').toList(),
      'active': conversations.where((c) => c['status'] == 'active').toList(),
      'resolved':
          conversations.where((c) => c['status'] == 'resolved').toList(),
    };
  }
}
