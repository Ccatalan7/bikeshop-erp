import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/shared/screens/login_screen.dart';
import 'package:vinabike_erp/shared/services/auth_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

class _NobodyIn extends Fake with ChangeNotifier implements AuthService {
  @override
  Null get currentSession => null;
}

void main() {
  testWidgets('switching from signup clears stale field validation state',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: Brightness.light),
        home: ChangeNotifierProvider<AuthService>(
          create: (_) => _NobodyIn(),
          child: const LoginScreen(),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('existing-account-google-login')),
      findsOneWidget,
    );

    final registerToggle = find.text('Crear cuenta');
    await tester.ensureVisible(registerToggle);
    await tester.tap(registerToggle);
    await tester.pump();
    expect(find.byKey(const ValueKey('signup-shop-name')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('existing-account-google-login')),
      findsNothing,
    );

    final createAccount = find.text('Crear la cuenta');
    await tester.ensureVisible(createAccount);
    await tester.tap(createAccount);
    await tester.pump();
    expect(
      find.text('Ingresa el nombre de tu tienda'),
      findsOneWidget,
    );

    final loginToggle = find.text('Volver a entrar');
    await tester.ensureVisible(loginToggle);
    await tester.tap(loginToggle);
    await tester.pump();

    expect(find.byKey(const ValueKey('auth-email')), findsOneWidget);
    expect(find.byKey(const ValueKey('signup-shop-name')), findsNothing);
    expect(
      find.byKey(const ValueKey('existing-account-google-login')),
      findsOneWidget,
    );
    expect(
      find.text('Ingresa el nombre de tu tienda'),
      findsNothing,
    );
  });
}
