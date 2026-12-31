import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';
import '../models/job_next_step.dart';
import '../models/job_page_reading.dart';
import 'bike_identity_draft.dart';
import 'bike_intake_photos.dart';
import 'job_glance_service.dart';
import 'job_line_approvals.dart';
import 'job_next_step_service.dart';
import 'job_parts_service.dart';
import 'quick_review_service.dart';

/// Lo que lee la página de un trabajo (R-375).
///
/// Todo parte a la vez y cada parte se muestra cuando llega: las líneas, lo que
/// sigue, sus repuestos, lo aprobado, lo que falta revisar y sus fotos. Ninguna
/// espera a otra, y si una falla el resto se ve igual.
class JobPageController extends ChangeNotifier {
  JobPageController(
    this.jobId, {
    JobGlanceService? glances,
    JobNextStepService? steps,
    JobPartsService? parts,
    Future<JobLineApprovals> Function(String jobId)? approvals,
    Future<List<QuickReviewTask>> Function()? reviews,
    Future<List<BikePhotoSet>> Function(String bikeId)? photos,
    this.clock = shopNow,
  })  : _glances = glances ?? JobGlanceService.shared,
        _steps = steps ?? JobNextStepService.shared,
        _parts = parts ?? JobPartsService.shared,
        _readApprovals = approvals ?? JobLineApprovalService().forJob,
        _readReviews = reviews ?? QuickReviewService.shared.today,
        _readPhotos = photos ?? BikeIntakeSession.defaultGateway.photoSets {
    _seen = _steps.planFor(jobId);
    _glances.addListener(notifyListeners);
    _parts.addListener(notifyListeners);
    _steps.addListener(_onSteps);
  }

  final String jobId;
  final DateTime Function() clock;
  final JobGlanceService _glances;
  final JobNextStepService _steps;
  final JobPartsService _parts;
  final Future<JobLineApprovals> Function(String jobId) _readApprovals;
  final Future<List<QuickReviewTask>> Function() _readReviews;
  final Future<List<BikePhotoSet>> Function(String bikeId) _readPhotos;

  JobLineApprovals _approvals = JobLineApprovals.empty;
  List<QuickReviewTask> _reviews = const [];
  final Map<String, List<BikePhotoSet>> _photos = {};
  JobNextPlan? _seen;
  Future<void>? _reading;
  bool _isGone = false;

  JobNextPlan? get plan => _steps.planFor(jobId);

  /// Nulo mientras no llega el trabajo.
  JobPageReading? get reading => switch (_glances.of(jobId)) {
        final glance? => JobPageReading(
            glance: glance,
            now: clock(),
            plan: plan,
            approvals: _approvals,
            stock: _glances.stockOf(jobId),
            parts: _parts.forJob(jobId),
            reviews: _reviews,
          ),
        null => null,
      };

  bool get hasFailed => _glances.hasFailed(jobId);

  List<BikePhotoSet>? photosOf(String? bikeId) => _photos[bikeId];

  /// Cuántas fotos se ven al abrir las de cada bici: su imagen y las que sacó
  /// quien la recibió.
  Map<String, int> get photoCounts => {
        for (final bike in _glances.of(jobId)?.bikes ?? const [])
          if (bike.bike case final known? when known.id != null)
            known.id!: BikeIdentityDraft.photosOf(known).take(1).length +
                (_photos[known.id]
                        ?.fold<int>(0, (sum, set) => sum + set.shots.length) ??
                    0),
      };

  Future<void> load() =>
      _reading ??= _read().whenComplete(() => _reading = null);

  Future<void> _read() => Future.wait([
        _glances.load(jobId).then((_) => _loadPhotos()),
        _glances.loadStock(jobId),
        _steps.loadJobs([jobId]),
        _parts.loadJob(jobId),
        _keep(
            'approvals', _readApprovals(jobId), (value) => _approvals = value),
        _keep(
          'reviews',
          _readReviews(),
          (value) => _reviews = [
            for (final task in value)
              if (task.jobId == jobId) task,
          ],
        ),
      ]);

  Future<void> _loadPhotos() => Future.wait([
        for (final bike in _glances.of(jobId)?.bikes ?? const [])
          if (bike.bike?.id case final String id when !_photos.containsKey(id))
            _keep('photos', _readPhotos(id), (value) => _photos[id] = value),
      ]);

  Future<void> _keep<T>(
      String what, Future<T> read, void Function(T value) keep) async {
    try {
      final value = await read;
      if (_isGone) return;
      keep(value);
      notifyListeners();
    } catch (error) {
      debugPrint('[JobPage] $what: $error');
    }
  }

  /// El plan se relee solo cuando la base avisa que el trabajo cambió en otra
  /// parte: con él se ponen al día las líneas y lo aprobado.
  void _onSteps() {
    final plan = this.plan;
    final changed = !identical(plan, _seen);
    _seen = plan;
    notifyListeners();
    if (changed && _reading == null) unawaited(load());
  }

  @override
  void dispose() {
    _isGone = true;
    _glances.removeListener(notifyListeners);
    _parts.removeListener(notifyListeners);
    _steps.removeListener(_onSteps);
    super.dispose();
  }
}
