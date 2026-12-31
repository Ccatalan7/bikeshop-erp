import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/settings/pages/notification_settings_page.dart';
import 'package:vinabike_erp/shared/services/notification_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// En un teléfono, el sonido de un chat y lo que se apaga se eligen en
/// Configuración › Notificaciones: a la barra del computador no se llega.
void main() {
  const phone = MethodChannel('com.vinabike.erp/chat_notices');
  final told = <Object?>[];

  setUpAll(() async {
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'inventada',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  setUp(() {
    told.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(phone, (call) async {
      if (call.method == 'settings') told.add(call.arguments);
      return null;
    });
  });

  String label(String sound) =>
      NotificationService.soundOptionById(sound).label;

  Future<void> pump(WidgetTester tester,
      {Brightness brightness = Brightness.light}) async {
    tester.view
      ..physicalSize = const Size(390, 1000) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: const NotificationSettingsPage(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('se elige el sonido de los chats y se apagan', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(tester);
    expect(find.text('Mensajes'), findsOneWidget);
    expect(find.text('Correo'), findsOneWidget);
    await captureFrame('avisos-ajustes-cel-light');

    await tester.tap(find.text(label('mtb_freehub')));
    await tester.pumpAndSettle();
    await captureFrame('avisos-sonido-cel-light');
    await tester.tap(find.text('Taller'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label('mtb_bell')));
    await tester.pumpAndSettle();
    expect(told.last,
        {'sound': 'notify_mtb_bell', 'vibrates': true, 'chats': true});
    expect(find.text(label('mtb_bell')), findsOneWidget);

    await tester.tap(find.descendant(
        of: find.ancestor(
            of: find.text('Mensajes'), matching: find.byType(Row)),
        matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(told.last,
        {'sound': 'notify_mtb_bell', 'vibrates': true, 'chats': false});
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('en oscuro', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(tester, brightness: Brightness.dark);
    await captureFrame('avisos-ajustes-cel-dark');
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}
