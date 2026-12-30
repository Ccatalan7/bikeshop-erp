import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/spoke_length.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/spoke_length_calculator_page.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
    );
  });

  test('el largo sale del coseno entre los dos agujeros', () {
    double at(int crosses, {int spokes = 32}) => spokeLength(
          erd: 600,
          flange: 58,
          centerToFlange: 35,
          spokes: spokes,
          crosses: crosses,
        );
    expect(at(0), 272.0);
    expect(at(3), 290.9);
    // Con 20 rayos la página se caía.
    expect(at(2, spokes: 20), 293.1);
  });

  testWidgets('cada lado se calcula apenas están sus medidas', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(410, 1400);
    addTearDown(tester.view.reset);
    final chat = ChatProvider();
    addTearDown(chat.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => NavigationService()),
          ChangeNotifierProvider(
            create: (_) => WorkspaceManager(sessionIdentity: 'rayos'),
          ),
          ChangeNotifierProvider(create: (_) => AppearanceService()),
          ChangeNotifierProvider<ChatProvider>.value(value: chat),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.all.first,
            brightness: Brightness.light,
          ),
          home: const SpokeLengthCalculatorPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Faltan medidas'), findsNWidgets(2));

    Future<void> write(String label, int at, String value) async {
      await tester.enterText(
          find.widgetWithText(TextField, label).at(at), value);
      await tester.pump();
    }

    await write('ERD', 0, '600');
    await write('Diámetro', 0, '58');
    await write('Distancia', 0, '35');
    expect(find.text('290,9 mm'), findsOneWidget);
    expect(find.text('Faltan medidas'), findsOneWidget);

    await write('Diámetro', 1, '58');
    await write('Distancia', 1, '20,5');
    expect(find.text('Faltan medidas'), findsNothing);

    await write('Rayos', 0, '31');
    expect(find.text('Par, desde 12'), findsOneWidget);
    expect(find.text('Faltan medidas'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
