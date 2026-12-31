import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/shared/services/route_share_service.dart';
import 'package:vinabike_erp/shared/utils/notification_deep_link.dart';

import '../support/fake_phone_handoff.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePhoneHandoffs server;
  late PhoneHandoffSession desk, phone;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = FakePhoneHandoffs();
    desk = PhoneHandoffSession(gateway: server);
    phone = PhoneHandoffSession(gateway: server);
  });
  tearDown(() {
    desk.dispose();
    phone.dispose();
  });

  Future<void> send({bool canReview = true}) async {
    await desk.loadTargets();
    await desk.send(desk.target!, bikeId: 'bici', canReview: canReview);
    await pumpEventQueue();
  }

  test('las dos pantallas ven lo mismo, sin que nadie recargue', () async {
    await send();
    expect(server.sentTo, ['yo']);
    expect(desk.current!.state, PhoneHandoffState.sent);
    expect(await phone.open(desk.current!.id), isTrue);
    await pumpEventQueue();
    expect(desk.current!.state, PhoneHandoffState.open);
    await phone.move(PhoneHandoffState.photo, setId: 'fotos');
    await pumpEventQueue();
    expect(desk.current!.setId, 'fotos');
    await phone.move(PhoneHandoffState.review);
    await pumpEventQueue();
    expect(desk.current!.state, PhoneHandoffState.review);
    await desk.saved('bici-del-trabajo');
    await pumpEventQueue();
    expect(phone.current!.jobBikeId, 'bici-del-trabajo');
    await phone.move(PhoneHandoffState.done);
    await pumpEventQueue();
    expect(desk.waiting, isFalse);
    expect(server.listening, 0, reason: 'terminado, nadie sigue preguntando');
  });

  test('parte en el propio y recuerda al último que se eligió', () async {
    await desk.loadTargets();
    expect(desk.target!.label, 'Galaxy S23');
    expect(desk.targets.last.label, 'Celular de Braulio');
    await desk.send(desk.targets.last, bikeId: 'bici');
    await pumpEventQueue();
    await phone.loadTargets();
    expect(phone.target!.userId, 'otro');
  });

  test('sin teléfono propio hay que elegir, salvo que haya uno solo', () async {
    const others = [
      PhoneTarget(userId: 'otro', name: 'Braulio', mine: false),
      PhoneTarget(userId: 'mas', name: 'Vicente', mine: false),
    ];
    server.phones = others;
    await desk.loadTargets();
    expect(desk.target, isNull);
    server.phones = [others.first];
    await desk.loadTargets();
    expect(desk.target!.label, 'Celular de Braulio');
  });

  test('el de quien vive afuera se elige: nunca viene puesto', () async {
    const far =
        PhoneTarget(userId: 'afuera', name: 'Claudia', mine: false, away: true);
    const near = PhoneTarget(userId: 'otro', name: 'Braulio', mine: false);
    server.phones = [far];
    await desk.loadTargets();
    expect(desk.target, isNull, reason: 'aunque sea el único');
    server.phones = [near, far];
    await desk.loadTargets();
    expect(desk.target, near, reason: 'el que está en el taller sí');

    await desk.send(far, bikeId: 'bici');
    await pumpEventQueue();
    expect(server.sentTo, ['afuera']);
    await phone.loadTargets();
    expect(phone.target, far, reason: 'el equipo recuerda a quién eligió');
  });

  test('el de quien ya se fue no viene puesto, aunque sea el último que se usó',
      () async {
    const left =
        PhoneTarget(userId: 'cuenta', name: 'Vicente', mine: true, gone: true);
    const back = PhoneTarget(userId: 'cuenta', name: 'Vicente', mine: true);
    const near = PhoneTarget(
        userId: 'otro', name: 'Braulio', device: 'iPhone', mine: false);
    server.phones = [back, near];
    await desk.loadTargets();
    await desk.send(back, bikeId: 'bici');
    await pumpEventQueue();
    server.phones = [left, near];
    await phone.loadTargets();
    expect(phone.target, near, reason: 'el computador quedó con su cuenta');
    server.phones = [left];
    await phone.loadTargets();
    expect(phone.target, isNull, reason: 'se elige o se vincula otro');
    server.phones = [back, near];
    await phone.loadTargets();
    expect(phone.target, back, reason: 'volvió: el de siempre');
  });

  test('si no se pudo enviar lo dice y deja intentar de nuevo', () async {
    server.failure = StateError('no_phone');
    await send();
    expect(desk.problem, 'No se pudo enviar al celular');
    expect(desk.waiting, isFalse);
    server.failure = null;
    await send();
    expect(desk.problem, isNull);
    expect(desk.waiting, isTrue);
  });

  test('si sonó lo dice el servidor; el silencio es que no llegó', () async {
    server.rang = null;
    final desk = PhoneHandoffSession(
        gateway: server, ringPatience: const Duration(milliseconds: 20));
    addTearDown(desk.dispose);
    expect(desk.ring, PhoneRing.sending);
    await desk.send(server.phones.first, bikeId: 'bici');
    await pumpEventQueue();
    expect(desk.ring, PhoneRing.sending);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(desk.ring, PhoneRing.lost);
    server.ring(desk.current!.id, 1);
    await pumpEventQueue();
    expect(desk.ring, PhoneRing.sent, reason: 'llegó tarde, pero llegó');
    server.rang = 0;
    await desk.again();
    expect(desk.ring, PhoneRing.lost, reason: 'a ningún teléfono');
  });

  test('mandarlo de nuevo no es que terminó', () async {
    await send();
    final first = desk.current!.id;
    var always = true;
    desk.addListener(() => always = always && desk.waiting);
    await desk.again();
    await pumpEventQueue();
    expect(always, isTrue, reason: 'el anterior quedó sin efecto, y nada más');
    expect(server.sentTo, ['yo', 'yo']);
    expect(server.rows[first]!.state, PhoneHandoffState.back);
    expect(desk.current!.id, isNot(first));
    expect(server.listening, 1);

    // Sin red sigue valiendo el que ya estaba.
    final second = desk.current!.id;
    server.failure = StateError('sin red');
    await desk.again();
    expect(desk.current!.id, second);
    expect(desk.waiting, isTrue);
    expect(desk.ring, PhoneRing.lost);

    // Otra bici no hereda nada de la anterior.
    await desk.send(server.phones.first, jobBikeId: 'otra');
    expect(desk.current, isNull);
    expect(desk.waiting, isFalse);
  });

  test('«Seguir aquí» vale al tiro, y el teléfono se entera', () async {
    await send();
    final id = desk.current!.id;
    await phone.open(id);
    desk.bringBack();
    expect(desk.waiting, isFalse);
    await pumpEventQueue();
    expect(phone.current!.state, PhoneHandoffState.back);
    expect(await PhoneHandoffSession(gateway: server).open(id), isFalse,
        reason: 'tocar el aviso después ya no lo abre');
  });

  test('guardar la bici en el computador termina lo del teléfono', () async {
    await send();
    await phone.open(desk.current!.id);
    desk.close(saved: true);
    await pumpEventQueue();
    expect(phone.current!.state, PhoneHandoffState.done);
  });

  test('el código abre en la app la misma pantalla que el aviso', () {
    const handoff = PhoneHandoff(
        id: 'b1e30000-0000-4000-8000-000000000071',
        bikeId: 'bici',
        state: PhoneHandoffState.sent);
    final scanned =
        Uri.parse('https://vinabike.cl/app/open?route=${handoff.route}');
    expect(RouteShareService.routeFromUri(scanned), handoff.route);
    expect(handoff.route,
        '/taller/bicicletas/celular/b1e30000-0000-4000-8000-000000000071');
    expect(opensOverCurrentPage(handoff.route), isTrue,
        reason: 'al terminar vuelve a donde estaba');
    expect(opensOverCurrentPage('/taller/bicicletas'), isFalse);
    expect(opensOverCurrentPage('/sales/transferencias/abc'), isTrue,
        reason: 'confirmada, se vuelve a lo que se estaba haciendo');
  });

  test('un aviso perdido lo recupera el reloj', () async {
    final slow = PhoneHandoffSession(
        gateway: server, patience: const Duration(milliseconds: 5));
    addTearDown(slow.dispose);
    await slow.send(server.phones.first, bikeId: 'bici');
    final id = slow.current!.id;
    // Cambia en el servidor sin que nadie avise.
    server.rows[id] = PhoneHandoff(
        id: id, bikeId: 'bici', state: PhoneHandoffState.photo, setId: 'f');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(slow.current!.setId, 'f');
  });
}
