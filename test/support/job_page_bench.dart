import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_works.dart';
import 'package:vinabike_erp/modules/bikeshop/models/quick_review_sheet.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_pending_work.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_diagnosis_gaps.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_glance_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_stock.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_lines_editor.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_page_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_page_text.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_page_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import 'fake_job_lines_gateway.dart';
import 'job_page_samples.dart';

/// Qué tan pronto hay que hacer algo y por qué, como lo dice la base.
typedef JobNeedRow = ({String need, String? why});

/// La página de un trabajo entera contra una base de mentira. Lo que se lee, lo
/// que se guarda y lo que se contesta pasan por el mismo `JobPageController` de
/// la app: aquí sólo se inventa la base.
class JobPageBench {
  JobPageBench({
    List<MechanicJobItem> lines = const [],
    Map<String, JobNeedRow> needs = const {},
    List<Map<String, Object?>> missing = const [],
    List<Map<String, Object?>> before = const [],
    Map<String, Object?>? plan,
    this.job,
    this.toReview = const [],
    List<String> parts = const ['drive', 'brake', 'wheel', 'chain'],
  })  : base = FakeJobLinesGateway(lines),
        needs = {...needs},
        missing = [...missing],
        before = [...before],
        plan = plan ?? quoting(),
        store = FakeQuickReviewStore(parts);

  /// Un presupuesto que el cliente todavía no contesta.
  static Map<String, Object?> quoting({
    String stage = 'recepcion',
    List<String> steps = const ['send_quote'],
    String status = 'pending',
    Map<String, Object?> facts = const {},
  }) =>
      jobPagePlan(
        stage: stage,
        steps: steps,
        facts: {
          'workflow_kind': 'quotation',
          'quotation_status': status,
          ...facts,
        },
      );

  final FakeJobLinesGateway base;

  /// A qué grupo va cada cosa, por su producto o por su id.
  final Map<String, JobNeedRow> needs;

  /// Lo que falta, como lo contesta `job_quote_kinds_v1`. Con `covers`, los
  /// productos que lo resuelven.
  List<Map<String, Object?>> missing;

  /// Lo que quedó de otras visitas, como lo contesta `bike_pending_work_v1`.
  final List<Map<String, Object?>> before;
  Map<String, Object?> plan;
  final Map<String, Object?>? job;
  List<QuickReviewTask> toReview;
  final FakeQuickReviewStore store;

  /// Con qué se hace cada cosa que hay que elegir, por su clave.
  final options = <String, List<JobDiagnosisOption>>{};
  Object? optionsError;

  /// Lo descartado, con su motivo: `chain:chain Muy gastada`.
  final dismissed = <String>[];
  Object? dismissError;

  /// Cuántas veces se leyó a qué grupo va cada cosa.
  int worksRead = 0;
  Completer<void>? holdWorks;
  Object? worksError;

  /// Lo que la app recuerda de un trabajo que ya se abrió.
  late final glances = JobGlanceService(gateway: _Glances(this));

  /// Cuándo se puso cada línea, para la base: una que vuelve es la última.
  final _made = <String, int>{};
  int _clock = 0;

  /// Lo que se tocó y no es de la página, en orden.
  final touched = <String>[];

  late JobPageController page;
  JobLinesEditor get lines => page.lines!;
  final _view = GlobalKey<JobPageViewState>();
  JobPageViewState get view => _view.currentState!;

  bool _isOpen = false;

  void open() {
    _isOpen = true;
    // Una prueba que falla no le deja su trabajo a la que sigue.
    addTearDown(_shut);
    final steps = JobNextStepService.shared;
    final lines = JobLinesEditor('j-1', base);
    page = JobPageController(
      'j-1',
      glances: glances,
      steps: steps,
      parts: JobPartsService(gateway: const _NoParts()),
      approvals: (_) async => JobLineApprovals.empty,
      reviews: () async => toReview,
      photos: (_) async => const [],
      works: (_) => _works(),
      pending: _Pending(this),
      gaps: _Gaps(this),
      review: (id) => QuickReviewController(id, store),
      lines: lines,
      clock: () => jobPageNow,
    );
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(384, 832),
    bool dark = false,
    double letters = 1,
    bool settles = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    open();
    unawaited(page.load());
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: dark ? Brightness.dark : Brightness.light,
      ),
      home: MediaQuery(
        data:
            MediaQueryData(size: size, textScaler: TextScaler.linear(letters)),
        child: Scaffold(
          body: ListenableBuilder(
            listenable: page,
            builder: (context, _) => switch (page.reading) {
              null => const SizedBox.shrink(),
              final reading => JobPageView(
                  key: _view,
                  reading: reading,
                  lines: page.lines!,
                  status: plan['stage'] == 'para_retirar'
                      ? (name: 'Para retirar', color: const Color(0xFF16A34A))
                      : (name: 'Diagnóstico', color: const Color(0xFF3B82F6)),
                  chat: const SizedBox.square(
                      dimension: 48, child: Icon(Icons.chat_bubble_outline)),
                  history: (_) => const Text('lun 28 · Recibida'),
                  onStatus: (_) => touched.add('estado'),
                  onStep: (option, _) => touched.add(option.step.code),
                  onEdit: () => touched.add('formulario'),
                  loadOptions: page.optionsFor,
                  onDismiss: (work, {found}) =>
                      unawaited(page.dismiss(work, found: found)),
                  reviewOf: page.reviewOf,
                  onCorrect: () => touched.add('corregir'),
                  onSheet: () => touched.add('hoja'),
                  onOpenJob: (id) => touched.add('trabajo $id'),
                  onCustomer: () => touched.add('cliente'),
                  onBike: (bike) => touched.add('bici ${bike.id}'),
                ),
            },
          ),
        ),
      ),
    ));
    if (settles) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  /// Cierra la página: con ella se van sus relojes.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    _shut();
    await tester.pump(const Duration(seconds: 1));
  }

  void _shut() {
    if (!_isOpen) return;
    _isOpen = false;
    page.dispose();
    JobNextStepService.shared.clear();
  }

  // ── La base ──────────────────────────────────────────────────────────────

  JobNeedRow _needOf(MechanicJobItem line) =>
      needs[line.id] ??
      needs[line.serviceProductId ?? line.productId] ??
      (need: 'soon', why: null);

  Iterable<String?> get _there => [
        for (final line in [...base.rows, ...base.declined.values])
          line.serviceProductId ?? line.productId,
      ];

  Future<JobQuoteWorks> _works() async {
    worksRead++;
    await holdWorks?.future;
    if (worksError case final error?) throw error;
    for (final line in base.rows) {
      _made.putIfAbsent(line.id!, () => ++_clock);
    }
    for (final id in base.returned) {
      _made[id] = ++_clock;
    }
    base.returned.clear();
    final there = [
      for (final line in base.rows) (line: line, waits: null),
      for (final MapEntry(key: id, value: line) in base.declined.entries)
        (line: line, waits: id),
    ]..sort((a, b) => (_made[a.line.id] ?? 0).compareTo(_made[b.line.id] ?? 0));
    final rows = [
      for (final (:line, :waits) in there)
        {
          if (waits == null) 'line_id': line.id else 'waits': waits,
          'work': line.productName,
          'amount': line.lineTotal,
          ..._asRow(_needOf(line)),
        },
      for (final row in missing)
        if (!_isCovered(row) && !dismissed.contains(_nameOf(row))) row,
    ];
    int rank(Map row) => row['asked'] == true || row['need'] == 'vital'
        ? 0
        : row['need'] == 'soon'
            ? 1
            : 2;
    final sorted = [
      for (final need in [0, 1, 2]) ...rows.where((row) => rank(row) == need),
    ];
    return JobQuoteWorks.fromMap({
      'works': [
        for (final (index, row) in sorted.indexed) {'n': index + 1, ...row},
      ],
    });
  }

  static Map<String, Object?> _asRow(JobNeedRow need) => {
        if (need.need == 'asked') 'asked': true else 'need': need.need,
        'why': need.why,
      };

  static String _nameOf(Map<String, Object?> row) {
    final gap = row['gap']! as Map;
    return '${gap['key']} ${gap['reason']}';
  }

  bool _isCovered(Map<String, Object?> row) =>
      (row['covers'] as List? ?? const []).any(_there.contains);

  List<BikePendingWork> _pending() => [
        for (final MapEntry(key: id, value: line) in base.declined.entries)
          if (!dismissed.contains(id))
            BikePendingWork.fromMap({
              'declined_id': id,
              'item_id': line.id,
              'job_id': 'j-1',
              'job_number': 'PG-00001',
              'bike_id': line.jobBikeId?.replaceFirst('b-', 'bici-'),
              'same_job': true,
              'basis': 'job',
              'name': jobLineName(line.productName),
              'quantity': line.quantity,
              'unit_price': line.unitPrice,
              'offered_unit_price': line.unitPrice,
              'total': line.lineTotal,
              'reason': _needOf(line).why,
              'left_at': '2026-12-31T14:00:00Z',
              'item': line.toJson(),
            })!,
        for (final raw in before)
          if (BikePendingWork.fromMap(raw) case final work?
              when !dismissed.contains(work.key))
            work,
      ];

  Map<String, Object?> _row() => {
        ...(job ?? jobPageRow(request: 'Cambiar la cadena')),
        'items': [
          for (final line in base.rows)
            {...line.toJson(), 'updated_at': line.version},
        ],
      };

  /// El plan se relee con las líneas: trae lo que suman.
  void _plan() {
    final total = base.rows.fold(0.0, (sum, line) => sum + line.lineTotal);
    JobNextStepService.shared.debugApply(JobNextStepsRead.fromMap({
      'mode': 'on',
      'jobs': [
        {...plan, 'total': total, 'balance': total},
      ],
    })!);
  }
}

class _Glances extends JobGlanceGateway {
  _Glances(this.bench);

  final JobPageBench bench;

  @override
  Future<List<JobGlance>> read(List<String> jobIds) async {
    // La base nunca contesta en el mismo instante.
    await null;
    final read = [JobGlance.fromMap(bench._row())!];
    bench._plan();
    return read;
  }

  @override
  Future<Map<String, JobLineStock>> stock(String jobId) async => const {};

  @override
  Future<JobLastWord?> lastWord(String conversationId) async => null;
}

class _NoParts extends JobPartsGateway {
  const _NoParts();

  @override
  Future<JobPartsRead?> load([List<String>? jobIds]) async =>
      const JobPartsRead(jobs: <JobParts>[]);
}

class _Pending implements BikePendingWorkService {
  _Pending(this.bench);

  final JobPageBench bench;

  @override
  Future<List<BikePendingWork>> load(
          {Iterable<String> bikeIds = const [], String? jobId}) async =>
      bench._pending();

  @override
  Future<void> dismiss(BikePendingWork item, {bool dismissed = true}) async {
    if (bench.dismissError case final error?) throw error;
    final name = switch (item.gap) {
      final gap? when item.jobId == 'j-1' => '${gap.key} ${item.reason}',
      _ => item.key,
    };
    dismissed ? bench.dismissed.add(name) : bench.dismissed.remove(name);
  }
}

class _Gaps extends JobDiagnosisGapService {
  _Gaps(this.bench);

  final JobPageBench bench;

  @override
  Future<List<JobDiagnosisOption>> options(BikePendingWork item) async {
    if (bench.optionsError case final error?) throw error;
    return bench.options[item.gap!.key] ?? const [];
  }
}

/// La hoja de una bici en una base de mentira.
class FakeQuickReviewStore implements QuickReviewStore {
  FakeQuickReviewStore(this.asks);

  /// Qué se pregunta. Vacío: esta bici no tiene diagnóstico por partes.
  final List<String> asks;
  QuickReviewSheet saved = QuickReviewSheet({});
  Object? readError;
  Object? saveError;
  int reads = 0;

  /// Lo que cambia en la base con cada respuesta.
  void Function(QuickReviewSheet sheet)? onSave;

  @override
  Future<QuickReviewData> read(String jobBikeId) async {
    reads++;
    if (readError case final error?) throw error;
    return QuickReviewData({
      'job_id': 'j-1',
      'job_bike_id': jobBikeId,
      'bike_id': 'bici-1',
      'bike_name': 'Oxford Orion',
      'progress': {
        'parts': [
          for (final part in asks) {'key': part},
        ],
      },
      'diagnosis_sheet_data': saved.json,
      'status': asks.isEmpty ? 'no_review' : 'preview',
    });
  }

  @override
  Future<Map<String, dynamic>> save(String key, QuickReviewData seen,
      QuickReviewSheet sheet, DateTime editedAt) async {
    if (saveError case final error?) throw error;
    saved = sheet;
    onSave?.call(sheet);
    return {'diagnosis_sheet_data': sheet.json};
  }

  @override
  Future<void> backUp(String key, QuickReviewData seen,
      {required (QuickReviewSheet, DateTime) sent,
      required QuickReviewSheet sheet}) async {}

  @override
  Future<QuickReviewData> quote(QuickReviewData seen,
          {String? remove,
          String? restore,
          Map<String, String?>? choose,
          String? kind}) =>
      throw UnimplementedError();

  @override
  Future<ReviewParts> parts(QuickReviewData seen, ReviewProposalItem item) =>
      throw UnimplementedError();

  @override
  Future<void> sayDrivetrain(QuickReviewData seen, String config) =>
      throw UnimplementedError();
}

/// Lo que falta, como lo contesta la base.
Map<String, Object?> jobMissing(
  String work, {
  required String key,
  String need = 'soon',
  String? why = 'Muy gastada',
  String? reason,
  double? amount,
  bool isAbout = false,
  String side = 'none',
  String? search,
  double install = 0,
  String? asked,
  Map<String, Object?>? best,
  List<String> covers = const [],
}) =>
    {
      'missing': true,
      'work': work,
      'why': why,
      if (asked != null) 'asked': true,
      'need': need,
      'amount': amount,
      if (isAbout) 'about': true,
      'covers': covers,
      'gap': {
        'key': key,
        'job_bike_id': 'b-1',
        'side': side,
        'quantity': 1,
        'service': best?['service'] ?? false,
        'reason': reason ?? why,
        'search': search,
        'asked': asked,
        if (install > 0) 'install': install,
        if (isAbout) 'about': amount,
        'best': best,
      },
    };

/// La fila de algo, para tocarla.
Finder jobRow(Finder tile) =>
    find.descendant(of: tile, matching: find.byType(JobPageRow));

/// Su casilla o su «+».
Finder jobLead(Finder tile) => find.descendant(
    of: tile, matching: find.byKey(const ValueKey('job-page-lead')));
