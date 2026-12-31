import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Una venta que la transferencia puede pagar.
@immutable
class TransferSale {
  const TransferSale({
    required this.id,
    required this.name,
    required this.customer,
    required this.owed,
    this.isDraft = false,
    this.createdAt,
  });

  factory TransferSale.fromJson(Map<String, dynamic> json) => TransferSale(
        id: json['id'] as String,
        name: '${json['label'] ?? json['number'] ?? ''}',
        customer: '${json['customer'] ?? ''}'.trim(),
        owed: _pesos(json['owed']),
        isDraft: json['draft'] == true,
        createdAt: DateTime.tryParse('${json['created_at']}'),
      );

  final String id;

  /// Como la nombra el taller: por su trabajo, y si no tiene, por su número.
  final String name;
  final String customer;

  /// Lo que falta por pagar.
  final int owed;

  /// Anotarle un pago la confirma, como al cobrarla en el mesón.
  final bool isDraft;
  final DateTime? createdAt;
}

enum IncomingTransferState {
  open,
  noted,

  /// No es de una venta.
  left,
}

/// La avisó un banco (`bank_notice_payments`, 20261231420000). Nada queda
/// anotado hasta que una persona lo confirma.
@immutable
class IncomingTransfer {
  const IncomingTransfer({
    required this.id,
    required this.state,
    required this.amount,
    required this.payer,
    required this.receivedAt,
    this.bank,
    this.words,
    this.sale,
    this.isSure = false,
    this.others = const [],
    this.webOrderId,
  });

  factory IncomingTransfer.fromJson(Map<String, dynamic> json) {
    final sale = json['sale'];
    final order = json['order'];
    return IncomingTransfer(
      id: json['id'] as String,
      state: switch (json['show']) {
        'done' => IncomingTransferState.noted,
        'gone' => IncomingTransferState.left,
        _ => IncomingTransferState.open,
      },
      amount: _pesos(json['amount']),
      payer: '${json['payer'] ?? ''}'.trim(),
      bank: json['bank'] as String?,
      receivedAt: DateTime.parse('${json['at']}'),
      words: json['words'] as String?,
      sale: sale is Map ? TransferSale.fromJson(sale.cast()) : null,
      isSure: json['show'] == 'confirm',
      others: [
        for (final other in json['others'] as List? ?? const [])
          TransferSale.fromJson((other as Map).cast()),
      ],
      webOrderId: order is Map ? order['id'] as String? : null,
    );
  }

  final String id;
  final IncomingTransferState state;
  final int amount;
  final String payer;
  final String? bank;
  final DateTime receivedAt;

  /// Por qué no calza con una sola venta, o en qué quedó.
  final String? words;

  /// La que se propone, la que casi calza, o donde quedó anotada.
  final TransferSale? sale;

  /// La única venta de esa persona por ese saldo.
  final bool isSure;
  final List<TransferSale> others;

  /// Un pedido web se confirma en el pedido: ahí el pago libera lo comprado.
  final String? webOrderId;

  List<TransferSale> get sales => [if (sale != null) sale!, ...others];
}

/// Lo que contestó la base, con sus palabras.
typedef TransferAnswer = ({bool done, String words});

class IncomingTransferService {
  const IncomingTransferService();

  SupabaseClient get _client => Supabase.instance.client;

  Future<IncomingTransfer?> read(String id) async {
    final said = await _client
        .rpc<Object?>('bank_notice_read_v1', params: {'p_notice_id': id});
    return said is Map ? IncomingTransfer.fromJson(said.cast()) : null;
  }

  /// Anota el pago en [sale]. Con [isSure] tiene que seguir calzando.
  Future<TransferAnswer> note(
    String id,
    TransferSale sale, {
    required bool isSure,
  }) =>
      _answer(id, isSure ? 'confirm' : 'other_sale', sale.id);

  Future<TransferAnswer> notASale(String id) => _answer(id, 'not_a_sale', null);

  Future<TransferAnswer> _answer(String id, String answer, String? sale) async {
    final said = await _client.rpc<Map<String, dynamic>>(
      'bank_notice_answer_v1',
      params: {
        'p_notice_id': id,
        'p_answer': answer,
        'p_invoice_id': sale,
      },
    );
    return (
      done: const {'noted', 'already', 'closed'}.contains(said['state']),
      words: '${said['words'] ?? ''}',
    );
  }
}

int _pesos(Object? value) => (num.tryParse('$value') ?? 0).round();
