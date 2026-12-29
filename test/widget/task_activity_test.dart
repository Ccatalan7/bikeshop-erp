import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/tasks/models/smart_task_event.dart';
import 'package:vinabike_erp/modules/tasks/models/task_model.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/modules/tasks/widgets/task_activity.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/fake_change_history_service.dart';

class _Tasks extends ChangeNotifier implements TaskService {
  int reads = 0;

  @override
  Future<List<SmartTaskEvent>> fetchEvents(String taskId,
      {int limit = 50}) async {
    reads++;
    SmartTaskEvent event(String id, String type, String at, {String? user}) =>
        SmartTaskEvent.fromJson({
          'id': id,
          'task_id': taskId,
          'event_type': type,
          'actor_user_id': user,
          'created_at': at,
        });
    return [
      event('e3', 'completed', '2026-12-28T18:05:00Z', user: 'u-vera'),
      event('e2', 'assigned', '2026-12-28T16:40:00Z', user: 'u-beto'),
      event('e1', 'created', '2026-12-28T15:44:00Z'),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// La actividad de una tarea dice quién hizo cada cosa.
void main() {
  final service = _Tasks();
  late FakeChangeHistoryService history;

  setUp(() {
    service.reads = 0;
    history = FakeChangeHistoryService(changes: {
      't1': changesFrom([
        changeMap('task', DateTime.utc(2026, 12, 28, 18, 5),
            id: 'task:e3',
            what: 'completed',
            actor: personActor('Vera Ejemplo', there: ['Beto'])),
        changeMap('task', DateTime.utc(2026, 12, 28, 15, 44),
            id: 'task:e1', what: 'created', actor: claudeReadTheChat),
      ]),
    });
  });

  Future<void> show(WidgetTester tester, {int version = 1}) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: TaskActivity(
          task: TaskModel(
            id: 't1',
            tenantId: 't',
            title: 'Avisar cuando llegue la maza',
            createdBy: '',
            version: version,
          ),
          service: service,
          history: history,
          nameOf: (user) => const {'u-vera': 'Vera', 'u-beto': 'Beto'}[user],
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('Claude, una persona y la cuenta de quien no estaba',
      (tester) async {
    await show(tester);
    // La hora es la del taller, esté donde esté el equipo.
    expect(find.text('28/12 12:44 · Creada — Claude'), findsOneWidget);
    expect(
      find.text('28/12 15:05 · Completada — Cuenta de Vera'),
      findsOneWidget,
    );
    // De ésta no llegó firma: queda el nombre de la cuenta, y sin signo.
    expect(find.text('28/12 13:40 · Asignada — Beto'), findsOneWidget);
    expect(find.byType(ChangeSign), findsNWidgets(2));

    await tester.tap(find.text('IA'));
    await tester.pumpAndSettle();
    expect(find.text('Leyó el chat'), findsOneWidget);
    expect(find.text('Toda la historia'), findsNothing,
        reason: 'la historia ya es esta lista');
  });

  testWidgets('lo que hizo quien mira va sin signo, y sin margen si es todo',
      (tester) async {
    history = FakeChangeHistoryService(changes: {
      't1': changesFrom([
        changeMap('task', DateTime.utc(2026, 12, 28, 18, 5),
            id: 'task:e3',
            what: 'completed',
            actor: personActor('Vera Ejemplo', mine: true)),
      ]),
    });
    await show(tester);
    expect(find.byType(ChangeSign), findsNothing);
    final row = find.text('28/12 15:05 · Completada — Vera');
    expect(tester.getTopLeft(row).dx, 0);
  });

  testWidgets('sin la firma se lee como antes', (tester) async {
    history.fails = true;
    await show(tester);
    expect(find.text('28/12 15:05 · Completada — Vera'), findsOneWidget);
    expect(find.text('28/12 12:44 · Creada'), findsOneWidget);
    expect(find.byType(ChangeSign), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se vuelve a leer cuando la tarea cambia', (tester) async {
    await show(tester);
    await show(tester);
    expect(service.reads, 1);
    await show(tester, version: 2);
    expect(service.reads, 2);
  });
}
