import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/messaging/widgets/team_face.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// En un chat directo del equipo, quien escribe ve si al otro le suena. Todo
/// inventado.
void main() {
  setUpAll(() async {
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });
  tearDown(() => TeamPeople.shared = TeamPeople());

  Future<void> pump(
    WidgetTester tester,
    Map<String, dynamic>? person, {
    Size size = const Size(1100, 640),
    Brightness brightness = Brightness.light,
    bool group = false,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    TeamPeople.shared = TeamPeople(
      me: () => 'aurora',
      read: () async => {
        'people': [
          if (person != null)
            {
              'user_id': 'benito',
              'name': 'Benito',
              'phone': 'iPhone',
              ...person
            }
        ]
      },
    );
    await tester.pumpWidget(MultiProvider(
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider(create: (_) => ChatProvider()),
        ChangeNotifierProvider(
            create: (_) => PurchaseService(DatabaseService(), TenantService())),
        ChangeNotifierProvider(create: (_) => AppearanceService()),
        ChangeNotifierProvider(create: (_) => InventoryService()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.pacific, brightness: brightness),
        home: Scaffold(
          body: ChatWindow(
            compact: size.width < 600,
            conversation: Conversation(
              id: 'chat',
              type: 'internal',
              channel: 'internal',
              isGroup: group,
              title: group ? 'Equipo' : 'Benito Inventado',
              updatedAt: DateTime.now(),
              participantIds: const ['aurora', 'benito'],
            ),
          ),
        ),
      ),
    ));
    // El chat mantiene un indicador vivo: el árbol nunca asienta.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  const phone = Size(390, 700);

  testWidgets('le suena, y en qué teléfono', (tester) async {
    await pump(tester, {'rings': 'now', 'here': true});
    expect(find.text('En el taller · le suena en su iPhone'), findsOneWidget);
    expect(find.byType(TeamFace), findsOneWidget);
    expect(find.byKey(const ValueKey('team-silent-strip')), findsNothing);
    await captureFrame('chat-le-suena-pc-light');
    await pump(tester, {'rings': 'now', 'here': true}, size: phone);
    expect(find.text('En el taller · le suena'), findsOneWidget);
    await captureFrame('chat-le-suena-cel-light');
  });

  testWidgets('cerrado: a qué hora', (tester) async {
    final opens = DateTime.now().toUtc().add(const Duration(days: 1));
    await pump(tester,
        {'rings': 'opening', 'out': true, 'rings_at': opens.toIso8601String()},
        size: phone);
    expect(find.textContaining('Le suena mañana a las'), findsOneWidget);
    await captureFrame('chat-al-abrir-cel-light');
    await pump(tester,
        {'rings': 'opening', 'out': true, 'rings_at': opens.toIso8601String()});
    expect(find.textContaining('Fuera del taller · le suena mañana a las'),
        findsOneWidget);
  });

  testWidgets('no le suena: qué falta, y el enlace con los pasos',
      (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    const silent = {'rings': 'no', 'here': true, 'why': 'needs_icon'};
    for (final (name, size, brightness) in [
      ('chat-no-suena-pc-light', const Size(1100, 640), Brightness.light),
      ('chat-no-suena-pc-dark', const Size(1100, 640), Brightness.dark),
      ('chat-no-suena-cel-light', phone, Brightness.light),
      ('chat-no-suena-cel-dark', phone, Brightness.dark),
    ]) {
      await pump(tester, silent, size: size, brightness: brightness);
      expect(find.text('En el taller · no le suena'), findsOneWidget);
      expect(find.text('Benito no recibe avisos'), findsOneWidget);
      expect(find.text('Falta el ícono en su iPhone', findRichText: true),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame(name);
    }
    await tester.tap(find.text('Copiar enlace'));
    await tester.pump();
    expect(copied, 'https://project-vinabike.web.app/settings/avisos');
    expect(find.text('Enlace copiado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('sin saberlo, o en un grupo, la cabecera de siempre',
      (tester) async {
    await pump(tester, null);
    expect(find.byKey(const ValueKey('team-ring-line')), findsNothing);
    expect(find.byKey(const ValueKey('team-silent-strip')), findsNothing);
    expect(find.textContaining('Activa'), findsOneWidget);
    await pump(tester, {'rings': 'no'}, group: true);
    expect(find.byKey(const ValueKey('team-ring-line')), findsNothing);
    expect(find.byKey(const ValueKey('team-silent-strip')), findsNothing);
  });
}
