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
  final adapter =
      File('lib/shared/services/tenant_table_changes.dart').readAsStringSync();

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
    final listed = RegExp(r"\('([a-z_]+)', array\[")
        .allMatches(migration)
        .map((match) => match.group(1)!)
        .toSet();
    expect(listed, hasLength(20));
    // Una tabla nueva también puede avisar desde su propia migración, con los
    // mismos disparadores que arma la lista (`problem_reports`,
    // 20261205003000). Se recorren en orden: un `drop` posterior la saca.
    // La sentencia puede ir en una línea o en varias.
    final create = RegExp(
      r'create\s+trigger\s+table_changes_broadcast_insert\s+after\s+insert\s+on\s+'
      r'public\.([a-z_]+)',
    );
    final drop = RegExp(
      r'drop\s+trigger\s+(?:if\s+exists\s+)?table_changes_broadcast_insert\s+on\s+'
      r'public\.([a-z_]+)',
    );
    final announced = {...listed};
    final later = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where(
          (file) =>
              file.path.endsWith('.sql') &&
              !file.path.endsWith('20261204090000_table_changes_broadcast.sql'),
        )
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in later) {
      final text = file.readAsStringSync();
      final events = <(int, String, bool)>[
        for (final match in create.allMatches(text))
          (match.start, match.group(1)!, true),
        for (final match in drop.allMatches(text))
          (match.start, match.group(1)!, false),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      for (final (_, table, created) in events) {
        created ? announced.add(table) : announced.remove(table);
      }
    }
    expect(announced, contains('problem_reports'));
    // Una casilla del correo avisa sólo cuando se enciende o se apaga
    // (20261209234100): sus otras escrituras, las de la sincronización cada
    // dos minutos, no le cambian nada a nadie que mire.
    final mailState = File(
      'supabase/migrations/20261209234100_mail_state_kept_by_its_writes.sql',
    ).readAsStringSync();
    expect(mailState, contains("'table-changes:' || new.tenant_id::text"));
    expect(mailState,
        contains('when (old.is_active is distinct from new.is_active)'));
    announced.add('mail_mailboxes');

    // El comprobante entra sin clasificar. La primera decisión que puede
    // cambiar «Hoy» es la actualización, no la inserción de la fila.
    final receipts = File(
      'supabase/migrations/20261222021000_online_transfer_receipts.sql',
    ).readAsStringSync();
    expect(
        receipts,
        matches(RegExp(
          r'create trigger table_changes_broadcast_update after update on '
          r'public\.online_transfer_receipts\s+referencing new table as changed_rows'
          r'\s+for each statement execute function public\.broadcast_table_changes\(\)',
        )));
    announced.add('online_transfer_receipts');

    final listened = <String, Set<String>>{};
    const todayPath =
        'lib/modules/ai_assistant/services/agent_today_changes.dart';
    final today = sources[todayPath]!;
    expect(today, contains('..._webTables,'));
    expect(today, contains('for (final table in _tables)'));
    for (final list in ['_webTables', '_soonTables', '_tables']) {
      final names =
          today.split('static const $list = {').last.split('};').first;
      for (final match in RegExp(r"'([a-z_]+)'").allMatches(names)) {
        listened.putIfAbsent(match[1]!, () => {}).add(todayPath);
      }
    }
    expect(listened['online_transfer_stock'], contains(todayPath));
    expect(listened['online_transfer_receipts'], contains(todayPath));
    // Hasta el 2026-12-29 estas cambiaban «Hoy» y no avisaban: el otro equipo
    // seguía mostrando lo que alguien ya había dejado para después.
    for (final table in const [
      'agent_today_marks',
      'chat_review_actions',
      'customer_visits',
      'supplier_orders',
      'supplier_advances',
      'customer_quotes',
      'stock_counts',
    ]) {
      expect(listened[table], contains(todayPath), reason: table);
    }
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
    final sales = sources['lib/modules/sales/services/sales_service.dart']!;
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
      // La columna «Transporte» de la lista (20261211203000).
      'expense_links',
    ]) {
      expect(purchases, contains("'$table',"));
      listened.putIfAbsent(table, () => {});
    }
    listened
      ..putIfAbsent('sales_invoices', () => {})
      ..putIfAbsent('sales_payments', () => {});
    // La lista de inventario escucha también cambios de perfil y composición
    // que no necesitan modificar la fila del producto.
    final catalog =
        sources['lib/modules/inventory/services/inventory_service.dart']!;
    final group = catalog
        .split('static const catalogTables = <String>{')
        .last
        .split('};')
        .first;
    expect(catalog, contains('in catalogTables)'));
    for (final match in RegExp(r"'([a-z_]+)'").allMatches(group)) {
      listened.putIfAbsent(match[1]!, () => {}).add('inventory_service.dart');
    }
    // A list subscribes through ListReader with a set of table names.
    final reader = sources['lib/shared/services/list_reader.dart']!;
    expect(reader, contains('for (final table in tables)'));
    expect(reader, contains('table: table,'));
    final watched = RegExp(r"\b_?reader\.watch\((?:const )?\{([^}]+)\}\)");
    for (final entry in sources.entries) {
      for (final group in watched.allMatches(entry.value)) {
        for (final name in RegExp(r"'([a-z_]+)'").allMatches(group[1]!)) {
          listened.putIfAbsent(name[1]!, () => {}).add(entry.key);
        }
      }
    }
    expect(listened['bikes'],
        contains('lib/modules/crm/services/customer_directory_page.dart'));
    // El correo se escucha desde una lista (`MailWatch.tables`).
    final mailWatch = sources['lib/modules/mail/work/mail_watch.dart']!;
    for (final table in const [
      'mail_messages',
      'mail_message_states',
      'mail_mailboxes',
    ]) {
      expect(mailWatch, contains("'$table',"));
      listened.putIfAbsent(table, () => {});
    }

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
    expect(
        adapter, contains(".from(table).select(columns).inFilter('id', ids)"));
    // De a uno y en orden: un borrado no adelanta a una lectura.
    expect(adapter, contains('_tail = _tail.then('));
    // Sin otro camino ante un rechazo: desde 20261206081000 la publicación
    // sólo tiene el chat, y `postgres_changes` no oiría estas tablas.
    expect(adapter, isNot(contains('onPostgresChanges(')));
    expect(adapter, isNot(contains('Timer(')));
  });

  test('Realtime lee el registro de cambios sólo para el chat (R-07)', () {
    // Con una sola suscripción del chat abierta, Realtime decodificaba los
    // cambios de las 21 tablas publicadas en cada vuelta: el 24,4 % del
    // tiempo de la base (medido el 2026-12-06). Las tablas que la app
    // escucha por su tema salieron de la publicación.
    final trim = File(
      'supabase/migrations/20261206081000_realtime_publication_chat_only.sql',
    ).readAsStringSync();
    for (final table in const [
      'customers',
      'email_push_subscriptions',
      'mechanic_job_tasks',
      'mechanic_jobs',
      'online_orders',
      'products',
      'purchase_invoices',
      'purchase_payments',
      'sales_invoices',
      'smart_purchase_list',
      'smart_tasks',
      'stock_adjustments',
      'stock_movements',
    ]) {
      expect(trim, contains("'$table'"), reason: '$table se oye por su tema');
    }
    // El cliente de la tienda escucha su conversación por postgres_changes.
    for (final chat in const [
      'messages',
      'message_reactions',
      'conversations',
      'conversation_participants',
    ]) {
      expect(trim, isNot(contains("'$chat'")), reason: chat);
    }

    // Volver a publicar una tabla devuelve el gasto entero.
    for (final entity in Directory('supabase/migrations').listSync()) {
      final name = entity.uri.pathSegments.last;
      final stamp = RegExp(r'^(\d{14})_').firstMatch(name)?.group(1);
      if (entity is! File || stamp == null) continue;
      if (stamp.compareTo('20261206081000') <= 0) continue;
      expect(
        entity.readAsStringSync().toLowerCase(),
        isNot(contains('alter publication supabase_realtime add')),
        reason: '$name vuelve a publicar una tabla para postgres_changes: '
            'que avise por su tema (20261204090000) y la app la escuche con '
            'TenantTableChanges.',
      );
    }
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
    final portal =
        sources['lib/modules/worker_portal/widgets/worker_tasks_section.dart']!;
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
    expect(service, contains('final topic = messagingTopic(staffTenantId);'));
    expect(service, contains("table: 'message_reactions'"));
    expect(service, contains("where: {'conversation_id': conversationId}"));
  });

  test('quien avisa no repite el mismo aviso dentro de una transacción', () {
    // 2026-12-04: un guardado de un trabajo del taller mandó diez avisos en
    // 213 ms (seis del mismo trabajo, cuatro de la misma bici) y un mensaje de
    // WhatsApp doce, y cada aviso hace que cada ERP abierto relea la fila.
    // Realtime entrega lo de una transacción cuando confirma: el segundo aviso
    // igual no dice nada. Quien mande avisos pregunta antes a la memoria de
    // la transacción (migración `20261204130000`).
    final definition = RegExp(
      r'create or replace function public\.([a-z_0-9]+)\(',
    );
    final latestBody = <String, String>{};
    final migrations = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in migrations) {
      final text = file.readAsStringSync();
      if (!text.contains('realtime.send(')) continue;
      final matches = definition.allMatches(text).toList();
      for (var i = 0; i < matches.length; i++) {
        final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
        latestBody[matches[i].group(1)!] =
            text.substring(matches[i].start, end);
      }
    }

    final senders = {
      for (final entry in latestBody.entries)
        if (entry.value.contains('perform realtime.send(')) entry.key,
    };
    expect(
      senders,
      {
        'broadcast_table_changes',
        'broadcast_messaging_change',
        'broadcast_financial_projection_change',
        // Lleva la fila entera de la notificación: cada escritura es otro
        // aviso, y no pasa por la memoria.
        'broadcast_erp_notification_change',
        // Una casilla del correo que se enciende o se apaga
        // (20261209234100).
        'mail_state_stale_from_mailbox',
      },
      reason: 'Hay un emisor de avisos nuevo: tiene que preguntarle a '
          'notice_repeats_in_transaction_internal antes de mandar, y sumarse '
          'aquí y al read-back de 20261204130000.',
    );

    const memory = 'public.notice_repeats_in_transaction_internal(';
    for (final sender in senders.difference(
      {'broadcast_erp_notification_change'},
    )) {
      final body = latestBody[sender]!;
      expect(body, contains(memory), reason: '$sender avisa sin preguntar');
      expect(
        body.indexOf(memory),
        lessThan(body.indexOf('perform realtime.send(')),
        reason: '$sender pregunta después de mandar',
      );
    }

    final readBack = File(
      'supabase/manual_checks/verification/'
      '20261204130000_one_notice_per_change_per_transaction.sql',
    ).readAsStringSync();
    expect(readBack, contains('los_tres_que_avisan_preguntan_antes'));
    expect(readBack, contains('la_memoria_recuerda_el_ultimo_aviso'));
    expect(readBack, contains('los_disparadores_son_los_mismos'));
  });
}
