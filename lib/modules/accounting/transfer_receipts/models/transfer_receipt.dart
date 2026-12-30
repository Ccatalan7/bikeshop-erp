// El comprobante de una transferencia: lo que se leyó de la imagen, lo que la base
// dice que puede ser (`transfer_receipt_sheet_v1`, 20261231026000) y en qué quedó.
// Los días van sin hora y en UTC, como las fechas de una cuenta por pagar.

DateTime? _day(Object? raw) {
  final date = raw is String ? DateTime.tryParse(raw) : null;
  return date == null ? null : DateTime.utc(date.year, date.month, date.day);
}

String _iso(DateTime day) => day.toIso8601String().substring(0, 10);

int _money(Object? raw) => raw is num ? raw.round() : 0;

String? _text(Object? raw) {
  final text = raw is String ? raw.trim() : '';
  return text.isEmpty ? null : text;
}

List<T> _list<T>(Object? raw, T? Function(Map<Object?, Object?> row) read) => [
      for (final row in raw is List ? raw : const [])
        if (row is Map)
          if (read(row) case final value?) value,
    ];

/// Lo que dice el comprobante. Ni el RUT ni las cuentas llegan aquí.
class TransferReceiptReading {
  const TransferReceiptReading({
    required this.amount,
    required this.on,
    required this.payee,
    this.time,
    this.reference,
    this.own,
  });

  final int amount;
  final DateTime on;

  /// «12:32».
  final String? time;

  /// A quién, como lo escribe el banco.
  final String payee;

  /// El número con que el banco identifica la transacción.
  final String? reference;

  /// Si salió de la cuenta del taller. Nulo: el comprobante no lo dice.
  final bool? own;

  static TransferReceiptReading? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final on = _day(raw['on']);
    final payee = _text(raw['payee']);
    final amount = _money(raw['amount']);
    if (on == null || payee == null || amount <= 0) return null;
    return TransferReceiptReading(
      amount: amount,
      on: on,
      payee: payee,
      time: _text(raw['time']),
      reference: _text(raw['reference']),
      own: raw['own'] as bool?,
    );
  }

  Map<String, Object?> toMap() => {
        'amount': amount,
        'on': _iso(on),
        'payee': payee,
        if (time != null) 'time': time,
        if (reference != null) 'reference': reference,
      };
}

enum ReceiptPartyKind { employee, supplier, payee }

ReceiptPartyKind? _partyKind(Object? raw) => switch (raw) {
      'employee' => ReceiptPartyKind.employee,
      'supplier' => ReceiptPartyKind.supplier,
      'payee' => ReceiptPartyKind.payee,
      _ => null,
    };

/// Alguien a quien se le ha pagado, con todos los nombres con que puede salir en
/// el banco.
class ReceiptParty {
  const ReceiptParty({
    required this.kind,
    required this.name,
    this.id,
    this.names = const [],
    this.sells = false,
    this.account,
  });

  final ReceiptPartyKind kind;

  /// Nulo en quien sólo aparece en los gastos.
  final String? id;
  final String name;
  final List<String> names;

  /// Se le han hecho compras.
  final bool sells;

  /// La categoría en que siempre se anota lo que se le paga.
  final ReceiptAccount? account;

  bool isThe(ReceiptPartyKind? kind, String? id, [String? name]) =>
      kind == this.kind &&
      (id != null || this.id != null ? id == this.id : name == this.name);

  static ReceiptParty? _fromMap(Map<Object?, Object?> raw) {
    final kind = _partyKind(raw['kind']);
    final name = _text(raw['name']);
    if (kind == null || name == null) return null;
    return ReceiptParty(
      kind: kind,
      id: _text(raw['id']),
      name: name,
      names: [
        for (final other in raw['names'] as List? ?? const [])
          if (_text(other) case final other?) other,
      ],
      sells: raw['sells'] == true,
      account: ReceiptAccount.fromMap(raw['account']),
    );
  }
}

/// Una categoría de gasto.
class ReceiptAccount {
  const ReceiptAccount({required this.id, required this.name, this.uses = 0});

  final String id;
  final String name;
  final int uses;

  static ReceiptAccount? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    return id == null || name == null
        ? null
        : ReceiptAccount(id: id, name: name, uses: _money(raw['uses']));
  }
}

/// La semana que se le debe a una persona. Ya había terminado cuando se transfirió.
class ReceiptWeek {
  const ReceiptWeek({
    required this.voucher,
    required this.version,
    required this.line,
    required this.employee,
    required this.name,
    required this.from,
    required this.to,
    required this.closes,
    required this.due,
    required this.toPay,
    this.advanced = 0,
  });

  final String voucher;
  final int version;
  final String line;
  final String employee;
  final String name;
  final DateTime from;
  final DateTime to;
  final DateTime closes;

  /// Lo que ganó, lo que ya recibió como anticipo y lo que falta entregarle.
  final int due;
  final int advanced;
  final int toPay;

  static ReceiptWeek? _fromMap(Map<Object?, Object?> raw) {
    final from = _day(raw['from']);
    final to = _day(raw['to']);
    final voucher = _text(raw['voucher']);
    final line = _text(raw['line']);
    final employee = _text(raw['employee']);
    if (from == null ||
        to == null ||
        voucher == null ||
        line == null ||
        employee == null) {
      return null;
    }
    return ReceiptWeek(
      voucher: voucher,
      version: _money(raw['version']),
      line: line,
      employee: employee,
      name: _text(raw['name']) ?? '',
      from: from,
      to: to,
      closes: _day(raw['closes']) ?? to,
      due: _money(raw['due']),
      advanced: _money(raw['advanced']),
      toPay: _money(raw['to_pay']),
    );
  }
}

enum ReceiptSupplyKind { order, quote, purchase }

/// Lo que un proveedor espera: un pedido, lo que cotizó o una compra ingresada.
class ReceiptSupply {
  const ReceiptSupply({
    required this.key,
    required this.kind,
    required this.supplier,
    required this.total,
    required this.on,
    this.ref,
    this.owes = 0,
    this.dues = const [],
  });

  /// `order:<id>`, `quote:<id>` o `purchase:<id>`.
  final String key;
  final ReceiptSupplyKind kind;
  final String supplier;
  final String? ref;
  final int total;
  final DateTime on;

  /// La plata a favor que se le puede descontar, y de qué es.
  final int owes;
  final List<String> dues;

  static ReceiptSupply? _fromMap(Map<Object?, Object?> raw) {
    final key = _text(raw['key']);
    final supplier = _text(raw['supplier']);
    final on = _day(raw['on']);
    final kind = switch (key?.split(':').first) {
      'order' => ReceiptSupplyKind.order,
      'quote' => ReceiptSupplyKind.quote,
      'purchase' => ReceiptSupplyKind.purchase,
      _ => null,
    };
    if (key == null || kind == null || supplier == null || on == null) {
      return null;
    }
    return ReceiptSupply(
      key: key,
      kind: kind,
      supplier: supplier,
      ref: _text(raw['ref']),
      total: _money(raw['total']),
      on: on,
      owes: _money(raw['owes']),
      dues: [
        for (final due in raw['dues'] as List? ?? const [])
          if (_text(due) case final due?) due,
      ],
    );
  }
}

/// La cuenta de un mes: el arriendo, el contador.
class ReceiptBill {
  const ReceiptBill({
    required this.key,
    required this.label,
    required this.month,
    required this.amount,
    required this.dueOn,
    this.account,
    this.supplier,
    this.payee,
    this.lastOn,
    this.lastAmount,
  });

  final String key;
  final String label;
  final DateTime month;
  final int amount;
  final DateTime dueOn;
  final String? account;
  final String? supplier;

  /// A quién se le pagó la última. Nulo en una que alguien anotó sin decirlo.
  final String? payee;
  final DateTime? lastOn;
  final int? lastAmount;

  static ReceiptBill? _fromMap(Map<Object?, Object?> raw) {
    final key = _text(raw['key']);
    final dueOn = _day(raw['due_on']);
    if (key == null || dueOn == null) return null;
    return ReceiptBill(
      key: key,
      label: _text(raw['label']) ?? 'Cuenta del mes',
      month: _day(raw['month']) ?? DateTime.utc(dueOn.year, dueOn.month),
      amount: _money(raw['amount']),
      dueOn: dueOn,
      account: _text(raw['account']),
      supplier: _text(raw['supplier']),
      payee: _text(raw['payee']),
      lastOn: _day(raw['last_on']),
      lastAmount:
          raw['last_amount'] == null ? null : _money(raw['last_amount']),
    );
  }
}

enum RegisteredPaymentKind { wages, advance, supplier, purchase, expense }

/// Un pago igual que ya está en el libro.
class RegisteredPayment {
  const RegisteredPayment({
    required this.targetKind,
    required this.targetId,
    required this.on,
    required this.what,
    this.from,
    this.to,
    this.ref,
    this.label,
    this.partyKind,
    this.partyId,
    this.names = const [],
    this.hasOtherProof = false,
    this.mayBeSameProof = false,
    this.seenOn,
  });

  final String targetKind;
  final String targetId;
  final DateTime on;
  final RegisteredPaymentKind what;
  final DateTime? from;
  final DateTime? to;
  final String? ref;
  final String? label;
  final ReceiptPartyKind? partyKind;
  final String? partyId;
  final List<String> names;

  /// Ya tiene un comprobante con otro número: es otra transferencia.
  final bool hasOtherProof;

  /// Tiene uno, y no se sabe si es otro porque a alguno le falta el número.
  final bool mayBeSameProof;

  /// El día en que la cartola lo mostró.
  final DateTime? seenOn;

  static RegisteredPayment? _fromMap(Map<Object?, Object?> raw) {
    final kind = _text(raw['kind']);
    final id = _text(raw['id']);
    final on = _day(raw['on']);
    if (kind == null || id == null || on == null) return null;
    final party = raw['party'] is Map ? raw['party'] as Map : const {};
    return RegisteredPayment(
      targetKind: kind,
      targetId: id,
      on: on,
      what: RegisteredPaymentKind.values.asNameMap()[raw['what']] ??
          RegisteredPaymentKind.expense,
      from: _day(raw['from']),
      to: _day(raw['to']),
      ref: _text(raw['ref']),
      label: _text(raw['label']),
      partyKind: _partyKind(party['kind']),
      partyId: _text(party['id']),
      names: [
        for (final name in raw['names'] as List? ?? const [])
          if (_text(name) case final name?) name,
      ],
      hasOtherProof: raw['proof'] == 'other',
      mayBeSameProof: raw['proof'] == 'same',
      seenOn: _day(raw['seen']),
    );
  }
}

/// Qué pagó, una vez anotado.
enum NotedReceiptKind { wages, advance, supplier, bill, expense, linked }

/// El comprobante anotado, y con qué.
class NotedReceipt {
  const NotedReceipt({
    required this.id,
    required this.amount,
    required this.on,
    required this.payee,
    required this.kind,
    this.time,
    this.party,
    this.partyKind,
    this.from,
    this.to,
    this.ref,
    this.label,
    this.month,
    this.fileId,
    this.notedAt,
    this.by,
    this.bankOn,
    this.sendToUser,
    this.sendToChat,
    this.already = false,
    this.isUndone = false,
  });

  final String id;
  final int amount;
  final DateTime on;
  final String? time;
  final String payee;
  final NotedReceiptKind kind;

  /// A quién, como lo conoce el taller.
  final String? party;
  final ReceiptPartyKind? partyKind;
  final DateTime? from;
  final DateTime? to;
  final String? ref;
  final String? label;
  final DateTime? month;

  /// La imagen, si ya subió.
  final String? fileId;
  final DateTime? notedAt;
  final String? by;

  /// El día en que la cartola lo mostró: desde ahí no se deshace.
  final DateTime? bankOn;

  /// Por dónde mandárselo: su cuenta del equipo, o el chat del proveedor.
  final String? sendToUser;
  final String? sendToChat;

  /// Ya estaba: lo anotó este mismo comprobante antes, aquí o en otro aparato.
  final bool already;
  final bool isUndone;

  static NotedReceipt? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final on = _day(raw['on']);
    final payee = _text(raw['payee']);
    if (id == null || on == null || payee == null) return null;
    final detail = raw['detail'] is Map ? raw['detail'] as Map : const {};
    final party = raw['party'] is Map ? raw['party'] as Map : const {};
    final send = raw['send'] is Map ? raw['send'] as Map : const {};
    return NotedReceipt(
      id: id,
      amount: _money(raw['amount']),
      on: on,
      time: _text(raw['time']),
      payee: payee,
      kind: NotedReceiptKind.values.asNameMap()[raw['kind']] ??
          NotedReceiptKind.linked,
      party: _text(party['name']),
      partyKind: _partyKind(party['kind']),
      from: _day(detail['from']),
      to: _day(detail['to']),
      ref: _text(detail['ref']),
      label: _text(detail['label']),
      month: _day(detail['month']),
      fileId: _text(raw['file']),
      notedAt:
          raw['at'] is String ? DateTime.tryParse(raw['at'] as String) : null,
      by: _text(raw['by']),
      bankOn: _day(raw['bank_on']),
      sendToUser: _text(send['user']),
      sendToChat: _text(send['chat']),
      already: raw['already'] == true || raw['replayed'] == true,
      isUndone: raw['undone'] == true,
    );
  }
}

/// Lo que la base dice que puede ser.
class TransferReceiptSheet {
  const TransferReceiptSheet({
    required this.today,
    this.noted,
    this.registered = const [],
    this.weeks = const [],
    this.supplies = const [],
    this.bills = const [],
    this.parties = const [],
    this.accounts = const [],
    this.knownKind,
    this.knownId,
    this.knownName,
  });

  final DateTime today;

  /// Este mismo comprobante, ya anotado.
  final NotedReceipt? noted;
  final List<RegisteredPayment> registered;
  final List<ReceiptWeek> weeks;
  final List<ReceiptSupply> supplies;
  final List<ReceiptBill> bills;
  final List<ReceiptParty> parties;

  /// Las categorías de gasto, la más usada primero.
  final List<ReceiptAccount> accounts;

  /// De quién dijo alguien que era este mismo nombre.
  final ReceiptPartyKind? knownKind;
  final String? knownId;
  final String? knownName;

  static TransferReceiptSheet? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final today = _day(raw['today']);
    if (today == null) return null;
    final known = raw['known'] is Map ? raw['known'] as Map : const {};
    return TransferReceiptSheet(
      today: today,
      noted: NotedReceipt.fromMap(raw['noted']),
      registered: _list(raw['registered'], RegisteredPayment._fromMap),
      weeks: _list(raw['weeks'], ReceiptWeek._fromMap),
      supplies: _list(raw['supplies'], ReceiptSupply._fromMap),
      bills: _list(raw['bills'], ReceiptBill._fromMap),
      parties: _list(raw['parties'], ReceiptParty._fromMap),
      accounts: _list(raw['accounts'], ReceiptAccount.fromMap),
      knownKind: _partyKind(known['kind']),
      knownId: _text(known['id']),
      knownName: _text(known['name']),
    );
  }
}
