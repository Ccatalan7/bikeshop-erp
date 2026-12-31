import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/tenant_broadcast_channel.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../accounting/services/financial_projection_refresh_coordinator.dart';
import '../models/agent_today.dart';

/// Sólo invalidaciones. Ni la fila ni los permisos de quien la cambió sirven
/// para armar «Hoy». Cada cuenta vuelve a pedir su propia lista.
class AgentTodayChanges {
  const AgentTodayChanges(this.client, this.finance);

  final SupabaseClient client;
  final FinancialProjectionRefreshCoordinator finance;

  // Un solo tema privado. TenantTableChanges comparte la consulta por lo que
  // se perdió durante un corte, incluso con las otras pantallas.
  static const _webTables = {
    'online_orders',
    'online_transfer_stock',
    'online_transfer_receipts',
  };

  // Lo que saca o pone una fila: alguien movió un trabajo, cobró, dejó algo
  // para después, llegó un repuesto o Claude leyó un chat. Se ve en segundos
  // (dueño, 2026-12-29: «qué tanto se demoran en desaparecer de ahí»).
  static const _soonTables = {
    'mechanic_jobs',
    'mechanic_job_bikes',
    'mechanic_job_tasks',
    'smart_tasks',
    'sales_payments',
    'cash_counts',
    // La transferencia que avisó un banco, y quien la contestó (20261231440000).
    'bank_notice_payments',
    'stock_counts',
    'chat_review_actions',
    'customer_visits',
    'customer_quotes',
    'supplier_orders',
    // Lo que ya se le transfirió a un proveedor (20261231040000).
    'supplier_advances',
    'supply_needs',
    'supply_need_links',
    // Quién tiene cada cosa, y quién entró o se fue (repartir-y-traspaso.md).
    'agent_today_assignments',
    'attendances',
    // Lo que Claude terminó de armar (20261231218000).
    'today_claude_work',
  };

  static const _tables = {
    ..._webTables,
    ..._soonTables,
    // Quién abrió una fila o decidió algo de ella: se pregunta sólo eso.
    'agent_today_marks',
    'job_statuses',
    'customers',
    'bikes',
    'sales_invoices',
    'purchase_invoices',
    'purchase_payments',
    'purchase_receipts',
    'purchase_receipt_resolution_allocations',
    'purchase_credit_notes',
    'expense_links',
    'products',
    'product_categories',
    'stock_movements',
    'stock_adjustments',
    'product_set_components',
    'service_product_profile_mappings',
  };

  Stream<AgentTodaySignal> listen(ErpAuthorityScopeKey scope) =>
      Stream.multi((out) {
        final tenant = scope.tenantId;
        void changed() => out.add(AgentTodaySignal.regular);

        // El banco no emite por cada pregunta. Sí avisan los asientos y pagos
        // que la resuelven, y los comandos de conciliación de este equipo.
        final money = finance.signals.listen((signal) {
          if (finance.tenantId == tenant &&
              signal.changes.any((kind) =>
                  kind != FinancialProjectionChangeKind.tenantScope &&
                  kind != FinancialProjectionChangeKind.revalidation)) {
            changed();
          }
        });

        final cancels = <AsyncCallback>[money.cancel];
        var closed = false;
        Future<void> join(Future<AsyncCallback> subscription) async {
          try {
            final cancel = await subscription;
            if (closed) {
              await cancel();
            } else {
              cancels.add(cancel);
            }
          } catch (error) {
            debugPrint('[AgentToday] No se pudo escuchar el aviso: $error');
          }
        }

        out.onCancel = () async {
          closed = true;
          await Future.wait(cancels.map((cancel) => cancel()));
        };

        for (final table in _tables) {
          void tableChanged() => out.add(table == 'agent_today_marks'
              ? AgentTodaySignal.mark
              : _webTables.contains(table)
                  ? AgentTodaySignal.webOrder
                  : _soonTables.contains(table)
                      ? AgentTodaySignal.soon
                      : AgentTodaySignal.regular);
          unawaited(join(TenantTableChanges.instance
              .listen(
                client: client,
                tenantId: tenant,
                table: table,
                readRows: false,
                onChange: (_) => tableChanged(),
                onReload: tableChanged,
              )
              .then((listener) => listener.unsubscribe)));
        }

        // Los otros temas no tienen historial. Recuperar una vez al volver
        // del corte, nunca por el primer «suscrito» que repite el hub.
        void topic(String name,
            AgentTodaySignal? Function(Map<String, dynamic>) read) {
          var gap = false;
          unawaited(join(TenantBroadcastHub.instance
              .listen(
                client: client,
                topic: name,
                onEvent: (event) {
                  if (read(event) case final signal?) out.add(signal);
                },
                onStatus: (status, _) {
                  if (status == TenantBroadcastStatus.subscribed && gap) {
                    changed();
                  }
                  gap = status != TenantBroadcastStatus.subscribed;
                },
              )
              .then((listener) => listener.cancel)));
        }

        topic(messagingTopic(tenant), messageSignal);
        topic(
            erpNotificationsTopic(tenantId: tenant, recipient: scope.userId),
            (event) => event['operation'] == 'insert' &&
                    event['record'] is Map &&
                    event['record']['type'] == 'day_closed'
                ? AgentTodaySignal.regular
                : null);
      });

  /// Un mensaje nuevo, o uno que no llegó, mueve la lista. Que uno quede
  /// «enviado», «entregado» o «leído» no: eran la mitad de los avisos del chat
  /// y hacían releer «Hoy» para nada (medido 2026-12-29).
  @visibleForTesting
  static AgentTodaySignal? messageSignal(Map<String, dynamic> event) {
    if (event['table'] == 'conversations') return AgentTodaySignal.regular;
    if (event['table'] != 'messages') return null;
    if (event['operation'] == 'insert') return AgentTodaySignal.soon;
    return switch (event['external_status']) {
      'failed' || 'undelivered' || 'error' => AgentTodaySignal.soon,
      'queued' || 'accepted' || 'sent' || 'delivered' || 'read' => null,
      // Borrado, editado, o la transcripción de un audio.
      _ => AgentTodaySignal.regular,
    };
  }
}
