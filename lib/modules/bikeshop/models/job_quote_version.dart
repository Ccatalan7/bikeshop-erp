/// Las versiones del presupuesto que le llegaron al cliente
/// (`mechanic_job_quote_versions_v1`, 20261215040000): cada envío que salió,
/// lo que cambió entre una y otra, y lo que cambió desde la última.
library;

enum JobQuoteLineChangeKind { added, removed, changed }

class JobQuoteLineChange {
  const JobQuoteLineChange({
    required this.kind,
    required this.name,
    required this.amount,
    this.beforeQuantity,
    this.afterQuantity,
  });

  final JobQuoteLineChangeKind kind;
  final String name;

  /// Cuánto cambió el total por esta línea (negativo si bajó o salió).
  final int amount;
  final double? beforeQuantity;
  final double? afterQuantity;

  static JobQuoteLineChange? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final kind = switch (raw['kind']) {
      'added' => JobQuoteLineChangeKind.added,
      'removed' => JobQuoteLineChangeKind.removed,
      'changed' => JobQuoteLineChangeKind.changed,
      _ => null,
    };
    final name = (raw['name'] as Object?)?.toString().trim() ?? '';
    if (kind == null || name.isEmpty) return null;
    return JobQuoteLineChange(
      kind: kind,
      name: name,
      amount: _int(raw['amount']),
      beforeQuantity: _double(raw['before_quantity']),
      afterQuantity: _double(raw['after_quantity']),
    );
  }
}

/// Lo que cambió entre dos versiones, o desde la última hasta hoy.
class JobQuoteChanges {
  const JobQuoteChanges({
    required this.lines,
    required this.discount,
    required this.amount,
  });

  final List<JobQuoteLineChange> lines;

  /// Cuánto cambió el descuento.
  final int discount;

  /// Cuánto cambió el total.
  final int amount;

  bool get onlyAmount => lines.isEmpty && discount == 0;

  static JobQuoteChanges? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final lines = <JobQuoteLineChange>[
      for (final line in (raw['lines'] as List?) ?? const [])
        if (JobQuoteLineChange.fromMap(line) case final change?) change,
    ];
    return JobQuoteChanges(
      lines: lines,
      discount: _int(raw['discount']),
      amount: _int(raw['amount']),
    );
  }
}

class JobQuoteVersion {
  const JobQuoteVersion({
    required this.id,
    required this.version,
    required this.total,
    required this.firstSentAt,
    required this.lastSentAt,
    required this.sends,
    required this.fromHistory,
    required this.hasLines,
    required this.approved,
    this.changes,
  });

  final String id;
  final int version;
  final int total;
  final DateTime firstSentAt;
  final DateTime lastSentAt;
  final int sends;

  /// Rehecha desde los mensajes de antes del 2026-12-15: se sabe el monto y
  /// la hora, no las líneas.
  final bool fromHistory;
  final bool hasLines;

  /// El sí del cliente apunta a esta versión.
  final bool approved;

  /// Lo que cambió frente a la versión anterior; nula en la primera.
  final JobQuoteChanges? changes;

  static JobQuoteVersion? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString();
    final version = _int(raw['version']);
    final first = DateTime.tryParse(raw['first_sent_at']?.toString() ?? '');
    final last = DateTime.tryParse(raw['last_sent_at']?.toString() ?? '');
    if (id == null || id.isEmpty || version < 1 || first == null) return null;
    return JobQuoteVersion(
      id: id,
      version: version,
      total: _int(raw['total']),
      firstSentAt: first.toLocal(),
      lastSentAt: (last ?? first).toLocal(),
      sends: _int(raw['sends']).clamp(1, 1 << 30),
      fromHistory: raw['source'] == 'historia',
      hasLines: raw['has_lines'] == true,
      approved: raw['approved'] == true,
      changes: JobQuoteChanges.fromMap(raw['changes']),
    );
  }
}

/// Lo que cambió desde la última versión enviada hasta lo que hay hoy.
class JobQuotePending {
  const JobQuotePending({required this.total, required this.changes});

  final int total;
  final JobQuoteChanges changes;

  static JobQuotePending? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final changes = JobQuoteChanges.fromMap(raw['changes']);
    if (changes == null) return null;
    return JobQuotePending(total: _int(raw['total']), changes: changes);
  }
}

class JobQuoteHistory {
  const JobQuoteHistory({
    required this.jobId,
    required this.versions,
    this.pending,
  });

  final String jobId;

  /// De la más nueva a la primera.
  final List<JobQuoteVersion> versions;
  final JobQuotePending? pending;

  JobQuoteVersion? get latest => versions.isEmpty ? null : versions.first;

  bool get sent => versions.isNotEmpty;

  static JobQuoteHistory? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final jobId = raw['job_id']?.toString();
    if (jobId == null || jobId.isEmpty) return null;
    final versions = <JobQuoteVersion>[
      for (final entry in (raw['versions'] as List?) ?? const [])
        if (JobQuoteVersion.fromMap(entry) case final version?) version,
    ]..sort((a, b) => b.version.compareTo(a.version));
    return JobQuoteHistory(
      jobId: jobId,
      versions: versions,
      pending: JobQuotePending.fromMap(raw['pending']),
    );
  }
}

int _int(Object? value) => switch (value) {
      int v => v,
      num v => v.round(),
      String v => (num.tryParse(v) ?? 0).round(),
      _ => 0,
    };

double? _double(Object? value) => switch (value) {
      num v => v.toDouble(),
      String v => double.tryParse(v),
      _ => null,
    };
