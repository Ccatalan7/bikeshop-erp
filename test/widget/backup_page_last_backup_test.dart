import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/settings/pages/backup_management_page.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/modules/settings/services/whole_base_copies.dart';
import 'package:vinabike_erp/modules/settings/widgets/last_backup_card.dart';
import 'package:vinabike_erp/shared/models/backup.dart';
import 'package:vinabike_erp/shared/services/backup_service.dart';
import 'package:vinabike_erp/shared/services/current_user_profile_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/smart_screenshot_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';

import '../support/frame_capture.dart';

/// Configuración › Respaldo: arriba, el último que hay, sea la copia de toda la base, que
/// se hace sola, o uno hecho en el ERP (R-328). Todo inventado.
class _Backups extends BackupService {
  _Backups(this._made);

  final List<DatabaseBackup> _made;

  @override
  List<DatabaseBackup> get backups => _made;

  @override
  BackupSchedule? get schedule => null;

  @override
  bool get isLoading => false;

  @override
  Future<void> loadBackups() async {}

  @override
  Future<void> loadSchedule() async {}
}

DatabaseBackup _made(String name, DateTime at, {String status = 'completed'}) =>
    DatabaseBackup.fromJson({
      'id': name,
      'tenant_id': 't',
      'backup_name': name,
      'backup_type': 'manual',
      'status': status,
      'summary': {'products': 1200, 'conversations': 340},
      'created_at': at.toIso8601String(),
      'backup_size_bytes': 48 * 1024 * 1024,
    });

void main() {
  // Miércoles 30 de diciembre, 09:00 en el taller.
  final now = DateTime.utc(2026, 12, 30, 12);
  final automatic = DateTime.utc(2026, 12, 28, 18, 11);
  final copies = WholeBaseCopies(lastAt: automatic, kilobytes: 69259);
  const itself = 'Automático, cada 3 días';

  setUpAll(() async {
    await prepareFrameCapture();
    await initializeDateFormatting('es');
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-key',
    );
  });

  ThemeData theme(Brightness brightness) => AppTheme.resolve(
      preset: AppearancePresets.all.first, brightness: brightness);

  group('Último respaldo', () {
    Future<void> show(
      WidgetTester tester, {
      WholeBaseCopies? copies,
      bool unread = false,
      DateTime? inErpAt,
    }) =>
        tester.pumpWidget(MaterialApp(
          theme: theme(Brightness.light),
          home: Scaffold(
            body: LastBackupCard(
              copies: copies,
              unread: unread,
              inErpAt: inErpAt,
              now: now,
            ),
          ),
        ));

    bool orange(WidgetTester tester, String value) =>
        tester.widget<Text>(find.text(value)).style?.color ==
        theme(Brightness.light).extension<VinabikeThemeRoles>()!.warning.accent;

    testWidgets('manda el automático cuando es el más nuevo', (tester) async {
      await show(tester,
          copies: copies, inErpAt: DateTime.utc(2026, 12, 20, 15, 3));
      expect(orange(tester, '28 dic 2026, 15:11 · hace 2 días'), isFalse);
      expect(find.text('$itself · 68 MB'), findsOneWidget);
      expect(find.text('Hecho en el ERP'), findsNothing);
    });

    testWidgets('manda el del ERP cuando es el más nuevo', (tester) async {
      await show(tester,
          copies: WholeBaseCopies(
              lastAt: DateTime.utc(2026, 12, 22, 15, 17), kilobytes: 66357),
          inErpAt: DateTime.utc(2026, 12, 29, 11, 30));
      expect(orange(tester, '29 dic 2026, 08:30 · ayer'), isFalse);
      expect(find.text('Hecho en el ERP'), findsOneWidget);
      expect(find.text('$itself: 22 dic 2026, 12:17 · 65 MB'), findsOneWidget);
    });

    testWidgets('avisa pasados los cinco días y dice el que no salió',
        (tester) async {
      await show(tester,
          copies: WholeBaseCopies(
              lastAt: DateTime.utc(2026, 12, 24, 15, 5),
              failedAt: DateTime.utc(2026, 12, 28, 18, 11)));
      expect(orange(tester, '24 dic 2026, 12:05 · hace 6 días'), isTrue);
      expect(find.text('No salió el del 28 dic 2026, 15:11'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('sin ninguno, sin poder leer y mientras lee', (tester) async {
      await show(tester, copies: const WholeBaseCopies());
      expect(orange(tester, 'Nunca'), isTrue);

      await show(tester, unread: true);
      expect(orange(tester, 'No se pudo leer'), isFalse);

      await show(tester, unread: true, inErpAt: DateTime.utc(2026, 11, 2, 15));
      expect(orange(tester, '2 nov 2026, 12:00 · hace un mes'), isFalse);
      expect(find.text('$itself: no se pudo leer'), findsOneWidget);

      await show(tester);
      expect(orange(tester, '…'), isFalse);
      expect(find.text(itself), findsOneWidget);
    });
  });

  Future<void> open(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = Brightness.light,
    Future<WholeBaseCopies> Function()? read,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final manager = WorkspaceManager(sessionIdentity: 'respaldo');
    await manager.browserSessionReady;
    final workspace = manager.workspaceById(
        manager.addWorkspace(title: 'Respaldo', initialRoute: '/settings'))!;
    addTearDown(manager.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<WorkspaceManager>.value(value: manager),
        Provider<Workspace>.value(value: workspace),
        ChangeNotifierProvider(create: (_) => NavigationService()),
        ChangeNotifierProvider(create: (_) => AppearanceService()),
        ChangeNotifierProvider(create: (_) => ChatProvider()),
        ChangeNotifierProvider(create: (_) => CurrentUserProfileService()),
        ChangeNotifierProvider(create: (_) => RightToolbarService()),
        ChangeNotifierProvider(create: (_) => SmartScreenshotService()),
        ChangeNotifierProvider<BackupService>(
          create: (_) => _Backups([
            _made('Antes del inventario', DateTime.utc(2026, 12, 20, 15, 3)),
            _made('Cierre de noviembre', DateTime.utc(2026, 11, 30, 22, 40)),
          ]),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme(brightness),
        home: BackupManagementPage(
          readCopies: read ?? () async => copies,
          now: () => now,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
  }

  for (final (name, size, brightness) in [
    ('computador', const Size(1180, 760), Brightness.light),
    ('computador-oscuro', const Size(1180, 760), Brightness.dark),
    ('telefono', const Size(384, 1180), Brightness.light),
    ('telefono-oscuro', const Size(384, 1180), Brightness.dark),
  ]) {
    testWidgets('La página completa · $name', (tester) async {
      await open(tester, size: size, brightness: brightness);
      expect(find.text('28 dic 2026, 15:11 · hace 2 días'), findsOneWidget);
      // Lo automático existe: la página ya no dice que está desactivado.
      expect(find.textContaining('desactivados'), findsNothing);
      expect(find.text('Agenda de respaldos'), findsOneWidget);
      expect(find.text('Antes del inventario'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame('respaldo-$name');
    });
  }

  testWidgets('Si no se lee la copia, lo hecho a mano sigue ahí',
      (tester) async {
    await open(tester,
        size: const Size(1180, 1100),
        read: () async => throw StateError('sin red'));
    expect(find.text('20 dic 2026, 12:03 · hace 10 días'), findsOneWidget);
    expect(find.text('$itself: no se pudo leer'), findsOneWidget);
    expect(find.text('Crear Respaldo'), findsOneWidget);
    expect(find.text('Antes del inventario'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
