import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';
import '../models/job_next_step.dart';
import '../models/job_page_reading.dart';
import '../models/job_quote_works.dart';
import 'bike_identity_draft.dart';
import 'bike_intake_photos.dart';
import 'bike_pending_work.dart';
import 'job_diagnosis_gaps.dart';
import 'job_glance_service.dart';
import 'job_line_approvals.dart';
import 'job_lines_editor.dart';
import 'job_next_step_service.dart';
import 'job_parts_service.dart';
import 'job_quote_works_service.dart';
import 'quick_review_controller.dart';
import 'quick_review_service.dart';

/// Lo que lee la página de un trabajo (R-375).
///
/// Todo parte a la vez y cada parte se muestra cuando llega: las líneas, lo que
/// sigue, sus repuestos, lo aprobado, lo que falta revisar y sus fotos. Ninguna
/// espera a otra, y si una falla el resto se ve igual.
///
/// Las líneas se ven como las tiene [lines], que las cambia y las guarda; al
/// guardar, se relee lo que depende de ellas. A qué grupo del presupuesto va cada
/// una, y qué falta, llega después: la lista no lo espera.
///
/// El diagnóstico de cada bici se lee cuando se abre ([reviewOf]) y se guarda
/// solo. Lo que se contesta cambia lo que falta en el presupuesto.
class JobPageController extends ChangeNotifier {
  JobPageController(
    this.jobId, {
    JobGlanceService? glances,
    JobNextStepService? steps,
    JobPartsService? parts,
    Future<JobLineApprovals> Function(String jobId)? approvals,
    Future<List<QuickReviewTask>> Function()? reviews,
    Future<List<BikePhotoSet>> Function(String bikeId)? photos,
    Future<JobQuoteWorks> Function(String jobId)? works,
    BikePendingWorkService? pending,
    JobDiagnosisGapService? gaps,
    QuickReviewController Function(String jobBikeId)? review,
    this.lines,
    this.clock = shopNow,
    this.checkPause = const Duration(milliseconds: 300),
    this.patience = const Duration(milliseconds: 1200),
  })  : _glances = glances ?? JobGlanceService.shared,
        _steps = steps ?? JobNextStepService.shared,
        _parts = parts ?? JobPartsService.shared,
        _readApprovals = approvals ?? JobLineApprovalService().forJob,
        _readReviews = reviews ?? QuickReviewService.shared.today,
        _readPhotos = photos ?? BikeIntakeSession.defaultGateway.photoSets,
        _readWorks = works ?? JobQuoteWorksService.shared.load,
        _leftovers = pending ?? BikePendingWorkService.shared,
        _gaps = gaps ?? JobDiagnosisGapService.shared,
        _review = review {
    _seen = _steps.planFor(jobId);
    _glances.addListener(notifyListeners);
    _parts.addListener(notifyListeners);
    _steps.addListener(_onSteps);
    QuickReviewService.changes.addListener(_onChecked);
    if (lines case final lines?) {
      lines
        ..onSaved = _rereadLines
        ..addListener(notifyListeners);
      // Lo que ya leyó la lista se puede tocar al tiro.
      if (_glances.of(jobId) case final glance?) {
        lines.adopt(glance.items, since: lines.mark);
      }
    }
    if (_glances.of(jobId) != null) _waitForGroups();
    if (_glances.quoteOf(jobId) case (:final works, :final pending)) {
      _sort(works, pending, since: lines?.mark);
    }
  }

  final String jobId;

  /// Las líneas mientras se cambian. Nulo si aquí sólo se miran.
  final JobLinesEditor? lines;
  final DateTime Function() clock;

  /// Cuánto se espera después de una respuesta: varias seguidas son una lectura.
  final Duration checkPause;

  /// Cuánto esperan las líneas a sus grupos, la primera vez que se abre.
  final Duration patience;
  final JobGlanceService _glances;
  final JobNextStepService _steps;
  final JobPartsService _parts;
  final Future<JobLineApprovals> Function(String jobId) _readApprovals;
  final Future<List<QuickReviewTask>> Function() _readReviews;
  final Future<List<BikePhotoSet>> Function(String bikeId) _readPhotos;
  final Future<JobQuoteWorks> Function(String jobId) _readWorks;
  final BikePendingWorkService _leftovers;
  final JobDiagnosisGapService _gaps;
  final QuickReviewController Function(String jobBikeId)? _review;

  JobLineApprovals _approvals = JobLineApprovals.empty;
  List<QuickReviewTask> _reviews = const [];
  JobQuoteWorks? _works;
  final Map<String, JobQuoteWork> _places = {};
  List<BikePendingWork> _pending = const [];

  /// Lo que se descartó recién.
  final Set<String> _hidden = {};
  final Map<String, QuickReviewController> _checks = {};
  Timer? _checked;

  /// La última lectura del presupuesto: una anterior que llega tarde no vale.
  int _asked = 0;

  /// Falso desde que los grupos llegan, fallan o se demoran.
  bool _isSorting = true;
  Timer? _waited;
  final Map<String, List<BikePhotoSet>> _photos = {};
  JobNextPlan? _seen;

  /// La base ya contestó qué sigue, aunque no siga nada.
  bool _hasSteps = false;
  Future<void>? _reading;
  bool _isGone = false;

  JobNextPlan? get plan => _steps.planFor(jobId);

  /// Nulo mientras no llega el trabajo.
  JobPageReading? get reading => switch (_glances.of(jobId)) {
        final glance? => JobPageReading(
            glance: lines?.over(glance) ?? glance,
            isAhead: lines?.isAhead ?? false,
            now: clock(),
            plan: plan,
            isStepComing: plan == null && !_hasSteps,
            isSorting: _isSorting,
            approvals: _approvals,
            stock: _glances.stockOf(jobId),
            parts: _parts.forJob(jobId),
            reviews: _reviews,
            works: _works,
            places: _places,
            waiting: lines?.waiting ?? const [],
            pending: _pending,
            checks: {
              for (final MapEntry(key: id, value: review) in _checks.entries)
                if (review.data case final data?)
                  id: JobPageCheck(
                    missing: review.missing,
                    total: review.keys.length,
                    hasParts: data.available,
                    problem: review.error,
                  ),
            },
            hidden: _hidden,
            isPutting: lines?.isPutting,
            hasPut: lines?.hasPut,
            cameFrom: lines?.cameFrom,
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

  /// Lo guardado cambia lo demás.
  Future<void> _rereadLines() => _again(_readLines);

  /// Una lectura que venía en camino pudo partir antes de guardar: se pide otra.
  Future<void> _again(Future<void> Function() read) async {
    await _reading;
    if (_isGone) return;
    await (_reading ??= read().whenComplete(() => _reading = null));
  }

  /// Llegaron las líneas: salen con sus grupos o, si se demoran, solas.
  void _waitForGroups() {
    if (!_isSorting) return;
    _waited ??= Timer(patience, () {
      _isSorting = false;
      notifyListeners();
    });
  }

  /// Las líneas y lo que depende de ellas.
  Future<void> _readLines({Future<void> Function()? then}) {
    final mark = lines?.mark;
    final glance = _glances.load(jobId);
    unawaited(_readQuote(after: glance));
    return Future.wait([
      glance.then((_) async {
        if (_glances.of(jobId) case final glance? when mark != null) {
          lines!.adopt(glance.items, since: mark);
          unawaited(lines!.learn());
        }
        if (!_isGone && _glances.of(jobId) != null) _waitForGroups();
        await then?.call();
      }),
      _glances.loadStock(jobId),
      _keep('steps', _steps.loadJobs([jobId]), (_) => _hasSteps = true),
      _parts.loadJob(jobId),
      _keep('approvals', _readApprovals(jobId), (value) => _approvals = value),
    ]);
  }

  /// A qué grupo va cada línea, lo que espera y lo que nadie agregó. Llegan
  /// juntos: la lista se ordena una sola vez, y la primera vez sale ordenada.
  Future<void> _readQuote({Future<void>? after}) async {
    final turn = ++_asked;
    final mark = lines?.mark;
    Future<T?> orNull<T>(String what, Future<T> Function() read) async {
      try {
        return await read();
      } catch (error) {
        debugPrint('[JobPage] $what: $error');
        return null;
      }
    }

    final (works, pending) = await (
      orNull('works', () => _readWorks(jobId)),
      orNull('pending', () => _leftovers.load(jobId: jobId)),
    ).wait;
    await after;
    if (_isGone || turn != _asked) return;
    _sort(works, pending, since: mark);
    if (_works case final works?) {
      _glances.keepQuote(jobId, (works: works, pending: _pending));
    }
    notifyListeners();
  }

  /// Pone cada línea en su grupo, y lo que espera en el suyo. Sin [works] se
  /// queda como estaba.
  void _sort(JobQuoteWorks? works, List<BikePendingWork>? pending,
      {int? since}) {
    _isSorting = false;
    _waited?.cancel();
    if (works != null) {
      _works = works;
      for (final (id, work) in [
        for (final MapEntry(key: id, value: work) in works.lines.entries)
          (id, work),
        for (final one in pending ?? _pending)
          if (works.waiting[one.declinedId] case final work?)
            (one.itemId, work),
      ]) {
        if (_places[id]?.need != work.need) _places[id] = work;
      }
    }
    if (pending != null) {
      _pending = pending;
      if (since != null) {
        lines!.adoptWaiting([
          for (final work in pending)
            if (JobWaitingLine.of(work, jobBikeId: _linkOf(work.bikeId))
                case final one?)
              one,
        ], since: since);
      }
    }
  }

  /// La bici en este trabajo.
  String? _linkOf(String? bikeId) => bikeId == null
      ? null
      : _glances
          .of(jobId)
          ?.bikes
          .where((bike) => bike.bike?.id == bikeId)
          .firstOrNull
          ?.id;

  Future<void> _read() => Future.wait([
        _readLines(then: _loadPhotos),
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

  // ── El diagnóstico ───────────────────────────────────────────────────────

  /// El de una bici, para contestarlo en la página. Se lee la primera vez que se
  /// abre, y se pide mientras se dibuja: parte después.
  QuickReviewController? reviewOf(String jobBikeId) {
    final build = _review;
    if (build == null || _isGone) return null;
    return _checks[jobBikeId] ??= () {
      final review = build(jobBikeId)..addListener(notifyListeners);
      scheduleMicrotask(() {
        if (!_isGone) unawaited(review.load());
      });
      return review;
    }();
  }

  /// Se contestó algo, aquí o en otra pantalla: puede faltar otra cosa. Con el
  /// diagnóstico listo, o si ya arma el presupuesto, cambian también las líneas y
  /// lo que sigue.
  void _onChecked() {
    _checked?.cancel();
    _checked = Timer(checkPause, () {
      final moves = _checks.values.any((review) => switch (review.data) {
            final data? => data.linked || data.available && review.missing == 0,
            null => false,
          });
      unawaited(moves ? _again(_read) : _readQuote());
    });
  }

  /// Con qué se puede resolver algo que hay que elegir.
  Future<List<JobDiagnosisOption>> optionsFor(BikePendingWork work) =>
      _gaps.options(work);

  /// «No hace falta», «Ya no corre»: sale al tiro, se puede deshacer y vuelve si
  /// la base no lo tomó.
  Future<void> dismiss(BikePendingWork work, {JobFoundWork? found}) async {
    final gone = {
      if (found == null)
        work.key
      else
        for (final one in [found, ...?_works?.found])
          if (one.dismissesWith(found)) one.key,
    };
    if (!await _mark(work, gone, dismissed: true)) return;
    final name = gone.length == 1
        ? work.name
        : '${work.name.split(',').first}, adelante y atrás';
    lines?.tell(
      '${work.gap == null ? 'Ya no corre' : 'No hace falta'}: $name',
      undo: () => unawaited(_mark(work, gone, dismissed: false)),
    );
  }

  Future<bool> _mark(BikePendingWork work, Set<String> keys,
      {required bool dismissed}) async {
    void show(bool isHidden) {
      isHidden ? _hidden.addAll(keys) : _hidden.removeAll(keys);
      if (!_isGone) notifyListeners();
    }

    show(dismissed);
    try {
      await _leftovers.dismiss(work, dismissed: dismissed);
    } catch (error) {
      debugPrint('[JobPage] dismiss: $error');
      show(!dismissed);
      if (!_isGone) lines?.tell('No se guardó');
      return false;
    }
    if (!_isGone) unawaited(_readQuote());
    return !_isGone;
  }

  /// Hay algo que la base todavía no tiene.
  bool get isAhead =>
      (lines?.isAhead ?? false) || _checks.values.any((it) => it.saving);

  /// Deja en la base lo que se cambió, y la página al día. Falso si las líneas no
  /// se guardaron. Una respuesta que no se pudo guardar se dice en su lugar y no
  /// detiene el trabajo.
  Future<bool> settle() async {
    await Future.wait([
      for (final review in _checks.values)
        if (review.saving) review.flush(),
    ]);
    return await lines?.settle() ?? true;
  }

  /// La app pasa a segundo plano: lo escrito sale ya.
  void flush() {
    lines?.flush();
    for (final review in _checks.values) {
      if (review.saving) unawaited(review.flush());
    }
  }

  /// Falso si salir ahora perdería una respuesta. Uno que recién se está leyendo
  /// no tiene nada que perder.
  Future<bool> canLeave() async {
    for (final review in [..._checks.values]) {
      if (review.saving && !await review.canLeave()) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _isGone = true;
    _waited?.cancel();
    _checked?.cancel();
    QuickReviewService.changes.removeListener(_onChecked);
    for (final review in _checks.values) {
      review.removeListener(notifyListeners);
      // Lo recién marcado alcanza a salir.
      unawaited(review.canLeave().whenComplete(review.dispose));
    }
    _glances.removeListener(notifyListeners);
    _parts.removeListener(notifyListeners);
    _steps.removeListener(_onSteps);
    lines
      ?..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}
