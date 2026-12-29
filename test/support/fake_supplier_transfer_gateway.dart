import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_transfer.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_transfer_service.dart';

/// La base de «Transferir a un proveedor» en una prueba: contesta como
/// `supplier_transfer_*_v1` (20261231040000).
class FakeSupplierTransferGateway extends SupplierTransferGateway {
  FakeSupplierTransferGateway(this.sheetRow);

  Map<String, Object?>? sheetRow;

  /// Con qué código falla el próximo viaje.
  String? failure;

  /// Lo que contesta en vez de anotarla.
  Map<String, Object?>? answer;
  void Function()? onNoted;
  void Function()? onUndone;

  final List<Map<String, Object?>> noted = [];
  final List<String> undone = [];
  final List<String> attached = [];
  final List<String> saved = [];
  int loads = 0;

  Never _fail(String code) => throw PostgrestException(message: code);

  @override
  Future<Object?> sheet(String key) async {
    loads++;
    if (failure case final code?) _fail(code);
    return sheetRow == null ? null : {...sheetRow!, 'key': key};
  }

  @override
  Future<Object?> note({
    required String operationKey,
    required String key,
    required int amount,
    required DateTime on,
    required SupplierTransferSource source,
    required List<String> dues,
    required bool again,
  }) async {
    if (failure case final code?) _fail(code);
    noted.add({
      'operation': operationKey,
      'key': key,
      'amount': amount,
      'on': on,
      'source': source.code,
      'dues': dues,
      'again': again,
    });
    if (answer case final answer? when !again) return answer;
    final row = _row(amount: amount, on: on, source: source.code);
    sheetRow = {...?sheetRow, 'advance': row};
    onNoted?.call();
    return row;
  }

  Map<String, Object?> _row({
    required int amount,
    required DateTime on,
    required String source,
  }) =>
      {
        'id': 'anticipo-${noted.length}',
        'supplier_id': 'norte',
        'amount': amount,
        'on': on.toIso8601String().substring(0, 10),
        'source': source,
        'ref': '400123',
        // Anotada por la imagen que ya había salido.
        if ((sheetRow?['proof'], noted.last['key'])
            case (final Map<String, Object?> proof, final String key)
            when key.endsWith(':note'))
          'sent': {'id': proof['id'], 'at': proof['at']},
      };

  @override
  Future<Object?> attachProof(String advanceId, String fileId) async {
    if (failure case final code?) _fail(code);
    attached.add('$advanceId $fileId');
    final row = {
      ...?(sheetRow?['advance'] as Map<String, Object?>?),
      'proof': {'file_id': fileId},
    };
    sheetRow = {...?sheetRow, 'advance': row};
    return row;
  }

  @override
  Future<Object?> undo(String advanceId) async {
    if (failure case final code?) _fail(code);
    undone.add(advanceId);
    final row = {
      ...?(sheetRow?['advance'] as Map<String, Object?>?),
      'voided': true,
    };
    sheetRow = {...?sheetRow}..remove('advance');
    onUndone?.call();
    return row;
  }

  @override
  Future<String> saveProof({
    required Uint8List bytes,
    required String fileName,
    required String supplierId,
    required String supplier,
  }) async {
    if (failure case final code?) _fail(code);
    saved.add(fileName);
    return 'archivo-${saved.length}';
  }

  @override
  Future<({Uint8List bytes, String name})?> proof(String fileId) async =>
      (bytes: Uint8List(4), name: 'comprobante.pdf');
}

/// Una cotización por pagar, como la entrega la base: no viene todo, y el
/// proveedor debe plata y una pieza.
Map<String, Object?> supplierTransferSheet({
  required DateTime now,
  bool on = true,
}) =>
    {
      'kind': 'quote',
      'on': on,
      'supplier': {'id': 'norte', 'name': 'Distribuidora Norte'},
      'ref': '400123',
      'at': now.subtract(const Duration(minutes: 40)).toIso8601String(),
      'asked_at': now.subtract(const Duration(days: 1)).toIso8601String(),
      'total': 84760,
      'net': 71227,
      'chat': 'chat-norte',
      'message': {
        'id': 'm1',
        'at': now.subtract(const Duration(minutes: 40)).toIso8601String(),
        'text': 'te puedo mandar esto',
      },
      'lines': [
        {'name': 'Cable de freno MTB, 2 m', 'quantity': 100, 'unit': 160},
        {'name': 'Cámara 29, válvula auto', 'quantity': 8, 'unit': 2800},
        {'name': 'Funda de freno, rollo de 50 m', 'quantity': 1, 'unit': 13000},
        {
          'name': 'Volante de un plato, 46 dientes',
          'quantity': 1,
          'unit': 19827
        },
      ],
      'asked': 7,
      'missing': [
        {'name': 'Cámara 27.5, válvula auto', 'quantity': 8},
        {'name': 'Funda de cambio', 'quantity': 1},
      ],
      'less': [
        {'name': 'Cámara 29, válvula auto', 'quantity': 8, 'asked': 12},
      ],
      'raised': [
        {'name': 'Volante de un plato', 'was': 18000, 'now': 19827},
      ],
      'dues': [
        {
          'id': 'deuda',
          'supplier_id': 'norte',
          'supplier': 'Distribuidora Norte',
          'kind': 'money',
          'state': 'open',
          'amount': 6000,
          'reason': 'missing',
          'since': '2026-10-14T15:00:00Z',
          'invoice': {'id': 'c1', 'number': '9001'},
        },
        {
          'id': 'pieza',
          'supplier_id': 'norte',
          'supplier': 'Distribuidora Norte',
          'kind': 'goods',
          'state': 'open',
          'item': 'Biela izquierda',
          'quantity': 1,
          'reason': 'missing',
          'since': '2026-11-27T15:00:00Z',
        },
      ],
      'bank': {'name': 'DIST NORTE', 'amount': 150000, 'on': '2026-11-25'},
      'funds': {'bank': 340000, 'cash': 120000},
    };
