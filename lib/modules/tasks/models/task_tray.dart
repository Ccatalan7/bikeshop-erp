import 'task_model.dart';
import 'today_turn.dart';

/// Qué trae cada bandeja de tareas. La barra derecha (`QuickTaskPanel`) y la
/// vista de Trabajos (`PegasTasksWidget`) tenían cada una su copia, y la segunda
/// no supo de lo que alguien deja por un turno (2027-01-02).

/// «Mi bandeja»: las mías y las que me dejaron por este turno.
bool isInMyTaskInbox(TaskModel task,
        {required String? userId, TaskTurn? turn}) =>
    task.kind == TaskKind.task &&
    ((userId != null && task.assignedTo == userId) || (turn?.isMine ?? false));

/// «Equipo»: todo lo que no es personal.
bool isTeamTask(TaskModel task) => task.visibility != TaskVisibility.private;

/// «Personales»: las mías privadas.
bool isMyPersonalTask(TaskModel task, {required String? userId}) =>
    task.visibility == TaskVisibility.private && task.createdBy == userId;

/// Lo último que se cerró, primero lo más reciente. Ordenadas por plazo, como
/// las abiertas, las veinte que se ven eran siempre las más antiguas.
List<TaskModel> recentlyClosedTasks(
  Iterable<TaskModel> tasks, {
  int limit = 20,
}) {
  final closed = tasks.where((task) => task.isDone).toList()
    ..sort((a, b) => b.closedAt!.compareTo(a.closedAt!));
  return closed.take(limit).toList();
}
