import 'package:supabase_flutter/supabase_flutter.dart';

import 'job_line_approvals.dart';

/// El stock de un repuesto del trabajo (B3.4 del plan del ciclo del trabajo,
/// `mechanic_job_line_stock_v1`, 20261207150000 y 20261207151000): cuánto
/// hay, cuánto apartan los otros trabajos que siguen adelante y los pedidos
/// web, y lo que queda para esta línea. Es una lectura: nada queda apartado
/// como candado y nada frena una venta del mesón.
class JobLineStock {
  const JobLineStock({
    required this.itemId,
    required this.quantity,
    required this.onHand,
    required this.otherJobsQuantity,
    required this.otherJobNumbers,
    required this.onlineReserved,
    required this.available,
    this.jobHolds = false,
  });

  final String itemId;
  final double quantity;
  final double onHand;
  final double otherJobsQuantity;
  final List<String> otherJobNumbers;
  final double onlineReserved;

  /// Lo que queda para esta línea: el stock menos lo que apartan los demás.
  final double available;

  /// El trabajo sigue adelante y aparta sus repuestos: un servicio, un
  /// presupuesto en el taller o para retirar, o uno con el sí del cliente.
  /// Un presupuesto pendiente en recepción, rechazado o vencido, no.
  final bool jobHolds;

  bool get enough => available >= quantity;

  static JobLineStock? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final itemId = map['item_id']?.toString() ?? '';
    if (itemId.isEmpty) return null;
    final numbers = map['other_job_numbers'];
    return JobLineStock(
      itemId: itemId,
      quantity: _amount(map['quantity']) ?? 0,
      onHand: _amount(map['on_hand']) ?? 0,
      otherJobsQuantity: _amount(map['other_jobs_quantity']) ?? 0,
      otherJobNumbers: numbers is List
          ? [
              for (final number in numbers)
                if (number != null && number.toString().isNotEmpty)
                  number.toString(),
            ]
          : const [],
      onlineReserved: _amount(map['online_reserved']) ?? 0,
      available: _amount(map['available']) ?? 0,
      jobHolds: map['job_holds'] == true,
    );
  }
}

/// Si la línea aparta su repuesto: la aprobada, o una sin aprobación de por
/// medio (un servicio, o un presupuesto que ya está en el taller sin el sí
/// anotado) en un trabajo que sigue adelante. Una línea por aprobar o
/// cambiada después del sí todavía no aparta.
bool jobLineHoldsStock(JobLineStock stock, JobLineApprovalStatus status) =>
    status == JobLineApprovalStatus.approved ||
    (status == JobLineApprovalStatus.none && stock.jobHolds);

/// Cómo se dice el stock de una línea, y si es un aviso.
typedef JobLineStockLabel = ({String label, bool warning});

/// `Apartado · stock 6` en una línea que aparta su repuesto y tiene stock
/// para ella; un aviso si no alcanza: `Sin stock`, `Stock 1 · también en
/// PG-00744` o `Stock 1 · faltan 2`. Nulo si no hay nada que decir (alcanza
/// y no aparta).
JobLineStockLabel? jobLineStockLabel(
  JobLineStock stock, {
  required bool held,
}) {
  if (stock.onHand <= 0) return (label: 'Sin stock', warning: true);
  final onHand = 'stock ${_count(stock.onHand)}';
  if (stock.enough) {
    return held ? (label: 'Apartado · $onHand', warning: false) : null;
  }
  final others = stock.otherJobNumbers;
  final shared = [
    if (others.isNotEmpty)
      'también en ${others.take(2).join(', ')}'
          '${others.length > 2 ? ' +${others.length - 2}' : ''}',
    if (stock.onlineReserved > 0) 'pedido web',
  ];
  if (shared.isNotEmpty) {
    return (
      label: 'Stock ${_count(stock.onHand)} · ${shared.join(' · ')}',
      warning: true
    );
  }
  final missing = stock.quantity - stock.onHand;
  return (
    label: 'Stock ${_count(stock.onHand)} · '
        '${missing == 1 ? 'falta 1' : 'faltan ${_count(missing)}'}',
    warning: true,
  );
}

String _count(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString().replaceAll('.', ',');

double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

/// Una lectura por trabajo, por el taller de la sesión.
class JobLineStockService {
  JobLineStockService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<Map<String, JobLineStock>> forJob(String jobId) async {
    final rows = await _supabase.rpc(
      'mechanic_job_line_stock_v1',
      params: {'p_job_id': jobId},
    );
    final byItem = <String, JobLineStock>{};
    for (final raw in rows is List ? rows : const []) {
      final stock = JobLineStock.fromMap(raw);
      if (stock != null) byItem[stock.itemId] = stock;
    }
    return byItem;
  }
}
