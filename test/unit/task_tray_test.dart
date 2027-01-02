import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/tasks/models/task_model.dart';
import 'package:vinabike_erp/modules/tasks/models/task_tray.dart';
import 'package:vinabike_erp/modules/tasks/models/today_handoff.dart';
import 'package:vinabike_erp/modules/tasks/models/today_turn.dart';

void main() {
  TaskModel task(
    String id, {
    TaskStatus status = TaskStatus.completed,
    String? assignedTo,
    DateTime? completedAt,
    DateTime? cancelledAt,
    DateTime? updatedAt,
  }) =>
      TaskModel(
        id: id,
        tenantId: 't',
        title: id,
        createdBy: 'ana',
        status: status,
        assignedTo: assignedTo,
        completedAt: completedAt,
        cancelledAt: cancelledAt,
        updatedAt: updatedAt,
      );

  test('lo cerrado va del último al primero, también lo que no guardó su hora',
      () {
    final closed = recentlyClosedTasks([
      task('antigua', updatedAt: DateTime(2026, 7, 1)),
      task('abierta', status: TaskStatus.pending),
      task('ayer', completedAt: DateTime(2026, 12, 30)),
      task('cancelada',
          status: TaskStatus.cancelled, cancelledAt: DateTime(2026, 12, 31)),
    ], limit: 3);
    expect(closed.map((task) => task.id), ['cancelada', 'ayer', 'antigua']);
  });

  test('mi bandeja trae lo mío y lo que me dejaron por este turno', () {
    const mine = TaskTurn(holder: TodayHolder(name: 'Ana'), isMine: true);
    const his = TaskTurn(holder: TodayHolder(name: 'Beto'), isMine: false);
    final open = task('abierta', status: TaskStatus.pending);
    expect(isInMyTaskInbox(open, userId: 'ana'), isFalse);
    expect(isInMyTaskInbox(open, userId: 'ana', turn: mine), isTrue);
    expect(isInMyTaskInbox(open, userId: 'ana', turn: his), isFalse);
    expect(
        isInMyTaskInbox(task('mía', assignedTo: 'ana'), userId: 'ana'), isTrue);
    // Sin sesión, «de nadie» no es «mío».
    expect(isInMyTaskInbox(open, userId: null), isFalse);
  });

  test('las dos bandejas leen la misma regla', () {
    for (final path in [
      'lib/shared/widgets/quick_task_panel.dart',
      'lib/modules/bikeshop/widgets/pegas_tasks_widget.dart',
    ]) {
      final source = File(path).readAsStringSync();
      for (final rule in [
        'isInMyTaskInbox(',
        'isTeamTask',
        'isMyPersonalTask(',
      ]) {
        expect(source, contains(rule), reason: '$path no usa $rule');
      }
    }
  });
}
