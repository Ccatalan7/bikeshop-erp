import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/wages_sheet.dart';

/// Por qué no se pudo anotar o deshacer el pago de una semana.
enum WagesProblem {
  /// Alguien cambió la semana o un adelanto mientras se miraba.
  changed('La semana cambió · montos al día'),
  alreadyPaid('Ya estaba pagada'),
  inBank('Ya salió en la cartola'),
  forbidden('Falta el permiso de contabilidad'),
  off('Se paga en Nóminas'),
  unknown('No se pudo guardar');

  const WagesProblem(this.label);

  final String label;

  static WagesProblem of(Object error) {
    if (error is! PostgrestException) return unknown;
    return switch (error.message) {
      'wages_changed' || 'wages_day_invalid' => changed,
      'wages_already_paid' => alreadyPaid,
      'wages_in_bank' => inBank,
      'wages_forbidden' => forbidden,
      'wages_off' || 'wages_method_missing' => off,
      _ => unknown,
    };
  }
}

class WagesException implements Exception {
  const WagesException(this.problem);

  final WagesProblem problem;

  @override
  String toString() => problem.label;
}

/// Los sueldos de una semana guardada: a quién se le paga y dejarlo anotado
/// (`wages_*_v1`, 20261231126000). La plata la mueve una persona en su banco o en
/// la caja; por dentro son los comandos de Nóminas.
class WagesSheetService {
  WagesSheetService({SupabaseClient? client}) : _client = client;

  /// Una prueba pone el suyo.
  static WagesSheetService shared = WagesSheetService();

  final SupabaseClient? _client;

  Future<Object?> call(String command, Map<String, Object?> params) =>
      (_client ?? Supabase.instance.client)
          .rpc<Object?>(command, params: params);

  /// Nulo si no se pudo leer: se paga en Nóminas, como siempre.
  Future<WagesSheet?> load(String voucherId) async {
    try {
      return WagesSheet.fromMap(
          await call('wages_sheet_v1', {'p_voucher_id': voucherId}));
    } catch (error) {
      debugPrint('[Wages] sheet not read: $error');
      return null;
    }
  }

  /// [operationKey] es la misma en cada reintento: dos toques, o una respuesta
  /// que se perdió, son un solo pago. [people] lleva a quién y qué día.
  Future<WagesReceipt> note({
    required String operationKey,
    required WagesSheet sheet,
    required Map<WagesPerson, DateTime> people,
  }) async {
    final receipt = WagesReceipt.fromMap(await _guard(() => call(
          'wages_paid_v1',
          {
            'p_operation_key': operationKey,
            'p_voucher_id': sheet.id,
            'p_version': sheet.version,
            'p_people': [
              for (final MapEntry(key: person, value: day) in people.entries)
                {
                  'line': person.line,
                  // Lo que se vio: si ya es otro monto, no se anota nada.
                  'amount': person.toPay,
                  'on': day.toIso8601String().substring(0, 10),
                },
            ],
          },
        )));
    if (receipt == null) throw const WagesException(WagesProblem.unknown);
    return receipt;
  }

  Future<void> undo(String operationKey) =>
      _guard(() => call('wages_unpaid_v1', {'p_operation_key': operationKey}));

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } catch (error) {
      debugPrint('[Wages] $error');
      throw WagesException(WagesProblem.of(error));
    }
  }
}
