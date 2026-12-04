import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// La pasada única de cada minuto (2026-12-04).
///
/// Siete tareas corrían cada minuto, cada una con su conexión nueva, para
/// preguntarle a sus tablas si había trabajo: 190 ms y 7.400 bloques por
/// minuto con todas las colas vacías, en una base a la que le falta memoria.
/// Desde la migración `20261204100000` las escrituras anotan en
/// `work_wakeups` que hay algo que mirar y una sola tarea
/// (`vinabike_due_work`) lee esa lista. Basta una tarea nueva con horario de
/// cada minuto para volver a lo de antes: por eso esta prueba las cuenta.
void main() {
  const migrationName = '20261204100000_one_pass_reads_one_list.sql';
  final migration =
      File('supabase/migrations/$migrationName').readAsStringSync();

  Set<String> workersOf(String functionName) {
    final start = migration.indexOf('function public.$functionName(');
    expect(start, isNot(-1), reason: 'Falta $functionName en la migración.');
    final end = migration.indexOf(r'$$;', start);
    return RegExp(r"when '([a-z_]+)' then")
        .allMatches(migration.substring(start, end))
        .map((match) => match.group(1)!)
        .toSet();
  }

  test('ninguna migración posterior agrega otra tarea de cada minuto', () {
    final schedule = RegExp(
      r"cron\.schedule\(\s*'([^']+)'\s*,\s*'([^']+)'",
      multiLine: true,
    );
    final offenders = <String>[];
    for (final entity in Directory('supabase/migrations').listSync()) {
      if (entity is! File || !entity.path.endsWith('.sql')) continue;
      final name = entity.uri.pathSegments.last;
      if (name.compareTo(migrationName) < 0) continue;
      for (final match in schedule.allMatches(entity.readAsStringSync())) {
        final job = match.group(1)!;
        final when = match.group(2)!.trim().toLowerCase();
        final everyMinute = when == '* * * * *' ||
            when == '*/1 * * * *' ||
            when.contains('second');
        if (everyMinute && job != 'vinabike_due_work') {
          offenders.add('$name: $job ($when)');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Una tarea de cada minuto abre una conexión nueva por minuto '
          'para preguntar si hay trabajo. Súmala como trabajador de la pasada '
          'única: su rama en work_run_internal, su reloj '
          '(<trabajador>_next_due_internal), sus avisos en work_wakeups y su '
          'nombre en work_workers_internal '
          '(docs/development/AGENT_DATABASE_CONTRACT.md, «Las tareas de cada '
          'minuto»).',
    );
  });

  test('cada trabajador tiene su pasada y su reloj', () {
    final listStart =
        migration.indexOf('function public.work_workers_internal()');
    final listed = RegExp(r"'([a-z_]+)'")
        .allMatches(
          migration.substring(listStart, migration.indexOf(r'$$;', listStart)),
        )
        .map((match) => match.group(1)!)
        .toSet();
    expect(listed, hasLength(7));
    expect(workersOf('work_run_internal'), listed);
    expect(workersOf('work_next_due_internal'), listed);
    for (final worker in listed) {
      expect(
        migration,
        contains('function public.${worker}_next_due_internal('),
        reason: 'El trabajador $worker no dice cuándo necesita mirar otra '
            'vez: se quedaría dormido con trabajo que depende de la hora.',
      );
    }
  });

  test('un minuto sin nada vencido sólo mira la lista', () {
    final start = migration.indexOf('function public.run_due_work_v1()');
    final body = migration.substring(start, migration.indexOf(r'$$;', start));
    final lookAtTheList = body.indexOf('if not exists (');
    final takeTheDue = body.indexOf('for v_due in');
    expect(lookAtTheList, isNot(-1));
    expect(
      lookAtTheList < takeTheDue,
      isTrue,
      reason: 'plpgsql planea cada sentencia la primera vez que corre: la '
          'pregunta por la lista va primero, para que el resto no cueste '
          'nada en un minuto vacío.',
    );
    // Un trabajador que falla no frena a los otros.
    expect(
      RegExp(r'exception when others then').allMatches(body).length,
      greaterThanOrEqualTo(3),
    );
  });

  test('los avisos son por fila y no llaman funciones en su condición', () {
    // Por sentencia se dispara igual con cero filas: una pasada que no
    // encuentra qué actualizar se despertaría sola cada minuto.
    expect(
      migration,
      contains('for each row %s execute function public.work_wake_from_row'),
    );
    expect(migration, isNot(contains('for each statement')));
    final conditions = RegExp(r'\$w\$(.*?)\$w\$', dotAll: true)
        .allMatches(migration)
        .map((match) => match.group(1)!)
        .toList();
    expect(conditions, isNotEmpty);
    for (final condition in conditions) {
      expect(
        RegExp(r'\b(public|auth|extensions)\.').hasMatch(condition),
        isFalse,
        reason: 'La condición de un disparador la evalúa quien escribe: una '
            'función cerrada al personal haría fallar el guardado.',
      );
    }
  });

  test('la defensa no ocupa el lugar del reloj', () {
    // 2026-12-04, 11:04: un aviso de la defensa escrito mientras corría la
    // pasada hizo que no se anotara el reloj del trabajador, y la llamada
    // siguiente quedó como «trabajo que nadie anunció». Quien vuelva a
    // definir la pasada tiene que partir de esta versión.
    final latest = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.sql'))
        .where((file) => file
            .readAsStringSync()
            .contains('create or replace function public.run_due_work_v1()'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(latest, isNotEmpty);
    final definition = latest.last.readAsStringSync();
    final start = definition
        .indexOf('create or replace function public.run_due_work_v1()');
    final body = definition.substring(start, definition.indexOf(r'$$;', start));
    final rearm = body.indexOf("'rearm'\n       where not exists (");
    expect(rearm, isNot(-1), reason: 'la pasada ya no anota su reloj así');
    expect(
      body.substring(rearm, body.indexOf('end if;', rearm)),
      contains("and wakeup.source <> 'heartbeat'"),
      reason: 'un aviso de la defensa no vuelve innecesario el del reloj',
    );
  });

  test('la defensa está nombrada y deja dicho lo que encuentra', () {
    expect(migration, contains("'vinabike_due_work_heartbeat'"));
    expect(migration, contains('unannounced'));
    final readBack = File(
      'supabase/manual_checks/verification/'
      '20261204100000_one_pass_reads_one_list.sql',
    ).readAsStringSync();
    expect(readBack, contains('una_sola_tarea_por_minuto'));
    expect(readBack, contains('ningun_trabajo_quedo_sin_quien_lo_despierte'));
  });
}
