import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation_context_hint.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/silent_realtime.dart';

/// The chat sends a workshop quote one way: «Enviar presupuesto», the notice
/// of «Esperando aprobación» itself (`send_job_quote_v1`).
///
/// Until 2026-12-03 this action was «Aprobación de presupuesto» and sent a
/// card with «Rechazar» and «Aprobar» and no PDF, lines or total: 13 went out
/// in three weeks and in 4 of the 8 that arrived the customer wrote that they
/// could not read the quote.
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

  // The chat keeps a live indicator running, so the tree never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i += 1) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> pumpChat(
    WidgetTester tester, {
    required String channel,
    String? contextType,
    String? contextId,
    ConversationContextHint? contextHint,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ChatProvider()),
          ChangeNotifierProvider(create: (_) => AppearanceService()),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: ChatWindow(
              conversation: Conversation(
                id: 'customer-quote-chat',
                type: 'support',
                channel: channel,
                counterpartyType: 'customer',
                title: 'Camila Torres',
                updatedAt: DateTime(2026, 12, 3),
                participantIds: const [],
                contextType: contextType,
                contextId: contextId,
                contextHint: contextHint,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await settle(tester);
  }

  Future<void> openActionCenter(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Agregar al mensaje'));
    await settle(tester);
    await tester.tap(find.text('Solicitud al cliente'));
    await settle(tester);
  }

  testWidgets(
    'a job chat offers «Enviar presupuesto», never the card without its PDF',
    (tester) async {
      await pumpChat(
        tester,
        channel: 'whatsapp',
        contextType: 'job',
        contextId: '9f032a00-0000-4000-8000-000000000211',
      );
      await openActionCenter(tester);

      expect(find.text('SOLICITUDES AL CLIENTE'), findsOneWidget);
      expect(find.text('Enviar presupuesto'), findsOneWidget);
      expect(
        find.text('El PDF con el detalle y los botones para aprobar'),
        findsOneWidget,
      );
      expect(find.text('Aprobación de presupuesto'), findsNothing);
      expect(find.textContaining('aprobar o rechazar'), findsNothing);
      // The other requests of a job chat are still there.
      expect(find.text('Confirmación de entrega'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the chat of a customer says which job the quote is of',
    (tester) async {
      // A customer's chat is not tied to one job: it takes the one its
      // context points to, and a customer may have two open.
      await pumpChat(
        tester,
        channel: 'whatsapp',
        contextHint: const ConversationContextHint(
          customerId: 'customer-1',
          jobId: '9f032a00-0000-4000-8000-000000000211',
          jobNumber: 'PG-00123',
        ),
      );
      await openActionCenter(tester);

      expect(find.text('Enviar presupuesto'), findsOneWidget);
      expect(
        find.text(
          'El de PG-00123: PDF con el detalle y botones para aprobar',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a chat without a job does not offer to send a quote',
    (tester) async {
      await pumpChat(tester, channel: 'whatsapp');
      await tester.tap(find.byTooltip('Agregar al mensaje'));
      await settle(tester);
      await tester.tap(find.text('Mensajes para el cliente'));
      await settle(tester);

      expect(find.text('Enviar presupuesto'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
