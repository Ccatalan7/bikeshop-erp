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

  static const _tables = {
    ..._webTables,
    'mechanic_jobs',
    'mechanic_job_bikes',
    'mechanic_job_tasks',
    'job_statuses',
    'customers',
    'bikes',
    'smart_tasks',
    'sales_invoices',
    'sales_payments',
    'cash_counts',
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
          void tableChanged() => _webTables.contains(table)
              ? out.add(AgentTodaySignal.webOrder)
              : changed();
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
        void topic(String name, bool Function(Map<String, dynamic>) moves) {
          var gap = false;
          unawaited(join(TenantBroadcastHub.instance
              .listen(
                client: client,
                topic: name,
                onEvent: (event) {
                  if (moves(event)) changed();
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

        topic(
            messagingTopic(tenant),
            (event) =>
                event['table'] == 'messages' ||
                event['table'] == 'conversations');
        topic(
            erpNotificationsTopic(tenantId: tenant, recipient: scope.userId),
            (event) =>
                event['operation'] == 'insert' &&
                event['record'] is Map &&
                event['record']['type'] == 'day_closed');
      });
}
