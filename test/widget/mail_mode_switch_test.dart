import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vinabike_erp/modules/mail/work/mail_mode.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// El selector «Normal | Inteligente» del correo.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MailModePreference.instance.resetForTest();
  });

  group('a dónde va cada modo', () {
    final notice =
        Uri.parse('/mail?providerId=zoho&messageId=m1&openRequest=7');

    test('al abrir en frío respeta Inteligente sin cargar el menú', () async {
      SharedPreferences.setMockInitialValues({
        MailModePreference.keyFor(null): 'smart',
      });
      expect(await mailModeRedirect(notice), isNull);
      expect(await mailModeRedirect(Uri.parse('/mail')), isNull);
    });

    test('sin elegir, el aviso abre el mismo correo en Normal', () async {
      expect(
        await mailModeRedirect(notice),
        '/mail/bandeja?providerId=zoho&messageId=m1&openRequest=7',
      );
    });

    test('la historia de un registro se queda en el inteligente', () async {
      expect(await mailModeRedirect(Uri.parse('/mail?mail=1234')), isNull);
    });

    test('cambiar de modo sigue en el correo abierto', () {
      expect(
        mailModeRoute(MailMode.normal, providerId: 'gmail', messageId: 'x'),
        '/mail/bandeja?providerId=gmail&messageId=x',
      );
      expect(mailModeRoute(MailMode.smart), '/mail');
    });
  });

  group('el modo se recuerda por persona', () {
    test('sin elegir, abre en Normal antes y después de cargar', () async {
      final preference = MailModePreference.instance;
      expect(preference.mode, MailMode.normal);
      await preference.ensureLoaded();
      expect(preference.mode, MailMode.normal);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey(MailModePreference.keyFor(null)), isFalse);
    });

    test('ambas elecciones se guardan con la clave de la persona', () async {
      final preference = MailModePreference.instance;
      final preferences = await SharedPreferences.getInstance();
      for (final mode in [MailMode.smart, MailMode.normal]) {
        await preference.set(mode);
        expect(
            preferences.getString(MailModePreference.keyFor(null)), mode.name);
        preference.resetForTest();
        await preference.ensureLoaded();
        expect(preference.mode, mode);
      }
      expect(MailModePreference.keyFor('ana'),
          isNot(MailModePreference.keyFor('luis')));
    });
  });

  for (final width in [390.0, 834.0, 1280.0]) {
    testWidgets('Normal a la izquierda en ambas vistas a ${width}px',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final mode in MailMode.values) {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: Brightness.light,
          ),
          home: Scaffold(
              body: MailModeSwitch(current: mode, expand: width < 860)),
        ));
        await tester.pumpAndSettle();
        expect(tester.getCenter(find.text('Normal')).dx,
            lessThan(tester.getCenter(find.text('Inteligente')).dx));
      }
    });
  }

  testWidgets('Correo abre en Normal y respeta los cambios de vista',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/mail',
      routes: [
        GoRoute(
          path: '/mail',
          redirect: (context, state) => mailModeRedirect(state.uri),
          builder: (context, state) => const Scaffold(
            body: Column(children: [
              MailModeSwitch(current: MailMode.smart),
              Text('Para hoy'),
            ]),
          ),
        ),
        GoRoute(
          path: '/mail/bandeja',
          builder: (context, state) => const Scaffold(
            body: Column(children: [
              MailModeSwitch(current: MailMode.normal),
              Text('Bandeja Unificada'),
            ]),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: Brightness.light,
      ),
      routerConfig: router,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Bandeja Unificada'), findsOneWidget);

    await tester.tap(find.text('Inteligente'));
    await tester.pumpAndSettle();
    expect(find.text('Para hoy'), findsOneWidget);
    expect(MailModePreference.instance.mode, MailMode.smart);

    await tester.tap(find.text('Normal'));
    await tester.pumpAndSettle();
    expect(find.text('Bandeja Unificada'), findsOneWidget);
    expect(MailModePreference.instance.mode, MailMode.normal);

    router.go('/mail');
    await tester.pumpAndSettle();
    expect(find.text('Bandeja Unificada'), findsOneWidget);
  });

  test('las dos vistas, el menú y la ruta usan el mismo modo', () {
    String read(String path) => File(path).readAsStringSync();
    expect(read('lib/modules/mail/work/mail_work_page.dart'),
        contains('MailModeSwitch('));
    expect(read('lib/modules/mail/pages/mail_inbox_page.dart'),
        contains('current: MailMode.normal'));
    expect(read('lib/shared/routes/app_router.dart'),
        contains('mailModeRedirect('));
    final layout = read('lib/shared/widgets/main_layout.dart');
    expect(layout, contains('MailModePreference.instance.isNormal'));
    expect(layout, contains('MailAccountManager.instance.unreadCount'));
  });
}
