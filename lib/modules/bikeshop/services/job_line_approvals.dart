import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_review_service.dart' show chatReviewMoney;
import '../../../shared/utils/error_words.dart';

/// Cómo está una línea frente a la aprobación vigente (B3.1 del plan del
/// ciclo del trabajo, `mechanic_job_line_approvals_v1`, 20261207130000).
enum JobLineApprovalStatus {
  /// No hay aprobación vigente: la línea no dice nada.
  none('none'),

  /// Está en la foto de la aprobación, igual.
  approved('approved'),

  /// Está en la foto con otra cantidad, otro precio u otro artículo.
  changed('changed'),

  /// Entró después del sí.
  pending('pending'),

  /// Estaba aprobada y ya no está en el trabajo.
  removed('removed'),

  /// El cliente no la aceptó: salió del trabajo y quedó como recomendada.
  declined('declined');

  const JobLineApprovalStatus(this.code);

  final String code;

  /// Lo que todavía espera el sí del cliente.
  bool get awaitsApproval =>
      this == JobLineApprovalStatus.pending ||
      this == JobLineApprovalStatus.changed;

  static JobLineApprovalStatus fromCode(Object? code) {
    for (final status in values) {
      if (status.code == code) return status;
    }
    return JobLineApprovalStatus.none;
  }
}

/// Una fila de la lectura: una línea del trabajo o lo aprobado que se quitó.
/// Lo que no aceptó se lee con lo pendiente (`bike_pending_work.dart`).
class JobLineApproval {
  const JobLineApproval({
    required this.itemId,
    required this.status,
    required this.productName,
    this.quantity,
    this.unitPrice,
    this.totalPrice,
    this.approvedQuantity,
    this.approvedUnitPrice,
    this.approvedTotalPrice,
    this.approvedProductId,
    this.approvalId,
    this.bySnapshot = false,
  });

  final String itemId;
  final JobLineApprovalStatus status;
  final String productName;
  final double? quantity;
  final double? unitPrice;
  final double? totalPrice;

  /// Lo que dice la foto de la aprobación: sólo en las líneas que están en
  /// ella. Una aprobación rellenada desde el historial no tiene foto, y ahí
  /// el estado sale de la hora ([bySnapshot] falso).
  final double? approvedQuantity;
  final double? approvedUnitPrice;
  final double? approvedTotalPrice;
  final String? approvedProductId;
  final String? approvalId;
  final bool bySnapshot;

  bool get hasApprovedValues =>
      bySnapshot && approvedQuantity != null && approvedUnitPrice != null;

  static JobLineApproval? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final itemId = map['item_id']?.toString() ?? '';
    if (itemId.isEmpty) return null;
    return JobLineApproval(
      itemId: itemId,
      status: JobLineApprovalStatus.fromCode(map['state']),
      productName: map['product_name']?.toString() ?? '',
      quantity: _amount(map['quantity']),
      unitPrice: _amount(map['unit_price']),
      totalPrice: _amount(map['total_price']),
      approvedQuantity: _amount(map['approved_quantity']),
      approvedUnitPrice: _amount(map['approved_unit_price']),
      approvedTotalPrice: _amount(map['approved_total_price']),
      approvedProductId: map['approved_product_id']?.toString(),
      approvalId: map['approval_id']?.toString(),
      bySnapshot: map['basis'] == 'snapshot',
    );
  }
}

/// Las líneas de un trabajo frente a su aprobación.
class JobLineApprovals {
  const JobLineApprovals({
    this.lines = const {},
    this.removed = const [],
  });

  factory JobLineApprovals.fromRows(Iterable<Object?> rows) {
    final lines = <String, JobLineApproval>{};
    final removed = <JobLineApproval>[];
    for (final raw in rows) {
      final row = JobLineApproval.fromMap(raw);
      if (row == null) continue;
      switch (row.status) {
        case JobLineApprovalStatus.removed:
          removed.add(row);
        case JobLineApprovalStatus.declined:
          break;
        default:
          lines[row.itemId] = row;
      }
    }
    return JobLineApprovals(
      lines: lines,
      removed: removed,
    );
  }

  static const empty = JobLineApprovals();

  final Map<String, JobLineApproval> lines;
  final List<JobLineApproval> removed;

  /// El estado de una línea tal como está en la pantalla: si está en la foto,
  /// se compara lo que la persona está escribiendo con lo aprobado, así
  /// «Por aprobar» aparece al cambiar la cantidad y se va al volver atrás.
  /// Una línea que la lectura no conoce todavía (recién agregada, sin
  /// guardar) queda por aprobar si el trabajo ya tiene una aprobación.
  JobLineApprovalStatus statusOf({
    required String itemId,
    required double quantity,
    required double unitPrice,
    required String? productId,
    required bool hasApproval,
  }) {
    if (!hasApproval) return JobLineApprovalStatus.none;
    final line = lines[itemId];
    if (line == null) return JobLineApprovalStatus.pending;
    if (!line.hasApprovedValues) return line.status;
    final same = _same(quantity, line.approvedQuantity!) &&
        _same(unitPrice, line.approvedUnitPrice!) &&
        (productId ?? '') == (line.approvedProductId ?? '');
    return same
        ? JobLineApprovalStatus.approved
        : JobLineApprovalStatus.changed;
  }
}

/// La ficha de una línea por aprobar: `Por aprobar`, y si cambió desde el
/// sí, `Por aprobar · aprobado $16.000`. En un trabajo ya cobrado ([settled])
/// no es una tarea sino un hecho: `Sin aprobar`. Nula si no hay nada que
/// decir.
String? jobLineApprovalChipLabel(
  JobLineApprovalStatus status, {
  JobLineApproval? line,
  bool settled = false,
}) {
  final head = settled ? 'Sin aprobar' : 'Por aprobar';
  switch (status) {
    case JobLineApprovalStatus.pending:
      return head;
    case JobLineApprovalStatus.changed:
      final approved = line?.approvedTotalPrice;
      return approved == null
          ? head
          : '$head · aprobado ${chatReviewMoney(approved)}';
    default:
      return null;
  }
}

bool _same(double a, double b) => (a - b).abs() < 0.005;

double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

/// Lee el estado de las líneas y registra «No aceptó» por los comandos de la
/// base (`decline_mechanic_job_line_v1`,
/// `restore_mechanic_job_declined_line_v1`).
class JobLineApprovalService {
  JobLineApprovalService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Una sola lectura por trabajo: sus líneas y lo aprobado que se quitó. Lee
  /// por el taller de la sesión.
  Future<JobLineApprovals> forJob(String jobId) async {
    final rows = await _supabase.rpc(
      'mechanic_job_line_approvals_v1',
      params: {'p_job_id': jobId},
    );
    return JobLineApprovals.fromRows(rows is List ? rows : const []);
  }

  /// La línea sale del trabajo y queda como recomendada. [seenVersion] es el
  /// `updated_at` con que el formulario la cargó: si otra persona la cambió,
  /// no se toca. La misma [operationKey] no la saca dos veces. Devuelve con qué
  /// se repone ([restore]).
  Future<String?> decline({
    required String itemId,
    required String operationKey,
    String? seenVersion,
    String? note,
  }) async {
    final result = await _supabase.rpc(
      'decline_mechanic_job_line_v1',
      params: {
        'p_item_id': itemId,
        'p_seen_version': seenVersion,
        'p_note': note,
        'p_operation_key': operationKey,
      },
    );
    return result is Map ? result['declined_id']?.toString() : null;
  }

  /// La línea vuelve al trabajo con su mismo id.
  Future<void> restore({
    required String declinedId,
    required String operationKey,
  }) async {
    await _supabase.rpc(
      'restore_mechanic_job_declined_line_v1',
      params: {
        'p_declined_id': declinedId,
        'p_operation_key': operationKey,
      },
    );
  }

  /// El error de la base dicho al equipo.
  static String describeError(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42501') {
        return 'Tu cuenta no puede cambiar las líneas de este trabajo.';
      }
      if (changedMeanwhile(error.code)) {
        return 'Otra persona cambió esta línea. Recarga el trabajo.';
      }
      final message = error.message.trim();
      if (message.isNotEmpty &&
          !message.contains('_') &&
          (error.code == 'P0001' ||
              error.code == 'P0002' ||
              error.code == '22023' ||
              error.code == '23514')) {
        return message;
      }
    }
    return 'No se pudo registrar. Vuelve a intentarlo.';
  }
}
