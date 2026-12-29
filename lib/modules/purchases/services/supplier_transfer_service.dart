import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../storage/models/app_stored_file.dart';
import '../../storage/services/app_file_storage_service.dart';
import '../models/supplier_transfer.dart';
import 'supplier_dues_service.dart';

/// Por qué no se pudo anotar o deshacer una transferencia.
enum SupplierTransferProblem {
  /// Apagado en el taller: se saca de la lista, sin anotarla.
  off('Ahora no se está anotando'),
  forbidden('Falta el permiso de contabilidad'),
  inBank('Ya salió en la cartola'),
  used('Ya la usó una compra'),
  dueGone('Cambió lo que nos debe'),
  gone('Ya no está'),
  unknown('No se pudo guardar');

  const SupplierTransferProblem(this.label);

  final String label;

  static SupplierTransferProblem of(Object error) {
    if (error is! PostgrestException) return unknown;
    return switch (error.message) {
      'supplier_transfer_off' => off,
      'supplier_transfer_forbidden' => forbidden,
      'supplier_transfer_in_bank' => inBank,
      'supplier_transfer_used' => used,
      'supplier_transfer_due_gone' => dueGone,
      'supplier_transfer_not_found' => gone,
      _ => unknown,
    };
  }
}

class SupplierTransferException implements Exception {
  const SupplierTransferException(this.problem);

  final SupplierTransferProblem problem;

  @override
  String toString() => problem.label;
}

/// Las transferencias a proveedores que se anotan antes de tener la compra
/// (`supplier_transfer_*_v1`, 20261231040000). La plata la mueve una persona en
/// su banco: esto sólo la deja escrita, con su asiento, para que la cartola y la
/// compra la reconozcan.
class SupplierTransferService {
  SupplierTransferService({
    SupplierTransferGateway? gateway,
    VoidCallback? onChanged,
  })  : _gateway = gateway ?? const SupplierTransferGateway(),
        _onChanged = onChanged ?? _reloadDues;

  static SupplierTransferService shared = SupplierTransferService();

  final SupplierTransferGateway _gateway;

  /// El chat y la compra muestran lo mismo.
  final VoidCallback _onChanged;

  static void _reloadDues() => SupplierDuesService.shared.load();

  /// Nulo si no hay de quién mostrarla.
  Future<SupplierTransferSheet?> sheet(String key) async =>
      SupplierTransferSheet.fromMap(await _guard(() => _gateway.sheet(key)));

  /// [operationKey] es la misma en cada reintento: dos toques, o una respuesta
  /// que se perdió, son la misma transferencia. Con [again], una persona dice que
  /// es otra aunque se parezca a una ya anotada o ya pagada.
  Future<SupplierTransferAnswer> note({
    required String operationKey,
    required String key,
    required int amount,
    required DateTime on,
    required SupplierTransferSource source,
    List<String> dues = const [],
    bool again = false,
  }) async {
    final answer = SupplierTransferAnswer.fromMap(await _guard(
      () => _gateway.note(
        operationKey: operationKey,
        key: key,
        amount: amount,
        on: on,
        source: source,
        dues: dues,
        again: again,
      ),
    ));
    if (answer == null) {
      throw const SupplierTransferException(SupplierTransferProblem.unknown);
    }
    _onChanged();
    return answer;
  }

  Future<SupplierAdvance> attachProof(String advanceId, String fileId) =>
      _write(() => _gateway.attachProof(advanceId, fileId));

  /// No se hizo, o se anotó mal: su asiento se revierte.
  Future<SupplierAdvance> undo(String advanceId) =>
      _write(() => _gateway.undo(advanceId));

  /// La compra que pagó. Sin [invoiceId], la suelta de la que la usó.
  Future<SupplierAdvance> use(String advanceId, {String? invoiceId}) =>
      _write(() => _gateway.use(advanceId, invoiceId));

  Future<String> saveProof({
    required Uint8List bytes,
    required String fileName,
    required String supplierId,
    required String supplier,
  }) =>
      _guard(() => _gateway.saveProof(
            bytes: bytes,
            fileName: fileName,
            supplierId: supplierId,
            supplier: supplier,
          ));

  /// El comprobante ya guardado, para mandárselo.
  Future<({Uint8List bytes, String name})?> proof(String fileId) =>
      _guard(() => _gateway.proof(fileId));

  Future<SupplierAdvance> _write(Future<Object?> Function() send) async {
    final advance = SupplierAdvance.fromMap(await _guard(send));
    if (advance == null) {
      throw const SupplierTransferException(SupplierTransferProblem.unknown);
    }
    _onChanged();
    return advance;
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } catch (error) {
      debugPrint('[SupplierTransfer] $error');
      throw SupplierTransferException(SupplierTransferProblem.of(error));
    }
  }
}

/// El viaje a la base.
class SupplierTransferGateway {
  const SupplierTransferGateway();

  SupabaseClient get _supabase => Supabase.instance.client;

  Future<Object?> sheet(String key) => _supabase
      .rpc<Object?>('supplier_transfer_sheet_v1', params: {'p_key': key});

  Future<Object?> note({
    required String operationKey,
    required String key,
    required int amount,
    required DateTime on,
    required SupplierTransferSource source,
    required List<String> dues,
    required bool again,
  }) =>
      _supabase.rpc<Object?>('supplier_transfer_note_v1', params: {
        'p_operation_key': operationKey,
        'p_key': key,
        'p_amount': amount,
        'p_paid_on': _day(on),
        'p_source': source.code,
        'p_dues': dues,
        if (again) 'p_again': true,
      });

  Future<Object?> attachProof(String advanceId, String fileId) =>
      _supabase.rpc<Object?>('supplier_transfer_proof_v1',
          params: {'p_advance_id': advanceId, 'p_proof_file_id': fileId});

  Future<Object?> undo(String advanceId) =>
      _supabase.rpc<Object?>('supplier_transfer_undo_v1',
          params: {'p_advance_id': advanceId});

  Future<Object?> use(String advanceId, String? invoiceId) =>
      _supabase.rpc<Object?>('supplier_transfer_use_v1',
          params: {'p_advance_id': advanceId, 'p_invoice_id': invoiceId});

  Future<String> saveProof({
    required Uint8List bytes,
    required String fileName,
    required String supplierId,
    required String supplier,
  }) async {
    final file = await AppFileStorageService.instance.saveFile(
      bytes: bytes,
      fileName: fileName,
      context: AppFileContext(
        sourceType: 'supplier_transfer',
        contextType: 'supplier',
        contextId: supplierId,
        contextTitle: supplier,
        contextSubtitle: 'Comprobante de transferencia',
        tags: const ['comprobante'],
      ),
    );
    return file.id;
  }

  Future<({Uint8List bytes, String name})?> proof(String fileId) async {
    final files = AppFileStorageService.instance;
    final file = await files.getFileById(fileId);
    if (file == null) return null;
    return (bytes: await files.downloadFile(file), name: file.fileName);
  }

  static String _day(DateTime day) => '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
