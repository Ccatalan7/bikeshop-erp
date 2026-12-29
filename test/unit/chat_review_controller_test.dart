import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';

import '../support/fake_chat_review_service.dart';

/// La lista de «Claude en los chats» es una sola para la pestaña del
/// Asistente IA y la página: lo que se prueba aquí es que no se contradiga.
void main() {
  late FakeChatReviewService service;
  late ChatReviewController reviews;

  ChatReviewItem item(String id) =>
      reviews.overview!.items.firstWhere((item) => item.id == id);

  setUp(() {
    service = FakeChatReviewService();
    reviews = ChatReviewController(service: service);
  });

  tearDown(() => reviews.dispose());

  test('un comando no se manda dos veces', () async {
    await reviews.refresh();
    final doubt = item('doubt');
    service.holdCommand = Completer<void>();

    final first = reviews.run(doubt, ChatReviewCommand.apply);
    expect(reviews.running('doubt'), ChatReviewCommand.apply);
    // Un segundo toque, o «Descartar» desde la otra superficie.
    final second = await reviews.run(doubt, ChatReviewCommand.apply);
    final other = await reviews.run(doubt, ChatReviewCommand.dismiss);
    expect(second.item, isNull);
    expect(other.item, isNull);

    service.holdCommand!.complete();
    expect((await first).item!.isApplied, isTrue);
    expect(service.commands, ['apply:doubt']);
    expect(reviews.running('doubt'), isNull);
    expect(reviews.pendingCount, 0);
  });

  test('una lectura que partió antes no tapa lo recién aplicado', () async {
    await reviews.refresh();
    expect(reviews.pendingCount, 1);

    // Sale una lectura, y mientras viene de vuelta alguien aplica.
    final slow = service.holdLoad = Completer<void>();
    final reading = reviews.refresh(quiet: true);
    await Future<void>.delayed(Duration.zero);
    service.holdLoad = null;
    await reviews.run(item('doubt'), ChatReviewCommand.apply);
    expect(item('doubt').isApplied, isTrue);

    slow.complete();
    await reading;
    expect(item('doubt').isApplied, isTrue,
        reason: 'la respuesta vieja decía «Por revisar»');
    expect(service.loads, 3, reason: 'se lee de nuevo, ya con lo aplicado');
  });

  test('si el comando falla, la acción queda como estaba y se puede repetir',
      () async {
    await reviews.refresh();
    service.commandError = StateError('La cotización venció.');
    final failed = await reviews.run(item('doubt'), ChatReviewCommand.apply);
    expect(failed.error, 'La cotización venció.');
    expect(item('doubt').needsReview, isTrue);

    service.commandError = null;
    final retried = await reviews.run(item('doubt'), ChatReviewCommand.apply);
    expect(retried.item!.isApplied, isTrue);
  });

  test('una lectura que falla no borra la lista', () async {
    service.loadError = Exception('sin red');
    await reviews.refresh();
    expect(reviews.overview, isNull);
    expect(reviews.loadError, isNotNull);

    service.loadError = null;
    await reviews.refresh();
    expect(reviews.overview, isNotNull);
    expect(reviews.loadError, isNull);

    service.loadError = Exception('sin red');
    await reviews.refresh(quiet: true);
    expect(reviews.overview, isNotNull);
    expect(reviews.loadError, isNull);
  });

  test('el modo elegido se ve al tiro y vuelve si no se pudo guardar',
      () async {
    await reviews.refresh();
    expect(reviews.mode, ChatReviewMode.act);

    final saving = reviews.setMode(ChatReviewMode.shadow);
    expect(reviews.mode, ChatReviewMode.shadow);
    expect(await reviews.setMode(ChatReviewMode.off), isNull,
        reason: 'mientras se guarda no sale otro');
    expect(await saving, isNull);
    expect(service.modes, [ChatReviewMode.shadow]);

    service.modeError = StateError('Sin conexión.');
    expect(await reviews.setMode(ChatReviewMode.act), 'Sin conexión.');
    expect(reviews.mode, ChatReviewMode.shadow);
  });

  test('lo que hace solo se prende al tiro, de a uno, y vuelve si no se guardó',
      () async {
    service = FakeChatReviewService(acts: FakeChatReviewService.defaultActs());
    final reviews = ChatReviewController(service: service);
    addTearDown(reviews.dispose);
    await reviews.refresh();
    ClaudeAct act(ClaudeActType type) =>
        reviews.overview!.acts.firstWhere((act) => act.type == type);
    expect(reviews.actOn(act(ClaudeActType.deliver)), isFalse);

    service.holdAct = Completer<void>();
    final saving = reviews.setAct(ClaudeActType.deliver, on: true);
    expect(reviews.actOn(act(ClaudeActType.deliver)), isTrue);
    expect(reviews.actOn(act(ClaudeActType.finish)), isFalse);
    expect(await reviews.setAct(ClaudeActType.deliver, on: false), isNull,
        reason: 'mientras se guarda no sale otro del mismo');
    service.holdAct!.complete();
    expect(await saving, isNull);
    expect(service.commands, ['on:deliver']);
    expect(act(ClaudeActType.deliver).on, isTrue);

    service.actError = StateError('Sin conexión.');
    expect(await reviews.setAct(ClaudeActType.deliver, on: false),
        'Sin conexión.');
    expect(reviews.actOn(act(ClaudeActType.deliver)), isTrue);
  });

  group('con otra cuenta u otro taller', () {
    const mine = ErpAuthorityScopeKey(userId: 'yo', tenantId: 'taller');
    const other = ErpAuthorityScopeKey(userId: 'otra', tenantId: 'otro');
    ErpAuthorityScopeKey? session;

    setUp(() {
      session = mine;
      reviews.dispose();
      reviews = ChatReviewController(service: service, scope: () => session);
    });

    test('lo leído antes no se muestra', () async {
      await reviews.refresh();
      expect(reviews.pendingCount, 1);

      session = other;
      expect(reviews.overview, isNull);
      expect(reviews.pendingCount, 0);
      expect(reviews.mode, isNull);

      await reviews.refresh();
      expect(reviews.overview, isNotNull, reason: 'y se lee lo suyo');
    });

    test('una lectura que venía en camino se descarta', () async {
      service.holdLoad = Completer<void>();
      final reading = reviews.refresh();
      await Future<void>.delayed(Duration.zero);
      session = other;
      service.holdLoad!.complete();
      await reading;
      expect(reviews.overview, isNull);
    });
  });
}
