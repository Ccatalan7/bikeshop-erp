// El computador del taller cambia de persona con un trabajo a medio escribir. El
// formulario del trabajo no guarda solo lo que se está recibiendo: se nombra antes de
// cambiar, para volver a guardarlo, y quien entra no lo ve.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/intake_screen.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    SharedPreferences.setMockInitialValues({});
    await signInToShop();
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    FormDrafts.currentUserId = () => null;
  });

  Future<void> settle(WidgetTester tester, [int turns = 24]) async {
    for (var i = 0; i < turns; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Finder request() => find.descendant(
      of: find.byKey(const ValueKey('job-intake-request')),
      matching: find.byType(EditableText));

  Future<void> open(WidgetTester tester, String person) async {
    FormDrafts.currentUserId = () => person;
    await tester.pumpWidget(Provider<Workspace>.value(
      key: UniqueKey(),
      value: Workspace(
          id: 'w', title: 'Trabajo nuevo', initialRoute: '/bikeshop/jobs/new'),
      child: intakeScreen(IntakeShop([camilasBike()]),
          app: (home) => MaterialApp(
              theme: AppTheme.resolve(
                  preset: AppearancePresets.all.first,
                  brightness: Brightness.light),
              home: home)),
    ));
    await settle(tester);
  }

  testWidgets('Un trabajo a medias se nombra antes, y no lo ve quien entra',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    tester.view
      ..physicalSize = const Size(1440, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await open(tester, 'ana');
    expect(UnsavedWork.namesLost, isEmpty);
    await tester.enterText(request(), 'Suena el pedalier al subir');
    await settle(tester);
    expect(UnsavedWork.namesLost, ['Trabajo nuevo']);

    // La pantalla de Ana sale mientras la sesión todavía es suya.
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester, 4);
    expect(UnsavedWork.any, isFalse);

    await open(tester, 'beto');
    expect(tester.widget<EditableText>(request()).controller.text, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester, 4);

    debugDefaultTargetPlatformOverride = null;
  });
}
