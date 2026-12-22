// Del ingreso en el computador al diagnóstico en el celular: quién espera qué bici
// y qué se le contesta cuando el trabajo se guarda, falla o se deja.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';

import '../support/fake_phone_handoff.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePhoneHandoffs server;
  late IntakePhones phones;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = FakePhoneHandoffs();
    phones = IntakePhones();
  });
  tearDown(() => phones.release());

  /// El computador manda la bici y el celular la abre y le saca la foto.
  Future<(PhoneHandoffSession desk, PhoneHandoffSession phone)> send(
      String bike) async {
    final desk = PhoneHandoffSession(gateway: server);
    await desk.send(server.phones.first, bikeId: bike, canReview: true);
    final phone = PhoneHandoffSession(gateway: server);
    addTearDown(phone.dispose);
    await phone.open(desk.current!.id);
    await phone.move(PhoneHandoffState.photo, setId: 'fotos-$bike');
    await pumpEventQueue();
    return (desk, phone);
  }

  Future<List<({String bikeId, String? jobBikeId})>> job(
          List<String> bikes) async =>
      [for (final bike in bikes) (bikeId: bike, jobBikeId: 'trabajo-$bike')];

  test('pedido desde el celular: se guarda y se le abre esa bici', () async {
    final (desk, phone) = await send('bici');
    await phone.move(PhoneHandoffState.review);
    await pumpEventQueue();
    phones.keep(desk, bikeId: 'bici', canReview: true);
    expect(phones.wantsReview('bici'), isTrue);
    expect(phones.wantsReview('otra'), isFalse);
    expect(phones.wantsReview(null), isFalse);

    expect(await phones.jobSaved(() => job(['otra', 'bici'])), {'trabajo-bici'},
        reason: 'el computador no ofrece lo que ya se abre en el celular');
    await pumpEventQueue();
    expect(phone.current!.jobBikeId, 'trabajo-bici');
  });

  test('pedido después de recibir: el celular ya tiene su bici', () async {
    final (desk, phone) = await send('bici');
    phones.keep(desk, bikeId: 'bici', canReview: true);
    expect(await phones.jobSaved(() => job(['bici'])), isEmpty,
        reason: 'nadie lo ha pedido en el celular: se ofrece aquí');
    phones.release();
    await pumpEventQueue();
    expect(phone.waiting, isTrue,
        reason: 'cerrar el formulario no corta al que está con la bici');
    await phone.move(PhoneHandoffState.review);
    expect(phone.current!.jobBikeId, 'trabajo-bici');
  });

  test('un celular que falla no deja esperando al otro', () async {
    final (firstDesk, first) = await send('una');
    final (secondDesk, second) = await send('otra');
    for (final phone in [first, second]) {
      await phone.move(PhoneHandoffState.review);
    }
    await pumpEventQueue();
    phones
      ..keep(firstDesk, bikeId: 'una', canReview: true)
      ..keep(secondDesk, bikeId: 'otra', canReview: true);
    server.failing.add(firstDesk.current!.id);
    expect(await phones.jobSaved(() => job(['una', 'otra'])), {'trabajo-otra'});
    await pumpEventQueue();
    expect(first.current!.jobBikeId, isNull);
    expect(second.current!.jobBikeId, 'trabajo-otra');

    // Al cerrar, el que quedó sin respuesta sabe que su bici sí se guardó.
    server.failing.clear();
    phones.release();
    await pumpEventQueue();
    expect(first.current!.state, PhoneHandoffState.done);
    expect(second.current!.state, PhoneHandoffState.review);
  });

  test('sin saber qué bicis quedaron, el ingreso igual cuenta como guardado',
      () async {
    final (desk, phone) = await send('bici');
    phones.keep(desk, bikeId: 'bici', canReview: true);
    expect(await phones.jobSaved(() async => throw StateError('sin red')),
        isEmpty);
    phones.release();
    await pumpEventQueue();
    expect(phone.current!.state, PhoneHandoffState.done);
  });

  test('si el ingreso se deja, el celular no se queda esperando', () async {
    final (desk, phone) = await send('bici');
    phones.keep(desk, bikeId: 'bici', canReview: true);
    phones.release();
    await pumpEventQueue();
    expect(phone.current!.state, PhoneHandoffState.back);
  });

  test('cerrar la ficha sin guardar, o sin diagnóstico que ofrecer, lo termina',
      () async {
    final (left, leftPhone) = await send('dejada');
    phones.keep(left, bikeId: null, canReview: true);
    final (saved, savedPhone) = await send('guardada');
    phones.keep(saved, bikeId: 'guardada', canReview: false);
    await pumpEventQueue();
    expect(leftPhone.current!.state, PhoneHandoffState.back);
    expect(savedPhone.current!.state, PhoneHandoffState.done);
    expect(phones.wantsReview('guardada'), isFalse);
  });
}
