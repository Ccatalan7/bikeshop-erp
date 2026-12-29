import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';

/// Anota a qué estado pasa un trabajo, y qué se relee, sin una base.
class FakeJobMoves extends ChangeNotifier implements BikeshopService {
  FakeJobMoves([List<String>? log]) : log = log ?? [];

  final List<String> log;

  /// El comando no llega.
  bool fails = false;

  MechanicJob _job(String id) => MechanicJob(
        id: id,
        tenantId: 't',
        customerId: 'c',
        arrivalDate: DateTime.utc(2026, 12, 9),
      );

  @override
  Future<JobStatusChange> changeJobStatus(
    String jobId,
    String statusId, {
    required String operationKey,
    JobStatusCustom? targetStatus,
    void Function(List<String> problems)? onBikeFactProblems,
    JobStageMoveReason? reason,
    String? undoesTransitionId,
    String? step,
    String? approvalChannel,
    String? seenStatusId,
    Map<String, dynamic>? answers,
    num? seenTotal,
  }) async {
    if (fails) throw StateError('sin red');
    log.add('pasa a $statusId');
    return JobStatusChange(
      job: _job(jobId),
      changed: true,
      fromStatusId: 's-antes',
      transitionId: 'tr-1',
    );
  }

  @override
  Future<MechanicJob?> rereadJobAfterApproval(String jobId) async {
    log.add('lee');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return _job(jobId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Sin los estados de un taller: el paso trae el nombre del suyo.
class FakeJobStatuses extends ChangeNotifier implements JobStatusService {
  @override
  JobStatusCustom? getStatusById(String? id) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
