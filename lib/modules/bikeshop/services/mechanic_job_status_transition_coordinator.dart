import '../models/job_move.dart' show sameJobMoveRequest;

typedef MechanicJobStatusTransitionSender = Future<Object?> Function(
  Map<String, dynamic> params,
);
typedef MechanicJobStatusTransitionReadback = Future<Map<String, dynamic>?>
    Function(String operationKey, String jobId);
typedef MechanicJobStatusTransitionAmbiguityTest = bool Function(Object error);

enum MechanicJobStatusTransitionConfirmation {
  acknowledged,
  reconciledFromReadback,
}

class MechanicJobStatusTransitionRequest {
  MechanicJobStatusTransitionRequest({
    required String jobId,
    required String statusId,
    required String operationKey,
    String? reasonCode,
    String? reasonNote,
    String? undoesTransitionId,
    String? step,
    String? approvalChannel,
    String? seenStatusId,
    this.answers,
    this.seenTotal,
  })  : jobId = _required(jobId, 'jobId'),
        statusId = _required(statusId, 'statusId'),
        operationKey = _required(operationKey, 'operationKey'),
        reasonCode = _optional(reasonCode),
        reasonNote = _optional(reasonNote),
        undoesTransitionId = _optional(undoesTransitionId),
        step = _optional(step),
        approvalChannel = _optional(approvalChannel),
        seenStatusId = _optional(seenStatusId);

  final String jobId;
  final String statusId;
  final String operationKey;

  /// El motivo de volver atrás, cancelar o reabrir (B4.2): lo congela el
  /// registro del cambio. Nulo cuando no se pidió.
  final String? reasonCode;
  final String? reasonNote;

  /// La fila del registro que este cambio deshace («Deshacer», B4.2): la
  /// base sólo la acepta si sigue siendo el último cambio y tiene menos de
  /// diez minutos.
  final String? undoesTransitionId;

  /// El paso del botón que pidió el cambio (`start`, `finish`…; flujo del
  /// trabajo, bloque 1). Nulo: se eligió el estado en el menú.
  final String? step;

  /// Cómo aprobó el cliente, cuando el mismo toque lo anota («Empezar ·
  /// aprobó en persona»): `in_person`, `phone` o `workshop`.
  final String? approvalChannel;

  /// El estado que veía la persona al tocar el paso: si otro equipo ya movió
  /// el trabajo, la base no aplica el paso (`job_status_moved`).
  final String? seenStatusId;
  final Map<String, dynamic>? answers;
  final num? seenTotal;

  /// La presencia de p_answers, incluso vacío, distingue v3 de una orden
  /// v2 pendiente. Los parámetros ausentes no viajan.
  Map<String, dynamic> toRpcParams() => {
        'p_job_id': jobId,
        'p_status_id': statusId,
        'p_operation_key': operationKey,
        if (reasonCode != null) 'p_reason_code': reasonCode,
        if (reasonNote != null) 'p_reason_note': reasonNote,
        if (undoesTransitionId != null)
          'p_undoes_transition_id': undoesTransitionId,
        if (step != null) 'p_step': step,
        if (approvalChannel != null) 'p_approval_channel': approvalChannel,
        if (seenStatusId != null) 'p_seen_status_id': seenStatusId,
        if (answers != null) 'p_answers': answers,
        if (seenTotal != null) 'p_seen_total': seenTotal,
      };

  bool matchesReceipt(Object? raw) {
    if (raw is! Map) return false;
    final receipt = Map<String, dynamic>.from(raw);
    // Sólo cobrar, dejar para retirar o recibir pueden resolver otro
    // destino. En v3 se verifica la solicitud completa y el resultado real.
    final actual = receipt['to_status_id']?.toString();
    if (actual == null || actual.isEmpty) return false;
    if (receipt['job_id']?.toString() != jobId ||
        (answers == null && actual != statusId) ||
        receipt['operation_key']?.toString() != operationKey ||
        receipt['id']?.toString().trim().isEmpty != false) {
      return false;
    }

    final request = receipt['request_snapshot'];
    if (request is! Map) return false;
    final stored = Map<String, dynamic>.from(request);
    if (stored['job_id']?.toString() != jobId ||
        stored['status_id']?.toString() != statusId) {
      return false;
    }

    if (answers != null) {
      final expected = {
        for (final e in toRpcParams().entries)
          if (e.key != 'p_operation_key') e.key.substring(2): e.value
      };
      if (!sameJobMoveRequest(expected, stored)) {
        return false;
      }
    }
    final response = _responseSnapshot(receipt);
    if (response == null ||
        response['job_id']?.toString() != jobId ||
        response['status_id']?.toString() != actual ||
        response['changed'] is! bool ||
        response['job'] is! Map) {
      return false;
    }
    final job = Map<String, dynamic>.from(response['job'] as Map);
    return job['id']?.toString() == jobId &&
        job['status_id']?.toString() == actual &&
        job['status']?.toString() == response['status']?.toString();
  }

  static Map<String, dynamic>? _responseSnapshot(
    Map<String, dynamic> receipt,
  ) {
    final nested = receipt['response_snapshot'];
    if (nested is Map) return Map<String, dynamic>.from(nested);
    if (receipt['job'] is Map) return receipt;
    return null;
  }

  static String? _optional(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  static String _required(String value, String name) {
    final normalized = value.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(value, name, 'Must not be empty');
    }
    return normalized;
  }
}

class MechanicJobStatusTransitionResult {
  const MechanicJobStatusTransitionResult({
    required this.request,
    required this.receipt,
    required this.confirmation,
    required this.replayAttempted,
  });

  final MechanicJobStatusTransitionRequest request;
  final Map<String, dynamic> receipt;
  final MechanicJobStatusTransitionConfirmation confirmation;
  final bool replayAttempted;

  bool get reconciledFromReadback =>
      confirmation ==
      MechanicJobStatusTransitionConfirmation.reconciledFromReadback;

  Map<String, dynamic> get authoritativeJobSnapshot {
    final nested = receipt['response_snapshot'];
    final response = nested is Map
        ? Map<String, dynamic>.from(nested)
        : Map<String, dynamic>.from(receipt);
    return Map<String, dynamic>.from(response['job'] as Map);
  }

  bool get changed {
    final nested = receipt['response_snapshot'];
    final response = nested is Map
        ? Map<String, dynamic>.from(nested)
        : Map<String, dynamic>.from(receipt);
    return response['changed'] as bool;
  }

  /// Al releer el evento, v3 trae el plan y la llave de Deshacer dentro
  /// de response_snapshot. La respuesta directa también los trae arriba.
  Object? _moveField(String key) {
    final nested = receipt['response_snapshot'];
    if (request.answers != null && nested is Map && nested.containsKey(key)) {
      return nested[key];
    }
    return receipt[key];
  }

  String? get transitionId {
    final value = _moveField('transition_id')?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  Object? get nextSteps => _moveField('next_steps');

  /// El estado de antes del cambio, según el comprobante.
  String? get fromStatusId {
    final value = receipt['from_status_id']?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// Lo que el servidor escribió en la ficha al terminar el trabajo, y lo que
  /// no pudo (`{applied, problems}`); null si el trabajo no quedó terminado o
  /// el servidor aún no lo hace (ítem 4).
  Object? get installedBikeFacts {
    final nested = receipt['response_snapshot'];
    final response = nested is Map ? nested : receipt;
    return response['installed_bike_facts'];
  }
}

class MechanicJobStatusTransitionReceiptMismatch implements Exception {
  const MechanicJobStatusTransitionReceiptMismatch(this.request);

  final MechanicJobStatusTransitionRequest request;

  @override
  String toString() =>
      'La clave de operación ya tiene un comprobante de estado distinto. '
      'No se reintentó para evitar otra transición.';
}

class MechanicJobStatusTransitionOutcomeUnknown implements Exception {
  const MechanicJobStatusTransitionOutcomeUnknown({
    required this.request,
    required this.firstError,
    required this.replayError,
    required this.readbackError,
  });

  final MechanicJobStatusTransitionRequest request;
  final Object firstError;
  final Object replayError;
  final Object readbackError;

  @override
  String toString() =>
      'No se pudo confirmar el cambio de estado. La ficha se recargará desde '
      'el servidor; cualquier reintento debe conservar la misma operación.';
}

/// El cambio de estado quedó en la bandeja del equipo, con su llave: sin
/// respuesta del servidor, o detrás de un guardado del mismo trabajo que
/// sigue sin respuesta ([queued]). Se aplica solo, en ese orden, también
/// después de cerrar la app.
class MechanicJobStatusTransitionPending implements Exception {
  const MechanicJobStatusTransitionPending({this.queued = false});

  final bool queued;

  @override
  String toString() => queued
      ? 'El cambio de estado quedó en este equipo detrás de otro cambio del '
          'mismo trabajo que sigue sin respuesta (un guardado o la decisión de '
          'garantía); se aplica solo cuando ése se resuelva.'
      : 'El cambio de estado quedó sin respuesta del servidor. Está '
          'respaldado en este equipo con su llave y se aplica solo.';
}

class MechanicJobStatusTransitionCoordinator {
  const MechanicJobStatusTransitionCoordinator({
    required this.send,
    required this.readback,
    required this.isOutcomeAmbiguous,
  });

  final MechanicJobStatusTransitionSender send;
  final MechanicJobStatusTransitionReadback readback;
  final MechanicJobStatusTransitionAmbiguityTest isOutcomeAmbiguous;

  Future<MechanicJobStatusTransitionResult> execute(
    MechanicJobStatusTransitionRequest request,
  ) async {
    Object? firstError;
    try {
      final raw = await send(request.toRpcParams());
      final receipt = _matchingReceipt(request, raw);
      if (receipt != null) {
        return _acknowledged(request, receipt, replayAttempted: false);
      }
      firstError = const FormatException(
        'Status transition returned a mismatched receipt',
      );
    } catch (error) {
      if (!isOutcomeAmbiguous(error)) rethrow;
      firstError = error;
    }

    final firstReadback = await _read(request);
    if (firstReadback.mismatch) {
      throw MechanicJobStatusTransitionReceiptMismatch(request);
    }
    if (firstReadback.receipt != null) {
      return _reconciled(
        request,
        firstReadback.receipt!,
        replayAttempted: false,
      );
    }

    Object? replayError;
    var replayWasDeterministicRejection = false;
    try {
      final raw = await send(request.toRpcParams());
      final receipt = _matchingReceipt(request, raw);
      if (receipt != null) {
        return _acknowledged(request, receipt, replayAttempted: true);
      }
      replayError = const FormatException(
        'Status transition replay returned a mismatched receipt',
      );
    } catch (error) {
      replayError = error;
      replayWasDeterministicRejection = !isOutcomeAmbiguous(error);
    }

    final finalReadback = await _read(request);
    if (finalReadback.mismatch) {
      throw MechanicJobStatusTransitionReceiptMismatch(request);
    }
    if (finalReadback.receipt != null) {
      return _reconciled(
        request,
        finalReadback.receipt!,
        replayAttempted: true,
      );
    }

    if (replayWasDeterministicRejection &&
        firstReadback.error == null &&
        finalReadback.error == null) {
      throw replayError;
    }

    throw MechanicJobStatusTransitionOutcomeUnknown(
      request: request,
      firstError: firstError,
      replayError: replayError,
      readbackError: finalReadback.error ??
          firstReadback.error ??
          StateError('No exact status transition receipt was readable'),
    );
  }

  Future<_StatusTransitionReadback> _read(
    MechanicJobStatusTransitionRequest request,
  ) async {
    try {
      final raw = await readback(request.operationKey, request.jobId);
      if (raw == null) return const _StatusTransitionReadback();
      final receipt = _matchingReceipt(request, raw);
      if (receipt == null) {
        return const _StatusTransitionReadback(mismatch: true);
      }
      return _StatusTransitionReadback(receipt: receipt);
    } catch (error) {
      return _StatusTransitionReadback(error: error);
    }
  }

  MechanicJobStatusTransitionResult _acknowledged(
    MechanicJobStatusTransitionRequest request,
    Map<String, dynamic> receipt, {
    required bool replayAttempted,
  }) =>
      MechanicJobStatusTransitionResult(
        request: request,
        receipt: receipt,
        confirmation: MechanicJobStatusTransitionConfirmation.acknowledged,
        replayAttempted: replayAttempted,
      );

  MechanicJobStatusTransitionResult _reconciled(
    MechanicJobStatusTransitionRequest request,
    Map<String, dynamic> receipt, {
    required bool replayAttempted,
  }) =>
      MechanicJobStatusTransitionResult(
        request: request,
        receipt: receipt,
        confirmation:
            MechanicJobStatusTransitionConfirmation.reconciledFromReadback,
        replayAttempted: replayAttempted,
      );

  Map<String, dynamic>? _matchingReceipt(
    MechanicJobStatusTransitionRequest request,
    Object? raw,
  ) {
    if (!request.matchesReceipt(raw)) return null;
    return Map<String, dynamic>.from(raw! as Map);
  }
}

class _StatusTransitionReadback {
  const _StatusTransitionReadback({
    this.receipt,
    this.error,
    this.mismatch = false,
  });

  final Map<String, dynamic>? receipt;
  final Object? error;
  final bool mismatch;
}
