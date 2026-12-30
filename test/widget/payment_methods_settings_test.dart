import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/accounting/models/account.dart';
import 'package:vinabike_erp/modules/accounting/services/accounting_service.dart';
import 'package:vinabike_erp/modules/settings/pages/payment_methods_settings_page.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// Configuración › Métodos de pago. Editar uno no funcionó nunca hasta el
/// 2026-12-30; al arreglarlo quedó a mano cambiarle el código, y por él reconocen
/// el efectivo y la transferencia la caja, los sueldos, el banco y la web.
void main() {
  PaymentMethod method(String code, String name, {bool on = true}) =>
      PaymentMethod(
          id: 'm-$code',
          tenantId: 't',
          code: code,
          name: name,
          accountId: 'a-$code',
          icon: 'cash',
          isActive: on);

  Future<_Methods> open(WidgetTester tester,
      {List<Account> accounts = const []}) async {
    final methods = _Methods([
      method('cash', 'Efectivo'),
      method('check', 'Cheque', on: false),
    ]);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<PaymentMethodService>.value(value: methods),
        ChangeNotifierProvider<AccountingService>.value(
            value: _Accounts(accounts)),
      ],
      child: MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: Brightness.light),
        home: const PaymentMethodsSettingsPage(),
      ),
    ));
    await tester.pumpAndSettle();
    return methods;
  }

  final code = find.widgetWithText(TextFormField, 'Código *');
  final box = _account('a-cash', '1101', 'Caja');

  testWidgets('el código de uno que ya existe no se cambia', (tester) async {
    await open(tester, accounts: [box]);
    await tester.tap(find.byType(PopupMenuButton<dynamic>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(code).enabled, isFalse);
    expect(find.widgetWithText(TextFormField, 'cash'), findsOneWidget);
  });

  testWidgets('uno nuevo no repite el código de otro, tampoco desactivado',
      (tester) async {
    final methods = await open(tester, accounts: [box]);
    await tester.tap(find.byTooltip('Agregar método de pago'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(code).enabled, isTrue);
    for (final taken in ['Cash', ' check ']) {
      await tester.enterText(code, taken);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Ya hay un método con ese código'), findsOneWidget);
    }
    expect(methods.saved, isEmpty);
  });

  testWidgets('sin las cuentas todavía, la lista sale igual y sin la de otro',
      (tester) async {
    await open(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Efectivo'), findsOneWidget);
    expect(find.textContaining('Cuenta:'), findsNothing);

    await open(tester, accounts: [_account('a-banco', '1102', 'Banco'), box]);
    expect(find.text('Cuenta: 1101 - Caja'), findsOneWidget);
    // La del cheque no está en la lista: no se le inventa otra.
    expect(find.textContaining('Cuenta:'), findsOneWidget);
  });
}

Account _account(String id, String code, String name) => Account(
    id: id,
    tenantId: 't',
    code: code,
    name: name,
    type: AccountType.asset,
    category: AccountCategory.currentAsset);

class _Methods extends Fake
    with ChangeNotifier
    implements PaymentMethodService {
  _Methods(this.all);
  final List<PaymentMethod> all;
  final saved = <PaymentMethod>[];

  @override
  bool get isLoading => false;
  @override
  String? get error => null;
  @override
  List<PaymentMethod> get paymentMethods =>
      all.where((method) => method.isActive).toList();
  @override
  List<PaymentMethod> get inactivePaymentMethods =>
      all.where((method) => !method.isActive).toList();
  @override
  Future<void> loadPaymentMethods({bool forceRefresh = false}) async {}
  @override
  Future<PaymentMethod?> createPaymentMethod(PaymentMethod method) async {
    saved.add(method);
    return method;
  }
}

class _Accounts extends Fake with ChangeNotifier implements AccountingService {
  _Accounts(this.accounts);
  @override
  final List<Account> accounts;
  @override
  Future<void> initialize() async {}
}
