import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation_context_hint.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/silent_realtime.dart';

/// «Pedir el pago» deja escrito el cobro para que la persona lo mande.
///
/// Hasta el 2026-12-30 mandaba solo una tarjeta con «Pagar» y «Rechazar» que no
/// cobraba nada, y a un cliente que no había escrito en 24 horas no le llegó
/// aunque el ERP dijo «enviada».
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  // El chat tiene un indicador que nunca se detiene.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i += 1) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> pumpChat(WidgetTester tester, {required double balance}) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ChatProvider()),
          ChangeNotifierProvider(create: (_) => AppearanceService()),
          ChangeNotifierProvider<SalesService>(create: (_) => _Sales(balance)),
          ChangeNotifierProvider<WebsiteService>(create: (_) => _Website()),
          ChangeNotifierProvider<BikeshopService>(create: (_) => _Shop()),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: ChatWindow(
              conversation: Conversation(
                id: 'cobro-chat',
                type: 'support',
                channel: 'whatsapp',
                counterpartyType: 'customer',
                title: 'Camila Torres',
                updatedAt: DateTime(2026, 12, 3),
                participantIds: const [],
                contextHint: const ConversationContextHint(
                  customerId: 'customer-1',
                  jobId: '9f032a00-0000-4000-8000-000000000211',
                  jobNumber: 'PG-00123',
                  bikeName: 'Oxford Jade',
                  invoiceId: 'invoice-1',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await settle(tester);
    await tester.tap(find.byTooltip('Agregar al mensaje'));
    await settle(tester);
    await tester.tap(find.text('Solicitud al cliente'));
    await settle(tester);
    await tester.tap(find.text('Pedir el pago'));
    await settle(tester);
  }

  String written(WidgetTester tester) => tester
      .widgetList<EditableText>(find.byType(EditableText))
      .map((field) => field.controller.text)
      .where((text) => text.isNotEmpty)
      .join('\n');

  testWidgets('queda escrito cuánto falta y a dónde transferir',
      (tester) async {
    await pumpChat(tester, balance: 14000);
    final text = written(tester);
    expect(
      text,
      contains(r'quedan $14.000 por pagar de tu Oxford Jade (PG-00123).'),
    );
    expect(text, contains('Banco: Banco de Prueba'));
    expect(text, contains('mándanos el comprobante por aquí'));
    expect(find.textContaining('enviada'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('una venta pagada no se cobra', (tester) async {
    await pumpChat(tester, balance: 0);
    expect(written(tester), isEmpty);
    expect(find.text('La FV-00123 no tiene saldo por pagar.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Sales extends Fake with ChangeNotifier implements SalesService {
  _Sales(this.balance);
  final double balance;

  @override
  Future<Invoice?> fetchInvoice(String id, {bool refresh = false}) async =>
      Invoice(
        id: id,
        tenantId: 'tenant',
        invoiceNumber: 'FV-00123',
        customerName: 'Camila Torres',
        date: DateTime(2026, 12, 3),
        status: InvoiceStatus.confirmed,
        subtotal: 14000,
        total: 14000,
        paidAmount: 14000 - balance,
        balance: balance,
        jobNumber: 'PG-00123',
      );
}

class _Website extends Fake with ChangeNotifier implements WebsiteService {
  @override
  Future<void> loadSettings() async {}

  @override
  String getSetting(String key, [String defaultValue = '']) => switch (key) {
        'payment_transfer_bank_name' => 'Banco de Prueba',
        'payment_transfer_account_number' => '000',
        _ => defaultValue,
      };
}

class _Shop extends Fake with ChangeNotifier implements BikeshopService {}
