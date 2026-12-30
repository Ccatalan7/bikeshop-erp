import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/pages/balance_sheet_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/income_statement_page.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_reports_service.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// El período y las cifras se pisaban en una fila que no cabía, y el título de
/// cada parte del balance decía «$ 0» (2026-12-30).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
    );
  });

  Future<_Database> open(WidgetTester tester, Widget page, Size size,
      {Brightness brightness = Brightness.light}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final database = _Database();
    final chat = ChatProvider();
    addTearDown(chat.dispose);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider(create: (_) => NavigationService()),
          ChangeNotifierProvider(
            create: (_) => WorkspaceManager(sessionIdentity: 'reportes'),
          ),
          ChangeNotifierProvider(create: (_) => AppearanceService()),
          ChangeNotifierProvider<ChatProvider>.value(value: chat),
          ChangeNotifierProvider(
            create: (_) => FinancialReportsService(database),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.all.first,
            brightness: brightness,
          ),
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return database;
  }

  for (final width in const [384.0, 720.0]) {
    testWidgets('los dos reportes caben en ${width.toInt()} px',
        (tester) async {
      await open(tester, const IncomeStatementPage(), Size(width, 1600));
      expect(tester.takeException(), isNull);
      expect(find.text('Utilidad neta'), findsOneWidget);
      expect(find.text('Margen 60,0 %'), findsWidgets);
      expect(find.textContaining('próximamente'), findsNothing);

      await open(tester, const BalanceSheetPage(), Size(width, 1800));
      expect(tester.takeException(), isNull);
      expect(find.text('ACTIVOS'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\$\s0$')), findsNothing);
      expect(
          find.text('Cuadra: activos = pasivos + patrimonio'), findsOneWidget);
    });
  }

  testWidgets('cambiar la base vuelve a pedir el reporte', (tester) async {
    final database = await open(
      tester,
      const IncomeStatementPage(),
      const Size(720, 900),
      brightness: Brightness.dark,
    );
    expect(database.asked.last?['p_is_cash_flow'], isTrue);
    await tester.tap(find.text('Devengado'));
    await tester.pumpAndSettle();
    expect(database.asked.last?['p_is_cash_flow'], isFalse);
  });
}

class _Database extends DatabaseService {
  final asked = <Map<String, dynamic>?>[];

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    asked.add(params);
    Map<String, dynamic> row(
            String category, String code, String name, num amount) =>
        {
          'category': category,
          'account_code': code,
          'account_name': name,
          'amount': amount,
          'balance': amount,
          'account_type': category.contains('Asset')
              ? 'asset'
              : category.contains('Liability')
                  ? 'liability'
                  : 'equity',
        };
    if (functionName == 'get_income_statement_data') {
      return [
        row('operatingIncome', '4000', 'Cobros de prueba', 1000000),
        row('operatingExpense', '6201', 'Arriendo de prueba', 400000),
      ];
    }
    if (functionName == 'get_balance_sheet_data') {
      return [
        row('currentAsset', '1101', 'Caja de prueba', 500000),
        row('currentLiability', '2101', 'Proveedores de prueba', 200000),
        row('capital', '3101', 'Capital de prueba', 300000),
      ];
    }
    return <Map<String, dynamic>>[];
  }
}
