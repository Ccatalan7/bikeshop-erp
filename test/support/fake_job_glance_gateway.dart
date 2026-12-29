import 'dart:async';

import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_glance_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_stock.dart';

/// Contesta por la base las lecturas de la ficha de un trabajo.
class FakeJobGlanceGateway extends JobGlanceGateway {
  FakeJobGlanceGateway(this.rows);

  List<Map<String, Object?>> rows;

  /// Las líneas sin stock o que no alcanzan, por trabajo.
  Map<String, Map<String, JobLineStock>> stocks = {};
  Map<String, JobLastWord> words = {};
  Object? error;
  Completer<void>? hold;

  /// Qué trabajos se pidieron juntos, en orden.
  final asked = <List<String>>[];

  @override
  Future<List<JobGlance>> read(List<String> jobIds) async {
    asked.add(jobIds);
    await hold?.future;
    if (error case final error?) throw error;
    return [
      for (final row in rows)
        if (jobIds.contains(row['id'])) JobGlance.fromMap(row)!,
    ];
  }

  @override
  Future<Map<String, JobLineStock>> stock(String jobId) async =>
      stocks[jobId] ?? const {};

  @override
  Future<JobLastWord?> lastWord(String conversationId) async =>
      words[conversationId];
}
