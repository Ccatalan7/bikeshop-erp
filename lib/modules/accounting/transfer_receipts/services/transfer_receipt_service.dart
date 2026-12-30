import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../shared/services/media_compressor.dart';
import '../../../storage/models/app_stored_file.dart';
import '../../../storage/services/app_file_storage_service.dart';
import '../../models/cash_count_copy.dart' show cashMoney;
import '../models/receipt_option.dart';
import '../models/transfer_receipt.dart';

/// Por qué no se pudo anotar, guardar o deshacer.
enum TransferReceiptProblem {
  off('Ahora no se está anotando'),
  forbidden('Falta el permiso de contabilidad'),

  /// La semana, la cuenta o el pedido cambió, o alguien lo anotó recién: se
  /// vuelve a mirar.
  changed('Cambió recién · revísalo'),
  inBank('Ya salió en la cartola'),
  used('Ya se descontó de un sueldo'),
  lacksAccount('Falta la categoría'),
  unknown('No se pudo guardar');

  const TransferReceiptProblem(this.label);

  final String label;

  static TransferReceiptProblem of(Object error) {
    if (error is! PostgrestException) return unknown;
    return switch (error.message) {
      'transfer_receipt_off' || 'wages_off' || 'supplier_transfer_off' => off,
      'transfer_receipt_forbidden' ||
      'wages_forbidden' ||
      'supplier_transfer_forbidden' =>
        forbidden,
      'transfer_receipt_changed' ||
      'transfer_receipt_not_found' ||
      'wages_changed' ||
      'wages_already_paid' ||
      'wages_day_invalid' ||
      'wages_not_found' ||
      'supplier_transfer_due_gone' ||
      'supplier_transfer_not_found' ||
      'supplier_transfer_not_for_it' =>
        changed,
      'transfer_receipt_in_bank' ||
      'wages_in_bank' ||
      'supplier_transfer_in_bank' =>
        inBank,
      'transfer_receipt_used' || 'supplier_transfer_used' => used,
      'transfer_receipt_account_missing' => lacksAccount,
      _ => unknown,
    };
  }
}

class TransferReceiptException implements Exception {
  const TransferReceiptException(this.problem);

  final TransferReceiptProblem problem;

  @override
  String toString() => problem.label;
}

/// La imagen o el PDF de un comprobante.
typedef ReceiptImage = ({Uint8List bytes, String name, String mimeType});

/// El comprobante de una transferencia ya hecha: leerlo, saber a qué
/// corresponde y dejarlo anotado (`transfer_receipt_*_v1`, 20261231026000). La
/// plata la movió una persona en su banco.
class TransferReceiptService {
  const TransferReceiptService();

  /// Una prueba pone el suyo.
  static TransferReceiptService shared = const TransferReceiptService();

  /// Sube con cada pago anotado o deshecho aquí: «Hoy» se vuelve a leer.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static const readableTypes = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'application/pdf',
  };

  /// Más que esto se achica antes de mandarlo a leer. Un comprobante pesa entre
  /// 60 y 400 KB.
  static const _maxReadBytes = 1500 * 1024;
  static const _maxPdfBytes = 4 * 1024 * 1024;

  SupabaseClient get _supabase => Supabase.instance.client;

  /// Si quien está puede anotar un pago con su comprobante. Sin respuesta, no.
  Future<bool> isOn() async {
    try {
      final open = await _supabase.rpc<Object?>('transfer_receipt_open_v1');
      return open is Map && open['on'] == true;
    } catch (error) {
      debugPrint('[TransferReceipt] open: ${error.runtimeType}');
      return false;
    }
  }

  /// Qué dice. Nulo si no es el comprobante de una transferencia hecha.
  Future<TransferReceiptReading?> read(ReceiptImage image) async {
    var (:bytes, name: _, :mimeType) = image;
    if (mimeType != 'application/pdf' &&
        (bytes.length > _maxReadBytes || !readableTypes.contains(mimeType))) {
      final small =
          await MediaCompressor.compressImage(bytes, maxBytes: _maxReadBytes);
      if (small == null) return null;
      bytes = small;
      mimeType = 'image/jpeg';
    }
    if (bytes.length > _maxPdfBytes) return null;
    final answer = await _supabase.functions.invoke('transfer-receipt-read',
        body: {
          'type': mimeType,
          'data': base64Encode(bytes)
        }).timeout(const Duration(seconds: 40));
    final data = answer.data;
    return TransferReceiptReading.fromMap(data is Map ? data['receipt'] : null);
  }

  Future<TransferReceiptSheet> sheet(TransferReceiptReading reading) async {
    final said = reading.toMap();
    final sheet = TransferReceiptSheet.fromMap(await _guard(
        () => _supabase.rpc<Object?>('transfer_receipt_sheet_v1', params: {
              'p_amount': said['amount'],
              'p_on': said['on'],
              'p_payee': said['payee'],
              'p_reference': said['reference'],
            })));
    if (sheet == null) {
      throw const TransferReceiptException(TransferReceiptProblem.unknown);
    }
    return sheet;
  }

  /// [operationKey] es la misma en cada reintento: dos toques, o una respuesta
  /// que se perdió, son un solo pago.
  Future<NotedReceipt> note({
    required String operationKey,
    required TransferReceiptReading reading,
    required ReceiptOption option,
  }) async {
    final noted = await _receipt(
        () => _supabase.rpc<Object?>('transfer_receipt_note_v1', params: {
              'p_operation_key': operationKey,
              'p_receipt': reading.toMap(),
              'p_pays': option.pays,
            }));
    changes.value++;
    return noted;
  }

  /// Le guarda su imagen. La ven quien la subió y quien lleva la contabilidad:
  /// trae RUT y números de cuenta.
  Future<NotedReceipt> attach(NotedReceipt receipt, ReceiptImage image) async {
    final file = await _guard(() => AppFileStorageService.instance.saveFile(
          bytes: image.bytes,
          fileName: image.name,
          mimeType: image.mimeType,
          context: AppFileContext(
            sourceType: 'transfer_receipt',
            contextType: 'transfer_receipt',
            contextId: receipt.id,
            contextTitle: 'Comprobante · ${receipt.party ?? receipt.payee}',
            contextSubtitle: cashMoney(receipt.amount),
          ),
        ));
    return _receipt(() => _supabase.rpc<Object?>('transfer_receipt_proof_v1',
        params: {'p_receipt_id': receipt.id, 'p_file_id': file.id}));
  }

  /// Con el deshacer de su propio comando. Lo que la cartola ya mostró no se
  /// deshace.
  Future<NotedReceipt> undo(String receiptId) async {
    final undone = await _receipt(() => _supabase.rpc<Object?>(
        'transfer_receipt_undo_v1',
        params: {'p_receipt_id': receiptId}));
    changes.value++;
    return undone;
  }

  Future<NotedReceipt> _receipt(Future<Object?> Function() send) async {
    final receipt = NotedReceipt.fromMap(await _guard(send));
    if (receipt == null) {
      throw const TransferReceiptException(TransferReceiptProblem.unknown);
    }
    return receipt;
  }

  /// Nunca escribe qué decía el comprobante: sólo qué falló.
  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } catch (error) {
      final problem = TransferReceiptProblem.of(error);
      debugPrint(
          '[TransferReceipt] ${error is PostgrestException ? error.message : error.runtimeType}');
      throw TransferReceiptException(problem);
    }
  }
}
