import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/bikeshop_models.dart';
import '../models/job_next_step.dart' show JobMoveUndo;
import '../services/bikeshop_service.dart';
import '../services/job_next_step_service.dart';
import '../../../shared/utils/error_words.dart';

/// La base ya no acepta el «Deshacer»: hubo otro cambio de estado después,
/// o pasaron más de diez minutos (`job_status_undo_expired`).
class JobStatusUndoExpired implements Exception {
  const JobStatusUndoExpired();

  @override
  String toString() => 'No se deshizo · hubo otro cambio o pasaron 10 min';
}

bool _isUndoExpired(Object error) =>
    error is PostgrestException &&
    error.message.contains('job_status_undo_expired');

/// El cambio que el menú ofrece deshacer, como si acabara de responder el
/// comando: lo deshace la misma función que la franja.
JobStatusChange jobStatusChangeToUndo(MechanicJob job, JobMoveUndo undo) =>
    JobStatusChange(
      job: job,
      changed: true,
      usedAnswers: true,
      transitionId: undo.transitionId,
      fromStatusId: undo.statusId,
    );

/// Deshace [change] con el mismo comando del estado (B4.2): vuelve al estado
/// de antes con la fila del registro, y ese regreso no pide motivo. Devuelve
/// el trabajo como quedó; lanza [JobStatusUndoExpired] si la base ya no lo
/// acepta. Lo que sigue queda puesto con la misma respuesta.
Future<JobStatusChange> undoJobStatusChange(
  BikeshopService service,
  JobStatusChange change, {
  JobStatusCustom? previousStatus,
  void Function(List<String> problems)? onBikeFactProblems,
}) async {
  final jobId = change.job.id;
  final fromStatusId = change.fromStatusId;
  if (!change.canUndo || jobId == null || fromStatusId == null) {
    throw const JobStatusUndoExpired();
  }
  try {
    final undone = await service.changeJobStatus(
      jobId,
      fromStatusId,
      operationKey: const Uuid().v4(),
      targetStatus: previousStatus,
      undoesTransitionId: change.transitionId,
      answers: change.usedAnswers ? const {} : null,
      onBikeFactProblems: onBikeFactProblems,
    );
    JobNextStepService.shared.applyTransitionResponse(jobId, undone.nextSteps);
    return undone;
  } catch (error) {
    if (_isUndoExpired(error)) throw const JobStatusUndoExpired();
    rethrow;
  }
}

/// «Estado: X · Deshacer» después de cambiar el estado (B4.2, como en el
/// lienzo). Sin la fila del registro (un comprobante releído) o sin cambio,
/// queda sólo «Estado: X». La franja dura diez segundos; después, el menú de
/// estado ofrece lo mismo mientras la base lo acepte (diez minutos).
void showJobStatusChangedSnackBar(
  BuildContext context, {
  required JobStatusChange change,
  required String statusName,
  required Future<void> Function() onUndo,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      key: const ValueKey('job-status-changed-snackbar'),
      content: Text('Estado: $statusName'),
      duration: Duration(seconds: change.canUndo ? 10 : 2),
      persist: false,
      action: change.canUndo
          ? SnackBarAction(
              key: const ValueKey('job-status-undo'),
              label: 'Deshacer',
              onPressed: () => unawaited(onUndo()),
            )
          : null,
    ),
  );
}

/// «Estado: X» después de deshacer. Reemplaza a la franja que lo ofrecía: con
/// el menú se puede deshacer antes de que ella se vaya.
void showJobStatusUndone(
  ScaffoldMessengerState? messenger, {
  required String statusName,
}) {
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text('Estado: $statusName'),
      duration: const Duration(seconds: 2),
    ),
  );
}

/// El aviso de un «Deshacer» que no se pudo: la base ya no lo acepta, o
/// falló el envío.
void showJobStatusUndoFailed(BuildContext context, Object error) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        error is JobStatusUndoExpired
            ? errorSentence(error)
            : 'No se deshizo · ${errorSentence(error)}',
      ),
    ),
  );
}
