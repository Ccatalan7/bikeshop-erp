import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/accounting/models/account.dart';
import 'package:vinabike_erp/modules/accounting/models/journal_entry.dart';
import 'package:vinabike_erp/modules/accounting/pages/journal_entry_form_page.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

Account _account(String code, String name, {bool active = true}) => Account(
      id: 'id-$code',
      tenantId: 'taller',
      code: code,
      name: name,
      type: AccountType.asset,
      category: AccountCategory.currentAsset,
      isActive: active,
    );

typedef _Posted = ({
  String key,
  DateTime date,
  JournalEntryType type,
  String description,
  String? reason,
  List<JournalLine> lines,
});

void main() {
  setUpAll(() => initializeDateFormatting('es_CL'));

  Future<({List<_Posted> posted, List<String?> numbers})> pump(
    WidgetTester tester, {
    Object? failure,
    Size size = const Size(1200, 900),
  }) async {
    final posted = <_Posted>[];
    final numbers = <String?>[];
    var fail = failure;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: Brightness.light,
        ),
        locale: const Locale('es', 'CL'),
        supportedLocales: const [Locale('es', 'CL')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: JournalEntryForm(
            loadAccounts: () async => [
              _account('6601', 'Gastos financieros'),
              _account('1110', 'Bancos - Cuenta Corriente'),
              _account('1199', 'Cuenta apagada', active: false),
              _account('6201', 'Arriendo de Locales'),
            ],
            post: ({
              required operationKey,
              required date,
              required type,
              required description,
              required lines,
              reason,
            }) async {
              posted.add((
                key: operationKey,
                date: date,
                type: type,
                description: description,
                reason: reason,
                lines: lines,
              ));
              final error = fail;
              fail = null;
              if (error != null) throw error;
              return 'AC-00042';
            },
            onPosted: numbers.add,
            onCancel: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (posted: posted, numbers: numbers);
  }

  Future<void> choose(WidgetTester tester, int line, String typed) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'Cuenta').at(line),
      typed,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
  }

  Future<void> amount(
    WidgetTester tester,
    String side,
    int line,
    String typed,
  ) async {
    await tester.enterText(
      find.widgetWithText(TextField, side).at(line),
      typed,
    );
    await tester.pumpAndSettle();
  }

  Future<void> describe(WidgetTester tester, String text) async {
    await tester.enterText(
      find.byKey(const ValueKey('journal-entry-description')),
      text,
    );
    await tester.pumpAndSettle();
  }

  String state(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('journal-entry-state')))
      .data!;

  testWidgets('the first two lines find the accounts, by code or any word',
      (tester) async {
    await pump(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Cuenta').first, 'cuenta');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget,
        reason: 'la apagada no se ofrece');
    expect(find.text('1110 · Bancos - Cuenta Corriente'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'Cuenta').first, 'locales arriendo');
    await tester.pumpAndSettle();
    expect(find.text('6201 · Arriendo de Locales'), findsOneWidget);
  });

  testWidgets('says what is missing and only posts what balances',
      (tester) async {
    final result = await pump(tester);
    expect(state(tester), 'Falta la descripción');
    await describe(tester, 'Comisión de la máquina');
    expect(state(tester), 'Faltan líneas');
    await choose(tester, 0, '6601');
    // «1.500» son mil quinientos, no uno y medio.
    await amount(tester, 'Debe', 0, '1.500');
    await choose(tester, 1, '1110');
    expect(state(tester), 'Falta el monto de una línea');
    await amount(tester, 'Haber', 1, '1400');
    expect(state(tester), r'Falta $100 en el haber');
    await tester.tap(find.text('Contabilizar'));
    await tester.pumpAndSettle();
    expect(result.posted, isEmpty);

    await amount(tester, 'Haber', 1, '1500');
    expect(state(tester), 'Cuadra');
    await tester.enterText(
      find.byKey(const ValueKey('journal-entry-reason')),
      'Lo muestra la cartola',
    );
    await tester.tap(find.text('Contabilizar'));
    await tester.pump();

    final posted = result.posted.single;
    expect(posted.description, 'Comisión de la máquina');
    expect(posted.reason, 'Lo muestra la cartola');
    expect(posted.type, JournalEntryType.adjustment);
    expect(
      [
        for (final line in posted.lines)
          (line.accountId, line.debitAmount, line.creditAmount),
      ],
      [('id-6601', 1500.0, 0.0), ('id-1110', 0.0, 1500.0)],
    );
    expect(result.numbers, ['AC-00042']);
  });

  testWidgets(
      'writing on one side clears the other, and editing the account '
      'stops being that account', (tester) async {
    await pump(tester);
    await describe(tester, 'Ajuste');
    await choose(tester, 0, '6601');
    await amount(tester, 'Debe', 0, '900');
    await amount(tester, 'Haber', 0, '700');
    expect(find.textContaining(r'Debe $0 · Haber $700'), findsOneWidget);

    await choose(tester, 1, '1110');
    await amount(tester, 'Debe', 1, '700');
    expect(state(tester), 'Cuadra');
    await tester.enterText(
        find.widgetWithText(TextField, 'Cuenta').at(1), '111');
    await tester.pumpAndSettle();
    expect(state(tester), 'Falta la cuenta de una línea');
  });

  testWidgets('a failure keeps what was written and retries with the same key',
      (tester) async {
    final result = await pump(
      tester,
      failure: StateError('accounting_access_required'),
      size: const Size(390, 844),
    );
    await describe(tester, 'Ajuste');
    await choose(tester, 0, '6601');
    await amount(tester, 'Debe', 0, '900');
    await choose(tester, 1, '1110');
    await amount(tester, 'Haber', 1, '900');
    await tester.tap(find.text('Contabilizar'));
    await tester.pumpAndSettle();
    expect(state(tester), 'Tu cuenta no puede contabilizar.');
    expect(result.numbers, isEmpty);

    await tester.tap(find.text('Contabilizar'));
    await tester.pump();
    expect(result.numbers, ['AC-00042']);
    expect(result.posted.map((item) => item.key).toSet(), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
