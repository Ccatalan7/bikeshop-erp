import '../../bank_reconciliation/services/bank_counterparty_identity.dart';
import '../models/receipt_option.dart';
import '../models/transfer_receipt.dart';

/// Qué tan claro está a qué corresponde un comprobante.
enum ReceiptAnswer {
  /// Este mismo comprobante ya se anotó.
  noted,

  /// El pago ya está en el libro, sin su comprobante.
  registered,

  /// Una sola cosa calza: con el nombre y al peso.
  one,

  /// Más de una puede ser, o una que hay que confirmar: la elige una persona.
  choose,

  /// Nada que se deba calza: es un gasto, y falta decir de qué.
  expense,
}

/// A qué corresponde un comprobante. Con [ReceiptAnswer.one] y
/// [ReceiptAnswer.registered], [chosen] es la que calza; con
/// [ReceiptAnswer.choose] no hay ninguna marcada.
class ReceiptMatch {
  const ReceiptMatch({
    required this.answer,
    this.party,
    this.chosen,
    this.options = const [],
    this.others = const [],
  });

  final ReceiptAnswer answer;

  /// A quién, si se reconoció.
  final ReceiptParty? party;
  final ReceiptOption? chosen;

  /// Las que van a la vista, la más cercana primero, y las de «Otra opción».
  final List<ReceiptOption> options;
  final List<ReceiptOption> others;
}

/// Calza un comprobante con lo que se debe, con el criterio del banco: el mismo
/// nombre ([BankCounterpartyIdentity]) y el monto al peso.
///
/// Antes de mirar lo que se debe mira lo que ya está anotado: con dos semanas
/// iguales y una escrita a mano, la única pendiente sería la equivocada.
abstract final class TransferReceiptMatcher {
  /// [party] es la que dijo una persona, cuando el nombre no se reconoce.
  static ReceiptMatch match(
    TransferReceiptReading reading,
    TransferReceiptSheet sheet, {
    ReceiptParty? party,
  }) {
    if (sheet.noted != null) {
      return const ReceiptMatch(answer: ReceiptAnswer.noted);
    }
    final who = party == null ? _who(reading, sheet) : [party];
    bool isParty(ReceiptPartyKind kind, String? id, [String? name]) =>
        who.any((one) => one.isThe(kind, id, name));
    bool named(Iterable<String> names) =>
        party == null &&
        BankCounterpartyIdentity.compare(reading.payee, names).isStrong;
    int away(DateTime day) => day.difference(reading.on).inDays.abs();

    // 1. Lo que ya está en el libro.
    final paid = [
      for (final payment in sheet.registered)
        if (!payment.hasOtherProof &&
            // La cartola lo mostró otro día: es otra transferencia.
            (payment.seenOn == null || away(payment.seenOn!) <= 1) &&
            (named(payment.names) ||
                payment.partyKind != null &&
                    isParty(payment.partyKind!, payment.partyId,
                        payment.names.firstOrNull)))
          payment,
    ];
    final sure = [
      for (final payment in paid)
        if (payment.mayBeSameProof ||
            payment.seenOn != null ||
            payment.on == reading.on)
          payment,
    ]..sort((a, b) => away(a.on).compareTo(away(b.on)));
    // Se anota ese día o después, casi nunca antes; el de la semana pasada, con
    // el mismo monto, queda afuera.
    final maybe = [
      for (final payment in paid)
        if (!sure.contains(payment) &&
            !payment.on.isBefore(reading.on.subtract(const Duration(days: 3))))
          payment,
      // Uno escrito sin decir a quién, ese mismo día.
      for (final payment in sheet.registered)
        if (payment.names.isEmpty &&
            !payment.hasOtherProof &&
            payment.seenOn == null &&
            away(payment.on) <= 1)
          payment,
    ]..sort((a, b) => away(a.on).compareTo(away(b.on)));

    // 2. Lo que se debe, al peso.
    final weeks = [
      for (final week in sheet.weeks)
        if (week.toPay == reading.amount) week,
    ]..sort((a, b) => away(a.closes).compareTo(away(b.closes)));
    final supplies = [
      for (final supply in sheet.supplies)
        if (_supply(supply, reading.amount) case final option?) option,
    ]..sort((a, b) => away(a.supply.on).compareTo(away(b.supply.on)));
    bool isBill(ReceiptBill bill) =>
        bill.payee != null &&
        (named([bill.payee!]) ||
            isParty(ReceiptPartyKind.payee, null, bill.payee) ||
            bill.supplier != null &&
                isParty(ReceiptPartyKind.supplier, bill.supplier));
    final bills = [...sheet.bills]
      ..sort((a, b) => away(a.dueOn).compareTo(away(b.dueOn)));
    final exact = <ReceiptOption>[
      for (final week in weeks)
        if (isParty(ReceiptPartyKind.employee, week.employee))
          WagesOption(week),
      for (final option in supplies)
        if (isParty(ReceiptPartyKind.supplier, option.supply.supplier)) option,
      // La de este mes; la que viene, sólo si ésta ya no se debe.
      if (bills
              .where((bill) => isBill(bill) && bill.amount == reading.amount)
              .firstOrNull
          case final bill?)
        BillOption(bill),
    ];

    // 3. Lo mismo de otra persona: alguien pide que le transfieran a otra
    // cuenta. Nunca solo, siempre a mano.
    final elsewhere = <ReceiptOption>[
      for (final week in weeks)
        if (!isParty(ReceiptPartyKind.employee, week.employee))
          WagesOption(week),
      for (final option in supplies)
        if (!isParty(ReceiptPartyKind.supplier, option.supply.supplier)) option,
      for (final bill in bills)
        if (bill.amount == reading.amount &&
            !isBill(bill) &&
            away(bill.dueOn) <= 25)
          BillOption(bill),
    ];

    final him = who.where((one) => one.kind == ReceiptPartyKind.employee);
    final seller = who
        .where((one) => one.kind == ReceiptPartyKind.supplier && one.sells)
        .firstOrNull;
    final spender = who.where((one) => one.account != null).firstOrNull;
    final first = who.firstOrNull;
    final expense = ExpenseOption(
      party: spender ??
          who.where((one) => one.kind != ReceiptPartyKind.employee).firstOrNull,
      account: spender?.account,
    );

    ReceiptMatch answer(
      ReceiptAnswer answer, {
      ReceiptOption? chosen,
      List<ReceiptOption> options = const [],
    }) {
      final shown = {if (chosen != null) chosen, ...options};
      return ReceiptMatch(
        answer: answer,
        party: first,
        chosen: chosen,
        options: options,
        others: <ReceiptOption>{
          for (final payment in [...sure, ...maybe]) RegisteredOption(payment),
          ...exact,
          for (final one in him) AdvanceOption(one),
          if (seller != null) ...[
            for (final supply in sheet.supplies)
              if (supply.supplier == seller.id) SupplyOption(supply),
            SupplierOption(seller),
          ],
          ...elsewhere,
          expense,
        }.difference(shown).toList(),
      );
    }

    if (sure.isNotEmpty) {
      return answer(ReceiptAnswer.registered,
          chosen: RegisteredOption(sure.first));
    }
    if (exact.length == 1 && maybe.isEmpty && !_isLate(exact.single, reading)) {
      return answer(ReceiptAnswer.one, chosen: exact.single);
    }
    if (exact.isNotEmpty || maybe.isNotEmpty) {
      return answer(ReceiptAnswer.choose, options: [
        for (final payment in maybe) RegisteredOption(payment),
        ...exact,
      ]);
    }

    // 4. Se sabe a quién, y nada que se le deba es de ese monto.
    if (him.isNotEmpty) {
      // Puede ser un anticipo o una semana que nadie ha guardado: marcarlo solo
      // le descontaría plata del sueldo que viene.
      return answer(ReceiptAnswer.choose, options: [
        for (final one in him) AdvanceOption(one),
        const PayrollOption(),
      ]);
    }
    // El arriendo reajustado: la misma persona, un monto parecido.
    final near = [
      for (final bill in bills)
        if (isBill(bill) &&
            reading.amount > bill.amount * .85 &&
            reading.amount < bill.amount * 1.15)
          BillOption(bill),
    ];
    if (near.isNotEmpty) {
      return answer(ReceiptAnswer.choose, options: [near.first]);
    }
    if (seller != null) {
      final asked = [
        for (final supply in sheet.supplies)
          if (supply.supplier == seller.id) SupplyOption(supply),
      ];
      final loose = SupplierOption(seller);
      return asked.isEmpty && seller.account == null
          // Casi siempre se paga antes de ingresar la compra: ella lo encuentra.
          ? answer(ReceiptAnswer.one, chosen: loose)
          : answer(ReceiptAnswer.choose, options: [
              ...asked,
              loose,
              if (seller.account != null) expense,
            ]);
    }
    return expense.account != null
        ? answer(ReceiptAnswer.one, chosen: expense)
        : answer(ReceiptAnswer.expense, chosen: expense);
  }

  /// Una semana que no es la última que terminó. Con la última todavía sin
  /// guardar en Nóminas, la anterior era la única pendiente de ese monto y se
  /// llevaba el pago (agosto de 2026): ésa la confirma una persona.
  static bool _isLate(ReceiptOption option, TransferReceiptReading reading) =>
      option is WagesOption &&
      reading.on.difference(option.week.closes).inDays > 7;

  /// A quién se le transfirió: lo que alguien ya dijo de ese nombre, o quienes
  /// se llaman así.
  static List<ReceiptParty> _who(
    TransferReceiptReading reading,
    TransferReceiptSheet sheet,
  ) {
    final known = sheet.parties
        .where((party) =>
            party.isThe(sheet.knownKind, sheet.knownId, sheet.knownName))
        .firstOrNull;
    if (known != null) return [known];
    return [
      for (final party in sheet.parties)
        if (BankCounterpartyIdentity.compare(reading.payee, party.names)
            .isStrong)
          party,
    ]..sort((a, b) => a.kind.index.compareTo(b.kind.index));
  }

  static SupplyOption? _supply(ReceiptSupply supply, int amount) {
    if ((supply.total - amount).abs() <= 1) return SupplyOption(supply);
    if (supply.owes > 0 && (supply.total - supply.owes - amount).abs() <= 1) {
      return SupplyOption(supply, usesCredit: true);
    }
    return null;
  }
}
