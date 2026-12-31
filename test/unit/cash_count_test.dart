import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_count.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_count_copy.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_count_controller.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/network/operation_identity.dart';

import '../support/fake_cash_count_service.dart';
import '../support/pinned_clock.dart';

/// Jueves 17 de diciembre de 2026, 18:50 en el taller.
DateTime _closing() => DateTime.utc(2026, 12, 17, 21, 50);

void main() {
  pinShopNow();
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RecordIdentities.resetForTest();
    FormDrafts.store = SharedPreferencesFormDraftStore();
    FormDrafts.currentUserId = () => 'persona-prueba';
  });
  tearDown(() => FormDrafts.currentUserId = () => null);

  CashCountController open(
    FakeCashCountService service, {
    DateTime Function() clock = _closing,
  }) {
    final controller = CashCountController(service: service, clock: clock);
    addTearDown(controller.dispose);
    return controller;
  }

  group('contar', () {
    test('suma los billetes y no muestra nada hasta terminar', () async {
      final controller = open(FakeCashCountService());
      await controller.load();
      expect(controller.canFinish, isFalse);
      controller
        ..setPieces(20000, 3)
        ..setPieces(500, 2)
        ..setPieces(10, 4);
      expect(controller.counted, 61040);
      expect(controller.isExplaining, isFalse);
      controller.setPieces(500, -3);
      expect(controller.piecesOf(500), 0);
      expect(controller.counted, 60040);
    });

    test('una caja vacía se dice escribiendo el total', () async {
      final controller = open(FakeCashCountService());
      await controller.load();
      controller.isTotalOnly = true;
      expect(controller.canFinish, isFalse);
      controller.setTotal(0);
      expect(controller.canFinish, isTrue);
      controller.finish();
      expect(controller.isExplaining, isTrue);
      expect(controller.difference, -90000);
    });
  });

  group('explicar', () {
    Future<CashCountController> counted(int total) async {
      final controller = open(FakeCashCountService());
      await controller.load();
      controller
        ..isTotalOnly = true
        ..setTotal(total)
        ..finish();
      return controller;
    }

    test('si falta, ofrece lo que salió y nadie anotó', () async {
      final controller = await counted(60100);
      expect(controller.state, CashState.short);
      expect(controller.hints.map((hint) => hint.kind),
          [CashHintKind.freight, CashHintKind.saleTransferred]);
      controller.toggleHint(controller.hints.first);
      expect(controller.difference, -18000);
      controller.toggleHint(controller.hints.last);
      expect(controller.difference, 0);
      expect(controller.state, CashState.even);
      // Las pistas siguen a la vista: otro toque las saca.
      controller.toggleHint(controller.hints.last);
      expect(controller.difference, -18000);
    });

    test('si sobra, ofrece lo que pudo entrar', () async {
      final controller = await counted(105000);
      expect(controller.state, CashState.over);
      expect(controller.hints.map((hint) => hint.kind), [CashHintKind.owes]);
      // Cobrar se hace en la venta: no es algo que se anote con el conteo.
      expect(controller.itemOf(controller.hints.single), isNull);
      expect(controller.correctable.map((payment) => payment.id), ['cobro-3']);
    });

    test('si cuadra, no ofrece anotar lo que la descuadraría', () async {
      final controller = await counted(90040);
      expect(controller.state, CashState.even);
      expect(controller.hints, isEmpty);
    });

    test('un cobro corregido no se ofrece otra vez', () async {
      final controller = await counted(60100);
      expect(controller.correctable.map((payment) => payment.id),
          ['cobro-1', 'cobro-2']);
      controller.toggleHint(controller.hints.last);
      expect(controller.correctable.map((payment) => payment.id), ['cobro-2']);
    });

    test('el cobro que explica justo lo que falta va primero', () async {
      final controller = await counted(70050);
      expect(controller.correctable.map((payment) => payment.id),
          ['cobro-2', 'cobro-1']);
    });

    test('si lo anotado da vuelta la diferencia, se busca al otro lado',
        () async {
      final controller = await counted(70000);
      controller.add(const CashItem(
        key: 'purchase:1',
        kind: CashItemKind.purchase,
        amount: -35000,
        title: 'Monto mal escrito',
      ));
      expect(controller.state, CashState.over);
      // Lo del lado que salió al contar sigue a la vista, y se suma lo otro.
      expect(controller.hints.map((hint) => hint.kind), [
        CashHintKind.freight,
        CashHintKind.saleTransferred,
        CashHintKind.owes,
      ]);
      expect(controller.correctable.map((payment) => payment.id), ['cobro-3']);
    });
  });

  group('guardar', () {
    test('manda lo contado con lo que se explicó, de una vez', () async {
      final service = FakeCashCountService();
      final controller = open(service);
      await controller.load();
      controller
        ..setPieces(20000, 3)
        ..setPieces(100, 1)
        ..finish();
      for (final hint in controller.hints.toList()) {
        controller.toggleHint(hint);
      }
      controller
        ..add(const CashItem(
          key: 'purchase:1',
          kind: CashItemKind.purchase,
          amount: -2500,
          title: 'Paños',
          category: CashPurchaseCategory.cleaning,
        ))
        ..add(const CashItem(
          key: 'wage:1',
          kind: CashItemKind.wage,
          amount: -5000,
          title: 'Ana Muestra',
          employeeId: 'persona-2',
        ))
        ..add(const CashItem(
          key: 'deposit:1',
          kind: CashItemKind.deposit,
          amount: -10000,
          title: 'Para depositar',
          detail: 'Bruno',
        ))
        ..note = '  Se pagó con sencillo ';
      final count = await controller.save();
      expect(count.difference, 17500);
      final sent = service.sent.single;
      expect(sent['counted'], 60100);
      expect(sent['pieces'], {20000: 3, 100: 1});
      expect(sent['note'], 'Se pagó con sencillo');
      expect(sent['items'], [
        {
          'kind': 'freight',
          'title': 'Flete de Mayorista Prueba',
          'freight_order': '990001',
        },
        {
          'kind': 'sale_method',
          'title': 'Camila Prueba',
          'payment_id': 'cobro-1',
          'method_id': 'medio-transfer',
        },
        {
          'kind': 'purchase',
          'title': 'Paños',
          'amount': 2500,
          'what': 'Paños',
          'category': 'cleaning',
        },
        {
          'kind': 'wage',
          'title': 'Ana Muestra',
          'amount': 5000,
          'employee_id': 'persona-2',
        },
        {
          'kind': 'deposit',
          'title': 'Para depositar',
          'amount': 10000,
          'what': 'Bruno',
        },
      ]);
    });

    test('un segundo intento lleva la misma identidad', () async {
      final service = FakeCashCountService()..failures.add(Exception('corte'));
      final controller = open(service);
      await controller.load();
      controller
        ..setPieces(20000, 4)
        ..finish();
      await expectLater(controller.save(), throwsException);
      expect(controller.isSaving, isFalse);
      expect(controller.counted, 80000, reason: 'lo contado sigue ahí');
      await controller.save();
      expect(service.sent, hasLength(2));
      expect(service.sent.first['key'], service.sent.last['key']);
      // Guardado: el próximo conteo es otro.
      controller.setPieces(20000, 5);
      await controller.save();
      expect(service.sent.last['key'], isNot(service.sent.first['key']));
    });

    test('si el primer envío había llegado con otra cifra, lo corrige',
        () async {
      final service = FakeCashCountService()
        ..failures.add(const PostgrestException(
            message: 'cash_count_key_reused', code: '23505'));
      final controller = open(service);
      await controller.load();
      controller
        ..setPieces(20000, 3)
        ..finish()
        ..toggleHint(controller.hints.first)
        ..add(const CashItem(
          key: 'purchase:1',
          kind: CashItemKind.purchase,
          amount: -2500,
          title: 'Paños',
        ));
      // Lo que alcanzó a llegar llevaba el flete y no los paños.
      service.contextRaw = cashContextRaw(
        replaces: 'ya-llego',
        hints: const [],
        last: {
          'id': 'ya-llego',
          'at': '2026-12-17T21:45:00Z',
          'counted': 59000,
          'expected': 78100,
          'difference': -19100,
          'source': 'count',
          'items': [
            {
              'kind': 'freight',
              'title': 'Flete de Mayorista Prueba',
              'ok': true
            },
          ],
        },
      );
      await controller.save();
      expect(service.sent, hasLength(2));
      expect(service.sent.last['replaces'], 'ya-llego');
      expect(service.sent.last['key'], isNot(service.sent.first['key']));
      expect([
        for (final item in service.sent.last['items']! as List) item['title']
      ], [
        'Paños'
      ], reason: 'el flete ya está anotado');
    });

    test('si la respuesta es la de un envío anterior, lo agregado no se pierde',
        () async {
      final service = FakeCashCountService();
      final controller = open(service);
      await controller.load();
      controller
        ..setPieces(20000, 3)
        ..finish()
        ..add(const CashItem(
          key: 'purchase:1',
          kind: CashItemKind.purchase,
          amount: -2500,
          title: 'Paños',
        ));
      service.answer = {
        'id': 'ya-llego',
        'at': '2026-12-17T21:45:00Z',
        'counted': 60000,
        'expected': 90000,
        'difference': -30000,
        'source': 'count',
        'replayed': true,
      };
      service.contextRaw = cashContextRaw(
        replaces: 'ya-llego',
        last: {
          'id': 'ya-llego',
          'at': '2026-12-17T21:45:00Z',
          'counted': 60000,
          'expected': 90000,
          'difference': -30000,
          'source': 'count',
        },
      );
      await controller.save();
      expect(service.sent, hasLength(2));
      expect(service.sent.last['replaces'], 'ya-llego');
      expect([
        for (final item in service.sent.last['items']! as List) item['title']
      ], [
        'Paños'
      ]);
    });
  });

  group('borrador', () {
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 450));

    test('lo contado sobrevive a cerrar la página', () async {
      final service = FakeCashCountService();
      final first = CashCountController(service: service, clock: _closing);
      await first.load();
      first
        ..setPieces(10000, 5)
        ..finish()
        ..toggleHint(first.hints.first)
        ..note = 'Falta revisar';
      first.dispose();
      await settle();

      final second = open(service);
      await second.load();
      expect(second.piecesOf(10000), 5);
      expect(second.isExplaining, isTrue);
      expect(second.hasItem('freight:990001'), isTrue);
      expect(second.note, 'Falta revisar');
    });

    test('«Limpiar» deja la caja sin contar y sin borrador', () async {
      final service = FakeCashCountService();
      final first = CashCountController(service: service, clock: _closing);
      await first.load();
      expect(first.canClear, isFalse);
      first
        ..setPieces(10000, 5)
        ..finish()
        ..toggleHint(first.hints.first)
        ..note = 'Falta revisar';
      await settle();
      first.clear();
      expect(first.counted, 0);
      expect(first.items, isEmpty);
      expect(first.note, isEmpty);
      expect(first.isExplaining, isFalse);
      expect(first.canClear, isFalse);
      await settle();
      first.dispose();
      final second = open(service);
      await second.load();
      expect(second.counted, 0);
    });

    test('a las horas se parte de cero: ya no es lo que hay', () async {
      final service = FakeCashCountService();
      final first = CashCountController(service: service, clock: _closing);
      await first.load();
      first
        ..setPieces(10000, 5)
        ..dispose();
      await settle();
      final second = open(
        service,
        clock: () => _closing().add(const Duration(hours: 3)),
      );
      await second.load();
      expect(second.counted, 0);
    });

    test('lo que ya llegó no se ofrece otra vez', () async {
      final service = FakeCashCountService()..failures.add(Exception('corte'));
      final first = CashCountController(service: service, clock: _closing);
      await first.load();
      first
        ..setPieces(10000, 5)
        ..finish();
      await expectLater(first.save(), throwsException);
      first
        ..setPieces(5000, 1)
        ..dispose();
      await settle();
      // La bandeja lo mandó sola, y el servidor lo tiene.
      service.contextRaw = cashContextRaw(last: {
        'id': 'nuevo',
        'at': '2026-12-17T21:51:00Z',
        'counted': 50000,
        'expected': 90000,
        'difference': -40000,
        'source': 'count',
        'key': service.sent.single['key'],
      });
      final second = open(service);
      await second.load();
      expect(second.counted, 0);
    });

    test('un flete que otra persona anotó ya no se anota aquí', () async {
      final service = FakeCashCountService();
      final controller = open(service);
      await controller.load();
      controller
        ..setPieces(20000, 3)
        ..finish()
        ..toggleHint(controller.hints.first);
      expect(controller.items, hasLength(1));
      service.contextRaw = cashContextRaw(expected: 78100, hints: const []);
      await controller.load();
      expect(controller.items, isEmpty);
      expect(controller.difference, -18100);
    });
  });

  group('palabras', () {
    final now = _closing();
    CashCount count(int difference, {String? by, bool chat = false}) =>
        CashCount(
          id: 'c',
          at: DateTime.utc(2026, 12, 17, 21, 34),
          counted: 50000,
          expected: 50000 - difference,
          difference: difference,
          by: by,
          fromChat: chat,
        );

    test('un conteo se dice en una línea', () {
      expect(cashOutcome(count(-40)), 'Cuadra');
      expect(cashOutcome(count(-9000)), 'Faltaron \$9.000');
      expect(cashOutcome(count(4450)), 'Sobraron \$4.450');
      expect(cashSavedLabel(count(0)), 'Caja contada · cuadra');
      expect(cashCountedLabel(count(0, by: 'Bruno Sintético'), now: now),
          'Contada hoy, 18:34 · Bruno');
      expect(
        cashCountedLabel(count(0, chat: true),
            now: now.add(const Duration(days: 8))),
        'Contada el 17 de diciembre · por mensaje',
      );
    });

    test('quien recibió, aunque el correo lo escriba en mayúsculas', () {
      final hint = CashCountContext.fromMap(cashContextRaw())!.hints.first;
      final line = cashHintLine(hint, now: now);
      expect(line.title, 'Flete de Mayorista Prueba');
      expect(line.facts,
          ['\$11.900', 'Courier Prueba', 'lo recibió Bruno', 'hoy 16:21']);
    });

    test('la hora de un cobro, sólo si es de ese día', () {
      String? when(DateTime? day, DateTime? at) =>
          cashWhen(day: day, at: at, now: now);
      final paid = DateTime.utc(2026, 12, 16, 20, 42);
      expect(when(null, paid), 'ayer 17:42');
      expect(when(DateTime(2026, 12, 16), paid), 'ayer 17:42');
      expect(when(DateTime(2026, 12, 14), paid), '14 de diciembre');
      expect(when(DateTime(2026, 12, 16), null), 'ayer');
      expect(when(null, null), isNull);
    });

    test('lo que está por depositar dice desde cuándo', () {
      expect(cashSincePlainDay(DateTime(2026, 11, 17), now: now),
          'el 17 de noviembre');
      expect(cashSincePlainDay(DateTime(2026, 12, 16), now: now), 'ayer');
    });

    test('la fecha de un asiento no se corre de día', () {
      expect(cashPlainDay(DateTime(2026, 12, 17), now: now), 'hoy');
      expect(cashPlainDay(DateTime(2026, 12, 9), now: now), '9 de diciembre');
      expect(cashPlainDay(DateTime(2025, 12, 2), now: now),
          '2 de diciembre de 2025');
    });
  });
}
