import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Los avisos de cambios por Broadcast (2026-12-04).
///
/// Mientras exista una sola suscripción a `postgres_changes`, Realtime le
/// pregunta a la base qué cambió 96 veces por minuto: fue el 35 % de todo el
/// tiempo de la base, de noche y sin una fila escrita, por tres equipos con el
/// ERP abierto. Cada tabla que la app muestra en vivo avisa ahora ella misma
/// por un tema privado (migración `20261204090000`) y la app escucha con
/// `TenantTableChanges`. Basta **una** suscripción nueva al mecanismo antiguo
/// para que todo ese gasto vuelva: por eso esta prueba cuenta dónde quedan.
void main() {
  final migration = File(
    'supabase/migrations/20261204090000_table_changes_broadcast.sql',
  ).readAsStringSync();
  final adapter = File('lib/shared/services/tenant_table_changes.dart')
      .readAsStringSync();

  final sources = <String, String>{
    for (final entity in Directory('lib').listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.dart'))
        entity.path.replaceAll(r'\', '/'): entity.readAsStringSync(),
  };

  Map<String, int> countOf(Pattern pattern) => {
        for (final entry in sources.entries)
          if (pattern.allMatches(entry.value).isNotEmpty)
            entry.key: pattern.allMatches(entry.value).length,
      };

  test('postgres_changes sólo queda donde no hay otra forma', () {
    expect(
      countOf('.onPostgresChanges('),
      {
        // El respaldo: sólo si el servidor rechaza la entrada al tema.
        'lib/shared/services/tenant_table_changes.dart': 1,
        // El cliente de la tienda no tiene perfil de tienda y no puede unirse
        // al tema: su bandeja (3) y el estado de su conversación (1). La
        // bandeja es además el respaldo del personal ante un rechazo.
        'lib/modules/messaging/services/messaging_service.dart': 4,
      },
      reason: 'Una suscripción nueva a postgres_changes hace que Realtime '
          'vuelva a preguntarle a la base qué cambió 96 veces por minuto. '
          'Escucha con TenantTableChanges y agrega la tabla a la migración '
          'de los avisos.',
    );
    expect(
      countOf(RegExp(r'\.stream\(\s*primaryKey')),
      {
        // Mensajes y reacciones de la conversación abierta del cliente de la
        // tienda; el personal los lee con `staffTenantId`.
        'lib/modules/messaging/services/messaging_service.dart': 2,
      },
      reason: 'Un `.stream()` de Supabase es una suscripción a '
          'postgres_changes.',
    );
  });

  test('cada tabla que la app escucha tiene quien avise en la base', () {
    final announced = RegExp(r"\('([a-z_]+)', array\[")
        .allMatches(migration)
        .map((match) => match.group(1)!)
        .toSet();
    expect(announced, hasLength(20));

    final listened = <String, Set<String>>{};
    final call = RegExp(
      r"TenantTableChanges\.instance\s*\.listen(?:ForUser)?\(",
    );
    final literalTable = RegExp(r"\btable:\s*'([a-z_]+)'");
    for (final entry in sources.entries) {
      for (final match in call.allMatches(entry.value)) {
        final end = (match.end + 400).clamp(0, entry.value.length);
        final window = entry.value.substring(match.end, end);
        final table = literalTable.firstMatch(window)?.group(1);
        if (table != null) {
          listened.putIfAbsent(table, () => {}).add(entry.key);
        }
      }
    }
    // Las que se escuchan por nombre en una constante o una lista.
    final sales =
        sources['lib/modules/sales/services/sales_service.dart']!;
    expect(sales, contains("_invoicesCollection = 'sales_invoices'"));
    expect(sales, contains("_paymentsCollection = 'sales_payments'"));
    expect(sales, contains('table: _invoicesCollection'));
    expect(sales, contains('table: _paymentsCollection'));
    final purchases =
        sources['lib/modules/purchases/services/purchase_service.dart']!;
    for (final table in const [
      'purchase_receipts',
      'purchase_receipt_resolution_allocations',
      'purchase_credit_notes',
    ]) {
      expect(purchases, contains("'$table',"));
      listened.putIfAbsent(table, () => {});
    }
    listened
      ..putIfAbsent('sales_invoices', () => {})
      ..putIfAbsent('sales_payments', () => {});

    expect(
      listened.keys.toSet().difference(announced),
      isEmpty,
      reason: 'La app escucha una tabla que la base no avisa: el aviso no '
          'llegaría nunca. Agrégala a la lista de la migración de los avisos.',
    );
    expect(
      announced.difference(listened.keys.toSet()),
      isEmpty,
      reason: 'La base avisa de una tabla que nadie escucha: es gasto sin '
          'uso.',
    );
  });

  test('lo que viaja es el id, y la fila se lee con la sesión de quien mira',
      () {
    expect(migration, contains("jsonb_build_object('id', changed.id)"));
    expect(migration, contains("'table-changes:' || v_group.tenant_id::text"));
    expect(migration, contains("'my-table-changes:' || v_group.user_id"));
    // Una sentencia grande dice cuántas filas, no cuáles.
    expect(migration, contains('<= 50'));
    // Ninguna fila entera sale de la función: `to_jsonb(changed)` sólo se usa
    // para leer por nombre una columna de ruta.
    expect(
      RegExp(r'to_jsonb\(changed\)(?!\s*(->| as value))').hasMatch(migration),
      isFalse,
    );

    expect(adapter, contains('TenantBroadcastHub.instance.listen('));
    expect(adapter, contains(".from(table).select(columns).inFilter('id', ids)"));
    // De a uno y en orden: un borrado no adelanta a una lectura.
    expect(adapter, contains('_tail = _tail.then('));
    // El respaldo sólo ante un rechazo, nunca por un corte del socket.
    expect(adapter, contains('isRefusedBroadcastJoin(error)'));
    expect(adapter, isNot(contains('Timer(')));
  });

  test('al volver de un corte se pregunta qué cambió, no se lee todo', () {
    // Un socket que se cortaba cada 51 segundos leía la bandeja de tareas
    // entera en cada unión (2026-10-31), y una app en segundo plano pierde el
    // socket cada hora. Con veinte tablas escuchadas, leer todo en cada
    // vuelta sería un gasto nuevo.
    final since = File(
      'supabase/migrations/20261204110000_table_changes_since.sql',
    ).readAsStringSync();
    expect(adapter, contains("'table_changes_since_v1'"));
    expect(adapter, contains('missed.changes.any(_dispatcher.concerns)'));
    // Sin respuesta no se lee todo: el corte queda abierto y se pregunta otra
    // vez. Y cuando no se puede saber, no más de una vez cada cinco minutos.
    expect(adapter, contains('case MissedTableChangesKind.unanswered:'));
    expect(adapter, contains('blindReloadEvery = Duration(minutes: 5)'));
    // Los temas salen de quien pregunta, nunca de un argumento, y la
    // respuesta no trae el sobre de Realtime ni contenido.
    expect(since, contains("'my-table-changes:' || v_user::text"));
    expect(since, contains("'table-changes:' || v_tenant::text"));
    expect(since, contains('message.private = true'));
    expect(since, contains("sent.payload - 'id'"));
    expect(since, isNot(contains('p_tenant')));
    expect(since, isNot(contains('p_topic')));
    expect(
      since,
      contains(
        'grant execute on function public.table_changes_since_v1(timestamptz) '
        'to authenticated',
      ),
    );
  });

  test('cada quien entra sólo a su tema', () {
    expect(migration, contains("extension = 'broadcast'"));
    expect(
      migration,
      contains("'table-changes:' || (select public.user_tenant_id())::text"),
    );
    expect(
      migration,
      contains("'my-table-changes:' || (select auth.uid())::text"),
    );
    // Realtime autoriza con una fila sintética que deshace: nunca se filtra
    // por la columna durable `private` (20260726170500).
    expect(migration, isNot(contains('and private is true')));
    // Las tablas siguen publicadas: las versiones anteriores de la app aún
    // se suscriben. Vaciar la publicación es un paso aparte.
    expect(migration, isNot(contains('alter publication')));
  });

  test('el portal del trabajador y el correo escuchan su propio tema', () {
    final portal = sources[
        'lib/modules/worker_portal/widgets/worker_tasks_section.dart']!;
    expect(portal, contains('TenantTableChanges.instance.listenForUser('));
    expect(portal, contains("userColumn: 'assigned_to'"));
    final mail =
        sources['lib/modules/mail/providers/mail_account_manager.dart']!;
    expect(mail, contains('TenantTableChanges.instance.listenForUser('));
    expect(mail, contains("userColumn: 'user_id'"));
    expect(migration, contains("('smart_tasks', array['user:assigned_to'])"));
    expect(
      migration,
      contains("('email_push_subscriptions', array['user:user_id'])"),
    );
  });

  test('la conversación abierta del personal no deja una suscripción', () {
    final chat = sources['lib/modules/messaging/providers/chat_provider.dart']!;
    expect(chat, contains('staffTenantId: _staffStreamTenantId'));
    expect(
      chat,
      contains('if (_messagingBroadcastRefused) return null;'),
      reason: 'Con la entrada rechazada, la conversación vuelve al stream '
          'con RLS junto con la bandeja.',
    );
    final service =
        sources['lib/modules/messaging/services/messaging_service.dart']!;
    expect(service, contains('topic: messagingTopic(staffTenantId)'));
    expect(service, contains("table: 'message_reactions'"));
    expect(service, contains("where: {'conversation_id': conversationId}"));
  });
}
