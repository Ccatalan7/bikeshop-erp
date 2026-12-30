import 'package:flutter/foundation.dart';

import 'supplier_due.dart';
import 'supplier_quote.dart';

/// De dónde salió la plata que se le transfirió a un proveedor.
enum SupplierTransferSource {
  bank('bank'),
  cash('cash'),

  /// La puso otra persona: queda como aporte, no sale de la caja ni del banco.
  owner('owner');

  const SupplierTransferSource(this.code);

  final String code;

  static SupplierTransferSource of(Object? code) =>
      values.where((source) => source.code == code).firstOrNull ?? bank;
}

/// Lo transferido a un proveedor antes de tener su compra
/// (`supplier_advances`, 20261231040000).
@immutable
class SupplierAdvance {
  const SupplierAdvance({
    required this.id,
    required this.supplierId,
    required this.amount,
    required this.on,
    this.source = SupplierTransferSource.bank,
    this.ref,
    this.by,
    this.proofFileId,
    this.sentAt,
    this.isVoided = false,
    this.bankOn,
    this.invoice,
    this.isReplay = false,
    this.wasNoted = false,
  });

  final String id;
  final String supplierId;

  /// En pesos.
  final int amount;

  /// El día en que salió la plata.
  final DateTime on;
  final SupplierTransferSource source;

  /// El número de la cotización o del pedido.
  final String? ref;

  /// Quién la anotó.
  final String? by;
  final String? proofFileId;

  /// Cuándo se le mandó el comprobante, si se anotó por la imagen que ya había
  /// salido por su chat (20261231042000).
  final DateTime? sentAt;
  final bool isVoided;

  /// Cuándo la mostró la cartola. Nulo mientras no ha llegado.
  final DateTime? bankOn;

  /// La compra que la usó.
  final SupplierAdvancePurchase? invoice;

  /// Era el mismo envío, repetido.
  final bool isReplay;

  /// Otra persona ya la había anotado: no se anotó de nuevo.
  final bool wasNoted;

  static SupplierAdvance? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final supplierId = _text(raw['supplier_id']);
    final amount = (raw['amount'] as num?)?.round();
    final on = DateTime.tryParse('${raw['on']}');
    if (id == null || supplierId == null || amount == null || on == null) {
      return null;
    }
    final proof = raw['proof'];
    final sent = raw['sent'];
    return SupplierAdvance(
      id: id,
      supplierId: supplierId,
      amount: amount,
      on: on,
      source: SupplierTransferSource.of(raw['source']),
      ref: _text(raw['ref']),
      by: _text(raw['by']),
      proofFileId: proof is Map ? _text(proof['file_id']) : null,
      sentAt: sent is Map ? _instant(sent['at']) : null,
      isVoided: raw['voided'] == true,
      bankOn: DateTime.tryParse('${raw['bank_on']}'),
      invoice: SupplierAdvancePurchase.fromMap(raw['invoice']),
      isReplay: raw['replayed'] == true,
      wasNoted: raw['already'] == true,
    );
  }

  static List<SupplierAdvance> listFrom(Object? raw) => [
        if (raw is List)
          for (final entry in raw)
            if (fromMap(entry) case final advance?) advance,
      ];
}

/// Lo que contesta la base al anotar una: la transferencia, o el pago que ya
/// estaba en una compra. En ese caso no se anotó nada.
@immutable
class SupplierTransferAnswer {
  const SupplierTransferAnswer.noted(SupplierAdvance this.advance)
      : paid = null;
  const SupplierTransferAnswer.alreadyPaid(SupplierPaidPurchase this.paid)
      : advance = null;

  final SupplierAdvance? advance;
  final SupplierPaidPurchase? paid;

  static SupplierTransferAnswer? fromMap(Object? raw) {
    if (raw is! Map) return null;
    if (SupplierPaidPurchase.fromMap(raw['paid']) case final paid?) {
      return SupplierTransferAnswer.alreadyPaid(paid);
    }
    final advance = SupplierAdvance.fromMap(raw);
    return advance == null ? null : SupplierTransferAnswer.noted(advance);
  }
}

/// Un pago de compra por el mismo monto, de esos días.
@immutable
class SupplierPaidPurchase {
  const SupplierPaidPurchase({
    required this.invoiceId,
    required this.on,
    required this.amount,
    this.number,
  });

  final String invoiceId;
  final String? number;
  final DateTime on;
  final int amount;

  static SupplierPaidPurchase? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final on = DateTime.tryParse('${raw['on']}');
    final amount = (raw['amount'] as num?)?.round();
    if (id == null || on == null || amount == null) return null;
    return SupplierPaidPurchase(
      invoiceId: id,
      number: _text(raw['number']),
      on: on,
      amount: amount,
    );
  }
}

/// La compra que se pagó con una transferencia anotada antes.
@immutable
class SupplierAdvancePurchase {
  const SupplierAdvancePurchase({required this.id, this.number});

  final String id;
  final String? number;

  static SupplierAdvancePurchase? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    return id == null
        ? null
        : SupplierAdvancePurchase(id: id, number: _text(raw['number']));
  }
}

/// Todo lo que hay que tener a mano para transferirle a un proveedor
/// (`supplier_transfer_sheet_v1`): qué cobra, qué no viene, qué debe, cómo sale
/// en el banco y en qué va.
@immutable
class SupplierTransferSheet {
  const SupplierTransferSheet({
    required this.key,
    required this.supplierId,
    required this.supplier,
    required this.total,
    this.isOn = true,
    this.isQuote = false,
    this.net,
    this.ref,
    this.at,
    this.askedAt,
    this.chatId,
    this.message,
    this.proof,
    this.lines = const [],
    this.quote,
    this.dues = const [],
    this.bankName,
    this.lastAmount,
    this.lastOn,
    this.account,
    this.bankFunds,
    this.bankFundsAt,
    this.cashFunds,
    this.advance,
  });

  final String key;

  /// Con el interruptor apagado la transferencia no se anota: sólo sale de la
  /// lista.
  final bool isOn;
  final bool isQuote;
  final String supplierId;
  final String supplier;

  /// Lo que pide transferir, con IVA.
  final int total;
  final int? net;
  final String? ref;

  /// Cuándo pidió ese monto, y cuándo se le pidió la compra.
  final DateTime? at;
  final DateTime? askedAt;
  final String? chatId;

  /// Con qué palabras lo pidió.
  final SupplierTransferMessage? message;

  /// La imagen que salió por su chat después de que pidió la plata: puede ser
  /// el comprobante. Ya anotada, la que quedó como comprobante.
  final SupplierTransferProof? proof;
  final List<SupplierTransferLine> lines;

  /// La cotización comparada con lo que se le pidió. Nulo si es un pedido.
  final SupplierQuote? quote;

  /// Lo que quedó debiendo de compras anteriores.
  final List<SupplierDue> dues;

  /// Con qué nombre sale en la cartola, y el último pago que se le hizo.
  final String? bankName;
  final int? lastAmount;
  final DateTime? lastOn;

  /// Los datos de su cuenta como los mandó por el chat.
  final SupplierBankAccount? account;

  /// Lo que queda en el banco: «Disponible» sin la caja (20261231129000). Y de
  /// cuándo es la última cartola.
  final int? bankFunds;
  final DateTime? bankFundsAt;
  final int? cashFunds;

  /// La transferencia, si ya se anotó.
  final SupplierAdvance? advance;

  /// La plata que se puede descontar de este pago.
  List<SupplierDue> get discounts => [
        for (final due in dues)
          if (due.isMoney &&
              !due.isClaimed &&
              !due.isDiscounted &&
              (due.amount ?? 0) > 0)
            due,
      ];

  /// Las piezas que faltaron y todavía no manda.
  List<SupplierDue> get pieces => [
        for (final due in dues)
          if (!due.isMoney) due,
      ];

  static SupplierTransferSheet? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final supplier = raw['supplier'];
    final supplierId = supplier is Map ? _text(supplier['id']) : null;
    final total = (raw['total'] as num?)?.round();
    if (key == null || supplierId == null || total == null) return null;
    final name =
        (supplier is Map ? _text(supplier['name']) : null) ?? 'El proveedor';
    final isQuote = raw['kind'] == 'quote';
    final at = _instant(raw['at']);
    final lines = SupplierTransferLine.listFrom(raw['lines']);
    final bank = raw['bank'];
    final funds = raw['funds'];
    final ref = _text(raw['ref']);
    return SupplierTransferSheet(
      key: key,
      isOn: raw['on'] != false,
      isQuote: isQuote,
      supplierId: supplierId,
      supplier: name,
      total: total,
      net: (raw['net'] as num?)?.round(),
      ref: ref,
      at: at,
      askedAt: _instant(raw['asked_at']),
      chatId: _text(raw['chat']),
      message: SupplierTransferMessage.fromMap(raw['message']),
      proof: SupplierTransferProof.fromMap(raw['proof']),
      lines: lines,
      quote: !isQuote || at == null
          ? null
          : SupplierQuote(
              id: key.split(':').elementAtOrNull(1) ?? key,
              supplierId: supplierId,
              supplier: name,
              at: at,
              total: total,
              ref: ref,
              isDetailed: lines.isNotEmpty,
              asked: (raw['asked'] as num?)?.round() ?? 0,
              orderTotal: (raw['order_total'] as num?)?.round(),
              missing: SupplierQuoteLine.listFrom(raw['missing']),
              less: SupplierQuoteLine.listFrom(raw['less']),
              extra: SupplierQuoteLine.listFrom(raw['extra']),
              raised: SupplierQuoteLine.listFrom(raw['raised']),
            ),
      dues: SupplierDue.listFrom(raw['dues']),
      bankName: bank is Map ? _text(bank['name']) : null,
      lastAmount: bank is Map ? (bank['amount'] as num?)?.round() : null,
      lastOn: bank is Map ? DateTime.tryParse('${bank['on']}') : null,
      account: SupplierBankAccount.fromMap(raw['account']),
      bankFunds: funds is Map ? (funds['bank'] as num?)?.round() : null,
      bankFundsAt:
          funds is Map ? DateTime.tryParse('${funds['bank_at']}') : null,
      cashFunds: funds is Map ? (funds['cash'] as num?)?.round() : null,
      advance: SupplierAdvance.fromMap(raw['advance']),
    );
  }
}

/// Un producto de lo que se paga.
@immutable
class SupplierTransferLine {
  const SupplierTransferLine({
    required this.name,
    this.image,
    this.quantity = 1,
    this.unit,
    this.productId,
  });

  final String name;
  final String? image;
  final int quantity;

  /// El precio neto de cada uno, como lo dice el proveedor.
  final int? unit;
  final String? productId;

  static List<SupplierTransferLine> listFrom(Object? raw) => [
        if (raw is List)
          for (final entry in raw)
            if (entry is Map && _text(entry['name']) != null)
              SupplierTransferLine(
                name: _text(entry['name'])!.replaceAll(RegExp(r'\s+'), ' '),
                image: _text(entry['image']),
                quantity: (entry['quantity'] as num?)?.round() ?? 1,
                unit: (entry['unit'] as num?)?.round(),
                productId: _text(entry['product_id']),
              ),
      ];
}

/// El mensaje en que el proveedor pidió la plata.
@immutable
class SupplierTransferMessage {
  const SupplierTransferMessage({
    required this.id,
    required this.at,
    this.text,
    this.isImage = false,
  });

  final String id;
  final DateTime at;
  final String? text;
  final bool isImage;

  static SupplierTransferMessage? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final at = _instant(raw['at']);
    if (id == null || at == null) return null;
    return SupplierTransferMessage(
      id: id,
      at: at,
      text: _text(raw['text']),
      isImage: raw['image'] == true,
    );
  }
}

/// Una imagen o un archivo que se le mandó al proveedor por su chat.
@immutable
class SupplierTransferProof {
  const SupplierTransferProof({
    required this.id,
    required this.at,
    this.isImage = true,
    this.media = const {},
  });

  final String id;
  final DateTime at;
  final bool isImage;

  /// Dónde está guardado, como lo lleva el mensaje del chat.
  final Map<String, dynamic> media;

  String? get fileName => _text(media['filename']);
  String? get contentType => _text(media['content_type']);
  String get extension =>
      _text(media['extension']) ??
      (fileName?.contains('.') ?? false ? fileName!.split('.').last : '');

  static SupplierTransferProof? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final at = _instant(raw['at']);
    if (id == null || at == null) return null;
    final media = raw['media'];
    return SupplierTransferProof(
      id: id,
      at: at,
      isImage: raw['type'] != 'file',
      media: media is Map ? Map<String, dynamic>.from(media) : const {},
    );
  }
}

/// Lo último que dijo el proveedor de su cuenta, con sus palabras.
@immutable
class SupplierBankAccount {
  const SupplierBankAccount({
    required this.text,
    required this.at,
    this.isChanged = false,
  });

  final String text;
  final DateTime at;

  /// La vez anterior dio otros números: conviene confirmarlos.
  final bool isChanged;

  static SupplierBankAccount? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final text = _text(raw['text']);
    final at = _instant(raw['at']);
    return text == null || at == null
        ? null
        : SupplierBankAccount(
            text: text, at: at, isChanged: raw['changed'] == true);
  }
}

DateTime? _instant(Object? value) => DateTime.tryParse('$value')?.toUtc();

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}
