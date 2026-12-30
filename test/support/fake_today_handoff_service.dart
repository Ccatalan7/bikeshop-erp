import 'package:vinabike_erp/modules/tasks/models/today_handoff.dart';
import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';

/// Responde como `agent_today_assign_v1` (20261231080000) sin una base.
class FakeTodayHandoffService implements TodayHandoffService {
  final sent = <({
    String handoffId,
    String employeeId,
    DateTime day,
    List<TodayHandoffItem> items,
    TodayHandoffSource source,
    String? fromId,
    DateTime? openedAt,
  })>[];
  final undone = <String>[];
  final released = <String>[];

  /// Lo que la base no deja, por llave.
  final skips = <String, TodaySkipped>{};
  Object? error;

  /// Llegó y quedó, y la respuesta se perdió.
  Object? lost;

  @override
  Future<TodayHandoffResult> assign({
    required String handoffId,
    required String employeeId,
    required DateTime day,
    required List<TodayHandoffItem> items,
    required TodayHandoffSource source,
    String? fromId,
    DateTime? openedAt,
  }) async {
    if (error case final error?) throw error;
    sent.add((
      handoffId: handoffId,
      employeeId: employeeId,
      day: day,
      items: items,
      source: source,
      fromId: fromId,
      openedAt: openedAt,
    ));
    if (lost case final lost?) throw lost;
    return TodayHandoffResult(
      handoffId: handoffId,
      left: [
        for (final item in items)
          if (!skips.containsKey(item.key)) item.key,
      ],
      skipped: [
        for (final item in items)
          if (skips[item.key] case final skipped?) skipped,
      ],
    );
  }

  @override
  Future<void> undo(String handoffId) async {
    if (error case final error?) throw error;
    undone.add(handoffId);
  }

  @override
  Future<void> release(List<String> ids) async {
    if (error case final error?) throw error;
    released.addAll(ids);
  }
}
