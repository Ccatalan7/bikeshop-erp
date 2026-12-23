import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/utils/shop_time.dart';
import '../models/bikeshop_models.dart' show Bike;
import '../models/quick_review_sheet.dart';
import '../models/quote_kind.dart';
import 'bikeshop_service.dart';
import 'job_diagnosis_gaps.dart' show JobDiagnosisOption;
import 'job_intake_service.dart';
import 'job_line_save.dart';
import 'workshop_command_outbox.dart';

class QuickReviewTask {
  const QuickReviewTask({
    required this.jobId,
    required this.jobBikeId,
    required this.bikeName,
    required this.missing,
    required this.total,
    required this.arrivedAt,
    this.reviewerName,
  });

  final String jobId, jobBikeId, bikeName;
  final int missing, total;
  final DateTime arrivedAt;
  final String? reviewerName;

  factory QuickReviewTask.fromJson(Map<String, dynamic> row) {
    final progress = row['progress'] as Map;
    return QuickReviewTask(
      jobId: row['job_id'],
      jobBikeId: row['job_bike_id'],
      bikeName: _bikeName(row),
      reviewerName: row['reviewer_name'],
      missing: progress['missing'],
      total: progress['total'],
      arrivedAt: DateTime.parse(row['arrived_at']),
    );
  }
}

String _bikeName(Map row) {
  final name = (row['bike_name'] as String?)?.trim() ?? '';
  return name.isEmpty ? 'Bicicleta' : name;
}

/// Hace cuántos días llegó, por fecha del taller y no por horas: la bici de
/// ayer en la tarde ya es de ayer a primera hora. «Hoy» y la revisión dicen lo
/// mismo.
int quickReviewDays(DateTime arrivedAt, DateTime now) {
  final from = shopTime(arrivedAt);
  final to = shopTime(now);
  // En UTC para que un cambio de hora no deje un día de 23 horas.
  final days = DateTime.utc(to.year, to.month, to.day)
      .difference(DateTime.utc(from.year, from.month, from.day))
      .inDays;
  return days < 0 ? 0 : days;
}

/// Hoy y Recibir consultan la misma cola. Ninguna pantalla interpreta el pedido.
class QuickReviewService {
  QuickReviewService._();
  static final shared = QuickReviewService._();
  static final changes = ValueNotifier<int>(0);

  Future<List<QuickReviewTask>> today() async {
    final intake = JobIntakeService.shared;
    await intake.load();
    if (!intake.quickReviewEnabled) return const [];
    final owner = _owner();
    final rows = await Supabase.instance.client
        .rpc<List<dynamic>>('quick_review_today_v1');
    if (owner != _owner()) throw const AuthorityScopeChangedException();
    return [for (final row in rows) QuickReviewTask.fromJson(row)];
  }

  Future<List<QuickReviewTask>> pendingForJob(String jobId) async {
    final tasks = (await today())
        .where((task) => task.jobId == jobId && task.missing > 0)
        .toList();
    if (tasks.isNotEmpty) changes.value++;
    return tasks;
  }
}

ErpAuthorityScopeKey _owner() =>
    ErpAuthorityScopeKey.from(
      tenantId: TenantService().currentTenantId,
      userId: Supabase.instance.client.auth.currentUser?.id,
    ) ??
    (throw const AuthorityScopeChangedException());

/// Con qué se resuelve un repuesto que pide la hoja, lo mejor primero, y lo
/// que se sabe de la transmisión cuando la pieza depende de ella.
class ReviewParts {
  const ReviewParts(
      {this.drivetrain, this.asksDrivetrain = false, this.options = const []});

  factory ReviewParts.fromJson(Map<String, dynamic> row) => ReviewParts(
        drivetrain: row['drivetrain'] as String?,
        // Con el cassette nuevo ya se sabe cuántos son, aunque nadie los haya
        // contado: se puede cambiar, no se vuelve a preguntar.
        asksDrivetrain: row['ask'] == 'drivetrain' && row['drivetrain'] == null,
        options: [
          for (final raw in row['options'] ?? const [])
            if (JobDiagnosisOption.fromMap(raw) case final option?) option,
        ],
      );

  /// «3x7»; «8» si sólo lo dice el cassette nuevo.
  final String? drivetrain;
  final bool asksDrivetrain;
  final List<JobDiagnosisOption> options;

  int? get cogs => drivetrain == 'singlespeed'
      ? 1
      : int.tryParse(drivetrain?.split('x').last ?? '');
  String get drivetrainLabel => drivetrain == 'singlespeed'
      ? '1×1'
      : drivetrain!.contains('x')
          ? drivetrain!.replaceAll('x', '×')
          : '$drivetrain atrás';
}

/// El nombre del catálogo sin la marca de que se vende por unidad.
String partName(String name) =>
    name.replaceAll(RegExp(r'\s+c/u\.?$', caseSensitive: false), '').trim();

String stockLeft(int stock) => switch (stock) {
      <= 0 => 'Sin stock',
      1 => 'Queda 1',
      _ => 'Quedan $stock',
    };

/// Uno de los presupuestos que salen de la misma hoja, y cómo va cada línea en
/// él.
class ReviewKind extends QuoteKindTotal {
  ReviewKind(Map<String, dynamic> row)
      : lines = row['lines'] ?? const {},
        super(row['kind'], row['total'], about: row['about'] == true);

  final Map<String, dynamic> lines;
}

/// Lo mismo con más o menos trabajo: ajuste o mantención.
class ReviewWork {
  ReviewWork(Map<String, dynamic> row)
      : id = row['id'],
        name = row['name'],
        price = row['price'];
  final String id, name;
  final num price;
}

/// Una línea de la propuesta, dicha como se dice en el taller: el servicio del
/// catálogo con su lado («Regulación de freno trasero») y lo que se vio debajo.
class ReviewProposalItem {
  ReviewProposalItem(Map<String, dynamic> item, QuickReviewSheet sheet,
      {bool chooses = false})
      : slot = item['slot'],
        key = item['key'] ?? '',
        side = item['side'] ?? 'none',
        part = item['required_part'] is Map,
        search = item['required_part']?['search'],
        productId = item['product_id'],
        name = _said(
            (item['product_name'] is String
                    ? partName(item['product_name'])
                    : null) ??
                item['service_name'] ??
                _pieces[item['key']] ??
                item['required_part']?['name'] ??
                item['reason'] ??
                'Servicio',
            item['side']),
        detail = [
          _seen(item, sheet) ?? item['reason'],
          if (item['product_id'] != null)
            stockLeft((item['stock'] as num?)?.toInt() ?? 0)
          else if (item['labor_required'] == true &&
              !chooses &&
              item['installed'] == null)
            'Repuesto y mano de obra',
          if (item['installed'] != null) fitted,
          if (item['only_if'] == 'skips') 'Sólo si salta con la cadena nueva',
          if (item['asked'] == true) 'Lo pidió',
        ].nonNulls.join(' · '),
        price = item['unit_price'] as num?,
        estimate = item['estimate'] as num?,
        installed = item['installed'] as num? ?? 0,
        group = (item['kinds'] as List?)?.firstOrNull as String?,
        outside = item['out'] == true,
        safety = item['safety'] == true,
        works = [
          for (final work in item['works'] ?? const []) ReviewWork(work),
        ],
        workId = item['service_product_id'];
  final String slot, key, side, name, detail;
  final num? price;

  /// Lo que cuesta el repuesto que se ofrece primero, mientras no se elija.
  final num? estimate;

  /// Cuánto del precio es ponerlo. Lo decide la base: unas pastillas no lo
  /// llevan si en el mismo presupuesto se regula ese freno (20261223160000).
  final num installed;
  static const fitted = 'Con instalación';

  /// Desde qué presupuesto va: `essential`, `recommended` o `complete`.
  final String? group;

  /// Espera: el presupuesto elegido no la lleva.
  final bool outside;

  /// Dejarla para después es seguir andando con algo peligroso.
  final bool safety;
  final List<ReviewWork> works;
  final String? workId;

  /// Lo que falta es un repuesto, no un servicio. [productId] es el elegido.
  final bool part;
  final String? search, productId;

  // Lo marcado, entero y con las mismas palabras de la revisión: la razón de
  // la base nombra un solo síntoma. Lo que se anotó en Diagnóstico y la
  // revisión no ofrece se queda con esa razón.
  static String? _seen(Map<String, dynamic> item, QuickReviewSheet sheet) {
    final part = switch (item['key']) {
      'brake:brakes' => 'brake',
      'wheel:truing' => 'wheel',
      'tire:tires' => 'tire',
      'bearing:hubs' => 'hub',
      'cables:shifting' => 'shift',
      'dirt:cleaning' => 'drive',
      'chain:chain' => 'chain',
      'sprockets:sprockets' => 'gears',
      _ => null,
    };
    if (part == null) return null;
    final side = item['side'];
    final options = quickReviewParts[part]!.options;
    final marks = [
      for (final code in sheet.marks(part, side == 'none' ? '' : side ?? ''))
        // La cámara tiene su propia línea.
        if (code != 'flat') code
    ];
    if (marks.isEmpty) return null;
    return [
      if (part == 'chain') 'Medición',
      if (const {'housing_damaged', 'corroded', 'replace'}
          .contains(item['answer']?['values']?['cable_condition']))
        item['reason'] as String,
      for (final code in marks) options[code]!,
    ].join(' · ');
  }

  // Sin servicio elegido en el catálogo todavía se nombra el trabajo.
  static const _pieces = {
    'brake:brakes': 'Servicio de frenos',
    'wheel:truing': 'Servicio de ruedas',
    'bearing:hubs': 'Mantención de maza',
    'cables:shifting': 'Servicio de cambios',
    'dirt:cleaning': 'Limpieza de transmisión',
    'chain:chain': 'Cambio de cadena',
    'sprockets:sprockets': 'Cambio de piñones',
  };

  static String _said(String name, String? side) {
    final clean = name
        .replaceAll(RegExp(r'\s*\((c/u|por rueda)\)', caseSensitive: false), '')
        .trim();
    if (side != 'front' && side != 'rear') return clean;
    final front = side == 'front';
    for (final (piece, one, where) in [
      (RegExp(r'\bfrenos?\b'), 'freno', front ? 'delantero' : 'trasero'),
      (RegExp(r'\bruedas?\b'), 'rueda', front ? 'delantera' : 'trasera'),
      (RegExp(r'\bmazas?\b'), 'maza', front ? 'delantera' : 'trasera'),
    ]) {
      if (piece.hasMatch(clean)) {
        return clean.replaceFirst(piece, '$one $where');
      }
    }
    return '$clean · ${front ? 'adelante' : 'atrás'}';
  }
}

/// La vista previa es una lectura de la hoja y su propuesta en el mismo
/// instante. Los precios y el corte por envío son siempre del servidor.
class QuickReviewData {
  QuickReviewData(this.row)
      : sheet = QuickReviewSheet(
            row['diagnosis_sheet_data'] ?? const <String, dynamic>{}),
        keys = [
          for (final part in row['progress']?['parts'] ?? const [])
            if (quickReviewParts.containsKey(part['key']))
              part['key'] as String,
        ],
        kinds = [
          for (final kind in row['kinds'] ?? const []) ReviewKind(kind),
        ];
  final Map<String, dynamic> row;
  final QuickReviewSheet sheet;
  final List<String> keys;

  /// Del menor al mayor. Con uno solo no hay nada que elegir.
  final List<ReviewKind> kinds;
  late final items = itemsFor(kind);

  Iterable<Map<String, dynamic>> get _lines => [
        for (final item in row['items'] ?? const [])
          if (item['source'] == 'sheet' && item['slot'] != null) item,
      ];

  /// El presupuesto que se muestra. El guardado puede dar lo mismo que el
  /// siguiente, y entonces es ése.
  String? get kind => shownKind(row['kind']);
  String? shownKind(String? wanted) {
    if (wanted == null || kinds.isEmpty) return null;
    final from = QuoteKindTotal.labels.keys.toList();
    return kinds
        .firstWhere((kind) => from.indexOf(kind.key) >= from.indexOf(wanted),
            orElse: () => kinds.last)
        .key;
  }

  /// La propuesta con ese presupuesto: lo que lleva y, después, lo que espera.
  List<ReviewProposalItem> itemsFor(String? key) {
    final chosen = kinds.where((kind) => kind.key == key).firstOrNull;
    final items = [
      for (final item in _lines)
        ReviewProposalItem({
          ...item,
          if (chosen != null) ...{
            'out': false,
            'installed': null,
            ...?chosen.lines[item['slot']] as Map<String, dynamic>?,
          },
        }, sheet, chooses: row['chooses'] == true),
    ];
    if (chosen == null) return items;
    return [
      for (final group in QuoteKindTotal.labels.keys)
        ...items.where((item) => item.group == group),
    ];
  }

  String get jobId => row['job_id'];
  String get jobNumber => (row['job_number'] as String?)?.trim() ?? '';
  DateTime? get arrivedAt => DateTime.tryParse(row['arrived_at'] ?? '');
  String get jobBikeId => row['job_bike_id'];
  String get bikeName => _bikeName(row);

  /// La bici que se revisa, para mostrarla.
  late final bike = Bike.fromJson({
    'brand': bikeName,
    ...?(row['bike'] as Map<String, dynamic>?),
  });
  String get request => (row['request'] as String?)?.trim() ?? '';
  String get status => row['status'];
  bool get available =>
      keys.isNotEmpty &&
      !const {'off', 'not_found', 'no_review'}.contains(status);
  bool get linked => row['linked'] == true;

  /// El repuesto se elige aquí mismo; si no, queda por cotizar en el trabajo.
  bool get chooses => row['chooses'] == true && writable;
  bool get writable => status == 'draft' || status == 'preview';
  bool removed(String slot) => row['removed']?.contains(slot) == true;
  bool managed(String slot) => row['lines']?[slot] != null;

  /// Otra línea del trabajo ya lo hace: puesta o cambiada a mano, un pack, o
  /// el repuesto que faltaba.
  bool covered(String slot) => row['covered']?.contains(slot) == true;

  /// Si pasar al presupuesto agregaría algo.
  bool get passes =>
      writable &&
      !linked &&
      items.any((item) => item.price != null && !covered(item.slot));
}

abstract interface class QuickReviewStore {
  Future<QuickReviewData> read(String jobBikeId);
  Future<Map<String, dynamic>> save(String key, QuickReviewData seen,
      QuickReviewSheet sheet, DateTime editedAt);

  /// Deja [sheet] en la bandeja del equipo, detrás de [sent], que todavía no
  /// tiene respuesta. No espera a la red.
  Future<void> backUp(String key, QuickReviewData seen,
      {required (QuickReviewSheet, DateTime) sent,
      required QuickReviewSheet sheet});

  /// [choose] elige un repuesto para una línea; con nulo, lo suelta.
  /// [kind] es cuál de los presupuestos se arma.
  Future<QuickReviewData> quote(QuickReviewData seen,
      {String? remove,
      String? restore,
      Map<String, String?>? choose,
      String? kind});
  Future<ReviewParts> parts(QuickReviewData seen, ReviewProposalItem item);

  /// «3x7», anotado en la ficha de la bici por quien la tiene al frente.
  Future<void> sayDrivetrain(QuickReviewData seen, String config);
}

class WorkshopQuickReviewStore implements QuickReviewStore {
  WorkshopQuickReviewStore(this.workshop);
  final BikeshopService workshop;
  ErpAuthorityScopeKey? _scope;
  void _checkOwner() {
    final current = _owner();
    _scope ??= current;
    if (_scope != current) throw const AuthorityScopeChangedException();
  }

  Future<QuickReviewData> _proposal(String id,
      {required bool preview,
      String? remove,
      String? restore,
      Map<String, String?>? choose,
      String? kind}) async {
    _checkOwner();
    final result = await Supabase.instance.client.rpc<Map<String, dynamic>>(
      'quick_review_to_quote_v1',
      params: {
        'p_job_bike_id': id,
        'p_preview': preview,
        if (remove != null) 'p_remove': [remove],
        if (restore != null) 'p_restore': [restore],
        if (choose != null) 'p_choose': choose,
        // Siempre: sin esto es una app que no sabe de tres presupuestos.
        'p_kind': kind,
      },
    );
    _checkOwner();
    return QuickReviewData(result);
  }

  @override
  Future<QuickReviewData> read(String jobBikeId) async {
    await JobIntakeService.shared.load();
    if (!JobIntakeService.shared.quickReviewEnabled) {
      return QuickReviewData({'status': 'off'});
    }
    return _proposal(jobBikeId, preview: true);
  }

  JobBikeToSave _bike(QuickReviewData seen, Map<String, dynamic> row,
          QuickReviewSheet sheet, DateTime editedAt) =>
      JobBikeToSave.diagnosis(
        jobBikeId: seen.jobBikeId,
        bikeId: seen.row['bike_id'],
        seen: row,
        sheet: sheet.json,
        editedAt: editedAt,
      );

  Map<String, dynamic> _params(QuickReviewData seen, JobBikeToSave bike) =>
      jobLineSaveParams(
        jobId: seen.jobId,
        seenLines: null,
        lines: null,
        bikeFacts: const {},
        jobBikes: [bike],
      );

  @override
  Future<void> backUp(String key, QuickReviewData seen,
      {required (QuickReviewSheet, DateTime) sent,
      required QuickReviewSheet sheet}) async {
    _checkOwner();
    final now = DateTime.now().toUtc();
    final row = _bike(seen, seen.row, sent.$1, sent.$2).after(seen.row);
    await workshop.stageJobCommands(PendingWorkshopCommand(
      operationKey: key,
      kind: WorkshopCommandKind.jobLineSave,
      params: {
        ..._params(seen, _bike(seen, row, sheet, now)),
        'p_operation_key': key,
      },
      createdAt: now,
      jobId: seen.jobId,
      label: seen.bikeName,
    ));
    _behind = key;
  }

  /// Lo que se dejó detrás sale apenas responde el anterior, aunque la página
  /// ya se haya cerrado. Si no, lo despacha la bandeja en su vuelta.
  String? _behind;
  Future<void> _sendBehind() async {
    final key = _behind;
    if (key == null) return;
    _behind = null;
    try {
      await workshop.settleJobLineSave(key);
      QuickReviewService.changes.value++;
    } catch (error) {
      debugPrint('Diagnóstico rápido, queda en la bandeja: $error');
    }
  }

  // El mismo comando del formulario, sin enviar las líneas ni la cabecera.
  // Una respuesta perdida se resuelve con la llave original de la bandeja.
  String? _pending;
  @override
  Future<Map<String, dynamic>> save(String key, QuickReviewData seen,
      QuickReviewSheet sheet, DateTime editedAt) async {
    _checkOwner();
    JobLineSaveResult? receipt;
    if (_pending == key) {
      receipt = await workshop.settleJobLineSave(key);
      _checkOwner();
    }
    _pending = key;
    receipt ??= await workshop.saveJobLines(
      operationKey: key,
      label: seen.bikeName,
      params: _params(seen, _bike(seen, seen.row, sheet, editedAt)),
    );
    _checkOwner();
    final row = receipt.jobBikes!.firstWhere((b) => b.id == seen.jobBikeId).row;
    _pending = null;
    unawaited(_sendBehind());
    return row;
  }

  @override
  Future<ReviewParts> parts(
      QuickReviewData seen, ReviewProposalItem item) async {
    _checkOwner();
    final row = await Supabase.instance.client
        .rpc<Map<String, dynamic>>('job_part_options_v1', params: {
      'p_key': item.key,
      'p_search': item.search,
      'p_bike_id': seen.row['bike_id'],
      'p_side': item.side,
      'p_job_id': seen.jobId,
    });
    _checkOwner();
    return ReviewParts.fromJson(row);
  }

  @override
  Future<void> sayDrivetrain(QuickReviewData seen, String config) async {
    _checkOwner();
    await Supabase.instance.client
        .rpc<dynamic>('say_bike_drivetrain_v1', params: {
      'p_operation_key': 'quick-review-drivetrain:${const Uuid().v4()}',
      'p_bike_id': seen.row['bike_id'],
      'p_job_id': seen.jobId,
      'p_config': config,
    });
    _checkOwner();
    workshop.invalidateBikesCache();
  }

  @override
  Future<QuickReviewData> quote(QuickReviewData seen,
      {String? remove,
      String? restore,
      Map<String, String?>? choose,
      String? kind}) async {
    final result = await _proposal(seen.jobBikeId,
        preview: false,
        remove: remove,
        restore: restore,
        choose: choose,
        kind: kind);
    if (result.status == 'draft') {
      await workshop.refreshAfterJobLineWrite(seen.jobId);
    }
    _checkOwner();
    return result;
  }
}
