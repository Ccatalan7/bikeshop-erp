import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/store_photos.dart';
import 'package:vinabike_erp/modules/inventory/services/store_photos_controller.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';

import '../support/fake_store_photos_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeStorePhotosService service;
  late StorePhotosController controller;
  final jpeg = Uint8List.fromList([1, 2, 3]);

  Future<void> start([FakeStorePhotosService? fake]) async {
    service = fake ?? FakeStorePhotosService();
    controller = StorePhotosController(service: service);
    addTearDown(controller.dispose);
    await controller.load();
  }

  List<String> ids() => [for (final item in controller.items) item.id];
  StorePhotoItem item(String id) =>
      controller.items.firstWhere((item) => item.id == id);

  test('las de hoy, en su orden, y la resuelta no salta de lugar', () async {
    await start();
    expect(ids(), ['camara', 'volante', 'maza']);
    expect((controller.left, controller.waiting), (3, 5));
    await controller.use(item('volante'), jpeg);
    await controller.load();
    expect(ids(), ['camara', 'volante', 'maza']);
    expect(item('volante').outcome!.onSale, isTrue);
    expect(item('volante').outcome!.taken, jpeg,
        reason: 'la que se sacó aquí no se baja');
    expect((controller.left, controller.waiting), (2, 4));
  });

  test('mientras sube cuenta como sin guardar, y se puede sacar otra',
      () async {
    await start();
    service.uploading = Completer();
    final first = controller.use(item('camara'), jpeg);
    final second = controller.use(item('volante'), jpeg);
    expect(controller.sendingOf(item('camara'))!.failed, isFalse);
    expect(controller.left, 1);
    expect(UnsavedWork.any, isTrue);
    service.uploading!.complete();
    await (first, second).wait;
    expect(UnsavedWork.any, isFalse);
    expect(controller.waiting, 3);
  });

  test('si no se subió queda para reintentar, también al volver', () async {
    await start();
    service.saveError = StateError('sin red');
    await controller.use(item('camara'), jpeg);
    expect(controller.sendingOf(item('camara'))!.failed, isTrue);
    expect(UnsavedWork.namesLost, ['Fotos para la tienda']);
    await controller.load();
    expect(controller.sendingOf(item('camara'))!.failed, isTrue);
    service.saveError = null;
    await controller.retry(item('camara'));
    expect(controller.sendingOf(item('camara')), isNull);
    expect(item('camara').outcome!.onSale, isTrue);
  });

  test('repetir dice cuál se reemplaza', () async {
    await start();
    await controller.use(item('camara'), jpeg);
    final first = item('camara').outcome!.imageUrl;
    await controller.use(item('camara'), Uint8List.fromList([4]));
    expect(service.commands.last, 'save camara en vez de $first');
    expect(item('camara').outcome!.taken, [4]);
    expect(controller.waiting, 4, reason: 'sigue siendo una');
  });

  test('si otra persona se la puso, se ve la de ella', () async {
    await start();
    service.hadPhoto = true;
    await controller.use(item('camara'), jpeg);
    expect(item('camara').outcome!.hadPhoto, isTrue);
    expect(item('camara').outcome!.taken, isNull);
  });

  test('«No está» y «Deshacer»', () async {
    await start();
    expect(await controller.markMissing(item('maza')), isTrue);
    expect(item('maza').outcome!.missing, isTrue);
    expect(controller.waiting, 4);
    expect(await controller.markMissing(item('maza'), missing: false), isTrue);
    expect(item('maza').outcome, isNull);
    expect((ids().last, controller.waiting), ('maza', 5));
    service.markError = StateError('sin red');
    expect(await controller.markMissing(item('maza')), isFalse);
    expect(item('maza').outcome, isNull);
  });

  test('hechas las tres se pueden pedir otras, y la lista no crece sola',
      () async {
    await start();
    for (final id in ids()) {
      await controller.use(item(id), jpeg);
    }
    expect((controller.left, controller.others), (0, 2));
    expect(await controller.more(), isTrue);
    expect(ids(), ['camara', 'volante', 'maza', 'motor', 'tija']);
    expect((controller.left, controller.others), (2, 0));
    service.missingPhoto.add(const StorePhotoItem(id: 'nueva', name: 'Nueva'));
    await controller.load();
    expect(ids(), isNot(contains('nueva')));
    await controller.use(item('motor'), jpeg);
    await controller.load();
    expect(ids(), ['camara', 'volante', 'maza', 'motor', 'tija']);
  });

  test('una que se resolvió en otra parte sale de la lista', () async {
    await start();
    service.missingPhoto.removeWhere((row) => row.id == 'camara');
    await controller.load();
    expect(ids(), ['volante', 'maza', 'motor']);
  });

  test('una lectura que llega tarde no pisa la última', () async {
    await start();
    final slow = controller.load();
    await controller.use(item('camara'), jpeg);
    await controller.load();
    await slow;
    expect(item('camara').outcome, isNotNull);
  });

  test('las del local: la que hay, la nueva y la que falló', () async {
    final fake = FakeStorePhotosService(offersShop: true)
      ..shop = {ShopPhoto.front: 'https://ejemplo.invalid/antes.webp'};
    await start(fake);
    await pumpEventQueue();
    expect(controller.shopPhotoOf(ShopPhoto.front), endsWith('antes.webp'));
    expect(controller.shopPhotoOf(ShopPhoto.inside), isNull);
    await controller.useShop(ShopPhoto.front, jpeg);
    expect(controller.shopPhotoOf(ShopPhoto.front),
        endsWith('el-local-frente.webp'));
    expect(controller.shopTakenOf(ShopPhoto.front), jpeg);
    service.shopError = StateError('sin red');
    await controller.useShop(ShopPhoto.inside, jpeg);
    expect(controller.shopSendingOf(ShopPhoto.inside)!.failed, isTrue);
    expect(controller.shopPhotoOf(ShopPhoto.inside), isNull);
  });
}
