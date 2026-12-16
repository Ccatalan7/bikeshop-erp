import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/job_next_step.dart';
import '../models/job_phase.dart';
import '../models/job_phase_facts.dart';

/// Lo que sigue en cada trabajo, leído de la base
/// (`mechanic_job_next_steps_v1`, 20261215003000). Uno para toda la app: la
/// tabla, el formulario, el chat y el teléfono muestran el mismo plan, y el
/// paso que se toca en una pantalla se ve en las otras sin otra lectura.
///
/// Con el interruptor del taller en sombra o apagado la base no devuelve
/// trabajos y [enabled] es falso: ninguna pantalla muestra el botón. Una base
/// sin la función responde igual que en sombra.
class JobNextStepService extends ChangeNotifier {
  JobNextStepService._();

  static final JobNextStepService shared = JobNextStepService._();

  JobNextStepMode _mode = JobNextStepMode.shadow;
  final Map<String, JobNextPlan> _plans = {};
  Map<JobStepCode, JobStepTarget> _targets = const {};

  /// Las fases ya armadas: la tabla las pide por columna y por fila, y sólo
  /// cambian con una lectura.
  final Map<String, ({String? statusName, JobPhaseBoard board})> _boards = {};
  Future<void>? _openRead;

  JobNextStepMode get mode => _mode;

  bool get enabled => _mode == JobNextStepMode.on;

  JobNextPlan? planFor(String? jobId) {
    if (!enabled || jobId == null) return null;
    return _plans[jobId];
  }

  /// Un paso del trabajo: el que propuso la base o, si es de otra fase, el
  /// estado del taller al que lleva. Uno que sólo abre algo (cobrar) no
  /// necesita estado. Nulo si el taller no tiene ese estado, o si el trabajo
  /// ya está ahí.
  JobStepOption? optionFor(String jobId, JobStepCode step) {
    final plan = planFor(jobId);
    if (plan == null) return null;
    final offered = plan.optionFor(step);
    if (offered != null) return offered;
    if (step.effect == JobStepEffect.opens) return JobStepOption(step: step);
    final target = _targets[step];
    return target == null || target.statusId == plan.statusId
        ? null
        : target.option(step);
  }

  /// Las fases de un trabajo con lo que se puede hacer en cada una. Nulo sin
  /// la lectura, o si no trae los hechos de cada paso: la pantalla dibuja la
  /// fase desde el estado, sin acciones.
  JobPhaseBoard? boardFor(String? jobId, {String? statusName}) {
    final plan = planFor(jobId);
    if (plan == null || identical(plan.facts, JobPhaseFacts.none)) return null;
    final built = _boards[plan.jobId];
    if (built != null && built.statusName == statusName) return built.board;
    final board = JobPhaseBoard.fromPlan(
      plan,
      targets: _targets,
      statusName: statusName,
    );
    _boards[plan.jobId] = (statusName: statusName, board: board);
    return board;
  }

  /// Los trabajos abiertos del taller y los entregados que todavía deben, en
  /// una lectura. Dos pantallas que piden a la vez comparten la misma.
  Future<void> loadOpen() {
    final inFlight = _openRead;
    if (inFlight != null) return inFlight;
    final read = _read(null).whenComplete(() => _openRead = null);
    _openRead = read;
    return read;
  }

  /// Sólo estos trabajos (el formulario, el chat, o la fila que acaba de
  /// cambiar).
  Future<void> loadJobs(Iterable<String?> jobIds) {
    final ids = {
      for (final id in jobIds)
        if (id != null && id.trim().isNotEmpty) id.trim(),
    }.toList();
    if (ids.isEmpty) return Future.value();
    return _read(ids);
  }

  /// La respuesta de un cambio de estado trae lo que sigue ahora
  /// (`next_steps` de `transition_mechanic_job_status_v2`): se usa sin otra
  /// lectura. Sin ella (un comprobante releído), se lee el trabajo.
  void applyTransitionResponse(String jobId, Object? nextSteps) {
    final read = JobNextStepsRead.fromMap(nextSteps);
    if (read == null) {
      unawaited(loadJobs([jobId]));
      return;
    }
    _apply(read, requested: [jobId]);
  }

  void clear() {
    _plans.clear();
    _boards.clear();
    _targets = const {};
    _mode = JobNextStepMode.shadow;
    notifyListeners();
  }

  /// Sólo para pruebas: deja una lectura puesta sin ir a la base.
  @visibleForTesting
  void debugApply(JobNextStepsRead read) => _apply(read, requested: null);

  Future<void> _read(List<String>? jobIds) async {
    try {
      final response = await Supabase.instance.client.rpc(
        'mechanic_job_next_steps_v1',
        params: jobIds == null ? const {} : {'p_job_ids': jobIds},
      );
      final read = JobNextStepsRead.fromMap(response);
      if (read == null) return;
      _apply(read, requested: jobIds);
    } catch (error) {
      // Sin la lectura no hay botón: el menú de siempre sigue ahí.
      debugPrint('[JobNextStep] read failed: $error');
    }
  }

  void _apply(JobNextStepsRead read, {required List<String>? requested}) {
    _boards.clear();
    _mode = read.mode;
    if (read.targets.isNotEmpty) _targets = read.targets;
    if (requested == null) {
      _plans
        ..clear()
        ..addAll(read.plans);
    } else {
      for (final id in requested) {
        final plan = read.plans[id];
        if (plan == null) {
          _plans.remove(id);
        } else {
          _plans[id] = plan;
        }
      }
    }
    notifyListeners();
  }
}
