import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:vinabike_erp/modules/hr/models/payroll_voucher.dart';
import 'package:vinabike_erp/modules/hr/payroll/payroll_marked_hours.dart';
import 'package:vinabike_erp/modules/hr/payroll/payroll_redesign_page.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// Lo anotado en la nómina contra lo marcado en Asistencias.
///
/// Las horas del borrador se escriben a mano y una cifra cambiada de lugar se
/// pagaba sin que nada lo dijera (2026-12-25).
void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  test('redondear a la media hora no se avisa', () {
    expect(payrollHoursDiffer(20.6, 20.68), isFalse);
    expect(payrollHoursDiffer(31, 30.5), isFalse);
    expect(payrollHoursDiffer(7, 8.27), isTrue);
    expect(payrollHoursDiffer(32.9, 32.1), isTrue);
    expect(payrollHoursDiffer(7, null), isFalse, reason: 'no se pudo leer');
    expect(payrollHoursFigure(8.27), '8,27');
    expect(payrollHoursFigure(32.10), '32,1');
    expect(payrollHoursFigure(20), '20');
  });

  final voucher = PayrollVoucher(
    id: 'semana',
    tenantId: 'taller',
    voucherNumber: 'NOM-TEST',
    periodStart: DateTime(2026, 7, 6),
    periodEnd: DateTime(2026, 7, 12),
    totalHours: 21,
    totalAmount: 84000,
    employeeCount: 2,
    status: PayrollVoucherStatus.draft,
    createdAt: DateTime(2026, 7, 12),
    updatedAt: DateTime(2026, 7, 12),
    reconciliationVersion: 1,
    lines: const [
      PayrollVoucherLine(
        id: 'linea-a',
        voucherId: 'semana',
        employeeId: 'persona-a',
        employeeName: 'Elena Prueba',
        workedHours: 7,
        hourlyRate: 4000,
        totalAmount: 28000,
        balance: 28000,
        paymentMethodId: 'transferencia',
      ),
      PayrollVoucherLine(
        id: 'linea-b',
        voucherId: 'semana',
        employeeId: 'persona-b',
        employeeName: 'Pedro Ejemplo',
        workedHours: 14,
        hourlyRate: 4000,
        totalAmount: 56000,
        balance: 56000,
        paymentMethodId: 'transferencia',
      ),
    ],
  );

  Future<List<PayrollVoucher>> pump(
    WidgetTester tester, {
    required Size size,
    Future<Map<String, double>> Function(PayrollVoucher)? marked,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final saved = <PayrollVoucher>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: PayrollRedesignPage(
            actions: PayrollRedesignActions(
              load: () async => PayrollRedesignData(
                vouchers: [voucher],
                paymentMethods: const [
                  {
                    'id': 'transferencia',
                    'name': 'Transferencia',
                    'code': 'transfer',
                    'account_id': 'cuenta',
                    'is_active': true,
                  },
                ],
              ),
              loadMarkedHours: marked ??
                  (_) async => {'persona-a': 8.27, 'persona-b': 14.08},
              hydrateHistoryVoucher: (voucher) async => voucher,
              updateDraft: ({required voucher, required operationKey}) async =>
                  saved.add(voucher),
              commitWeek: (_) async {},
              payLine: ({
                required voucherId,
                required lineId,
                required splits,
                required operationKey,
                required expectedReconciliationVersion,
              }) async {},
              registerAdvance: ({
                required employeeId,
                required employeeName,
                required amount,
                required paymentMethodId,
                required paymentAccountId,
                required paidAt,
                reference,
                notes,
                required reasonCode,
                required reasonExplanation,
                workEndedOn,
                originalReceipt,
                required operationKey,
              }) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return saved;
  }

  for (final (name, size) in [
    ('computador', const Size(1440, 900)),
    ('teléfono', const Size(390, 844)),
  ]) {
    testWidgets('$name: lo marcado sale sólo en quien no calza',
        (tester) async {
      await pump(tester, size: size);
      expect(find.text('Marcadas 8,27 h'), findsOneWidget);
      expect(find.textContaining('Marcadas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$name: el borrador las toma de un toque', (tester) async {
      await pump(tester, size: size);
      await tester.tap(find.text('Editar borrador').first);
      await tester.pumpAndSettle();

      final use = find.text('Usar 8,27 marcadas');
      expect(use, findsOneWidget);
      expect(find.textContaining('marcadas'), findsOneWidget);
      await tester.ensureVisible(use);
      await tester.tap(use);
      await tester.pumpAndSettle();

      expect(use, findsNothing, reason: 'ya calza');
      expect(find.widgetWithText(TextField, '8,27'), findsOneWidget);
      expect(find.textContaining(r'$33.080'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('si no se pueden leer, la nómina sigue igual', (tester) async {
    await pump(
      tester,
      size: const Size(1440, 900),
      marked: (_) async => throw StateError('sin red'),
    );
    expect(find.textContaining('Marcadas'), findsNothing);
    expect(find.text('Elena Prueba'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
