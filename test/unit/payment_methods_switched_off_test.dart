import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart';
import 'package:vinabike_erp/shared/models/tax_treatment.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';

void main() {
  late PaymentMethodService service;
  final sent = <http.Request>[];

  Map<String, Object?> method(String code, {bool on = true}) => {
        'id': 'm-$code',
        'tenant_id': 't',
        'code': code,
        'name': code,
        'account_id': 'a',
        'is_active': on,
      };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/user_profiles')) {
          return http.Response(
            '[{"tenant_id": "t", "role": "admin", "permissions": null}]',
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
            request: request,
          );
        }
        sent.add(request);
        final reads = request.method == 'GET';
        return http.Response(
          reads
              ? jsonEncode([
                  method('cash'),
                  method('check', on: false),
                  method('card'),
                ])
              : jsonEncode({'code': '23514', 'message': 'refused'}),
          reads ? 200 : 400,
          headers: const {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }),
    );
    await _signIn();
  });

  setUp(() {
    sent.clear();
    service = PaymentMethodService();
    addTearDown(service.dispose);
  });

  test('uno desactivado no se ofrece, y se puede volver a activar', () async {
    await service.loadPaymentMethods();

    expect([for (final m in service.paymentMethods) m.code], ['cash', 'card']);
    expect([for (final m in service.incomingPaymentMethods) m.code],
        ['cash', 'card']);
    expect([for (final m in service.inactivePaymentMethods) m.code], ['check']);
    expect(service.getPaymentMethodByCode('check'), isNull);
    expect(sent, hasLength(1));
  });

  test('se guarda con las palabras de la base y sin tocar lo que es de ella',
      () async {
    await service.createPaymentMethod(
      PaymentMethod(
        id: '',
        tenantId: 't',
        code: 'giftcard',
        name: 'Tarjeta de regalo',
        accountId: 'a',
        defaultTaxTreatment: TaxTreatment.taxIncluded,
      ),
    );

    final saved = jsonDecode(sent.single.body) as Map<String, dynamic>;
    // `taxIncluded`, el nombre de la app, lo rechazaba la base.
    expect(saved['default_tax_treatment'], 'tax_included');
    // Un id vacío no es un id: lo pone la base.
    expect(saved.keys, isNot(contains('id')));
    expect(saved.keys, isNot(contains('created_at')));
  });

  test('al cambiar uno, su código no viaja: por él se reconoce el efectivo',
      () async {
    await service.loadPaymentMethods();
    sent.clear();
    await service.updatePaymentMethod(
      service.paymentMethods.first.copyWith(name: 'Caja', code: 'Efectivo'),
    );
    final saved = jsonDecode(sent.single.body) as Map<String, dynamic>;
    expect(saved['name'], 'Caja');
    expect(saved.keys, isNot(contains('code')));
  });

  test('quien los pide mientras vienen en camino espera la misma lectura',
      () async {
    final first = service.loadPaymentMethods();
    // Antes volvía al tiro con la lista vacía: «no hay medios de pago».
    await service.loadPaymentMethods();
    expect([for (final m in service.paymentMethods) m.code], ['cash', 'card']);
    await first;
    expect(sent, hasLength(1));
    expect(sent.single.url.queryParameters['tenant_id'], 'eq.t');
  });

  test('refrescar mientras vienen en camino los vuelve a leer', () async {
    final first = service.loadPaymentMethods();
    await Future.wait([service.refresh(), service.refresh()]);
    await first;
    // La que venía puede ser de antes del cambio; una sola más basta para los
    // dos que pidieron refrescar.
    expect(sent, hasLength(2));
  });

  test('si un guardado falla, la lista sigue ahí', () async {
    await service.loadPaymentMethods();
    final result = await service.createPaymentMethod(
      service.paymentMethods.first,
    );

    expect(result, isNull);
    expect(service.error, isNull);
    expect(service.paymentMethods, hasLength(2));
  });
}

Future<void> _signIn() async {
  String segment(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final token = '${segment({'alg': 'none', 'typ': 'JWT'})}.'
      '${segment({
        'exp': 4102444800,
        'sub': 'ana',
        'role': 'authenticated'
      })}.firma';
  await Supabase.instance.client.auth.recoverSession(jsonEncode({
    'access_token': token,
    'expires_in': 3600,
    'refresh_token': 'prueba',
    'token_type': 'bearer',
    'user': {
      'id': 'ana',
      'app_metadata': const <String, dynamic>{},
      'user_metadata': const <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
    },
  }));
}
