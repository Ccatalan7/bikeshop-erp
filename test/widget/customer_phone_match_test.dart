import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/widgets/customer_phone_match.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

Customer _customer(String id, String name, String? phone) =>
    Customer(id: id, tenantId: 't', name: name, rut: '', phone: phone);

void main() {
  late TextEditingController phone;
  late List<String> asked;
  late List<Customer> used;

  setUp(() {
    phone = TextEditingController();
    asked = [];
    used = [];
  });
  tearDown(() => phone.dispose());

  Future<void> open(
    WidgetTester tester,
    Future<List<Customer>> Function(String digits) find, {
    double width = 720,
    Brightness brightness = Brightness.light,
  }) =>
      tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: brightness,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: CustomerPhoneMatch(
                phone: phone,
                find: (digits) {
                  asked.add(digits);
                  return find(digits);
                },
                onUse: used.add,
              ),
            ),
          ),
        ),
      ));

  test('un celular escrito de cualquier forma es el mismo', () {
    for (final typed in [
      '+56 9 1234 5678',
      '+56912345678',
      '912345678',
      '1234 5678',
      '(9) 1234-5678',
    ]) {
      expect(CustomerPhoneMatch.keyOf(typed), '12345678', reason: typed);
    }
    expect(CustomerPhoneMatch.keyOf('9 1234'), isNull);
    expect(CustomerPhoneMatch.keyOf(null), isNull);
  });

  testWidgets('el celular que ya tiene ficha la ofrece, y no antes de tiempo',
      (tester) async {
    final known = _customer('1', 'Ficha de antes', '+56912345678');
    await open(tester, (_) async => [known]);

    phone.text = '9 1234';
    await tester.pump(const Duration(seconds: 1));
    expect(asked, isEmpty);

    phone.text = '9 1234 5678';
    await tester.pump(const Duration(milliseconds: 100));
    expect(asked, isEmpty, reason: 'espera a que se termine de escribir');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(asked, ['12345678']);
    expect(find.text('Ya tiene ficha'), findsOneWidget);
    expect(find.text('Ficha de antes · +56912345678'), findsOneWidget);

    await tester.tap(find.text('Usar'));
    expect(used, [known]);
  });

  testWidgets('lo que la búsqueda encuentra por otro dato no es ese celular',
      (tester) async {
    // La búsqueda del servidor también mira el RUT y el correo.
    await open(
      tester,
      (_) async => [
        _customer('1', 'RUT parecido', null),
        _customer('2', 'Otro celular', '+56999998888'),
      ],
    );
    phone.text = '912345678';
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(asked, hasLength(1));
    expect(find.text('Ya tiene ficha'), findsNothing);
  });

  testWidgets('cambiar el número retira el aviso y descarta lo que llega tarde',
      (tester) async {
    final late = Completer<List<Customer>>();
    await open(tester, (digits) {
      return digits == '12345678' ? late.future : Future.value(const []);
    });
    phone.text = '912345678';
    await tester.pump(const Duration(milliseconds: 400));
    phone.text = '987654321';
    await tester.pump(const Duration(milliseconds: 400));
    late.complete([_customer('1', 'Ya no es ése', '912345678')]);
    await tester.pump();
    expect(asked, ['12345678', '87654321']);
    expect(find.text('Ya tiene ficha'), findsNothing);
  });

  testWidgets('sin conexión no avisa ni estorba', (tester) async {
    await open(tester, (_) async => throw Exception('desconectado'));
    phone.text = '912345678';
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Ya tiene ficha'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cabe en un teléfono, claro y oscuro', (tester) async {
    for (final brightness in Brightness.values) {
      phone.clear();
      await open(
        tester,
        (_) async => [
          _customer('1', 'Un nombre largo de los que se escriben enteros',
              '+56912345678'),
        ],
        width: 320,
        brightness: brightness,
      );
      phone.text = '912345678';
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Usar'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
