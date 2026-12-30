import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/bikeshop_models.dart';
import '../services/bikeshop_service.dart';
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

/// Deshace [change] con el mismo comando del estado (B4.2): vuelve al estado
/// de antes con la fila del registro, y ese regreso no pide motivo. Devuelve
/// el trabajo como quedó; lanza [JobStatusUndoExpired] si la base ya no lo
/// acepta.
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
    return await service.changeJobStatus(
      jobId,
      fromStatusId,
      operationKey: const Uuid().v4(),
      targetStatus: previousStatus,
      undoesTransitionId: change.transitionId,
      answers: change.usedAnswers ? const {} : null,
      onBikeFactProblems: onBikeFactProblems,
    );
  } catch (error) {
    if (_isUndoExpired(error)) throw const JobStatusUndoExpired();
    rethrow;
  }
}

/// «Estado: X · Deshacer» después de cambiar el estado (B4.2, como en el
/// lienzo). Sin la fila del registro (un comprobante releído) o sin cambio,
/// queda sólo «Estado: X». La franja dura diez segundos; después, volver se
/// hace desde el menú (con la regla encendida, «Marcado por error»).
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
