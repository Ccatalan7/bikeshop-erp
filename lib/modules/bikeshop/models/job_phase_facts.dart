// Lo que pasó en cada paso de un trabajo (`mechanic_job_phase_facts_internal`,
// 20261215100000), con su fecha. Lo que no ocurrió no viene.

/// La factura del trabajo, como la muestra la fase de entrega.
class JobPhaseInvoice {
  const JobPhaseInvoice({
    this.number,
    this.status,
    this.total = 0,
    this.paid = 0,
    this.paidAt,
  });

  final String? number;
  final String? status;
  final double total;
  final double paid;
  final DateTime? paidAt;

  bool get isDraft => status == 'draft' || status == 'borrador';

  static JobPhaseInvoice? fromMap(Object? raw) {
    if (raw is! Map) return null;
    return JobPhaseInvoice(
      number: _text(raw['number']),
      status: _text(raw['status'])?.toLowerCase(),
      total: _amount(raw['total']) ?? 0,
      paid: _amount(raw['paid']) ?? 0,
      paidAt: _time(raw['paid_at']),
    );
  }
}

/// La aprobación vigente, con lo justo para mostrarla y deshacerla.
class JobPhaseApproval {
  const JobPhaseApproval({required this.id, required this.channel, this.at});

  final String id;
  final String channel;
  final DateTime? at;

  static JobPhaseApproval? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    if (id == null) return null;
    return JobPhaseApproval(
      id: id,
      channel: _text(raw['channel']) ?? '',
      at: _time(raw['at']),
    );
  }
}

/// La recepción que el cliente acepta al dejar su bici (20261224020000). La
/// que todavía no tiene documento también está por aceptar; lo que entró antes de
/// encenderla no la trae.
class JobPhaseReception {
  const JobPhaseReception({this.acceptedAt, this.method});

  final DateTime? acceptedAt;

  /// `whatsapp_button`, `quote_button`, `signature` o `signature_link`.
  final String? method;

  bool get isAccepted => acceptedAt != null;

  static JobPhaseReception? fromMap(Object? raw) => raw is! Map
      ? null
      : JobPhaseReception(
          acceptedAt: _time(raw['accepted_at']),
          method: _text(raw['method']),
        );
}

/// Hasta qué día el retiro es sin costo y el bodegaje que lleva
/// (`job_storage_internal`). Es una cifra para quien entrega: nada la cobra.
class JobPhaseStorage {
  const JobPhaseStorage({
    required this.freeUntil,
    this.days = 0,
    this.amount = 0,
  });

  /// `12-01`: el último día sin costo, en el calendario del taller.
  final String freeUntil;
  final int days;
  final double amount;

  bool get charges => amount >= 1;

  static JobPhaseStorage? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final free = RegExp(r'^\d{4}-(\d{2})-(\d{2})')
        .firstMatch(_text(raw['free_until']) ?? '');
    if (free == null) return null;
    return JobPhaseStorage(
      freeUntil: '${free[2]}-${free[1]}',
      days: _amount(raw['days'])?.toInt() ?? 0,
      amount: _amount(raw['amount']) ?? 0,
    );
  }
}

class JobPhaseFacts {
  const JobPhaseFacts({
    this.workflowKind,
    this.intakeKind,
    this.quotationStatus,
    this.coveredWarranty = false,
    this.receivedAt,
    this.diagnosedAt,
    this.queuedAt,
    this.startedAt,
    this.finishedAt,
    this.deliveredAt,
    this.quoteVersion,
    this.approval,
    this.invoice,
    this.reception,
    this.storage,
  });

  static const none = JobPhaseFacts();

  final String? workflowKind;
  final String? intakeKind;
  final String? quotationStatus;
  final bool coveredWarranty;
  final DateTime? receivedAt;
  final DateTime? diagnosedAt;
  final DateTime? queuedAt;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final DateTime? deliveredAt;

  /// La última versión del presupuesto que salió.
  final int? quoteVersion;
  final JobPhaseApproval? approval;
  final JobPhaseInvoice? invoice;
  final JobPhaseReception? reception;
  final JobPhaseStorage? storage;

  bool get isQuotation => workflowKind == 'quotation';

  /// Hay una bici o un componente en el taller.
  bool get isInShop => intakeKind == 'bike' || intakeKind == 'component';

  static JobPhaseFacts fromMap(Object? raw) {
    if (raw is! Map) return none;
    return JobPhaseFacts(
      workflowKind: _text(raw['workflow_kind']),
      intakeKind: _text(raw['intake_kind']),
      quotationStatus: _text(raw['quotation_status']),
      coveredWarranty: raw['covered_warranty'] == true,
      receivedAt: _time(raw['received_at']),
      diagnosedAt: _time(raw['diagnosed_at']),
      queuedAt: _time(raw['queued_at']),
      startedAt: _time(raw['started_at']),
      finishedAt: _time(raw['finished_at']),
      deliveredAt: _time(raw['delivered_at']),
      quoteVersion: int.tryParse(raw['quote_version']?.toString() ?? ''),
      approval: JobPhaseApproval.fromMap(raw['approval']),
      invoice: JobPhaseInvoice.fromMap(raw['invoice']),
      reception: JobPhaseReception.fromMap(raw['reception']),
      storage: JobPhaseStorage.fromMap(raw['storage']),
    );
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

DateTime? _time(Object? value) {
  final text = _text(value);
  return text == null ? null : DateTime.tryParse(text)?.toUtc();
}
