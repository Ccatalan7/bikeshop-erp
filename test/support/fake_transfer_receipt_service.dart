import 'dart:async';

import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/receipt_option.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/transfer_receipt.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_service.dart';

// Un taller inventado: Tomás y Bruno, dos proveedores y el arriendo. Hoy es lunes
// 28 de diciembre de 2026 y la semana del 21 al 27 terminó ayer.

DateTime d(int month, int day) => DateTime.utc(2026, month, day);

const tomas = ReceiptParty(
    kind: ReceiptPartyKind.employee,
    id: 'tomas',
    name: 'Tomás Vera',
    names: ['Tomás Vera']);
const bruno = ReceiptParty(
    kind: ReceiptPartyKind.employee,
    id: 'bruno',
    name: 'Bruno Soto',
    names: ['Bruno Soto']);
const rodados = ReceiptParty(
    kind: ReceiptPartyKind.supplier,
    id: 'rodados',
    name: 'Rodados del Sur',
    names: ['Rodados del Sur', 'Importadora Austral SpA'],
    sells: true);
const claudia = ReceiptParty(
    kind: ReceiptPartyKind.payee,
    name: 'Claudia Rivas',
    names: ['Claudia Rivas'],
    account: ReceiptAccount(id: 'arriendo', name: 'Arriendo del local'));
const ana = ReceiptParty(
    kind: ReceiptPartyKind.payee,
    name: 'Ana Lagos',
    names: ['Ana Lagos'],
    account: ReceiptAccount(id: 'aseo', name: 'Aseo del local'));

ReceiptWeek week(
  ReceiptParty who,
  DateTime from, {
  int due = 118300,
  int advanced = 0,
}) =>
    ReceiptWeek(
      voucher: 'nomina-${from.day}',
      version: 3,
      line: '${who.id}-${from.day}',
      employee: who.id!,
      name: who.name,
      from: from,
      to: from.add(const Duration(days: 6)),
      closes: from.add(const Duration(days: 5)),
      due: due,
      advanced: advanced,
      toPay: due - advanced,
    );

final order = ReceiptSupply(
    key: 'order:48213',
    kind: ReceiptSupplyKind.order,
    supplier: 'rodados',
    ref: '48213',
    total: 164900,
    on: d(12, 24));

ReceiptBill rent(int month, {int amount = 420000}) => ReceiptBill(
    key: 'monthly:arriendo:2026-$month',
    label: 'Arriendo del local',
    month: DateTime.utc(2026, month),
    amount: amount,
    dueOn: DateTime.utc(2026, month, 15),
    account: 'arriendo',
    payee: 'Claudia Rivas',
    lastOn: DateTime.utc(2026, month - 1, 13),
    lastAmount: amount);

TransferReceiptSheet sheetOf({
  List<ReceiptWeek>? weeks,
  List<ReceiptSupply>? supplies,
  List<ReceiptBill>? bills,
  List<RegisteredPayment> registered = const [],
  List<ReceiptParty> parties = const [tomas, bruno, rodados, claudia, ana],
  NotedReceipt? noted,
  ReceiptParty? known,
}) =>
    TransferReceiptSheet(
      today: d(12, 28),
      noted: noted,
      weeks:
          weeks ?? [week(tomas, d(12, 21)), week(bruno, d(12, 21), due: 61250)],
      supplies: supplies ?? [order],
      bills: bills ?? [rent(12)],
      registered: registered,
      parties: parties,
      accounts: const [
        ReceiptAccount(
            id: 'transporte', name: 'Gastos por transporte', uses: 35),
        ReceiptAccount(id: 'oficina', name: 'Suministros de oficina', uses: 24),
        ReceiptAccount(id: 'arriendo', name: 'Arriendo del local', uses: 15),
        ReceiptAccount(id: 'insumos', name: 'Insumos de taller', uses: 12),
        ReceiptAccount(id: 'aseo', name: 'Aseo del local', uses: 6),
        ReceiptAccount(id: 'seguros', name: 'Seguros'),
      ],
      knownKind: known?.kind,
      knownId: known?.id,
      knownName: known?.name,
    );

TransferReceiptReading readingOf(
  String payee,
  int amount, {
  DateTime? on,
  String? time = '12:32',
  String? reference = 'TRX-0001',
  bool? own = true,
}) =>
    TransferReceiptReading(
        amount: amount,
        on: on ?? d(12, 28),
        payee: payee,
        time: time,
        reference: reference,
        own: own);

/// Ese comprobante, ya anotado por otra persona del taller.
NotedReceipt anotado({String? fileId, String? sendToUser}) =>
    NotedReceipt.fromMap({
      'id': 'anotado',
      'amount': 118300,
      'on': '2026-12-28',
      'time': '12:32',
      'payee': 'Tomas Vera Diaz',
      'kind': 'wages',
      'already': true,
      'by': 'Bruno Soto',
      'at': '2026-12-28T15:33:00Z',
      'party': {'kind': 'employee', 'id': 'tomas', 'name': 'Tomás Vera'},
      'detail': {'from': '2026-12-21', 'to': '2026-12-27'},
      'send': {if (sendToUser != null) 'user': sendToUser},
      'file': fileId,
    })!;

class FakeTransferReceiptService extends TransferReceiptService {
  FakeTransferReceiptService({
    this.on = true,
    this.reading,
    TransferReceiptSheet? sheet,
  }) : answer = sheet ?? sheetOf();

  bool on;
  TransferReceiptReading? reading;
  TransferReceiptSheet answer;

  /// Lo que se demora en leer; una prueba lo termina cuando quiere.
  Completer<void>? reads;
  Object? readError;

  /// Lo mismo al buscar a qué corresponde.
  Completer<void>? looking;
  TransferReceiptProblem? lookProblem;
  TransferReceiptProblem? noteProblem;
  TransferReceiptProblem? undoProblem;
  bool imageFails = false;

  /// Su cuenta del equipo, o el chat del proveedor.
  String? sendToUser;
  String? sendToChat;

  final notes = <({String key, ReceiptOption option})>[];
  final attached = <String>[];
  final undone = <String>[];
  int looks = 0;

  @override
  Future<bool> isOn() async => on;

  @override
  Future<TransferReceiptReading?> read(ReceiptImage image) async {
    await reads?.future;
    if (readError case final error?) throw error;
    return reading;
  }

  @override
  Future<TransferReceiptSheet> sheet(TransferReceiptReading reading) async {
    looks++;
    await looking?.future;
    if (lookProblem case final problem?) {
      throw TransferReceiptException(problem);
    }
    return answer;
  }

  @override
  Future<NotedReceipt> note({
    required String operationKey,
    required TransferReceiptReading reading,
    required ReceiptOption option,
  }) async {
    notes.add((key: operationKey, option: option));
    if (noteProblem case final problem?) {
      noteProblem = null;
      throw TransferReceiptException(problem);
    }
    return notedOf(option, reading);
  }

  NotedReceipt notedOf(ReceiptOption option, TransferReceiptReading reading) =>
      NotedReceipt.fromMap({
        'id': 'anotado',
        'amount': reading.amount,
        'on': reading.on.toIso8601String(),
        'payee': reading.payee,
        'kind': option.pays['kind'],
        'at': '2026-12-28T15:33:00Z',
        'party': switch (option) {
          WagesOption(:final week) => {
              'kind': 'employee',
              'id': week.employee,
              'name': week.name
            },
          AdvanceOption(:final party) => {
              'kind': 'employee',
              'id': party.id,
              'name': party.name
            },
          SupplyOption() || SupplierOption() => {
              'kind': 'supplier',
              'id': 'rodados',
              'name': 'Rodados del Sur'
            },
          _ => {'kind': 'payee', 'name': reading.payee},
        },
        'detail': switch (option) {
          WagesOption(:final week) => {
              'from': week.from.toIso8601String(),
              'to': week.to.toIso8601String()
            },
          SupplyOption(:final supply) => {'ref': supply.ref},
          BillOption(:final bill) => {
              'label': bill.label,
              'month': bill.month.toIso8601String()
            },
          ExpenseOption(:final account) => {'label': account?.name},
          _ => const {},
        },
        'send': {
          if (sendToUser != null) 'user': sendToUser,
          if (sendToChat != null) 'chat': sendToChat,
        },
      })!;

  @override
  Future<NotedReceipt> attach(NotedReceipt receipt, ReceiptImage image) async {
    if (imageFails) {
      throw const TransferReceiptException(TransferReceiptProblem.unknown);
    }
    attached.add(receipt.id);
    return NotedReceipt(
      id: receipt.id,
      amount: receipt.amount,
      on: receipt.on,
      time: receipt.time,
      payee: receipt.payee,
      kind: receipt.kind,
      party: receipt.party,
      partyKind: receipt.partyKind,
      from: receipt.from,
      to: receipt.to,
      ref: receipt.ref,
      label: receipt.label,
      month: receipt.month,
      fileId: 'imagen',
      notedAt: receipt.notedAt,
      by: receipt.by,
      bankOn: receipt.bankOn,
      sendToUser: receipt.sendToUser,
      sendToChat: receipt.sendToChat,
      already: receipt.already,
    );
  }

  @override
  Future<NotedReceipt> undo(String receiptId) async {
    if (undoProblem case final problem?) {
      throw TransferReceiptException(problem);
    }
    undone.add(receiptId);
    return notedOf(const ExpenseOption(), reading!);
  }
}
