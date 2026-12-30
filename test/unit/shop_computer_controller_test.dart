import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_controller.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_gateway.dart';

import '../support/fake_shop_computer.dart';

/// El computador del taller cambia de cuenta: qué pasa, en qué orden, y qué no cambia
/// cuando algo falla. Quién puede entrar lo prueba la base.
void main() {
  final start = DateTime.utc(2026, 12, 29, 14);
  const ana = ShopPerson(
      employeeId: 'e-ana',
      firstName: 'Ana',
      name: 'Ana Ejemplo',
      userId: 'ana');
  const beto = ShopPerson(
      employeeId: 'e-beto',
      firstName: 'Beto',
      name: 'Beto Ejemplo',
      userId: 'beto');

  /// [body] con el reloj de mentira y un computador donde está Ana, que se confirmó.
  void at(
    String what,
    void Function(FakeAsync time, _Desk desk) body, {
    void Function(_Desk desk)? before,
  }) =>
      test(what, () {
        fakeAsync((time) {
          final desk = _Desk(time, [
            _here(ana, start.subtract(const Duration(hours: 3))),
            _here(beto, start.subtract(const Duration(hours: 4))),
          ]);
          desk.base
            ..desk = 'ana'
            ..how = ShopEntry.phone
            ..deskSince = start.subtract(const Duration(hours: 3))
            ..confirmedAt = start.subtract(const Duration(hours: 3))
            ..inside['ana'] = start.subtract(const Duration(hours: 3));
          before?.call(desk);
          unawaited(desk.shop.start());
          time.flushMicrotasks();
          body(time, desk);
          desk.shop.dispose();
        }, initialTime: start);
      });

  group('un equipo cualquiera', () {
    at('no se tapa ni cambia nada', (time, desk) {
      expect(desk.shop.works, isFalse);
      expect(desk.shop.covers, isFalse);
      expect(desk.shop.opensSensitive, isTrue);
      expect(desk.base.calls, ['read']);
      // Y no se queda preguntando.
      time.elapse(const Duration(minutes: 5));
      expect(desk.base.calls, ['read']);
    }, before: (desk) {
      desk.vault.secret_ = null;
      desk.base.on = false;
    });

    at('ya anotado como del taller, dice su secreto una vez', (time, desk) {
      expect(desk.shop.works, isTrue);
      final secret = desk.vault.secret_;
      expect(secret, isNotNull);
      expect(secret!.length, greaterThan(40));
      expect(
          desk.base.secretHash, sha256.convert(utf8.encode(secret)).toString());
      expect(desk.base.calls.join(' '), isNot(contains(secret)));
    }, before: (desk) {
      desk.vault.secret_ = null;
      desk.base.isNew = true;
    });
  });

  at('si quedó cerrado, se tapa antes de preguntarle nada a la base',
      (time, desk) {
    // Sin internet sigue tapado.
    expect(desk.shop.covers, isTrue);
  }, before: (desk) {
    desk.vault.closed = true;
    desk.base.offline = true;
  });

  at('con la sesión de otra persona en la app, se tapa', (time, desk) {
    expect(desk.shop.covers, isTrue);
  }, before: (desk) => desk.sessions.current = null);

  group('entrar con el teléfono', () {
    at('toca su nombre, lo confirma y queda con su cuenta', (time, desk) {
      desk.sessions.phoneOf = 'beto';
      unawaited(desk.shop.enter(beto));
      time.flushMicrotasks();
      expect(desk.shop.entering?.stage, ShopEnterStage.waiting);
      expect(desk.shop.entering?.number, 47);
      expect(desk.shop.covers, isFalse, reason: 'nada cambia mientras espera');

      desk.base.phone = const ShopAskState(state: 'asked', rang: 1);
      time.elapse(const Duration(seconds: 2));
      expect(desk.shop.entering?.rang, 1);

      desk.base.phone = const ShopAskState(state: 'approved');
      time.elapse(const Duration(seconds: 3));
      expect(desk.shop.entering, isNull);
      expect(desk.shop.computer.desk?.userId, 'beto');
      expect(desk.shop.covers, isFalse);
      expect(desk.log, [
        'deja ana',
        'recoge ana',
        'espera beto',
        'llega beto phone',
      ]);
      expect(desk.sessions.steps, ['del teléfono', 'ana queda', 'abre beto']);
    });

    at('tocó otro número: se pide solo otro nuevo, y después espera a la persona',
        (time, desk) {
      unawaited(desk.shop.enter(beto));
      time.flushMicrotasks();
      desk.base.phone = const ShopAskState(state: 'refused', why: 'number');
      time.elapse(const Duration(milliseconds: 1300));
      expect(desk.base.asks, 2);
      expect(desk.shop.entering?.again, isTrue);
      expect(desk.shop.entering?.stage, ShopEnterStage.waiting);

      // Dos veces seguidas ya no es un dedo corrido.
      time.elapse(const Duration(seconds: 10));
      expect(desk.base.asks, 3);
      expect(desk.shop.entering?.failure, ShopEnterFailure.number);
      expect(desk.shop.computer.desk?.userId, 'ana');
      expect(desk.log, isEmpty);

      desk.base.phone = const ShopAskState(state: 'asked');
      unawaited(desk.shop.ask(beto));
      time.flushMicrotasks();
      expect(desk.shop.entering?.stage, ShopEnterStage.waiting);
      expect(desk.shop.entering?.again, isFalse);
      expect(desk.base.asks, 4);
    });

    at('tocó otro número y a la segunda acertó', (time, desk) {
      desk.sessions.phoneOf = 'beto';
      unawaited(desk.shop.enter(beto));
      time.flushMicrotasks();
      desk.base.phone = const ShopAskState(state: 'refused', why: 'number');
      time.elapse(const Duration(milliseconds: 1300));
      desk.base.phone = const ShopAskState(state: 'approved');
      time.elapse(const Duration(seconds: 3));
      expect(desk.shop.computer.desk?.userId, 'beto');
      expect(desk.base.calls, contains('claim pedido-2'));
      expect(desk.base.calls, isNot(contains('claim pedido-1')));
    });

    at('si quien está perdería algo, primero se ve; recién después se pide',
        (time, desk) {
      desk.handover.losing = ['Nuevo trabajo'];
      unawaited(desk.shop.enter(beto));
      time.flushMicrotasks();
      expect(desk.shop.entering?.stage, ShopEnterStage.leaving);
      expect(desk.shop.entering?.losing, ['Nuevo trabajo']);
      expect(desk.base.asks, 0);
      desk.shop.cancel();
      expect(desk.shop.entering, isNull);

      // Con su clave pasa lo mismo, y al seguir vuelve a la clave.
      desk.shop.usePassword(beto);
      expect(desk.shop.entering?.stage, ShopEnterStage.leaving);
      desk.shop.changeAnyway();
      expect(desk.shop.entering?.stage, ShopEnterStage.password);
      desk.shop.cancel();

      unawaited(desk.shop.enter(beto));
      desk.shop.changeAnyway();
      time.flushMicrotasks();
      expect(desk.shop.entering?.stage, ShopEnterStage.waiting);
      expect(desk.base.asks, 1);
    });

    at('a la misma persona no se le pregunta por lo suyo', (time, desk) {
      desk.handover.losing = ['Nuevo trabajo'];
      unawaited(desk.shop.close());
      time.flushMicrotasks();
      unawaited(desk.shop.enter(ana));
      time.flushMicrotasks();
      expect(desk.shop.entering?.stage, isNot(ShopEnterStage.leaving));
      expect(desk.shop.covers, isFalse);
    });

    for (final (why, failure) in const [
      ('refused', ShopEnterFailure.refused),
      ('too_many', ShopEnterFailure.tooMany),
      ('no_account', ShopEnterFailure.noAccount),
    ]) {
      at('la base no deja pedirlo: $why', (time, desk) {
        desk.base.askAnswer = ShopAskRefused(why);
        unawaited(desk.shop.enter(beto));
        time.flushMicrotasks();
        expect(desk.shop.entering?.failure, failure);
        time.elapse(const Duration(seconds: 10));
        expect(desk.base.calls.where((call) => call == 'state'), isEmpty);
      });
    }

    at('dejar de esperar es dejar de preguntar', (time, desk) {
      unawaited(desk.shop.enter(beto));
      time.flushMicrotasks();
      desk.shop.cancel();
      desk.base.phone = const ShopAskState(state: 'approved');
      final before = desk.base.calls.length;
      time.elapse(const Duration(seconds: 20));
      expect(desk.base.calls.length, before);
      expect(desk.shop.computer.desk?.userId, 'ana');
    });

    at('un corte corto no bota lo que ya confirmó', (time, desk) {
      desk.sessions.phoneOf = 'beto';
      unawaited(desk.shop.enter(beto));
      time.flushMicrotasks();
      desk.base.offline = true;
      time.elapse(const Duration(seconds: 6));
      expect(desk.shop.entering?.offline, isTrue);
      desk.base
        ..offline = false
        ..phone = const ShopAskState(state: 'approved');
      time.elapse(const Duration(seconds: 4));
      expect(desk.shop.computer.desk?.userId, 'beto');
    });
  });

  group('con un toque', () {
    void both(_Desk desk) {
      desk.base.inside['beto'] = start.subtract(const Duration(hours: 1));
      desk.vault.sessions['beto'] = 'llave-beto';
    }

    at('cambia, y la otra persona vuelve igual', (time, desk) {
      unawaited(desk.shop.enter(beto));
      time.elapse(const Duration(seconds: 1));
      expect(desk.shop.computer.desk?.userId, 'beto');
      expect(desk.base.asks, 0, reason: 'no suena ningún teléfono');
      expect(desk.vault.sessions, contains('ana'));
      unawaited(desk.shop.enter(ana));
      time.elapse(const Duration(seconds: 1));
      expect(desk.shop.computer.desk?.userId, 'ana');
      expect(desk.log.last, 'llega ana touch');
    }, before: both);

    at('una sesión que ya no sirve pide el teléfono, sin botar la abierta',
        (time, desk) {
      desk.sessions.dead.add('beto');
      unawaited(desk.shop.enter(beto));
      time.flushMicrotasks();
      expect(desk.shop.entering?.stage, ShopEnterStage.waiting);
      expect(desk.sessions.current?.user.id, 'ana');
      expect(desk.vault.sessions, isNot(contains('beto')));
    }, before: both);

    at('tras cerrar, quien estaba vuelve a lo suyo sin que nada se suelte',
        (time, desk) {
      unawaited(desk.shop.close());
      time.flushMicrotasks();
      expect(desk.shop.covers, isTrue);
      expect(desk.vault.closed, isTrue);
      unawaited(desk.shop.enter(ana));
      time.elapse(const Duration(seconds: 1));
      expect(desk.shop.covers, isFalse);
      expect(desk.log, isEmpty, reason: 'su pantalla no se tocó');
    });
  });

  group('con su contraseña', () {
    at('entra', (time, desk) {
      desk.shop.usePassword(beto);
      expect(desk.shop.entering?.stage, ShopEnterStage.password);
      unawaited(desk.shop.enterWithPassword(beto, 'la clave'));
      time.elapse(const Duration(seconds: 1));
      expect(desk.shop.computer.desk?.how, ShopEntry.password);
      expect(desk.shop.opensSensitive, isTrue);
    });

    at('la que no era no cambia nada', (time, desk) {
      unawaited(desk.shop.enterWithPassword(beto, 'otra'));
      time.elapse(const Duration(seconds: 1));
      expect(desk.shop.entering?.failure, ShopEnterFailure.password);
      expect(desk.shop.computer.desk?.userId, 'ana');
      expect(desk.log, isEmpty);
    });
  });

  group('cuando algo falla a la mitad', () {
    at('mientras se cobra una venta la cuenta no cambia', (time, desk) {
      desk.handover.refuses = StateError('cobrando');
      desk.sessions.phoneOf = 'beto';
      desk.base.phone = const ShopAskState(state: 'approved');
      unawaited(desk.shop.enter(beto));
      time.elapse(const Duration(seconds: 3));
      expect(desk.shop.entering?.failure, ShopEnterFailure.failed);
      expect(desk.shop.isSwitching, isFalse);
      expect(desk.shop.covers, isFalse);
      expect(desk.sessions.current?.user.id, 'ana');
      expect(desk.log, ['deja ana', 'sigue']);
    });

    at('si la sesión no se pudo abrir, sigue la de antes', (time, desk) {
      desk.sessions
        ..phoneOf = 'beto'
        ..failsWith = TimeoutException('sin red');
      desk.base.phone = const ShopAskState(state: 'approved');
      unawaited(desk.shop.enter(beto));
      time.elapse(const Duration(seconds: 3));
      expect(desk.shop.entering?.failure, ShopEnterFailure.offline);
      expect(desk.shop.covers, isFalse);
      expect(desk.shop.isSwitching, isFalse);
      expect(desk.shop.computer.desk?.userId, 'ana');
    });

    at('si la base no alcanzó a saberlo, queda la pantalla de entrada',
        (time, desk) {
      desk.sessions.phoneOf = 'beto';
      desk.base.phone = const ShopAskState(state: 'approved');
      desk.sessions.onPut = () => desk.base.offline = true;
      unawaited(desk.shop.enter(beto));
      time.elapse(const Duration(seconds: 8));
      expect(desk.sessions.current?.user.id, 'beto');
      expect(desk.shop.covers, isTrue);
      expect(desk.shop.isSwitching, isFalse);
    });
  });

  group('marcar la salida', () {
    at('no tapa la pantalla de quien se va: todavía pasa lo suyo',
        (time, desk) {
      unawaited(desk.shop.clock('e-ana', leaving: true));
      time.flushMicrotasks();
      expect(desk.shop.covers, isFalse);
      expect(desk.shop.computer.desk?.left, isNotNull);
      expect(desk.shop.computer.whoCanTakeOver(besides: 'ana').single.firstName,
          'Beto');
    });

    at('a los dos minutos sin nadie, queda la pantalla de entrada',
        (time, desk) {
      desk.idle = () => Duration.zero;
      unawaited(desk.shop.clock('e-ana', leaving: true));
      time.elapse(const Duration(minutes: 10));
      expect(desk.shop.covers, isFalse, reason: 'alguien lo está usando');
      expect(desk.shop.wrongAccount, isTrue, reason: 'y se le dice');
      desk.idle = () => const Duration(seconds: 70);
      time.elapse(const Duration(minutes: 1));
      expect(desk.shop.covers, isTrue);
      expect(desk.base.closedAt, isNotNull);
    });

    at('con «Dejarlo abierto» espera un rato largo', (time, desk) {
      desk.idle = () => const Duration(minutes: 3);
      unawaited(desk.shop.clock('e-ana', leaving: true));
      desk.shop.leaveOpen();
      time.elapse(const Duration(minutes: 5));
      expect(desk.shop.covers, isFalse);
      desk.idle = () => const Duration(minutes: 16);
      time.elapse(const Duration(minutes: 1));
      expect(desk.shop.covers, isTrue);
    });

    at('esperando el teléfono de quien sigue, no se cierra', (time, desk) {
      desk.idle = () => const Duration(minutes: 3);
      unawaited(desk.shop.clock('e-ana', leaving: true));
      time.flushMicrotasks();
      unawaited(desk.shop.enter(beto));
      time.elapse(const Duration(minutes: 4));
      expect(desk.shop.covers, isFalse);
      expect(desk.shop.entering?.stage, ShopEnterStage.waiting);
    });

    at('cuando entra otra persona, quien se fue ya no vuelve con un toque',
        (time, desk) {
      unawaited(desk.shop.clock('e-ana', leaving: true));
      time.flushMicrotasks();
      desk.sessions.phoneOf = 'beto';
      desk.base.phone = const ShopAskState(state: 'approved');
      unawaited(desk.shop.enter(beto));
      time.elapse(const Duration(seconds: 3));
      expect(desk.sessions.steps, contains('ana se olvida'));
      expect(desk.vault.sessions.keys, ['beto']);
    });
  });

  group('lo delicado', () {
    at('lo abre quien se confirmó, no un toque', (time, desk) {
      expect(desk.shop.opensSensitive, isTrue);
      unawaited(desk.shop.close());
      time.flushMicrotasks();
      unawaited(desk.shop.enter(ana));
      time.elapse(const Duration(seconds: 1));
      expect(desk.shop.opensSensitive, isFalse);

      unawaited(desk.shop.ask(ana, confirms: true));
      time.flushMicrotasks();
      desk.base.phone = const ShopAskState(state: 'approved');
      time.elapse(const Duration(seconds: 2));
      expect(desk.base.calls, contains('ask confirm ana'));
      expect(desk.base.calls.last, startsWith('confirmed'));
      expect(desk.shop.opensSensitive, isTrue);
      expect(desk.shop.entering, isNull);
    });

    at('se vuelve a cerrar si nadie toca el computador y hay otra persona',
        (time, desk) {
      desk.idle = () => const Duration(minutes: 6);
      time.elapse(const Duration(seconds: 31));
      expect(desk.shop.opensSensitive, isFalse);
      // Volver a confirmarse lo abre de nuevo.
      desk.idle = () => Duration.zero;
      unawaited(desk.shop.ask(ana, confirms: true));
      time.flushMicrotasks();
      desk.base.phone = const ShopAskState(state: 'approved');
      time.elapse(const Duration(seconds: 2));
      expect(desk.shop.opensSensitive, isTrue);
    });

    at('sin nadie más adentro no se cierra', (time, desk) {
      desk.idle = () => const Duration(hours: 1);
      time.elapse(const Duration(minutes: 5));
      expect(desk.shop.opensSensitive, isTrue);
    }, before: (desk) => desk.base.crew = [desk.base.crew.first]);
  });

  at('cerrar la sesión desde su perfil es irse de este computador',
      (time, desk) {
    desk.sessions.current = null;
    unawaited(desk.shop.signedOut('ana'));
    time.flushMicrotasks();
    expect(desk.shop.covers, isTrue);
    expect(desk.base.calls.last, 'out ana');
  });

  at('abrir como quedó: con la cuenta que estaba, sin lo delicado',
      (time, desk) {
    unawaited(desk.shop.close());
    time.flushMicrotasks();
    var opened = false;
    unawaited(desk.shop.openAsItWas().then((value) => opened = value));
    time.flushMicrotasks();
    expect(opened, isTrue);
    expect(desk.shop.covers, isFalse);
    expect(desk.shop.opensSensitive, isFalse);
  });

  at('apagar el interruptor destapa y todo vuelve a como era', (time, desk) {
    unawaited(desk.shop.close());
    time.flushMicrotasks();
    desk.base.on = false;
    time.elapse(const Duration(seconds: 31));
    expect(desk.shop.covers, isFalse);
    expect(desk.shop.works, isFalse);
    expect(desk.shop.opensSensitive, isTrue);
  });
}

ShopPerson _here(ShopPerson person, DateTime since) => ShopPerson(
      employeeId: person.employeeId,
      firstName: person.firstName,
      name: person.name,
      userId: person.userId,
      since: since,
    );

class _Desk {
  _Desk(FakeAsync time, List<ShopPerson> crew) {
    DateTime now() => time.getClock(DateTime.utc(2026, 12, 29, 14)).now();
    base = FakeShopBase(now: now)..crew = crew;
    sessions = FakeShopSessions(vault, open: 'ana');
    base.caller = () => sessions.current?.user.id;
    shop = ShopComputerController(
      gateway: base,
      vault: vault,
      sessions: sessions,
      deviceKey: () async => 'este-equipo',
      idleFor: () => idle(),
      now: now,
    )..handover = handover;
  }

  final vault = FakeShopVault(secret_: 'secreto');
  final List<String> log = [];
  late final FakeShopHandover handover = FakeShopHandover(log);
  late final FakeShopBase base;
  late final FakeShopSessions sessions;
  late final ShopComputerController shop;
  Duration Function() idle = () => Duration.zero;
}
