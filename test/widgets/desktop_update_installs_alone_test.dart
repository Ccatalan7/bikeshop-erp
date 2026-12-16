import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/services/app_activity.dart';
import 'package:vinabike_erp/shared/services/app_installation_service.dart';
import 'package:vinabike_erp/shared/services/desktop_update_service.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/widgets/desktop_update_prompt.dart';

/// La versión nueva se instala sola cuando nadie pierde nada con eso.
void main() {
  late DateTime now;
  late AppActivity activity;
  late _Updates updates;
  late _Installations installations;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UnsavedWork.reset();
    now = DateTime(2030, 5, 6, 12);
    activity = AppActivity(now: () => now);
    updates = _Updates();
    installations = _Installations();
  });

  tearDown(UnsavedWork.reset);

  Future<void> open(WidgetTester tester, {Widget? page}) async {
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<DesktopUpdateService>.value(
        value: updates,
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                if (page != null) Positioned.fill(child: page),
                DesktopUpdatePrompt(
                  activity: activity,
                  installations: installations,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Pasa un minuto del aviso, que es cada cuánto vuelve a mirar.
  Future<void> minute(WidgetTester tester) async {
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
  }

  testWidgets('al abrir la app, si ya estaba bajada', (tester) async {
    await open(tester);
    await tester.pump();

    expect(updates.installed, 1);
    expect(updates.automatic, isTrue);
    expect(updates.notice, greaterThan(const Duration(seconds: 1)));
    expect(installations.said, [('macos-v1.0.1-41', 'macos-v1.0.1-42', null)]);
  });

  testWidgets('con alguien trabajando espera una pausa', (tester) async {
    activity.noteInput(pressed: true);
    await open(tester);
    await minute(tester);
    expect(updates.installed, 0);
    expect(installations.said.last.$3, 'in_use');

    now = now.add(const Duration(minutes: 50));
    await minute(tester);
    expect(updates.installed, 1);
  });

  testWidgets('el primer toque después de la noche', (tester) async {
    activity.noteInput(pressed: true);
    await open(tester);
    expect(updates.installed, 0);

    // El computador durmió: ningún minuto corrió mientras tanto.
    now = now.add(const Duration(hours: 15));
    activity.noteInput(pressed: true);
    await tester.pump();
    await tester.pump();

    expect(updates.installed, 1);
  });

  testWidgets('aunque alguien haya cerrado el aviso', (tester) async {
    updates.dismissed = true;
    await open(tester);
    await tester.pump();

    expect(updates.installed, 1);
  });

  group('nunca con algo a medias:', () {
    Future<void> expectWaits(WidgetTester tester) async {
      now = now.add(const Duration(hours: 1));
      await minute(tester);
      expect(updates.installed, 0);
      expect(installations.said.last.$3, 'unsaved');
    }

    testWidgets('un editor que dice que tiene algo sin guardar',
        (tester) async {
      final owner = Object();
      UnsavedWork.watch(owner, () => true);
      await open(tester);
      await expectWaits(tester);

      UnsavedWork.release(owner);
      now = now.add(const Duration(hours: 2));
      await minute(tester);
      expect(updates.installed, 1);
    });

    testWidgets('un editor que no se puede preguntar', (tester) async {
      UnsavedWork.watch(Object(), () => throw StateError('no sé'));
      await open(tester);
      await expectWaits(tester);
    });

    testWidgets('un diálogo abierto', (tester) async {
      activity.noteInput(pressed: true);
      await open(tester);
      final context = tester.element(find.byType(DesktopUpdatePrompt));
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('¿Cuál color?')),
      );
      await tester.pump();

      await expectWaits(tester);
      // Mirar no cierra nada.
      expect(find.text('¿Cuál color?'), findsOneWidget);
    });

    testWidgets('un formulario chico que nadie más cuida', (tester) async {
      activity.noteInput(pressed: true);
      await open(
        tester,
        page: Form(child: TextFormField(initialValue: 'Caja')),
      );
      await tester.enterText(find.byType(TextFormField), 'Caja chica');

      await expectWaits(tester);
    });
  });

  testWidgets('el filtro de una lista no es algo sin guardar', (tester) async {
    activity.noteInput(pressed: true);
    await open(tester, page: TextFormField());
    await tester.enterText(find.byType(TextFormField), 'cadena');
    now = now.add(const Duration(hours: 1));
    await minute(tester);

    expect(updates.installed, 1);
  });

  testWidgets('con el interruptor del taller apagado', (tester) async {
    installations.allowed = false;
    await open(tester);
    await tester.pump();

    expect(updates.installed, 0);
    expect(find.text('Se instala al reiniciar'), findsOneWidget);
    expect(find.text('Reiniciar'), findsOneWidget);
  });

  testWidgets('sin internet no se cierra: no habría cómo volver a abrirla',
      (tester) async {
    installations.allowed = null;
    await open(tester);
    await tester.pump();

    expect(updates.installed, 0);
    expect(find.text('Se instala sola en una pausa'), findsOneWidget);
  });

  testWidgets('recién instalada otra, espera al día siguiente', (tester) async {
    updates.installedTime = DateTime.now().subtract(const Duration(hours: 2));
    await open(tester);
    await tester.pump();

    expect(updates.installed, 0);
    expect(installations.said.last.$3, 'recent');
  });

  testWidgets('la misma espera no se repite cada minuto', (tester) async {
    activity.noteInput(pressed: true);
    await open(tester);
    for (var i = 0; i < 5; i += 1) {
      await minute(tester);
    }

    expect(installations.said, hasLength(1));
  });
}

class _Updates extends DesktopUpdateService {
  static const _ready = DesktopUpdateInfo(
    tag: 'macos-v1.0.1-42',
    releaseName: 'Vinabike ERP macos-v1.0.1-42',
    assetName: 'vinabike_erp_macos_1.0.1-42.zip',
    installerDownloadUrl: 'https://example.invalid/installer',
    commit: '2222222222222222222222222222222222222222',
  );

  bool dismissed = false;
  DateTime? installedTime;
  int installed = 0;
  bool? automatic;
  Duration? notice;

  @override
  bool get isSupported => true;

  @override
  bool get installsAlone => true;

  @override
  bool get isPreparing => false;

  @override
  bool get isUpdating => installed > 0;

  @override
  bool get isUpdateReady => true;

  @override
  bool get hasDismissedReadyUpdate => dismissed;

  @override
  String get runningTag => 'macos-v1.0.1-41';

  @override
  DesktopUpdateInfo? get readyUpdate => _ready;

  @override
  DesktopUpdateInfo? get availableUpdate => dismissed ? null : _ready;

  @override
  String? get errorMessage => null;

  @override
  Future<DateTime?> installedAt() async => installedTime;

  @override
  Future<DateTime?> automaticAttemptAt(String tag) async => null;

  @override
  Future<void> checkForUpdate({
    bool force = false,
    bool revealDismissed = true,
  }) async {}

  @override
  Future<void> startUpdate({
    bool automatic = false,
    bool inBackground = false,
    Duration notice = Duration.zero,
  }) async {
    installed += 1;
    this.automatic = automatic;
    this.notice = notice;
  }
}

class _Installations implements AppInstallationService {
  bool? allowed = true;
  final List<(String, String?, String?)> said = [];

  @override
  Future<bool?> checkin({
    required String version,
    String? readyVersion,
    String? waitingFor,
  }) async {
    said.add((version, readyVersion, waitingFor));
    return allowed;
  }
}
