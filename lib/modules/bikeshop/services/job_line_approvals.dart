import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/shop_time.dart';
import 'chat_review_service.dart' show chatReviewMoney, chatReviewWhen;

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

/// Una fila de la lectura: una línea del trabajo, lo aprobado que se quitó o
/// lo que no aceptó.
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
    this.declinedId,
    this.declinedAt,
    this.note,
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

  final String? declinedId;
  final DateTime? declinedAt;
  final String? note;

  bool get hasApprovedValues =>
      bySnapshot && approvedQuantity != null && approvedUnitPrice != null;

  static JobLineApproval? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final itemId = map['item_id']?.toString() ?? '';
    if (itemId.isEmpty) return null;
    final note = map['note']?.toString().trim();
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
      declinedId: map['declined_id']?.toString(),
      declinedAt:
          DateTime.tryParse(map['declined_at']?.toString() ?? '')?.toUtc(),
      note: note == null || note.isEmpty ? null : note,
    );
  }
}

/// Las líneas de un trabajo frente a su aprobación.
class JobLineApprovals {
  const JobLineApprovals({
    this.lines = const {},
    this.removed = const [],
    this.declined = const [],
  });

  factory JobLineApprovals.fromRows(Iterable<Object?> rows) {
    final lines = <String, JobLineApproval>{};
    final removed = <JobLineApproval>[];
    final declined = <JobLineApproval>[];
    for (final raw in rows) {
      final row = JobLineApproval.fromMap(raw);
      if (row == null) continue;
      switch (row.status) {
        case JobLineApprovalStatus.removed:
          removed.add(row);
        case JobLineApprovalStatus.declined:
          declined.add(row);
        default:
          lines[row.itemId] = row;
      }
    }
    declined.sort((a, b) {
      final at = a.declinedAt, bt = b.declinedAt;
      if (at == null || bt == null) return 0;
      return at.compareTo(bt);
    });
    return JobLineApprovals(
      lines: lines,
      removed: removed,
      declined: declined,
    );
  }

  static const empty = JobLineApprovals();

  final Map<String, JobLineApproval> lines;
  final List<JobLineApproval> removed;
  final List<JobLineApproval> declined;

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

/// `Eje trasero · 1 × $12.000 · lun 07-12, 10:32`, en la hora del taller.
String jobDeclinedLineDetail(JobLineApproval line) {
  final quantity = line.quantity;
  final unitPrice = line.unitPrice;
  return [
    if (quantity != null && unitPrice != null)
      '${_quantityText(quantity)} × ${chatReviewMoney(unitPrice)}'
    else if (line.totalPrice != null)
      chatReviewMoney(line.totalPrice!),
    if (line.declinedAt != null) chatReviewWhen(shopTime(line.declinedAt!)),
  ].join(' · ');
}

String _quantityText(double quantity) => quantity == quantity.roundToDouble()
    ? quantity.toInt().toString()
    : quantity.toString().replaceAll('.', ',');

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

  /// Una sola lectura por trabajo: sus líneas, lo aprobado que se quitó y lo
  /// que no aceptó. Lee por el taller de la sesión.
  Future<JobLineApprovals> forJob(String jobId) async {
    final rows = await _supabase.rpc(
      'mechanic_job_line_approvals_v1',
      params: {'p_job_id': jobId},
    );
    return JobLineApprovals.fromRows(rows is List ? rows : const []);
  }

  /// La línea sale del trabajo y queda como recomendada. [seenVersion] es el
  /// `updated_at` con que el formulario la cargó: si otra persona la cambió,
  /// no se toca. La misma [operationKey] no la saca dos veces.
  Future<void> decline({
    required String itemId,
    required String operationKey,
    String? seenVersion,
    String? note,
  }) async {
    await _supabase.rpc(
      'decline_mechanic_job_line_v1',
      params: {
        'p_item_id': itemId,
        'p_seen_version': seenVersion,
        'p_note': note,
        'p_operation_key': operationKey,
      },
    );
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
      if (error.code == '40001') {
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
