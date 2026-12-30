import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// El aviso del banco anotó esta misma transferencia mientras alguien la
/// cobraba (`bank_notice_payments`, 20261231390000). No falló nada: la venta ya
/// está pagada, una sola vez.
@immutable
class PaymentAlreadyNoted implements Exception {
  const PaymentAlreadyNoted(this.words);

  /// Que ya está anotado y a qué hora avisó el banco, como lo dice la base.
  final String words;

  /// Nulo si la base se negó por otra cosa.
  static PaymentAlreadyNoted? fromRefusal(Object error) =>
      error is PostgrestException && error.hint == 'sale_noted_by_bank_notice'
          ? PaymentAlreadyNoted(error.message)
          : null;

  @override
  String toString() => words;
}
